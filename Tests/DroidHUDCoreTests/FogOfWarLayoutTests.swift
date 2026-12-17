import XCTest
@testable import DroidHUDCore

final class FogOfWarLayoutTests: XCTestCase {
    typealias L = FogOfWarLayout

    private func units(_ n: Int, groups: Int = 3) -> [L.Unit] {
        let roles = L.Role.allCases
        return (0..<n).map { i in
            L.Unit(id: "droid-\(i)", group: "ws-\(i % groups)", role: roles[i % roles.count],
                   age: Double(i) * 120, progress: Double(i % 5) / 4)
        }
    }

    func testSightOrdersRoles() {
        let scout = L.sight(role: .scout, age: 0, progress: 0.5)
        let beacon = L.sight(role: .beacon, age: 0, progress: nil)
        let done = L.sight(role: .done, age: 0, progress: nil)
        XCTAssertGreaterThan(scout.visible, beacon.visible)
        XCTAssertEqual(done.visible, 0)
        XCTAssertGreaterThan(done.explored, 0)
        for r in L.Role.allCases {
            for age: TimeInterval in [0, 600, 3_600, 259_200] {
                let s = L.sight(role: r, age: age, progress: 0.5)
                XCTAssertGreaterThanOrEqual(s.explored, s.visible, "\(r) \(age)")
            }
        }
    }

    func testScoutSightGrowsWithProgress() {
        XCTAssertGreaterThan(L.sight(role: .scout, age: 0, progress: 1).visible,
                             L.sight(role: .scout, age: 0, progress: 0).visible)
    }

    func testIdleFogsOver() {
        let fresh = L.sight(role: .idle, age: 60, progress: nil)
        let stale = L.sight(role: .idle, age: 1_800, progress: nil)
        let ancient = L.sight(role: .idle, age: 86_400 * 7, progress: nil)
        XCTAssertGreaterThan(fresh.visible, 0)
        XCTAssertEqual(stale.visible, 0)
        XCTAssertGreaterThan(fresh.explored, stale.explored)
        XCTAssertEqual(ancient.explored, 1.0, accuracy: 1e-9)
    }

    func testTerritoriesTileRectWithoutOverlap() {
        let rect = CGRect(x: 10, y: 20, width: 400, height: 300)
        for n in 1...9 {
            let ts = L.territories(groups: (0..<n).map { "g\($0)" }, in: rect, gap: 4)
            XCTAssertEqual(ts.count, n)
            for t in ts { XCTAssertTrue(rect.insetBy(dx: -0.001, dy: -0.001).contains(t.rect), "\(n) \(t)") }
            for i in 0..<ts.count { for j in (i + 1)..<ts.count {
                XCTAssertFalse(ts[i].rect.insetBy(dx: 0.5, dy: 0.5).intersects(ts[j].rect.insetBy(dx: 0.5, dy: 0.5)))
            } }
        }
    }

    func testStripLaysTerritoriesInOneRow() {
        let ts = L.territories(groups: ["a", "b", "c", "d"], in: CGRect(x: 0, y: 0, width: 1200, height: 60), gap: 4)
        XCTAssertEqual(Set(ts.map(\.rect.minY)).count, 1)
        XCTAssertEqual(ts.map(\.name), ["a", "b", "c", "d"])
    }

    func testColumnLaysTerritoriesInOneColumn() {
        let ts = L.territories(groups: ["a", "b", "c"], in: CGRect(x: 0, y: 0, width: 200, height: 700), gap: 4)
        XCTAssertEqual(Set(ts.map(\.rect.minX)).count, 1)
    }

    func testDuplicateGroupsCollapse() {
        XCTAssertEqual(L.territories(groups: ["a", "a", "b"], in: CGRect(x: 0, y: 0, width: 100, height: 100), gap: 0).count, 2)
    }

    func testEmptyInputs() {
        XCTAssertTrue(L.territories(groups: [], in: CGRect(x: 0, y: 0, width: 100, height: 100), gap: 2).isEmpty)
        XCTAssertTrue(L.place(units: [], territories: [], time: 0, cellSize: 8).isEmpty)
        let f = L.field(placed: [], in: CGRect(x: 0, y: 0, width: 80, height: 40), cellSize: 8)
        XCTAssertEqual(f.cols, 10)
        XCTAssertEqual(f.rows, 5)
        XCTAssertEqual(f.chartedFraction, 0)
        XCTAssertTrue(L.frontier(f, level: .explored).isEmpty)
        let zero = L.field(placed: [], in: .zero, cellSize: 8)
        XCTAssertEqual(zero.cells.count, 0)
        XCTAssertEqual(zero.visibleFraction, 0)
    }

