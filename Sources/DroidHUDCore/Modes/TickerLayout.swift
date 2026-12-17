import Foundation

/// Pure maths behind the Ticker HUD view: ticker symbols, quote formatting, the looping tape,
/// its pause-on-hover clock, change detection and the one-shot flash.
public enum TickerLayout {

    // MARK: Trend

    /// How a droid reads on the tape. Mapped from `ModeStatus.rawValue`.
    public enum Trend: String, CaseIterable, Sendable {
        case up        // working: rising
        case halt      // waiting: trading halted until you act
        case down      // error: falling
        case flat      // idle: unchanged
        case settled   // done: market closed

        public init(status: String) {
            switch status {
            case "working": self = .up
            case "waiting": self = .halt
            case "error": self = .down
            case "done": self = .settled
            default: self = .flat
            }
        }

        /// Sort priority: what needs you first, finished last.
        public var rank: Int {
            switch self {
            case .halt: return 0
            case .down: return 1
            case .up: return 2
            case .flat: return 3
            case .settled: return 4
            }
        }

        /// Short mono tag used where the change column has nothing better to say.
        public var tag: String {
            switch self {
            case .up: return "LIVE"
            case .halt: return "HALT"
            case .down: return "FAIL"
            case .flat: return "IDLE"
            case .settled: return "CLOSE"
            }
        }
    }

    // MARK: Symbols

    private static let stopWords: Set<String> = ["the", "a", "an", "to", "of", "and", "for", "in", "on", "with", "at", "by", "from"]

    /// A 2–4 letter exchange-style symbol for a title ("Fix auth bug" → "FAB", "Refactor" → "RFCT").
    public static func baseSymbol(for title: String) -> String {
        let words = title
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { $0.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }
            .filter { !$0.isEmpty }
        let meaningful = words.filter { !stopWords.contains($0.lowercased()) }
        let ws = meaningful.isEmpty ? words : meaningful
        guard let first = ws.first else { return "DRD" }
        switch ws.count {
        case 1:
            return compress(first, to: 4)
        case 2:
            return String(compress(first, to: 2)) + String(ws[1].prefix(2))
        default:
            return String(ws.prefix(4).compactMap(\.first))
        }
    }

    /// First letter, then consonants, then anything, up to `n` characters.
    static func compress(_ word: String, to n: Int) -> String {
        guard let head = word.first else { return "" }
        if word.count <= n { return word }
        let vowels: Set<Character> = ["A", "E", "I", "O", "U"]
        var out = [head]
        for c in word.dropFirst() where out.count < n && !vowels.contains(c) && c != out.last { out.append(c) }
        if out.count < n {
            for c in word.dropFirst() where out.count < n && vowels.contains(c) { out.append(c) }
        }
        return String(out)
    }

    /// Unique symbols for (id, title) pairs, stable for a given order.
    public static func symbols(for items: [(id: String, title: String)]) -> [String: String] {
        var taken = Set<String>()
        var out: [String: String] = [:]
        for item in items {
            let base = baseSymbol(for: item.title)
            var sym = base
            var n = 2
            while taken.contains(sym) {
                let suffix = String(n)
                sym = String(base.prefix(max(1, 4 - suffix.count))) + suffix
                n += 1
            }
            taken.insert(sym)
            out[item.id] = sym
        }
        return out
    }

    // MARK: Formatting

    /// Token usage as a price: "", "820", "12.4K", "1.20M". Unknown usage has no price.
    public static func price(_ tokens: Int?) -> String {
        guard let t = tokens, t >= 0 else { return "" }
        let v = Double(t)
        if t < 1_000 { return String(t) }
        if t < 100_000 { return String(format: "%.1fK", v / 1_000) }
        if t < 1_000_000 { return String(format: "%.0fK", v / 1_000) }
        if t < 100_000_000 { return String(format: "%.2fM", v / 1_000_000) }
        return String(format: "%.0fM", v / 1_000_000)
    }

    /// Tokens gained (or lost) between two readings, nil when unknown or unchanged.
    public static func delta(old: Int?, new: Int?) -> Int? {
        guard let old, let new, new != old else { return nil }
        return new - old
    }

    /// A delta as "▲12.0K" or "▼820"; empty for nil or zero.
    public static func deltaText(_ d: Int?) -> String {
        guard let d, d != 0 else { return "" }
        return (d > 0 ? "▲" : "▼") + price(abs(d))
    }

    /// The change column: progress as "+62%" where known, else the trend's tag.
    public static func change(progress: Double?, trend: Trend) -> String {
        if trend == .halt || trend == .down { return trend.tag }
        if let p = progress, p.isFinite {
            let pct = Int((min(max(p, 0), 1) * 100).rounded())
            return trend == .settled && pct == 100 ? trend.tag : "+\(pct)%"
        }
        return trend.tag
    }

    /// Compact age: "now", "45s", "12m", "3h", "2d".
    public static func age(since start: Date?, now: Date) -> String {
        guard let start else { return "—" }
        let s = max(0, now.timeIntervalSince(start))
        if s < 5 { return "now" }
        if s < 60 { return "\(Int(s))s" }
        if s < 3_600 { return "\(Int(s / 60))m" }
        if s < 86_400 { return "\(Int(s / 3_600))h" }
        return "\(Int(s / 86_400))d"
    }

