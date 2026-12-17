import XCTest
@testable import DroidHUDCore

final class StackLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)
    func ids(_ n: Int) -> [String] { (0..<n).map { "droid-\($0)" } }

    func testRotationsAreDistinctAndNormalised() {
        let expected: [StackPieceKind: Int] = [.i: 2, .o: 1, .t: 4, .s: 2, .z: 2, .j: 4, .l: 4]
        for kind in StackPieceKind.allCases {
            let rots = kind.rotations
            XCTAssertEqual(rots.count, expected[kind], "\(kind)")
            for r in rots {
                XCTAssertEqual(r.count, 4)
                XCTAssertEqual(Set(r).count, 4)
                XCTAssertEqual(r.map(\.col).min(), 0)
                XCTAssertEqual(r.map(\.row).min(), 0)
            }
        }
    }

    func testKindIsStableAndUsesEveryShape() {
        XCTAssertEqual(StackLayout.kind(for: "abc"), StackLayout.kind(for: "abc"))
        XCTAssertEqual(StackLayout.hash("a"), 0xaf63_dc4c_8601_ec8c)
        let kinds = Set(ids(200).map(StackLayout.kind(for:)))
        XCTAssertEqual(kinds.count, 7)
    }

    func testOrderPutsOldestFirstAndUnknownLast() {
        let items: [(id: String, startedAt: Date?)] = [
            ("c", nil), ("b", now), ("a", now.addingTimeInterval(-60)), ("d", now), ("e", nil),
        ]
        XCTAssertEqual(StackLayout.order(items), ["a", "b", "d", "c", "e"])
    }

    func testPlacementNeverOverlapsAndStaysInWell() {
        for n in [0, 1, 12, 60] {
            for cols in [4, 6, 10, 17] {
                let pieces = StackLayout.place(ids(n), cols: cols)
                XCTAssertEqual(pieces.count, n)
                let cells = pieces.flatMap(\.cells)
                XCTAssertEqual(Set(cells).count, cells.count, "overlap n=\(n) cols=\(cols)")
                XCTAssertTrue(cells.allSatisfy { $0.col >= 0 && $0.col < cols && $0.row >= 0 })
            }
        }
    }

    func testPiecesRestOnSomething() {
        let pieces = StackLayout.place(ids(40), cols: 10)
        var occupied = Set<StackCell>()
        for p in pieces {
            // Resting means one step lower would hit the floor or an earlier piece.
            let grounded = p.cells.contains { $0.row == 0 || occupied.contains(StackCell($0.col, $0.row - 1)) }
            XCTAssertTrue(grounded, p.id)
            occupied.formUnion(p.cells)
        }
    }

    func testPlacementIsDeterministicAndTidy() {
        let a = StackLayout.place(ids(60), cols: 10)
        XCTAssertEqual(a, StackLayout.place(ids(60), cols: 10))
        let board = StackLayout.fit(ids(60), across: 200, along: 10_000, baseCols: 10)
        // 240 cells in a 10-wide well is 24 rows if perfect; a tidy stacker stays close.
        XCTAssertLessThanOrEqual(board.height, 32)
    }

    func testFitWidensUntilStackFits() {
        let small = StackLayout.fit(ids(12), across: 200, along: 400, baseCols: 10)
        XCTAssertEqual(small.cols, 10)
        XCTAssertEqual(small.cell, 20)
        XCTAssertEqual(small.rows, 20)
        XCTAssertFalse(small.overflow)

        let big = StackLayout.fit(ids(60), across: 200, along: 400, baseCols: 10)
        XCTAssertGreaterThan(big.cols, 10)
        XCTAssertLessThanOrEqual(big.height + 2, big.rows)
        XCTAssertGreaterThan(big.load, small.load * 0.5)

        let strip = StackLayout.fit(ids(60), across: 56, along: 1000, baseCols: 4)
        XCTAssertFalse(strip.overflow)
        XCTAssertGreaterThanOrEqual(strip.cell, 3)
    }

    func testEmptyBoard() {
        let b = StackLayout.fit([], across: 100, along: 200, baseCols: 10)
        XCTAssertEqual(b.height, 0)
        XCTAssertEqual(b.load, 0)
        XCTAssertTrue(b.fullRows.isEmpty)
        XCTAssertNil(b.pieceIndex(at: StackCell(0, 0)))
    }

    func testFullRowsDetected() {
        let b = StackBoard(cols: 4, rows: 8, cell: 10, pieces: [
            StackPiece(id: "i", kind: .i, cells: (0..<4).map { StackCell($0, 0) }, index: 0),
            StackPiece(id: "o", kind: .o, cells: [StackCell(0, 1), StackCell(1, 1), StackCell(0, 2), StackCell(1, 2)], index: 1),
        ])
        XCTAssertEqual(b.fullRows, [0])
        XCTAssertEqual(b.height, 3)
        XCTAssertEqual(b.load, 3.0 / 8.0)
        XCTAssertEqual(b.pieceIndex(at: StackCell(1, 2)), 1)
    }

    func testGeometryRoundTripsVerticalAndHorizontal() {
        let board = StackLayout.fit(ids(12), across: 100, along: 300, baseCols: 10)
        for horizontal in [false, true] {
            let g = StackGeometry(board: board, origin: CGPoint(x: 7, y: 5), horizontal: horizontal)
            for p in board.pieces {
                for c in p.cells {
                    let r = g.rect(c)
                    XCTAssertEqual(g.cell(at: CGPoint(x: r.midX, y: r.midY)), c)
                    XCTAssertEqual(g.pieceIndex(at: CGPoint(x: r.midX, y: r.midY)), p.index)
                }
            }
            XCTAssertNil(g.cell(at: CGPoint(x: 0, y: 0)))
        }
        let v = StackGeometry(board: board, origin: .zero, horizontal: false)
        XCTAssertEqual(v.rect(StackCell(0, 0)).maxY, v.size.height, "row 0 sits on the floor")
        let h = StackGeometry(board: board, origin: .zero, horizontal: true)
        XCTAssertEqual(h.rect(StackCell(0, 0)).minX, 0, "strip gravity pulls left")
        XCTAssertEqual(h.size.width, CGFloat(board.rows) * board.cell)
    }

    func testDropLiftEasesToRest() {
        XCTAssertEqual(StackLayout.dropLift(elapsed: -1, distance: 10), 10)
        XCTAssertEqual(StackLayout.dropLift(elapsed: 0.42, distance: 10), 0)
        let early = StackLayout.dropLift(elapsed: 0.1, distance: 10)
        let late = StackLayout.dropLift(elapsed: 0.3, distance: 10)
        XCTAssertGreaterThan(early, late)
        XCTAssertGreaterThan(10 - early, 0)
        XCTAssertEqual(StackLayout.stagger(index: 0, count: 60), 0)
        XCTAssertLessThanOrEqual(StackLayout.stagger(index: 59, count: 60), 1.1)
    }

    func testClearProgressAndFreshness() {
        XCTAssertNil(StackLayout.clearProgress(finishedAt: nil, now: now))
        XCTAssertEqual(StackLayout.clearProgress(finishedAt: now.addingTimeInterval(-4), now: now), 0.5)
        XCTAssertNil(StackLayout.clearProgress(finishedAt: now.addingTimeInterval(-9), now: now))
        XCTAssertEqual(StackLayout.freshness(lastActivity: now.addingTimeInterval(-10), now: now), 1)
        XCTAssertEqual(StackLayout.freshness(lastActivity: now.addingTimeInterval(-7200), now: now), 0.45)
        XCTAssertEqual(StackLayout.age(now.addingTimeInterval(-125), now: now), "2m")
        XCTAssertEqual(StackLayout.age(nil, now: now), "--")
    }
}
