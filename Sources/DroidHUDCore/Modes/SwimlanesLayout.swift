import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One droid's bar on the Gantt chart.
public struct SwimBar: Equatable {
    public let id: String
    public let start: Date
    public let end: Date
    /// Still running (or waiting), so the bar reaches the now-line.
    public let live: Bool

    public init(id: String, start: Date, end: Date, live: Bool) {
        self.id = id
        self.start = start
        self.end = max(start, end)
        self.live = live
    }
}

/// The visible time range of the chart.
public struct SwimWindow: Equatable {
    public let from: Date
    public let to: Date

    public init(from: Date, to: Date) {
        self.from = from
        self.to = max(to, from.addingTimeInterval(1))
    }

    public var duration: TimeInterval { to.timeIntervalSince(from) }

    /// Horizontal position of `date` in a track `width` wide, clamped to the track.
    public func x(_ date: Date, width: CGFloat) -> CGFloat {
        let f = date.timeIntervalSince(from) / duration
        return CGFloat(min(1, max(0, f))) * width
    }

    /// The date at `x` in a track `width` wide.
    public func date(atX x: CGFloat, width: CGFloat) -> Date {
        guard width > 0 else { return from }
        return from.addingTimeInterval(Double(min(max(x / width, 0), 1)) * duration)
    }
}

public enum SwimlanesLayout {
    /// A droid's bar. Live droids run to `now`, others to their last activity. Bars shorter than
    /// `minimum` are widened so they stay visible.
    public static func bar(id: String, startedAt: Date?, lastActivity: Date?, live: Bool, now: Date,
                           minimum: TimeInterval = 120) -> SwimBar? {
        guard let first = startedAt ?? lastActivity else { return nil }
        let start = min(first, now)
        var end = live ? now : min(max(lastActivity ?? start, start), now)
        if end.timeIntervalSince(start) < minimum { end = start.addingTimeInterval(minimum) }
        return SwimBar(id: id, start: start, end: end, live: live)
    }

    /// Tick steps the axis picks from, shortest first.
    public static let tickSteps: [TimeInterval] = [300, 600, 900, 1800, 3600, 7200, 10_800, 21_600, 43_200, 86_400]

    /// The shortest step whose ticks are at least `minSpacing` points apart.
    public static func tickStep(_ window: SwimWindow, width: CGFloat, minSpacing: CGFloat = 64) -> TimeInterval {
        guard width > 0 else { return tickSteps.last! }
        let perPoint = window.duration / Double(width)
        return tickSteps.first { $0 / perPoint >= Double(minSpacing) } ?? tickSteps.last!
    }

    /// Tick dates inside the window on whole multiples of `step` in local wall-clock time
    /// (`utcOffset` is the zone's offset from UTC in seconds).
    public static func ticks(_ window: SwimWindow, step: TimeInterval, utcOffset: TimeInterval = 0) -> [Date] {
        guard step > 0 else { return [] }
        let local = window.from.timeIntervalSince1970 + utcOffset
        var t = (local / step).rounded(.up) * step - utcOffset
        var out: [Date] = []
        while t <= window.to.timeIntervalSince1970, out.count < 200 {
            out.append(Date(timeIntervalSince1970: t))
            t += step
        }
        return out
    }

    /// Greedy interval packing: each bar goes on the first track whose last bar ended `gap` seconds
    /// before it starts. Returns a track index per bar (same order) and the track count.
    public static func pack(_ bars: [SwimBar], gap: TimeInterval = 0) -> (tracks: [Int], count: Int) {
        let order = bars.indices.sorted {
            bars[$0].start != bars[$1].start ? bars[$0].start < bars[$1].start : bars[$0].id < bars[$1].id
        }
        var ends: [Date] = []
        var tracks = [Int](repeating: 0, count: bars.count)
        for i in order {
            if let t = ends.firstIndex(where: { $0.addingTimeInterval(gap) <= bars[i].start }) {
                tracks[i] = t
                ends[t] = bars[i].end
            } else {
                tracks[i] = ends.count
                ends.append(bars[i].end)
            }
        }
        return (tracks, ends.count)
    }

