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

    func testScaleFitsLadderAndIsMonotonic() {
        XCTAssertEqual(RadarScale(fitting: []).maxAge, 5 * 60)
        XCTAssertEqual(RadarScale(fitting: [30, 400]).maxAge, 15 * 60)
        XCTAssertEqual(RadarScale(fitting: [18_000.0]).maxAge, 6 * 3600)
        XCTAssertEqual(RadarScale(fitting: [2_592_000.0]).maxAge, 7 * 86_400)

        let s = RadarScale(maxAge: 3600)
        XCTAssertEqual(s.fraction(forAge: 0), RadarScale.innerFraction, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: 3600), 1, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: 99_999), 1, accuracy: 1e-9)
        XCTAssertEqual(s.fraction(forAge: nil), 1)
        var last = -1.0
        for a in stride(from: 0.0, through: 3600, by: 30) {
            let f = s.fraction(forAge: a)
            XCTAssertGreaterThan(f, last)
            last = f
        }
        // Log scale: the first minute gets far more room than the last one.
        XCTAssertGreaterThan(s.fraction(forAge: 60) - s.fraction(forAge: 0),
                             (s.fraction(forAge: 3600) - s.fraction(forAge: 3540)) * 5)
    }

    func testRingsAreOrderedSpacedAndEndAtRim() {
        for maxAge in RadarScale.ladder {
            let s = RadarScale(maxAge: maxAge)
            let rings = s.rings
            XCTAssertEqual(rings.last, maxAge)
            XCTAssertGreaterThanOrEqual(rings.count, 2, "\(maxAge)")
            let fr = rings.map { s.fraction(forAge: $0) }
            for (a, b) in zip(fr, fr.dropFirst()) { XCTAssertGreaterThan(b - a, 0.14 - 1e-9) }
        }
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

    func testFreshWorkSpreadsOffTheHub() {
        // A busy fleet's working droids are seconds to minutes old; they must not pile on the hub.
        let s = RadarScale(maxAge: 24 * 3600)
        XCTAssertGreaterThan(s.fraction(forAge: 60) - s.fraction(forAge: 0), 0.12)
        XCTAssertGreaterThan(s.fraction(forAge: 5 * 60) - s.fraction(forAge: 60), 0.08)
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

    func testLabelsNeverOverlapEachOtherRimLabelsOrBlips() {
        var rng = SystemRandomNumberGenerator()
        let bounds = CGRect(x: 0, y: 0, width: 296, height: 330)
        let c = CGPoint(x: 148, y: 165)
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
            let placed = RadarLayout.placeLabels(Array(reqs), reserved: reserved, obstacles: blips, bounds: bounds)
            for (i, a) in placed.enumerated() {
                XCTAssertTrue(bounds.contains(a.rect))
                for r in reserved { XCTAssertFalse(a.rect.intersects(r)) }
                for b in placed[(i + 1)...] { XCTAssertFalse(a.rect.intersects(b.rect)) }
                for p in blips { XCTAssertFalse(a.rect.contains(p)) }
                // Each label stays beside its own blip.
                let anchor = reqs.first { $0.id == a.id }!.anchor
                XCTAssertLessThanOrEqual(abs(a.rect.midY - anchor.y), 3 * 18 + 1)
                XCTAssertLessThanOrEqual(min(abs(a.rect.minX - anchor.x), abs(a.rect.maxX - anchor.x)), 8)
                XCTAssertEqual(a.leader, abs(a.rect.midY - anchor.y) > 24)
            }
        }
    }

    func testForcedLabelIsAlwaysPlacedAndOthersDrop() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let blocked = [CGRect(x: 0, y: 0, width: 100, height: 100)]
        let a = RadarLabelRequest(id: "a", anchor: CGPoint(x: 50, y: 50), size: CGSize(width: 20, height: 10), outwardRight: true)
        let b = RadarLabelRequest(id: "b", anchor: CGPoint(x: 50, y: 50), size: CGSize(width: 20, height: 10), outwardRight: true, forced: true)
        XCTAssertEqual(RadarLayout.placeLabels([a, b], reserved: blocked, obstacles: [], bounds: bounds).map(\.id), ["b"])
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

    func testShortTitleDropsOnlyASharedPrefix() {
        let peers = ["Mac views: Radar, RTS", "Mac views: Subway", "Mac: minimal restyle", "PR reviewer 2"]
        XCTAssertEqual(RadarLayout.shortTitle("Mac views: Radar, RTS", peers: peers), "Radar, RTS")
        XCTAssertEqual(RadarLayout.shortTitle("Mac: minimal restyle", peers: peers), "Mac: minimal restyle")
        XCTAssertEqual(RadarLayout.shortTitle("PR reviewer 2", peers: peers), "PR reviewer 2")
        XCTAssertEqual(RadarLayout.shortTitle("Fix: ", peers: ["Fix: ", "Fix: a"]), "Fix: ")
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
