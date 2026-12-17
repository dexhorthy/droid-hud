import XCTest
@testable import DroidHUDCore

final class SubwayLayoutTests: XCTestCase {
    typealias L = SubwayLayout
    let now = ModeDroid.demoNow

    func d(_ id: String, _ s: ModeStatus, ws: String? = nil, started: Double = -600, last: Double = -10) -> ModeDroid {
        ModeDroid(id: id, title: "T \(id)", status: s, workstream: ws,
                  startedAt: now.addingTimeInterval(started), lastActivity: now.addingTimeInterval(last))
    }

    func testPlacesFollowTheLifecycle() {
        XCTAssertEqual(L.Place(.working), .station(.working))
        XCTAssertEqual(L.Place(.waiting), .held)
        XCTAssertEqual(L.Place(.error), .held)
        XCTAssertEqual(L.Place(.idle), .station(.review))
        XCTAssertEqual(L.Place(.done), .station(.done))
        XCTAssertEqual(L.Stage.allCases.map(\.label), ["WORKING", "REVIEW", "DONE"])
    }

    func testLinesByUrgencyThenBusiestWithQuietLinesLast() {
        let lines = L.lines([d("a", .idle, ws: "quiet"), d("b", .working, ws: "one"),
                             d("c", .working, ws: "two"), d("c2", .working, ws: "two"),
                             d("e", .error, ws: "fault"), d("h", .waiting, ws: "hold"), d("u", .working),
                             d("z", .done, ws: "alpha")])
        XCTAssertEqual(lines.map(\.name), ["hold", "fault", "two", "one", L.unassigned, "alpha", "quiet"])
        XCTAssertEqual(lines.map(\.isQuiet), [false, false, false, false, false, true, true])
    }

    func testLineMembersLongestRunningFirstAndAlertsWaitingFirst() {
        let l = L.lines([d("new", .working, ws: "w", started: -60), d("old", .working, ws: "w", started: -6000),
                         d("e", .error, ws: "w", last: -50), d("h2", .waiting, ws: "w", last: -10),
                         d("h1", .waiting, ws: "w", last: -500)])[0]
        XCTAssertEqual(l.droids.prefix(2).map(\.id), ["old", "e"])
        XCTAssertEqual(l.alerts.map(\.id), ["h1", "h2", "e"])
    }

    func testTrackPlacesTrainsBetweenTheRightStations() {
        let ds = [d("w1", .working, started: -900), d("w2", .working, started: -60), d("h", .waiting),
                  d("r", .idle), d("x", .done)]
        let t = L.track(ds, width: 200, pitch: 10)
        XCTAssertEqual(t.stations[.working], 0); XCTAssertEqual(t.stations[.review], 120); XCTAssertEqual(t.stations[.done], 200)
        let x = Dictionary(t.trains.map { ($0.id, $0.x) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(x["w2"], 5, "newest working train sits at WORKING")
        XCTAssertEqual(x["w1"], 15, "the longest-running one is nearest REVIEW")
        XCTAssertEqual(x["h"], 110, "held trains stop before REVIEW")
        XCTAssertEqual(x["r"], 130)
        XCTAssertEqual(x["x"], 195)
        XCTAssertTrue(t.overflow.isEmpty)
    }

    func testCrowdedTrackKeepsHeldTrainsAndCountsTheRest() {
        let ds = (0..<30).map { d("w\($0)", .working, started: Double(-$0 * 60)) } + [d("h", .waiting)]
        // Working stretch 5...110 at pitch 10: 11 slots, 1 held, 8 working and a two-slot "+22".
        let t = L.track(ds, width: 200, pitch: 10)
        XCTAssertTrue(t.trains.contains { $0.id == "h" })
        XCTAssertEqual(t.trains.filter { $0.place == .station(.working) }.count, 8)
        XCTAssertEqual(t.overflow, [L.Overflow(place: .station(.working), x: 90, count: 22)])
        let rd = (0..<20).map { d("r\($0)", .idle) } + (0..<20).map { d("x\($0)", .done) }
        let t2 = L.track(rd, width: 200, pitch: 10)
        XCTAssertEqual(t2.trains.count + t2.overflow.reduce(0) { $0 + $1.count }, 40)
        XCTAssertEqual(t2.overflow.count, 2)
        XCTAssertTrue(t2.trains.allSatisfy { $0.x >= 130 && $0.x <= 195 })
    }
}
