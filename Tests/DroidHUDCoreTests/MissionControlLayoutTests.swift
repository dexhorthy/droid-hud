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

    func testRowsGoBreadthFirstByCallThenSize() {
        // Station order is call then name: a-small (1 GO), b-big (5 GO), c-mid (3 GO).
        let st = L.stations([d("s0", .working, ws: "a-small")] + (0..<5).map { d("b\($0)", .working, ws: "b-big") }
                            + (0..<3).map { d("c\($0)", .working, ws: "c-mid") })
        XCTAssertEqual(st.map(\.name), ["a-small", "b-big", "c-mid"])
        func rows(_ h: Double, first: Double? = nil, cols: Int = 1) -> [Int] {
            L.rows(st, columns: cols, height: h, firstHeight: first, header: 24, row: 19, gap: 8)
        }
        // No rows: 3 x (24 + 8) = 96; each named row adds 19.
        XCTAssertEqual(rows(96 + 18), [0, 0, 0])
        XCTAssertEqual(rows(96 + 19), [0, 1, 0], "the biggest station is named first")
        XCTAssertEqual(rows(96 + 2 * 19), [0, 1, 1])
        XCTAssertEqual(rows(96 + 4 * 19), [1, 2, 1], "every station gets one before any gets two")
        XCTAssertEqual(rows(96 + 5 * 19), [1, 2, 2], "a smaller station never shows more names than a bigger one")
        XCTAssertEqual(rows(10_000), [1, 3, 3])
        XCTAssertEqual(rows(96 + 2 * 19, first: 96 + 3 * 19), [1, 1, 1], "first rows may use the loop's reserve")
        XCTAssertEqual(rows(10_000, cols: 2), [1, 3, 3])
        XCTAssertEqual(L.rows([], columns: 1, height: 100, header: 24, row: 19, gap: 8), [])
        XCTAssertEqual(L.stationsHeight(st, rows: [1, 2, 0], columns: 1, header: 24, row: 19, gap: 8), 96 + 3 * 19)
    }

    func testOnlyHoldNoGoAndGoStationsAreBusy() {
        let st = L.stations([d("a", .idle, ws: "idle"), d("b", .done, ws: "done"), d("c", .working, ws: "go"),
                             d("e", .error, ws: "nogo"), d("h", .waiting, ws: "hold")])
        XCTAssertEqual(st.filter(L.isBusy).map(\.name), ["hold", "nogo", "go"])
    }

    func testNoGoDroidsAreListedEvenPastTheHeight() {
        let st = L.stations([d("a", .working, ws: "a"), d("b", .working, ws: "a"),
                             d("e1", .error, ws: "z"), d("e2", .error, ws: "z"), d("g", .working, ws: "z")])
        XCTAssertEqual(st.map(\.name), ["z", "a"])
        XCTAssertEqual(L.rows(st, columns: 1, height: 0, header: 24, row: 19, gap: 8), [2, 0])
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
