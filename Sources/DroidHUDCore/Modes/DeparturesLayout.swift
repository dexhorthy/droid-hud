import Foundation

// Pure maths for the Departures view: a split-flap board where every droid is a flight.
// Nothing here knows about SwiftUI, so it builds and tests on Linux.
//
// What the board encodes (and nothing else):
// - A row is one droid on one line. Its destination is the droid's title in capitals (the board's
//   genre), with a prefix the fleet shares ("Mac views: ") stripped, cut at the tail when too long.
// - The section a row sits in is its state, most urgent first: GATE CALL (it needs you), CANCELLED
//   (errored), DELAYED (working, but quiet for 30 minutes: stalled), IN FLIGHT (working). An empty
//   section is not drawn. Only IN FLIGHT ever pages, and only when the rows don't fit.
// - Parked (idle) and landed (done) droids are not rows: they are counted on one quiet line,
//   and a zero count is left out.
// - The right-hand time is real: how long the droid has been in its current state.
// - The gate column, when there is room for it, is the droid's workstream.

/// Mirrors the HUD's `ModeStatus` raw values (that type lives in the app target).
public enum DepartureStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done
}

/// One droid, as the board needs it.
public struct DepartureInput: Hashable, Sendable {
    public var id: String
    public var title: String
    public var status: DepartureStatus
    public var workstream: String?
    public var startedAt: Date?
    public var lastActivity: Date?

    public init(id: String, title: String, status: DepartureStatus, workstream: String? = nil,
                startedAt: Date? = nil, lastActivity: Date? = nil) {
        self.id = id; self.title = title; self.status = status; self.workstream = workstream
        self.startedAt = startedAt; self.lastActivity = lastActivity
    }
}

/// The board section a flight is listed under.
public enum DepartureSection: Int, CaseIterable, Hashable, Sendable {
    case gateCall, cancelled, delayed, inFlight

    public var title: String {
        switch self {
        case .gateCall: return "GATE CALL"
        case .inFlight: return "IN FLIGHT"
        case .delayed: return "DELAYED"
        case .cancelled: return "CANCELLED"
        }
    }
}

/// One flight on the board.
public struct DepartureRow: Hashable, Sendable, Identifiable {
    public var id: String
    public var section: DepartureSection
    /// Capitals, limited to characters the flaps can show.
    public var destination: String
    /// The workstream, or "" when the droid has none.
    public var gate: String
    /// Time in the current state: "now", "12m", "3h05", "2d".
    public var age: String
}

/// One section of the board and its flights, in board order.
public struct DepartureBlock: Hashable, Sendable {
    public var section: DepartureSection
    public var rows: [DepartureRow]
}

/// Everything the board shows, before it is cut into pages.
public struct DepartureBoardModel: Hashable, Sendable {
    public var sections: [DepartureBlock]
    public var parked: Int
    public var landed: Int

    public var gateCalls: Int { sections.first { $0.section == .gateCall }?.rows.count ?? 0 }
    public var rowCount: Int { sections.reduce(0) { $0 + $1.rows.count } }
    public var allRows: [DepartureRow] { sections.flatMap(\.rows) }

