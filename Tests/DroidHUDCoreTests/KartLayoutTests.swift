import XCTest
@testable import DroidHUDCore

final class KartLayoutTests: XCTestCase {
    private let now = ModeDroid.demoNow
    private func d(_ id: String, _ s: ModeStatus, p: Double? = nil, ago: Double = 60, started: Double = 600) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, startedAt: now.addingTimeInterval(-started),
                  lastActivity: now.addingTimeInterval(-ago), progress: p)
    }

    func testEmpty() { XCTAssertTrue(KartLayout.race([], now: now).isEmpty) }

    func testLapFromProgressOrAge() {
        XCTAssertEqual(KartLayout.lap(d("a", .working, p: 0.4), now: now), 0.4)
        XCTAssertEqual(KartLayout.lap(d("a", .working, started: 3600), now: now), 0.5, accuracy: 1e-9)
        XCTAssertEqual(KartLayout.lap(d("a", .working, started: 99_999), now: now), 0.95)
        XCTAssertEqual(KartLayout.lap(d("a", .done), now: now), 1)
        XCTAssertEqual(KartLayout.lap(d("a", .idle), now: now), 0)
        XCTAssertLessThan(KartLayout.lap(d("a", .working, p: 1), now: now), 1)
    }

    func testTicks() {
        XCTAssertEqual(KartLayout.ticks(lap: 0.24), 0)
        XCTAssertEqual(KartLayout.ticks(lap: 0.5), 2)
        XCTAssertEqual(KartLayout.ticks(lap: 1), 4)
    }

    func testPositionsAndPlaces() {
        let race = KartLayout.race([d("w1", .working, p: 0.3), d("w2", .working, p: 0.8), d("late", .done, ago: 10),
                                    d("early", .done, ago: 500), d("q", .waiting), d("x", .error, p: 0.5), d("i", .idle)], now: now)

        XCTAssertEqual(race.prefix(2).map(\.id), ["early", "late"])
        XCTAssertEqual(race[2].id, "w2")
        XCTAssertEqual(race.map(\.position), Array(1...7))
        let byId = Dictionary(uniqueKeysWithValues: race.map { ($0.id, $0) })
        XCTAssertEqual(byId["early"]?.place, .finished(index: 0))
        XCTAssertEqual(byId["late"]?.place, .finished(index: 1))
        XCTAssertEqual(byId["q"]?.place, .pit(index: 0))
        XCTAssertEqual(byId["x"]?.place, .crashed(t: 0.5))
        if case .track(let t, _)? = byId["w2"]?.place { XCTAssertEqual(t, 0.8) } else { XCTFail() }
    }

    func testLanesKeepKartsApart() {
        let karts = (0..<12).map { (id: "k\($0)", t: 0.5) }
        let lanes = KartLayout.assignLanes(karts, kartLength: 0.03)
        XCTAssertEqual(lanes.count, 12)
        let placed = Array(lanes.values)
        for (i, a) in placed.enumerated() {
            for b in placed.dropFirst(i + 1) where a.1 == b.1 {
                XCTAssertGreaterThanOrEqual(abs(a.0 - b.0), 0.03 - 1e-9)
            }
        }
        // Leaders are placed in (t desc, id asc) order, so k0, k1 and k10 share the line in three lanes.
        let leaders = ["k0", "k1", "k10"].compactMap { lanes[$0] }
        XCTAssertEqual(Set(leaders.map(\.1)).count, 3)
        XCTAssertEqual(leaders.map(\.0), [0.5, 0.5, 0.5])
    }

    func testCircuitIsClosedAndStartsAtBottomMiddle() {
        let c = KartLayout.Circuit(rect: CGRect(x: 0, y: 0, width: 200, height: 100), radius: 30)
        let start = c.pose(0).point
        XCTAssertEqual(Double(start.x), 100, accuracy: 1e-6)
        XCTAssertEqual(Double(start.y), 100, accuracy: 1e-6)
        let end = c.pose(0.99999).point
        XCTAssertEqual(Double(end.x), 100, accuracy: 0.1)
        XCTAssertEqual(c.length, 2 * 140 + 2 * 40 + 2 * .pi * 30, accuracy: 1e-9)
        // Quarter-way and three-quarters points sit on the left and right of the track.
        XCTAssertLessThan(Double(c.pose(0.25).point.x), 50)
        XCTAssertGreaterThan(Double(c.pose(0.75).point.x), 150)
        // Neighbouring samples are always close together (no jumps between segments).
        var prev = c.pose(0).point
        for i in 1...400 {
            let p = c.pose(Double(i) / 400).point
            XCTAssertLessThan(hypot(Double(p.x - prev.x), Double(p.y - prev.y)), c.length / 400 + 0.5)
            prev = p
        }
    }

    func testLateralOffsetIsPerpendicular() {
        let c = KartLayout.Circuit(rect: CGRect(x: 0, y: 0, width: 200, height: 100), radius: 30)
        let p = c.point(0, lateral: 5)
        // Heading left along the bottom: left of travel is down the screen.
        XCTAssertEqual(Double(p.x), 100, accuracy: 1e-6)
        XCTAssertEqual(Double(p.y), 105, accuracy: 1e-6)
    }

    func testPitSlots() {
        let s = KartLayout.slots(count: 3, in: CGRect(x: 0, y: 0, width: 100, height: 20), pitch: 20)
        XCTAssertEqual(s.points.count, 3)
        XCTAssertEqual(s.hidden, 0)
        XCTAssertEqual(Double(s.points[1].x), 50, accuracy: 1e-9)
        let o = KartLayout.slots(count: 30, in: CGRect(x: 0, y: 0, width: 40, height: 40), pitch: 20)
        XCTAssertEqual(o.points.count, 4)
        XCTAssertEqual(o.hidden, 26)
    }

    func testLanesTerminateWhenCrowded() {
        let karts = (0..<60).map { (id: "k\($0)", t: [0.0, 0.1, 0.3, 0.37][$0 % 4]) }
        let lanes = KartLayout.assignLanes(karts, kartLength: 0.03)
        XCTAssertEqual(lanes.count, 60)
        for (i, a) in lanes.values.enumerated() {
            for b in lanes.values.dropFirst(i + 1) where a.1 == b.1 && abs(a.0 - b.0) > 1e-12 {
                XCTAssertGreaterThanOrEqual(abs(a.0 - b.0), 0.03 - 1e-9)
            }
        }
    }

    func testStandingsNumberedFromTheTop() {
        let race = KartLayout.race([d("w1", .working, p: 0.3), d("w2", .working, p: 0.8), d("fin", .done, ago: 10),
                                    d("q", .waiting), d("x", .error, p: 0.5)], now: now)
        let rows = KartLayout.standings(race)
        XCTAssertEqual(rows.map(\.kart.id), ["q", "w2", "x", "w1", "fin"])
        XCTAssertEqual(rows.map(\.label), ["PIT", "P1", "P2", "P3", "P4"])
        XCTAssertTrue(KartLayout.standings([]).isEmpty)
    }

    func testStatText() {
        let race = KartLayout.race([d("a", .working, p: 0.62), d("b", .waiting)], now: now)
        XCTAssertEqual(KartLayout.statText(race[0]), "62%")
        XCTAssertEqual(KartLayout.statText(race[1]), "PIT ?")
    }
}
