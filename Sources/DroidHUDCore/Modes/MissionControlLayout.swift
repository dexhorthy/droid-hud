import Foundation

/// Pure logic for the Mission Control view.
///
/// What everything on screen means:
/// - A station is a workstream, named in full; droids without one share an "Unassigned" station.
///   Stations are ordered by their call (HOLD, NO-GO, GO, STBY, SAFED), then by name.
/// - A call is a state: HOLD is a droid waiting on you (the only orange), NO-GO an error, GO working,
///   STBY idle, SAFED done. A station's call is its most urgent droid's.
/// - Busy stations (any HOLD, NO-GO or GO droid) show their name, "+N" for droids not named, and the call; named
///   rows under them are their droids, most urgent first, then most recently active. A NO-GO droid is always
///   named. Rows go out breadth-first: every busy station gets one before any gets two, up to three.
/// - Quiet stations (only STBY or SAFED droids) fold to one line each: the name and how many hold each call./// - The flight loop is a log of status changes, newest first, each stamped with the clock time it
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

    /// Named rows (0...3) for each station, with stations dealt into `columns` columns.
    ///
    /// Listed NO-GO droids come first, whatever the height. Then rows go out one round at a time, every station
    /// getting its first row before any gets a second, most urgent call first and then the biggest station. A
    /// round stops at the first station that doesn't fit, so a smaller station never shows more names than a
    /// bigger one with the same call. First rows must fit `firstHeight`; later rows must fit `height`.
    public static func rows(_ stations: [Station], columns: Int, height: Double, firstHeight: Double? = nil,
                            header: Double, row: Double, gap: Double) -> [Int] {
        var rows = stations.map { st in st.droids.prefix(3).filter { $0.status == .error }.count }
        let order = stations.indices.sorted { a, b in
            let ua = stations[a].poll.status.urgency, ub = stations[b].poll.status.urgency
            if ua != ub { return ua < ub }
            let na = stations[a].droids.count + stations[a].pinned.count, nb = stations[b].droids.count + stations[b].pinned.count
            return na != nb ? na > nb : a < b
        }
        for round in 1...3 {
            let limit = round == 1 ? max(height, firstHeight ?? height) : height
            for i in order where rows[i] < min(round, stations[i].droids.count) {
                var next = rows
                next[i] += 1
                guard stationsHeight(stations, rows: next, columns: columns, header: header, row: row, gap: gap) <= limit else {
                    return rows
                }
                rows = next
            }
        }
        return rows
    }

    /// Height of the tallest column when stations showing `rows[i]` droids each are dealt row by row: a
    /// `header` and a `gap` per station and a `row` per named droid.
    public static func stationsHeight(_ stations: [Station], rows: [Int], columns: Int,
                                      header: Double, row: Double, gap: Double) -> Double {
        let cols = max(1, columns)
        var heights = Array(repeating: 0.0, count: cols)
        for (i, st) in stations.enumerated() {
            let shown = min(i < rows.count ? rows[i] : 0, st.droids.count)
            heights[i % cols] += header + Double(shown) * row + gap
        }
        return heights.max() ?? 0
    }

    /// True when the station has a droid holding, failed or working.
    public static func isBusy(_ st: Station) -> Bool { st.poll == .hold || st.poll == .noGo || st.poll == .go }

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
