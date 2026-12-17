import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Battle HUD mode: a turn-based battle screen. The party on the right is the
/// droids (HP is progress, MP is tokens used); the enemies on the left are the tasks, grouped by
/// workstream. Droids that need you are waiting for a command.
public enum BattleLayout {
    public static let unassignedName = "Unassigned"
    /// Token count that fills an MP bar.
    public static let fullMP = 500_000
    public static let commands = ["FIGHT", "ITEM", "RUN"]

    public struct Member: Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String
        public let status: ModeStatus
        /// 0...1, nil when progress is unknown.
        public let hp: Double?
        /// 0...1 of `fullMP`.
        public let mp: Double
        public let tokens: Int?
    }

    public struct Enemy: Equatable, Identifiable, Sendable {
        public var id: String { name }
        public let name: String
        /// Tasks in this group, and how many are not done yet.
        public let total: Int
        public let remaining: Int
        /// Remaining strength, 0...1: one minus the group's mean progress.
        public let hp: Double
        /// Droids attacking it, most urgent first.
        public let droidIDs: [String]
        public var defeated: Bool { remaining == 0 }
    }

    public struct LogLine: Equatable, Sendable {
        public let text: String
        public let droidID: String
        /// Needs-you lines are drawn in the accent.
        public let urgent: Bool
    }

    // MARK: Party

    /// Progress when known; otherwise working and waiting droids build up over two hours of running
    /// (capped short of full), and others are unknown.
    public static func hp(_ d: ModeDroid, now: Date) -> Double? {
        if d.status == .done { return 1 }
        if let p = d.progress { return min(max(p, 0), 1) }
        guard d.status == .working || d.status == .waiting, let start = d.startedAt else { return nil }
        return min(max(0, now.timeIntervalSince(start)) / 7200, 0.95)
    }

    public static func mp(tokens: Int?) -> Double {
        guard let t = tokens, t > 0 else { return 0 }
        return min(Double(t) / Double(fullMP), 1)
    }

    /// "128k", "1.2M", "940", or "--".
    public static func mpText(_ tokens: Int?) -> String {
        guard let t = tokens, t > 0 else { return "--" }
        if t >= 1_000_000 { return String(format: "%.1fM", Double(t) / 1_000_000) }
        if t >= 1_000 { return "\(t / 1_000)k" }
        return "\(t)"
    }

    /// Party order: waiting for a command first (longest waiting first), then error, working, idle, done.
    public static func party(_ droids: [ModeDroid], now: Date) -> [Member] {
        droids.sorted { a, b in
            if a.status.urgency != b.status.urgency { return a.status.urgency < b.status.urgency }
            if a.status == .waiting {
                let ta = a.lastActivity ?? .distantFuture, tb = b.lastActivity ?? .distantFuture
                if ta != tb { return ta < tb }
            }
            return a.id < b.id
        }.map { d in
            Member(id: d.id, title: d.title, status: d.status, hp: hp(d, now: now), mp: mp(tokens: d.tokens), tokens: d.tokens)
        }
    }

    // MARK: Enemies

    /// One enemy per workstream (the unassigned bucket last), live enemies before defeated ones,
    /// then by tasks remaining.
    public static func enemies(_ droids: [ModeDroid], now: Date) -> [Enemy] {
        let groups = Dictionary(grouping: droids) { $0.workstream ?? unassignedName }
        let list = groups.map { name, ds -> Enemy in
            let remaining = ds.filter { $0.status != .done }.count
            let mean = ds.map { hp($0, now: now) ?? 0 }.reduce(0, +) / Double(max(ds.count, 1))
            let ids = ds.sorted { a, b in
                a.status.urgency != b.status.urgency ? a.status.urgency < b.status.urgency : a.id < b.id
            }.map(\.id)
            return Enemy(name: name, total: ds.count, remaining: remaining, hp: remaining == 0 ? 0 : max(0, 1 - mean), droidIDs: ids)
        }
        return list.sorted { a, b in
            if a.defeated != b.defeated { return !a.defeated }
            let ua = a.name == unassignedName, ub = b.name == unassignedName
            if ua != ub { return ub }
            return a.remaining != b.remaining ? a.remaining > b.remaining : a.name < b.name
        }
    }

    // MARK: Log

    /// One line per droid, newest activity first: what it did on its last turn.
    public static func log(_ droids: [ModeDroid], limit: Int) -> [LogLine] {
        let recent = droids.sorted { a, b in
            let ta = a.lastActivity ?? .distantPast, tb = b.lastActivity ?? .distantPast
            return ta != tb ? ta > tb : a.id < b.id
        }
        return recent.prefix(max(limit, 0)).map { d in
            let foe = (d.workstream ?? unassignedName).uppercased()
            let text: String
            switch d.status {
            case .waiting: text = "\(d.title) awaits your command!"
            case .working:
                if let p = d.progress { text = "\(d.title) attacks \(foe)! \(Int((p * 100).rounded()))% dealt." }
                else { text = "\(d.title) attacks \(foe)!" }
            case .idle: text = "\(d.title) is defending."
            case .error: text = "\(d.title) is knocked out!"
            case .done: text = "\(d.title) defeated a task!"
            }
            return LogLine(text: text, droidID: d.id, urgent: d.status == .waiting)
        }
    }

    /// Right-hand state word for a party row.
    public static func stateWord(_ s: ModeStatus) -> String {
        switch s {
        case .working: return "ATK"
        case .waiting: return "CMD?"
        case .idle: return "DEF"
        case .error: return "KO"
        case .done: return "WIN"
        }
    }

    /// Rows of `count` cells, `cols` wide, centred in `box` with at most `rows` rows; returns cell
    /// centres and how many did not fit.
    public static func grid(count: Int, cols: Int, rows: Int, in box: CGRect) -> (centers: [CGPoint], hidden: Int) {
        let c = max(cols, 1), r = max(rows, 1)
        let n = min(max(count, 0), c * r)
        let cw = Double(box.width) / Double(c), rh = Double(box.height) / Double(r)
        let pts = (0..<n).map { i in
            CGPoint(x: Double(box.minX) + (Double(i % c) + 0.5) * cw, y: Double(box.minY) + (Double(i / c) + 0.5) * rh)
        }
        return (pts, max(0, count - n))
    }
}
