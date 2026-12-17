import Foundation

/// Pure maths for the Party view: a monster-collector party screen where each
/// droid is a party member with a level (age), HP (progress) and a condition (status).
public enum PartyLayout {
    /// A game party holds six members; everyone else waits in the box.
    public static let partySize = 6
    /// Level `L` is reached after `minutesPerLevelSquared * (L-1)^2` minutes of age.
    public static let minutesPerLevelSquared: Double = 3
    public static let maxLevel = 99

    // MARK: Level and experience

    public static func level(startedAt: Date?, now: Date) -> Int {
        guard let startedAt else { return 1 }
        let minutes = max(0, now.timeIntervalSince(startedAt) / 60)
        let raw = 1 + Int((minutes / minutesPerLevelSquared).squareRoot())
        return min(maxLevel, max(1, raw))
    }

    /// Fraction of the way from the current level to the next, 0...1. 1 at max level.
    public static func experience(startedAt: Date?, now: Date) -> Double {
        guard let startedAt else { return 0 }
        let lv = level(startedAt: startedAt, now: now)
        if lv >= maxLevel { return 1 }
        let minutes = max(0, now.timeIntervalSince(startedAt) / 60)
        let lo = minutesPerLevelSquared * Double((lv - 1) * (lv - 1))
        let hi = minutesPerLevelSquared * Double(lv * lv)
        return min(1, max(0, (minutes - lo) / (hi - lo)))
    }

    // MARK: HP

    /// HP out of 100 from progress; nil when progress is unknown.
    public static func hp(progress: Double?) -> Int? {
        guard let progress, progress.isFinite else { return nil }
        return Int((min(1, max(0, progress)) * 100).rounded())
    }

    // MARK: Conditions

    public enum Condition: String, CaseIterable {
        case healthy, asleep, poisoned, resting, cleared

        /// Three-letter status tag, as on a party screen.
        public var tag: String {
            switch self {
            case .healthy: return "OK"
            case .asleep: return "SLP"
            case .poisoned: return "PSN"
            case .resting: return "RST"
            case .cleared: return "CLR"
            }
        }

        public var label: String {
            switch self {
            case .healthy: return "in battle"
            case .asleep: return "asleep · needs you"
            case .poisoned: return "poisoned · error"
            case .resting: return "resting"
            case .cleared: return "cleared"
            }
        }
    }

    /// Maps a `ModeStatus` raw value to a condition. Unknown values read as healthy.
    public static func condition(status: String) -> Condition {
        switch status {
        case "waiting": return .asleep
        case "error": return .poisoned
        case "idle": return .resting
        case "done": return .cleared
        default: return .healthy
        }
    }

    /// Lower is more urgent: members that need you lead the party.
    public static func rank(status: String) -> Int {
        switch status {
        case "waiting": return 0
        case "error": return 1
        case "working": return 2
        case "idle": return 3
        case "done": return 4
        default: return 5
        }
    }

    /// Party order: most urgent first, then the highest level (oldest), then id for stability.
    public static func order<T>(_ items: [T], id: (T) -> String, status: (T) -> String,
                                startedAt: (T) -> Date?) -> [T] {
        items.sorted { a, b in
            let ra = rank(status: status(a)), rb = rank(status: status(b))
            if ra != rb { return ra < rb }
            let sa = startedAt(a) ?? .distantFuture, sb = startedAt(b) ?? .distantFuture
            if sa != sb { return sa < sb }
            return id(a) < id(b)
        }
    }

    /// One-line party summary for the message box, e.g. "1 asleep · 2 poisoned · 3 in battle".
    public static func summary(statuses: [String]) -> String {
        guard !statuses.isEmpty else { return "No droids in your party yet." }
        let order: [(Condition, String)] = [(.asleep, "asleep"), (.poisoned, "poisoned"), (.healthy, "in battle"),
                                            (.resting, "resting"), (.cleared, "cleared")]
        var counts: [Condition: Int] = [:]
        for s in statuses { counts[condition(status: s), default: 0] += 1 }
        return order.compactMap { c, word in counts[c].map { "\($0) \(word)" } }.joined(separator: " · ")
    }

    // MARK: Labels

