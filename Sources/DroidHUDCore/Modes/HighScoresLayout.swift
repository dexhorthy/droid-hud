import Foundation

/// Pure maths behind the High Scores view: ranking, arcade formatting and
/// how many rows or slots fit a given box. Foundation only, so it tests on Linux.
public enum HighScoresLayout {

    // MARK: Input

    public enum Status: String, CaseIterable, Sendable {
        case working, waiting, idle, error, done
    }

    public struct Entry: Equatable, Sendable {
        public let id: String
        public let title: String
        public let status: Status
        public let startedAt: Date?
        public let lastActivity: Date?
        public let progress: Double?
        public let tokens: Int?

        public init(id: String, title: String, status: Status, startedAt: Date? = nil,
                    lastActivity: Date? = nil, progress: Double? = nil, tokens: Int? = nil) {
            self.id = id
            self.title = title
            self.status = status
            self.startedAt = startedAt
            self.lastActivity = lastActivity
            self.progress = progress
            self.tokens = tokens
        }
    }

    /// What the board ranks by. The header cycles through these on click.
    public enum Metric: String, CaseIterable, Sendable {
        case tokens, tasks, time

        public var label: String {
            switch self {
            case .tokens: return "TOKENS"
            case .tasks: return "TASKS"
            case .time: return "TIME"
            }
        }

        public var next: Metric {
            let all = Metric.allCases
            return all[(all.firstIndex(of: self)! + 1) % all.count]
        }
    }

    // MARK: Ranking

    public struct Row: Equatable, Sendable {
        public let rank: Int            // 1-based; ties share a rank
        public let entry: Entry
        public let score: Int?          // nil = no score yet
        public let initials: String
        public let isHigh: Bool         // holds the top score
    }

    /// Score for one entry under a metric. `tasks` is per-mille progress with
    /// done counting as a full clear; `time` is seconds on the clock.
    public static func score(_ e: Entry, metric: Metric, now: Date) -> Int? {
        switch metric {
        case .tokens:
            return e.tokens.map { max(0, $0) }
        case .tasks:
            if e.status == .done { return 1000 }
            return e.progress.map { Int((min(max($0, 0), 1) * 1000).rounded()) }
        case .time:
            guard let s = e.startedAt else { return nil }
            let end = (e.status == .done || e.status == .error) ? (e.lastActivity ?? now) : now
            return max(0, Int(end.timeIntervalSince(s)))
        }
    }

    /// Highest score first, unscored last, then title and id so the order is stable.
    /// Equal scores share a rank ("competition" ranking: 1, 2, 2, 4).
    public static func rank(_ entries: [Entry], metric: Metric, now: Date) -> [Row] {
        let scored = entries.map { ($0, score($0, metric: metric, now: now)) }
        let sorted = scored.sorted { a, b in
            switch (a.1, b.1) {
            case let (x?, y?) where x != y: return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default:
                if a.0.title != b.0.title { return a.0.title < b.0.title }
                return a.0.id < b.0.id
            }
        }
        let top = sorted.first?.1
        var rows: [Row] = []
        rows.reserveCapacity(sorted.count)
        let tags = uniqueInitials(sorted.map(\.0.title))
        for (i, item) in sorted.enumerated() {
            let rank: Int
            if i > 0, let prev = rows.last, prev.score == item.1 { rank = prev.rank } else { rank = i + 1 }
            rows.append(Row(rank: rank, entry: item.0, score: item.1,
                            initials: tags[i],
                            isHigh: item.1 != nil && item.1 == top))
        }
        return rows
    }

    // MARK: Arcade formatting

    /// Three-letter arcade initials: first letters of the first three words,
    /// padded from the first word's letters, then with "-".
    public static func initials(_ title: String, count: Int = 3) -> String {
        initials(words: words(title), count: count)
    }

    /// Initials for a whole table, unique in table order. Titles that clash and share
    /// leading words ("Mac views: radar", "Mac views: sonar") take initials from the words
    /// after the shared ones; any still clashing swap their tail for a digit ("MV2").
    public static func uniqueInitials(_ titles: [String], count: Int = 3) -> [String] {
        let split = titles.map(words)
        var out = split.map { initials(words: $0, count: count) }
        for (_, group) in Dictionary(grouping: out.indices, by: { out[$0] }) where group.count > 1 {
            let shared = sharedPrefixCount(group.map { split[$0] })
            for i in group where split[i].count > shared {
                out[i] = initials(words: Array(split[i].dropFirst(shared)), count: count)
            }
        }
        var seen = Set<String>()
        for i in out.indices {
            if seen.contains(out[i]) {
                var n = 2, candidate = out[i]
                repeat {
                    let digits = String(n)
                    candidate = String(out[i].prefix(max(0, count - digits.count))) + digits
                    n += 1
                } while seen.contains(candidate)
                out[i] = candidate
            }
            seen.insert(out[i])
        }
        return out
    }

