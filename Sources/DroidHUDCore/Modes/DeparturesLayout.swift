import Foundation

// Pure maths for the Departures view: a split-flap board where every droid is a
// flight. Nothing here knows about SwiftUI, so it builds and tests on Linux.

/// Mirrors the HUD's `ModeStatus` raw values (that type lives in the app target).
public enum DepartureStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done

    /// Board order: gate calls first, departed flights last.
    var rank: Int {
        switch self {
        case .waiting: return 0
        case .working: return 1
        case .idle: return 2
        case .error: return 3
        case .done: return 4
        }
    }
}

/// One droid, as the board needs it.
public struct DepartureInput: Hashable, Sendable {
    public var id: String
    public var title: String
    public var status: DepartureStatus
    public var machine: String?
    public var startedAt: Date?
    public var lastActivity: Date?
    public var progress: Double?

    public init(id: String, title: String, status: DepartureStatus, machine: String? = nil,
                startedAt: Date? = nil, lastActivity: Date? = nil, progress: Double? = nil) {
        self.id = id; self.title = title; self.status = status; self.machine = machine
        self.startedAt = startedAt; self.lastActivity = lastActivity; self.progress = progress
    }
}

/// One line of the board. Every text field is already uppercase and limited to
/// characters the flaps can show.
public struct DepartureRow: Hashable, Sendable, Identifiable {
    public var id: String
    public var status: DepartureStatus
    /// Working, but nothing has happened for `DeparturesBoard.delayAfter`.
    public var delayed: Bool
    public var time: String
    public var flight: String
    public var destination: String
    public var gate: String
    public var remark: String
    public var progress: Double?
    /// The status wording alternates between two phrases on gate calls, flapping every page.
    public var statusPhrases: [String]
    public var shortPhrases: [String]

    public func statusText(width: Int, phase: Int) -> String {
        let list = width >= DeparturesBoard.statusLongWidth ? statusPhrases : shortPhrases
        return list[((phase % list.count) + list.count) % list.count]
    }
}

public enum DepartureColumn: String, CaseIterable, Sendable {
    case time, flight, destination, gate, status, remark

    public var heading: String {
        switch self {
        case .time: return "TIME"
        case .flight: return "FLIGHT"
        case .destination: return "DESTINATION"
        case .gate: return "GATE"
        case .status: return "STATUS"
        case .remark: return "REMARK"
        }
    }
}

/// A column placed on the character grid.
public struct DepartureColumnSpec: Hashable, Sendable {
    public var column: DepartureColumn
    /// First character cell.
    public var start: Int
    public var width: Int
}

/// How a strip lays out its single row of flights.
public struct DepartureStripLayout: Hashable, Sendable {
    public var perPage: Int
    public var showTime: Bool
    public var destinationWidth: Int
    public var statusWidth: Int
    /// Blank cells between two flights.
    public var gap: Int

    public var segmentWidth: Int { (showTime ? 6 : 0) + destinationWidth + 1 + statusWidth }
    /// Where each part starts inside a segment.
    public var destinationStart: Int { showTime ? 6 : 0 }
    public var statusStart: Int { destinationStart + destinationWidth + 1 }
    public func segmentStart(_ i: Int) -> Int { i * (segmentWidth + gap) }
}

public enum DeparturesBoard {
    public static let statusLongWidth = 9
    public static let statusShortWidth = 4
    /// A working droid with no activity for this long shows as DELAYED.
    public static let delayAfter: TimeInterval = 10 * 60
    /// The board changes page (and refreshes times) on multiples of this. It divides 60, so
    /// the clock's minute flip lands on a page boundary too.
    public static let pagePeriod: TimeInterval = 10

    // MARK: Rows

    public static func rows(_ inputs: [DepartureInput], now: Date, timeZone: TimeZone = .current) -> [DepartureRow] {
        inputs.sorted(by: boardOrder).map { row($0, now: now, timeZone: timeZone) }
    }

