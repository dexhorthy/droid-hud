import XCTest
@testable import DroidHUDCore

final class SkylineLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func droid(_ id: String, _ status: SkylineStatus = .working, tokens: Int? = nil, startedMinsAgo: Double = 10,
               activeSecsAgo: Double? = 5, progress: Double? = nil) -> SkylineInput {
        SkylineInput(id: id, status: status, tokens: tokens,
                     startedAt: now.addingTimeInterval(-startedMinsAgo * 60),
                     lastActivity: activeSecsAgo.map { now.addingTimeInterval(-$0) }, progress: progress)
    }

    func many(_ n: Int) -> [SkylineInput] {
        (0..<n).map { i in
            droid("d\(i)", SkylineStatus.allCases[i % 5], tokens: i % 3 == 0 ? nil : (i + 1) * 9_000,
                  startedMinsAgo: Double(i * 7 + 1), progress: i % 4 == 0 ? 0.4 : nil)
        }
    }

    let strip = CGRect(x: 0, y: 0, width: 1000, height: 60)
    let column = CGRect(x: 0, y: 0, width: 220, height: 700)
    let regular = CGRect(x: 0, y: 0, width: 420, height: 480)

    func testEmptyInputGivesEmptyScene() {
        let s = SkylineLayout.scene([], in: regular, now: now, metrics: .medium)
        XCTAssertTrue(s.buildings.isEmpty)
        XCTAssertNil(SkylineLayout.hit(CGPoint(x: 10, y: 10), in: s))
        XCTAssertEqual(SkylineLayout.moonFill([]), 0)
    }

    func testZeroSizeIsSafe() {
        let s = SkylineLayout.scene(many(12), in: .zero, now: now, metrics: .strip)
        XCTAssertTrue(s.buildings.isEmpty)
    }

    func testHeightIsMonotonicInWorkAndBounded() {
        let maxW = 1_000_000.0
        var last = -1.0
        for w in [0.0, 10, 1_000, 50_000, 999_999, 1_000_000, 5_000_000] {
            let h = SkylineLayout.heightFraction(work: w, maxWork: maxW)
            XCTAssertGreaterThanOrEqual(h, last)
            XCTAssertGreaterThanOrEqual(h, SkylineLayout.minHeightFraction)
            XCTAssertLessThanOrEqual(h, 1)
            last = h
        }
        XCTAssertEqual(SkylineLayout.heightFraction(work: 5, maxWork: 0), SkylineLayout.minHeightFraction)
    }

    func testWorkFallsBackToRuntimeWhenTokensUnknown() {
        XCTAssertEqual(SkylineLayout.work(droid("a", tokens: 1234), now: now), 1234)
        XCTAssertEqual(SkylineLayout.work(droid("a", tokens: nil, startedMinsAgo: 1), now: now),
                       60 * SkylineLayout.tokensPerSecondEstimate, accuracy: 0.001)
        let none = SkylineInput(id: "x", status: .idle)
        XCTAssertEqual(SkylineLayout.work(none, now: now), 0)
    }

    func testActivityDecaysWithHalfLife() {
        XCTAssertEqual(SkylineLayout.activity(droid("a", activeSecsAgo: 0), now: now), 1, accuracy: 1e-9)
        XCTAssertEqual(SkylineLayout.activity(droid("a", activeSecsAgo: 300), now: now), 0.5, accuracy: 1e-9)
        XCTAssertEqual(SkylineLayout.activity(droid("a", .idle, activeSecsAgo: nil), now: now), 0)
    }

    func testOldestDroidsStandOnTheLeft() {
        let s = SkylineLayout.scene([droid("new", startedMinsAgo: 1), droid("old", startedMinsAgo: 90),
                                     droid("mid", startedMinsAgo: 30)], in: strip, now: now, metrics: .strip)
        XCTAssertEqual(s.buildings.map(\.id), ["old", "mid", "new"])
        XCTAssertLessThan(s.buildings[0].body.minX, s.buildings[1].body.minX)
    }

    func testStripIsOneStreetAndColumnStacksStreets() {
        XCTAssertEqual(SkylineLayout.scene(many(60), in: strip, now: now, metrics: .strip).rows.count, 1)
        XCTAssertEqual(SkylineLayout.scene(many(12), in: strip, now: now, metrics: .strip).rows.count, 1)
        XCTAssertGreaterThan(SkylineLayout.scene(many(12), in: column, now: now, metrics: .small).rows.count, 1)
        XCTAssertEqual(SkylineLayout.scene(many(1), in: column, now: now, metrics: .small).rows.count, 1)
    }

    func testBuildingsStayInsideTheirLotsAndOnTheGround() {
        for (rect, metrics) in [(strip, SkylineMetrics.strip), (column, .small), (regular, .medium),
                                (CGRect(x: 10, y: 20, width: 240, height: 200), .small)] {
            for n in [1, 12, 60] {
                let s = SkylineLayout.scene(many(n), in: rect, now: now, metrics: metrics)
                XCTAssertEqual(s.buildings.count, n)
                XCTAssertEqual(Set(s.buildings.map(\.id)).count, n)
                for b in s.buildings {
                    let row = s.rows[b.row]
                    XCTAssertEqual(b.body.maxY, row.ground, accuracy: 0.001)
                    XCTAssertGreaterThanOrEqual(b.body.minX, b.lot.minX - 0.001)
                    XCTAssertLessThanOrEqual(b.body.maxX, b.lot.maxX + 0.001)
                    XCTAssertGreaterThanOrEqual(b.lot.minX, rect.minX - 0.001)
                    XCTAssertLessThanOrEqual(b.lot.maxX, rect.maxX + 0.001)
                    XCTAssertGreaterThanOrEqual(row.top, rect.minY - 0.001)
                    XCTAssertLessThanOrEqual(row.ground, rect.maxY + 0.001)
                    if b.heightFraction < 1 || rect.height > 100 {
                        XCTAssertGreaterThanOrEqual(b.body.minY, row.top - 0.001, "\(n) in \(rect)")
                    }
                }
            }
        }
    }

    func testLotsDoNotOverlap() {
        let s = SkylineLayout.scene(many(60), in: regular, now: now, metrics: .medium)
        for (i, a) in s.buildings.enumerated() {
            for b in s.buildings[(i + 1)...] {
                XCTAssertFalse(a.lot.insetBy(dx: 0.01, dy: 0.01).intersects(b.lot), "\(a.id) \(b.id)")
            }
        }
    }

    func testTallestDroidGetsTallestTower() {
        let s = SkylineLayout.scene([droid("small", tokens: 1_000), droid("big", tokens: 2_000_000),
                                     droid("mid", tokens: 80_000)], in: regular, now: now, metrics: .medium)
        let byId = Dictionary(uniqueKeysWithValues: s.buildings.map { ($0.id, $0) })
        XCTAssertGreaterThan(byId["big"]!.body.height, byId["mid"]!.body.height)
        XCTAssertGreaterThan(byId["mid"]!.body.height, byId["small"]!.body.height)
        XCTAssertEqual(byId["big"]!.heightFraction, 1, accuracy: 1e-9)
    }

    func testBeaconsCranesAndScaffold() {
        let s = SkylineLayout.scene([droid("w", .waiting), droid("c", .working, tokens: 500_000, progress: 0.25),
                                     droid("d", .done, tokens: 500_000, progress: 0.25)],
                                    in: regular, now: now, metrics: .medium)
        let byId = Dictionary(uniqueKeysWithValues: s.buildings.map { ($0.id, $0) })
        XCTAssertTrue(byId["w"]!.hasBeacon)
        XCTAssertFalse(byId["c"]!.hasBeacon)
        let c = byId["c"]!
        XCTAssertTrue(c.hasCrane)
        XCTAssertLessThan(c.builtFloors, c.floors)
        XCTAssertEqual(SkylineLayout.window(c, floor: c.floors - 1, bay: 0, phase: 0, animated: false), .scaffold)
        XCTAssertNotEqual(SkylineLayout.window(c, floor: 0, bay: 0, phase: 0, animated: false), .scaffold)
        XCTAssertFalse(byId["d"]!.hasCrane)
        XCTAssertEqual(byId["d"]!.builtFloors, byId["d"]!.floors)
    }

    func testWindowsFitInsideTheBody() {
        let s = SkylineLayout.scene(many(12), in: regular, now: now, metrics: .medium)
        for b in s.buildings where b.floors > 0 && b.bays > 0 {
            for f in [0, b.floors - 1] {
                for bay in [0, b.bays - 1] {
                    let r = SkylineLayout.windowRect(b, floor: f, bay: bay, metrics: s.metrics)
                    XCTAssertTrue(r.minX >= b.body.minX && r.maxX <= b.body.maxX && r.minY >= b.body.minY && r.maxY <= b.body.maxY, "\(b.id) f\(f) b\(bay) \(r) not in \(b.body)")
                }
            }
        }
    }

    func testBusyTowersLightMoreWindowsThanDoneOnes() {
        func lit(_ status: SkylineStatus) -> Double {
            let s = SkylineLayout.scene([droid("x", status, tokens: 1_000_000, activeSecsAgo: 0)],
                                        in: CGRect(x: 0, y: 0, width: 200, height: 600), now: now, metrics: .large)
            let b = s.buildings[0]
            var on = 0, total = 0
            for f in 0..<b.floors { for bay in 0..<b.bays {
                total += 1
                if SkylineLayout.window(b, floor: f, bay: bay, phase: 0, animated: false) != .dark { on += 1 }
            } }
            return Double(on) / Double(max(total, 1))
        }
        XCTAssertGreaterThan(lit(.working), lit(.idle))
        XCTAssertGreaterThan(lit(.idle), lit(.done))
        XCTAssertGreaterThan(lit(.working), 0.5)
    }

    func testErrorTowersShowAlertWindows() {
        let s = SkylineLayout.scene([droid("err", .error, tokens: 1_000_000)],
                                    in: CGRect(x: 0, y: 0, width: 200, height: 600), now: now, metrics: .large)
        let b = s.buildings[0]
        var alerts = 0
        for f in 0..<b.floors { for bay in 0..<b.bays where SkylineLayout.window(b, floor: f, bay: bay, phase: 0, animated: false) == .alert { alerts += 1 } }
        XCTAssertGreaterThan(alerts, 0)
    }

    func testTwinkleChangesOnlySomeWindowsAndIsStaticWithoutMotion() {
        let s = SkylineLayout.scene([droid("x", .working, tokens: 1_000_000)],
                                    in: CGRect(x: 0, y: 0, width: 200, height: 600), now: now, metrics: .large)
        let b = s.buildings[0]
        func pattern(_ t: Double, _ animated: Bool) -> [SkylineWindow] {
            (0..<b.floors).flatMap { f in (0..<b.bays).map { SkylineLayout.window(b, floor: f, bay: $0, phase: t, animated: animated) } }
        }
        XCTAssertEqual(pattern(0, false), pattern(100, false))
        let a = pattern(10, true), c = pattern(10.5, true)
        let changed = zip(a, c).filter { $0 != $1 }.count
        XCTAssertGreaterThan(changed, 0)
        XCTAssertLessThan(Double(changed) / Double(a.count), 0.25)
    }

    func testBeaconBlinksAndHoldsUnderReduceMotion() {
        let states = stride(from: 0.0, to: 3.2, by: 0.1).map { SkylineLayout.beaconOn(id: "w", phase: $0, animated: true) }
        XCTAssertTrue(states.contains(true))
        XCTAssertTrue(states.contains(false))
        XCTAssertTrue(SkylineLayout.beaconOn(id: "w", phase: 1.0, animated: false))
        XCTAssertEqual(SkylineLayout.craneSwing(id: "c", phase: 4, animated: false), 0)
    }

    func testHitTestFindsTheLotUnderThePointer() {
        let s = SkylineLayout.scene(many(12), in: strip, now: now, metrics: .strip)
        for b in s.buildings {
            XCTAssertEqual(SkylineLayout.hit(CGPoint(x: b.lot.midX, y: b.lot.minY + 1), in: s), b.id)
        }
        XCTAssertNil(SkylineLayout.hit(CGPoint(x: -5, y: 30), in: s))
    }

    func testHashIsStableAndInRange() {
        XCTAssertEqual(SkylineLayout.hash01("abc", 1), SkylineLayout.hash01("abc", 1))
        XCTAssertNotEqual(SkylineLayout.hash01("abc", 1), SkylineLayout.hash01("abc", 2))
        let vals = (0..<2000).map { SkylineLayout.hash01("seed", $0) }
        XCTAssertTrue(vals.allSatisfy { $0 >= 0 && $0 < 1 })
        let mean = vals.reduce(0, +) / Double(vals.count)
        XCTAssertEqual(mean, 0.5, accuracy: 0.05)
    }

    func testStarsAreDeterministicAndInside() {
        let r = CGRect(x: 0, y: 0, width: 400, height: 100)
        let a = SkylineLayout.stars(in: r), b = SkylineLayout.stars(in: r)
        XCTAssertEqual(a, b)
        XCTAssertFalse(a.isEmpty)
        XCTAssertTrue(a.allSatisfy { r.contains($0) })
        XCTAssertTrue(SkylineLayout.stars(in: .zero).isEmpty)
    }

    func testLabels() {
        XCTAssertEqual(SkylineLayout.tokens(950), "950")
        XCTAssertEqual(SkylineLayout.tokens(1_200), "1.2k")
        XCTAssertEqual(SkylineLayout.tokens(48_000), "48k")
        XCTAssertEqual(SkylineLayout.tokens(3_400_000), "3.4M")
        XCTAssertEqual(SkylineLayout.age(from: now.addingTimeInterval(-42 * 60), now: now), "42m")
        XCTAssertEqual(SkylineLayout.age(from: now.addingTimeInterval(-3 * 3600), now: now), "3h")
        XCTAssertEqual(SkylineLayout.age(from: nil, now: now), "–")
        XCTAssertEqual(SkylineLayout.moonFill([droid("a", .done), droid("b")]), 0.5)
    }

    func testSixtyDroidSceneIsCheap() {
        let inputs = many(60)
        measure {
            for _ in 0..<30 {
                let s = SkylineLayout.scene(inputs, in: regular, now: now, metrics: .medium)
                for b in s.buildings { for f in 0..<b.floors { for bay in 0..<b.bays {
                    _ = SkylineLayout.window(b, floor: f, bay: bay, phase: 1, animated: true)
                } } }
            }
        }
    }
}