    /// Compact age such as "now", "42s", "7m", "3h", "2d".
    public static func ageLabel(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 5 { return "now" }
        if s < 60 { return "\(Int(s))s" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86_400 { return "\(Int(s / 3600))h" }
        return "\(Int(s / 86_400))d"
    }

    /// "1.2k", "34k", "1.5M" style token count.
    public static func tokenLabel(_ tokens: Int?) -> String {
        guard let t = tokens, t >= 0 else { return "—" }
        if t < 1000 { return "\(t)" }
        if t < 10_000 { return String(format: "%.1fk", Double(t) / 1000) }
        if t < 1_000_000 { return "\(t / 1000)k" }
        return String(format: "%.1fM", Double(t) / 1_000_000)
    }

    // MARK: Sprites

    /// A tiny mirrored pixel sprite, stable for a given seed across launches and platforms.
    public struct Sprite: Equatable {
        public static let width = 7
        public static let height = 7
        /// Row-major, `width * height` cells.
        public let cells: [Bool]
        /// Eye positions (column, row); always empty cells inside a filled face.
        public let eyes: [(Int, Int)]

        public func filled(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, y >= 0, x < Sprite.width, y < Sprite.height else { return false }
            return cells[y * Sprite.width + x]
        }

        public static func == (a: Sprite, b: Sprite) -> Bool { a.cells == b.cells }
    }

    /// FNV-1a; `String.hashValue` is randomised per process, so it can't seed sprites.
    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01b3
        }
        return h
    }

    public static func sprite(seed: String) -> Sprite {
        var state = stableHash(seed) | 1
        func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
        let w = Sprite.width, h = Sprite.height, half = w / 2 // columns 0...3, mirrored
        var cells = Array(repeating: false, count: w * h)
        func set(_ x: Int, _ y: Int, _ v: Bool) {
            cells[y * w + x] = v
            cells[y * w + (w - 1 - x)] = v
        }
        // Antenna: a centre stalk, sometimes a pair of horns instead.
        if next() % 3 == 0 { set(1, 0, true) } else { set(half, 0, true) }
        // Head and body: the core columns are always filled so the silhouette reads as one creature.
        for y in 1...5 {
            for x in 0...half {
                let core = x >= 2 && y >= 1 && y <= 4
                set(x, y, core || next() % 100 < 45)
            }
        }
        // Face: filled brow and cheeks around two eye holes.
        for x in 1...half { set(x, 2, true) }
        set(2, 2, false)
        // Feet: one or two pixels each side.
        let feet = next() % 2 == 0
        set(1, 6, true)
        set(2, 6, feet)
        set(0, 6, false)
        set(half, 6, false)
        return Sprite(cells: cells, eyes: [(2, 2), (w - 3, 2)])
    }

    // MARK: Motion

    /// Two-frame idle bob (0 or 1 pixel), with a per-member phase so the party doesn't march in step.
    public static func bobFrame(time: Double, seed: String, period: Double = 1.2) -> Int {
        let phase = Double(stableHash(seed) % 1000) / 1000
        let t = (time / period + phase).truncatingRemainder(dividingBy: 1)
        return t < 0.5 ? 0 : 1
    }

    /// A rising "z" for sleeping members: rise 0...1 and opacity, looping every `period` seconds.
    public static func sleepZ(time: Double, seed: String, period: Double = 2.4) -> (rise: Double, opacity: Double) {
        let phase = Double(stableHash(seed) % 997) / 997
        var t = (time / period + phase).truncatingRemainder(dividingBy: 1)
        if t < 0 { t += 1 }
        let opacity = t < 0.2 ? t / 0.2 : (1 - t) / 0.8
        return (t, max(0, min(1, opacity)))
    }

    // MARK: Slot grid

    public struct Grid: Equatable {
        public let columns: Int
        public let rows: Int
        public var slots: Int { columns * rows }
    }

    /// Largest grid of at most `capacity` slots that fits `width x height` with slots no smaller
    /// than `minSlot`, preferring at most `maxColumns` columns. Always at least 1x1.
    public static func grid(capacity: Int, width: Double, height: Double,
                            minSlotWidth: Double, minSlotHeight: Double,
                            spacing: Double = 0, maxColumns: Int = .max) -> Grid {
        let cap = max(1, capacity)
        func fit(_ len: Double, _ minLen: Double) -> Int {
            guard minLen > 0, len.isFinite else { return 1 }
            return max(1, Int(((len + spacing) / (minLen + spacing)).rounded(.down)))
        }
        let maxCols = min(cap, max(1, maxColumns), fit(width, minSlotWidth))
        let maxRows = fit(height, minSlotHeight)
        var best = Grid(columns: 1, rows: 1)
        for c in 1...maxCols {
            let r = min(maxRows, Int((Double(cap) / Double(c)).rounded(.up)))
            let g = Grid(columns: c, rows: max(1, r))
            let used = min(cap, g.slots)
            let bestUsed = min(cap, best.slots)
            // Prefer more visible members, then fewer empty slots, then fewer columns.
            if used > bestUsed || (used == bestUsed && g.slots < best.slots) { best = g }
        }
        return best
    }

    /// How many members show in slots and how many go to the box.
    public static func split(count: Int, slots: Int) -> (shown: Int, boxed: Int) {
        let n = max(0, count), s = max(0, slots)
        let shown = min(n, s)
        return (shown, n - shown)
    }
}