    static func boardOrder(_ a: DepartureInput, _ b: DepartureInput) -> Bool {
        if a.status.rank != b.status.rank { return a.status.rank < b.status.rank }
        switch (a.startedAt, b.startedAt) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.id < b.id
        }
    }

    public static func row(_ d: DepartureInput, now: Date, timeZone: TimeZone = .current) -> DepartureRow {
        let delayed = d.status == .working && d.lastActivity.map { now.timeIntervalSince($0) >= delayAfter } == true
        let long: [String]
        let short: [String]
        switch d.status {
        case .waiting: long = ["GATE CALL", "NEEDS YOU"]; short = ["CALL", "YOU"]
        case .working where delayed: long = ["DELAYED"]; short = ["DLYD"]
        case .working: long = ["BOARDING"]; short = ["BRDG"]
        case .idle: long = ["HOLDING"]; short = ["HOLD"]
        case .error: long = ["CANCELLED"]; short = ["CNCL"]
        case .done: long = ["DEPARTED"]; short = ["GONE"]
        }
        let machine = d.machine.map(sanitize).flatMap { $0.isEmpty ? nil : $0 }
        let title = sanitize(d.title)
        return DepartureRow(
            id: d.id, status: d.status, delayed: delayed,
            time: d.startedAt.map { clock($0, timeZone: timeZone) } ?? "--:--",
            flight: flightCode(d.id),
            destination: title.isEmpty ? "UNTITLED" : title,
            gate: machine ?? "CLOUD",
            remark: remark(d, now: now),
            progress: d.progress.map { min(max($0, 0), 1) },
            statusPhrases: long, shortPhrases: short)
    }

    static func remark(_ d: DepartureInput, now: Date) -> String {
        if d.status == .working, let p = d.progress {
            let pct = p >= 1 ? 100 : min(99, max(0, Int((p * 100).rounded(.down))))
            return "\(pct)%"
        }
        let since = d.status == .working ? (d.startedAt ?? d.lastActivity) : (d.lastActivity ?? d.startedAt)
        guard let since else { return "" }
        return age(now.timeIntervalSince(since))
    }

    /// Fits in four cells: NOW, 12M, 3H05, 2D.
    public static func age(_ seconds: TimeInterval) -> String {
        let m = Int(max(0, seconds) / 60)
        if m < 1 { return "NOW" }
        if m < 60 { return "\(m)M" }
        let h = m / 60
        if h < 10 { return "\(h)H" + String(format: "%02d", m % 60) }
        if h < 48 { return "\(h)H" }
        return "\(h / 24)D"
    }

    public static func clock(_ date: Date, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// A stable, flight-like code from the droid id: "DR" plus four digits.
    public static func flightCode(_ id: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return "DR" + String(format: "%04d", Int(h % 10_000))
    }

    /// Uppercase, accents folded, and anything the flaps can't show turned into a space.
    public static func sanitize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).uppercased()
        var out = ""
        var lastSpace = true
        for ch in folded {
            let c: Character = SplitFlap.index[ch] != nil ? ch : " "
            if c == " " { if !lastSpace { out.append(" ") }; lastSpace = true } else { out.append(c); lastSpace = false }
        }
        while out.last == " " { out.removeLast() }
        return out
    }

    /// Pads or truncates to exactly `width` cells. Truncation ends in "…" so it reads as cut.
    public static func fit(_ s: String, _ width: Int) -> String {
        guard width > 0 else { return "" }
        if s.count <= width { return s + String(repeating: " ", count: width - s.count) }
        if width == 1 { return "…" }
        var head = String(s.prefix(width - 1))
        while head.last == " " { head.removeLast() }
        return fit(head + "…", width)
    }

    /// Right-aligns inside `width` cells (times and remarks read better flush right).
    public static func fitRight(_ s: String, _ width: Int) -> String {
        s.count >= width ? fit(s, width) : String(repeating: " ", count: width - s.count) + s
    }

    // MARK: Board geometry

    /// Columns for a board `totalChars` cells wide, dropping the least useful ones first.
    public static func columns(totalChars: Int) -> [DepartureColumnSpec] {
        let L = statusLongWidth, S = statusShortWidth
        let options: [[(DepartureColumn, Int)]] = [
            [(.time, 5), (.flight, 6), (.destination, 0), (.gate, 8), (.status, L), (.remark, 4)],
            [(.time, 5), (.flight, 6), (.destination, 0), (.gate, 6), (.status, L), (.remark, 4)],
            [(.time, 5), (.destination, 0), (.gate, 6), (.status, L), (.remark, 4)],
            [(.time, 5), (.destination, 0), (.status, L), (.remark, 4)],
            [(.time, 5), (.destination, 0), (.status, L)],
            [(.time, 5), (.destination, 0), (.status, S)],
            [(.destination, 0), (.status, S)],
        ]
        let minDest = 10
        for (i, cols) in options.enumerated() {
            let fixed = cols.reduce(0) { $0 + $1.1 } + (cols.count - 1)
            // A narrow board would rather lose the time than squeeze titles below 14 cells.
            let need = fixed + (i < 2 ? 16 : (i == 5 ? 14 : minDest))
            if totalChars >= need || i == options.count - 1 {
                let dest = max(1, totalChars - fixed)
                var x = 0
                return cols.map { col, w in
                    let width = col == .destination ? dest : w
                    defer { x += width + 1 }
                    return DepartureColumnSpec(column: col, start: x, width: width)
                }
            }
        }
        return []
    }

    public static func strip(totalChars: Int) -> DepartureStripLayout {
        let gap = 3
        if totalChars < 6 + 10 + 1 + statusLongWidth {
            let dest = max(1, totalChars - 1 - statusShortWidth)
            return DepartureStripLayout(perPage: 1, showTime: false, destinationWidth: dest, statusWidth: statusShortWidth, gap: gap)
        }
        let minSeg = 6 + 10 + 1 + statusLongWidth
        let perPage = max(1, (totalChars + gap) / (minSeg + gap))
        let room = (totalChars + gap) / perPage - gap
        let dest = min(26, room - 6 - 1 - statusLongWidth)
        return DepartureStripLayout(perPage: perPage, showTime: true, destinationWidth: dest, statusWidth: statusLongWidth, gap: gap)
    }

    public static func pageCount(items: Int, perPage: Int) -> Int {
        guard perPage > 0, items > 0 else { return 1 }
        return (items + perPage - 1) / perPage
    }

    /// Rows to put on each page so pages share the rows evenly (24 rows in 19 slots: 12 and 12, not 19 and 5).
    /// The page count stays `pageCount(items:perPage: capacity)`.
    public static func balancedPerPage(items: Int, capacity: Int) -> Int {
        guard capacity > 0, items > 0 else { return max(0, capacity) }
        let pages = pageCount(items: items, perPage: capacity)
        return (items + pages - 1) / pages
    }

    /// Which page shows at `now`. Every board on screen flips together.
    public static func page(at now: Date, pages: Int) -> Int {
        guard pages > 1 else { return 0 }
        return Int((now.timeIntervalSince1970 / pagePeriod).rounded(.down)) % pages
    }

    /// Times only advance on page boundaries, so every change lands while the board is flipping.
    public static func tick(_ now: Date) -> Date {
        Date(timeIntervalSince1970: (now.timeIntervalSince1970 / pagePeriod).rounded(.down) * pagePeriod)
    }

    /// The row under `y`, given where rows start and how tall each one is.
    public static func rowIndex(atY y: CGFloat, top: CGFloat, rowHeight: CGFloat, count: Int) -> Int? {
        guard rowHeight > 0, y >= top else { return nil }
        let i = Int((y - top) / rowHeight)
        return i < count ? i : nil
    }

    /// The strip segment under `x`, or nil over a gap.
    public static func segmentIndex(atX x: CGFloat, left: CGFloat, cell: CGFloat, layout: DepartureStripLayout, count: Int) -> Int? {
        guard cell > 0, x >= left else { return nil }
        let c = Int((x - left) / cell)
        let stride = layout.segmentWidth + layout.gap
        let i = c / stride
        guard i < count, c - i * stride < layout.segmentWidth else { return nil }
        return i
    }

    /// When the board next needs a frame: 30 fps while flaps move or around a page boundary,
    /// otherwise not until the next boundary.
    public static func nextFrame(after t: Date, busyUntil: Date, window: TimeInterval = 1.6, fps: Double = 30) -> Date {
        let frame = 1 / fps
        if t < busyUntil { return t.addingTimeInterval(frame) }
        let s = t.timeIntervalSince1970
        let k = (s / pagePeriod).rounded(.down)
        if s < k * pagePeriod + window { return t.addingTimeInterval(frame) }
        return Date(timeIntervalSince1970: (k + 1) * pagePeriod)
    }
}

