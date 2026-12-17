import XCTest
@testable import DroidHUDCore

final class RadarLayoutTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func contact(_ id: String, _ group: String? = nil, ago: TimeInterval?) -> RadarContact {
        RadarContact(id: id, group: group, lastActivity: ago.map { now.addingTimeInterval(-$0) }, startedAt: nil)
    }

    func testAgeFallsBackToStartAndClampsFuture() {
        let started = RadarContact(id: "a", group: nil, lastActivity: nil, startedAt: now.addingTimeInterval(-90))
        XCTAssertEqual(started.age(at: now), 90)
        XCTAssertEqual(contact("b", ago: -30).age(at: now), 0)
        XCTAssertNil(contact("c", ago: nil).age(at: now))
    }

    func testScaleFitsLadderAndIsMonotonic() {
        XCTAssertEqual(RadarScale(fitting: []).maxAge, 5 * 60)
        XCTAssertEqual(RadarScale(fitting: [30, 400]).maxAge, 15 * 60)
        XCTAssertEqual(RadarScale(fitting: [18_000.0]).maxAge, 6 * 3600)
        XCTAssertEqual(RadarScale(fitting: [2_592_000.0]).maxAge, 7 * 86_400)

        let s = RadarScale(maxAge: 3600)
        XCTAssertEqual(s.fraction(forAge: 0), RadarScale.innerFraction, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: 3600), 1, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: 99_999), 1, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: nil), 1)
        var last = -1.0
        for a in stride(from: 0.0, through: 3600, by: 30) {
            let f = s.fraction(forAge: a)
            XCTAssertGreaterThan(f, last)
            last = f
        }
        // Log scale: the first minute gets far more room than the last one.
        XCTAssertGreaterThan(s.fraction(forAge: 60) - s.fraction(forAge: 0),
                             (s.fraction(forAge: 3600) - s.fraction(forAge: 3540)) * 5)
    }

    func testRingsAreOrderedSpacedAndEndAtRim() {
        for maxAge in RadarScale.ladder {
            let s = RadarScale(maxAge: maxAge)
            let rings = s.rings
            XCTAssertEqual(rings.last, maxAge)
            XCTAssertGreaterThanOrEqual(rings.count, 2, "\(maxAge)")
            let fr = rings.map { s.fraction(forAge: $0) }
            for (a, b) in zip(fr, fr.dropFirst()) { XCTAssertGreaterThan(b - a, 0.14 - 1e-9) }
        }
    }

    func testLabels() {
        XCTAssertEqual(RadarScale.label(2), "now")
        XCTAssertEqual(RadarScale.label(45), "45s")
        XCTAssertEqual(RadarScale.label(15 * 60), "15m")
        XCTAssertEqual(RadarScale.label(6 * 3600), "6h")
        XCTAssertEqual(RadarScale.label(7 * 86_400), "7d")
        XCTAssertEqual(RadarLayout.degrees(0), "000")
        XCTAssertEqual(RadarLayout.degrees(.pi), "180")
        XCTAssertEqual(RadarLayout.degrees(-.pi / 2), "270")
    }

    func testEmptyAndSingle() {
        XCTAssertTrue(RadarLayout.picture([], now: now).plots.isEmpty)
        let one = RadarLayout.picture([contact("a", ago: 10)], now: now)
        XCTAssertEqual(one.plots.count, 1)
        XCTAssertEqual(one.sectors.count, 1)
        XCTAssertTrue((0..<RadarLayout.twoPi).contains(one.plots[0].bearing))
    }

    func testPlotsAreDeterministicAndSpread() {
        let cs = (0..<60).map { contact("droid-\($0)", ["alpha", "beta", nil, "gamma"][$0 % 4], ago: Double($0) * 97) }
        let a = RadarLayout.picture(cs, now: now)
        let b = RadarLayout.picture(cs.reversed(), now: now)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: a.plots.map { ($0.id, $0.bearing) }),
                       Dictionary(uniqueKeysWithValues: b.plots.map { ($0.id, $0.bearing) }))
        XCTAssertEqual(a.plots.count, 60)
        XCTAssertEqual(a.sectors.map(\.name), ["alpha", "beta", "gamma", nil])
        // No two droids share a bearing.
        let bearings = a.plots.map(\.bearing).sorted()
        for (x, y) in zip(bearings, bearings.dropFirst()) { XCTAssertGreaterThan(y - x, 0.05) }
        // Every droid sits inside its own group's sector.
        for c in cs {
            let p = a.plots.first { $0.id == c.id }!
            let s = a.sectors.first { $0.name == c.group }!
            let rel = RadarLayout.normalize(p.bearing - s.start)
            XCTAssertLessThan(rel, s.end - s.start)
        }
    }

    func testBearingIsStableAsDroidAges() {
        let early = RadarLayout.picture([contact("a", "w", ago: 10), contact("b", "w", ago: 20)], now: now)
        let later = RadarLayout.picture([contact("a", "w", ago: 500), contact("b", "w", ago: 20)], now: now)
        XCTAssertEqual(early.plots.first { $0.id == "a" }!.bearing, later.plots.first { $0.id == "a" }!.bearing)
        XCTAssertLessThan(early.plots.first { $0.id == "a" }!.range, later.plots.first { $0.id == "a" }!.range)
    }

    func testPointAndPolarRoundTrip() {
        let c = CGPoint(x: 100, y: 100)
        let north = RadarLayout.point(bearing: 0, range: 1, center: c, radius: 50)
        XCTAssertEqual(north.x, 100, accuracy: 1e-9); XCTAssertEqual(north.y, 50, accuracy: 1e-9)
        let east = RadarLayout.point(bearing: .pi / 2, range: 0.5, center: c, radius: 50)
        XCTAssertEqual(east.x, 125, accuracy: 1e-9); XCTAssertEqual(east.y, 100, accuracy: 1e-9)
        for b in stride(from: 0.0, to: 6.2, by: 0.7) {
            let p = RadarLayout.point(bearing: b, range: 0.6, center: c, radius: 80)
            let (bb, r) = RadarLayout.polar(of: p, center: c, radius: 80)
            XCTAssertEqual(bb, b, accuracy: 1e-9); XCTAssertEqual(r, 0.6, accuracy: 1e-9)
        }
    }

    func testSweepIlluminationAndPing() {
        let period: TimeInterval = 4
        let t0 = Date(timeIntervalSinceReferenceDate: 400) // whole turns: beam at north
        XCTAssertEqual(RadarLayout.sweepBearing(at: t0, period: period), 0, accuracy: 1e-9)
        XCTAssertEqual(RadarLayout.sweepBearing(at: t0.addingTimeInterval(1), period: period), .pi / 2, accuracy: 1e-9)
        // Beam at east; a blip at north was crossed a second ago, one at south is 2 s from now = 2 s since last pass.
        XCTAssertEqual(RadarLayout.sinceSwept(bearing: 0, sweep: .pi / 2, period: period), 1, accuracy: 1e-9)
        XCTAssertEqual(RadarLayout.sinceSwept(bearing: .pi, sweep: .pi / 2, period: period), 3, accuracy: 1e-9)

        XCTAssertEqual(RadarLayout.illumination(sinceSwept: 0, step: 1), 1)
        XCTAssertEqual(RadarLayout.illumination(sinceSwept: 1.5, step: 1), 0.75)
        XCTAssertEqual(RadarLayout.illumination(sinceSwept: 3, step: 1), 0.5)
        XCTAssertEqual(RadarLayout.illumination(sinceSwept: 3, step: 1, floor: 0.25), 0.25)

        XCTAssertEqual(RadarLayout.pingPhase(sinceSwept: 0.5, duration: 2), 0.25)
        XCTAssertNil(RadarLayout.pingPhase(sinceSwept: 2.5, duration: 2))
    }

    func testEntryPingFiresOnFirstPassOnly() {
        // Changed 3 s ago; beam crossed 1 s ago: first pass since the change, so it pings.
        XCTAssertEqual(RadarLayout.entryPing(age: 3, sinceSwept: 0.3, period: 8, duration: 0.6)!, 0.5, accuracy: 1e-9)
        // Beam last crossed before the change: wait for the next pass.
        XCTAssertNil(RadarLayout.entryPing(age: 0.2, sinceSwept: 0.3, period: 8, duration: 0.6))
        // A later pass (second turn after the change) stays silent.
        XCTAssertNil(RadarLayout.entryPing(age: 9, sinceSwept: 0.3, period: 8, duration: 0.6))
        XCTAssertNil(RadarLayout.entryPing(age: nil, sinceSwept: 0.3, period: 8, duration: 0.6))
        // Past the ping's duration it is spent.
        XCTAssertNil(RadarLayout.entryPing(age: 3, sinceSwept: 0.9, period: 8, duration: 0.6))
    }

    func testHitTestPicksNearestWithinTolerance() {
        let pts: [(id: String, point: CGPoint)] = [("a", CGPoint(x: 10, y: 10)), ("b", CGPoint(x: 16, y: 10))]
        XCTAssertEqual(RadarLayout.hitTest(pts, at: CGPoint(x: 14, y: 10), tolerance: 8), "b")
        XCTAssertEqual(RadarLayout.hitTest(pts, at: CGPoint(x: 11, y: 11), tolerance: 8), "a")
        XCTAssertNil(RadarLayout.hitTest(pts, at: CGPoint(x: 60, y: 60), tolerance: 8))
        XCTAssertNil(RadarLayout.hitTest([], at: .zero, tolerance: 8))
    }

    func testLanesKeepGapAndPreferMiddle() {
        XCTAssertEqual(RadarLayout.lanes(for: [10, 100, 200], minGap: 12, laneCount: 3), [1, 1, 1])
        let xs: [CGFloat] = [10, 12, 14, 40, 41]
        let lanes = RadarLayout.lanes(for: xs, minGap: 12, laneCount: 3)
        XCTAssertEqual(lanes.count, xs.count)
        for l in 0..<3 {
            let inLane = xs.indices.filter { lanes[$0] == l }.map { xs[$0] }.sorted()
            for (a, b) in zip(inLane, inLane.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 12) }
        }
        // Overflow still returns a valid lane.
        let crowd = RadarLayout.lanes(for: Array(repeating: 5, count: 10), minGap: 12, laneCount: 2)
        XCTAssertTrue(crowd.allSatisfy { (0..<2).contains($0) })
        XCTAssertEqual(RadarLayout.lanes(for: [], minGap: 12, laneCount: 0), [])
    }
}
