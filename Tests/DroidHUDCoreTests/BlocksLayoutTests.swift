import XCTest
@testable import DroidHUDCore

final class BlocksLayoutTests: XCTestCase {
    private func droid(_ id: String, _ s: ModeStatus, title: String? = nil, tokens: Int? = nil, started: Double = 0) -> ModeDroid {
        ModeDroid(id: id, title: title ?? id, status: s, startedAt: Date(timeIntervalSince1970: started), tokens: tokens)
    }

    private func allPieces(_ w: BlocksLayout.Well) -> [BlocksLayout.Piece] { w.stack + w.danger }

    func testTokenRankPicksPieceSize() {
        let ds = [40_000, 10_000, 30_000, 20_000].enumerated().map { droid("d\($0)", .working, tokens: $1) }
        let k = BlocksLayout.kinds(ds)
        XCTAssertEqual(k.map(\.cellCount), [4, 2, 4, 3])
        XCTAssertTrue([.i, .j, .l].contains(k[0]), "heaviest gets a long piece")
        XCTAssertTrue([.o, .t, .s, .z].contains(k[2]))
    }

    func testRunTimeRanksDroidsWithoutTokens() {
        let ds = [droid("new", .working, started: 400), droid("old", .working, started: 100),
                  droid("mid", .working, started: 200), droid("mid2", .working, started: 300)]
        let k = BlocksLayout.kinds(ds)
        XCTAssertEqual(k[0], .d2, "newest is a domino")
        XCTAssertTrue([.i, .j, .l].contains(k[1]), "oldest is a long piece")
    }

    func testLightFleetStillShowsEverySize() {
        let ds = (0..<12).map { droid("d\($0)", .working, tokens: 5_000 + $0 * 1_000) }
        XCTAssertEqual(Set(BlocksLayout.kinds(ds).map(\.cellCount)), [2, 3, 4])
        XCTAssertTrue(BlocksLayout.kinds(ds).contains { [.i, .j, .l].contains($0) })
    }

    func testLoneOrTiedDroidsSitInTheMiddleAndDoneDroidsDontRank() {
        XCTAssertTrue([.o, .t, .s, .z].contains(BlocksLayout.kinds([droid("a", .working)])[0]))
        let tied = BlocksLayout.kinds([droid("a", .working, tokens: 9), droid("b", .working, tokens: 9)])
        XCTAssertEqual(tied.map(\.cellCount), [4, 4])
        let k = BlocksLayout.kinds([droid("a", .working, tokens: 9), droid("b", .done, tokens: 9_000_000)])
        XCTAssertTrue([.o, .t, .s, .z].contains(k[0]))
    }

    func testTetrominoShapes() {
        let tetros: [BlocksLayout.Kind] = [.i, .o, .t, .s, .z, .j, .l]
        XCTAssertTrue(tetros.allSatisfy { $0.cellCount == 4 })
        XCTAssertEqual(BlocksLayout.Kind.o.rotations.count, 1)
        XCTAssertEqual(BlocksLayout.Kind.i.rotations.count, 2)
        XCTAssertEqual(BlocksLayout.Kind.s.rotations.count, 2)
        XCTAssertEqual(BlocksLayout.Kind.t.rotations.count, 4)
        XCTAssertEqual(BlocksLayout.Kind.l.rotations.count, 4)
        XCTAssertEqual(Set(tetros.map { Set($0.rotations[0]) }).count, 7, "seven different shapes")
    }

    func testEmpty() {
        let w = BlocksLayout.build([], cols: 10, rows: 20)
        XCTAssertTrue(allPieces(w).isEmpty)
        XCTAssertEqual(w.overflow, 0)
        XCTAssertEqual(w.lines, 0)
        XCTAssertEqual(w.dangerRows, 0)
    }

    func testSingleWorkingDroidRestsOnFloorAndCanFall() {
        let w = BlocksLayout.build([droid("a", .working, tokens: 900_000)], cols: 10, rows: 20)
        XCTAssertEqual(w.stack.count, 1)
        XCTAssertEqual(w.stack[0].minY, 0)
        XCTAssertEqual(w.surface, [0])
        XCTAssertGreaterThan(BlocksLayout.fallDistance(w.stack[0], in: w), 10)
    }

    func testStatusesGoToTheirZones() {
        let ds = [droid("w", .waiting), droid("d", .done), droid("i", .idle), droid("e", .error, started: 1),
                  droid("k", .working, started: 0), droid("n", .working, started: 5)]
        let w = BlocksLayout.build(ds, cols: 10, rows: 20)
        XCTAssertEqual(w.danger.map(\.droid), [0])
        XCTAssertEqual(w.danger.first?.maxY, 19, "needs-you pieces sit against the top")
        XCTAssertEqual(w.dangerRows, w.danger.first?.height, "danger zone is as tall as its pieces")
        XCTAssertEqual(w.lines, 1)
        XCTAssertEqual(w.next, [2])
        XCTAssertEqual(Set(w.stack.map(\.droid)), [3, 4, 5])
        XCTAssertEqual(w.surface.map { w.stack[$0].droid }.first, 5, "newest exposed working droid falls first")
        XCTAssertFalse(w.surface.contains { w.stack[$0].droid == 3 }, "errored pieces don't fall")
    }

