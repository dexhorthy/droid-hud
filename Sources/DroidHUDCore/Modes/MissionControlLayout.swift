import Foundation

/// Pure logic for the Mission Control view: workstreams are console stations with flight-controller
/// callsigns, each polled GO / NO-GO; a droid that needs you puts its station on HOLD.
public enum MissionControlLayout {
    /// Flight-controller callsigns handed to workstreams in name order.
    public static let callsigns = ["FIDO", "GUIDO", "EECOM", "GNC", "INCO", "RETRO", "BOOSTER", "SURGEON",
                                   "EGIL", "FAO", "PROCEDURES", "NETWORK", "RECOVERY", "PAO", "CAPCOM"]
    /// The station for droids that aren't in a workstream.
    public static let unassignedCallsign = "OPS"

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

    public struct Station: Equatable, Sendable {
        public let callsign: String
        /// Workstream name, nil for the unassigned station.
        public let workstream: String?
        public let poll: Poll
        /// Members, most urgent first, then most recently active.
        public let droids: [ModeDroid]

        public func count(_ p: Poll) -> Int { droids.filter { Poll($0.status) == p }.count }
    }

    /// The overall call from a poll of every station: HOLD beats NO-GO beats GO.
    public static func overall(_ stations: [Station]) -> Poll {
        stations.map(\.poll).min { $0.status.urgency < $1.status.urgency } ?? .standby
    }

    /// One station per workstream (named ones first, alphabetically), then OPS for the rest.
    public static func stations(_ droids: [ModeDroid]) -> [Station] {
        let groups = Dictionary(grouping: droids) { $0.workstream }
        let names = groups.keys.compactMap { $0 }.sorted { $0.lowercased() < $1.lowercased() }
        var out: [Station] = []
        for (i, name) in names.enumerated() {
            let sign = i < callsigns.count ? callsigns[i] : String(format: "STN-%02d", i + 1)
            out.append(station(sign, name, groups[name] ?? []))
        }
        if let loose = groups[nil], !loose.isEmpty { out.append(station(unassignedCallsign, nil, loose)) }
        return out
    }

    static func station(_ sign: String, _ name: String?, _ members: [ModeDroid]) -> Station {
        let sorted = members.sorted {
            if $0.status.urgency != $1.status.urgency { return $0.status.urgency < $1.status.urgency }
            let a = $0.lastActivity ?? .distantPast, b = $1.lastActivity ?? .distantPast
            return a == b ? $0.id < $1.id : a > b
        }
        let poll = sorted.first.map { Poll($0.status) } ?? .standby
        return Station(callsign: sign, workstream: name, poll: poll, droids: sorted)
    }

    // MARK: Clocks

    /// Mission elapsed time: since the earliest start of a droid that isn't done.
    public static func missionElapsed(_ droids: [ModeDroid], now: Date) -> TimeInterval? {
        let starts = droids.filter { $0.status != .done }.compactMap(\.startedAt)
        return starts.min().map { max(0, now.timeIntervalSince($0)) }
    }

    /// "HHH:MM:SS".
    public static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        return String(format: "%03d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    /// Seconds until the soonest working droid is expected to finish, from its progress so far.
    /// nil when no working droid has both a start and some progress.
    public static func countdown(_ droids: [ModeDroid], now: Date) -> TimeInterval? {
        droids.compactMap { d -> TimeInterval? in
            guard d.status == .working, let p = d.progress, p > 0.02, let s = d.startedAt else { return nil }
            let elapsed = max(0, now.timeIntervalSince(s))
            return elapsed * (1 - min(p, 1)) / p
        }.min()
    }

    // MARK: Loop

    public struct LoopLine: Equatable, Sendable {
        public let id: String
        public let callsign: String
        public let poll: Poll
        /// Seconds after mission start the call was made, if known.
        public let met: TimeInterval?
        public let text: String
    }

    /// The flight loop: one call per droid, newest first.
    public static func loop(_ stations: [Station], droids: [ModeDroid], now: Date, limit: Int = 40) -> [LoopLine] {
        let start = droids.filter { $0.status != .done }.compactMap(\.startedAt).min()
        var lines: [(Date, LoopLine)] = []
        for st in stations {
            for d in st.droids {
                let when = d.lastActivity ?? d.startedAt ?? .distantPast
                let poll = Poll(d.status)
                let text: String
                switch poll {
                case .hold: text = "Hold for Flight. Need you on \(d.title)."
                case .noGo: text = "No-go. \(d.title)."
                case .go: text = "Go. \(d.title)\(d.progress.map { ", \(Int(($0 * 100).rounded()))%" } ?? "")."
                case .standby: text = "Standing by. \(d.title)."
                case .safed: text = "Safed. \(d.title)."
                }
                let met = start.map { when.timeIntervalSince($0) }
                lines.append((when, LoopLine(id: d.id, callsign: st.callsign, poll: poll, met: met, text: text)))
            }
        }
        // Newest first (holds first on a tie), then dealt round-robin across stations so one busy
        // station doesn't monopolise the loop.
        let sorted = lines.sorted { a, b in
            if a.0 != b.0 { return a.0 > b.0 }
            if a.1.poll.status.urgency != b.1.poll.status.urgency { return a.1.poll.status.urgency < b.1.poll.status.urgency }
            return a.1.id < b.1.id
        }.map(\.1)
        var queues: [String: [LoopLine]] = [:]
        var order: [String] = []
        for l in sorted {
            if queues[l.callsign] == nil { order.append(l.callsign) }
            queues[l.callsign, default: []].append(l)
        }
        var out: [LoopLine] = []
        var round = 0
        while out.count < max(limit, 0) {
            var took = false
            for sign in order {
                if let q = queues[sign], round < q.count, out.count < limit { out.append(q[round]); took = true }
            }
            if !took { break }
            round += 1
        }
        return out
    }

    /// Countdown as "HH:MM:SS" (hours cap at 99).
    public static func countdownClock(_ seconds: TimeInterval) -> String {
        let s = min(Int(max(0, seconds)), 99 * 3600 + 59 * 60 + 59)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    /// Horizontal crawl offset for a ticker of `width` points scrolling past a window `viewport` wide.
    public static func crawlOffset(t: Double, width: Double, viewport: Double, speed: Double = 30) -> Double {
        let span = width + viewport
        guard span > 0 else { return 0 }
        let x = (t * speed).truncatingRemainder(dividingBy: span)
        return viewport - (x < 0 ? x + span : x)
    }

    /// Grid columns for `count` stations in a space `width` wide, each at least `minWidth`.
    public static func columns(count: Int, width: Double, minWidth: Double) -> Int {
        guard count > 0 else { return 1 }
        let fit = max(1, Int(width / max(minWidth, 1)))
        return min(count, fit)
    }
}
