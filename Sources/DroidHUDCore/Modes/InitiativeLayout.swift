#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Tabletop-initiative maths for the Initiative HUD view: turn order by urgency,
/// hit points from freshness, conditions, rounds, and strip fitting.
/// Pure and deterministic so it can be tested on Linux.
public enum InitiativeLayout {

    /// Mirrors the app's `ModeStatus` raw values.
    public enum Status: String, CaseIterable, Sendable {
        case working, waiting, idle, error, done
    }

    public struct Entry: Equatable, Sendable {
        public let id: String
        public let status: Status
        public let startedAt: Date?
        public let lastActivity: Date?
        public let progress: Double?
        public let tokens: Int?

        public init(id: String, status: Status, startedAt: Date? = nil, lastActivity: Date? = nil,
                    progress: Double? = nil, tokens: Int? = nil) {
            self.id = id; self.status = status; self.startedAt = startedAt
            self.lastActivity = lastActivity; self.progress = progress; self.tokens = tokens
        }
    }

    public enum Condition: String, CaseIterable, Sendable {
        /// Holding its action until you answer (waiting).
        case readied
        /// Out of the fight (error).
        case downed
        /// Below half HP.
        case bloodied
        /// Working and recently active.
        case concentrating
        /// Working but quiet for a while.
        case slowed
        /// Working and close to finished.
        case inspired
        /// Idle.
        case resting
        /// Finished.
        case victorious
        /// Running for a long time; level 1...3.
        case exhausted

        public var label: String { rawValue.uppercased() }
    }

    public enum Band: String, Sendable { case healthy, bloodied, critical, down }

    public struct Combatant: Equatable, Sendable {
        public let id: String
        public let status: Status
        /// The displayed d20-style roll, 1...30. Higher acts first.
        public let initiative: Int
        /// Stable 0...4 tiebreak derived from the id ("dexterity").
        public let dex: Int
        public let level: Int
        public let hp: Int
        public let maxHP: Int
        public let conditions: [Condition]
        public let exhaustion: Int
        public var hpFraction: Double { maxHP > 0 ? Double(hp) / Double(maxHP) : 0 }
        public var band: Band { InitiativeLayout.band(hp: hp, maxHP: maxHP) }
    }

    public struct Encounter: Equatable, Sendable {
        public let order: [Combatant]
        public let round: Int
        /// Index into `order` of the combatant whose turn it is; nil when empty.
        public let currentTurn: Int?
        /// How many combatants need the user (waiting).
        public let readied: Int
        public var current: Combatant? { currentTurn.map { order[$0] } }
        public var onDeck: Combatant? {
            guard let c = currentTurn, order.count > 1 else { return nil }
            return order[(c + 1) % order.count]
        }
    }

    /// One D&D round is six seconds.
    public static let roundSeconds: Double = 6

    // MARK: Encounter

    public static func encounter(_ entries: [Entry], now: Date) -> Encounter {
        let combatants = entries.map { combatant($0, now: now) }
        let order = combatants.sorted { a, b in
            if a.initiative != b.initiative { return a.initiative > b.initiative }
            if a.dex != b.dex { return a.dex > b.dex }
            return a.id < b.id
        }
        let earliest = entries.compactMap(\.startedAt).min()
        return Encounter(order: order,
                         round: round(since: earliest, now: now),
                         currentTurn: order.isEmpty ? nil : 0,
                         readied: order.filter { $0.status == .waiting }.count)
    }

    public static func combatant(_ e: Entry, now: Date) -> Combatant {
        let lvl = level(startedAt: e.startedAt, now: now)
        let maxHP = maxHitPoints(level: lvl, tokens: e.tokens)
        let frac = hpFraction(e, now: now)
        let hp = e.status == .error ? 0 : max(e.status == .done ? maxHP : 1, Int((Double(maxHP) * frac).rounded()))
        let exh = exhaustion(startedAt: e.startedAt, status: e.status, now: now)
        return Combatant(id: e.id, status: e.status,
                         initiative: initiative(e, now: now), dex: dex(e.id),
                         level: lvl, hp: hp, maxHP: maxHP,
                         conditions: conditions(e, hp: hp, maxHP: maxHP, exhaustion: exh, now: now),
                         exhaustion: exh)
    }

    // MARK: Initiative

    /// Base by urgency (waiting > error > working > idle > done) plus 0...9 that
    /// grows with how long the droid has gone without your attention.
    public static func initiative(_ e: Entry, now: Date) -> Int {
        let quiet = minutesSince(e.lastActivity ?? e.startedAt, now: now)
        let base: Int, bonus: Int
        switch e.status {
        case .waiting: base = 21; bonus = clampInt(Int(quiet / 2), 0, 9)
        case .error:   base = 16; bonus = clampInt(Int(quiet / 5), 0, 4)
        case .working: base = 6;  bonus = clampInt(Int(quiet / 3), 0, 9)
        case .idle:    base = 2;  bonus = clampInt(Int(quiet / 30), 0, 3)
        case .done:    base = 1;  bonus = 0
        }
        return clampInt(base + bonus, 1, 30)
    }

    /// Deterministic 0...4 from the id, so ties resolve the same way on every frame.
    public static func dex(_ id: String) -> Int {
        var h: UInt32 = 2166136261
        for b in id.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return Int(h % 5)
    }

    // MARK: Hit points

