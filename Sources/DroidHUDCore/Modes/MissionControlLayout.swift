import Foundation

/// Pure logic for the Mission Control view.
///
/// What everything on screen means:
/// - A station is a workstream, named in full; droids without one share an "Unassigned" station.
///   Stations are ordered by their call (HOLD, NO-GO, GO, STBY, SAFED), then by name.
/// - A call is a state: HOLD is a droid waiting on you (the only orange), NO-GO an error, GO working,
///   STBY idle, SAFED done. A station's call is its most urgent droid's.
/// - Rows under a station are its droids, most urgent first, then most recently active. Rows are shared out
///   one per station per round, top station first, up to three each; the rest fold into "+N". A NO-GO droid
///   is always listed. A station with no room for rows folds to one line: its name and how many droids
///   hold each call, in the call colours.
/// - The flight loop is a log of status changes, newest first, each stamped with the clock time it
///   happened. Changes seen between two snapshots are stamped when they were seen. Before any change is
///   seen, the loop is seeded from the droids' own timestamps: when a working droid started, and when any
///   other droid was last active.
/// - Nothing moves on a timer. A new loop line fades in when a change arrives.
public enum MissionControlLayout {
    public enum Poll: String, CaseIterable, Sendable {
        case hold, noGo, go, standby, safed

        /// Console word.
        public var word: String {
            switch self {
            case .hold: return "HOLD"
            case .noGo: return "NO-GO"
            case .go: return "GO"
            case .standby: return "STBY"
            case .safed: return "SAFED"
            }
        }

        public init(_ s: ModeStatus) {
            switch s {
            case .waiting: self = .hold
            case .error: self = .noGo
            case .working: self = .go
            case .idle: self = .standby
            case .done: self = .safed
            }
        }

        /// The status a poll is drawn with.
        public var status: ModeStatus {
            switch self {
            case .hold: return .waiting
            case .noGo: return .error
            case .go: return .working
            case .standby: return .idle
            case .safed: return .done
            }
        }
    }

    public static let unassigned = "Unassigned"

    public struct Station: Equatable, Sendable {
        /// The workstream, or nil for the unassigned station.
        public let workstream: String?
        public let poll: Poll
        /// Members, most urgent first, then most recently active.
        public let droids: [ModeDroid]
        /// Members listed elsewhere (the attention slot); counted, not listed.
        public var pinned: [ModeDroid] = []

        public var name: String { workstream ?? MissionControlLayout.unassigned }

        /// The same station listing only droids not in `ids`; its call still counts every droid.
        public func listing(without ids: Set<String>) -> Station {
            Station(workstream: workstream, poll: poll, droids: droids.filter { !ids.contains($0.id) },
                    pinned: pinned + droids.filter { ids.contains($0.id) })
        }
        public var id: String { workstream.map { "ws:" + $0 } ?? "unassigned" }
        public func count(_ p: Poll) -> Int { (pinned + droids).filter { Poll($0.status) == p }.count }
        /// Every member counted by call, most urgent call first; calls nobody holds are left out.
        public var tally: [(poll: Poll, count: Int)] {
            Poll.allCases.compactMap { p in let n = count(p); return n > 0 ? (p, n) : nil }
        }
    }

    /// The overall call: HOLD beats NO-GO beats GO beats STBY beats SAFED.
    public static func overall(_ stations: [Station]) -> Poll {
        stations.map(\.poll).min { $0.status.urgency < $1.status.urgency } ?? .standby
    }

    /// One station per workstream plus one for droids without a workstream, most urgent call first.
    public static func stations(_ droids: [ModeDroid]) -> [Station] {
        let groups = Dictionary(grouping: droids) { $0.workstream }
        let out = groups.map { name, members -> Station in
            let sorted = members.sorted {
                if $0.status.urgency != $1.status.urgency { return $0.status.urgency < $1.status.urgency }
                let a = $0.lastActivity ?? .distantPast, b = $1.lastActivity ?? .distantPast
                return a == b ? $0.id < $1.id : a > b
            }
            return Station(workstream: name, poll: sorted.first.map { Poll($0.status) } ?? .standby, droids: sorted)
        }
        return out.sorted { a, b in
            if a.poll.status.urgency != b.poll.status.urgency { return a.poll.status.urgency < b.poll.status.urgency }
            if (a.workstream == nil) != (b.workstream == nil) { return b.workstream == nil }
            return a.name.lowercased() < b.name.lowercased()
        }
    }