    func testEveryUnitPlacedInsideItsTerritory() {
        for n in [1, 12, 60] {
            let us = units(n)
            let ts = L.territories(groups: us.map(\.group), in: CGRect(x: 0, y: 0, width: 420, height: 520), gap: 8)
            let ps = L.place(units: us, territories: ts, time: 1_000, cellSize: 10)
            XCTAssertEqual(ps.count, n)
            XCTAssertEqual(Set(ps.map(\.id)).count, n)
            for p in ps {
                let g = us.first { $0.id == p.id }!.group
                let t = ts.first { $0.name == g }!
                XCTAssertTrue(t.rect.insetBy(dx: -0.001, dy: -0.001).contains(p.point), "\(p.id)")
            }
        }
    }

    func testPlacementIsDeterministicAndScoutsMove() {
        let us = units(12)
        let ts = L.territories(groups: us.map(\.group), in: CGRect(x: 0, y: 0, width: 420, height: 520), gap: 8)
        let a = L.place(units: us, territories: ts, time: 500, cellSize: 10)
        XCTAssertEqual(a, L.place(units: us, territories: ts, time: 500, cellSize: 10))
        let b = L.place(units: us, territories: ts, time: 510, cellSize: 10)
        for (x, y) in zip(a, b) {
            if x.role == .scout {
                XCTAssertNotEqual(x.point, y.point, x.id)
                XCTAssertEqual(x.trail.count, L.trailSamples)
            } else {
                XCTAssertEqual(x.point, y.point, x.id)
                XCTAssertTrue(x.trail.isEmpty)
            }
        }
    }

    func testFieldRevealsAroundUnits() {
        let p = L.Placed(id: "a", role: .scout, point: CGPoint(x: 50, y: 50), heading: 0,
                         sight: 20, memory: 35, trail: [])
        let f = L.field(placed: [p], in: CGRect(x: 0, y: 0, width: 200, height: 100), cellSize: 10)
        XCTAssertEqual(f.state(at: CGPoint(x: 52, y: 52)), .visible)
        XCTAssertEqual(f.state(at: CGPoint(x: 78, y: 52)), .explored)
        XCTAssertEqual(f.state(at: CGPoint(x: 150, y: 50)), .fog)
        XCTAssertEqual(f.state(col: -1, row: 0), .fog)
        XCTAssertGreaterThan(f.chartedFraction, f.visibleFraction)
        XCTAssertGreaterThan(f.visibleFraction, 0)
    }

    func testScoutTrailChartsGround() {
        let trail = [CGPoint(x: 150, y: 50)]
        let p = L.Placed(id: "a", role: .scout, point: CGPoint(x: 30, y: 50), heading: 0,
                         sight: 20, memory: 25, trail: trail)
        let f = L.field(placed: [p], in: CGRect(x: 0, y: 0, width: 200, height: 100), cellSize: 10)
        XCTAssertEqual(f.state(at: CGPoint(x: 151, y: 51)), .explored)
    }

    func testVisibleWinsOverExplored() {
        let a = L.Placed(id: "a", role: .done, point: CGPoint(x: 50, y: 50), heading: 0, sight: 0, memory: 40, trail: [])
        let b = L.Placed(id: "b", role: .scout, point: CGPoint(x: 55, y: 50), heading: 0, sight: 15, memory: 20, trail: [])
        for order in [[a, b], [b, a]] {
            let f = L.field(placed: order, in: CGRect(x: 0, y: 0, width: 100, height: 100), cellSize: 10)
            XCTAssertEqual(f.state(at: CGPoint(x: 55, y: 55)), .visible)
        }
    }

    func testFrontierEnclosesSingleCell() {
        var f = L.field(placed: [], in: CGRect(x: 0, y: 0, width: 30, height: 30), cellSize: 10)
        f.cells[4] = .visible
        let segs = L.frontier(f, level: .visible)
        XCTAssertEqual(segs.count, 4)
        XCTAssertEqual(L.frontier(f, level: .explored).count, 4)
    }

    func testHitPicksNearestWithinRadius() {
        let mk = { (id: String, x: CGFloat) in
            L.Placed(id: id, role: .idle, point: CGPoint(x: x, y: 0), heading: 0, sight: 0, memory: 0, trail: [])
        }
        let ps = [mk("a", 0), mk("b", 10)]
        XCTAssertEqual(L.hit(CGPoint(x: 7, y: 0), in: ps, radius: 8), "b")
        XCTAssertEqual(L.hit(CGPoint(x: 2, y: 0), in: ps, radius: 8), "a")
        XCTAssertNil(L.hit(CGPoint(x: 40, y: 0), in: ps, radius: 8))
    }

    func testHashIsStable() {
        XCTAssertEqual(L.hash(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(L.hash("a"), 0xaf63_dc4c_8601_ec8c)
    }

    func testLargeMapIsCheap() {
        let us = units(60, groups: 8)
        let rect = CGRect(x: 0, y: 0, width: 1200, height: 900)
        let ts = L.territories(groups: us.map(\.group), in: rect, gap: 8)
        measure {
            let ps = L.place(units: us, territories: ts, time: 123, cellSize: 12)
            let f = L.field(placed: ps, in: rect, cellSize: 12)
            _ = L.frontier(f, level: .visible)
        }
    }
}