    /// Packs bars in priority order (most important first), skipping any bar that would need more
    /// than `maxTracks` tracks. Returns the kept bars' indices in priority order and their tracks.
    public static func packLimited(_ bars: [SwimBar], maxTracks: Int, gap: TimeInterval = 0)
        -> (kept: [Int], tracks: [Int], count: Int) {
        var kept: [Int] = []
        var last = (tracks: [Int](), count: 0)
        for i in bars.indices {
            let p = pack((kept + [i]).map { bars[$0] }, gap: gap)
            if p.count <= max(maxTracks, 0) {
                kept.append(i)
                last = p
            }
        }
        return (kept, last.tracks, last.count)
    }

    /// "45m", "3h 10m", "2d".
    public static func durationLabel(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        if s < 3600 { return "\(max(1, s / 60))m" }
        if s < 86_400 {
            let m = (s % 3600) / 60
            return m == 0 ? "\(s / 3600)h" : "\(s / 3600)h \(m)m"
        }
        return "\(s / 86_400)d"
    }
    // MARK: Lanes

    /// How far back the chart looks when nothing says otherwise: the last three hours, NOW on the right edge.
    public static let span: TimeInterval = 3 * 3600
    /// Windows the chart picks from, so it stays put while bars grow instead of rescaling every refresh.
    public static let spans: [TimeInterval] = [1, 2, 3, 6, 12, 24].map { $0 * 3600 }

    /// The shortest of `spans` that shows where three in four lanes began, with a little room before the
    /// start; a lone droid running for days doesn't squash everyone else. Three hours with no lanes.
    public static func span(_ lanes: [ModeDroid], now: Date) -> TimeInterval {
        let ages = lanes.compactMap { $0.startedAt ?? $0.lastActivity }.map { max(0, now.timeIntervalSince($0)) }.sorted()
        guard !ages.isEmpty else { return span }
        let age = ages[Int((Double(ages.count - 1) * 0.75).rounded(.down))] * 1.1
        return spans.first { $0 >= age } ?? spans.last!
    }
    public static let noWorkstream = "No workstream"

    /// The last `span` seconds, ending exactly at `now`.
    public static func recent(now: Date, span: TimeInterval = span) -> SwimWindow {
        SwimWindow(from: now.addingTimeInterval(-span), to: now)
    }

