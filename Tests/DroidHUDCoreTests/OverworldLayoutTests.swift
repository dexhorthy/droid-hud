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
        // Idle droids stopped at their last activity.
        XCTAssertEqual(L.distance(d("i", .idle, ago: 7_200, last: 3_600), now: now)!, L.fraction(seconds: 3_600), accuracy: 1e-9)
        XCTAssertNil(L.distance(d("x", .done), now: now), "finished droids are at the keep, not on the road")
        XCTAssertEqual(L.distance(d("n", .working, ago: nil), now: now), 0, "no start time: at the start of the road")
    }

    func testFiguresTakeLanesThenCrowdAndNeedsYouIsAlwaysDrawn() {
        let same = (0..<6).map { d("r\($0)", .working, ago: 7_200) } + [d("w", .waiting, ago: 7_200), d("far", .working, ago: 60)]
        let road = L.road(L.regions(same)[0], now: now, roadLength: 200, lanes: 3, minGap: 9)
        XCTAssertEqual(road.figures.count, 4, "three lanes at one spot plus the droid far away")
        XCTAssertEqual(road.figures.first?.id, "w")
        XCTAssertEqual(road.figures.first?.lane, 0, "needs-you stands on the road")
        XCTAssertEqual(road.crowds.map(\.count), [4])
        XCTAssertEqual(road.figures.count + road.crowds.reduce(0) { $0 + $1.count }, same.count)
        XCTAssertEqual(road.lanesUsed, 3)
        let spread = L.road(L.regions([d("a", .working, ago: 120), d("b", .working, ago: 50_000)])[0], now: now, roadLength: 200, lanes: 3, minGap: 9)
        XCTAssertEqual(spread.figures.map(\.lane), [0, 0])
        XCTAssertTrue(spread.crowds.isEmpty)
        XCTAssertEqual(L.road(L.regions([d("x", .done)])[0], now: now, roadLength: 200, lanes: 3, minGap: 9).lanesUsed, 0)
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
    }

    func testFocusPrefersNeedsYouThenErrorThenLatestActivity() {
        func focus(_ ds: [ModeDroid]) -> String? { L.focus(L.regions(ds)[0])?.id }
        XCTAssertEqual(focus([d("a", .working, last: 5), d("b", .waiting, last: 900), d("c", .error)]), "b")
        XCTAssertEqual(focus([d("a", .working, last: 5), d("c", .error)]), "c")
        XCTAssertEqual(focus([d("a", .working, last: 500), d("b", .working, last: 5), d("i", .idle, last: 1)]), "b")
        XCTAssertEqual(focus([d("i", .idle, last: 50), d("x", .done, last: 10)]), "x")
    }

    func testShortTitleDropsOnlyASharedPrefix() {
        let peers = ["Mac views: Radar, RTS", "Mac views: Subway", "Fix login"]
        XCTAssertEqual(L.shortTitle("Mac views: Radar, RTS", among: peers), "Radar, RTS")
        XCTAssertEqual(L.shortTitle("Fix login", among: peers), "Fix login")
        XCTAssertEqual(L.shortTitle("Solo: thing", among: ["Solo: thing", "Other"]), "Solo: thing", "a prefix nobody else shares stays")
        XCTAssertEqual(L.shortTitle("Mac views: ", among: peers + ["Mac views: "]), "Mac views: ", "never strips to nothing")
    }

    func testHitTest() {
        XCTAssertEqual(L.hitTest([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)], at: CGPoint(x: 8, y: 1), radius: 7), 1)
        XCTAssertNil(L.hitTest([CGPoint(x: 0, y: 0)], at: CGPoint(x: 30, y: 0), radius: 7))
    }
}
