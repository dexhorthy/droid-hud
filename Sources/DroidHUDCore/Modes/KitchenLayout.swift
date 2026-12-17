import Foundation

/// Pure layout maths for the Kitchen HUD view: an order rail where each droid on the line is a ticket.
///
/// Needs-you droids hang on their own "ask chef" rail at the top, droids that are cooking (working)
/// or stuck (error) hang on one rail per station (workstream), and the rest are only counted:
/// idle droids are "resting", finished ones "served".
public enum KitchenLayout {
    public static let noStation = "No workstream"
    public static let otherStation = "Other stations"

    public struct Rail: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case ask, station }
        public let kind: Kind
        public let name: String
        public let droids: [ModeDroid]
        public init(kind: Kind, name: String, droids: [ModeDroid]) {
            self.kind = kind; self.name = name; self.droids = droids
        }
    }

    // MARK: Sorting droids onto rails

    /// Needs-you tickets, longest wait first.
    public static func ask(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.filter { $0.status == .waiting }.sorted { a, b in
            order(a.lastActivity ?? a.startedAt, b.lastActivity ?? b.startedAt, ascending: true, a.id, b.id)
        }
    }

    /// Finished droids, most recently finished first.
    public static func pass(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.filter { $0.status == .done }.sorted { a, b in
            order(a.lastActivity ?? a.startedAt, b.lastActivity ?? b.startedAt, ascending: false, a.id, b.id)
        }
    }

    /// Idle droids: not tickets, just a count.
    public static func resting(_ droids: [ModeDroid]) -> [ModeDroid] { droids.filter { $0.status == .idle } }

    /// Tickets on the line (cooking or stuck), one rail per station. Within a station: errors, then the
    /// longest cooking first. Stations with an error come first, then the busiest; ties break on name.
    public static func stations(_ droids: [ModeDroid]) -> [Rail] {
        let line = droids.filter { $0.status == .working || $0.status == .error }
        let groups = Dictionary(grouping: line) { station($0) }
        return groups.map { name, list in
            Rail(kind: .station, name: name, droids: list.sorted(by: lineOrder))
        }.sorted { a, b in
            let ea = a.droids.contains { $0.status == .error }, eb = b.droids.contains { $0.status == .error }
            if ea != eb { return ea }
            if a.droids.count != b.droids.count { return a.droids.count > b.droids.count }
            return a.name < b.name
        }
    }

    /// The ask rail (only if someone needs you) followed by the station rails.
    public static func rails(_ droids: [ModeDroid]) -> [Rail] {
        let waiting = ask(droids)
        return (waiting.isEmpty ? [] : [Rail(kind: .ask, name: "Ask chef", droids: waiting)]) + stations(droids)
    }

    public static func station(_ d: ModeDroid) -> String {
        guard let w = d.workstream?.trimmingCharacters(in: .whitespaces), !w.isEmpty else { return noStation }
        return w
    }

    static func lineOrder(_ a: ModeDroid, _ b: ModeDroid) -> Bool {
        func rank(_ s: ModeStatus) -> Int { s == .error ? 0 : 1 }
        if rank(a.status) != rank(b.status) { return rank(a.status) < rank(b.status) }
        let ka = a.status == .working ? (a.startedAt ?? a.lastActivity) : (a.lastActivity ?? a.startedAt)
        let kb = b.status == .working ? (b.startedAt ?? b.lastActivity) : (b.lastActivity ?? b.startedAt)
        return order(ka, kb, ascending: true, a.id, b.id)
    }

    static func order(_ x: Date?, _ y: Date?, ascending: Bool, _ ia: String, _ ib: String) -> Bool {
        switch (x, y) {
        case let (x?, y?) where x != y: return ascending ? x < y : x > y
        case (.some, nil): return true
        case (nil, .some): return false
        default: return ia < ib
        }
    }

    // MARK: Titles

    /// The order written on each ticket, keyed by droid id. A "Group: " prefix that two or more droids
    /// share is dropped ("Mac views: Radar, RTS" and "Mac views: Subway" become "Radar, RTS" and
    /// "Subway"), so a short ticket shows what tells it apart.
    public static func ticketTitles(_ droids: [ModeDroid]) -> [String: String] {
        func split(_ t: String) -> (prefix: String, rest: String)? {
            guard let r = t.range(of: ": ") else { return nil }
            let rest = t[r.upperBound...].trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : (String(t[..<r.lowerBound]), rest)
        }
        var counts: [String: Int] = [:]
        for d in droids { if let p = split(d.title)?.prefix { counts[p, default: 0] += 1 } }
        var out: [String: String] = [:]
        for d in droids {
            let t = d.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if let s = split(t), (counts[s.prefix] ?? 0) >= 2 { out[d.id] = s.rest } else { out[d.id] = t }
        }
        return out
    }

    // MARK: Timers

    /// Seconds on the ticket's timer, i.e. time in the current state: cooking since the droid started,
    /// asking or stuck since its last activity.
    public static func elapsed(_ d: ModeDroid, now: Date) -> TimeInterval? {
        let since = d.status == .working ? (d.startedAt ?? d.lastActivity) : (d.lastActivity ?? d.startedAt)
        return since.map { max(0, now.timeIntervalSince($0)) }
    }

    /// Kitchen timer text: "0:42", "12:05", "1h05", "3d".
    public static func timer(_ seconds: TimeInterval?) -> String {
        guard let s = seconds else { return "" }
        let t = Int(s)
        if t < 3600 { return "\(t / 60):" + String(format: "%02d", t % 60) }
        if t < 86_400 { return "\(t / 3600)h" + String(format: "%02d", (t % 3600) / 60) }
        return "\(t / 86_400)d"
    }

    /// How often the timers on screen change: every second while one shows seconds, else every minute.
    public static func tick(_ seconds: [TimeInterval?]) -> TimeInterval {
        seconds.contains { ($0 ?? .infinity) < 3600 } ? 1 : 60
    }

    // MARK: Words

    /// Header counts that are not zero, in the order they matter.
    public static func headline(_ droids: [ModeDroid]) -> [(count: Int, word: String, status: ModeStatus)] {
        let ask = droids.filter { $0.status == .waiting }.count
        let cooking = droids.filter { $0.status == .working }.count
        let stuck = droids.filter { $0.status == .error }.count
        return [(ask, "ask chef", ModeStatus.waiting), (cooking, "cooking", .working),
                (stuck, stuck == 1 ? "error" : "errors", .error)].filter { $0.count > 0 }
    }

    /// A station with nobody on the line: only its resting droids, counted.
    public struct QuietStation: Equatable, Sendable {
        public let name: String
        public let resting: Int
        public init(name: String, resting: Int) { self.name = name; self.resting = resting }
    }

    /// Stations with resting droids and no ticket on the line, most resting first, so the board still
    /// shows which stations are busy and which are quiet.
    public static func quiet(_ droids: [ModeDroid]) -> [QuietStation] {
        let busy = Set(droids.filter { $0.status == .working || $0.status == .error }.map(station))
        return Dictionary(grouping: resting(droids), by: station)
            .filter { !busy.contains($0.key) }
            .map { QuietStation(name: $0.key, resting: $0.value.count) }
            .sorted { $0.resting != $1.resting ? $0.resting > $1.resting : $0.name < $1.name }
    }

    /// The quiet bottom line, e.g. "14 resting · 3 served"; nil when both are zero. `shown` resting
    /// droids already have a quiet-station row and aren't counted again.
    public static func footer(_ droids: [ModeDroid], shown: Int = 0) -> String? {
        let resting = max(0, resting(droids).count - shown), served = pass(droids).count
        let parts = [resting > 0 ? "\(resting) resting" : nil, served > 0 ? "\(served) served" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// One sentence for VoiceOver, without zero counts.
    public static func summary(_ droids: [ModeDroid]) -> String {
        if droids.isEmpty { return "Kitchen closed" }
        let words = headline(droids).map { "\($0.count) \($0.word)" } + (footer(droids).map { [$0] } ?? [])
        return words.joined(separator: ", ")
    }

    // MARK: Fitting rails into the window

    public struct Plan: Equatable, Sendable {
        /// Rails after merging the ones that didn't fit into a last "Other stations" rail.
        public let rails: [Rail]
        /// Ticket lines each rail gets.
        public let lines: [Int]
        /// Tickets per line.
        public let perLine: Int
        /// Quiet-station rows that fit below the rails; the rest fold into the footer.
        public var quiet: Int = 0

        /// Tickets rail `i` can show; the rest are counted as "+N" beside the rail's name.
        public func shown(_ i: Int) -> Int { min(rails[i].droids.count, lines[i] * perLine) }

        public func hidden(_ i: Int) -> Int { rails[i].droids.count - shown(i) }
    }

    /// Tickets at least `minTicket` wide that fit side by side in `width`, and the width that lets
    /// them fill it exactly.
    public static func fit(width: Double, minTicket: Double, gap: Double) -> (perLine: Int, ticket: Double) {
        guard width > 0 else { return (0, 0) }
        let n = max(1, Int(((width + gap) / (minTicket + gap)).rounded(.down)))
        return (n, (width - gap * Double(n - 1)) / Double(n))
    }

    /// Lays rails into `height`: every rail gets one line (plus `railOverhead` for its label), rails that
    /// don't fit merge into a last "Other stations" rail. Spare room goes first to the needs-you rail,
    /// then to `quiet` station rows of `quietHeight`, then to crowded station rails in order.
    public static func plan(_ rails: [Rail], perLine: Int, height: Double, lineHeight: Double,
                            railOverhead: Double = 0, quiet: Int = 0, quietHeight: Double = 0) -> Plan {
        let per = max(1, perLine)
        let rowCost = lineHeight + railOverhead
        guard !rails.isEmpty, rowCost > 0 else {
            var empty = Plan(rails: [], lines: [], perLine: per)
            if quietHeight > 0 { empty.quiet = min(quiet, max(0, Int((height / quietHeight).rounded(.down)))) }
            return empty
        }
        let fit = max(1, Int((height / rowCost).rounded(.down)))
        var kept = rails
        if rails.count > fit {
            let head = Array(rails.prefix(fit - 1))
            let rest = rails.dropFirst(fit - 1)
            let merged = rest.count == 1 ? rest.first!
                : Rail(kind: .station, name: otherStation, droids: rest.flatMap(\.droids).sorted(by: lineOrder))
            kept = head + [merged]
        }
        var lines = Array(repeating: 1, count: kept.count)
        var spare = height - Double(kept.count) * rowCost
        let need = kept.map { Int((Double($0.droids.count) / Double(per)).rounded(.up)) }
        func grow(_ which: (Rail) -> Bool) {
            var grew = true
            while spare >= lineHeight && grew {
                grew = false
                for i in kept.indices where which(kept[i]) && spare >= lineHeight && lines[i] < need[i] {
                    lines[i] += 1; spare -= lineHeight; grew = true
                }
            }
        }
        grow { $0.kind == .ask }
        var quietRows = 0
        if kept.count == rails.count, quiet > 0, quietHeight > 0 {
            quietRows = min(quiet, max(0, Int((spare / quietHeight).rounded(.down))))
            spare -= Double(quietRows) * quietHeight
        }
        grow { $0.kind == .station }
        var plan = Plan(rails: kept, lines: lines, perLine: per)
        plan.quiet = quietRows
        return plan
    }
}