// MARK: Split flaps

/// One character cell mid-flip. `phase` runs 0→1 while the flap falls from `current` to `next`.
public struct FlapGlyph: Hashable, Sendable {
    public var current: Character
    public var next: Character
    public var phase: Double
    public var isMoving: Bool { current != next }
}

public enum SplitFlap {
    /// The drum order on each flap unit.
    public static let alphabet: [Character] = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:.-+%/#&'")
    static let index: [Character: Int] = Dictionary(uniqueKeysWithValues: alphabet.enumerated().map { ($1, $0) })
    /// One flap.
    public static let step: TimeInterval = 0.05
    /// Delay between neighbouring cells, so a change ripples left to right.
    public static let stagger: TimeInterval = 0.012
    /// A real drum spins through every letter; capping it keeps each change under half a second.
    public static let maxFlaps = 8
    /// Keeps a long title from taking longer than the page window to settle.
    static let maxStaggerCells = 60

    /// The characters a cell shows on its way from `from` to `to`, ending with `to`.
    public static func flaps(from: Character, to: Character) -> [Character] {
        guard from != to else { return [] }
        guard let f = index[from], let t = index[to] else { return [to] }
        let n = alphabet.count
        let steps = min((t - f + n) % n, maxFlaps)
        return (0..<steps).map { alphabet[(t - steps + 1 + $0 + n) % n] }
    }

