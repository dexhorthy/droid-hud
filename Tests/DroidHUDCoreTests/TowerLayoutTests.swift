import XCTest
@testable import DroidHUDCore

final class TowerLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func occ(_ id: String, _ s: TowerStatus, _ ws: String?, ago: TimeInterval? = nil) -> TowerOccupant {
        TowerOccupant(id: id, status: s, workstream: ws, lastActivity: ago.map { now.addingTimeInterval(-$0) },
                      progress: nil)
    }

    func testEmptyBuildingHasJustALobby() {
        let f = TowerLayout.floors([], maxFloors: 8)
        XCTAssertEqual(f.count, 1)
        XCTAssertEqual(f[0].kind, .lobby)
        XCTAssertEqual(f[0].code, "L")
        XCTAssertNil(TowerLayout.call(f, now: now))
    }

    func testWorkstreamsBecomeFloorsInNameOrderAndUnassignedGoToLobby() {
        let f = TowerLayout.floors([
            occ("a", .working, "zeta"), occ("b", .idle, nil), occ("c", .working, "Alpha"),
            occ("d", .done, "  "), occ("e", .working, "beta"),
        ], maxFloors: 10)
        XCTAssertEqual(f.map(\.label), ["Lobby", "Alpha", "beta", "zeta"])
        XCTAssertEqual(f.map(\.code), ["L", "01", "02", "03"])
        XCTAssertEqual(Set(f[0].occupants.map(\.id)), ["b", "d"])
    }

    func testOverflowMergesIntoAnnexKeepingUrgentFloors() {
        var list: [TowerOccupant] = []
        for i in 0..<10 { list.append(occ("w\(i)", .working, "ws\(i)")) }
        list.append(occ("x", .waiting, "ws9"))
        let f = TowerLayout.floors(list, maxFloors: 4)  // lobby + 2 kept + annex
        XCTAssertEqual(f.count, 4)
        XCTAssertEqual(f.last?.kind, .annex(mergedFloors: 8))
        XCTAssertTrue(f.contains { $0.kind == .workstream("ws9") }, "waiting floor keeps its own storey")
        XCTAssertEqual(f.reduce(0) { $0 + $1.occupants.count }, list.count, "nobody is lost")
        XCTAssertEqual(f.map(\.number), [0, 1, 2, 3])
    }

    func testSixtyDroidsNeverExceedMaxFloors() {
        let list = (0..<60).map { occ("d\($0)", TowerStatus.allCases[$0 % 5], "ws\($0 % 23)", ago: Double($0) * 60) }
        for m in [1, 2, 3, 6, 12, 40] {
            let f = TowerLayout.floors(list, maxFloors: m)
            XCTAssertLessThanOrEqual(f.count, max(2, m))
            XCTAssertEqual(f.reduce(0) { $0 + $1.occupants.count }, 60)
        }
    }

    func testOccupantsLineUpByUrgencyWithLongestWaitAtTheDoor() {
        let sorted = TowerLayout.sortOccupants([
            occ("idle", .idle, nil, ago: 5), occ("w-new", .waiting, nil, ago: 10),
            occ("w-old", .waiting, nil, ago: 900), occ("err", .error, nil, ago: 1),
            occ("work-old", .working, nil, ago: 500), occ("work-new", .working, nil, ago: 3),
        ])
        XCTAssertEqual(sorted.map(\.id), ["w-old", "w-new", "err", "work-new", "work-old", "idle"])
    }

    func testLiftIsCalledToLongestWaitingThenError() {
        let f = TowerLayout.floors([
            occ("a", .waiting, "b-team", ago: 60), occ("b", .waiting, "c-team", ago: 600),
            occ("c", .error, "a-team", ago: 9000),
        ], maxFloors: 10)
        XCTAssertEqual(TowerLayout.call(f, now: now), TowerCall(floorIndex: 3, occupantID: "b", reason: .waiting))
        let g = TowerLayout.floors([occ("c", .error, "a-team", ago: 9), occ("d", .working, nil)], maxFloors: 10)
        XCTAssertEqual(TowerLayout.call(g, now: now), TowerCall(floorIndex: 1, occupantID: "c", reason: .error))
    }

    func testStalenessIsDiscrete() {
        XCTAssertEqual(TowerLayout.staleness(lastActivity: now.addingTimeInterval(-30), now: now), 1.0)
        XCTAssertEqual(TowerLayout.staleness(lastActivity: now.addingTimeInterval(-1800), now: now), 0.5)
        XCTAssertEqual(TowerLayout.staleness(lastActivity: now.addingTimeInterval(-7200), now: now), 0.25)
        XCTAssertEqual(TowerLayout.staleness(lastActivity: nil, now: now), 0.5)
    }

    func testAgeLabels() {
        XCTAssertEqual(TowerLayout.age(since: nil, now: now), "—")
        XCTAssertEqual(TowerLayout.age(since: now.addingTimeInterval(-5), now: now), "now")
        XCTAssertEqual(TowerLayout.age(since: now.addingTimeInterval(-300), now: now), "5m")
        XCTAssertEqual(TowerLayout.age(since: now.addingTimeInterval(-7300), now: now), "2h")
        XCTAssertEqual(TowerLayout.age(since: now.addingTimeInterval(-200_000), now: now), "2d")
        XCTAssertEqual(TowerLayout.age(since: now.addingTimeInterval(60), now: now), "now")
    }

    func testMaxFloors() {
        XCTAssertEqual(TowerLayout.maxFloors(extent: 500, minPitch: 40), 12)
        XCTAssertEqual(TowerLayout.maxFloors(extent: 10, minPitch: 40), 2)
        XCTAssertEqual(TowerLayout.maxFloors(extent: 100, minPitch: 0), 2)
    }

    func testVerticalGeometryStacksBottomUpBesideShaft() {
        let g = TowerLayout.geometry(floorCount: 4, in: CGRect(x: 0, y: 0, width: 200, height: 400),
                                     axis: .vertical, shaft: 40, gap: 4)
        XCTAssertEqual(g.shaft, CGRect(x: 0, y: 0, width: 40, height: 400))
        XCTAssertEqual(g.floors[0], CGRect(x: 44, y: 300, width: 156, height: 100))
        XCTAssertEqual(g.floors[3], CGRect(x: 44, y: 0, width: 156, height: 100))
        XCTAssertEqual(g.car(at: 0), CGRect(x: 0, y: 300, width: 40, height: 100))
        XCTAssertEqual(g.car(at: 1.5), CGRect(x: 0, y: 150, width: 40, height: 100))
        XCTAssertEqual(g.car(at: 99).minY, 0, "clamped to the top floor")
    }

    func testHorizontalGeometryRunsLeftToRightAboveShaft() {
        let g = TowerLayout.geometry(floorCount: 5, in: CGRect(x: 10, y: 0, width: 1000, height: 80),
                                     axis: .horizontal, shaft: 12, gap: 2)
        XCTAssertEqual(g.shaft, CGRect(x: 10, y: 68, width: 1000, height: 12))
        XCTAssertEqual(g.floors[0], CGRect(x: 10, y: 0, width: 200, height: 66))
        XCTAssertEqual(g.floors[4].maxX, 1010)
        XCTAssertEqual(g.car(at: 2), CGRect(x: 410, y: 68, width: 200, height: 12))
        XCTAssertEqual(TowerLayout.geometry(floorCount: 0, in: .zero, axis: .vertical, shaft: 10).floors, [])
    }

    func testSlotsFillFromLiftSideAndReportOverflow() {
        let r = CGRect(x: 0, y: 0, width: 100, height: 20)
        let s = TowerLayout.slots(count: 3, in: r, pitch: CGSize(width: 20, height: 20))
        XCTAssertEqual(s.points, [CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 10), CGPoint(x: 50, y: 10)])
        XCTAssertEqual(s.overflow, 0)
        let o = TowerLayout.slots(count: 9, in: r, pitch: CGSize(width: 20, height: 20))
        XCTAssertEqual(o.capacity, 5)
        XCTAssertEqual(o.points.count, 5, "last slot hosts the +N marker")
        XCTAssertEqual(o.overflow, 5)
        let grid = TowerLayout.slots(count: 4, in: CGRect(x: 0, y: 0, width: 40, height: 40),
                                     pitch: CGSize(width: 20, height: 20))
        XCTAssertEqual(grid.points[2], CGPoint(x: 10, y: 10), "second row is above the first")
        XCTAssertEqual(TowerLayout.slots(count: 2, in: CGRect(x: 0, y: 0, width: 5, height: 5),
                                         pitch: CGSize(width: 20, height: 20)).overflow, 2)
    }

    func testElevatorEasesAndRetargetsFromCurrentPosition() {
        let e = TowerElevator(from: 0, to: 4, departedAt: now)
        XCTAssertEqual(e.travelTime, 1.4, accuracy: 1e-5)
        XCTAssertEqual(e.position(at: now), 0)
        XCTAssertEqual(e.position(at: now.addingTimeInterval(0.7)), 2, accuracy: 1e-5)
        XCTAssertEqual(e.position(at: now.addingTimeInterval(5)), 4)
        XCTAssertTrue(e.isMoving(at: now.addingTimeInterval(0.5)))
        XCTAssertEqual(e.doorOpening(at: now.addingTimeInterval(1.0)), 0)
        XCTAssertEqual(e.doorOpening(at: now.addingTimeInterval(1.55)), 0.5, accuracy: 1e-5)
        XCTAssertEqual(e.doorOpening(at: now.addingTimeInterval(9)), 1)

        let mid = now.addingTimeInterval(0.7)
        let r = e.retarget(to: 0, at: mid)
        XCTAssertEqual(r.from, 2, accuracy: 1e-5)
        XCTAssertEqual(r.position(at: mid), 2, accuracy: 1e-5, "no jump on retarget")
        XCTAssertEqual(e.retarget(to: 4, at: mid), e, "same target keeps the trip")
        XCTAssertEqual(TowerElevator(from: 0, to: 40, departedAt: now).travelTime, TowerElevator.maxTravel)

        let parked = TowerElevator(at: 3, now: now)
        XCTAssertEqual(parked.position(at: now), 3)
        XCTAssertFalse(parked.isMoving(at: now))
    }
}
