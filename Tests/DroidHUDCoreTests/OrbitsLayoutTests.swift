import XCTest
@testable import DroidHUDCore

final class OrbitsLayoutTests: XCTestCase {
    typealias L = OrbitsLayout
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func body(_ id: String, _ phase: L.Phase, age: TimeInterval? = 600, quiet: TimeInterval? = 10,
              tokens: Int? = 20_000) -> L.Body {
        L.Body(id: id, phase: phase,
               startedAt: age.map { now.addingTimeInterval(-$0) },
               lastActivity: quiet.map { now.addingTimeInterval(-$0) },
               tokens: tokens)
    }

    // Radius = age

    func testScaleSnapsToTicksAndSpansADecade() {
        let s = L.AgeScale(ages: [400, 1_000])
        XCTAssertEqual(s.lo, 300)
        XCTAssertEqual(s.hi, 3_600)
        XCTAssertEqual(s.visibleTicks, [300, 900, 3_600])
        let empty = L.AgeScale(ages: [])
        XCTAssertEqual(empty.lo, 60)
        XCTAssertEqual(empty.hi, 3_600)
    }

    func testOlderDroidsOrbitFurtherOut() {
        let bodies = [body("a", .working, age: 30), body("b", .working, age: 600), body("c", .working, age: 86_400)]
        let s = L.scale(for: bodies, now: now)
        let r = bodies.map { L.orbitFraction(of: $0, scale: s, now: now, inner: 0.2) }
        XCTAssertLessThan(r[0], r[1])
        XCTAssertLessThan(r[1], r[2])
        XCTAssertGreaterThanOrEqual(r[0], 0.2)
        XCTAssertLessThanOrEqual(r[2], 1)
    }

    func testUnknownStartSitsOnTheRim() {
        let b = body("x", .idle, age: nil)
        XCTAssertEqual(L.orbitFraction(of: b, scale: L.AgeScale(ages: [60]), now: now, inner: 0.2), 1)
    }

    func testScaleIsLogarithmicAndClamped() {
        let s = L.AgeScale(lo: 60, hi: 6_000)
        XCTAssertEqual(s.fraction(600), 0.5, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(1), 0)
        XCTAssertEqual(s.fraction(1e9), 1)
    }

    // Speed = activity

    func testBusierDroidsOrbitFaster() {
        let busy = L.angularSpeed(of: body("a", .working, quiet: 0), now: now)
        let slow = L.angularSpeed(of: body("b", .working, quiet: 1_800), now: now)
        XCTAssertEqual(busy, L.workingMaxSpeed, accuracy: 1e-9)
        XCTAssertLessThan(slow, busy)
        XCTAssertGreaterThanOrEqual(slow, L.workingMinSpeed)
        XCTAssertGreaterThan(slow, L.angularSpeed(of: body("c", .idle), now: now))
    }

    func testWaitingDroidsHaveNoSpeedAndNoLoopIsTooFast() {
        XCTAssertEqual(L.angularSpeed(of: body("w", .waiting), now: now), 0)
        for phase in L.Phase.allCases {
            let period = 2 * Double.pi / max(1e-9, L.angularSpeed(of: body("p", phase, quiet: 0), now: now))
            XCTAssertGreaterThan(period, 2.8)
        }
    }

    // Size = tokens

    func testSizeGrowsWithTokensOnALogScale() {
        XCTAssertEqual(L.sizeFraction(tokens: nil), 0)
        XCTAssertEqual(L.sizeFraction(tokens: 1_000), 0)
        XCTAssertEqual(L.sizeFraction(tokens: 31_623), 0.5, accuracy: 0.01)
        XCTAssertEqual(L.sizeFraction(tokens: 5_000_000), 1)
        let small = L.planetRadius(tokens: 2_000, minRadius: 2, maxRadius: 5, count: 12)
        let big = L.planetRadius(tokens: 900_000, minRadius: 2, maxRadius: 5, count: 12)
        XCTAssertLessThan(small, big)
        XCTAssertLessThan(L.planetRadius(tokens: 900_000, minRadius: 2, maxRadius: 5, count: 60), big)
    }

    // Projection and hit testing

    func testFlatStripIsAnEdgeOnEllipse() {
        let strip = L.ellipse(in: CGRect(x: 0, y: 0, width: 1_000, height: 60), inset: 8, flatten: true)
        XCTAssertEqual(strip.rx, 492)
        XCTAssertEqual(strip.ry, 22)
        XCTAssertTrue(strip.isEdgeOn)
        XCTAssertLessThan(strip.depth(angle: -.pi / 2), 0)
        let square = L.ellipse(in: CGRect(x: 0, y: 0, width: 300, height: 200), inset: 10, flatten: false)
        XCTAssertEqual(square.rx, square.ry)
        XCTAssertEqual(square.rx, 90)
        XCTAssertEqual(square.depth(angle: 1), 0)
        let p = square.point(fraction: 1, angle: 0)
        XCTAssertEqual(p.x, 240, accuracy: 1e-9)
        XCTAssertEqual(p.y, 100, accuracy: 1e-9)
    }

