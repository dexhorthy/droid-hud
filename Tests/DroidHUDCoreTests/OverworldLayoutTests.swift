import XCTest
@testable import DroidHUDCore

final class OverworldLayoutTests: XCTestCase {
    typealias L = OverworldLayout
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func d(_ id: String, _ s: ModeStatus, ws: String? = "alpha", ago: TimeInterval? = 3_600, last: TimeInterval? = nil,
           title: String? = nil) -> ModeDroid {
        ModeDroid(id: id, title: title ?? "T\(id)", status: s, workstream: ws, startedAt: ago.map { now.addingTimeInterval(-$0) },
                  lastActivity: last.map { now.addingTimeInterval(-$0) })
    }

    func testRegionsGroupByWorkstreamWithUnassignedAndNeedsYouFirst() {
        let regions = L.regions([d("a", .working), d("b", .working, ws: nil), d("c", .waiting, ws: "beta"), d("e", .idle, ws: "  "),
                                 d("f", .working), d("g", .error, ws: "gamma")])
        XCTAssertEqual(regions.map(\.name), ["beta", "gamma", "alpha", "Unassigned"])
        XCTAssertEqual(regions.last?.droids.map(\.id), ["b", "e"], "no or blank workstream is Unassigned")
        XCTAssertTrue(regions.last!.isUnassigned)
        XCTAssertTrue(L.regions([]).isEmpty)
        XCTAssertEqual(L.regions([d("x", .idle, ws: nil), d("y", .idle, ws: "zeta")]).map(\.name), ["zeta", "Unassigned"])
    }

    func testDistanceIsTimeOnTheJobOnALogRoad() {
        XCTAssertEqual(L.fraction(seconds: 0), 0)
        XCTAssertEqual(L.fraction(seconds: L.roadStart), 0)
        XCTAssertEqual(L.fraction(seconds: L.roadEnd), 1, accuracy: 1e-9)
        XCTAssertEqual(L.fraction(seconds: 10 * L.roadEnd), 1, accuracy: 1e-9)
        XCTAssertLessThan(L.fraction(seconds: 600), L.fraction(seconds: 3_600))
        // Working and waiting droids are still going: distance runs to now.
        XCTAssertEqual(L.distance(d("w", .working, ago: 3_600, last: 3_000), now: now)!, L.fraction(seconds: 3_600), accuracy: 1e-9)
        XCTAssertEqual(L.distance(d("q", .waiting, ago: 600), now: now)!, L.fraction(seconds: 600), accuracy: 1e-9)
        // An error is a ruin where the droid last did something.
        XCTAssertEqual(L.distance(d("e", .error, ago: 7_200, last: 3_600), now: now)!, L.fraction(seconds: 3_600), accuracy: 1e-9)
        XCTAssertNil(L.distance(d("i", .idle), now: now), "idle droids are at the inn, not on the road")
        XCTAssertNil(L.distance(d("x", .done), now: now), "finished droids are at the keep, not on the road")
        XCTAssertEqual(L.distance(d("n", .working, ago: nil), now: now), 0, "no start time: at the start of the road")
    }

    func testOnlyWalkersTakeTheRoadAndLandmarksCountTheRest() {
        let ds = [d("w", .working), d("q", .waiting), d("e", .error, ago: 7_200, last: 600), d("i1", .idle), d("i2", .idle), d("x", .done)]
        let road = L.road(L.regions(ds)[0], now: now, roadLength: 200, minGap: 9)
        XCTAssertEqual(Set(road.figures.map(\.id)), ["w", "q"])
        XCTAssertEqual(road.ruins.map(\.id), ["e"])
        XCTAssertEqual(road.idle, 2)
        XCTAssertEqual(road.done, 1)
        XCTAssertEqual(road.figures.first { $0.id == "q" }?.lane, 0, "needs-you stands on the road itself")
        let calm = L.road(L.regions([d("i", .idle)])[0], now: now, roadLength: 200, minGap: 9)
        XCTAssertTrue(calm.figures.isEmpty && calm.ruins.isEmpty && calm.parties.isEmpty)
        XCTAssertEqual(calm.done, 0, "no keep when nothing finished")
        XCTAssertEqual(calm.lanesUsed, 0)
    }

