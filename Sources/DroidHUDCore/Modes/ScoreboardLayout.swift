import Foundation

/// Pure maths for the Scoreboard HUD mode: workstreams are teams, droids are players,
/// a team scores one point per finished droid, and the game clock runs from the first kickoff.
public enum ScoreboardStatus: String, CaseIterable, Sendable {
    // Raw values match the app's `ModeStatus`, so the view maps with `init(rawValue:)`.
    case working, waiting, idle, error, done

    /// Roster order inside a team: needs you, then fouls, then the field, the bench and finals.
    public var rosterRank: Int {
        switch self {
        case .waiting: return 0
        case .error: return 1
        case .working: return 2
        case .idle: return 3
        case .done: return 4
        }
    }
}

public struct ScoreboardPlayer: Equatable, Sendable {
    public let id: String
    public let title: String
    public let status: ScoreboardStatus
    /// Workstream name; nil puts the droid with the free agents.
    public let team: String?
    public let startedAt: Date?
    public let lastActivity: Date?
    public let progress: Double?

    public init(id: String, title: String, status: ScoreboardStatus, team: String? = nil, startedAt: Date? = nil,
                lastActivity: Date? = nil, progress: Double? = nil) {
        self.id = id; self.title = title; self.status = status; self.team = team; self.startedAt = startedAt
        self.lastActivity = lastActivity; self.progress = progress
    }
}

/// One roster row on the board.
public struct ScoreboardLine: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let status: ScoreboardStatus
    public let jersey: Int
    /// Clamped to 0...1, nil when unknown.
    public let progress: Double?
    /// Seconds since the droid last did something (falls back to its start), nil when unknown.
    public let idleFor: TimeInterval?
    /// Seconds on the field since `startedAt`, nil when unknown.
    public let onField: TimeInterval?

    public var jerseyText: String { ScoreboardLayout.jerseyText(jersey) }

    /// The right-hand stat: progress while working, time waiting otherwise, FINAL when done.
    public var statText: String {
        switch status {
        case .working:
            if let p = progress { return "\(Int((p * 100).rounded()))%" }
            return onField.map(ScoreboardLayout.ageText) ?? "--"
        case .waiting, .error, .idle:
            return idleFor.map(ScoreboardLayout.ageText) ?? "--"
        case .done:
            return "FINAL"
        }
    }
}

/// A workstream on the board.
public struct ScoreboardTeam: Equatable, Identifiable, Sendable {
    /// The workstream name, or `ScoreboardLayout.freeAgentsID`.
    public let id: String
    public let name: String
    /// Three-letter code, unique on the board.
    public let abbr: String
    public let isFreeAgents: Bool
    /// Roster order: waiting, error, working (furthest along first), idle, done.
    public let players: [ScoreboardLine]

    /// One point per finished droid.
    public var score: Int { count(.done) }
    public var onField: Int { count(.working) }
    public var timeouts: Int { count(.waiting) }
    public var fouls: Int { count(.error) }
    public var bench: Int { count(.idle) }
    public func count(_ s: ScoreboardStatus) -> Int { players.filter { $0.status == s }.count }
}

public struct ScoreboardClock: Equatable, Sendable {
    /// 1-based. Periods 1...4 are regulation; 5 and up are overtime.
    public let period: Int
    public let elapsed: TimeInterval
    /// Seconds left in the current period, in (0, periodLength].
    public let remaining: TimeInterval

    public var isOvertime: Bool { period > ScoreboardLayout.regulationPeriods }
    /// "1ST" ... "4TH", then "OT", "2OT", "3OT".
    public var periodLabel: String { ScoreboardLayout.periodLabel(period) }
    /// "MM:SS" counting down inside the period.
    public var text: String { ScoreboardLayout.clockText(remaining) }
}

