import XCTest
@testable import DroidHUDCore

final class OverworldLayoutTests: XCTestCase {
    typealias L = OverworldLayout
    let map = CGRect(x: 16, y: 14, width: 200, height: 120)

    func d(_ id: String, _ s: ModeStatus, ws: String? = "alpha") -> ModeDroid {
        ModeDroid(id: id, title: "T\(id)", status: s, workstream: ws)
    }

    func testTownsGroupByWorkstreamWithWildsAndNeedsYouFirst() {
        let towns = L.towns([d("a", .working), d("b", .working, ws: nil), d("c", .waiting, ws: "beta"), d("e", .idle, ws: "  "),
                             d("f", .working), d("g", .error, ws: "gamma")])
        XCTAssertEqual(towns.map(\.name), ["beta", "gamma", "alpha", "Wilds"])
        XCTAssertEqual(towns.last?.droids.map(\.id), ["b", "e"], "no or blank workstream lives in the Wilds")
        XCTAssertTrue(towns.last!.isWilds)
        XCTAssertTrue(L.towns([]).isEmpty)
        XCTAssertEqual(L.towns([d("x", .idle, ws: nil), d("y", .idle, ws: "zeta")]).map(\.name), ["zeta", "Wilds"], "Wilds sorts after a tie")
    }

    func testGridFitsCellsAndDropsTownsThatDoNotFit() {
        let size = CGSize(width: 800, height: 560)
        let g = L.grid(count: 6, in: size)
        XCTAssertEqual(g.shown, 6); XCTAssertEqual(g.cells.count, 6)
        for c in g.cells {
            XCTAssertGreaterThanOrEqual(c.width, 130); XCTAssertGreaterThanOrEqual(c.height, 104)
            XCTAssertLessThanOrEqual(c.maxX, size.width + 0.5); XCTAssertLessThanOrEqual(c.maxY, size.height + 0.5)
        }
        for (i, a) in g.cells.enumerated() { for b in g.cells[(i + 1)...] { XCTAssertFalse(a.insetBy(dx: 1, dy: 1).intersects(b)) } }
        let small = L.grid(count: 40, in: CGSize(width: 270, height: 400))
        XCTAssertLessThan(small.shown, 40); XCTAssertGreaterThan(small.shown, 0)
        XCTAssertEqual(L.grid(count: 3, in: CGSize(width: 60, height: 40)).shown, 1, "too small: one town fills it")
        XCTAssertEqual(L.grid(count: 0, in: size).shown, 0)
    }

    func testDroidsStandAtTheirLandmark() {
        let town = L.towns([d("w", .waiting), d("i", .idle), d("e", .error), d("x", .done), d("r", .working)])[0]
        let p = L.place(town, in: map, t: 0, reduceMotion: true)
        func at(_ id: String) -> CGPoint { p.sprites.first { $0.id == id }!.position }
        func near(_ id: String, _ l: L.Landmark, _ r: CGFloat) {
            let a = at(id), b = L.point(l, in: map)
            XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), r, "\(id) near \(l)")
        }
        XCTAssertEqual(p.sprites.count, 5)
        near("w", .sign, 20); near("i", .inn, 25); near("e", .ruin, 10); near("x", .gate, 25)
        let r = at("r")
        XCTAssertTrue(L.houses.contains { let h = L.point($0, in: map); return hypot(r.x - h.x, r.y - h.y) < 30 }, "working droid at a house")
        XCTAssertTrue(p.overflow.isEmpty)
    }

    func testQueuesDoNotOverlapAndOverflowIsCounted() {
        let many = (0..<40).map { d("i\($0)", .idle) } + (0..<30).map { d("x\($0)", .done) } + (0..<5).map { d("w\($0)", .waiting) }
        let p = L.place(L.towns(many)[0], in: map, t: 0, reduceMotion: true, spacing: 9)
        let shownIdle = p.sprites.filter { $0.status == .idle }.count
        XCTAssertEqual(shownIdle + (p.overflow[.inn] ?? 0), 40)
        XCTAssertEqual(p.sprites.filter { $0.status == .done }.count + (p.overflow[.gate] ?? 0), 30)
        XCTAssertNotNil(p.overflowLabel[.inn]); XCTAssertNotNil(p.overflowLabel[.gate])
        let still = p.sprites.filter { $0.status != .working }.map(\.position)
        for (i, a) in still.enumerated() { for b in still[(i + 1)...] { XCTAssertGreaterThan(hypot(a.x - b.x, a.y - b.y), 8.9) } }
    }

    func testWalkersStepAtMostOncePerPeriodAndStandStillWithReduceMotion() {
        let town = L.towns([d("r1", .working), d("r2", .working)])[0]
        func pos(_ t: Double, rm: Bool = false) -> [CGPoint] { L.place(town, in: map, t: t, reduceMotion: rm).sprites.map(\.position) }
        XCTAssertGreaterThanOrEqual(L.stepPeriod, 2.8)
        XCTAssertEqual(pos(0, rm: true), pos(123.4, rm: true))
        // Sample finely over several periods: each walker changes house at most once per period.
        for i in 0..<2 {
            var moves = 0, last = pos(0)[i], moving = false
            for k in 1...(Int(L.stepPeriod * 4 * 20)) {
                let p = pos(Double(k) / 20)[i]
                let m = hypot(p.x - last.x, p.y - last.y) > 0.01
                if m && !moving { moves += 1 }
                moving = m; last = p
            }
            XCTAssertLessThanOrEqual(moves, 5, "walker \(i) started \(moves) walks in 4 periods")
            XCTAssertGreaterThanOrEqual(moves, 3)
        }
    }

    func testCrowdedTownShowsSixWalkersAndABadge() {
        let town = L.towns((0..<13).map { d("r\($0)", .working) } + [d("w", .waiting)])[0]
        let p = L.place(town, in: map, t: 5, reduceMotion: false)
        XCTAssertEqual(p.sprites.filter { $0.status == .working }.count, L.maxWalkers)
        XCTAssertEqual(p.overflow[.square], 13 - L.maxWalkers)
        XCTAssertEqual(p.overflowLabel[.square], L.point(.square, in: map))
        let few = L.place(L.towns((0..<6).map { d("r\($0)", .working) })[0], in: map, t: 0, reduceMotion: true)
        XCTAssertNil(few.overflow[.square])
    }

    func testHitTestAndSummary() {
        XCTAssertEqual(L.hitTest([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)], at: CGPoint(x: 8, y: 1), radius: 7), 1)
        XCTAssertNil(L.hitTest([CGPoint(x: 0, y: 0)], at: CGPoint(x: 30, y: 0), radius: 7))
        let t = L.towns([d("a", .waiting), d("b", .error), d("c", .working)])[0]
        XCTAssertEqual(L.summary(t), "3 · 1 ? · 1 ✕")
    }
}
