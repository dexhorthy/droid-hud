import XCTest
@testable import DroidHUDCore

final class AquariumLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func inputs(_ n: Int) -> [AquariumFishInput] {
        (0..<n).map { (i: Int) -> AquariumFishInput in
            let d = Double(i)
            let started: Date = now.addingTimeInterval(-d * 600)
            let last: Date = now.addingTimeInterval(-d * 20)
            return AquariumFishInput(id: "droid-\(i)", status: AquariumStatus.allCases[i % 5],
                                     startedAt: started, lastActivity: last,
                                     progress: Double(i % 10) / 10, tokens: i * 1000)
        }
    }

    func run(_ sim: inout AquariumSim, seconds: Double) {
        for _ in 0..<Int(seconds * 30) { sim.step(dt: 1.0 / 30) }
    }

    let sizes = [CGSize(width: 1200, height: 80), CGSize(width: 900, height: 60), CGSize(width: 220, height: 700),
                 CGSize(width: 240, height: 240), CGSize(width: 420, height: 520), CGSize(width: 800, height: 600)]

    func testSeedIsStableAndInRange() {
        XCTAssertEqual(AquariumSim.seed("abc"), AquariumSim.seed("abc"))
        XCTAssertNotEqual(AquariumSim.seed("abc"), AquariumSim.seed("abd"))
        for i in 0..<200 { XCTAssert((0..<1).contains(AquariumSim.seed("id\(i)"))) }
    }

    func testActivityDecays() {
        XCTAssertEqual(AquariumSim.activity(lastActivity: now, now: now), 1, accuracy: 1e-9)
        XCTAssertLessThan(AquariumSim.activity(lastActivity: now.addingTimeInterval(-300), now: now), 0.1)
        XCTAssertEqual(AquariumSim.activity(lastActivity: nil, now: now), 0)
        XCTAssertEqual(AquariumSim.activity(lastActivity: now.addingTimeInterval(60), now: now), 1, accuracy: 1e-9)
    }

    func testOlderDroidsAreBiggerFish() {
        let young = AquariumSim.ageFactor(startedAt: now.addingTimeInterval(-60), now: now)
        let old = AquariumSim.ageFactor(startedAt: now.addingTimeInterval(-6 * 3600), now: now)
        XCTAssertLessThan(young, old)
        XCTAssertEqual(old, 1)
        XCTAssertLessThan(AquariumSim.length(base: 20, ageFactor: young), AquariumSim.length(base: 20, ageFactor: old))
    }

    func testBusyFishSwimFaster() {
        let t = AquariumTank(size: CGSize(width: 800, height: 600))
        let busy = AquariumSim.cruiseSpeed(tank: t, status: .working, activity: 1)
        let quiet = AquariumSim.cruiseSpeed(tank: t, status: .working, activity: 0)
        XCTAssertGreaterThan(busy, quiet)
        XCTAssertGreaterThan(quiet, AquariumSim.cruiseSpeed(tank: t, status: .idle, activity: 1))
        XCTAssertEqual(AquariumSim.cruiseSpeed(tank: t, status: .waiting, activity: 1), 0)
    }

    func testDepthOrderByStatus() {
        let t = AquariumTank(size: CGSize(width: 800, height: 600))
        XCTAssertLessThan(t.y(fraction: AquariumTank.band(.done).upperBound), t.y(fraction: AquariumTank.band(.idle).lowerBound))
        XCTAssertLessThan(AquariumTank.band(.working).lowerBound, AquariumTank.band(.idle).lowerBound)
        XCTAssertEqual(AquariumSim.targetDepth(.waiting, seed: 0.3), 1)
    }

    func testSyncAddsUpdatesRemoves() {
        var sim = AquariumSim(size: CGSize(width: 800, height: 600))
        sim.sync(inputs(12), now: now)
        XCTAssertEqual(sim.fish.count, 12)
        run(&sim, seconds: 1)
        let kept = sim.fish.first { $0.id == "droid-0" }!
        var next = Array(inputs(12).prefix(5))
        next[0].status = .waiting
        sim.sync(next, now: now)
        XCTAssertEqual(sim.fish.map(\.id), next.map(\.id))
        let after = sim.fish.first { $0.id == "droid-0" }!
        XCTAssertEqual(after.x, kept.x, "existing fish keep their place")
        XCTAssertEqual(after.status, .waiting)
    }

    func testWaitingFishComeToTheGlassInSeparateSpots() {
        var sim = AquariumSim(size: CGSize(width: 800, height: 600))
        let ins = (0..<4).map { AquariumFishInput(id: "w\($0)", status: .waiting) }
        sim.sync(ins, now: now)
        run(&sim, seconds: 8)
        let slots = AquariumSim.glassSlots(count: 4, tank: sim.tank)
        for (x, s) in zip(sim.fish.map(\.x).sorted(), slots) { XCTAssertEqual(x, s, accuracy: 3) }
        for f in sim.fish { XCTAssertGreaterThan(f.z, 0.97) }
    }

    func testErrorFishSinkToTheSand() {
        var sim = AquariumSim(size: CGSize(width: 800, height: 600))
        sim.sync([AquariumFishInput(id: "e", status: .working, lastActivity: now)], now: now)
        run(&sim, seconds: 2)
        sim.sync([AquariumFishInput(id: "e", status: .error)], now: now)
        run(&sim, seconds: 8)
        let f = sim.fish[0]
        XCTAssertGreaterThan(f.y, sim.tank.sandY - f.drawLength * 0.4)
        XCTAssertLessThan(abs(f.vx), 1)
        XCTAssertGreaterThan(f.tilt, 0.3)
    }

    func testWorkingFishCoverMoreWaterThanIdle() {
        var sim = AquariumSim(size: CGSize(width: 800, height: 600))
        sim.sync([AquariumFishInput(id: "a", status: .working, lastActivity: now),
                  AquariumFishInput(id: "b", status: .idle, lastActivity: now)], now: now)
        var travel = [CGFloat](repeating: 0, count: 2)
        for _ in 0..<150 {
            let before = sim.fish.map(\.x)
            sim.step(dt: 1.0 / 30)
            for i in 0..<2 { travel[i] += abs(sim.fish[i].x - before[i]) }
        }
        XCTAssertGreaterThan(travel[0], travel[1] * 3)
    }

    func testFishStayInsideTheTankAtEverySize() {
        for size in sizes {
            for n in [0, 1, 12, 60] {
                var sim = AquariumSim(size: size)
                sim.sync(inputs(n), now: now)
                for _ in 0..<600 {
                    sim.step(dt: 1.0 / 30)
                    for f in sim.fish {
                        XCTAssert(f.x - f.drawLength / 2 >= sim.tank.left - 0.5 && f.x + f.drawLength / 2 <= sim.tank.right + 0.5,
                                  "\(size) n=\(n) x=\(f.x)")
                        XCTAssert(f.y >= sim.tank.surfaceY && f.y <= sim.tank.sandY, "\(size) y=\(f.y)")
                    }
                }
            }
        }
    }

    func testFishShrinkWhenCrowded() {
        let t = AquariumTank(size: CGSize(width: 800, height: 600))
        XCTAssertLessThan(AquariumSim.baseLength(tank: t, count: 60), AquariumSim.baseLength(tank: t, count: 12))
    }

    func testHitPicksFrontMostFish() {
        var sim = AquariumSim(size: CGSize(width: 800, height: 600))
        sim.sync([AquariumFishInput(id: "back", status: .done), AquariumFishInput(id: "front", status: .waiting)], now: now)
        run(&sim, seconds: 6)
        let front = sim.fish.first { $0.id == "front" }!
        XCTAssertEqual(sim.hit(CGPoint(x: front.x, y: front.y)), "front")
        XCTAssertNil(sim.hit(CGPoint(x: -100, y: -100)))
        XCTAssertEqual(sim.paintOrder.last?.id, "front")
    }

    func testPokeAttractsSwimmers() {
        var sim = AquariumSim(size: CGSize(width: 800, height: 600))
        sim.sync([AquariumFishInput(id: "a", status: .working, lastActivity: now)], now: now)
        let start = sim.fish[0].x
        let target = start < 400 ? start + 150 : start - 150
        sim.poke(at: CGPoint(x: target, y: 300))
        run(&sim, seconds: 2)
        XCTAssertLessThan(abs(sim.fish[0].x - target), abs(start - target))
        run(&sim, seconds: 2)
        XCTAssertNil(sim.poke)
    }

    func testRestingLayoutIsInsideAndDeterministic() {
        for size in sizes {
            let a = AquariumSim.restingLayout(inputs(60), size: size, now: now)
            let b = AquariumSim.restingLayout(inputs(60), size: size, now: now)
            XCTAssertEqual(a, b)
            let t = AquariumTank(size: size)
            for f in a {
                XCTAssert(f.x >= t.left && f.x <= t.right)
                XCTAssert(f.y >= t.surfaceY && f.y <= t.sandY)
            }
        }
        XCTAssertTrue(AquariumSim.restingLayout([], size: CGSize(width: 100, height: 100), now: now).isEmpty)
    }

    func testResizeKeepsRelativePositions() {
        var sim = AquariumSim(size: CGSize(width: 800, height: 600))
        sim.sync(inputs(6), now: now)
        let fx = (sim.fish[0].x - sim.tank.left) / (sim.tank.right - sim.tank.left)
        sim.resize(CGSize(width: 1200, height: 80))
        XCTAssertEqual((sim.fish[0].x - sim.tank.left) / (sim.tank.right - sim.tank.left), fx, accuracy: 1e-6)
        XCTAssertTrue(sim.tank.isStrip)
    }
}