    /// Level grows with runtime: 1 at start, +1 for each doubling past 15 minutes, capped at 20.
    public static func level(startedAt: Date?, now: Date) -> Int {
        let m = minutesSince(startedAt, now: now)
        guard m > 0 else { return 1 }
        return clampInt(1 + Int(log2(1 + m / 15)), 1, 20)
    }

    public static func maxHitPoints(level: Int, tokens: Int?) -> Int {
        let tokenBonus = clampInt((tokens ?? 0) / 25_000, 0, 20)
        return 10 + level * 6 + tokenBonus
    }

    /// Freshness as health: recent activity is full HP, silence drains it.
    public static func hpFraction(_ e: Entry, now: Date) -> Double {
        let quiet = minutesSince(e.lastActivity ?? e.startedAt, now: now)
        switch e.status {
        case .done: return 1
        case .error: return 0
        case .waiting: return lerp(1, 0.1, (quiet / 30))
        case .working: return quiet <= 2 ? 1 : lerp(1, 0.25, (quiet - 2) / 28)
        case .idle: return lerp(0.6, 0.3, quiet / 120)
        }
    }

    public static func band(hp: Int, maxHP: Int) -> Band {
        guard maxHP > 0, hp > 0 else { return .down }
        let f = Double(hp) / Double(maxHP)
        if f < 0.25 { return .critical }
        if f < 0.5 { return .bloodied }
        return .healthy
    }

    /// Exhaustion 1 after 2h of work, 2 after 4h, 3 after 8h. Finished droids are rested.
    public static func exhaustion(startedAt: Date?, status: Status, now: Date) -> Int {
        guard status != .done else { return 0 }
        let h = minutesSince(startedAt, now: now) / 60
        if h >= 8 { return 3 }
        if h >= 4 { return 2 }
        if h >= 2 { return 1 }
        return 0
    }

    public static func conditions(_ e: Entry, hp: Int, maxHP: Int, exhaustion: Int, now: Date) -> [Condition] {
        var out: [Condition] = []
        let quiet = minutesSince(e.lastActivity ?? e.startedAt, now: now)
        switch e.status {
        case .waiting: out.append(.readied)
        case .error: out.append(.downed)
        case .working:
            out.append(quiet >= 10 ? .slowed : .concentrating)
            if let p = e.progress, p >= 0.8, p < 1 { out.append(.inspired) }
        case .idle: out.append(.resting)
        case .done: out.append(.victorious)
        }
        if e.status != .error && e.status != .done {
            let b = band(hp: hp, maxHP: maxHP)
            if b == .bloodied || b == .critical { out.append(.bloodied) }
        }
        if exhaustion > 0 { out.append(.exhausted) }
        return out
    }

    // MARK: Rounds

    /// Six-second rounds since the first droid joined the encounter (1-based).
    public static func round(since start: Date?, now: Date) -> Int {
        guard let start else { return 1 }
        let s = max(0, now.timeIntervalSince(start))
        return 1 + Int(s / roundSeconds)
    }

    /// 0...1 progress through the current round; drives the round hairline.
    public static func roundPhase(since start: Date?, now: Date) -> Double {
        guard let start else { return 0 }
        let s = max(0, now.timeIntervalSince(start))
        return (s.truncatingRemainder(dividingBy: roundSeconds)) / roundSeconds
    }

    // MARK: Strip fitting

    public struct StripFit: Equatable, Sendable {
        public let visible: Int
        public let overflow: Int
        public let chipWidth: CGFloat
    }

    /// How many turn chips fit in `width`, leaving room for a "+N" tail when needed.
    /// Chips stretch up to `maxChip` when there's slack and never shrink below `minChip`.
    public static func stripFit(count: Int, width: CGFloat, minChip: CGFloat, maxChip: CGFloat,
                                spacing: CGFloat, overflowWidth: CGFloat) -> StripFit {
        guard count > 0, width > 0, minChip > 0 else { return StripFit(visible: 0, overflow: count, chipWidth: minChip) }
        func fits(_ n: Int, reserve: CGFloat) -> Bool {
            CGFloat(n) * minChip + CGFloat(max(n - 1, 0)) * spacing + reserve <= width
        }
        var n: Int
        if fits(count, reserve: 0) {
            n = count
        } else {
            n = 0
            while n + 1 < count && fits(n + 1, reserve: overflowWidth + spacing) { n += 1 }
        }
        let reserve: CGFloat = n < count ? overflowWidth + spacing : 0
        let avail = width - reserve - CGFloat(max(n - 1, 0)) * spacing
        let chip = n > 0 ? min(maxChip, max(minChip, avail / CGFloat(n))) : minChip
        return StripFit(visible: n, overflow: count - n, chipWidth: chip)
    }

    // MARK: Formatting

    /// "1,204" style round number.
    public static func formatRound(_ r: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.groupingSize = 3
        return f.string(from: NSNumber(value: r)) ?? String(r)
    }

    /// Compact age like "4m", "2h", "3d".
    public static func shortAge(_ date: Date?, now: Date) -> String {
        guard let date else { return "—" }
        let s = max(0, now.timeIntervalSince(date))
        if s < 60 { return "\(Int(s))s" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86_400 { return "\(Int(s / 3600))h" }
        return "\(Int(s / 86_400))d"
    }

    // MARK: Helpers

    static func minutesSince(_ d: Date?, now: Date) -> Double {
        guard let d else { return 0 }
        return max(0, now.timeIntervalSince(d) / 60)
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let t = min(1, max(0, t))
        return a + (b - a) * t
    }

    static func clampInt(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(hi, max(lo, v)) }
}
