import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// Pure maths for the Dot Matrix HUD view: a 5x7 LED font, the board geometry that
// places text lines and per-droid meters on a dot grid, and the small timing helpers
// the view uses for its LED-style stepping. Foundation only so it tests on Linux.

public enum DotMatrixStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done

    /// Lower sorts first: the droids that need the user lead the board.
    public var priority: Int {
        switch self {
        case .waiting: 0
        case .error: 1
        case .working: 2
        case .idle: 3
        case .done: 4
        }
    }

    public var shortLabel: String {
        switch self {
        case .working: "RUN"
        case .waiting: "WAIT"
        case .idle: "IDLE"
        case .error: "ERR"
        case .done: "DONE"
        }
    }
}

public enum DotMatrixTone: Hashable, Sendable {
    case text, dim, accent
    case status(DotMatrixStatus)
}

public struct DotMatrixRun: Hashable, Sendable {
    public var text: String
    public var tone: DotMatrixTone
    public init(_ text: String, _ tone: DotMatrixTone = .text) {
        self.text = text
        self.tone = tone
    }
}

// MARK: - Font

public enum DotMatrixFont {
    public static let height = 7
    public static let spaceWidth = 3
    static let fallback: Character = "·"

    // Rows top to bottom; bit 4 is the leftmost column.
    static let rows: [Character: [UInt8]] = [
        "A": [0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        "B": [0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110],
        "C": [0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110],
        "D": [0b11100, 0b10010, 0b10001, 0b10001, 0b10001, 0b10010, 0b11100],
        "E": [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111],
        "F": [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000],
        "G": [0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01111],
        "H": [0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        "I": [0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        "J": [0b00111, 0b00010, 0b00010, 0b00010, 0b00010, 0b10010, 0b01100],
        "K": [0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001],
        "L": [0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111],
        "M": [0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001],
        "N": [0b10001, 0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001],
        "O": [0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        "P": [0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000],
        "Q": [0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101],
        "R": [0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001],
        "S": [0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110],
        "T": [0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100],
        "U": [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        "V": [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100],
        "W": [0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b10101, 0b01010],
        "X": [0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001],
        "Y": [0b10001, 0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100],
        "Z": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111],
        "0": [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        "1": [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        "2": [0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b01000, 0b11111],
        "3": [0b11111, 0b00010, 0b00100, 0b00010, 0b00001, 0b10001, 0b01110],
        "4": [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        "5": [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        "6": [0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110],
        "7": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        "8": [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        "9": [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100],
        ".": [0, 0, 0, 0, 0, 0b01100, 0b01100],
        ",": [0, 0, 0, 0, 0b01100, 0b00100, 0b01000],
        ":": [0, 0b01100, 0b01100, 0, 0b01100, 0b01100, 0],
        ";": [0, 0b01100, 0b01100, 0, 0b01100, 0b00100, 0b01000],
        "'": [0b00100, 0b00100, 0b01000, 0, 0, 0, 0],
        "\"": [0b01010, 0b01010, 0, 0, 0, 0, 0],
        "-": [0, 0, 0, 0b01110, 0, 0, 0],
        "_": [0, 0, 0, 0, 0, 0, 0b11111],
        "=": [0, 0, 0b11111, 0, 0b11111, 0, 0],
        "+": [0, 0b00100, 0b00100, 0b11111, 0b00100, 0b00100, 0],
        "/": [0, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0],
        "\\": [0, 0b10000, 0b01000, 0b00100, 0b00010, 0b00001, 0],
        "?": [0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0, 0b00100],
        "!": [0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0, 0b00100],
        ">": [0b01000, 0b00100, 0b00010, 0b00001, 0b00010, 0b00100, 0b01000],
        "<": [0b00010, 0b00100, 0b01000, 0b10000, 0b01000, 0b00100, 0b00010],
        "(": [0b00010, 0b00100, 0b01000, 0b01000, 0b01000, 0b00100, 0b00010],
        ")": [0b01000, 0b00100, 0b00010, 0b00010, 0b00010, 0b00100, 0b01000],
        "[": [0b01110, 0b01000, 0b01000, 0b01000, 0b01000, 0b01000, 0b01110],
        "]": [0b01110, 0b00010, 0b00010, 0b00010, 0b00010, 0b00010, 0b01110],
        "#": [0b01010, 0b01010, 0b11111, 0b01010, 0b11111, 0b01010, 0b01010],
        "%": [0b11000, 0b11001, 0b00010, 0b00100, 0b01000, 0b10011, 0b00011],
        "&": [0b01100, 0b10010, 0b10100, 0b01000, 0b10101, 0b10010, 0b01101],
        "@": [0b01110, 0b10001, 0b00001, 0b01101, 0b10101, 0b10101, 0b01110],
        "*": [0, 0b00100, 0b10101, 0b01110, 0b10101, 0b00100, 0],
        "·": [0, 0, 0, 0b00100, 0, 0, 0],
        "…": [0, 0, 0, 0, 0, 0, 0b10101],
        "✓": [0, 0b00001, 0b00001, 0b00010, 0b10100, 0b01000, 0],
    ]

    /// Uppercases, strips accents and maps anything the font lacks to a middle dot.
    public static func normalize(_ c: Character) -> Character {
        if c == " " || c.isWhitespace { return " " }
        if rows[c] != nil { return c }
        switch c {
        case "—", "–", "‐": return "-"
        case "‘", "’": return "'"
        case "“", "”": return "\""
        default: break
        }
        let folded = String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).uppercased()
        if let f = folded.first, folded.count == 1, rows[f] != nil { return f }
        return fallback
    }

    /// Column bitmasks for one character (bit 0 is the top row). Digits keep their full
    /// width so counts don't jitter; letters and punctuation are trimmed to their ink.
    public static func columns(_ raw: Character) -> [UInt8] {
        let c = normalize(raw)
        if c == " " { return Array(repeating: 0, count: spaceWidth) }
        let glyph = rows[c] ?? rows[fallback]!
        var cols: [UInt8] = (0..<5).map { col in
            var mask: UInt8 = 0
            for (r, bits) in glyph.enumerated() where bits & (1 << (4 - col)) != 0 {
                mask |= 1 << r
            }
            return mask
        }
        if c.isNumber { return cols }
        while let first = cols.first, first == 0, cols.count > 1 { cols.removeFirst() }
        while let last = cols.last, last == 0, cols.count > 1 { cols.removeLast() }
        return cols
    }

    public static func width(_ c: Character) -> Int { columns(c).count }
}

/// A rendered line of LED text: one bitmask and one tone per column.
public struct DotMatrixText: Equatable, Sendable {
    public private(set) var columns: [UInt8] = []
    public private(set) var tones: [DotMatrixTone] = []
    public var width: Int { columns.count }

    public init(_ runs: [DotMatrixRun]) {
        var first = true
        for run in runs {
            for ch in run.text {
                if !first {
                    columns.append(0)
                    tones.append(run.tone)
                }
                first = false
                for col in DotMatrixFont.columns(ch) {
                    columns.append(col)
                    tones.append(run.tone)
                }
            }
        }
    }

    public func lit(_ x: Int, _ y: Int) -> Bool {
        guard x >= 0, x < columns.count, y >= 0, y < DotMatrixFont.height else { return false }
        return columns[x] & (1 << y) != 0
    }

    public static func width(_ runs: [DotMatrixRun]) -> Int { DotMatrixText(runs).width }

    /// Truncates to `maxColumns`, ending in an ellipsis glyph when anything was cut.
    public static func fit(_ runs: [DotMatrixRun], maxColumns: Int) -> [DotMatrixRun] {
        if width(runs) <= maxColumns { return runs }
        let ellipsis = DotMatrixFont.width("…")
        guard maxColumns >= ellipsis else { return [] }
        var kept: [(Character, DotMatrixTone)] = []
        var used = 0
        outer: for run in runs {
            for ch in run.text {
                let w = DotMatrixFont.width(ch) + (kept.isEmpty ? 0 : 1)
                if used + w + 1 + ellipsis > maxColumns { break outer }
                used += w
                kept.append((ch, run.tone))
            }
        }
        while let last = kept.last, last.0 == " " { kept.removeLast() }
        var out: [DotMatrixRun] = []
        for (ch, tone) in kept {
            if let last = out.last, last.tone == tone {
                out[out.count - 1].text.append(ch)
            } else {
                out.append(DotMatrixRun(String(ch), tone))
            }
        }
        out.append(DotMatrixRun("…", out.last?.tone ?? runs.first?.tone ?? .text))
        return out
    }

    /// Fits `title` into the room left after a suffix that is always kept whole if it can be.
    public static func fit(_ title: [DotMatrixRun], suffix: [DotMatrixRun], maxColumns: Int) -> [DotMatrixRun] {
        let suffixWidth = width(suffix)
        let room = maxColumns - suffixWidth - DotMatrixFont.spaceWidth - 2
        guard room >= 8 else { return fit(title, maxColumns: maxColumns) }
        return fit(title, maxColumns: room) + [DotMatrixRun(" ")] + suffix
    }
}

// MARK: - Board geometry

public struct DotMatrixTextSlot: Equatable, Sendable {
    public let col: Int, row: Int, maxColumns: Int
}

public struct DotMatrixMeter: Equatable, Sendable {
    /// Index into the ordered droid list.
    public let index: Int
    public let col: Int, row: Int, width: Int, height: Int
}

public struct DotMatrixBoard: Equatable, Sendable {
    public let pitch: CGFloat
    public let origin: CGPoint
    public let cols: Int, rows: Int
    public let lines: [DotMatrixTextSlot]
    public let meters: [DotMatrixMeter]
    /// Droids that did not fit on the board.
    public let overflow: Int
    /// Strip: a vertical hairline at the left edge of this column.
    public let dividerCol: Int?
    /// Block: a horizontal hairline at the top edge of this row.
    public let dividerRow: Int?

    public func center(col: Int, row: Int) -> CGPoint {
        CGPoint(x: origin.x + (CGFloat(col) + 0.5) * pitch, y: origin.y + (CGFloat(row) + 0.5) * pitch)
    }

    public func rect(col: Int, row: Int, width: Int, height: Int) -> CGRect {
        CGRect(x: origin.x + CGFloat(col) * pitch, y: origin.y + CGFloat(row) * pitch,
               width: CGFloat(width) * pitch, height: CGFloat(height) * pitch)
    }

    /// The meter under a point, counting the gap column to its right so thin meters are easy to hit.
    public func meterIndex(at p: CGPoint) -> Int? {
        guard pitch > 0 else { return nil }
        let col = Int(((p.x - origin.x) / pitch).rounded(.down))
        let row = Int(((p.y - origin.y) / pitch).rounded(.down))
        for m in meters where col >= m.col && col <= m.col + m.width && row >= m.row && row < m.row + m.height {
            return m.index
        }
        return nil
    }
}

public enum DotMatrixLayout {
    /// Meter shapes tried from roomiest to densest.
    struct Spec { let width: Int, gap: Int, height: Int }

    static func halfStep(_ v: CGFloat) -> CGFloat { (v * 2).rounded(.down) / 2 }

    public static func board(size: CGSize, strip: Bool, count: Int) -> DotMatrixBoard {
        strip ? stripBoard(size: size, count: count) : blockBoard(size: size, count: count)
    }

    static func grid(size: CGSize, pitch: CGFloat) -> (cols: Int, rows: Int, origin: CGPoint) {
        let cols = max(0, Int(size.width / pitch))
        let rows = max(0, Int(size.height / pitch))
        let origin = CGPoint(x: (size.width - CGFloat(cols) * pitch) / 2, y: (size.height - CGFloat(rows) * pitch) / 2)
        return (cols, rows, origin)
    }

    /// One 7-dot text line on the left, meters packed to the right behind a hairline.
    static func stripBoard(size: CGSize, count: Int) -> DotMatrixBoard {
        let pitch = max(3, halfStep(size.height / 9))
        let (cols, rows, origin) = grid(size: size, pitch: pitch)
        let r0 = max(0, (rows - DotMatrixFont.height) / 2)
        let c0 = 1
        let avail = max(0, cols - 2)
        guard count > 0 else {
            return DotMatrixBoard(pitch: pitch, origin: origin, cols: cols, rows: rows,
                                  lines: [DotMatrixTextSlot(col: c0, row: r0, maxColumns: avail)],
                                  meters: [], overflow: 0, dividerCol: nil, dividerRow: nil)
        }
        let budget = avail / 2
        let specs = [Spec(width: 2, gap: 1, height: 7), Spec(width: 1, gap: 1, height: 7), Spec(width: 1, gap: 1, height: 3)]
        var chosen = specs[specs.count - 1]
        var shown = count
        for spec in specs {
            let tiers = spec.height == 7 ? 1 : 2
            let perTier = (count + tiers - 1) / tiers
            if perTier * (spec.width + spec.gap) - spec.gap <= budget {
                chosen = spec
                break
            }
            if spec.height == 3 {
                let perTierMax = max(0, (budget + spec.gap) / (spec.width + spec.gap))
                shown = min(count, perTierMax * tiers)
            }
        }
        let tiers = chosen.height == 7 ? 1 : 2
        let perTier = (shown + tiers - 1) / tiers
        let regionWidth = max(0, perTier * (chosen.width + chosen.gap) - chosen.gap)
        let regionStart = c0 + avail - regionWidth
        var meters: [DotMatrixMeter] = []
        for i in 0..<shown {
            meters.append(DotMatrixMeter(index: i,
                                         col: regionStart + (i / tiers) * (chosen.width + chosen.gap),
                                         row: r0 + (i % tiers) * (chosen.height + 1),
                                         width: chosen.width, height: chosen.height))
        }
        let divider = regionStart - 2
        return DotMatrixBoard(pitch: pitch, origin: origin, cols: cols, rows: rows,
                              lines: [DotMatrixTextSlot(col: c0, row: r0, maxColumns: max(0, divider - 1 - c0))],
                              meters: meters, overflow: count - shown, dividerCol: divider, dividerRow: nil)
    }

    /// Text lines across the top, a hairline, then bands of meters filling the rest.
    static func blockBoard(size: CGSize, count: Int) -> DotMatrixBoard {
        let pitch = min(9, max(3.5, halfStep(min(size.width / 64, size.height / 36))))
        let (cols, rows, origin) = grid(size: size, pitch: pitch)
        let c0 = 1
        let avail = max(0, cols - 2)
        // Tall meters first, so a roomy board fills its field instead of leaving it dark.
        let specs = [Spec(width: 3, gap: 2, height: 14), Spec(width: 2, gap: 1, height: 14),
                     Spec(width: 3, gap: 2, height: 7), Spec(width: 2, gap: 1, height: 7),
                     Spec(width: 1, gap: 1, height: 7), Spec(width: 1, gap: 1, height: 3)]

        func attempt(lineCount: Int) -> DotMatrixBoard? {
            let lines = (0..<lineCount).map { DotMatrixTextSlot(col: c0, row: 1 + $0 * 9, maxColumns: avail) }
            let lastEnd = lineCount == 0 ? -1 : 1 + (lineCount - 1) * 9 + DotMatrixFont.height - 1
            guard count > 0 else {
                return DotMatrixBoard(pitch: pitch, origin: origin, cols: cols, rows: rows, lines: lines,
                                      meters: [], overflow: 0, dividerCol: nil, dividerRow: nil)
            }
            let dividerRow = lastEnd + 2
            let fieldTop = lastEnd + 3
            let fieldRows = rows - 1 - fieldTop
            var best: (Spec, Int, Int, Int)?   // spec, bands, perBand, capacity
            for spec in specs {
                let gapRows = spec.height >= 7 ? 2 : 1
                let bands = max(0, (fieldRows + gapRows) / (spec.height + gapRows))
                let perBand = max(0, (avail + spec.gap) / (spec.width + spec.gap))
                let capacity = bands * perBand
                if capacity == 0 { continue }
                best = (spec, bands, perBand, capacity)
                if capacity >= count { break }
            }
            guard let (spec, _, perBand, capacity) = best else { return nil }
            let shown = min(count, capacity)
            let gapRows = spec.height >= 7 ? 2 : 1
            let meters = (0..<shown).map { i in
                DotMatrixMeter(index: i, col: c0 + (i % perBand) * (spec.width + spec.gap),
                               row: fieldTop + (i / perBand) * (spec.height + gapRows),
                               width: spec.width, height: spec.height)
            }
            return DotMatrixBoard(pitch: pitch, origin: origin, cols: cols, rows: rows, lines: lines,
                                  meters: meters, overflow: count - shown, dividerCol: nil, dividerRow: dividerRow)
        }

        let preferred = rows >= 30 ? 2 : (rows >= 9 ? 1 : 0)
        for lineCount in stride(from: preferred, through: 0, by: -1) {
            if let b = attempt(lineCount: lineCount) { return b }
        }
        return DotMatrixBoard(pitch: pitch, origin: origin, cols: cols, rows: rows, lines: [], meters: [],
                              overflow: count, dividerCol: nil, dividerRow: nil)
    }

    // MARK: Meters

    /// How many bar dots to light (0...dots). Progress wins; otherwise age on a log scale,
    /// so a two-minute droid shows one dot and an all-day droid fills the column.
    public static func level(status: DotMatrixStatus, progress: Double?, startedAt: Date?, now: Date, dots: Int) -> Int {
        guard dots > 0 else { return 0 }
        if status == .done { return dots }
        if let p = progress {
            let clamped = min(1, max(0, p))
            if clamped == 0 { return 0 }
            return min(dots, max(1, Int((clamped * Double(dots)).rounded(.up))))
        }
        guard let start = startedAt else { return 1 }
        let minutes = max(0, now.timeIntervalSince(start)) / 60
        let thresholds: [Double] = [2, 8, 30, 120, 480]
        let steps = 1 + thresholds.filter { minutes >= $0 }.count   // 1...6
        return min(dots, max(1, Int((Double(steps) * Double(dots) / 6).rounded(.up))))
    }

    /// Quiet for 15 minutes while still open: the view dims its lit dots.
    public static func isStale(status: DotMatrixStatus, lastActivity: Date?, now: Date) -> Bool {
        guard status != .done, let last = lastActivity else { return false }
        return now.timeIntervalSince(last) > 15 * 60
    }

    /// Working droids step one bright dot up their column, one trip per 2.8s.
    public static let scanPeriod: TimeInterval = 2.8

    public static func scanDot(now: Date, seed: Int, dots: Int) -> Int {
        guard dots > 0 else { return 0 }
        let offset = Double(abs(seed) % 28) / 10
        let t = (now.timeIntervalSinceReferenceDate + offset) / scanPeriod
        let phase = t - t.rounded(.down)
        return min(dots - 1, Int(phase * Double(dots)))
    }

    /// A stable per-droid number (Swift's hashValue changes per launch).
    public static func seed(_ id: String) -> Int {
        id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fff_ffff }
    }

    public static func ageLabel(since: Date?, now: Date) -> String {
        guard let since else { return "--" }
        let s = max(0, now.timeIntervalSince(since))
        if s < 60 { return "NOW" }
        if s < 3600 { return "\(Int(s / 60))M" }
        if s < 86400 { return "\(Int(s / 3600))H" }
        return "\(Int(s / 86400))D"
    }

    /// Board order: by status priority, then oldest first, then input order.
    public static func order(statuses: [DotMatrixStatus], startedAt: [Date?]) -> [Int] {
        statuses.indices.sorted { a, b in
            let pa = statuses[a].priority, pb = statuses[b].priority
            if pa != pb { return pa < pb }
            let sa = a < startedAt.count ? startedAt[a] : nil
            let sb = b < startedAt.count ? startedAt[b] : nil
            switch (sa, sb) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a < b
            }
        }
    }

    // MARK: Messages

    public static func headline(counts: [DotMatrixStatus: Int], total: Int) -> [DotMatrixRun] {
        let waiting = counts[.waiting] ?? 0, errors = counts[.error] ?? 0, working = counts[.working] ?? 0
        if total == 0 { return [DotMatrixRun("NO DROIDS", .dim)] }
        if waiting > 0 { return [DotMatrixRun("\(waiting) NEED YOU", .accent)] }
        if errors > 0 { return [DotMatrixRun("\(errors) " + (errors == 1 ? "ERROR" : "ERRORS"), .status(.error))] }
        if working > 0 { return [DotMatrixRun("\(working) WORKING", .text)] }
        return [DotMatrixRun("ALL QUIET", .dim)]
    }

    public static func tallySegments(counts: [DotMatrixStatus: Int]) -> [[DotMatrixRun]] {
        let order: [DotMatrixStatus] = [.waiting, .error, .working, .idle, .done]
        return order.compactMap { s in
            guard let n = counts[s], n > 0 else { return nil }
            let tone: DotMatrixTone = switch s {
            case .waiting: .accent
            case .error, .working: .status(s)
            case .idle, .done: .text
            }
            return [DotMatrixRun("\(n)", tone), DotMatrixRun(" " + s.shortLabel, .dim)]
        }
    }

    /// Greedily packs segments into pages no wider than `maxColumns`, joined by " · ".
    /// A segment too wide for a page on its own is truncated.
    public static func pack(_ segments: [[DotMatrixRun]], maxColumns: Int) -> [[DotMatrixRun]] {
        let sep = [DotMatrixRun(" · ", .dim)]
        var pages: [[DotMatrixRun]] = []
        var current: [DotMatrixRun] = []
        for seg in segments {
            if current.isEmpty {
                current = seg
            } else if DotMatrixText.width(current + sep + seg) <= maxColumns {
                current += sep + seg
            } else {
                pages.append(DotMatrixText.fit(current, maxColumns: maxColumns))
                current = seg
            }
        }
        if !current.isEmpty { pages.append(DotMatrixText.fit(current, maxColumns: maxColumns)) }
        return pages
    }

    // MARK: Paging

    public static let pagePeriod: TimeInterval = 6
    public static let wipeDuration: TimeInterval = 0.4

    public static func pageIndex(now: Date, pages: Int) -> Int {
        guard pages > 1 else { return 0 }
        return Int((now.timeIntervalSinceReferenceDate / pagePeriod).rounded(.down)) % pages
    }

    /// Columns revealed so far on a new page: a left-to-right wipe over `wipeDuration`.
    public static func revealedColumns(now: Date, width: Int) -> Int {
        let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: pagePeriod)
        if t >= wipeDuration { return width }
        return Int((t / wipeDuration * Double(width)).rounded(.down))
    }
}