    public static func glyph(from: Character, to: Character, elapsed: TimeInterval, cell: Int) -> FlapGlyph {
        let seq = flaps(from: from, to: to)
        guard !seq.isEmpty else { return FlapGlyph(current: to, next: to, phase: 0) }
        let t = elapsed - Double(min(cell, maxStaggerCells)) * stagger
        if t <= 0 { return FlapGlyph(current: from, next: seq[0], phase: 0) }
        let k = Int(t / step)
        if k >= seq.count { return FlapGlyph(current: to, next: to, phase: 0) }
        return FlapGlyph(current: k == 0 ? from : seq[k - 1], next: seq[k], phase: (t - Double(k) * step) / step)
    }

    /// How long until every cell of a `from` → `to` change has settled.
    public static func duration(from: String, to: String) -> TimeInterval {
        let a = Array(from), b = Array(to)
        var longest: TimeInterval = 0
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : " ", y = i < b.count ? b[i] : " "
            let n = flaps(from: x, to: y).count
            if n > 0 { longest = max(longest, Double(min(i, maxStaggerCells)) * stagger + Double(n) * step) }
        }
        return longest
    }
}

/// Remembers what each board cell last showed, so a change can flip from the old text.
/// A reference type on purpose: the view feeds it during drawing without triggering updates.
public final class SplitFlapMemory: @unchecked Sendable {
    struct Cell { var from: [Character]; var to: [Character]; var changedAt: Date }
    private var cells: [String: Cell] = [:]
    private let lock = NSLock()
    public private(set) var busyUntil = Date.distantPast

    public init() {}

    /// Records `text` for `key`. Only a change flips; a new key shows its text at once, so the board
    /// opens settled (and static renders are legible). With `animate` false the cell jumps straight to the text.
    public func set(_ key: String, _ text: String, now: Date, animate: Bool = true) {
        lock.lock(); defer { lock.unlock() }
        let to = Array(text)
        if let old = cells[key], old.to == to { return }
        guard animate, let old = cells[key] else { cells[key] = Cell(from: to, to: to, changedAt: now); return }
        let from = shown(old, now: now)
        cells[key] = Cell(from: from, to: to, changedAt: now)
        let end = now.addingTimeInterval(SplitFlap.duration(from: String(from), to: text))
        if end > busyUntil { busyUntil = end }
    }

    public func glyphs(_ key: String, now: Date) -> [FlapGlyph] {
        lock.lock(); defer { lock.unlock() }
        guard let c = cells[key] else { return [] }
        return Self.glyphs(c, now: now)
    }

    public func isBusy(at now: Date) -> Bool { now < busyUntil }

    /// Drops cells no longer on the board so the memory doesn't grow without bound.
    public func retain(_ keys: Set<String>) {
        lock.lock(); defer { lock.unlock() }
        cells = cells.filter { keys.contains($0.key) }
    }

    public var count: Int { lock.lock(); defer { lock.unlock() }; return cells.count }

    static func glyphs(_ c: Cell, now: Date) -> [FlapGlyph] {
        let elapsed = now.timeIntervalSince(c.changedAt)
        return (0..<c.to.count).map { i in
            SplitFlap.glyph(from: i < c.from.count ? c.from[i] : " ", to: c.to[i], elapsed: elapsed, cell: i)
        }
    }

    /// What the cell shows right now, so an interrupted flip carries on from where it was.
    private func shown(_ c: Cell, now: Date) -> [Character] {
        Self.glyphs(c, now: now).map(\.current)
    }
}
