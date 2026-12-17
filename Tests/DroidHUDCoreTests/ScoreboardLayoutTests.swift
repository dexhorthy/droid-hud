import XCTest
@testable import DroidHUDCore

final class ScoreboardLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func p(_ id: String, _ s: ScoreboardStatus, team: String? = nil, started: TimeInterval? = nil,
                   active: TimeInterval? = nil, progress: Double? = nil) -> ScoreboardPlayer {
        ScoreboardPlayer(id: id, title: "droid \(id)", status: s, team: team,
                         startedAt: started.map { now.addingTimeInterval(-$0) },
                         lastActivity: active.map { now.addingTimeInterval(-$0) },
                         progress: progress)
    }

    func testWorkstreamsAreTeamsAndDoneIsTheScore() {
        let b = ScoreboardLayout.board([
            p("a", .working, team: "web", progress: 0.2), p("b", .done, team: "billing"),
            p("c", .done, team: "billing"), p("d", .waiting, team: "web", active: 30),
            p("e", .done, team: "web"), p("f", .error), p("g", .idle, team: "  "),
        ], now: now)
        XCTAssertEqual(b.teams.map(\.name), ["billing", "web", ScoreboardLayout.freeAgentsName])
        XCTAssertEqual(b.teams.map(\.score), [2, 1, 0])
        XCTAssertEqual(b.teams[1].timeouts, 1)
        XCTAssertEqual(b.teams[1].onField, 1)
        XCTAssertTrue(b.teams[2].isFreeAgents)
        XCTAssertEqual(b.teams[2].abbr, ScoreboardLayout.freeAgentsAbbr)
        XCTAssertEqual(b.teams[2].players.map(\.id), ["f", "g"], "blank workstreams join the free agents")
        XCTAssertEqual(b.totalScore, 3)
        XCTAssertEqual(b.timeouts, 1); XCTAssertEqual(b.fouls, 1); XCTAssertEqual(b.onField, 1)
        XCTAssertEqual(b.players, 7)
        XCTAssertEqual(b.leader?.name, "billing")
        XCTAssertEqual(b.team(of: "d")?.name, "web")
    }

    func testRosterOrderPutsNeedsYouFirst() {
        let b = ScoreboardLayout.board([
            p("done", .done, team: "x"), p("w1", .working, team: "x", progress: 0.3),
            p("w2", .working, team: "x", progress: 0.9), p("idle", .idle, team: "x"),
            p("wait", .waiting, team: "x", active: 10), p("err", .error, team: "x"),
        ], now: now)
        XCTAssertEqual(b.teams[0].players.map(\.id), ["wait", "err", "w2", "w1", "idle", "done"])
    }

    func testLeaderIsNilOnTiesAndZero() {
        XCTAssertNil(ScoreboardLayout.board([p("a", .working, team: "x")], now: now).leader)
        XCTAssertNil(ScoreboardLayout.board([p("a", .done, team: "x"), p("b", .done, team: "y")], now: now).leader)
        XCTAssertNil(ScoreboardLayout.board([p("a", .done), p("b", .done)], now: now).leader,
                     "free agents never lead")
    }

    func testEmptyBoard() {
        let b = ScoreboardLayout.board([], now: now)
        XCTAssertTrue(b.isEmpty)
        XCTAssertTrue(b.teams.isEmpty)
        XCTAssertNil(b.clock)
        XCTAssertNil(b.leader)
        XCTAssertTrue(b.plays.isEmpty)
        XCTAssertNil(ScoreboardLayout.tickerIndex(now: now, count: 0, reduceMotion: false))
    }

    func testSixtyDroidsKeepEveryone() {
        let teams = ["droid-hud", "billing", nil, "web"]
        let players = (0..<60).map { i in
            p("s\(i)", ScoreboardStatus.allCases[i % 5], team: teams[i % 4], started: Double(i * 60), active: Double(i))
        }
        let b = ScoreboardLayout.board(players, now: now)
        XCTAssertEqual(b.players, 60)
        XCTAssertEqual(b.teams.count, 4)
        XCTAssertEqual(Set(b.teams.flatMap(\.players).map(\.jersey)).count, 60)
        XCTAssertEqual(b.plays.count, 24)
    }

    func testAbbreviations() {
        XCTAssertEqual(ScoreboardLayout.abbreviation("droid-hud"), "DHU")
        XCTAssertEqual(ScoreboardLayout.abbreviation("billing"), "BIL")
        XCTAssertEqual(ScoreboardLayout.abbreviation("web"), "WEB")
        XCTAssertEqual(ScoreboardLayout.abbreviation("ai"), "AI-")
        XCTAssertEqual(ScoreboardLayout.abbreviation("Ship the new onboarding flow"), "STN")
        XCTAssertEqual(ScoreboardLayout.abbreviation("--"), "TBD")
        let codes = ScoreboardLayout.abbreviations(for: ["billing", "billing-v2", "bill", "billing"])
        XCTAssertEqual(codes.count, 3)
        XCTAssertEqual(Set(codes.values).count, 3, "codes are unique")
        XCTAssertTrue(codes.values.allSatisfy { $0.count == 3 })
    }

    func testProgressIsClampedAndStatText() {
        let b = ScoreboardLayout.board([p("a", .working, progress: 1.7), p("b", .working, started: 125),
                                        p("c", .waiting, active: 7200), p("f", .done)], now: now)
        XCTAssertEqual(b.line(id: "a")?.progress, 1)
        XCTAssertEqual(b.line(id: "a")?.statText, "100%")
        XCTAssertEqual(b.line(id: "b")?.statText, "2M")
        XCTAssertEqual(b.line(id: "c")?.statText, "2H")
        XCTAssertEqual(b.line(id: "f")?.statText, "FINAL")
        XCTAssertNil(b.line(id: "zzz"))
    }

    func testJerseysAreStableAndUnique() {
        XCTAssertEqual(ScoreboardLayout.jersey(for: "abc"), ScoreboardLayout.jersey(for: "abc"))
        let ids = (0..<60).map { "session-\($0)" }
        let js = ScoreboardLayout.jerseys(for: ids)
        XCTAssertEqual(Set(js.values).count, 60)
        XCTAssertTrue(js.values.allSatisfy { (0...99).contains($0) })
        XCTAssertEqual(js, ScoreboardLayout.jerseys(for: ids.reversed()), "order of input must not matter")
        XCTAssertEqual(ScoreboardLayout.jerseyText(7), "07")
        XCTAssertEqual(ScoreboardLayout.jerseyText(42), "42")
    }

    func testClockPeriodsAndOvertime() {
        let c0 = ScoreboardLayout.clock(elapsed: 0)
        XCTAssertEqual(c0.period, 1); XCTAssertEqual(c0.text, "60:00"); XCTAssertEqual(c0.periodLabel, "1ST")
        XCTAssertEqual(ScoreboardLayout.clock(elapsed: 61).text, "58:59")
        let c2 = ScoreboardLayout.clock(elapsed: 3600 * 2 + 1800)
        XCTAssertEqual(c2.period, 3); XCTAssertEqual(c2.periodLabel, "3RD"); XCTAssertEqual(c2.text, "30:00")
        XCTAssertFalse(c2.isOvertime)
        let ot = ScoreboardLayout.clock(elapsed: 3600 * 4 + 10)
        XCTAssertTrue(ot.isOvertime); XCTAssertEqual(ot.periodLabel, "OT")
        XCTAssertEqual(ScoreboardLayout.clock(elapsed: 3600 * 6 + 10).periodLabel, "3OT")
        XCTAssertEqual(ScoreboardLayout.clock(elapsed: -50).text, "60:00")
    }

    func testClockStartsAtEarliestActiveDroid() {
        let c = ScoreboardLayout.clock([p("a", .working, started: 100), p("b", .waiting, started: 4000),
                                        p("old", .done, started: 99_999)], now: now)
        XCTAssertEqual(c?.period, 2)
        XCTAssertEqual(c?.elapsed ?? 0, 4000, accuracy: 1e-6)
        let benchOnly = ScoreboardLayout.clock([p("old", .done, started: 50)], now: now)
        XCTAssertEqual(benchOnly?.elapsed ?? 0, 50, accuracy: 1e-6)
        XCTAssertNil(ScoreboardLayout.clock([p("x", .working)], now: now))
    }

    func testAgeText() {
        XCTAssertEqual(ScoreboardLayout.ageText(3), "NOW")
        XCTAssertEqual(ScoreboardLayout.ageText(45), "45S")
        XCTAssertEqual(ScoreboardLayout.ageText(720), "12M")
        XCTAssertEqual(ScoreboardLayout.ageText(3 * 3600 + 5), "3H")
        XCTAssertEqual(ScoreboardLayout.ageText(2 * 86_400), "2D")
    }

    func testPlaysAreNewestFirstWithCallsAndTeams() {
        let b = ScoreboardLayout.board([p("a", .working, team: "web", active: 50, progress: 0.62),
                                        p("c", .waiting, team: "billing", active: 5),
                                        p("d", .error, active: 500), p("n", .idle)], now: now)
        let plays = b.plays
        XCTAssertEqual(plays.map(\.id), ["c", "a", "d"], "droids with no timestamps make no play")
        XCTAssertEqual(plays[0].call, "TIMEOUT"); XCTAssertEqual(plays[0].detail, "NEEDS YOU")
        XCTAssertEqual(plays[0].teamAbbr, "BIL")
        XCTAssertEqual(plays[1].call, "DRIVES"); XCTAssertEqual(plays[1].detail, "62%")
        XCTAssertEqual(plays[2].call, "FOUL"); XCTAssertEqual(plays[2].teamAbbr, "F/A")
        XCTAssertEqual(ScoreboardLayout.plays([p("a", .done, active: 1), p("b", .done, active: 2)], limit: 1).count, 1)
    }

    func testTickerCyclesThroughRecentPlays() {
        let base = Date(timeIntervalSinceReferenceDate: 600)
        var seen = Set<Int>()
        for i in 0..<20 {
            let idx = ScoreboardLayout.tickerIndex(now: base.addingTimeInterval(Double(i) * 6), count: 12, reduceMotion: false)!
            XCTAssertTrue((0..<ScoreboardLayout.tickerDepth).contains(idx))
            seen.insert(idx)
        }
        XCTAssertEqual(seen.count, ScoreboardLayout.tickerDepth)
        XCTAssertEqual(ScoreboardLayout.tickerIndex(now: base, count: 3, reduceMotion: true), 0)
        XCTAssertEqual(ScoreboardLayout.tickerIndex(now: base, count: 1, reduceMotion: false), 0)
        XCTAssertEqual(ScoreboardLayout.tickerIndex(now: base, count: 12, reduceMotion: false),
                       ScoreboardLayout.tickerIndex(now: base.addingTimeInterval(5.9), count: 12, reduceMotion: false),
                       "a play holds for the whole dwell")
    }

    func testMatrixGlyphs() {
        let m = ScoreboardLayout.matrix("10")
        XCTAssertEqual(m.columns, 11); XCTAssertEqual(m.rows, 7)
        XCTAssertTrue(m.isLit(column: 2, row: 0), "top of the 1")
        XCTAssertFalse(m.isLit(column: 5, row: 3), "gap column stays dark")
        XCTAssertTrue(m.isLit(column: 6, row: 1), "left edge of the 0")
        let clock = ScoreboardLayout.matrix("12:34")
        XCTAssertEqual(clock.columns, 5 * 4 + 1 + 4)
        XCTAssertTrue(clock.isLit(column: 12, row: 2)); XCTAssertFalse(clock.isLit(column: 12, row: 3))
        XCTAssertEqual(ScoreboardLayout.matrix("").columns, 0)
        XCTAssertEqual(ScoreboardLayout.matrix(" ").cells.filter { $0 }.count, 0)
        for d in "0123456789" {
            let g = ScoreboardLayout.glyph(d)
            XCTAssertEqual(g.rows.count, 7)
            XCTAssertTrue(g.rows.allSatisfy { $0 < 32 })
            XCTAssertGreaterThan(g.rows.filter { $0 != 0 }.count, 3, "digit \(d) is drawn")
        }
        XCTAssertEqual(ScoreboardLayout.scoreText(7), " 7")
        XCTAssertEqual(ScoreboardLayout.scoreText(60), "60")
        XCTAssertEqual(ScoreboardLayout.scoreText(-3), " 0")
    }

    func testPitchFitsAndClamps() {
        XCTAssertEqual(ScoreboardLayout.pitch(columns: 11, width: 110, height: 70), 7)
        XCTAssertEqual(ScoreboardLayout.pitch(columns: 11, width: 44, height: 70), 4)
        XCTAssertEqual(ScoreboardLayout.pitch(columns: 11, width: 5, height: 5), 1.5)
        XCTAssertEqual(ScoreboardLayout.pitch(columns: 0, width: 100, height: 100), 1.5)
        let p = ScoreboardLayout.pitch(columns: 11, width: 50, height: 40)
        XCTAssertLessThanOrEqual(p * 11, 50); XCTAssertLessThanOrEqual(p * 7, 40)
    }

    func testStripPlan() {
        let wide = ScoreboardLayout.stripPlan(width: 1400, teams: 4)
        XCTAssertEqual(wide.teamCells, 4); XCTAssertEqual(wide.hiddenTeams, 0); XCTAssertTrue(wide.showTicker)
        let preset = ScoreboardLayout.stripPlan(width: 900, teams: 4)
        XCTAssertEqual(preset.teamCells, 4); XCTAssertTrue(preset.showTicker)
        let many = ScoreboardLayout.stripPlan(width: 900, teams: 12)
        XCTAssertTrue(many.showTicker)
        XCTAssertEqual(many.teamCells + many.hiddenTeams, 12)
        XCTAssertGreaterThan(many.hiddenTeams, 0)
        let used = ScoreboardLayout.stripClockWidth + ScoreboardLayout.stripTallyWidth
            + Double(many.teamCells) * ScoreboardLayout.stripTeamWidth + ScoreboardLayout.stripMoreWidth
            + ScoreboardLayout.stripTickerMin
        XCTAssertLessThanOrEqual(used, 900)
        let narrow = ScoreboardLayout.stripPlan(width: 400, teams: 5)
        XCTAssertFalse(narrow.showTicker); XCTAssertGreaterThanOrEqual(narrow.teamCells, 1)
        XCTAssertEqual(ScoreboardLayout.stripPlan(width: 900, teams: 0).teamCells, 0)
    }
}