    static func words(_ title: String) -> [String] {
        title.uppercased()
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map { String($0.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }) }
            .filter { !$0.isEmpty }
    }

    static func initials(words: [String], count: Int) -> String {
        var out = String(words.prefix(count).compactMap(\.first))
        if out.count < count, let first = words.first {
            for ch in first.dropFirst() where out.count < count { out.append(ch) }
        }
        while out.count < count { out.append("-") }
        return String(out.prefix(count))
    }

    static func sharedPrefixCount(_ lists: [[String]]) -> Int {
        guard let first = lists.first else { return 0 }
        var n = 0
        while n < first.count, lists.allSatisfy({ $0.count > n && $0[n] == first[n] }) { n += 1 }
        return n
    }
    /// "1ST", "2ND", "3RD", "4TH", "11TH", "12TH", "13TH", "21ST", "112TH".
    public static func ordinal(_ n: Int) -> String {
        let tens = (n / 10) % 10
        let suffix: String
        if tens == 1 { suffix = "TH" } else {
            switch n % 10 {
            case 1: suffix = "ST"
            case 2: suffix = "ND"
            case 3: suffix = "RD"
            default: suffix = "TH"
            }
        }
        return "\(n)\(suffix)"
    }

    /// Zero-padded arcade score. Values wider than `digits` show in full;
    /// a missing score is a row of dashes.
    public static func scoreText(_ score: Int?, metric: Metric, digits: Int = 7) -> String {
        guard let s = score else { return String(repeating: "-", count: digits) }
        switch metric {
        case .tokens:
            let raw = String(max(0, s))
            return raw.count >= digits ? raw : String(repeating: "0", count: digits - raw.count) + raw
        case .tasks:
            // Per-mille shown as a percentage with one decimal: 0875 -> "087.5%".
            let clamped = min(max(s, 0), 1000)
            let whole = clamped / 10, tenth = clamped % 10
            let w = String(whole)
            return String(repeating: "0", count: max(0, 3 - w.count)) + w + ".\(tenth)%"
        case .time:
            let t = max(0, s)
            let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
            func two(_ v: Int) -> String { v < 10 ? "0\(v)" : "\(v)" }
            return "\(two(h)):\(two(m)):\(two(sec))"
        }
    }

    /// Short age label for idle time: "NOW", "45S", "12M", "3H", "2D".
    public static func ageText(since: Date?, now: Date) -> String {
        guard let since else { return "--" }
        let s = max(0, Int(now.timeIntervalSince(since)))
        if s < 5 { return "NOW" }
        if s < 60 { return "\(s)S" }
        if s < 3600 { return "\(s / 60)M" }
        if s < 86_400 { return "\(s / 3600)H" }
        return "\(s / 86_400)D"
    }

    // MARK: Insert coin

    /// Number of droids waiting on the user ("credits" owed).
    public static func waitingCount(_ entries: [Entry]) -> Int {
        entries.reduce(0) { $0 + ($1.status == .waiting ? 1 : 0) }
    }

    /// The attract line under the table.
    public enum Credit: Equatable, Sendable {
        /// Droids waiting on you: the machine has credits to play.
        case needsYou(Int)
        /// Droids at work and none waiting.
        case playing(Int)
        /// Nobody is working or waiting: the cabinet is in attract mode.
        case insertCoin

        public var text: String {
            switch self {
            case .needsYou(let n): return n == 1 ? "1 CREDIT · NEEDS YOU" : "\(n) CREDITS · NEED YOU"
            case .playing(let n): return n == 1 ? "1 PLAYER UP" : "\(n) PLAYERS UP"
            case .insertCoin: return "INSERT COIN"
            }
        }
    }

    public static func credit(_ entries: [Entry]) -> Credit {
        let waiting = waitingCount(entries)
        if waiting > 0 { return .needsYou(waiting) }
        let working = entries.reduce(0) { $0 + ($1.status == .working ? 1 : 0) }
        return working > 0 ? .playing(working) : .insertCoin
    }

    /// Tokens when any droid reports them, otherwise time on the clock, which every droid has.
    public static func defaultMetric(_ entries: [Entry]) -> Metric {
        entries.contains { ($0.tokens ?? 0) > 0 } ? .tokens : .time
    }

    // MARK: Marquee

    /// Left edges of items laid end to end with `gap` after each, and the length of one full lap.
    public static func marquee(widths: [Double], gap: Double) -> (starts: [Double], cycle: Double) {
        var x = 0.0
        var starts: [Double] = []
        starts.reserveCapacity(widths.count)
        for w in widths {
            starts.append(x)
            x += max(0, w) + gap
        }
        return (starts, x)
    }

    /// How far the marquee has travelled, wrapped to one lap.
    public static func marqueeOffset(elapsed: Double, speed: Double, cycle: Double) -> Double {
        guard cycle > 0, speed > 0 else { return 0 }
        return (max(0, elapsed) * speed).truncatingRemainder(dividingBy: cycle)
    }

    // MARK: Fitting

    public struct Table: Equatable, Sendable {
        public let columns: Int         // side-by-side tables
        public let rowsPerColumn: Int
        public let visible: Int         // rows drawn in total
        public let overflow: Int        // rows that don't fit ("+N MORE")
    }

    /// Fit `count` rows of `rowHeight` into `height`, spilling into up to
    /// `maxColumns` side-by-side tables, each at least `minColumnWidth` wide.
    /// One row is reserved for the overflow line whenever rows don't fit.
    public static func table(count: Int, width: Double, height: Double, rowHeight: Double,
                             minColumnWidth: Double, maxColumns: Int = 3) -> Table {
        guard count > 0, rowHeight > 0, height >= rowHeight else {
            return Table(columns: 1, rowsPerColumn: 0, visible: 0, overflow: max(0, count))
        }
        let perCol = Int((height / rowHeight).rounded(.down))
        let widthCols = minColumnWidth > 0 ? Int((width / minColumnWidth).rounded(.down)) : 1
        let colsCap = max(1, min(maxColumns, widthCols))
        let needed = Int((Double(count) / Double(perCol)).rounded(.up))
        let cols = max(1, min(colsCap, needed))
        if count <= cols * perCol {
            let rows = Int((Double(count) / Double(cols)).rounded(.up))
            return Table(columns: cols, rowsPerColumn: rows, visible: count, overflow: 0)
        }
        let capacity = max(0, cols * perCol - 1)
        return Table(columns: cols, rowsPerColumn: perCol, visible: capacity, overflow: count - capacity)
    }

    /// How many fixed-width slots fit across a strip after a leading title
    /// block, leaving room for an overflow tag when not all fit.
    public static func stripSlots(count: Int, width: Double, leading: Double,
                                  slotWidth: Double, overflowWidth: Double) -> (visible: Int, overflow: Int) {
        guard count > 0, slotWidth > 0 else { return (0, max(0, count)) }
        let avail = max(0, width - leading)
        let all = Int((avail / slotWidth).rounded(.down))
        if all >= count { return (count, 0) }
        let fit = max(0, Int(((avail - overflowWidth) / slotWidth).rounded(.down)))
        let v = min(fit, count)
        return (v, count - v)
    }
}

