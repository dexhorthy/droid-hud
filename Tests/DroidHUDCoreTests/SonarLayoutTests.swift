import XCTest
@testable import DroidHUDCore

final class SonarLayoutTests: XCTestCase {
    typealias L = SonarLayout
    let now = ModeDroid.demoNow

    func testBearingStaysInForwardArcAndIsStable() {
        for i in 0..<200 {
            let b = L.bearing(id: "d\(i)", group: i % 3 == 0 ? nil : "g\(i % 5)")
            XCTAssertLessThanOrEqual(abs(b), 82)
            XCTAssertEqual(b, L.bearing(id: "d\(i)", group: i % 3 == 0 ? nil : "g\(i % 5)"))
        }
    }

    func testWorkstreamClustersInOneSector() {
        let bs = (0..<20).map { L.bearing(id: "x\($0)", group: "billing") }
        XCTAssertLessThanOrEqual(bs.max()! - bs.min()!, 24.001)
    }

    func testRangeGrowsWithQuietTimeAndStaysInBounds() {
        let ages: [TimeInterval] = [0, 10, 60, 600, 3600, 14_400, 86_400]
        let rs = ages.map { L.range(age: $0) }
        XCTAssertEqual(rs.first!, 0.22, accuracy: 1e-9)
        XCTAssertEqual(rs.last!, 1, accuracy: 1e-9)
        for (a, b) in zip(rs, rs.dropFirst()) { XCTAssertLessThanOrEqual(a, b) }
        XCTAssertEqual(L.range(age: nil), 0.9)
    }

    func testDesignationsAreUniqueAndIgnoreInputOrder() {
        let droids = ModeDroid.demo(count: 60)
        let a = L.contacts(droids, now: now), b = L.contacts(droids.reversed(), now: now)
        XCTAssertEqual(Set(a.map(\.designation)).count, 60)
        let da = Dictionary(uniqueKeysWithValues: a.map { ($0.id, $0.designation) })
        for c in b { XCTAssertEqual(da[c.id], c.designation) }
    }

    func testLogPutsNeedsYouFirst() {
        let log = L.log(L.contacts(ModeDroid.demo, now: now))
        XCTAssertEqual(log.first?.status, .waiting)
        let urg = log.map(\.status.urgency)
        XCTAssertEqual(urg, urg.sorted())
    }

    func testArcGeometryAndLabels() {
        let ahead = L.arcPoint(bearing: 0, range: 1)
        XCTAssertEqual(ahead.x, 0, accuracy: 1e-9); XCTAssertEqual(ahead.y, -1, accuracy: 1e-9)
        let stbd = L.arcPoint(bearing: 90, range: 0.5)
        XCTAssertEqual(stbd.x, 0.5, accuracy: 1e-9); XCTAssertEqual(stbd.y, 0, accuracy: 1e-9)
        XCTAssertEqual(L.bearingLabel(-10), "350")
        XCTAssertEqual(L.bearingLabel(32.4), "032")
        XCTAssertEqual(L.bearingLabel(0), "000")
        XCTAssertEqual(L.waterfallX(-90), 0); XCTAssertEqual(L.waterfallX(90), 1); XCTAssertEqual(L.waterfallX(0), 0.5)
    }

    func testPingPhaseInRangeAndOffsetPerContact() {
        for t in stride(from: -10.0, to: 10, by: 0.7) {
            let p = L.pingPhase(id: "a", t: t)
            XCTAssertGreaterThanOrEqual(p, 0); XCTAssertLessThan(p, 1)
            let w = L.wavefront(t: t)
            XCTAssertGreaterThanOrEqual(w, 0); XCTAssertLessThan(w, 1)
        }
        XCTAssertNotEqual(L.pingPhase(id: "a", t: 0), L.pingPhase(id: "b", t: 0))
    }

    func testWaterfallStartsTracesAtContactStartAndScrolls() {
        let d = ModeDroid(id: "n", title: "New", status: .working, startedAt: now.addingTimeInterval(-95), lastActivity: now)
        let c = L.contacts([d], now: now)
        XCTAssertEqual(c[0].ageRows, 3)
        let rows = L.waterfall(c, rows: 10, tick: 100)
        XCTAssertEqual(rows.count, 10)
        XCTAssertEqual(rows[0].count, 1); XCTAssertEqual(rows[3].count, 1); XCTAssertTrue(rows[4].isEmpty)
        // Scrolling: row k at tick t equals row k+1 at tick t+1.
        let next = L.waterfall(c, rows: 10, tick: 101)
        XCTAssertEqual(rows[0][0].strength, next[1][0].strength)
        for row in L.waterfall(L.contacts(ModeDroid.demo(count: 60), now: now), rows: 40, tick: 7) {
            for t in row { XCTAssertLessThanOrEqual(abs(t.bearing), 88); XCTAssertTrue((0...1).contains(t.strength)) }
        }
    }

    func testEmptyAndHitTest() {
        XCTAssertTrue(L.contacts([], now: now).isEmpty)
        XCTAssertTrue(L.waterfall([], rows: 5, tick: 0).allSatisfy(\.isEmpty))
        XCTAssertEqual(L.hitTest([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)], at: CGPoint(x: 8, y: 0), radius: 6), 1)
        XCTAssertNil(L.hitTest([], at: .zero, radius: 6))
    }
}