    func testOldestLandsFirst() {
        let ds = [droid("new", .working, started: 9), droid("old", .error, started: 1), droid("mid", .working, started: 5)]
        let w = BlocksLayout.build(ds, cols: 10, rows: 20)
        XCTAssertEqual(w.stack.map(\.droid), [1, 2, 0])
    }

    func testSurfacePiecesHaveNothingAbove() {
        let w = BlocksLayout.build(ModeDroid.demo(count: 60), cols: 10, rows: 20)
        XCTAssertFalse(w.surface.isEmpty)
        for k in w.surface {
            let mine = Set(w.stack[k].cells)
            for other in w.stack.indices where other != k {
                for c in w.stack[other].cells {
                    XCTAssertFalse(mine.contains { $0.x == c.x && $0.y < c.y }, "piece above a falling candidate")
                }
            }
        }
    }

    func testSixtyDroidsStayInBoundsWithoutOverlap() {
        for (cols, rows) in [(10, 18), (8, 12), (3, 43), (8, 25), (12, 20), (6, 11)] {
            let w = BlocksLayout.build(ModeDroid.demo(count: 60), cols: cols, rows: rows)
            var seen = Set<BlocksLayout.Cell>()
            for p in allPieces(w) {
                XCTAssertEqual(p.cells.count, p.kind.cellCount)
                for c in p.cells {
                    XCTAssertTrue((0..<cols).contains(c.x) && (0..<rows).contains(c.y), "\(c) out of \(cols)x\(rows)")
                    XCTAssertTrue(seen.insert(c).inserted, "overlap at \(c) in \(cols)x\(rows)")
                }
            }
            for p in w.stack { XCTAssertLessThan(p.maxY, w.ceiling) }
            for p in w.danger { XCTAssertGreaterThanOrEqual(p.minY, rows - w.dangerRows) }
            XCTAssertEqual(w.stack.count + w.danger.count + w.next.count + w.lines + w.overflow, 60,
                           "every droid is shown or counted in \(cols)x\(rows)")
            XCTAssertLessThanOrEqual(w.dangerRows, max(1, rows / 3))
        }
    }

    func testUniqueLabels() {
        let ds = [droid("1", .working, title: "Droid HUD"), droid("2", .working, title: "Droid HUD lead engineer"),
                  droid("3", .working, title: "Make vibes"), droid("4", .working, title: "Make vibes"),
                  droid("5", .working, title: "Refactor")]
        let l = BlocksLayout.labels(ds)
        XCTAssertEqual(Set(l).count, l.count, "labels \(l) are unique")
        XCTAssertEqual(l[4], "RE")
        XCTAssertEqual(l[1], "DHL")
        XCTAssertEqual(BlocksLayout.labels(ModeDroid.demo(count: 60)).count, Set(BlocksLayout.labels(ModeDroid.demo(count: 60))).count)
        // Two different three-letter groups that both need numbers must not reuse them.
        let many = ["Make vibe alpha", "Make vibe alpha", "Make vibe beta", "Make vibe beta", "Make vibe chat"]
            .enumerated().map { droid("\($0.offset)", .working, title: $0.element) }
        let ml = BlocksLayout.labels(many)
        XCTAssertEqual(Set(ml).count, ml.count, "labels \(ml) are unique")
    }

    func testDeterministic() {
        let ds = ModeDroid.demo(count: 30)
        XCTAssertEqual(BlocksLayout.build(ds, cols: 10, rows: 20), BlocksLayout.build(ds, cols: 10, rows: 20))
    }

    func testAdaptiveFitGrowsWithDroids() {
        let few = BlocksLayout.fit(for: ModeDroid.demo(count: 12), width: 266, height: 488, cols: 6...12, maxCell: 40)
        let many = BlocksLayout.fit(for: ModeDroid.demo(count: 60), width: 266, height: 488, cols: 6...12, maxCell: 40)
        XCTAssertLessThan(few.cols, many.cols)
        XCTAssertEqual(BlocksLayout.fit(for: [], width: 266, height: 488, cols: 6...12, maxCell: 40).cols, 6)
    }

    func testFitAndScore() {
        let f = BlocksLayout.fit(width: 266, height: 488, cols: 10, minRows: 18)
        XCTAssertEqual(f.cols, 10)
        XCTAssertEqual(f.cell, 26)
        XCTAssertEqual(BlocksLayout.score([droid("a", .working, tokens: 1_250_000)]), "1.2M")
        XCTAssertEqual(BlocksLayout.score([]), "0")
    }
}
