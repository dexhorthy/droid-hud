import XCTest
@testable import DroidHUDCore

final class MissionControlLayoutTests: XCTestCase {
    typealias L = MissionControlLayout
    let now = ModeDroid.demoNow

    func d(_ id: String, _ s: ModeStatus, ws: String? = nil, title: String? = nil, started: Double? = -600,
           last: Double? = -10) -> ModeDroid {
        ModeDroid(id: id, title: title ?? "T \(id)", status: s, workstream: ws,
                  startedAt: started.map { now.addingTimeInterval($0) }, lastActivity: last.map { now.addingTimeInterval($0) })
    }

    func testStationsAreWorkstreamsNamedInFullWithUnassignedLast() {
        let st = L.stations(ModeDroid.demo(count: 60))
        XCTAssertEqual(Set(st.compactMap(\.workstream)), ["billing", "droid-hud", "web"])
        XCTAssertEqual(st.reduce(0) { $0 + $1.droids.count }, 60)
        let calm = L.stations([d("a", .idle, ws: "zeta"), d("b", .idle, ws: "alpha"), d("c", .idle)])
        XCTAssertEqual(calm.map(\.name), ["alpha", "zeta", "Unassigned"])
        XCTAssertEqual(L.stations(ModeDroid.demo(count: 30)).map(\.id), L.stations(ModeDroid.demo(count: 30).reversed()).map(\.id))
    }

    func testStationsOrderByCallAndPollIsTheMostUrgentDroid() {
        let st = L.stations([d("a", .idle, ws: "a-idle"), d("b", .working, ws: "b-go"), d("c", .waiting, ws: "c-hold"),
                             d("d", .working, ws: "c-hold"), d("e", .error, ws: "d-nogo")])
        XCTAssertEqual(st.map(\.name), ["c-hold", "d-nogo", "b-go", "a-idle"])
        XCTAssertEqual(st.map(\.poll), [.hold, .noGo, .go, .standby])
        XCTAssertEqual(st[0].droids.first?.id, "c")
        XCTAssertEqual(L.overall(st), .hold)
        XCTAssertEqual(L.overall([]), .standby)
        XCTAssertEqual(L.Poll.hold.word, "HOLD"); XCTAssertEqual(L.Poll.noGo.word, "NO-GO")
    }

    func testSharedPrefixIsDroppedOnlyWhenSharedInTheStation() {
        let ds = [d("a", .working, ws: "w", title: "Mac views: Radar, RTS"), d("b", .working, ws: "w", title: "Mac views: Subway"),
                  d("c", .idle, ws: "w", title: "Mac: minimal restyle"), d("e", .idle, ws: "other", title: "Mac views: Kanban"),
                  d("f", .idle, ws: "w", title: "Fix: login"), d("g", .idle, ws: "w", title: "Ratio 3:2 tests")]
        let t = L.titles(L.stations(ds))
        XCTAssertEqual(t["a"], "Radar, RTS")
        XCTAssertEqual(t["b"], "Subway")
        XCTAssertEqual(t["c"], "Mac: minimal restyle")
        XCTAssertEqual(t["e"], "Mac views: Kanban", "alone in its station, so the prefix stays")
        XCTAssertEqual(t["f"], "Fix: login")
        XCTAssertEqual(t["g"], "Ratio 3:2 tests")
    }

    func testRowsAreSharedOutTopFirstAndFoldedStationsCostOneLine() {
        let st = L.stations((0..<6).flatMap { w in (0..<4).map { d("\(w)-\($0)", .working, ws: "w\(w)") } })
        func rows(_ h: Double, cols: Int = 1, _ s: [L.Station]? = nil) -> [Int] {
            L.rows(s ?? st, columns: cols, height: h, header: 26, row: 19, gap: 10)
        }
        // 6 folded stations x (26 header + 10 gap) = 216; a first row costs 2 x 19 (the droid and "+N").
        XCTAssertEqual(rows(216), [0, 0, 0, 0, 0, 0])
        XCTAssertEqual(rows(216 + 2 * 38), [1, 1, 0, 0, 0, 0])
        XCTAssertEqual(rows(216 + 6 * 38 + 19), [2, 1, 1, 1, 1, 1], "the next round starts at the top")
        XCTAssertEqual(rows(10_000), Array(repeating: 3, count: 6))
        XCTAssertEqual(rows(3 * (36 + 4 * 19), cols: 2), Array(repeating: 3, count: 6))
        XCTAssertEqual(rows(100, []), [])
        // A station with one droid needs no "+N" row.
        XCTAssertEqual(rows(26 + 10 + 19, L.stations([d("a", .idle, ws: "w")])), [1])
        XCTAssertEqual(L.stationsHeight(st, rows: [0, 0, 0, 0, 0, 0], columns: 1, header: 26, row: 19, gap: 10), 216)
    }

