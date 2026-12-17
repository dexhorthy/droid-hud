import XCTest
@testable import DroidHUDCore

final class RTSLayoutTests: XCTestCase {
    private func units(_ droids: [ModeDroid]) -> [RTSUnit] {
        droids.map(RTSUnit.init)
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
    // MARK: Skirmish

    func testTestingComesFromTheTitle() {
        for t in ["QA: payment flows", "Fix flaky checkout e2e test", "Run the unit tests", "Testing the sync engine"] {
            XCTAssertTrue(RTSSkirmish.isTesting(title: t), t)
        }
        for t in ["Write release notes", "Contest entry", "Latest dashboards", "Attestation service"] {
            XCTAssertFalse(RTSSkirmish.isTesting(title: t), t)
        }
    }

    func testBugTitles() {
        for t in ["Fix flaky login test", "Investigate memory leak in sync", "Triage Sentry alerts", "Crash on launch", "Bug: dark mode"] {
            XCTAssertTrue(RTSSkirmish.isBug(title: t), t)
        }
        for t in ["Write release notes", "Bump dependencies", "Prefix cache keys", "Debug menu polish"] {
            XCTAssertFalse(RTSSkirmish.isBug(title: t), t)
        }
    }

    func testRoles() {
        XCTAssertEqual(RTSUnit(id: "a", group: nil, status: .working, title: "Add e2e tests").role, .fighter)
        XCTAssertEqual(RTSUnit(id: "b", group: nil, status: .working, title: "Write docs").role, .miner)
        XCTAssertEqual(RTSUnit(id: "c", group: nil, status: .waiting, title: "Fix tests").role, .needsYou)
        XCTAssertEqual(RTSUnit(id: "d", group: nil, status: .error, title: "x").role, .routed)
        XCTAssertEqual(RTSUnit(id: "e", group: nil, status: .idle, title: "x").role, .idle)
        XCTAssertEqual(RTSUnit(id: "f", group: nil, status: .done, title: "x").role, .done)
    }

    func testEnemies() {
        XCTAssertEqual(RTSSkirmish.enemy(role: .fighter, bug: true)?.state, .engaged)
        XCTAssertEqual(RTSSkirmish.enemy(role: .fighter, bug: false)?.kind, .task)
        XCTAssertEqual(RTSSkirmish.enemy(role: .routed, bug: false)?.state, .winning)
        XCTAssertEqual(RTSSkirmish.enemy(role: .miner, bug: true)?.state, .lurking)
        XCTAssertEqual(RTSSkirmish.enemy(role: .needsYou, bug: true)?.state, .lurking)
        XCTAssertNil(RTSSkirmish.enemy(role: .miner, bug: false))
        XCTAssertNil(RTSSkirmish.enemy(role: .idle, bug: false))
        XCTAssertNil(RTSSkirmish.enemy(role: .done, bug: true))
    }

    func testEngagedEnemyFallsDuringASortie() {
        let id = "w"
        XCTAssertEqual(RTSSkirmish.hp(.engaged, progress: 0.2, id: id, time: nil), 0.8, accuracy: 0.0001)
        let period = RTSSkirmish.fightPeriod
        let samples = stride(from: 0.0, to: period, by: period / 200).map { t -> (Double, Double) in
            (RTSSkirmish.sortie(id, time: t)!, RTSSkirmish.hp(.engaged, progress: 0.2, id: id, time: t))
        }
        for (p, hp) in samples {
            XCTAssertTrue((0...0.8 + 1e-9).contains(hp))
            if p < RTSSkirmish.walkOut { XCTAssertEqual(hp, 0.8, accuracy: 1e-9) }
            if p >= RTSSkirmish.fightEnd { XCTAssertEqual(hp, 0) }
        }
        // HP only goes down during the fight.
        let fight = samples.filter { $0.0 >= RTSSkirmish.walkOut && $0.0 < RTSSkirmish.fightEnd }.sorted { $0.0 < $1.0 }
        XCTAssertGreaterThan(fight.count, 10)
        for (a, b) in zip(fight, fight.dropFirst()) { XCTAssertLessThanOrEqual(b.1, a.1 + 1e-9) }
        XCTAssertEqual(RTSSkirmish.hp(.winning, progress: 0.9, id: id, time: 3), 1)
        XCTAssertEqual(RTSSkirmish.hp(.lurking, progress: nil, id: id, time: 3), 1)
    }

    func testFightersSortieFireAndComeHome() {
        let u = [RTSUnit(id: "f", group: "x", status: .working, title: "Fix flaky test")]
        let world = CGSize(width: 420, height: 400)
        let still = RTSLayout.map(u, world: world, at: nil)
        XCTAssertEqual(still.enemies.count, 1)
        XCTAssertEqual(still.camps.count, 1)
        let e = still.enemies[0], f = still.units[0]
        XCTAssertEqual(f.role, .fighter)
        XCTAssertEqual(e.kind, .bug)
        XCTAssertEqual(f.target, e.point)
        XCTAssertLessThan(hypot(Double(f.point.x - e.point.x), Double(f.point.y - e.point.y)), 20)
        XCTAssertFalse(RTSSkirmish.firing("f", time: nil))

        let base = still.bases[0].base
        var fired = false, popped = false, nearBase = false, nearFoe = false
        for t in stride(from: 0.0, to: RTSSkirmish.fightPeriod, by: 0.05) {
            let m = RTSLayout.map(u, world: world, at: t)
            let p = RTSSkirmish.sortie("f", time: t)!
            let fp = m.units[0].point
            if RTSSkirmish.firing("f", time: t) {
                fired = true
                XCTAssertTrue(p >= RTSSkirmish.walkOut && p < RTSSkirmish.fightEnd)
                XCTAssertNotNil(m.units[0].target)
            }
            if m.enemies[0].pop != nil { popped = true; XCTAssertFalse(m.enemies[0].alive) }
            if hypot(Double(fp.x - base.maxX), Double(fp.y - base.midY)) < 12 { nearBase = true }
            if hypot(Double(fp.x - e.point.x), Double(fp.y - e.point.y)) < 20 { nearFoe = true }
        }
        XCTAssertTrue(fired)
        XCTAssertTrue(popped)
        XCTAssertTrue(nearBase, "the sortie starts and ends at the base")
        XCTAssertTrue(nearFoe)
    }

    func testCampSitsInOpenGroundAndGrowsWithItsEnemies() {
        let world = CGSize(width: 420, height: 400)
        func camp(_ n: Int) -> RTSCamp {
            let u = (0..<n).map { RTSUnit(id: "b\($0)", group: "x", status: .idle, title: "Fix bug \($0)") }
            return RTSLayout.map(u, world: world, at: 0).camps[0]
        }
        XCTAssertLessThan(camp(1).radius, camp(6).radius)
        XCTAssertEqual(camp(6).bugs, 6)
        let m = RTSLayout.map([RTSUnit(id: "b", group: "x", status: .idle, title: "Fix bug")], world: world, at: 0)
        let c = m.camps[0], b = m.bases[0]
        // Right of the base and below the resource field.
        XCTAssertGreaterThan(c.center.x - c.radius, b.base.maxX)
        XCTAssertGreaterThan(c.center.y - c.radius, b.field.y + b.fieldRadius)
        XCTAssertTrue(b.cell.insetBy(dx: -1, dy: -1).contains(CGRect(x: c.center.x - c.radius, y: c.center.y - c.radius,
                                                                      width: c.radius * 2, height: c.radius * 2)))
    }

    func testFailedDroidsEnemyIsWinning() {
        let u = [RTSUnit(id: "e", group: "x", status: .error, title: "Investigate memory leak")]
        let m = RTSLayout.map(u, world: CGSize(width: 420, height: 400), at: 0)
        XCTAssertEqual(m.enemies.first?.state, .winning)
        XCTAssertEqual(m.enemies.first?.hp, 1)
        XCTAssertEqual(m.units.first?.role, .routed)
        XCTAssertEqual(m.camps.first?.winning, true)
    }

    func testNeedsYouStaysAtTheBaseEvenWhileTesting() {
        let u = [RTSUnit(id: "q", group: "x", status: .waiting, title: "Fix flaky test")]
        let m = RTSLayout.map(u, world: CGSize(width: 400, height: 300), at: 0)
        XCTAssertEqual(m.units[0].role, .needsYou)
        XCTAssertNil(m.units[0].target)
        XCTAssertGreaterThan(m.units[0].point.y, m.bases[0].base.maxY)
        XCTAssertEqual(m.enemies.first?.state, .lurking)
    }

    func testDemoHasMinersFightersAndEnemies() {
        for count in [12, 60] {
            let u = ModeDroid.demo(count: count).map(RTSUnit.init)
            let m = RTSLayout.map(u, world: CGSize(width: 800, height: 520), at: 2)
            XCTAssertGreaterThan(m.units.filter { $0.role == .fighter }.count, 0)
            XCTAssertGreaterThan(m.units.filter { $0.role == .miner }.count, 0)
            XCTAssertTrue(m.enemies.contains { $0.state == .engaged })
            XCTAssertTrue(m.enemies.contains { $0.state == .winning })
            XCTAssertEqual(m.enemies.count + m.camps.map(\.overflow).reduce(0, +),
                           u.filter { RTSSkirmish.enemy(role: $0.role, bug: $0.isBug) != nil }.count)
        }
    }

    func testEnemiesStayInsideTheirCell() {
        for size in [CGSize(width: 240, height: 210), CGSize(width: 420, height: 400), CGSize(width: 800, height: 420)] {
            for scale in [CGFloat(1), 1.7] {
                let m = RTSLayout.map(ModeDroid.demo(count: 60).map(RTSUnit.init), world: size, at: 1, scale: scale)
                for e in m.enemies {
                    let cell = m.bases.first { $0.group == e.group }!.cell
                    XCTAssertTrue(cell.contains(e.point), "\(size) \(scale) \(e.id)")
                }
            }
        }
    }
}
