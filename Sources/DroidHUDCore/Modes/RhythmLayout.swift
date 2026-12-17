import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Rhythm HUD mode: a note highway where each lane is a workstream and each
/// droid is a note. Depth 0 is the hit line; 1 is the far end of the highway; negative depths
/// are notes that have already passed the line (finished droids).
public enum RhythmLayout {
    public static let unassignedName = "Unassigned"
    public static let otherName = "Other"
    /// Finished within this long counts as a fresh hit and shows "PERFECT".
    public static let perfectWindow: TimeInterval = 15 * 60
    /// One beat line scrolls from the far end to the hit line in this many seconds.
    public static let beatPeriod: TimeInterval = 4
    public static let beatsOnHighway = 4

    public struct Note: Equatable, Identifiable, Sendable {
        public let id: String
        public let status: ModeStatus
        /// Hit line 0, far end 1, past the line below 0.
        public let depth: Double
        /// For waiting notes on the hit line: slot across the lane, 0 centred, then -1, 1, -2, 2...
        public let slot: Int
        /// Done recently enough to show "PERFECT".
        public let perfect: Bool
    }

    public struct Lane: Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let notes: [Note]
        public var waiting: Int { notes.filter { $0.status == .waiting }.count }
        public var hasPerfect: Bool { notes.contains { $0.perfect } }
    }

    // MARK: Lanes

    static func key(_ ws: String?) -> String {
        let t = ws?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? unassignedName : t
    }

    /// Lanes in a stable order: busiest workstream first, then name, "Unassigned" last. Past
    /// `maxLanes`, the smallest workstreams fold into an "Other" lane in the last slot.
    public static func lanes(for droids: [ModeDroid], maxLanes: Int, now: Date) -> [Lane] {
        guard !droids.isEmpty, maxLanes > 0 else { return [] }
        var groups: [String: [ModeDroid]] = [:]
        for d in droids { groups[key(d.workstream), default: []].append(d) }
        var names = groups.keys.sorted { a, b in
            if (a == unassignedName) != (b == unassignedName) { return b == unassignedName }
            let ca = groups[a]?.count ?? 0, cb = groups[b]?.count ?? 0
            if ca != cb { return ca > cb }
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
        if names.count > maxLanes {
            let keep = Array(names.prefix(maxLanes - 1))
            let rest = names.dropFirst(maxLanes - 1).flatMap { groups[$0] ?? [] }
            groups[otherName] = rest
            names = keep + [otherName]
        }
        return names.map { n in Lane(id: n, name: n, notes: notes(groups[n] ?? [], now: now)) }
    }

    // MARK: Notes

    /// Where a droid's note sits before spacing: waiting on the line, errors stalled just above it,
    /// working notes closer the further along they are, idle at the far end, done past the line.
    public static func baseDepth(_ d: ModeDroid, now: Date) -> Double {
        switch d.status {
        case .waiting: return 0
        case .error: return 0.12
        case .idle: return 0.95
        case .done: return -0.5
        case .working:
            if let p = d.progress { return 0.2 + 0.7 * (1 - min(max(p, 0), 1)) }
            // No progress: the longer it has run, the closer it gets, reaching 0.2 after two hours.
            let age = d.startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
            return 0.9 - 0.7 * min(age / 7200, 1)
        }
    }

    public static func isPerfect(_ d: ModeDroid, now: Date) -> Bool {
        guard d.status == .done, let at = d.lastActivity ?? d.startedAt else { return false }
        let age = now.timeIntervalSince(at)
        return age >= 0 && age <= perfectWindow
    }

    /// Notes for one lane. Waiting notes share the hit line side by side; every other note keeps
    /// at least `gap` of depth from the next so none overlap.
    public static func notes(_ droids: [ModeDroid], now: Date) -> [Note] {
        let waiting = droids.filter { $0.status == .waiting }.sorted { $0.id < $1.id }
        let done: [ModeDroid] = droids.filter { $0.status == .done }.sorted { a, b in
            let ta = a.lastActivity ?? .distantPast, tb = b.lastActivity ?? .distantPast
            return ta != tb ? ta > tb : a.id < b.id
        }
        let others: [ModeDroid] = droids.filter { $0.status != .waiting && $0.status != .done }
        let rest: [(ModeDroid, Double)] = others.map { ($0, baseDepth($0, now: now)) }.sorted { a, b in
            a.1 != b.1 ? a.1 < b.1 : a.0.id < b.0.id
        }

        var out: [Note] = waiting.enumerated().map { i, d in
            Note(id: d.id, status: d.status, depth: 0, slot: slotOrder(i), perfect: false)
        }
        let gap = min(0.08, 0.85 / Double(max(rest.count, 1)))
        var last = waiting.isEmpty ? -1.0 : 0.0
        var placed: [(ModeDroid, Double)] = []
        for (d, base) in rest {
            let depth = max(base, last + gap)
            placed.append((d, depth))
            last = depth
        }
        // If spacing pushed the far notes past the end, pull them back toward the line, keeping the gap.
        if let maxDepth = placed.last?.1, maxDepth > 1 {
            let n = placed.count
            placed = placed.enumerated().map { i, e in (e.0, min(e.1, 1 - Double(n - 1 - i) * gap)) }
        }
        out += placed.map { Note(id: $0.0.id, status: $0.0.status, depth: $0.1, slot: 0, perfect: false) }
        // Done notes stack downward past the line, newest nearest to it.
        out += done.enumerated().map { i, d in
            Note(id: d.id, status: .done, depth: -0.06 - Double(i) * 0.05, slot: 0, perfect: isPerfect(d, now: now))
        }
        return out
    }

    /// 0, -1, 1, -2, 2, ...
    public static func slotOrder(_ i: Int) -> Int { i == 0 ? 0 : (i % 2 == 1 ? -(i + 1) / 2 : i / 2) }

    // MARK: Score

    /// Finished droids in a row, newest first, until the first errored droid by latest activity.
    public static func combo(_ droids: [ModeDroid]) -> Int {
        let ordered = droids.filter { $0.status == .done || $0.status == .error }
            .sorted { ($0.lastActivity ?? .distantPast) > ($1.lastActivity ?? .distantPast) }
        var n = 0
        for d in ordered { if d.status == .error { break }; n += 1 }
        return n
    }

    /// 100 per finished droid, 10 per percent of progress on working ones.
    public static func score(_ droids: [ModeDroid]) -> Int {
        droids.reduce(0) { acc, d in
            switch d.status {
            case .done: return acc + 1000
            case .working: return acc + Int(((d.progress ?? 0) * 100).rounded()) * 5
            default: return acc
            }
        }
    }

    public static func scoreText(_ n: Int) -> String {
        let s = String(max(0, min(n, 9_999_999)))
        return String(repeating: "0", count: max(0, 7 - s.count)) + s
    }

    // MARK: Highway geometry

    /// The highway as a trapezoid: `bottom` is the hit line's span, `top` the far end's span.
    public struct Highway: Equatable, Sendable {
        public let topY: Double
        public let hitY: Double
        public let bottomY: Double
        public let centerX: Double
        public let hitWidth: Double
        public let topWidth: Double
        public let lanes: Int
        /// 0 is flat (strip and column); larger values shrink the far end more.
        public let perspective: Double

        public init(topY: Double, hitY: Double, bottomY: Double, centerX: Double, hitWidth: Double, topWidth: Double,
                    lanes: Int, perspective: Double) {
            self.topY = topY; self.hitY = hitY; self.bottomY = bottomY; self.centerX = centerX
            self.hitWidth = hitWidth; self.topWidth = topWidth; self.lanes = lanes; self.perspective = perspective
        }

        /// Fraction of the way from the hit line to the far end on screen, for a depth in 0...1.
        public func screenT(_ depth: Double) -> Double {
            let d = min(max(depth, 0), 1)
            return d * (1 + perspective) / (1 + perspective * d)
        }

        public func y(_ depth: Double) -> Double {
            if depth < 0 { return hitY + (bottomY - hitY) * min(-depth, 1) }
            return hitY - (hitY - topY) * screenT(depth)
        }

        public func width(_ depth: Double) -> Double {
            if depth < 0 { return hitWidth }
            return hitWidth + (topWidth - hitWidth) * screenT(depth)
        }

        /// Scale for a note drawn at this depth (1 on the hit line).
        public func scale(_ depth: Double) -> Double { width(depth) / max(hitWidth, 0.0001) }

        /// Lane edge `i` (0...lanes) at a depth.
        public func edgeX(_ i: Int, depth: Double) -> Double {
            let w = width(depth)
            return centerX - w / 2 + w * Double(i) / Double(max(lanes, 1))
        }

        public func laneCenterX(_ i: Int, depth: Double) -> Double {
            (edgeX(i, depth: depth) + edgeX(i + 1, depth: depth)) / 2
        }

        public func point(lane: Int, depth: Double, slot: Int = 0, slotPitch: Double = 0) -> CGPoint {
            CGPoint(x: laneCenterX(lane, depth: depth) + Double(slot) * slotPitch, y: y(depth))
        }
    }

    /// Depths of the scrolling beat lines at `time`; fixed under Reduce Motion.
    public static func beats(time: TimeInterval, reduceMotion: Bool) -> [Double] {
        let phase = reduceMotion ? 0.5 : (time / beatPeriod).truncatingRemainder(dividingBy: 1)
        return (0..<beatsOnHighway).map { i in
            let d = (Double(i) + 1 - phase) / Double(beatsOnHighway)
            return d >= 1 ? d - 1 : d
        }.sorted()
    }

    /// How many waiting notes fit side by side in a lane of `laneWidth` at `pitch`; the rest show as "+N".
    public static func waitingCapacity(laneWidth: Double, pitch: Double) -> Int {
        max(1, Int((laneWidth - 2) / max(pitch, 1)))
    }
}
