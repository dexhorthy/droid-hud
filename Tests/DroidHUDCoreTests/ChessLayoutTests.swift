import XCTest
@testable import DroidHUDCore

final class ChessLayoutTests: XCTestCase {
    func testPlacementIsStableUniqueAndInRange() {
        let ids = ModeDroid.demo(count: 60).map(\.id)
        let a = ChessLayout.place(ids: ids)
        let b = ChessLayout.place(ids: ids.reversed())
        XCTAssertEqual(a, b, "order of input doesn't move pieces")
        XCTAssertEqual(a.count, 60)
        XCTAssertEqual(Set(a.values).count, 60)
        XCTAssertTrue(a.values.allSatisfy { (0..<64).contains($0) })
    }

    func testMoreDroidsThanSquaresFillTheBoard() {
        let ids = ModeDroid.demo(count: 80).map(\.id)
        let placed = ChessLayout.place(ids: ids)
        XCTAssertEqual(placed.count, 64)
        XCTAssertEqual(Set(placed.values).count, 64)
        XCTAssertTrue(ChessLayout.place(ids: []).isEmpty)
        XCTAssertTrue(ChessLayout.place(ids: ["x"], squares: 0).isEmpty)
    }

    func testOneDroidMovingDoesNotShuffleOthers() {
        let ids = ModeDroid.demo(count: 12).map(\.id)
        let all = ChessLayout.place(ids: ids)
        let fewer = ChessLayout.place(ids: Array(ids.dropLast()))
        let moved = fewer.filter { all[$0.key] != $0.value }
        XCTAssertLessThanOrEqual(moved.count, 1)
    }

    func testSquareNames() {
        XCTAssertEqual(ChessLayout.squareName(0), "a8")
        XCTAssertEqual(ChessLayout.squareName(63), "h1")
        XCTAssertEqual(ChessLayout.squareName(36), "e4")
        XCTAssertEqual(ChessLayout.squareName(3, files: 20, ranks: 1), "d1")
    }

    func testPiecesByStatus() {
        XCTAssertEqual(ChessLayout.piece(.waiting), .king)
        XCTAssertNil(ChessLayout.piece(.done))
        let pieces = ModeStatus.allCases.compactMap(ChessLayout.piece)
        XCTAssertEqual(Set(pieces).count, pieces.count)
    }

    func testStripFiles() {
        XCTAssertEqual(ChessLayout.stripFiles(count: 3, width: 600, height: 40), 8)
        XCTAssertEqual(ChessLayout.stripFiles(count: 40, width: 600, height: 40), 15)
        XCTAssertEqual(ChessLayout.stripFiles(count: 12, width: 900, height: 52), 12)
    }
}
