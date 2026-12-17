import XCTest
@testable import DroidHUDCore

final class HeatmapTimelineTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 1_000_000 * 60 + 30)  // 30s into a minute

    func testBinLadderPicksShortestCoveringBin() {
        XCTAssertEqual(HeatmapLayout.binSeconds(covering: 3600, cells: 60), 60)
        XCTAssertEqual(HeatmapLayout.binSeconds(covering: 3601, cells: 60), 120)
        XCTAssertEqual(HeatmapLayout.binSeconds(covering: 7200, cells: 28), 300)
        XCTAssertEqual(HeatmapLayout.binSeconds(covering: 1e9, cells: 10), 86_400)
        XCTAssertEqual(HeatmapLayout.binSeconds(covering: 60, cells: 0), 86_400)
    }

    func testTimelineIsColumnMajorAndEndsAtNow() {
        let span = HeatmapSpan(id: "a", start: now.addingTimeInterval(-150), end: now)
        let g = HeatmapLayout.timeline([span], now: now, columns: 3, rows: 2, binSeconds: 60)
        XCTAssertEqual(g.rows, 2); XCTAssertEqual(g.cols, 3)
        XCTAssertEqual(g.nowIndex, HeatmapIndex(row: 1, col: 2))
        XCTAssertEqual(g.nowFraction, 0.5, accuracy: 1e-9)
        // Bins in time order: k=0..5 at (0,0) (1,0) (0,1) (1,1) (0,2) (1,2). The span covers the last 150s.
        XCTAssertEqual(g.value(HeatmapIndex(row: 0, col: 0)), 0)
        XCTAssertEqual(g.value(HeatmapIndex(row: 0, col: 2)), 1, accuracy: 1e-9)
        XCTAssertEqual(g.value(HeatmapIndex(row: 1, col: 2)), 0.5, accuracy: 1e-9)
        XCTAssertEqual(g.value(HeatmapIndex(row: 1, col: 1)), 1, accuracy: 1e-9)
        XCTAssertEqual(g.start(HeatmapIndex(row: 1, col: 2)).timeIntervalSinceReferenceDate,
                       (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    func testTransposedTimelineRunsAlongRows() {
        let g = HeatmapLayout.timeline([], now: now, columns: 3, rows: 2, binSeconds: 60, transposed: true)
        XCTAssertEqual(g.nowIndex, HeatmapIndex(row: 1, col: 2))
        XCTAssertLessThan(g.start(HeatmapIndex(row: 0, col: 2)), g.start(HeatmapIndex(row: 1, col: 0)))
        XCTAssertEqual(g.total, 0)
        XCTAssertNil(g.peak)
    }

    func testFitDoesNotLoseAPointToRounding() {
        let g = HeatmapGeometry.fit(rows: 7, cols: 27, in: CGSize(width: 388, height: 98), maxCell: 12)
        XCTAssertEqual(g.cell, 12)
        XCTAssertEqual(g.gap, 2)
        // Refitting into the grid's own frame must give the same cells.
        let again = HeatmapGeometry.fit(rows: 7, cols: 27, in: CGSize(width: g.width, height: g.height), maxCell: 12)
        XCTAssertEqual(again.cell, 12)
        for n in [1, 5, 24, 60] {
            let f = HeatmapGeometry.fit(rows: 7, cols: n, in: CGSize(width: 333, height: 117), maxCell: 16)
            XCTAssertLessThanOrEqual(f.width, 333); XCTAssertLessThanOrEqual(f.height, 117)
        }
    }

    func testTimelineSurvivesDegenerateInput() {
        let g = HeatmapLayout.timeline([], now: now, columns: 0, rows: 0, binSeconds: 0)
        XCTAssertEqual(g.values.count, 1)
        XCTAssertEqual(g.nowIndex, HeatmapIndex(row: 0, col: 0))
    }
}