// MARK: - Pixel type

public extension HighScoresLayout {
    /// 5x7 arcade bitmap font. Each glyph is 7 rows; bit 4 is the leftmost column.
    static let glyphWidth = 5
    static let glyphHeight = 7

    private static let font: [Character: [UInt8]] = {
        func g(_ rows: String...) -> [UInt8] { rows.map { UInt8($0, radix: 2)! } }
        return [
            "0": g("01110", "10001", "10011", "10101", "11001", "10001", "01110"),
            "1": g("00100", "01100", "00100", "00100", "00100", "00100", "01110"),
            "2": g("01110", "10001", "00001", "00010", "00100", "01000", "11111"),
            "3": g("11111", "00010", "00100", "00010", "00001", "10001", "01110"),
            "4": g("00010", "00110", "01010", "10010", "11111", "00010", "00010"),
            "5": g("11111", "10000", "11110", "00001", "00001", "10001", "01110"),
            "6": g("00110", "01000", "10000", "11110", "10001", "10001", "01110"),
            "7": g("11111", "00001", "00010", "00100", "01000", "01000", "01000"),
            "8": g("01110", "10001", "10001", "01110", "10001", "10001", "01110"),
            "9": g("01110", "10001", "10001", "01111", "00001", "00010", "01100"),
            "A": g("01110", "10001", "10001", "11111", "10001", "10001", "10001"),
            "B": g("11110", "10001", "10001", "11110", "10001", "10001", "11110"),
            "C": g("01110", "10001", "10000", "10000", "10000", "10001", "01110"),
            "D": g("11100", "10010", "10001", "10001", "10001", "10010", "11100"),
            "E": g("11111", "10000", "10000", "11110", "10000", "10000", "11111"),
            "F": g("11111", "10000", "10000", "11110", "10000", "10000", "10000"),
            "G": g("01110", "10001", "10000", "10111", "10001", "10001", "01111"),
            "H": g("10001", "10001", "10001", "11111", "10001", "10001", "10001"),
            "I": g("01110", "00100", "00100", "00100", "00100", "00100", "01110"),
            "J": g("00111", "00010", "00010", "00010", "00010", "10010", "01100"),
            "K": g("10001", "10010", "10100", "11000", "10100", "10010", "10001"),
            "L": g("10000", "10000", "10000", "10000", "10000", "10000", "11111"),
            "M": g("10001", "11011", "10101", "10101", "10001", "10001", "10001"),
            "N": g("10001", "10001", "11001", "10101", "10011", "10001", "10001"),
            "O": g("01110", "10001", "10001", "10001", "10001", "10001", "01110"),
            "P": g("11110", "10001", "10001", "11110", "10000", "10000", "10000"),
            "Q": g("01110", "10001", "10001", "10001", "10101", "10010", "01101"),
            "R": g("11110", "10001", "10001", "11110", "10100", "10010", "10001"),
            "S": g("01111", "10000", "10000", "01110", "00001", "00001", "11110"),
            "T": g("11111", "00100", "00100", "00100", "00100", "00100", "00100"),
            "U": g("10001", "10001", "10001", "10001", "10001", "10001", "01110"),
            "V": g("10001", "10001", "10001", "10001", "10001", "01010", "00100"),
            "W": g("10001", "10001", "10001", "10101", "10101", "10101", "01010"),
            "X": g("10001", "10001", "01010", "00100", "01010", "10001", "10001"),
            "Y": g("10001", "10001", "10001", "01010", "00100", "00100", "00100"),
            "Z": g("11111", "00001", "00010", "00100", "01000", "10000", "11111"),
            " ": g("00000", "00000", "00000", "00000", "00000", "00000", "00000"),
            "-": g("00000", "00000", "00000", "11111", "00000", "00000", "00000"),
            ":": g("00000", "01100", "01100", "00000", "01100", "01100", "00000"),
            ".": g("00000", "00000", "00000", "00000", "00000", "01100", "01100"),
            "%": g("11000", "11001", "00010", "00100", "01000", "10011", "00011"),
            "/": g("00000", "00001", "00010", "00100", "01000", "10000", "00000"),
            "+": g("00000", "00100", "00100", "11111", "00100", "00100", "00000"),
            "?": g("01110", "10001", "00001", "00010", "00100", "00000", "00100"),
        ]
    }()

    /// The 7 rows for a character; lower case maps to upper, unknown to "?".
    static func glyph(_ ch: Character) -> [UInt8] {
        let up = Character(String(ch).uppercased())
        return font[up] ?? font["?"]!
    }

    /// Size in pixel cells of a line of pixel text (1 blank column between glyphs).
    static func pixelCells(_ text: String) -> (columns: Int, rows: Int) {
        let n = text.count
        return (n == 0 ? 0 : n * (glyphWidth + 1) - 1, glyphHeight)
    }

    /// Lit cells (column, row) for a line of pixel text, left to right.
    static func pixelOn(_ text: String) -> [(x: Int, y: Int)] {
        var out: [(x: Int, y: Int)] = []
        for (i, ch) in text.enumerated() {
            let ox = i * (glyphWidth + 1)
            for (y, row) in glyph(ch).enumerated() {
                for x in 0..<glyphWidth where row & (1 << UInt8(glyphWidth - 1 - x)) != 0 {
                    out.append((ox + x, y))
                }
            }
        }
        return out
    }
}