    /// Truncates to `maxChars` with a trailing ellipsis (mono text, so characters are columns).
    public static func truncate(_ s: String, maxChars: Int) -> String {
        guard maxChars > 0 else { return "" }
        guard s.count > maxChars else { return s }
        if maxChars == 1 { return "…" }
        return String(s.prefix(maxChars - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: Tape geometry

    /// Width of one tape item: glyph, symbol, price and change separated by fixed gaps,
    /// measured in mono columns of `advance` points.
    public static func itemWidth(symbol: String, price: String, delta: String = "", change: String,
                                 advance: Double, glyph: Double = 7, innerGap: Double = 6) -> Double {
        var w = glyph + innerGap + Double(symbol.count) * advance
        if !price.isEmpty { w += innerGap * 1.5 + Double(price.count) * advance }
        if !delta.isEmpty { w += innerGap * 0.5 + Double(delta.count) * advance }
        return w + innerGap * 1.5 + Double(change.count) * advance
    }

    public struct Placement: Equatable, Sendable {
        public let index: Int
        public let x: Double
        public let width: Double
    }

    /// A looping tape of items with gaps between them. When the items fit the viewport the tape
    /// stands still and is left-aligned; otherwise it scrolls and wraps seamlessly.
    public struct Tape: Equatable, Sendable {
        public let widths: [Double]
        public let gap: Double

        public init(widths: [Double], gap: Double) {
            self.widths = widths
            self.gap = gap
        }

        /// Loop length: every item plus one gap after each.
        public var cycle: Double { widths.reduce(0) { $0 + $1 + gap } }

        /// Width when laid out once without the trailing gap.
        public var naturalWidth: Double { widths.isEmpty ? 0 : cycle - gap }

        public func scrolls(in viewport: Double) -> Bool { naturalWidth > viewport }

        /// Start offset of each item within one cycle.
        public var starts: [Double] {
            var x = 0.0
            return widths.map { w in defer { x += w + gap }; return x }
        }

        /// Items visible in `viewport` when the tape has moved `offset` points to the left.
        public func placements(offset: Double, viewport: Double) -> [Placement] {
            guard !widths.isEmpty, viewport > 0 else { return [] }
            let starts = self.starts
            guard scrolls(in: viewport) else {
                return widths.indices.map { Placement(index: $0, x: starts[$0], width: widths[$0]) }
            }
            let c = cycle
            let o = offset.truncatingRemainder(dividingBy: c)
            let shift = o < 0 ? o + c : o
            var out: [Placement] = []
            var lap = 0.0
            while lap - shift < viewport {
                for i in widths.indices {
                    let x = lap + starts[i] - shift
                    if x + widths[i] > 0 && x < viewport { out.append(Placement(index: i, x: x, width: widths[i])) }
                }
                lap += c
            }
            return out
        }

        /// The item under `x`, if any (gaps hit nothing).
        public func hit(x: Double, offset: Double, viewport: Double) -> Int? {
            placements(offset: offset, viewport: viewport).first { x >= $0.x && x < $0.x + $0.width }?.index
        }
    }

    // MARK: Clock

    /// Tape position that advances at `speed` points per second and freezes while paused
    /// (on hover) without jumping when it resumes.
    public struct Clock: Equatable, Sendable {
        public var anchorOffset: Double
        public var anchorDate: Date
        public var paused: Bool
        public let speed: Double

        public init(speed: Double, start: Date) {
            self.speed = speed
            anchorOffset = 0
            anchorDate = start
            paused = false
        }

        public func offset(at date: Date) -> Double {
            paused ? anchorOffset : anchorOffset + max(0, date.timeIntervalSince(anchorDate)) * speed
        }

        public mutating func pause(at date: Date) {
            guard !paused else { return }
            anchorOffset = offset(at: date)
            anchorDate = date
            paused = true
        }

        public mutating func resume(at date: Date) {
            guard paused else { return }
            anchorDate = date
            paused = false
        }
    }

    // MARK: Changes and flash

    /// What the tape compares between snapshots.
    public struct Quote: Equatable, Sendable {
        public let id: String
        public let status: String
        public let tokens: Int?

        public init(id: String, status: String, tokens: Int?) {
            self.id = id
            self.status = status
            self.tokens = tokens
        }
    }

    /// Ids whose status or price changed between two snapshots. New droids count as changed;
    /// removed ones don't.
    public static func changedIDs(old: [Quote], new: [Quote]) -> Set<String> {
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out = Set<String>()
        for q in new {
            guard let prev = before[q.id] else { out.insert(q.id); continue }
            if prev.status != q.status || prev.tokens != q.tokens { out.insert(q.id) }
        }
        return out
    }

    /// Flash length in seconds.
    public static let flashDuration: Double = 0.6

    /// One flash after a change, fading in discrete steps (1, 0.5, 0.25, then off) rather than a ramp.
    public static func flashLevel(elapsed: Double) -> Double {
        guard elapsed >= 0, elapsed < flashDuration else { return 0 }
        let step = flashDuration / 3
        if elapsed < step { return 1 }
        if elapsed < step * 2 { return 0.5 }
        return 0.25
    }
}