public struct ScoreboardPlay: Equatable, Identifiable, Sendable {
    public let id: String
    public let at: Date
    public let jersey: Int
    public let title: String
    public let status: ScoreboardStatus
    public let teamAbbr: String
    /// Sports verb for the status ("DRIVES", "TIMEOUT", "FOUL", "SCORES", "BENCHED").
    public let call: String
    /// Plain meaning ("62%", "NEEDS YOU", "ERROR", "DONE", "IDLE").
    public let detail: String
}

public struct ScoreboardBoard: Equatable, Sendable {
    /// Standings: highest score first, free agents last.
    public let teams: [ScoreboardTeam]
    public let clock: ScoreboardClock?
    /// Newest first.
    public let plays: [ScoreboardPlay]

    public var isEmpty: Bool { teams.allSatisfy { $0.players.isEmpty } }
    public var players: Int { teams.reduce(0) { $0 + $1.players.count } }
    public var totalScore: Int { teams.reduce(0) { $0 + $1.score } }
    public var onField: Int { teams.reduce(0) { $0 + $1.onField } }
    public var timeouts: Int { teams.reduce(0) { $0 + $1.timeouts } }
    public var fouls: Int { teams.reduce(0) { $0 + $1.fouls } }

    /// The leading team, nil when nobody has scored or the top score is tied.
    public var leader: ScoreboardTeam? {
        let real = teams.filter { !$0.isFreeAgents }
        guard let top = real.first, top.score > 0 else { return nil }
        if real.count > 1 && real[1].score == top.score { return nil }
        return top
    }

    public func line(id: String) -> ScoreboardLine? {
        for t in teams { if let l = t.players.first(where: { $0.id == id }) { return l } }
        return nil
    }

    public func team(of playerID: String) -> ScoreboardTeam? {
        teams.first { t in t.players.contains { $0.id == playerID } }
    }
}

public enum ScoreboardLayout {
    public static let periodLength: TimeInterval = 3600
    public static let regulationPeriods = 4
    /// How long each play holds the play-by-play line before the next one.
    public static let tickerDwell: TimeInterval = 6
    /// How many recent plays the ticker cycles through.
    public static let tickerDepth = 5
    public static let freeAgentsID = "\u{0}free-agents"
    public static let freeAgentsName = "Free agents"
    public static let freeAgentsAbbr = "F/A"

    // MARK: Board

    public static func board(_ players: [ScoreboardPlayer], now: Date, playLimit: Int = 24) -> ScoreboardBoard {
        let jerseys = jerseys(for: players.map(\.id))
        var order: [String] = []
        var groups: [String: [ScoreboardLine]] = [:]
        for p in players {
            let key = teamKey(p.team)
            if groups[key] == nil { order.append(key); groups[key] = [] }
            groups[key]?.append(line(p, jersey: jerseys[p.id] ?? 0, now: now))
        }
        let names = order.filter { $0 != freeAgentsID }
        let codes = abbreviations(for: names)
        var teams: [ScoreboardTeam] = order.map { key in
            let free = key == freeAgentsID
            return ScoreboardTeam(id: key, name: free ? freeAgentsName : key,
                                  abbr: free ? freeAgentsAbbr : (codes[key] ?? "TBD"),
                                  isFreeAgents: free, players: sortRoster(groups[key] ?? []))
        }
        teams.sort(by: standingsOrder)
        var abbrByPlayer: [String: String] = [:]
        for t in teams { for l in t.players { abbrByPlayer[l.id] = t.abbr } }
        return ScoreboardBoard(teams: teams, clock: clock(players, now: now),
                               plays: plays(players, jerseys: jerseys, teams: abbrByPlayer, limit: playLimit))
    }

