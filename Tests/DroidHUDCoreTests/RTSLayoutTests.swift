import XCTest
@testable import DroidHUDCore

final class RTSLayoutTests: XCTestCase {
    private func units(_ droids: [ModeDroid]) -> [RTSUnit] {
        droids.map { RTSUnit(id: $0.id, group: $0.workstream, status: $0.status) }
    }

    func testGroupsAlphabeticalUngroupedLast() {
        let u = [RTSUnit(id: "a", group: nil, status: .idle), RTSUnit(id: "b", group: "web", status: .idle),
                 RTSUnit(id: "c", group: "Billing", status: .idle)]
        XCTAssertEqual(RTSLayout.groups(u), ["Billing", "web", nil])
    }

    func testEmptyMapHasNoBases() {
        let m = RTSLayout.map([], world: CGSize(width: 400, height: 300), at: 0)
        XCTAssertTrue(m.bases.isEmpty)
        XCTAssertTrue(m.units.isEmpty)
    }

    func testEveryUnitIsPlacedOrCountedAsOverflow() {
        for count in [1, 12, 60] {
            let u = units(ModeDroid.demo(count: count))
            let m = RTSLayout.map(u, world: CGSize(width: 800, height: 520), at: 3)
            XCTAssertEqual(m.units.count + m.overflow.values.reduce(0, +), count)
            XCTAssertEqual(Set(m.units.map(\.id)).count, m.units.count)
        }
    }

    func testBasesStayInsideTheWorld() {
        let world = CGSize(width: 900, height: 60)
        let m = RTSLayout.map(units(ModeDroid.demo(count: 60)), world: world, at: 0)
        let bounds = CGRect(origin: .zero, size: world)
        for b in m.bases { XCTAssertTrue(bounds.contains(b.cell.insetBy(dx: 0.5, dy: 0.5))) }
    }

    func testWorkingUnitsShuttleAndReturn() {
        let u = [RTSUnit(id: "w", group: "x", status: .working)]
        let world = CGSize(width: 400, height: 300)
        let a = RTSLayout.map(u, world: world, at: 0).units[0].point
        let b = RTSLayout.map(u, world: world, at: RTSLayout.tripPeriod / 2).units[0].point
        let c = RTSLayout.map(u, world: world, at: RTSLayout.tripPeriod).units[0].point
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.x, c.x, accuracy: 0.001)
        XCTAssertEqual(a.y, c.y, accuracy: 0.001)
    }

    func testReduceMotionIsStable() {
        let u = units(ModeDroid.demo)
        let world = CGSize(width: 420, height: 400)
        XCTAssertEqual(RTSLayout.map(u, world: world, at: nil), RTSLayout.map(u, world: world, at: nil))
    }

    func testWaitingUnitsQueueAtTheGate() {
        let u = [RTSUnit(id: "q", group: "x", status: .waiting)]
        let m = RTSLayout.map(u, world: CGSize(width: 400, height: 300), at: 0)
        XCTAssertGreaterThan(m.units[0].point.y, m.bases[0].base.maxY)
    }

    func testDoneUnitsSitInsideTheBase() {
        let u = (0..<3).map { RTSUnit(id: "d\($0)", group: "x", status: .done) }
        let m = RTSLayout.map(u, world: CGSize(width: 400, height: 300), at: 0)
        for p in m.units { XCTAssertTrue(m.bases[0].base.contains(p.point)) }
    }

    func testSelectionAnyDirection() {
        let pts = [RTSPlacedUnit(id: "a", status: .idle, group: 1, point: CGPoint(x: 10, y: 10), heading: 0),
                   RTSPlacedUnit(id: "b", status: .idle, group: 1, point: CGPoint(x: 50, y: 50), heading: 0)]
        XCTAssertEqual(RTSLayout.select(pts, in: CGRect(x: 20, y: 20, width: -15, height: -15)), ["a"])
        XCTAssertEqual(RTSLayout.hitTest(pts, at: CGPoint(x: 48, y: 52), tolerance: 6), "b")
    }

    func testCameraClampsToWorld() {
        let c = RTSLayout.camera(centeredOn: CGPoint(x: 0, y: 0), viewport: CGSize(width: 100, height: 100),
                                 world: CGSize(width: 300, height: 300))
        XCTAssertEqual(c, .zero)
        let d = RTSLayout.camera(centeredOn: CGPoint(x: 300, y: 300), viewport: CGSize(width: 100, height: 100),
                                 world: CGSize(width: 300, height: 300))
        XCTAssertEqual(d, CGPoint(x: 200, y: 200))
    }

    func testTokenLabels() {
        XCTAssertEqual(RTSLayout.tokens(950), "950")
        XCTAssertEqual(RTSLayout.tokens(12_400), "12.4K")
        XCTAssertEqual(RTSLayout.tokens(1_200_000), "1.2M")
    }
}