    /// A block of lanes: everything that needs you, or one workstream's running droids.
    public struct Section: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case needsYou, workstream }
        public let kind: Kind
        public let name: String
        /// One lane each.
        public let droids: [ModeDroid]
        /// Idle and finished droids in this workstream; counted, not drawn.
        public let resting: Int
        public init(kind: Kind, name: String, droids: [ModeDroid], resting: Int) {
            self.kind = kind; self.name = name; self.droids = droids; self.resting = resting
        }
    }

    public static func workstream(_ d: ModeDroid) -> String {
        guard let w = d.workstream?.trimmingCharacters(in: .whitespaces), !w.isEmpty else { return noWorkstream }
        return w
    }

    /// Idle and finished droids: they get no lane.
    public static func resting(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.filter { $0.status == .idle || $0.status == .done }
    }

    /// The needs-you section first (longest wait first), then one section per workstream that has a
    /// working or stuck droid: workstreams with an error first, then the busiest, then by name. Within
    /// a workstream, stuck droids first, then the longest running.
    public static func sections(_ droids: [ModeDroid]) -> [Section] {
        let restingBy = Dictionary(grouping: resting(droids), by: workstream).mapValues(\.count)
        let waiting = droids.filter { $0.status == .waiting }.sorted { a, b in
            earlier(a.lastActivity ?? a.startedAt, b.lastActivity ?? b.startedAt, a.id, b.id)
        }
        let running = droids.filter { $0.status == .working || $0.status == .error }
        let groups = Dictionary(grouping: running, by: workstream).map { name, list in
            Section(kind: .workstream, name: name, droids: list.sorted { a, b in
                if (a.status == .error) != (b.status == .error) { return a.status == .error }
                return earlier(a.startedAt ?? a.lastActivity, b.startedAt ?? b.lastActivity, a.id, b.id)
            }, resting: restingBy[name] ?? 0)
        }.sorted { a, b in
            let ea = a.droids.contains { $0.status == .error }, eb = b.droids.contains { $0.status == .error }
            if ea != eb { return ea }
            if a.droids.count != b.droids.count { return a.droids.count > b.droids.count }
            if (a.name == noWorkstream) != (b.name == noWorkstream) { return b.name == noWorkstream }
            return a.name < b.name
        }
        return (waiting.isEmpty ? [] : [Section(kind: .needsYou, name: "Needs you", droids: waiting, resting: 0)]) + groups
    }

    static func earlier(_ x: Date?, _ y: Date?, _ ia: String, _ ib: String) -> Bool {
        switch (x, y) {
        case let (x?, y?) where x != y: return x < y
        case (.some, nil): return true
        case (nil, .some): return false
        default: return ia < ib
        }
    }

    /// A row of the lane list: a section's header, a droid's lane, or a quiet workstream (nothing
    /// running, only resting droids).
    public enum Row: Equatable, Sendable {
        case header(Int)
        case lane(String)
        case quiet(Int)
    }

    /// A workstream with nobody running: its name and how many droids rest in it.
    public struct QuietLane: Equatable, Sendable {
        public let name: String
        public let resting: Int
        public init(name: String, resting: Int) { self.name = name; self.resting = resting }
    }

    /// Workstreams whose droids are all idle or done (none waiting, working or stuck), most resting first.
    public static func quiet(_ droids: [ModeDroid]) -> [QuietLane] {
        let active = Set(droids.filter { $0.status != .idle && $0.status != .done }.map(workstream))
        return Dictionary(grouping: resting(droids), by: workstream)
            .filter { !active.contains($0.key) }
            .map { QuietLane(name: $0.key, resting: $0.value.count) }
            .sorted { $0.resting != $1.resting ? $0.resting > $1.resting : $0.name < $1.name }
    }

    /// Rows that fit in `height`, in section order, so needs-you lanes are the last to be hidden. A
    /// section header only appears with at least one of its lanes. Once every lane shows, quiet
    /// workstreams fill what room is left. Lanes that don't fit are counted by the bottom line.
    public static func rows(_ sections: [Section], quiet: Int = 0, height: Double, header: Double,
                            quietHeight: Double = 0, lane: (ModeDroid) -> Double) -> [Row] {
        let total = sections.reduce(0) { $0 + $1.droids.count }
        var out: [Row] = [], used = 0.0, shown = 0
        outer: for (i, s) in sections.enumerated() {
            for (j, d) in s.droids.enumerated() {
                let h = lane(d) + (j == 0 ? header : 0)
                if used + h > height { break outer }
                if j == 0 { out.append(.header(i)) }
                out.append(.lane(d.id))
                used += h
                shown += 1
            }
        }
        if shown == total, quietHeight > 0 {
            for q in 0..<quiet where used + quietHeight <= height {
                out.append(.quiet(q))
                used += quietHeight
            }
        }
        return out
    }
    /// Resting droids with no number beside them on screen: those in sections whose header isn't shown
    /// and in quiet workstreams without a row.
    public static func unlabelled(_ sections: [Section], quiet: [QuietLane], rows: [Row]) -> Int {
        var n = sections.reduce(0) { $0 + $1.resting } + quiet.reduce(0) { $0 + $1.resting }
        for r in rows {
            switch r {
            case .header(let i): n -= sections[i].resting
            case .quiet(let q): n -= quiet[q].resting
            default: break
            }
        }
        return max(0, n)
    }

    /// What the list shows in `height`: its rows, the lanes that didn't fit, and the resting droids with no
    /// number on screen. The bottom line's `footer` height is only taken when it has something to say, so
    /// it never leaves an empty band.
    public struct Fit: Equatable, Sendable {
        public let rows: [Row]
        public let hidden: [ModeDroid]
        public let resting: Int
        /// Some resting droids are counted beside a workstream, so the bottom line says "more resting".
        public let labelled: Bool
        public var hasFooter: Bool { !hidden.isEmpty || resting > 0 }
    }

    public static func fit(_ sections: [Section], quiet: [QuietLane], height: Double, header: Double,
                           quietHeight: Double, footer: Double, lane: (ModeDroid) -> Double) -> Fit {
        func lay(_ h: Double) -> Fit {
            let rows = rows(sections, quiet: quiet.count, height: h, header: header, quietHeight: quietHeight, lane: lane)
            let shown = Set(rows.compactMap { if case .lane(let id) = $0 { return id }; return nil })
            let labelled = rows.contains { if case .header = $0 { return true }; if case .quiet = $0 { return true }; return false }
            return Fit(rows: rows, hidden: sections.flatMap(\.droids).filter { !shown.contains($0.id) },
                       resting: unlabelled(sections, quiet: quiet, rows: rows), labelled: labelled)
        }
        let full = lay(height)
        return full.hasFooter ? lay(height - footer) : full
    }

    /// The bottom line's parts, e.g. "1 more error", "2 more running", "14 resting" ("14 more resting" when
    /// other resting droids are already counted beside their workstreams). Each part carries the status
    /// whose colour it takes. Narrow windows use a shorter `level`: 1 is "+1 error · +2 running · 14 resting",
    /// 2 also drops "running".
    public static func footerParts(hidden: [ModeDroid], resting: Int, labelledElsewhere: Bool, level: Int = 0)
        -> [(text: String, status: ModeStatus)] {
        let ask = hidden.filter { $0.status == .waiting }.count
        let stuck = hidden.filter { $0.status == .error }.count
        let run = hidden.count - ask - stuck
        func hiddenText(_ n: Int, _ word: String) -> String { level == 0 ? "\(n) more \(word)" : "+\(n) \(word)" }
        var out: [(text: String, status: ModeStatus)] = []
        if ask > 0 { out.append((hiddenText(ask, "need you"), .waiting)) }
        if stuck > 0 { out.append((hiddenText(stuck, stuck == 1 ? "error" : "errors"), .error)) }
        if run > 0 { out.append((level >= 2 ? "+\(run)" : hiddenText(run, "running"), .working)) }
        if resting > 0 {
            out.append((labelledElsewhere && level == 0 ? "\(resting) more resting" : "\(resting) resting", .idle))
        }
        return out
    }
    /// Header counts that aren't zero, in the order they matter.
    public static func headline(_ droids: [ModeDroid]) -> [(count: Int, word: String, status: ModeStatus)] {
        let ask = droids.filter { $0.status == .waiting }.count
        let working = droids.filter { $0.status == .working }.count
        let stuck = droids.filter { $0.status == .error }.count
        return [(ask, "need you", ModeStatus.waiting), (working, "working", .working),
                (stuck, stuck == 1 ? "error" : "errors", .error)].filter { $0.count > 0 }
    }

    /// The quiet bottom line, e.g. "14 resting · 3 done"; nil when there are none.
    public static func footer(_ droids: [ModeDroid]) -> String? {
        let idle = droids.filter { $0.status == .idle }.count, done = droids.filter { $0.status == .done }.count
        let parts = [idle > 0 ? "\(idle) resting" : nil, done > 0 ? "\(done) done" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
