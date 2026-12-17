import XCTest
@testable import DroidHUDCore

final class ElevatorsLayoutTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func fleet(_ n: Int) -> [ElevatorInput] {
        let statuses = ElevatorStatus.allCases
        let streams: [String?] = ["droid-hud", "billing", nil, "web", "infra", "docs", "mobile"]
        return (0..<n).map { (i: Int) -> ElevatorInput in
            let p: Double? = i % 3 == 0 ? nil : Double(i % 10) / 10
            let started: Date = now.addingTimeInterval(-Double(i) * 300)
            return ElevatorInput(id: "d\(i)", status: statuses[i % statuses.count],
                                 workstream: streams[i % streams.count], progress: p, startedAt: started)
        }
    }

    func testFloorsByStatusAndProgress() {
        let f = 10
        XCTAssertEqual(ElevatorLayout.floor(.init(id: "a", status: .waiting, progress: 0.9), floors: f, now: now), 0)
        XCTAssertEqual(ElevatorLayout.floor(.init(id: "a", status: .done), floors: f, now: now), 9)
        XCTAssertEqual(ElevatorLayout.floor(.init(id: "a", status: .working, progress: 0), floors: f, now: now), 1)
        XCTAssertEqual(ElevatorLayout.floor(.init(id: "a", status: .working, progress: 1), floors: f, now: now), 8)
        let aged = ElevatorInput(id: "a", status: .working, startedAt: now.addingTimeInterval(-ElevatorLayout.fullClimb))
        XCTAssertEqual(ElevatorLayout.floor(aged, floors: f, now: now), 8)
        XCTAssertEqual(ElevatorLayout.floor(.init(id: "a", status: .idle), floors: f, now: now), 1)
        let oldIdle = ElevatorInput(id: "a", status: .idle, startedAt: now.addingTimeInterval(-10 * ElevatorLayout.fullClimb))
        XCTAssertEqual(ElevatorLayout.floor(oldIdle, floors: f, now: now), 1)
    }

    func testGroupsFoldIntoOtherPastTheLimit() {
        let g = ElevatorLayout.groups(fleet(14), limit: 3)
        XCTAssertEqual(g.count, 3)
        XCTAssertEqual(g.last?.name, ElevatorLayout.otherName)
        XCTAssertEqual(g.reduce(0) { $0 + $1.members.count }, 14)
        let all = ElevatorLayout.groups(fleet(14), limit: 10)
        XCTAssertEqual(all.last?.name, ElevatorLayout.unassignedName)
        XCTAssertEqual(all.map(\.name).dropLast(), all.map(\.name).dropLast().sorted())
    }

    func testLanesNeverShareAFloor() {
        let lanes = ElevatorLayout.lanes([0, 0, 3, 0, 3, 5], limit: 2)
        XCTAssertEqual(lanes, [0, 1, 0, nil, 1, 0])
    }

    func testCarsStayInsideTheirShaftAtEverySize() {
        let sizes: [CGSize] = [.init(width: 220, height: 700), .init(width: 240, height: 240),
                               .init(width: 420, height: 520), .init(width: 800, height: 600)]
        for size in sizes {
            for n in [0, 1, 12, 60] {
                let bank = ElevatorLayout.layout(fleet(n), size: size, arrangement: .bank, now: now)
                XCTAssertEqual(bank.cars.count, n)
                XCTAssertFalse(bank.shafts.isEmpty)
                for car in bank.cars where car.lane != nil {
                    let well = bank.shafts[car.shaft].well
                    // Edge comparisons rather than CGRect.contains, whose rect overload differs on Linux Foundation.
                    let inside = car.frame.minX >= well.minX - 0.5 && car.frame.maxX <= well.maxX + 0.5
                        && car.frame.minY >= well.minY - 0.5 && car.frame.maxY <= well.maxY + 0.5
                    XCTAssertTrue(inside, "\(size) \(n) \(car.id) \(car.frame) \(well)")
                    XCTAssertGreaterThan(car.frame.width, 0)
                }
                for s in bank.shafts {
                    XCTAssertLessThanOrEqual(s.well.maxX, size.width + 0.5)
                    XCTAssertLessThanOrEqual(s.well.maxY, size.height + 0.5)
                }
                let placed = bank.cars.filter { $0.lane != nil }
                for a in placed { for b in placed where a.id < b.id {
                    XCTAssertFalse(a.frame.intersects(b.frame), "\(size) \(n) \(a.id) \(b.id)")
                } }
            }
        }
    }

    func testWaitingCarsSitAtTheLobbyAndDriveTheIndicator() {
        let inputs = [ElevatorInput(id: "w", status: .waiting, workstream: "a"),
                      ElevatorInput(id: "r", status: .working, workstream: "a", progress: 0.5)]
        let bank = ElevatorLayout.layout(inputs, size: .init(width: 420, height: 520), arrangement: .bank, now: now)
        XCTAssertEqual(bank.car("w")?.floor, 0)
        XCTAssertTrue(bank.car("w")?.doorsOpen ?? false)
        XCTAssertEqual(bank.shafts[0].shownFloor, 0)
        XCTAssertEqual(bank.shafts[0].lead, "w")
        XCTAssertEqual(bank.shafts[0].direction, .none)
        let lobby = bank.floorRows[0]
        XCTAssertEqual(bank.car("w")!.frame.midY, lobby.midY, accuracy: 1)
    }

    func testMovingShaftShowsHighestCarGoingUp() {
        let inputs = [ElevatorInput(id: "a", status: .working, workstream: "x", progress: 0.2),
                      ElevatorInput(id: "b", status: .working, workstream: "x", progress: 0.9),
                      ElevatorInput(id: "c", status: .done, workstream: "x")]
        let bank = ElevatorLayout.layout(inputs, size: .init(width: 420, height: 520), arrangement: .bank, now: now)
        XCTAssertEqual(bank.shafts[0].shownFloor, bank.car("b")?.floor)
        XCTAssertEqual(bank.shafts[0].direction, .up)
        XCTAssertEqual(bank.car("c")?.floor, bank.floors - 1)
    }

    func testStripIsARowOfIndicators() {
        let size = CGSize(width: 900, height: 60)
        XCTAssertEqual(ElevatorLayout.arrangement(size), .strip)
        let bank = ElevatorLayout.layout(fleet(60), size: size, arrangement: .strip, now: now)
        XCTAssertTrue(bank.floorRows.isEmpty)
        XCTAssertEqual(bank.cars.count, 60)
        XCTAssertLessThanOrEqual(bank.shafts.count, 6)
        for (a, b) in zip(bank.shafts, bank.shafts.dropFirst()) { XCTAssertLessThan(a.well.maxX, b.well.minX) }
        XCTAssertLessThanOrEqual(bank.shafts.last!.well.maxX, size.width)
    }

    func testEmptyBankStillHasAShaft() {
        let bank = ElevatorLayout.layout([], size: .init(width: 420, height: 520), arrangement: .bank, now: now)
        XCTAssertEqual(bank.shafts.count, 1)
        XCTAssertNil(bank.shafts[0].shownFloor)
        XCTAssertEqual(bank.floorRows.count, bank.floors)
    }
}
