import XCTest
@testable import DroidHUDCore

final class BlocksLayoutTests: XCTestCase {
    private func droid(_ id: String, _ s: ModeStatus, tokens: Int? = nil, started: Double = 0, progress: Double? = nil) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, startedAt: Date(timeIntervalSince1970: started), progress: progress, tokens: tokens)
    }

    private func allPieces(_ w: BlocksLayout.Well) -> [BlocksLayout.Piece] {
        w.stack + w.danger + (w.falling.map { [$0] } ?? [])
    }

    func testCellsByTokens() {
        XCTAssertEqual(BlocksLayout.cells(nil), 1)
        XCTAssertEqual(BlocksLayout.cells(10_000), 1)
        XCTAssertEqual(BlocksLayout.cells(100_000), 2)
        XCTAssertEqual(BlocksLayout.cells(200_000), 3)
        XCTAssertEqual(BlocksLayout.cells(900_000), 4)
    }

    func testEmpty() {
        let w = BlocksLayout.build([], cols: 10, rows: 20)
        XCTAssertTrue(allPieces(w).isEmpty)
        XCTAssertNil(w.ghost)
        XCTAssertEqual(w.overflow, 0)
        XCTAssertEqual(w.lines, 0)
    }

    func testSingleWorkingDroidFallsAboveItsGhost() {
        let w = BlocksLayout.build([droid("a", .working, progress: 0.5)], cols: 10, rows: 20)
        XCTAssertTrue(w.stack.isEmpty)
        let f = try! XCTUnwrap(w.falling), g = try! XCTUnwrap(w.ghost)
        XCTAssertEqual(g.y, 0)
        XCTAssertEqual(f.x, g.x)
        XCTAssertGreaterThan(f.y, g.y)
        let done = BlocksLayout.build([droid("a", .working, progress: 1)], cols: 10, rows: 20)
        XCTAssertEqual(done.falling?.y, 0, "a finished-progress piece has landed")
    }

    func testStatusesGoToTheirZones() {
        let ds = [droid("w", .waiting), droid("d", .done), droid("i", .idle), droid("e", .error, started: 1),
                  droid("k", .working, started: 0), droid("n", .working, started: 5)]
        let w = BlocksLayout.build(ds, cols: 10, rows: 20)
        XCTAssertEqual(w.danger.map(\.droid), [0])
        XCTAssertEqual(w.danger.first?.y, 19)
        XCTAssertEqual(w.dangerRows, 1)
        XCTAssertEqual(w.lines, 1)
        XCTAssertEqual(w.next, [2])
        XCTAssertEqual(w.falling?.droid, 5, "newest working droid is the falling piece")
        XCTAssertEqual(Set(w.stack.map(\.droid)), [3, 4])
    }

    func testOldestLandsFirst() {
        let ds = [droid("new", .working, started: 9), droid("old", .error, started: 1), droid("mid", .working, started: 5)]
        let w = BlocksLayout.build(ds, cols: 10, rows: 20)
        XCTAssertEqual(w.stack.map(\.droid), [1, 2])
    }

    func testSixtyDroidsStayInBoundsWithoutOverlap() {
        for (cols, rows) in [(10, 18), (8, 12), (3, 43), (8, 25), (10, 20)] {
            let w = BlocksLayout.build(ModeDroid.demo(count: 60), cols: cols, rows: rows)
            var seen = Set<Int>()
            for p in allPieces(w) {
                XCTAssertGreaterThanOrEqual(p.x, 0); XCTAssertGreaterThanOrEqual(p.y, 0)
                XCTAssertLessThanOrEqual(p.x + p.w, cols); XCTAssertLessThanOrEqual(p.y + p.h, rows)
                for x in p.x..<(p.x + p.w) {
                    for y in p.y..<(p.y + p.h) { XCTAssertTrue(seen.insert(y * cols + x).inserted, "overlap at \(x),\(y) in \(cols)x\(rows)") }
                }
            }
            let shown = allPieces(w).count + w.next.count + w.lines
            XCTAssertEqual(shown + w.overflow, 60, "every droid is shown or counted in \(cols)x\(rows)")
            XCTAssertLessThanOrEqual(w.dangerRows, max(1, rows / 3))
        }
    }

    func testDeterministic() {
        let ds = ModeDroid.demo(count: 30)
        XCTAssertEqual(BlocksLayout.build(ds, cols: 10, rows: 20), BlocksLayout.build(ds, cols: 10, rows: 20))
    }

    func testAdaptiveFitGrowsWithDroids() {
        let few = BlocksLayout.fit(for: ModeDroid.demo(count: 12), width: 266, height: 488, cols: 6...12, maxCell: 40)
        let many = BlocksLayout.fit(for: ModeDroid.demo(count: 60), width: 266, height: 488, cols: 6...12, maxCell: 40)
        XCTAssertLessThan(few.cols, many.cols)
        XCTAssertGreaterThan(few.cell, many.cell)
        XCTAssertEqual(many.cols, 12)
        let none = BlocksLayout.fit(for: [], width: 266, height: 488, cols: 6...12, maxCell: 40)
        XCTAssertEqual(none.cols, 6)
        XCTAssertLessThanOrEqual(none.cell, 40)
    }

    func testFit() {
        let f = BlocksLayout.fit(width: 266, height: 488, cols: 10, minRows: 18)
        XCTAssertEqual(f.cols, 10)
        XCTAssertEqual(f.cell, 26)
        XCTAssertEqual(f.rows, 18)
        XCTAssertEqual(BlocksLayout.fit(width: 0, height: 100, cols: 10, minRows: 4).rows, 0)
    }

    func testInitialsAndScore() {
        XCTAssertEqual(BlocksLayout.initials("Fix flaky login"), "FF")
        XCTAssertEqual(BlocksLayout.initials("Refactor"), "RE")
        XCTAssertEqual(BlocksLayout.initials("!!"), "??")
        XCTAssertEqual(BlocksLayout.score([droid("a", .working, tokens: 1_250_000)]), "1.2M")
        XCTAssertEqual(BlocksLayout.score([droid("a", .working, tokens: 840_500)]), "840K")
        XCTAssertEqual(BlocksLayout.score([]), "0")
    }
}
