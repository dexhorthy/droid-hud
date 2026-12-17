import XCTest
@testable import DroidHUDCore

final class MazeLayoutTests: XCTestCase {
    private func droid(_ id: String, _ s: ModeStatus, ws: String? = nil, progress: Double? = nil) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, workstream: ws, progress: progress)
    }

    func testEmpty() {
        let m = MazeLayout.build([], cols: 30, rows: 30, maxSections: 4)
        XCTAssertTrue(m.sections.isEmpty)
        XCTAssertEqual(m.overflow, 0)
        XCTAssertEqual(m.eaten, 0)
    }

    func testGroupsAlphabeticalNoWorkstreamLastDoneLeftOut() {
        let ds = [droid("a", .working), droid("b", .working, ws: "web"), droid("c", .done, ws: "api"),
                  droid("d", .waiting, ws: "billing")]
        let g = MazeLayout.groups(ds, maxGroups: 5)
        XCTAssertEqual(g.map(\.title), ["billing", "web", MazeLayout.noWorkstream])
        XCTAssertEqual(g.map(\.members), [[3], [1], [0]])
    }

    func testGroupsFoldIntoOther() {
        let ds = (0..<6).map { droid("d\($0)", .working, ws: "ws\($0 % 3)") } + [droid("x", .working, ws: "solo")]
        let g = MazeLayout.groups(ds, maxGroups: 2)
        XCTAssertEqual(g.count, 2)
        XCTAssertEqual(g.last?.title, "Other")
        XCTAssertEqual(g.reduce(0) { $0 + $1.members.count }, 7)
    }

    func testStatusesPlaced() {
        let ds = [droid("w", .waiting, ws: "a"), droid("k", .working, ws: "a"), droid("e", .error, ws: "a"),
                  droid("i", .idle, ws: "a"), droid("d", .done, ws: "a")]
        let m = MazeLayout.build(ds, cols: 20, rows: 12, maxSections: 3)
        XCTAssertEqual(m.sections.count, 1)
        let s = m.sections[0]
        XCTAssertEqual(s.pellets.map(\.droid), [0])
        XCTAssertEqual(Set(s.dots.map(\.droid)), [1, 2, 3])
        XCTAssertEqual(m.eaten, 1)
        XCTAssertEqual(MazeLayout.lives(ds), 2)
    }

    func testDotsMoveForwardWithProgress() {
        let at0 = MazeLayout.build([droid("k", .working, progress: 0)], cols: 20, rows: 12, maxSections: 1)
        let at5 = MazeLayout.build([droid("k", .working, progress: 0.5)], cols: 20, rows: 12, maxSections: 1)
        XCTAssertNotEqual(at0.sections[0].dots[0].tile, at5.sections[0].dots[0].tile)
    }

    func testTrailAndFood() {
        let at9 = MazeLayout.build([droid("k", .working, progress: 0.9), droid("w", .waiting)], cols: 20, rows: 12, maxSections: 1)
        let s = at9.sections[0]
        XCTAssertFalse(s.trail.isEmpty, "a dot well along has eaten its path")
        let ring = Set(MazeLayout.ring(top: s.top, bottom: s.bottom, cols: 20))
        XCTAssertTrue(s.trail.allSatisfy(ring.contains))
        let food = Set(MazeLayout.food(s, cols: 20))
        XCTAssertFalse(food.contains(s.dots[0].tile))
        XCTAssertFalse(food.contains(s.pellets[0].tile))
        XCTAssertTrue(food.isDisjoint(with: s.trail))
        let walls = at9.walls.flatMap { w in (w.col..<(w.col + w.w)).flatMap { c in (w.row..<(w.row + w.h)).map { MazeLayout.Tile(c, $0) } } }
        XCTAssertTrue(food.isDisjoint(with: walls), "no food inside walls")
        let fresh = MazeLayout.build([droid("k", .working, progress: 0)], cols: 20, rows: 12, maxSections: 1)
        XCTAssertTrue(fresh.sections[0].trail.isEmpty)
    }

    func testRingIsClosedLoop() {

        let r = MazeLayout.ring(top: 2, bottom: 6, cols: 10)
        XCTAssertEqual(r.count, 2 * 10 + 2 * 3)
        XCTAssertEqual(Set(r).count, r.count)
        for (a, b) in zip(r, r.dropFirst() + [r[0]]) {
            XCTAssertEqual(abs(a.col - b.col) + abs(a.row - b.row), 1, "\(a) -> \(b) not adjacent")
        }
    }

    func testSixtyDroidsNoCollisionsInBoundsOnCorridors() {
        for (cols, rows, n) in [(32, 37, 4), (24, 28, 4), (22, 20, 2), (88, 5, 1), (21, 57, 4), (44, 31, 4)] {
            let ds = ModeDroid.demo(count: 60)
            let m = MazeLayout.build(ds, cols: cols, rows: rows, maxSections: n)
            var wallTiles = Set<MazeLayout.Tile>()
            for w in m.walls {
                XCTAssertGreaterThanOrEqual(w.col, 0); XCTAssertLessThanOrEqual(w.col + w.w, cols)
                XCTAssertGreaterThanOrEqual(w.row, 0); XCTAssertLessThanOrEqual(w.row + w.h, rows)
                for c in w.col..<(w.col + w.w) { for r in w.row..<(w.row + w.h) { wallTiles.insert(.init(c, r)) } }
            }
            var seen = Set<MazeLayout.Tile>()
            for s in m.sections {
                XCTAssertLessThan(s.bottom, rows)
                for d in s.dots + s.pellets {
                    XCTAssertTrue(seen.insert(d.tile).inserted, "two droids on \(d.tile) in \(cols)x\(rows)")
                    XCTAssertFalse(wallTiles.contains(d.tile), "droid inside a wall at \(d.tile)")
                }
            }
            let placed = m.sections.reduce(0) { $0 + $1.dots.count + $1.pellets.count }
            XCTAssertEqual(placed + m.overflow + m.eaten, 60, "every droid shown or counted in \(cols)x\(rows)")
        }
    }

    func testTooSmallCountsEverything() {
        let m = MazeLayout.build(ModeDroid.demo(count: 12), cols: 3, rows: 2, maxSections: 4)
        XCTAssertTrue(m.sections.isEmpty)
        XCTAssertEqual(m.overflow + m.eaten, 12)
    }

    func testDeterministic() {
        let ds = ModeDroid.demo(count: 30)
        XCTAssertEqual(MazeLayout.build(ds, cols: 30, rows: 30, maxSections: 4), MazeLayout.build(ds, cols: 30, rows: 30, maxSections: 4))
    }
}
