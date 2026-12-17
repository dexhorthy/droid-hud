import XCTest
@testable import DroidHUDCore

final class RTSLayoutTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func unit(_ id: String, _ group: String?, _ status: ModeStatus, minutes: Double = 10) -> RTSUnit {
        RTSUnit(id: id, group: group, status: status, startedAt: now.addingTimeInterval(-minutes * 60))
    }

    /// Today's calm fleet: 26 droids, 12 working (all in droid-hud), 14 idle, none waiting, 6 workstreams.
    private var calmFleet: [RTSUnit] {
        var u: [RTSUnit] = []
        for i in 0..<12 { u.append(unit("dh\(i)", "droid-hud", .working, minutes: Double(5 + i * 20))) }
        for i in 0..<7 { u.append(unit("v\(i)", "Vulnerability discovery & remediation", .idle)) }
        for i in 0..<3 { u.append(unit("u\(i)", nil, .idle)) }
        for i in 0..<2 { u.append(unit("a\(i)", "Automated research & discovery", .idle)) }
        u.append(unit("l0", "droid-hud-local", .idle))
        u.append(unit("m0", "migration", .idle))
        return u
    }

    func testGroupsByWeightThenNameUnassignedLast() {
        XCTAssertEqual(RTSLayout.groups(calmFleet),
                       ["droid-hud", "Vulnerability discovery & remediation", "Automated research & discovery",
                        "droid-hud-local", "migration", nil])
    }

    func testEmptyMapHasNoTerritories() {
        let m = RTSLayout.map([], size: CGSize(width: 400, height: 300), now: now)
        XCTAssertTrue(m.territories.isEmpty)
        XCTAssertTrue(m.units.isEmpty)
    }

    func testTreemapAreasFollowWeightsAndTileTheMap() {
        let rect = CGRect(x: 0, y: 0, width: 296, height: 260)
        let weights: [Double] = [14, 9, 5, 4, 3, 3]
        let rects = RTSLayout.treemap(weights, in: rect)
        let total = weights.reduce(0, +)
        var covered: CGFloat = 0
        for (r, w) in zip(rects, weights) {
            XCTAssertEqual(Double(r.width * r.height) / Double(rect.width * rect.height), w / total, accuracy: 0.01)
            XCTAssertTrue(rect.insetBy(dx: -0.01, dy: -0.01).contains(r))
            covered += r.width * r.height
        }
        XCTAssertEqual(covered, rect.width * rect.height, accuracy: 0.5)
        for a in rects.indices { for b in rects.indices where a < b {
            let p = rects[a], q = rects[b]
            let w = min(p.maxX, q.maxX) - max(p.minX, q.minX), h = min(p.maxY, q.maxY) - max(p.minY, q.minY)
            XCTAssertTrue(w <= 0.01 || h <= 0.01, "territories \(a) and \(b) overlap")
        } }
    }

    func testBusiestWorkstreamGetsTheBiggestTerritoryAndBase() {
        let m = RTSLayout.map(calmFleet, size: CGSize(width: 296, height: 260), now: now)
        let areas = m.territories.map { $0.rect.width * $0.rect.height }
        XCTAssertEqual(areas.firstIndex(of: areas.max()!), 0)
        XCTAssertEqual(m.territories[0].name, "droid-hud")
        XCTAssertGreaterThanOrEqual(m.territories[0].base.width, m.territories[5].base.width)
    }

    func testIdleAndDoneDroidsAreCountsNotUnits() {
        let u = [unit("i", "x", .idle), unit("d", "x", .done), unit("w", "x", .working)]
        let m = RTSLayout.map(u, size: CGSize(width: 300, height: 300), now: now)
        XCTAssertEqual(m.units.map(\.id), ["w"])
        XCTAssertEqual(m.territories[0].idle, 1)
        XCTAssertEqual(m.territories[0].done, 1)
    }

    func testCalmFleetPlacesOnlyTheTwelveWorkingDroids() {
        let m = RTSLayout.map(calmFleet, size: CGSize(width: 296, height: 260), now: now)
        XCTAssertEqual(m.units.count, 12)
        XCTAssertTrue(m.units.allSatisfy { $0.status == .working && $0.number == 1 })
        XCTAssertEqual(m.territories.map(\.idle), [0, 7, 2, 1, 1, 3])
        XCTAssertEqual(m.territories.map(\.waiting).reduce(0, +), 0)
    }

    func testDistanceFromBaseGrowsWithTimeWorking() {
        let size = CGSize(width: 400, height: 400)
        var last = -1.0
        for minutes in [1.0, 15, 60, 240, 480] {
            let m = RTSLayout.map([unit("a", "x", .working, minutes: minutes)], size: size, now: now)
            let t = m.territories[0], p = m.units[0].point
            let d = Double(hypot(p.x - t.base.midX, p.y - t.base.midY))
            XCTAssertGreaterThan(d, last, "\(minutes)m")
            last = d
        }
        XCTAssertEqual(RTSLayout.reach(RTSLayout.horizon), 1, accuracy: 1e-9)
        XCTAssertEqual(RTSLayout.reach(RTSLayout.horizon * 10), 1)
        XCTAssertEqual(RTSLayout.reach(0), 0)
    }

    func testWaitingDroidsQueueAtTheirBase() {
        let u = [unit("w1", "x", .waiting), unit("w2", "x", .waiting), unit("w3", "x", .waiting), unit("k", "x", .working)]
        let m = RTSLayout.map(u, size: CGSize(width: 300, height: 300), now: now)
        let base = m.territories[0].base
        for w in m.units where w.status == .waiting {
            XCTAssertTrue(w.point.x > base.maxX && w.point.x <= base.maxX + 32, "\(w.point) \(base)")
            XCTAssertTrue(w.point.y >= base.minY && w.point.y <= base.maxY)
        }
    }

    func testUnitsStayInsideTheirTerritory() {
        for count in [1, 12, 60] {
            let u = ModeDroid.demo(count: count).map(RTSUnit.init)
            for size in [CGSize(width: 296, height: 260), CGSize(width: 220, height: 300), CGSize(width: 240, height: 120),
                         CGSize(width: 800, height: 560)] {
                let m = RTSLayout.map(u, size: size, now: ModeDroid.demoNow)
                let placed = m.units.count
                let fielded = u.filter { [.working, .error, .waiting].contains($0.status) }.count
                XCTAssertEqual(placed, fielded)
                XCTAssertEqual(m.territories.map(\.total).reduce(0, +), count)
                for p in m.units where p.status != .waiting {
                    let t = m.territories[p.number - 1]
                    XCTAssertTrue(t.rect.insetBy(dx: -0.01, dy: -0.01).contains(p.point), "\(count) \(size) \(p.id)")
                }
                for t in m.territories {
                    XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01).contains(t.rect))
                }
            }
        }
    }

    func testLayoutIsDeterministic() {
        let u = ModeDroid.demo(count: 60).map(RTSUnit.init)
        let size = CGSize(width: 296, height: 260)
        XCTAssertEqual(RTSLayout.map(u, size: size, now: ModeDroid.demoNow),
                       RTSLayout.map(u.shuffled(), size: size, now: ModeDroid.demoNow))
    }

    func testHitTestAndTerritoryLookup() {
        let m = RTSLayout.map([unit("w", "x", .working)], size: CGSize(width: 300, height: 300), now: now)
        let p = m.units[0].point
        XCTAssertEqual(RTSLayout.hitTest(m.units, at: CGPoint(x: p.x + 3, y: p.y), tolerance: 8), "w")
        XCTAssertNil(RTSLayout.hitTest(m.units, at: CGPoint(x: p.x + 30, y: p.y), tolerance: 8))
        XCTAssertEqual(RTSLayout.territory(m, at: CGPoint(x: 150, y: 150)), 1)
    }

    func testActiveDroidsWeighSixTimesIdleOnes() {
        let m = RTSLayout.map(calmFleet, size: CGSize(width: 760, height: 480), now: now)
        let areas = m.territories.map { Double($0.rect.width * $0.rect.height) }
        let total = areas.reduce(0, +)
        // droid-hud: 12 working → 36 + 2 = 38 of 38 + 5.5 + 3 + 2.5 + 2.5 + 3.5 = 55.
        XCTAssertEqual(areas[0] / total, 38.0 / 55.0, accuracy: 0.01)
        // Idle-only workstreams shrink to compact tiles.
        XCTAssertEqual(areas[1] / total, 5.5 / 55.0, accuracy: 0.01)
        XCTAssertEqual(RTSLayout.weight([unit("a", "x", .waiting), unit("b", "x", .idle)]), 2 + 3 + 0.5)
    }

    func testFanSpacesUnitsEvenlyDownTheMap() {
        let a = RTSLayout.fanAngles(radii: Array(repeating: 300, count: 12))
        XCTAssertEqual(a.count, 12)
        XCTAssertEqual(a.first!, 0.08, accuracy: 1e-9)
        XCTAssertEqual(a.last!, .pi / 2 - 0.08, accuracy: 1e-9)
        let gaps = zip(a, a.dropFirst()).map { sin($1) - sin($0) }
        for g in gaps { XCTAssertEqual(g, gaps[0], accuracy: 1e-9) }
        XCTAssertEqual(RTSLayout.fanAngles(radii: [100]), [.pi / 4])
        XCTAssertEqual(RTSLayout.fanAngles(radii: []), [])
    }

    func testCalmFleetUnitsAreFarEnoughApartVerticallyForTitles() {
        let m = RTSLayout.map(calmFleet, size: CGSize(width: 900, height: 530), now: now, header: 50, garrison: true)
        let ys = m.units.filter { $0.number == 1 && $0.status == .working }.map(\.point.y).sorted()
        XCTAssertEqual(ys.count, 12)
        for (a, b) in zip(ys, ys.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 18) }
    }

    func testPulseOnlyWhenActivityMoves() {
        let t0 = now, t1 = now.addingTimeInterval(5)
        XCTAssertEqual(RTSLayout.pulsed(previous: ["a": t0, "b": t0], current: ["a": t1, "b": t0, "c": t1]), ["a"])
        XCTAssertEqual(RTSLayout.pulsed(previous: ["a": 3], current: ["a": 4]), ["a"])
        XCTAssertEqual(RTSLayout.pulsePhase(elapsed: 0.3)!, 0.5, accuracy: 1e-9)
        XCTAssertNil(RTSLayout.pulsePhase(elapsed: 0.6))
        XCTAssertNil(RTSLayout.pulsePhase(elapsed: -1))
    }

    func testGroupsOrderByWeightNotHeadcount() {
        var u = (0..<5).map { unit("i\($0)", "quiet", .idle) }
        u += (0..<2).map { unit("w\($0)", "busy", .working) }
        XCTAssertEqual(RTSLayout.groups(u), ["busy", "quiet"])
    }

    func testGarrisonPlacesIdleSquaresInsideTheBase() {
        let u = (0..<7).map { unit("i\($0)", "x", .idle) } + [unit("w", "x", .working)]
        let size = CGSize(width: 500, height: 400)
        XCTAssertEqual(RTSLayout.map(u, size: size, now: now).units.filter { $0.status == .idle }.count, 0)
        let m = RTSLayout.map(u, size: size, now: now, garrison: true)
        let idle = m.units.filter { $0.status == .idle }
        XCTAssertEqual(idle.count, 7)
        for p in idle { XCTAssertTrue(m.territories[0].base.contains(p.point)) }
        XCTAssertEqual(Set(idle.map(\.id)).count, 7)
        XCTAssertEqual(RTSLayout.garrisonSlots(base: CGRect(x: 0, y: 0, width: 24, height: 24), count: 9).count, 4)
    }

    func testCrowdedNamedMapFallsBackToBadgesOnNarrowTiles() {
        // 60 droids over 10 workstreams in a regular window: some tiles are too small to hold a name.
        let statuses: [ModeStatus] = [.working, .idle, .working, .done, .waiting, .error]
        let u = (0..<60).map { i in unit("d\(i)", i % 10 == 9 ? nil : "workstream \(i % 10)", statuses[i % 6], minutes: Double(5 + i * 7)) }
        let m = RTSLayout.map(u, size: CGSize(width: 420, height: 496), now: now, header: 44, pitch: 16.8)
        XCTAssertEqual(m.territories.count, 10)
        let named = m.territories.filter { RTSLayout.carriesName($0, header: 44) }
        XCTAssertFalse(named.isEmpty)
        for t in m.territories where !RTSLayout.carriesName(t, header: 44) {
            // A fallback tile still has room for its badge inside it.
            XCTAssertTrue(t.rect.contains(t.badge) || t.rect.width < 20 || t.rect.height < 18)
        }
        let tiny = RTSTerritory(name: "x", number: 1, rect: CGRect(x: 0, y: 0, width: 40, height: 200),
                                base: CGRect(x: 6, y: 44, width: 20, height: 20), total: 1, working: 0, waiting: 0, idle: 1, error: 0, done: 0)
        XCTAssertFalse(RTSLayout.carriesName(tiny, header: 44))
        let short = RTSTerritory(name: "x", number: 1, rect: CGRect(x: 0, y: 0, width: 200, height: 50),
                                 base: CGRect(x: 24, y: 6, width: 20, height: 20), total: 1, working: 0, waiting: 0, idle: 1, error: 0, done: 0)
        XCTAssertFalse(RTSLayout.carriesName(short, header: 44))
    }

    func testAge() {
        XCTAssertEqual(RTSLayout.age(42), "42s")
        XCTAssertEqual(RTSLayout.age(720), "12m")
        XCTAssertEqual(RTSLayout.age(3 * 3600 + 5), "3h")
        XCTAssertEqual(RTSLayout.age(2 * 86_400), "2d")
    }
}