    func testNoGoDroidsAreListedEvenPastTheHeight() {
        let st = L.stations([d("a", .working, ws: "a"), d("b", .working, ws: "a"),
                             d("e1", .error, ws: "z"), d("e2", .error, ws: "z"), d("g", .working, ws: "z")])
        XCTAssertEqual(st.map(\.name), ["z", "a"])
        XCTAssertEqual(L.rows(st, columns: 1, height: 0, header: 26, row: 19, gap: 10), [2, 0])
    }

    func testListingWithoutPinnedDroidsStillCountsThem() {
        let st = L.stations([d("h", .waiting, ws: "w"), d("g", .working, ws: "w"), d("s", .done, ws: "w")])[0]
        let rest = st.listing(without: ["h"])
        XCTAssertEqual(rest.droids.map(\.id), ["g", "s"])
        XCTAssertEqual(rest.poll, .hold)
        XCTAssertEqual(rest.tally.map(\.poll), [.hold, .go, .safed])
        XCTAssertEqual(rest.tally.map(\.count), [1, 1, 1])
    }

    func testSeededLoopUsesRealTimestampsNewestFirst() {
        let ds = [d("go", .working, started: -900, last: -5), d("idle", .idle, started: -9000, last: -300),
                  d("hold", .waiting, started: -600, last: -60), d("none", .idle, started: nil, last: nil)]
        let loop = L.Loop(seed: ds)
        XCTAssertEqual(loop.events.map(\.droidId), ["hold", "idle", "go"])
        XCTAssertEqual(loop.events.map(\.poll), [.hold, .standby, .go])
        XCTAssertEqual(loop.events[2].at, now.addingTimeInterval(-900), "a working droid is logged when it started")
        XCTAssertTrue(loop.events.allSatisfy(\.seeded))
        XCTAssertEqual(L.Loop(seed: ModeDroid.demo(count: 60), limit: 10).events.count, 10)
        XCTAssertTrue(L.Loop(seed: []).events.isEmpty)
    }

    func testObserveLogsOnlyRealChanges() {
        var loop = L.Loop(seed: [d("a", .working), d("b", .idle)])
        let before = loop.events
        loop.observe([d("a", .working), d("b", .idle)], now: now)
        XCTAssertEqual(loop.events, before, "no change, no line")
        let t1 = now.addingTimeInterval(30)
        loop.observe([d("a", .waiting), d("b", .idle)], now: t1)
        XCTAssertEqual(loop.events.first, L.LoopEvent(droidId: "a", poll: .hold, at: t1))
        XCTAssertFalse(loop.events[0].seeded, "an observed change is not seeded")
        let t2 = now.addingTimeInterval(60)
        loop.observe([d("a", .waiting), d("b", .idle), d("c", .working, started: 45)], now: t2)
        XCTAssertEqual(loop.events.first, L.LoopEvent(droidId: "c", poll: .go, at: now.addingTimeInterval(45)),
                       "a droid that started since the last snapshot is logged at its start time")
        loop.observe([d("b", .idle)], now: now.addingTimeInterval(90))
        XCTAssertEqual(loop.events.count, before.count + 2, "a droid leaving adds nothing")
        loop.observe([d("b", .idle), d("a", .done)], now: now.addingTimeInterval(120))
        XCTAssertEqual(loop.events.first?.poll, .safed, "a droid coming back with a new state is logged")
    }

    func testClock() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12, minute: 5))!
        XCTAssertEqual(L.clock(noon.addingTimeInterval(-3600), now: noon, calendar: cal), "11:05")
        XCTAssertEqual(L.clock(noon.addingTimeInterval(-86_400), now: noon, calendar: cal), "1d")
        XCTAssertEqual(L.clock(noon.addingTimeInterval(-3 * 86_400), now: noon, calendar: cal), "3d")
    }
}
