import Foundation

/// Pure layout maths for the Kitchen HUD view: an order rail where each droid is a ticket.
///
/// Needs-you droids hang on their own "ask chef" rail, droids still cooking hang on one rail per
/// station (workstream), and finished droids are plates on the pass.
public enum KitchenLayout {
    public static let defaultStation = "Prep"
    public static let otherStation = "Other"
    /// A ticket's cook timer is "hot" (full bar) after this long.
    public static let fullHeat: TimeInterval = 30 * 60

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

    /// Finished plates, most recently finished first.
    public static func pass(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.filter { $0.status == .done }.sorted { a, b in
            order(a.lastActivity ?? a.startedAt, b.lastActivity ?? b.startedAt, ascending: false, a.id, b.id)
        }
    }

    /// Tickets still on the line (working, idle, error), one rail per station.
    /// Within a station: errors, then working by oldest start, then idle. Stations with an error come
    /// first, then the busiest; ties break on name so the board is stable.
    public static func stations(_ droids: [ModeDroid]) -> [Rail] {
        let line = droids.filter { $0.status == .working || $0.status == .idle || $0.status == .error }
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

    /// The ask rail (if anyone needs you) followed by the station rails.
    public static func rails(_ droids: [ModeDroid]) -> [Rail] {
        let waiting = ask(droids)
        return (waiting.isEmpty ? [] : [Rail(kind: .ask, name: "Ask chef", droids: waiting)]) + stations(droids)
    }

    public static func station(_ d: ModeDroid) -> String {
        guard let w = d.workstream?.trimmingCharacters(in: .whitespaces), !w.isEmpty else { return defaultStation }
        return w
    }

    static func lineOrder(_ a: ModeDroid, _ b: ModeDroid) -> Bool {
        func rank(_ s: ModeStatus) -> Int { s == .error ? 0 : s == .working ? 1 : 2 }
        if rank(a.status) != rank(b.status) { return rank(a.status) < rank(b.status) }
        let ka = a.status == .working ? (a.startedAt ?? a.lastActivity) : (a.lastActivity ?? a.startedAt)
        let kb = b.status == .working ? (b.startedAt ?? b.lastActivity) : (b.lastActivity ?? b.startedAt)
        return order(ka, kb, ascending: a.status == .working, a.id, b.id)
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

    /// Seconds on the ticket's timer: cooking time for working droids, waiting or resting time otherwise.
    public static func elapsed(_ d: ModeDroid, now: Date) -> TimeInterval? {
        let since = d.status == .working ? (d.startedAt ?? d.lastActivity) : (d.lastActivity ?? d.startedAt)
        return since.map { max(0, now.timeIntervalSince($0)) }
    }

    /// Kitchen timer text: "0:42", "12:05", "1h05", "3d".
    public static func timer(_ seconds: TimeInterval?) -> String {
        guard let s = seconds else { return "—" }
        let t = Int(s)
        if t < 3600 { return "\(t / 60):" + String(format: "%02d", t % 60) }
        if t < 86_400 { return "\(t / 3600)h" + String(format: "%02d", (t % 3600) / 60) }
        return "\(t / 86_400)d"
    }

    /// 0...1 fill of a ticket's cook bar.
    public static func heat(_ seconds: TimeInterval?) -> Double {
        guard let s = seconds else { return 0 }
        return min(1, max(0, s / fullHeat))
    }

    // MARK: Fitting rails into the window

    public struct Plan: Equatable, Sendable {
        /// Rails after merging the ones that didn't fit into a last "Other" rail.
        public let rails: [Rail]
        /// Ticket lines each rail gets.
        public let lines: [Int]
        /// Tickets per line.
        public let perLine: Int

        /// Tickets rail `i` can show (one slot goes to a "+N" marker when it overflows).
        public func shown(_ i: Int) -> Int {
            let cap = lines[i] * perLine
            let n = rails[i].droids.count
            return n <= cap ? n : max(0, cap - 1)
        }

        public func hidden(_ i: Int) -> Int { rails[i].droids.count - shown(i) }
    }

    /// Tickets of width `ticket` that fit side by side in `width`.
    public static func perLine(width: Double, ticket: Double, gap: Double) -> Int {
        guard ticket > 0, width >= ticket else { return width > 0 ? 1 : 0 }
        return Int(((width + gap) / (ticket + gap)).rounded(.down))
    }

    /// Lays rails into `height`: every rail gets one line (plus `railOverhead` for its label or clip),
    /// rails that don't fit merge into a last "Other" station rail, then spare lines go to crowded
    /// rails in order, so needs-you tickets are the last to be hidden.
    public static func plan(_ rails: [Rail], perLine: Int, height: Double, lineHeight: Double,
                            railOverhead: Double = 0) -> Plan {
        let per = max(1, perLine)
        let rowCost = lineHeight + railOverhead
        guard !rails.isEmpty, rowCost > 0 else { return Plan(rails: [], lines: [], perLine: per) }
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
        var spare = Int(((height - Double(kept.count) * rowCost) / lineHeight).rounded(.down))
        let need = kept.map { Int((Double($0.droids.count) / Double(per)).rounded(.up)) }
        var grew = true
        while spare > 0 && grew {
            grew = false
            for i in kept.indices where spare > 0 && lines[i] < need[i] {
                lines[i] += 1; spare -= 1; grew = true
            }
        }
        return Plan(rails: kept, lines: lines, perLine: per)
    }

    /// Plates on the pass and how many are summarised as "+N".
    public static func plates(_ count: Int, width: Double, plate: Double, gap: Double) -> (shown: Int, hidden: Int) {
        let cap = perLine(width: width, ticket: plate, gap: gap)
        if count <= cap { return (count, 0) }
        let shown = max(0, cap - 1)
        return (shown, count - shown)
    }

    /// Header tally, e.g. "2 ask chef · 9 on the line · 4 served".
    public static func tally(_ droids: [ModeDroid]) -> String {
        let ask = droids.filter { $0.status == .waiting }.count
        let served = droids.filter { $0.status == .done }.count
        let line = droids.count - ask - served
        if droids.isEmpty { return "Kitchen closed" }
        var parts: [String] = []
        if ask > 0 { parts.append("\(ask) ask chef") }
        parts.append("\(line) on the line")
        parts.append("\(served) served")
        return parts.joined(separator: " · ")
    }
}