    /// Titles to show, by droid id: a "Prefix: rest" title loses its prefix when another droid in the same
    /// station shares it, so "Mac views: Radar, RTS" reads "Radar, RTS" under its station.
    public static func titles(_ stations: [Station]) -> [String: String] {
        var out: [String: String] = [:]
        for st in stations {
            let prefixes = st.droids.map { prefix($0.title) }
            var counts: [String: Int] = [:]
            for p in prefixes.compactMap({ $0 }) { counts[p, default: 0] += 1 }
            for (d, p) in zip(st.droids, prefixes) {
                if let p, counts[p, default: 0] > 1 {
                    let rest = d.title.dropFirst(p.count).drop { $0 == " " }
                    out[d.id] = rest.isEmpty ? d.title : String(rest)
                } else {
                    out[d.id] = d.title
                }
            }
        }
        return out
    }

    /// "Mac views:" in "Mac views: Radar"; nil when the title has no short label before a colon.
    static func prefix(_ title: String) -> String? {
        guard let i = title.firstIndex(of: ":") else { return nil }
        let head = title[..<i]
        guard !head.isEmpty, head.count <= 24, title.index(after: i) < title.endIndex else { return nil }
        return String(title[...i])
    }

    /// Rows (0...3) for each station that fit `height` with stations dealt into `columns` columns. NO-GO
    /// droids get theirs first, even past `height`; then rows go one per station per round, in station order.
    public static func rows(_ stations: [Station], columns: Int, height: Double,
                            header: Double, row: Double, gap: Double) -> [Int] {
        var rows = stations.map { st in st.droids.prefix(3).filter { $0.status == .error }.count }
        func fits(_ r: [Int]) -> Bool {
            stationsHeight(stations, rows: r, columns: columns, header: header, row: row, gap: gap) <= height
        }
        var grew = true
        while grew {
            grew = false
            for i in stations.indices where rows[i] < min(3, stations[i].droids.count) {
                var next = rows
                next[i] += 1
                if fits(next) { rows = next; grew = true }
            }
        }
        return rows
    }

    /// Height of the tallest column when stations showing `rows[i]` droids each are dealt row by row. A
    /// station with rows costs `header`, a `row` per droid and one for "+N" when some are hidden; a folded
    /// station costs only `header`.
    public static func stationsHeight(_ stations: [Station], rows: [Int], columns: Int,
                                      header: Double, row: Double, gap: Double) -> Double {
        let cols = max(1, columns)
        var heights = Array(repeating: 0.0, count: cols)
        for (i, st) in stations.enumerated() {
            let shown = min(i < rows.count ? rows[i] : 0, st.droids.count)
            let more = shown > 0 && st.droids.count > shown ? 1 : 0
            heights[i % cols] += header + Double(shown > 0 ? shown + more : 0) * row + gap
        }
        return heights.max() ?? 0
    }

    // MARK: Flight loop

    public struct LoopEvent: Equatable, Sendable {
        public let droidId: String
        public let poll: Poll
        public let at: Date
        /// Made from a droid's own timestamps before any change was seen, rather than observed.
        public var seeded = false
        public var id: String { "\(droidId)|\(poll.rawValue)|\(Int(at.timeIntervalSinceReferenceDate))" }
    }

    /// The flight loop's memory: the last status seen per droid and the changes logged so far.
    public struct Loop: Equatable, Sendable {
        public private(set) var events: [LoopEvent]
        private var last: [String: ModeStatus]
        private var observedAt: Date?
        public let limit: Int

        /// A loop seeded from the droids' own timestamps; droids with none are left out.
        public init(seed droids: [ModeDroid], limit: Int = 40) {
            self.limit = limit
            last = Dictionary(droids.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
            events = droids.compactMap { d in
                let when = d.status == .working ? (d.startedAt ?? d.lastActivity) : (d.lastActivity ?? d.startedAt)
                return when.map { LoopEvent(droidId: d.id, poll: Poll(d.status), at: $0, seeded: true) }
            }
            trim()
        }

        /// Logs every droid whose status differs from the last snapshot, stamped `now`. A droid that started
        /// since the last snapshot is logged at its start time instead.
        public mutating func observe(_ droids: [ModeDroid], now: Date) {
            for d in droids where last[d.id] != d.status {
                var when = now
                if last[d.id] == nil, let s = d.startedAt, s <= now, s > (observedAt ?? .distantPast) { when = s }
                events.append(LoopEvent(droidId: d.id, poll: Poll(d.status), at: when))
            }
            last = Dictionary(droids.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
            observedAt = now
            trim()
        }

        private mutating func trim() {
            var seen = Set<String>()
            events = events.filter { seen.insert($0.id).inserted }
                .sorted { $0.at != $1.at ? $0.at > $1.at : $0.poll.status.urgency < $1.poll.status.urgency }
            if events.count > limit { events.removeLast(events.count - limit) }
        }
    }

    /// "HH:mm" for a loop line from today, otherwise its age in days ("2d").
    public static func clock(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            let c = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return "\(max(1, days))d"
    }
}
