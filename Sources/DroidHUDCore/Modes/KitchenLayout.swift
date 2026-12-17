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
    /// droids already have a quiet-station row and aren't counted again; the rest are "N more resting"
    /// so the rows and the bottom line add up.
    /// `cooking` is station tickets with no room on screen ("4 more cooking").
    public static func footer(_ droids: [ModeDroid], shown: Int = 0, cooking: Int = 0) -> String? {
        let resting = max(0, resting(droids).count - shown), served = pass(droids).count
        let parts = [cooking > 0 ? "\(cooking) more cooking" : nil, resting > 0 ? (shown > 0 ? "\(resting) more resting" : "\(resting) resting") : nil,
                     served > 0 ? "\(served) served" : nil].compactMap { $0 }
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
        /// Station tickets with no room at all (the needs-you rail took it); counted in the footer.
        public var dropped: Int = 0
        /// Height left over once everything is placed; always less than the next hidden line needs.
        public var spare: Double = 0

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

    /// Lays rails into `height`, where `lineHeight` gives each ticket's height (a line is as tall as its
    /// tallest ticket) and every rail also costs `railOverhead` for its label.
    ///
    /// The needs-you rail comes first and gets every line it needs that fits, so a droid waiting on you is
    /// never hidden while a working one shows. Station rails then get one line each in order; ones that
    /// don't fit merge into a last "Other stations" rail, or are dropped (and counted) if even that won't
    /// fit. Then `quiet` station rows of `quietHeight`, then more lines for crowded stations in order,
    /// each line added while it fits, whatever its height.
    ///
    /// `footer` is the bottom line's height. It is only taken from `height` when the bottom line will show:
    /// always if `footerAlways`, otherwise only when quiet rows fold or tickets are dropped.
    public static func plan(_ rails: [Rail], perLine: Int, height: Double, railOverhead: Double = 0,
                            quiet: Int = 0, quietHeight: Double = 0, footer: Double = 0, footerAlways: Bool = false,
                            lineHeight: (ModeDroid) -> Double) -> Plan {
        func lay(_ h: Double) -> Plan {
            layout(rails, perLine: perLine, height: h, railOverhead: railOverhead, quiet: quiet,
                   quietHeight: quietHeight, lineHeight: lineHeight)
        }
        if footer <= 0 { return lay(height) }
        if footerAlways { return lay(height - footer) }
        let full = lay(height)
        return full.quiet < quiet || full.dropped > 0 ? lay(height - footer) : full
    }

    private static func layout(_ rails: [Rail], perLine: Int, height: Double, railOverhead: Double,
                               quiet: Int, quietHeight: Double, lineHeight: (ModeDroid) -> Double) -> Plan {
        let per = max(1, perLine)
        func lineCost(_ r: Rail, _ k: Int) -> Double {
            r.droids.dropFirst(k * per).prefix(per).map(lineHeight).max() ?? 0
        }
        func need(_ r: Rail) -> Int { Int((Double(r.droids.count) / Double(per)).rounded(.up)) }
        var spare = height
        var kept: [Rail] = []
        var lines: [Int] = []
        let askRail = rails.first { $0.kind == .ask }
        if let ask = askRail {
            var n = 0
            var used = railOverhead
            while n < need(ask) && used + lineCost(ask, n) <= spare { used += lineCost(ask, n); n += 1 }
            // Even with no room the ask rail keeps one line: clipped beats hidden.
            kept.append(ask); lines.append(max(n, 1)); spare -= n > 0 ? used : railOverhead + lineCost(ask, 0)
        }
        let stations = rails.filter { $0.kind == .station }
        func firstCost(_ r: Rail) -> Double { railOverhead + lineCost(r, 0) }
        var fitting = 0
        var used = 0.0
        for s in stations {
            if used + firstCost(s) > spare { break }
            used += firstCost(s); fitting += 1
        }
        var dropped = 0
        var stationRails = stations
        if fitting < stations.count {
            // Make room for the merged rail by giving up kept rails from the end.
            var head = Array(stations.prefix(fitting))
            while true {
                let rest = Array(stations.dropFirst(head.count))
                let merged = rest.count == 1 ? rest[0]
                    : Rail(kind: .station, name: otherStation, droids: rest.flatMap(\.droids).sorted(by: lineOrder))
                if head.reduce(0, { $0 + firstCost($1) }) + firstCost(merged) <= spare {
                    stationRails = head + [merged]; break
                }
                if head.isEmpty {
                    stationRails = []; dropped = rest.reduce(0) { $0 + $1.droids.count }; break
                }
                head.removeLast()
            }
        }
        for s in stationRails { kept.append(s); lines.append(1); spare -= firstCost(s) }
        var quietRows = 0
        if stationRails.count == stations.count, dropped == 0, quiet > 0, quietHeight > 0 {
            quietRows = min(quiet, max(0, Int((spare / quietHeight).rounded(.down))))
            spare -= Double(quietRows) * quietHeight
        }
        var grew = true
        while grew {
            grew = false
            for i in kept.indices where kept[i].kind == .station && lines[i] < need(kept[i]) {
                let c = lineCost(kept[i], lines[i])
                if c <= spare { lines[i] += 1; spare -= c; grew = true }
            }
        }
        var plan = Plan(rails: kept, lines: lines, perLine: per)
        plan.quiet = quietRows
        plan.dropped = dropped
        plan.spare = spare
        return plan
    }

    /// `plan` with every ticket the same height.
    public static func plan(_ rails: [Rail], perLine: Int, height: Double, lineHeight: Double,
                            railOverhead: Double = 0, quiet: Int = 0, quietHeight: Double = 0) -> Plan {
        plan(rails, perLine: perLine, height: height, railOverhead: railOverhead, quiet: quiet,
             quietHeight: quietHeight) { _ in lineHeight }
    }
}