    /// "14 parked · 2 landed", leaving out zeros; nil when there is nothing to say.
    public var restLine: String? {
        var parts: [String] = []
        if parked > 0 { parts.append("\(parked) parked") }
        if landed > 0 { parts.append("\(landed) landed") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// One line of a page: a section heading, a flight, or the parked/landed line.
public enum DepartureLine: Hashable, Sendable {
    /// `continued` marks a section carried over from the previous page.
    case heading(DepartureSection, count: Int, continued: Bool)
    case flight(DepartureRow)
    case rest(String)
    /// In-flight droids left off a board too full to page them usefully.
    case more(Int)

    public var rowID: String? {
        if case let .flight(r) = self { return r.id }
        return nil
    }
}

/// How a strip lays out its single row of flights.
public struct DepartureStripLayout: Hashable, Sendable {
    public var perPage: Int
    public var destinationWidth: Int
    public var statusWidth: Int
    /// Blank cells between two flights.
    public var gap: Int

    public var segmentWidth: Int { statusWidth + 1 + destinationWidth + 1 + DeparturesBoard.ageWidth }
    public var destinationStart: Int { statusWidth + 1 }
    public var ageStart: Int { destinationStart + destinationWidth + 1 }
    public func segmentStart(_ i: Int) -> Int { i * (segmentWidth + gap) }
}

public enum DeparturesBoard {
    public static let statusWidth = 9
    public static let ageWidth = 4
    /// A working droid with no activity for this long is DELAYED. Builds and long thinks routinely run
    /// ten minutes or more, so a shorter threshold would flag healthy droids.
    public static let delayAfter: TimeInterval = 30 * 60
    /// The board changes page (and refreshes times) on multiples of this, and only when the
    /// flights don't fit on one page. It divides 60, so the clock's minute flip lands on a boundary too.
    public static let pagePeriod: TimeInterval = 10
    /// Titles shorter than this after stripping keep their prefix, so a row never reads as one word of context.
    static let minStrippedTitle = 6
    static let minPagedRows = 4

    // MARK: Model

    public static func model(_ inputs: [DepartureInput], now: Date) -> DepartureBoardModel {
        let titles = destinations(inputs.map(\.title))
        var buckets: [DepartureSection: [(DepartureInput, DepartureRow)]] = [:]
        var parked = 0, landed = 0
        for (d, title) in zip(inputs, titles) {
            let section: DepartureSection
            let since: Date?
            switch d.status {
            case .idle: parked += 1; continue
            case .done: landed += 1; continue
            case .waiting: section = .gateCall; since = d.lastActivity ?? d.startedAt
            case .error: section = .cancelled; since = d.lastActivity ?? d.startedAt
            case .working:
                if let last = d.lastActivity, now.timeIntervalSince(last) >= delayAfter {
                    section = .delayed; since = last
                } else {
                    section = .inFlight; since = d.startedAt ?? d.lastActivity
                }
            }
            let row = DepartureRow(id: d.id, section: section, destination: title,
                                   gate: d.workstream.map(sanitize) ?? "",
                                   age: since.map { age(now.timeIntervalSince($0)) } ?? "")
            buckets[section, default: []].append((d, row))
        }
        let sections = DepartureSection.allCases.compactMap { s -> DepartureBlock? in
            guard let list = buckets[s], !list.isEmpty else { return nil }
            return DepartureBlock(section: s, rows: list.sorted { order($0.0, $1.0, section: s) }.map(\.1))
        }
        return DepartureBoardModel(sections: sections, parked: parked, landed: landed)
    }

    /// Gate calls longest-waiting first; everything else oldest flight first, then by id.
    static func order(_ a: DepartureInput, _ b: DepartureInput, section: DepartureSection) -> Bool {
        let ka = section == .inFlight ? a.startedAt : (a.lastActivity ?? a.startedAt)
        let kb = section == .inFlight ? b.startedAt : (b.lastActivity ?? b.startedAt)
        switch (ka, kb) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.id < b.id
        }
    }

    /// Titles as destinations: sanitized, in capitals, and with a "Prefix: " that two or more titles share removed,
    /// since on a board of "Mac views: …" rows the prefix is the one part that tells them apart least.
    public static func destinations(_ titles: [String]) -> [String] {
        let clean = titles.map(sanitize)
        var counts: [String: Int] = [:]
        for t in clean { if let p = prefix(t) { counts[p, default: 0] += 1 } }
        return clean.map { t in
            guard let p = prefix(t), counts[p, default: 0] >= 2 else { return t.isEmpty ? "UNTITLED" : t.uppercased() }
            let rest = String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
            return (rest.count >= minStrippedTitle ? rest : t).uppercased()
        }
    }

    /// "Mac views:" for "Mac views: Radar, RTS". Only short prefixes count, so a sentence with a colon stays whole.
    static func prefix(_ t: String) -> String? {
        guard let r = t.range(of: ": ") else { return nil }
        let p = String(t[..<r.lowerBound])
        guard !p.isEmpty, p.count <= 24 else { return nil }
        return p + ":"
    }

    /// Fits in four cells: now, 12m, 3h05, 2d.
    public static func age(_ seconds: TimeInterval) -> String {
        let m = Int(max(0, seconds) / 60)
        if m < 1 { return "now" }
        if m < 60 { return "\(m)m" }
        let h = m / 60
        if h < 10 { return "\(h)h" + String(format: "%02d", m % 60) }
        if h < 48 { return "\(h)h" }
        return "\(h / 24)d"
    }

    public static func clock(_ date: Date, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// Accents folded, case kept, and anything the flaps can't show turned into a space.
    public static func sanitize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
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

    /// Right-aligns inside `width` cells.
    public static func fitRight(_ s: String, _ width: Int) -> String {
        s.count >= width ? fit(s, width) : String(repeating: " ", count: width - s.count) + s
    }

    // MARK: Pages

    /// Cuts the board into pages of `capacity` one-line rows. Everything that may need you (GATE CALL,
    /// CANCELLED, DELAYED) is on every page and only IN FLIGHT pages, so a calm fleet that fits is still.
    /// The parked/landed line closes every page. When the urgent sections leave room for fewer than
    /// `minPagedRows` in-flight rows, the overflow folds into one "+N more in flight" line instead of
    /// cycling a long run of near-empty pages. If the urgent sections alone overflow, every section pages,
    /// with a split section repeating its heading.
    public static func pages(_ m: DepartureBoardModel, capacity: Int) -> [[DepartureLine]] {
        let rest = m.restLine.map { DepartureLine.rest($0) }
        let cap = max(2, capacity - (rest == nil ? 0 : 1))
        let close: ([[DepartureLine]]) -> [[DepartureLine]] = { pages in rest.map { r in pages.map { $0 + [r] } } ?? pages }
        let urgent = m.sections.filter { $0.section != .inFlight }
        let inFlight = m.sections.first { $0.section == .inFlight }?.rows ?? []
        let pinned = urgent.flatMap { [DepartureLine.heading($0.section, count: $0.rows.count, continued: false)] + $0.rows.map(DepartureLine.flight) }
        let room = cap - pinned.count - 1
        if inFlight.isEmpty && pinned.count <= cap { return close([pinned]) }
        if !inFlight.isEmpty && room >= 1 && room < minPagedRows {
            let shown = room - 1
            return close([pinned + [.heading(.inFlight, count: inFlight.count, continued: false)]
                          + inFlight.prefix(shown).map(DepartureLine.flight) + (shown > 0 ? [.more(inFlight.count - shown)] : [])])
        }
        if !inFlight.isEmpty && room >= 1 {
            let chunks = stride(from: 0, to: inFlight.count, by: room).map { Array(inFlight[$0..<min($0 + room, inFlight.count)]) }
            return close(chunks.enumerated().map { i, chunk in
                pinned + [.heading(.inFlight, count: inFlight.count, continued: i > 0)] + chunk.map(DepartureLine.flight)
            })
        }
        var pages: [[DepartureLine]] = []
        var page: [DepartureLine] = []
        for b in m.sections {
            var headed = false, started = false
            for r in b.rows {
                if page.count + (headed ? 1 : 2) > cap && !page.isEmpty { pages.append(page); page = []; headed = false }
                if !headed {
                    page.append(.heading(b.section, count: b.rows.count, continued: started))
                    headed = true; started = true
                }
                page.append(.flight(r))
            }
        }
        if !page.isEmpty || pages.isEmpty { pages.append(page) }
        return close(pages)
    }
    public static func strip(totalChars: Int) -> DepartureStripLayout {
        let gap = 3
        let minDest = 14
        let minSeg = statusWidth + 1 + minDest + 1 + ageWidth
        if totalChars < minSeg {
            return DepartureStripLayout(perPage: 1, destinationWidth: max(1, totalChars - statusWidth - ageWidth - 2),
                                        statusWidth: statusWidth, gap: gap)
        }
        let perPage = max(1, (totalChars + gap) / (minSeg + 12 + gap))
        let room = (totalChars + gap) / perPage - gap
        let dest = min(40, room - statusWidth - ageWidth - 2)
        return DepartureStripLayout(perPage: perPage, destinationWidth: dest, statusWidth: statusWidth, gap: gap)
    }

    public static func pageCount(items: Int, perPage: Int) -> Int {
        guard perPage > 0, items > 0 else { return 1 }
        return (items + perPage - 1) / perPage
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
    public static let alphabet: [Character] = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:.,-+%/#&'()!?_…")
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
