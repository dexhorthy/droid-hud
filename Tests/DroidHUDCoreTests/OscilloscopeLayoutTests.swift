import XCTest
@testable import DroidHUDCore

final class OscilloscopeLayoutTests: XCTestCase {
    let now = ModeDroid.demoNow

    func testSamplesStayInRange() {
        for s in ModeStatus.allCases {
            for i in 0..<200 {
                let v = OscilloscopeLayout.sample(s, seed: 1234, activity: 1, x: Double(i) / 20, shift: 0.37)
                XCTAssertLessThanOrEqual(abs(v), 1, "\(s)")
            }
        }
    }

    func testDoneIsFlatAndWaitingIsSquare() {
        let d = ModeDroid(id: "d", title: "D", status: .done)
        XCTAssertTrue(OscilloscopeLayout.trace(d, now: now, points: 50).allSatisfy { $0 == 0 })
        let w = ModeDroid(id: "w", title: "W", status: .waiting)
        XCTAssertTrue(OscilloscopeLayout.trace(w, now: now, points: 50).allSatisfy { abs($0) == 0.75 })
    }

    func testWorkingAmplitudeFollowsActivity() {
        func peak(_ activity: Double) -> Double {
            (0..<400).map { abs(OscilloscopeLayout.sample(.working, seed: 7, activity: activity, x: Double($0) / 40, shift: 0)) }.max()!
        }
        XCTAssertGreaterThan(peak(1), peak(0))
    }

    func testTraceScrollsOverTime() {
        let d = ModeDroid(id: "x", title: "X", status: .working, lastActivity: now)
        XCTAssertNotEqual(OscilloscopeLayout.trace(d, now: now, points: 20),
                          OscilloscopeLayout.trace(d, now: now.addingTimeInterval(1), points: 20))
        XCTAssertEqual(OscilloscopeLayout.trace(d, now: now, points: 20),
                       OscilloscopeLayout.trace(d, now: now, points: 20))
    }

    func testOrderedPutsWaitingFirst() {
        let o = OscilloscopeLayout.ordered(ModeDroid.demo)
        XCTAssertEqual(o.first?.status, .waiting)
        XCTAssertEqual(o.last?.status, .done)
    }

    func testLanes() {
        XCTAssertEqual(OscilloscopeLayout.lanes(count: 0, height: 100, minLane: 20).shown, 0)
        let few = OscilloscopeLayout.lanes(count: 3, height: 300, minLane: 20)
        XCTAssertEqual(few.shown, 3); XCTAssertEqual(few.laneHeight, 100)
        let many = OscilloscopeLayout.lanes(count: 60, height: 200, minLane: 20)
        XCTAssertEqual(many.shown, 9); XCTAssertEqual(many.laneHeight, 20)
        XCTAssertEqual(OscilloscopeLayout.lane(atY: 45, laneHeight: 20, shown: 9), 2)
        XCTAssertNil(OscilloscopeLayout.lane(atY: 190, laneHeight: 20, shown: 9))
    }

    func testChannelLabel() { XCTAssertEqual(OscilloscopeLayout.channel(0), "CH01") }
}
