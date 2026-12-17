import XCTest
@testable import DroidHUDCore

final class MissionControlLayoutTests: XCTestCase {
    typealias L = MissionControlLayout
    let now = ModeDroid.demoNow

    func d(_ id: String, _ s: ModeStatus, ws: String? = nil, started: Double? = -600, last: Double? = -10, progress: Double? = nil) -> ModeDroid {
        ModeDroid(id: id, title: "T \(id)", status: s, workstream: ws, startedAt: started.map { now.addingTimeInterval($0) },
                  lastActivity: last.map { now.addingTimeInterval($0) }, progress: progress)
    }

    func testStationsPerWorkstreamWithCallsignsAndOps() {
        let st = L.stations(ModeDroid.demo(count: 60))
        XCTAssertEqual(st.map(\.workstream), ["billing", "droid-hud", "web", nil])
        XCTAssertEqual(st.map(\.callsign), ["FIDO", "GUIDO", "EECOM", "OPS"])
        XCTAssertEqual(st.reduce(0) { $0 + $1.droids.count }, 60)
    }

    func testCallsignsDoNotDependOnInputOrder() {
        let ds = ModeDroid.demo(count: 30)
        XCTAssertEqual(L.stations(ds).map(\.callsign), L.stations(ds.reversed()).map(\.callsign))
        XCTAssertEqual(L.stations(ds).map(\.workstream), L.stations(ds.reversed()).map(\.workstream))
    }

    func testManyWorkstreamsRunPastTheCallsignList() {
        let ds = (0..<20).map { d("x\($0)", .working, ws: String(format: "ws%02d", $0)) }
        let signs = L.stations(ds).map(\.callsign)
        XCTAssertEqual(Set(signs).count, 20)
        XCTAssertEqual(signs.last, "STN-20")
    }

    func testPollHoldBeatsNoGoBeatsGo() {
        let st = L.stations([d("a", .working, ws: "w"), d("b", .error, ws: "w"), d("c", .waiting, ws: "w")])
        XCTAssertEqual(st[0].poll, .hold)
        XCTAssertEqual(st[0].droids.first?.id, "c")
        XCTAssertEqual(L.stations([d("a", .working, ws: "w"), d("b", .error, ws: "w")])[0].poll, .noGo)
        XCTAssertEqual(L.stations([d("a", .working, ws: "w"), d("b", .idle, ws: "w")])[0].poll, .go)
        XCTAssertEqual(L.stations([d("a", .done, ws: "w")])[0].poll, .safed)
        let all = L.stations([d("a", .working, ws: "x"), d("b", .waiting, ws: "y")])
        XCTAssertEqual(L.overall(all), .hold)
        XCTAssertEqual(L.overall([]), .standby)
        XCTAssertEqual(L.Poll.hold.word, "HOLD"); XCTAssertEqual(L.Poll.noGo.word, "NO-GO")
    }

    func testClocks() {
        XCTAssertEqual(L.clock(0), "000:00:00")
        XCTAssertEqual(L.clock(3 * 3600 + 25 * 60 + 7), "003:25:07")
        XCTAssertEqual(L.missionElapsed([d("a", .working, started: -900), d("b", .done, started: -5000)], now: now), 900)
        XCTAssertNil(L.missionElapsed([], now: now))
        // Halfway after 10 minutes: 10 more to go. The soonest finisher wins.
        let cd = L.countdown([d("a", .working, started: -600, progress: 0.5), d("b", .working, started: -600, progress: 0.25)], now: now)
        XCTAssertEqual(cd!, 600, accuracy: 1e-6)
        XCTAssertNil(L.countdown([d("a", .idle, progress: 0.5), d("b", .working, progress: nil)], now: now))
    }

    func testLoopIsNewestFirstAndSaysHold() {
        let ds = [d("a", .working, ws: "w", last: -100, progress: 0.4), d("b", .waiting, ws: "w", last: -5)]
        let loop = L.loop(L.stations(ds), droids: ds, now: now)
        XCTAssertEqual(loop.map(\.id), ["b", "a"])
        XCTAssertTrue(loop[0].text.contains("Hold"))
        XCTAssertTrue(loop[1].text.contains("40%"))
        XCTAssertEqual(loop[0].met!, 595, accuracy: 1e-6)
        let big = L.loop(L.stations(ModeDroid.demo(count: 60)), droids: ModeDroid.demo(count: 60), now: now, limit: 10)
        XCTAssertEqual(big.count, 10)
        XCTAssertEqual(Set(big.prefix(4).map(\.callsign)).count, 4, "the first round visits every station")
        XCTAssertEqual(L.countdownClock(3725), "01:02:05")
        XCTAssertEqual(L.countdownClock(1e9), "99:59:59")
        XCTAssertTrue(L.loop([], droids: [], now: now).isEmpty)
    }

    func testCrawlAndColumns() {
        for t in stride(from: 0.0, to: 100, by: 3.3) {
            let x = L.crawlOffset(t: t, width: 400, viewport: 200)
            XCTAssertLessThanOrEqual(x, 200); XCTAssertGreaterThan(x, -400)
        }
        XCTAssertEqual(L.crawlOffset(t: 0, width: 400, viewport: 200), 200)
        XCTAssertEqual(L.columns(count: 4, width: 760, minWidth: 180), 4)
        XCTAssertEqual(L.columns(count: 4, width: 400, minWidth: 180), 2)
        XCTAssertEqual(L.columns(count: 0, width: 400, minWidth: 180), 1)
        XCTAssertEqual(L.columns(count: 2, width: 2000, minWidth: 180), 2)
    }
}
