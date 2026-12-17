import XCTest
@testable import DroidHUDCore

final class RadarLayoutTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func contact(_ id: String, _ group: String? = nil, ago: TimeInterval?) -> RadarContact {
        RadarContact(id: id, group: group, lastActivity: ago.map { now.addingTimeInterval(-$0) }, startedAt: nil)
    }

    func testAgeFallsBackToStartAndClampsFuture() {
        let started = RadarContact(id: "a", group: nil, lastActivity: nil, startedAt: now.addingTimeInterval(-90))
        XCTAssertEqual(started.age(at: now), 90)
        XCTAssertEqual(contact("b", ago: -30).age(at: now), 0)
        XCTAssertNil(contact("c", ago: nil).age(at: now))
    }

    func testScaleAutoRangesToTheFleetAndIsMonotonic() {
        // Hub edge snaps down from the freshest age (never under 5s); rim snaps up to the stalest.
        XCTAssertEqual(RadarScale(fitting: [2, 400]).minAge, 5)
        XCTAssertEqual(RadarScale(fitting: [2, 400]).maxAge, 15 * 60)
        XCTAssertEqual(RadarScale(fitting: [40, 18_000]).minAge, 5)
        // A fleet whose freshest droid ages from 4s to 50s keeps the same range.
        XCTAssertEqual(RadarScale(fitting: [4, 3_000]), RadarScale(fitting: [50, 3_000]))
        XCTAssertEqual(RadarScale(fitting: [40, 18_000]).maxAge, 6 * 3600)
        XCTAssertEqual(RadarScale(fitting: [7_200, 9_000]).minAge, 3600)
        XCTAssertGreaterThanOrEqual(RadarScale(fitting: [7_200, 9_000]).maxAge, 4 * 3600)
        XCTAssertEqual(RadarScale(fitting: [2_592_000.0]).maxAge, 30 * 86_400)
        XCTAssertEqual(RadarScale(fitting: []).minAge, 5)

        let s = RadarScale(minAge: 5, maxAge: 3600)
        XCTAssertEqual(s.fraction(forAge: 0), RadarScale.innerFraction, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: 5), RadarScale.innerFraction, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: 3600), 1, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: 99_999), 1, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: nil), 1)
        var last = -1.0
        for a in stride(from: 5.0, through: 3600, by: 30) {
            let f = s.fraction(forAge: a)
            XCTAssertGreaterThan(f, last)
            last = f
        }
        // Log scale: the first minute gets far more room than the last one.
        XCTAssertGreaterThan(s.fraction(forAge: 60) - s.fraction(forAge: 5),
                             (s.fraction(forAge: 3600) - s.fraction(forAge: 3540)) * 5)
    }

    func testRealFleetWorkingDroidsSpreadOverTheInnerThird() {
        let fleet = ModeDroid.realFleet()
        let contacts = fleet.map { RadarContact(id: $0.id, group: $0.workstream, lastActivity: $0.lastActivity, startedAt: $0.startedAt) }
        let pic = RadarLayout.picture(contacts, now: ModeDroid.demoNow)
        let working = Set(fleet.filter { $0.status == .working }.map(\.id))
        let ranges = pic.plots.filter { working.contains($0.id) }.map(\.range)
        XCTAssertGreaterThan(ranges.count, 5)
        XCTAssertGreaterThanOrEqual(ranges.max()! - ranges.min()!, 0.25)
        // Idle droids keep the outer rings.
        let idle = pic.plots.filter { !working.contains($0.id) }.map(\.range)
        XCTAssertGreaterThan(idle.min()!, ranges.max()!)
    }

    func testRangeBlendEasesBetweenScales() {
        let a = RadarScale(minAge: 5, maxAge: 3600), b = RadarScale(minAge: 30, maxAge: 86_400)
        XCTAssertEqual(RadarScale.blend(a, b, t: 0), a)
        XCTAssertEqual(RadarScale.blend(a, b, t: 1).maxAge, b.maxAge, accuracy: 1e-6)
        let mid = RadarScale.blend(a, b, t: 0.5)
        XCTAssertGreaterThan(mid.maxAge, a.maxAge); XCTAssertLessThan(mid.maxAge, b.maxAge)
        XCTAssertEqual(RadarScale.blend(a, b, t: 5).minAge, b.minAge, accuracy: 1e-6)
    }

    func testRingsAreOrderedSpacedAndEndAtRim() {
        for (lo, hi) in [(5.0, 60.0), (5, 300), (5, 900), (5, 3600), (10, 6 * 3600), (5, 86_400), (60, 7 * 86_400), (3600, 30 * 86_400)] {
            let s = RadarScale(minAge: lo, maxAge: hi)
            let rings = s.rings
            XCTAssertEqual(rings.last, hi)
            let fr = rings.map { s.fraction(forAge: $0) }
            for (a, b) in zip(fr, fr.dropFirst()) { XCTAssertGreaterThan(b - a, 0.14 - 1e-9) }
            for f in fr { XCTAssertGreaterThan(f, RadarScale.innerFraction + 0.1 - 1e-9) }
        }
        XCTAssertGreaterThanOrEqual(RadarScale(minAge: 5, maxAge: 86_400).rings.count, 3)
    }

    func testLabels() {
        XCTAssertEqual(RadarScale.label(2), "now")
        XCTAssertEqual(RadarScale.label(45), "45s")
        XCTAssertEqual(RadarScale.label(15 * 60), "15m")
        XCTAssertEqual(RadarScale.label(6 * 3600), "6h")
        XCTAssertEqual(RadarScale.label(7 * 86_400), "7d")
    }

    func testInkFadesTowardTheRim() {
        XCTAssertEqual(RadarScale.ink(range: RadarScale.innerFraction), 1, accuracy: 1e-9)
        XCTAssertEqual(RadarScale.ink(range: 0), 1, accuracy: 1e-9)
        XCTAssertEqual(RadarScale.ink(range: 1), RadarScale.rimInk, accuracy: 1e-9)
        XCTAssertGreaterThan(RadarScale.ink(range: 0.4), RadarScale.ink(range: 0.8))
    }

    func testLabelsStayWithinReachOfTheirBlipOrDrop() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 300)
        let c = CGPoint(x: 150, y: 150)
        let a = RadarLabelRequest(id: "a", anchor: CGPoint(x: 200, y: 150), size: CGSize(width: 60, height: 14), outwardRight: true)
        // A blocker right beside the blip: the only free spots are far away, so the label drops.
        let blocked = [CGRect(x: 200, y: 100, width: 100, height: 100)]
        XCTAssertTrue(RadarLayout.placeLabels([a], reserved: blocked, obstacles: [], bounds: bounds, center: c, hubRadius: 10,
                                              radialSteps: 4, maxDistance: 24).isEmpty)
        let placed = RadarLayout.placeLabels([a], reserved: [], obstacles: [], bounds: bounds, center: c, hubRadius: 10,
                                             radialSteps: 1, maxDistance: 24)
        XCTAssertEqual(placed.count, 1)
        let near = RadarLayout.nearestPoint(on: placed[0].rect, to: a.anchor)
        XCTAssertLessThanOrEqual(hypot(near.x - a.anchor.x, near.y - a.anchor.y), 24)
        XCTAssertFalse(placed[0].leader)
    }
    func testEmptyAndSingle() {
        XCTAssertTrue(RadarLayout.picture([], now: now).plots.isEmpty)
        let one = RadarLayout.picture([contact("a", ago: 10)], now: now)
        XCTAssertEqual(one.plots.count, 1)
        XCTAssertEqual(one.sectors.count, 1)
        XCTAssertTrue((0..<RadarLayout.twoPi).contains(one.plots[0].bearing))
    }

    func testPlotsAreDeterministicAndSpread() {
        let cs = (0..<60).map { contact("droid-\($0)", ["alpha", "beta", nil, "gamma"][$0 % 4], ago: Double($0) * 97) }
        let a = RadarLayout.picture(cs, now: now)
        let b = RadarLayout.picture(cs.reversed(), now: now)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: a.plots.map { ($0.id, $0.bearing) }),
                       Dictionary(uniqueKeysWithValues: b.plots.map { ($0.id, $0.bearing) }))
        XCTAssertEqual(a.plots.count, 60)
        XCTAssertEqual(a.sectors.map(\.name), ["alpha", "beta", "gamma", nil])
        // No two droids share a bearing.
        let bearings = a.plots.map(\.bearing).sorted()
        for (x, y) in zip(bearings, bearings.dropFirst()) { XCTAssertGreaterThan(y - x, 0.05) }
        // Every droid sits inside its own group's sector.
        for c in cs {
            let p = a.plots.first { $0.id == c.id }!
            let s = a.sectors.first { $0.name == c.group }!
            let rel = RadarLayout.normalize(p.bearing - s.start)
            XCTAssertLessThan(rel, s.end - s.start)
        }
    }

    func testSectorsWeightedByCountWithAFloor() {
        let w = RadarLayout.sectorWidths([12, 7, 3, 2, 1, 1])
        XCTAssertEqual(w.reduce(0, +), RadarLayout.twoPi, accuracy: 1e-9)
        for x in w { XCTAssertGreaterThanOrEqual(x, RadarLayout.minSector - 1e-9) }
        XCTAssertGreaterThan(w[0], w[1])
        XCTAssertGreaterThan(w[1], w[2])
        XCTAssertEqual(w[4], RadarLayout.minSector, accuracy: 1e-9)
        // Too many groups for the floor: equal shares that still fill the circle.
        let many = RadarLayout.sectorWidths(Array(repeating: 1, count: 20))
        XCTAssertEqual(many.reduce(0, +), RadarLayout.twoPi, accuracy: 1e-9)
        XCTAssertEqual(RadarLayout.sectorWidths([]), [])
        XCTAssertEqual(RadarLayout.sectorWidths([5]).first!, RadarLayout.twoPi, accuracy: 1e-9)
    }

    func testLabelsGrowOutwardAndNeverOverlapEachOtherRimLabelsOrBlips() {
        var rng = SystemRandomNumberGenerator()
        let bounds = CGRect(x: 0, y: 0, width: 296, height: 330)
        let c = CGPoint(x: 148, y: 165)
        let hubR: CGFloat = 130 * 0.12
        let hub = CGRect(x: c.x - hubR, y: c.y - hubR, width: hubR * 2, height: hubR * 2)
        for _ in 0..<50 {
            let blips = (0..<26).map { _ in
                RadarLayout.point(bearing: Double.random(in: 0..<RadarLayout.twoPi, using: &rng),
                                  range: Double.random(in: 0.12...1, using: &rng), center: c, radius: 130)
            }
            let reserved = (0..<6).map { i in
                let p = RadarLayout.point(bearing: Double(i), range: 1, center: c, radius: 130)
                return CGRect(x: p.x - 35, y: p.y - 7, width: 70, height: 14)
            }
            let reqs = blips.prefix(8).enumerated().map { i, p in
                RadarLabelRequest(id: "\(i)", anchor: p, size: CGSize(width: CGFloat.random(in: 40...150, using: &rng), height: 15),
                                  outwardRight: p.x >= c.x)
            }
            let placed = RadarLayout.placeLabels(Array(reqs), reserved: reserved, obstacles: blips, bounds: bounds,
                                                 center: c, hubRadius: hubR)
            for (i, a) in placed.enumerated() {
                XCTAssertTrue(bounds.contains(a.rect))
                for r in reserved { XCTAssertFalse(a.rect.intersects(r)) }
                for b in placed[(i + 1)...] { XCTAssertFalse(a.rect.intersects(b.rect)) }
                for p in blips { XCTAssertFalse(a.rect.contains(p)) }
                let req = reqs.first { $0.id == a.id }!
                // On its blip's side of the centre line, clear of the hub, growing away from the blip.
                XCTAssertFalse(a.rect.intersects(hub))
                if req.outwardRight {
                    XCTAssertGreaterThanOrEqual(a.rect.minX, c.x)
                    XCTAssertGreaterThan(a.rect.minX, req.anchor.x)
                } else {
                    XCTAssertLessThanOrEqual(a.rect.maxX, c.x)
                    XCTAssertLessThan(a.rect.maxX, req.anchor.x)
                }
                // Never further from the hub's side than the blip: the label's nearest edge is not closer to the centre.
                let near = RadarLayout.nearestPoint(on: a.rect, to: req.anchor)
                let d = hypot(near.x - req.anchor.x, near.y - req.anchor.y)
                XCTAssertLessThanOrEqual(d, 4 * 16 + 18 + 8)
                XCTAssertEqual(a.leader, d > 24)
            }
        }
    }

    func testLabelPrefersTheSpotRightBesideItsBlip() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 300)
        let c = CGPoint(x: 150, y: 150)
        let right = RadarLabelRequest(id: "r", anchor: CGPoint(x: 200, y: 120), size: CGSize(width: 60, height: 14), outwardRight: true)
        let left = RadarLabelRequest(id: "l", anchor: CGPoint(x: 100, y: 180), size: CGSize(width: 60, height: 14), outwardRight: false)
        let placed = RadarLayout.placeLabels([right, left], reserved: [], obstacles: [], bounds: bounds, center: c, hubRadius: 15)
        XCTAssertEqual(placed.map(\.id), ["r", "l"])
        XCTAssertEqual(placed[0].rect.minX, 207); XCTAssertEqual(placed[0].rect.midY, 120)
        XCTAssertEqual(placed[1].rect.maxX, 93); XCTAssertEqual(placed[1].rect.midY, 180)
        XCTAssertFalse(placed[0].leader); XCTAssertFalse(placed[1].leader)
    }

    func testLabelThatWouldCrossTheCentreIsDropped() {
        // A blip just right of centre with a wide label and a narrow right half: nowhere outward to go.
        let bounds = CGRect(x: 0, y: 0, width: 120, height: 60)
        let c = CGPoint(x: 60, y: 30)
        let r = RadarLabelRequest(id: "a", anchor: CGPoint(x: 64, y: 30), size: CGSize(width: 80, height: 14), outwardRight: true)
        XCTAssertTrue(RadarLayout.placeLabels([r], reserved: [], obstacles: [], bounds: bounds, center: c, hubRadius: 0).isEmpty)
    }

    func testForcedLabelIsAlwaysPlacedAndOthersDrop() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let blocked = [CGRect(x: 0, y: 0, width: 100, height: 100)]
        let a = RadarLabelRequest(id: "a", anchor: CGPoint(x: 60, y: 50), size: CGSize(width: 20, height: 10), outwardRight: true)
        let b = RadarLabelRequest(id: "b", anchor: CGPoint(x: 60, y: 50), size: CGSize(width: 20, height: 10), outwardRight: true, forced: true)
        let placed = RadarLayout.placeLabels([a, b], reserved: blocked, obstacles: [], bounds: bounds,
                                             center: CGPoint(x: 50, y: 50), hubRadius: 5)
        XCTAssertEqual(placed.map(\.id), ["b"])
        XCTAssertGreaterThanOrEqual(placed[0].rect.minX, 50)
    }
    func testBearingIsStableAsDroidAges() {
        let early = RadarLayout.picture([contact("a", "w", ago: 10), contact("b", "w", ago: 20)], now: now)
        let later = RadarLayout.picture([contact("a", "w", ago: 500), contact("b", "w", ago: 20)], now: now)
        XCTAssertEqual(early.plots.first { $0.id == "a" }!.bearing, later.plots.first { $0.id == "a" }!.bearing)
        XCTAssertLessThan(early.plots.first { $0.id == "a" }!.range, later.plots.first { $0.id == "a" }!.range)
    }

    func testPointAndPolarRoundTrip() {
        let c = CGPoint(x: 100, y: 100)
        let north = RadarLayout.point(bearing: 0, range: 1, center: c, radius: 50)
        XCTAssertEqual(north.x, 100, accuracy: 1e-9); XCTAssertEqual(north.y, 50, accuracy: 1e-9)
        let east = RadarLayout.point(bearing: .pi / 2, range: 0.5, center: c, radius: 50)
        XCTAssertEqual(east.x, 125, accuracy: 1e-9); XCTAssertEqual(east.y, 100, accuracy: 1e-9)
        for b in stride(from: 0.0, to: 6.2, by: 0.7) {
            let p = RadarLayout.point(bearing: b, range: 0.6, center: c, radius: 80)
            let (bb, r) = RadarLayout.polar(of: p, center: c, radius: 80)
            XCTAssertEqual(bb, b, accuracy: 1e-9); XCTAssertEqual(r, 0.6, accuracy: 1e-9)
        }
    }

    func testSinglePassSweepAndPing() {
        // One turn over 2 s: north at the start, east half a second in, then it stops.
        XCTAssertEqual(RadarLayout.passBearing(elapsed: 0, duration: 2)!, 0, accuracy: 1e-9)
        XCTAssertEqual(RadarLayout.passBearing(elapsed: 0.5, duration: 2)!, .pi / 2, accuracy: 1e-9)
        XCTAssertNil(RadarLayout.passBearing(elapsed: 2, duration: 2))
        XCTAssertNil(RadarLayout.passBearing(elapsed: -0.1, duration: 2))
        // A blip due east pings once the beam reaches it (0.5 s) and is spent 0.6 s later.
        XCTAssertNil(RadarLayout.passPing(bearing: .pi / 2, elapsed: 0.4, duration: 2, pingDuration: 0.6))
        XCTAssertEqual(RadarLayout.passPing(bearing: .pi / 2, elapsed: 0.8, duration: 2, pingDuration: 0.6)!, 0.5, accuracy: 1e-9)
        XCTAssertNil(RadarLayout.passPing(bearing: .pi / 2, elapsed: 1.2, duration: 2, pingDuration: 0.6))
        // A blip just west of north is crossed last and can ping after the beam has finished.
        XCTAssertNotNil(RadarLayout.passPing(bearing: -0.01, elapsed: 2.1, duration: 2, pingDuration: 0.6))
    }

    func testChangedFindsNewAndStatusChangesOnly() {
        let old = ["a": "working", "b": "idle", "c": "idle"]
        let new = ["a": "working", "b": "waiting", "d": "working"]
        XCTAssertEqual(RadarLayout.changed(from: old, to: new), ["b", "d"])
        XCTAssertEqual(RadarLayout.changed(from: new, to: new), [])
    }

    func testLabelledPutsNeedsYouFirstThenFreshest() {
        let plots = [("a", 0.9), ("b", 0.2), ("c", 0.5), ("d", 0.3), ("e", 0.95)].map {
            RadarPlot(id: $0.0, bearing: 0, range: $0.1, age: nil)
        }
        XCTAssertEqual(RadarLayout.labelled(plots, needsYou: ["e"], nearest: 2), ["e", "b", "d"])
        XCTAssertEqual(RadarLayout.labelled(plots, needsYou: [], nearest: 0), [])
        XCTAssertEqual(RadarLayout.labelled([], needsYou: ["x"], nearest: 3), [])
        // Errors come after needs-you and before the freshest; a droid in both sets counts once.
        XCTAssertEqual(RadarLayout.labelled(plots, needsYou: ["e"], errors: ["a", "e"], nearest: 1), ["e", "a", "b"])
    }

    func testNeedsYouInADenseHubClusterKeepsItsLabelOnTheSmallCard() {
        // 296x445 card: scope about 128pt in radius, a dozen working droids packed near the hub.
        let bounds = CGRect(x: 0, y: 0, width: 296, height: 330)
        let c = CGPoint(x: 148, y: 165)
        let hubR: CGFloat = 128 * 0.12
        var blips: [CGPoint] = []
        for i in 0..<14 {
            blips.append(RadarLayout.point(bearing: 0.3 + Double(i) * 0.12, range: 0.16 + Double(i % 4) * 0.05, center: c, radius: 128))
        }
        let urgent = blips[6]
        let reqs = blips.indices.map { i in
            RadarLabelRequest(id: i == 6 ? "needs-you" : "w\(i)", anchor: blips[i], size: CGSize(width: 110, height: 15),
                              outwardRight: blips[i].x >= c.x, reach: i == 6 ? 40 : nil)
        }
        // Needs-you first, then working droids; every label must keep within reach.
        let ordered = [reqs[6]] + reqs.enumerated().filter { $0.offset != 6 }.map(\.element)
        let placed = RadarLayout.placeLabels(ordered, reserved: [], obstacles: blips, bounds: bounds, center: c,
                                             hubRadius: hubR, radialSteps: 1, maxDistance: 24)
        let mine = placed.first { $0.id == "needs-you" }
        XCTAssertNotNil(mine)
        if let mine {
            let near = RadarLayout.nearestPoint(on: mine.rect, to: urgent)
            XCTAssertLessThanOrEqual(hypot(near.x - urgent.x, near.y - urgent.y), 40)
        }
        for p in placed where p.id != "needs-you" {
            let a = reqs.first { $0.id == p.id }!.anchor
            let near = RadarLayout.nearestPoint(on: p.rect, to: a)
            XCTAssertLessThanOrEqual(hypot(near.x - a.x, near.y - a.y), 24)
        }
        // With every close spot blocked, a needs-you label still lands by using its longer reach.
        let blocker = CGRect(x: urgent.x - 30, y: urgent.y - 24, width: 60, height: 48)
        let narrow = RadarLabelRequest(id: "needs-you", anchor: urgent, size: CGSize(width: 70, height: 15),
                                       outwardRight: true, reach: 40)
        let far = RadarLayout.placeLabels([narrow], reserved: [blocker], obstacles: [urgent], bounds: bounds, center: c,
                                          hubRadius: hubR, radialSteps: 1, maxDistance: 24)
        XCTAssertEqual(far.map(\.id), ["needs-you"])
        XCTAssertTrue(far.first?.leader ?? false)
    }
    func testCalloutPrefersLongestWaitThenLatestFinishThenLatest() {
        func d(_ id: String, _ s: ModeStatus, ago: TimeInterval?) -> ModeDroid {
            ModeDroid(id: id, title: id, status: s, lastActivity: ago.map { now.addingTimeInterval(-$0) })
        }
        let waiting = [d("w1", .waiting, ago: 60), d("w2", .waiting, ago: 600), d("x", .working, ago: 1)]
        XCTAssertEqual(RadarLayout.callout(waiting, now: now)?.id, "w2")
        XCTAssertEqual(RadarLayout.callout(waiting, now: now)?.kind, .needsYou(count: 2))

        let calm = [d("old", .done, ago: 3000), d("new", .done, ago: 30), d("x", .working, ago: 1)]
        XCTAssertEqual(RadarLayout.callout(calm, now: now)?.id, "new")
        XCTAssertEqual(RadarLayout.callout(calm, now: now)?.kind, .finished)

        let busy = [d("i", .idle, ago: 9000), d("x", .working, ago: 4), d("u", .working, ago: nil)]
        XCTAssertEqual(RadarLayout.callout(busy, now: now)?.id, "x")
        XCTAssertEqual(RadarLayout.callout(busy, now: now)?.kind, .latest)
        XCTAssertNil(RadarLayout.callout([], now: now))
    }



    func testHitTestPicksNearestWithinTolerance() {
        let pts: [(id: String, point: CGPoint)] = [("a", CGPoint(x: 10, y: 10)), ("b", CGPoint(x: 16, y: 10))]
        XCTAssertEqual(RadarLayout.hitTest(pts, at: CGPoint(x: 14, y: 10), tolerance: 8), "b")
        XCTAssertEqual(RadarLayout.hitTest(pts, at: CGPoint(x: 11, y: 11), tolerance: 8), "a")
        XCTAssertNil(RadarLayout.hitTest(pts, at: CGPoint(x: 60, y: 60), tolerance: 8))
        XCTAssertNil(RadarLayout.hitTest([], at: .zero, tolerance: 8))
    }

    func testLanesKeepGapAndPreferMiddle() {
        XCTAssertEqual(RadarLayout.lanes(for: [10, 100, 200], minGap: 12, laneCount: 3), [1, 1, 1])
        let xs: [CGFloat] = [10, 12, 14, 40, 41]
        let lanes = RadarLayout.lanes(for: xs, minGap: 12, laneCount: 3)
        XCTAssertEqual(lanes.count, xs.count)
        for l in 0..<3 {
            let inLane = xs.indices.filter { lanes[$0] == l }.map { xs[$0] }.sorted()
            for (a, b) in zip(inLane, inLane.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 12) }
        }
        // Overflow still returns a valid lane.
        let crowd = RadarLayout.lanes(for: Array(repeating: 5, count: 10), minGap: 12, laneCount: 2)
        XCTAssertTrue(crowd.allSatisfy { (0..<2).contains($0) })
        XCTAssertEqual(RadarLayout.lanes(for: [], minGap: 12, laneCount: 0), [])
    }
}