    func testMoreThanThreeAtOneSpotBecomeAParty() {
        let same = (0..<5).map { d("r\($0)", .working, ago: 7_200) } + [d("far", .working, ago: 60)]
        let road = L.road(L.regions(same)[0], now: now, roadLength: 200, minGap: 9)
        XCTAssertEqual(road.figures.map(\.id), ["far"])
        XCTAssertEqual(road.parties.map(\.count), [5])
        XCTAssertFalse(road.parties[0].needsYou)
        let withQ = L.road(L.regions(same + [d("q", .waiting, ago: 7_200)])[0], now: now, roadLength: 200, minGap: 9)
        XCTAssertEqual(withQ.parties.map(\.count), [6])
        XCTAssertTrue(withQ.parties[0].needsYou, "a party with someone waiting is orange")
        let three = L.road(L.regions((0..<3).map { d("t\($0)", .working, ago: 7_200) })[0], now: now, roadLength: 200, minGap: 9)
        XCTAssertTrue(three.parties.isEmpty)
        XCTAssertEqual(three.figures.map(\.lane).sorted(), [0, 1, 2])
        XCTAssertEqual(three.lanesUsed, 3)
        let spread = L.road(L.regions([d("a", .working, ago: 120), d("b", .working, ago: 50_000)])[0], now: now, roadLength: 200, minGap: 9)
        XCTAssertEqual(spread.figures.map(\.lane), [0, 0])
        let short = L.road(L.regions((0..<2).map { d("s\($0)", .working, ago: 7_200) })[0], now: now, roadLength: 200, minGap: 9, stack: 1)
        XCTAssertEqual(short.parties.map(\.count), [2], "a band with room for one lane makes a party of two")
        XCTAssertEqual(short.lanesUsed, 1)
        // A walker just past a party (inside its glyph and count) joins it rather than standing under the count.
        let near = (0..<4).map { d("p\($0)", .working, ago: 7_200) } + [d("n", .working, ago: 8_400)]
        let joined = L.road(L.regions(near)[0], now: now, roadLength: 200, minGap: 9)
        XCTAssertEqual(joined.parties.map(\.count), [5])
        XCTAssertTrue(joined.figures.isEmpty)
    }

    func testKeepGrowsAStepPerFiveFinished() {
        XCTAssertEqual([0, 1, 5, 6, 10, 11, 50].map(L.keepSteps(done:)), [0, 1, 1, 2, 2, 3, 3])
    }

    func testBandsFitMinimumAndShareSpareByCountUpToTheirCap() {
        let regions = L.regions((0..<6).map { d("a\($0)", .working) } + [d("b", .working, ws: "beta")])
        let h = L.bands(regions, height: 200, minBand: 40, caps: [100, 100], gap: 0)
        XCTAssertEqual(h.count, 2)
        XCTAssertEqual(h[0], 100, accuracy: 0.01)
        XCTAssertEqual(h[1], 100, accuracy: 0.01, "spare a capped band could not take goes to the others")
        let tight = L.bands(regions, height: 150, minBand: 40, caps: [200, 200], gap: 0)
        XCTAssertGreaterThan(tight[0], tight[1], "bigger region, taller band")
        XCTAssertEqual(tight.reduce(0, +), 150, accuracy: 0.5)
        XCTAssertEqual(L.bands(regions, height: 200, minBand: 40, caps: [40, 40], gap: 0), [40, 40], "leftover stays empty")
        XCTAssertEqual(L.bands(regions, height: 60, minBand: 40, caps: [], gap: 4).count, 1, "only what fits is shown")
        XCTAssertTrue(L.bands(regions, height: 30, minBand: 40, caps: [], gap: 4).isEmpty)
        XCTAssertTrue(L.bands([], height: 300, minBand: 40, caps: [], gap: 4).isEmpty)
        XCTAssertEqual(L.bands(regions, height: 100, minBand: 40, mins: [60], caps: [], gap: 0), [60, 40], "a band's own minimum")
        XCTAssertEqual(L.bands(regions, height: 90, minBand: 40, mins: [60], caps: [], gap: 0), [60], "only what fits")
    }

    func testFocusPrefersNeedsYouThenErrorThenLatestActivity() {
        func focus(_ ds: [ModeDroid]) -> String? { L.focus(L.regions(ds)[0])?.id }
        XCTAssertEqual(focus([d("a", .working, last: 5), d("b", .waiting, last: 900), d("c", .error)]), "b")
        XCTAssertEqual(focus([d("a", .working, last: 5), d("c", .error)]), "c")
        XCTAssertEqual(focus([d("a", .working, last: 500), d("b", .working, last: 5), d("i", .idle, last: 1)]), "b")
        XCTAssertEqual(focus([d("i", .idle, last: 50), d("x", .done, last: 10)]), "x")
    }

    func testHitTest() {
        XCTAssertEqual(L.hitTest([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)], at: CGPoint(x: 8, y: 1), radius: 7), 1)
        XCTAssertNil(L.hitTest([CGPoint(x: 0, y: 0)], at: CGPoint(x: 30, y: 0), radius: 7))
    }
}
