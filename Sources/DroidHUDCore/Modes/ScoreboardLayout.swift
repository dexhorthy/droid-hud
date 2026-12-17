import Foundation

/// Pure maths for the Scoreboard HUD mode: teams, jersey numbers, the game clock,
/// play-by-play and a 5x7 dot-matrix face for the board's numbers.
///
/// Home is everyone working. Away is everyone who needs you (waiting) or has failed (error).
/// Idle and done droids sit on the bench.
public enum ScoreboardStatus: String, CaseIterable, Sendable {
    // Raw values match the app's `ModeStatus`, so the view maps with `init(rawValue:)`.
    case working, waiting, idle, error, done
}

public enum ScoreboardTeam: String, CaseIterable, Sendable {
    case home, away, bench

    public init(_ status: ScoreboardStatus) {
        switch status {
        case .working: self = .home
        case .waiting, .error: self = .away
        case .idle, .done: self = .bench
        }
    }
}

public struct ScoreboardPlayer: Equatable, Sendable {
    public let id: String
    public let title: String
    public let status: ScoreboardStatus
    public let startedAt: Date?
    public let lastActivity: Date?
    public let progress: Double?
    public let tokens: Int?

    public init(id: String, title: String, status: ScoreboardStatus, startedAt: Date? = nil,
                lastActivity: Date? = nil, progress: Double? = nil, tokens: Int? = nil) {
        self.id = id; self.title = title; self.status = status; self.startedAt = startedAt
        self.lastActivity = lastActivity; self.progress = progress; self.tokens = tokens
    }
}

/// One roster row on the board.
public struct ScoreboardLine: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let status: ScoreboardStatus
    public let team: ScoreboardTeam
    public let jersey: Int
    /// Clamped to 0...1, nil when unknown.
    public let progress: Double?
    /// Seconds since the droid last did something (falls back to its start), nil when unknown.
    public let idleFor: TimeInterval?
    /// Seconds on the field since `startedAt`, nil when unknown.
    public let onField: TimeInterval?
    public let tokens: Int?

    public var jerseyText: String { ScoreboardLayout.jerseyText(jersey) }

    /// The right-hand stat: progress for the home side, time spent waiting for the away side.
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
    public let team: ScoreboardTeam
    /// Sports verb for the status ("DRIVES", "TIMEOUT", "FOUL", "SCORES", "BENCHED").
    public let call: String
    /// Plain meaning ("62%", "NEEDS YOU", "ERROR", "DONE", "IDLE").
    public let detail: String
}

public struct ScoreboardBoard: Equatable, Sendable {
    public let home: [ScoreboardLine]
    public let away: [ScoreboardLine]
    public let bench: [ScoreboardLine]
    public let clock: ScoreboardClock?
    /// Newest first.
    public let plays: [ScoreboardPlay]

    public var homeScore: Int { home.count }
    public var awayScore: Int { away.count }
    public var waitingCount: Int { away.filter { $0.status == .waiting }.count }
    public var errorCount: Int { away.filter { $0.status == .error }.count }
    public var finals: Int { bench.filter { $0.status == .done }.count }
    public var idleCount: Int { bench.filter { $0.status == .idle }.count }
    public var isEmpty: Bool { home.isEmpty && away.isEmpty && bench.isEmpty }

    /// The ball goes to whoever acts next: away when a droid needs you, home while droids work.
    public var possession: ScoreboardTeam? {
        if waitingCount > 0 { return .away }
        if !home.isEmpty { return .home }
        if !away.isEmpty { return .away }
        return nil
    }

    /// Mean known progress across the home side, nil when none is known.
    public var homeProgress: Double? {
        let ps = home.compactMap(\.progress)
        return ps.isEmpty ? nil : ps.reduce(0, +) / Double(ps.count)
    }

    public var totalTokens: Int { (home + away + bench).compactMap(\.tokens).reduce(0, +) }

    /// The droid that has been waiting on you longest, if any.
    public var longestWait: ScoreboardLine? { away.first { $0.status == .waiting } }

    public func line(id: String) -> ScoreboardLine? {
        home.first { $0.id == id } ?? away.first { $0.id == id } ?? bench.first { $0.id == id }
    }
}