    static func teamKey(_ team: String?) -> String {
        guard let t = team?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return freeAgentsID }
        return t
    }

    static func line(_ p: ScoreboardPlayer, jersey: Int, now: Date) -> ScoreboardLine {
        ScoreboardLine(id: p.id, title: p.title, status: p.status, jersey: jersey,
                       progress: p.progress.map { min(max($0, 0), 1) },
                       idleFor: (p.lastActivity ?? p.startedAt).map { max(0, now.timeIntervalSince($0)) },
                       onField: p.startedAt.map { max(0, now.timeIntervalSince($0)) })
    }

    public static func sortRoster(_ lines: [ScoreboardLine]) -> [ScoreboardLine] {
        lines.sorted { a, b in
            if a.status != b.status { return a.status.rosterRank < b.status.rosterRank }
            if a.status == .working, (a.progress ?? -1) != (b.progress ?? -1) {
                return (a.progress ?? -1) > (b.progress ?? -1)
            }
            if a.status == .waiting || a.status == .error, (a.idleFor ?? -1) != (b.idleFor ?? -1) {
                return (a.idleFor ?? -1) > (b.idleFor ?? -1)
            }
            return a.id < b.id
        }
    }

    /// Highest score first, then the bigger roster, then name; free agents always last.
    public static func standingsOrder(_ a: ScoreboardTeam, _ b: ScoreboardTeam) -> Bool {
        if a.isFreeAgents != b.isFreeAgents { return b.isFreeAgents }
        if a.score != b.score { return a.score > b.score }
        if a.players.count != b.players.count { return a.players.count > b.players.count }
        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }

    // MARK: Team codes

    /// A three-letter code: initials of a multi-word name topped up from its last word,
    /// or the first three letters of a single word. "droid-hud" is "DHU", "billing" is "BIL".
    public static func abbreviation(_ name: String) -> String {
        let words = name.uppercased()
            .split { !($0.isLetter || $0.isNumber) }
            .map(String.init)
        guard let first = words.first else { return "TBD" }
        if words.count == 1 { return String(first.prefix(3)).padding(toLength: 3, withPad: "-", startingAt: 0) }
        var code = String(words.prefix(3).compactMap(\.first))
        if code.count < 3, let last = words.last {
            code += last.dropFirst().prefix(3 - code.count)
        }
        return code.count < 3 ? code.padding(toLength: 3, withPad: "-", startingAt: 0) : code
    }

    /// Unique codes for every name. A clash keeps two letters and adds a digit, in name order.
    public static func abbreviations(for names: [String]) -> [String: String] {
        var out: [String: String] = [:]
        var taken: Set<String> = [freeAgentsAbbr]
        for name in Set(names).sorted() {
            var code = abbreviation(name)
            var n = 2
            while taken.contains(code) && n < 100 {
                code = String(abbreviation(name).prefix(n < 10 ? 2 : 1)) + "\(n)"
                n += 1
            }
            taken.insert(code); out[name] = code
        }
        return out
    }

    // MARK: Jerseys

    /// Stable 0...99 number from the id, so a droid keeps its jersey across refreshes.
    public static func jersey(for id: String) -> Int {
        var h: UInt64 = 0xcbf29ce484222325
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Int(h % 100)
    }

    /// Jerseys for a whole roster. Collisions move to the next free number, in id order,
    /// so numbers are unique while there are at most 100 droids.
    public static func jerseys(for ids: [String]) -> [String: Int] {
        var taken = Set<Int>(), out: [String: Int] = [:]
        for id in Set(ids).sorted() {
            var n = jersey(for: id)
            if taken.count < 100 { while taken.contains(n) { n = (n + 1) % 100 } }
            taken.insert(n); out[id] = n
        }
        return out
    }

    public static func jerseyText(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    // MARK: Clock

    /// The game starts when the earliest unfinished droid took the field (falling back to any droid).
    public static func clock(_ players: [ScoreboardPlayer], now: Date) -> ScoreboardClock? {
        let active = players.filter { $0.status != .done && $0.status != .idle }.compactMap(\.startedAt)
        guard let start = (active.isEmpty ? players.compactMap(\.startedAt) : active).min() else { return nil }
        return clock(elapsed: now.timeIntervalSince(start))
    }

    public static func clock(elapsed raw: TimeInterval) -> ScoreboardClock {
        let elapsed = max(0, raw)
        let index = Int(elapsed / periodLength)
        let into = elapsed - Double(index) * periodLength
        return ScoreboardClock(period: index + 1, elapsed: elapsed, remaining: periodLength - into)
    }

    public static func periodLabel(_ period: Int) -> String {
        switch period {
        case ...1: return "1ST"
        case 2: return "2ND"
        case 3: return "3RD"
        case 4: return "4TH"
        case 5: return "OT"
        default: return "\(period - regulationPeriods)OT"
        }
    }

    public static func clockText(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        let m = s / 60, r = s % 60
        return (m < 10 ? "0\(m)" : "\(m)") + ":" + (r < 10 ? "0\(r)" : "\(r)")
    }

    /// Compact age: "NOW", "45S", "12M", "3H", "2D".
    public static func ageText(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 10 { return "NOW" }
        if s < 60 { return "\(Int(s))S" }
        if s < 3600 { return "\(Int(s / 60))M" }
        if s < 86_400 { return "\(Int(s / 3600))H" }
        return "\(Int(s / 86_400))D"
    }

    // MARK: Play-by-play

    public static func call(for status: ScoreboardStatus, progress: Double?) -> (call: String, detail: String) {
        switch status {
        case .working:
            if let p = progress { return ("DRIVES", "\(Int((min(max(p, 0), 1) * 100).rounded()))%") }
            return ("ON THE BALL", "WORKING")
        case .waiting: return ("TIMEOUT", "NEEDS YOU")
        case .error: return ("FOUL", "ERROR")
        case .done: return ("SCORES", "DONE")
        case .idle: return ("BENCHED", "IDLE")
        }
    }

    /// One play per droid at its latest activity, newest first.
    public static func plays(_ players: [ScoreboardPlayer], jerseys: [String: Int]? = nil,
                             teams: [String: String] = [:], limit: Int = 24) -> [ScoreboardPlay] {
        let js = jerseys ?? self.jerseys(for: players.map(\.id))
        let plays: [ScoreboardPlay] = players.compactMap { p in
            guard let at = p.lastActivity ?? p.startedAt else { return nil }
            let c = call(for: p.status, progress: p.progress)
            return ScoreboardPlay(id: p.id, at: at, jersey: js[p.id] ?? 0, title: p.title, status: p.status,
                                  teamAbbr: teams[p.id] ?? freeAgentsAbbr, call: c.call, detail: c.detail)
        }
        return Array(plays.sorted { $0.at != $1.at ? $0.at > $1.at : $0.id < $1.id }.prefix(max(0, limit)))
    }

    /// Which recent play the ticker shows at `now`. It holds the newest play under Reduce Motion.
    public static func tickerIndex(now: Date, count: Int, reduceMotion: Bool) -> Int? {
        guard count > 0 else { return nil }
        if reduceMotion { return 0 }
        let depth = min(count, tickerDepth)
        let slot = Int((now.timeIntervalSinceReferenceDate / tickerDwell).rounded(.down))
        return ((slot % depth) + depth) % depth
    }

    // MARK: Dot-matrix face

    /// A glyph on the 7-row board. Each row holds `width` bits, most significant bit leftmost.
    public struct Glyph: Equatable, Sendable {
        public let width: Int
        public let rows: [UInt8]
    }

    public static let matrixRows = 7

    public static func glyph(_ c: Character) -> Glyph {
        switch c {
        case "0": return Glyph(width: 5, rows: [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110])
        case "1": return Glyph(width: 5, rows: [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110])
        case "2": return Glyph(width: 5, rows: [0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b01000, 0b11111])
        case "3": return Glyph(width: 5, rows: [0b11111, 0b00010, 0b00100, 0b00010, 0b00001, 0b10001, 0b01110])
        case "4": return Glyph(width: 5, rows: [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010])
        case "5": return Glyph(width: 5, rows: [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110])
        case "6": return Glyph(width: 5, rows: [0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110])
        case "7": return Glyph(width: 5, rows: [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000])
        case "8": return Glyph(width: 5, rows: [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110])
        case "9": return Glyph(width: 5, rows: [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100])
        case ":": return Glyph(width: 1, rows: [0, 0, 1, 0, 1, 0, 0])
        case "-": return Glyph(width: 5, rows: [0, 0, 0, 0b11111, 0, 0, 0])
        default: return Glyph(width: 5, rows: Array(repeating: 0, count: 7))
        }
    }

    /// A lit/unlit grid for `text`, glyphs separated by one dark column.
    public struct Matrix: Equatable, Sendable {
        public let columns: Int
        public let rows: Int
        /// Row-major, `columns * rows` cells.
        public let cells: [Bool]
        public func isLit(column: Int, row: Int) -> Bool { cells[row * columns + column] }
    }

    public static func matrix(_ text: String) -> Matrix {
        let glyphs = text.map(glyph)
        let columns = max(0, glyphs.reduce(0) { $0 + $1.width } + glyphs.count - 1)
        var cells = Array(repeating: false, count: columns * matrixRows)
        var x = 0
        for g in glyphs {
            for r in 0..<matrixRows {
                for c in 0..<g.width where g.rows[r] >> UInt8(g.width - 1 - c) & 1 == 1 {
                    cells[r * columns + x + c] = true
                }
            }
            x += g.width + 1
        }
        return Matrix(columns: columns, rows: matrixRows, cells: cells)
    }

    /// Score as shown on the board: at least two cells wide, with a dark leading cell.
    public static func scoreText(_ n: Int) -> String {
        let v = max(0, min(n, 999))
        return v < 10 ? " \(v)" : "\(v)"
    }

    /// Largest whole-or-half point pitch that fits `columns x rows` cells inside `width x height`,
    /// clamped to `range` so tiny boards stay legible and huge ones stay calm.
    public static func pitch(columns: Int, rows: Int = matrixRows, width: Double, height: Double,
                             range: ClosedRange<Double> = 1.5...7) -> Double {
        guard columns > 0, rows > 0, width > 0, height > 0 else { return range.lowerBound }
        let fit = min(width / Double(columns), height / Double(rows))
        return min(max((fit * 2).rounded(.down) / 2, range.lowerBound), range.upperBound)
    }

    // MARK: Strip

    /// What the broadcast score bug has room for.
    public struct StripPlan: Equatable, Sendable {
        public let teamCells: Int
        /// Teams that did not fit, shown as "+N".
        public let hiddenTeams: Int
        public let showTicker: Bool
    }

    public static let stripClockWidth = 128.0
    public static let stripTeamWidth = 96.0
    public static let stripTallyWidth = 112.0
    public static let stripTickerMin = 220.0
    public static let stripMoreWidth = 40.0

    /// Team cells fill the bug first; the play-by-play gets the rest when it has at least `stripTickerMin`.
    public static func stripPlan(width: Double, teams: Int) -> StripPlan {
        let room = max(0, width - stripClockWidth - stripTallyWidth)
        guard teams > 0 else { return StripPlan(teamCells: 0, hiddenTeams: 0, showTicker: room >= stripTickerMin) }
        let all = Double(teams) * stripTeamWidth
        if all + stripTickerMin <= room { return StripPlan(teamCells: teams, hiddenTeams: 0, showTicker: true) }
        let tickerRoom = room - stripTickerMin - stripMoreWidth
        let withTicker = Int(max(0, tickerRoom) / stripTeamWidth)
        if withTicker >= min(teams, 2) {
            return StripPlan(teamCells: withTicker, hiddenTeams: teams - withTicker, showTicker: true)
        }
        if all <= room { return StripPlan(teamCells: teams, hiddenTeams: 0, showTicker: false) }
        let fit = max(1, Int(max(0, room - stripMoreWidth) / stripTeamWidth))
        let shown = min(fit, teams)
        return StripPlan(teamCells: shown, hiddenTeams: teams - shown, showTicker: false)
    }
}