    func testHitTestPicksNearestWithinSlop() {
        let hits = [L.Hit(id: "a", center: CGPoint(x: 0, y: 0), radius: 3),
                    L.Hit(id: "b", center: CGPoint(x: 10, y: 0), radius: 3)]
        XCTAssertEqual(L.hitTest(CGPoint(x: 6, y: 0), in: hits), "b")
        XCTAssertEqual(L.hitTest(CGPoint(x: 1, y: 1), in: hits), "a")
        XCTAssertNil(L.hitTest(CGPoint(x: 40, y: 40), in: hits))
        XCTAssertNil(L.hitTest(.zero, in: []))
    }

    func testPhaseIsStableAndSpread() {
        XCTAssertEqual(L.phaseOffset(for: "droid-1"), L.phaseOffset(for: "droid-1"))
        XCTAssertNotEqual(L.phaseOffset(for: "droid-1"), L.phaseOffset(for: "droid-2"))
        for id in ["", "a", "droid-60"] {
            XCTAssertTrue((0..<(2 * Double.pi)).contains(L.phaseOffset(for: id)))
        }
    }

    // Clock

    func testClockMovesSmoothlyAndWaitingStopsThenRipplesOnce() {
        let c = L.Clock()
        c.advance(to: 0, targets: ["a": .init(speed: 0.5, waiting: false)])
        let a0 = c.angle(of: "a")
        XCTAssertEqual(a0, L.phaseOffset(for: "a"))
        c.advance(to: 0.1, targets: ["a": .init(speed: 0.5, waiting: false)])
        XCTAssertEqual(c.angle(of: "a") - a0, 0.05, accuracy: 1e-9)

        // Becomes waiting at t=0.1: decelerates, no jump.
        var t = 0.1
        var last = c.angle(of: "a")
        var ripples: [Double] = []
        while t < 3 {
            t += 1.0 / 30
            c.advance(to: t, targets: ["a": .init(speed: 0, waiting: true)])
            let step = c.angle(of: "a") - last
            XCTAssertGreaterThanOrEqual(step, 0)
            XCTAssertLessThan(step, 0.5 / 30 + 1e-9)
            last = c.angle(of: "a")
            if let r = c.ripple(of: "a", at: t) { ripples.append(r) }
        }
        XCTAssertEqual(c.planets["a"]?.speed, 0)
        XCTAssertFalse(ripples.isEmpty)
        // One ripple: progress only ever increases, so it never restarts.
        XCTAssertEqual(ripples, ripples.sorted())
        XCTAssertNil(c.ripple(of: "a", at: t))

        // Resuming clears the waiting mark and speeds back up.
        c.advance(to: t + 0.1, targets: ["a": .init(speed: 0.5, waiting: false)])
        XCTAssertNil(c.planets["a"]?.waitingSince)
        XCTAssertGreaterThan(c.planets["a"]!.speed, 0)
    }

    func testClockClampsLongGapsAndDropsGoneDroids() {
        let c = L.Clock()
        c.advance(to: 0, targets: ["a": .init(speed: 1, waiting: false), "b": .init(speed: 1, waiting: false)])
        let a0 = c.angle(of: "a")
        c.advance(to: 3_600, targets: ["a": .init(speed: 1, waiting: false)])
        XCTAssertEqual(c.angle(of: "a") - a0, L.Clock.maxStep, accuracy: 1e-9)
        XCTAssertNil(c.planets["b"])
        c.advance(to: 3_601, targets: [:])
        XCTAssertTrue(c.planets.isEmpty)
    }

    func testClockHandles60Droids() {
        let c = L.Clock()
        let targets = Dictionary(uniqueKeysWithValues: (0..<60).map { ("d\($0)", L.Clock.Target(speed: 0.3, waiting: $0 % 7 == 0)) })
        for i in 0..<30 { c.advance(to: Double(i) / 30, targets: targets) }
        XCTAssertEqual(c.planets.count, 60)
        XCTAssertEqual(c.planets["d0"]?.speed, 0)
    }

    // Labels

    func testLabels() {
        XCTAssertEqual(L.ageLabel(42), "42S")
        XCTAssertEqual(L.ageLabel(720), "12M")
        XCTAssertEqual(L.ageLabel(7_200), "2H")
        XCTAssertEqual(L.ageLabel(172_800), "2D")
        XCTAssertEqual(L.ageLabel(1_300_000), "2W")
        XCTAssertEqual(L.tokenLabel(850), "850")
        XCTAssertEqual(L.tokenLabel(34_500), "34K")
        XCTAssertEqual(L.tokenLabel(1_250_000), "1.2M")
        XCTAssertEqual(L.tokenLabel(42_000_000), "42M")
    }
}