public enum ScoreboardLayout {
    public static let periodLength: TimeInterval = 3600
    public static let regulationPeriods = 4
    /// How long each play holds the play-by-play line before the next one.
    public static let tickerDwell: TimeInterval = 6
    /// How many recent plays the ticker cycles through.
    public static let tickerDepth = 5

    // MARK: Board

    public static func board(_ players: [ScoreboardPlayer], now: Date, playLimit: Int = 24) -> ScoreboardBoard {
        let jerseys = jerseys(for: players.map(\.id))
        var home: [ScoreboardLine] = [], away: [ScoreboardLine] = [], bench: [ScoreboardLine] = []
        for p in players {
            let line = ScoreboardLine(
                id: p.id, title: p.title, status: p.status, team: ScoreboardTeam(p.status),
                jersey: jerseys[p.id] ?? 0,
                progress: p.progress.map { min(max($0, 0), 1) },
                idleFor: (p.lastActivity ?? p.startedAt).map { max(0, now.timeIntervalSince($0)) },
                onField: p.startedAt.map { max(0, now.timeIntervalSince($0)) },
                tokens: p.tokens)
            switch line.team {
            case .home: home.append(line)
            case .away: away.append(line)
            case .bench: bench.append(line)
            }
        }
        home.sort { a, b in
            switch (a.progress, b.progress) {
            case let (x?, y?) where x != y: return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default: break
            }
            if (a.onField ?? -1) != (b.onField ?? -1) { return (a.onField ?? -1) > (b.onField ?? -1) }
            return a.id < b.id
        }
        away.sort { a, b in
            if a.status != b.status { return a.status == .waiting }
            if (a.idleFor ?? -1) != (b.idleFor ?? -1) { return (a.idleFor ?? -1) > (b.idleFor ?? -1) }
            return a.id < b.id
        }
        bench.sort { a, b in
            if a.status != b.status { return a.status == .done }
            if (a.idleFor ?? .infinity) != (b.idleFor ?? .infinity) {
                return (a.idleFor ?? .infinity) < (b.idleFor ?? .infinity)
            }
            return a.id < b.id
        }
        return ScoreboardBoard(home: home, away: away, bench: bench,
                               clock: clock(players, now: now),
                               plays: plays(players, jerseys: jerseys, limit: playLimit))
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

    /// The game starts when the earliest active droid took the field (falling back to any droid).
    public static func clock(_ players: [ScoreboardPlayer], now: Date) -> ScoreboardClock? {
        let active = players.filter { ScoreboardTeam($0.status) != .bench }.compactMap(\.startedAt)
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
    public static func plays(_ players: [ScoreboardPlayer], jerseys: [String: Int]? = nil, limit: Int = 24) -> [ScoreboardPlay] {
        let js = jerseys ?? self.jerseys(for: players.map(\.id))
        let plays: [ScoreboardPlay] = players.compactMap { p in
            guard let at = p.lastActivity ?? p.startedAt else { return nil }
            let c = call(for: p.status, progress: p.progress)
            return ScoreboardPlay(id: p.id, at: at, jersey: js[p.id] ?? 0, title: p.title, status: p.status,
                                  team: ScoreboardTeam(p.status), call: c.call, detail: c.detail)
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

    /// What the long, narrow strip has room for.
    public struct StripPlan: Equatable, Sendable {
        public let showTicker: Bool
        public let showLineup: Bool
        public let showPeriod: Bool
        /// How many lineup marks fit before collapsing the rest into "+N".
        public let lineupCapacity: Int
    }

    public static func stripPlan(width: Double, height: Double, droids: Int) -> StripPlan {
        // The board block (home, clock, away) needs about 7.5 board heights.
        let board = height * 7.5
        let rest = width - board
        let showTicker = rest >= 240
        let lineupWidth = rest - 360
        let mark = 14.0
        let capacity = lineupWidth >= mark * 4 ? Int(lineupWidth / mark) : 0
        return StripPlan(showTicker: showTicker, showLineup: capacity > 0 && droids > 0,
                         showPeriod: width >= 520, lineupCapacity: capacity)
    }
}
