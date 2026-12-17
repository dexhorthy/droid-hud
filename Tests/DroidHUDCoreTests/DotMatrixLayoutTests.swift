import XCTest
@testable import DroidHUDCore

final class DotMatrixLayoutTests: XCTestCase {
    let now = ModeDroid.demoNow

    func testFontGlyphs() {
        XCTAssertEqual(DotMatrixFont.columns("1").count, 5, "digits keep full width")
        XCTAssertLessThan(DotMatrixFont.columns("I").count, 5, "letters are trimmed to their ink")
        XCTAssertEqual(DotMatrixFont.normalize("a"), "A")
        XCTAssertEqual(DotMatrixFont.normalize("é"), "E")
        XCTAssertEqual(DotMatrixFont.normalize("€"), "·")
        XCTAssertEqual(DotMatrixFont.columns(" "), [0, 0, 0])
    }

    func testTextAndFit() {
        let t = DotMatrixText([DotMatrixRun("HI")])
        XCTAssertEqual(t.width, DotMatrixFont.width("H") + 1 + DotMatrixFont.width("I"))
        XCTAssertTrue(t.lit(0, 0))
        let long = [DotMatrixRun("MIGRATE BILLING TO V2 API")]
        let fitted = DotMatrixText.fit(long, maxColumns: 40)
        XCTAssertLessThanOrEqual(DotMatrixText.width(fitted), 40)
        XCTAssertEqual(fitted.last?.text.last, "…")
        XCTAssertTrue(DotMatrixText.fit(long, maxColumns: 2).isEmpty)
    }

    func testStripBoardFitsEveryDroidCountItCan() {
        let size = CGSize(width: 900, height: 60)
        for n in [0, 1, 12, 60] {
            let b = DotMatrixLayout.board(size: size, strip: true, count: n)
            XCTAssertEqual(b.meters.count + b.overflow, n)
            XCTAssertEqual(b.lines.count, 1)
            for m in b.meters {
                XCTAssertLessThanOrEqual(m.col + m.width, b.cols)
                XCTAssertLessThanOrEqual(m.row + m.height, b.rows)
            }
        }
    }

    func testBlockBoards() {
        for size in [CGSize(width: 240, height: 240), CGSize(width: 220, height: 700),
                     CGSize(width: 420, height: 520), CGSize(width: 800, height: 600)] {
            for n in [0, 1, 12, 60] {
                let b = DotMatrixLayout.board(size: size, strip: false, count: n)
                XCTAssertEqual(b.meters.count + b.overflow, n, "\(size) \(n)")
                XCTAssertFalse(b.lines.isEmpty, "\(size)")
                for m in b.meters { XCTAssertLessThanOrEqual(m.row + m.height, b.rows) }
            }
        }
    }

    func testMeterHitTest() {
        let b = DotMatrixLayout.board(size: CGSize(width: 420, height: 520), strip: false, count: 12)
        let m = b.meters[3]
        let p = b.center(col: m.col, row: m.row + 1)
        XCTAssertEqual(b.meterIndex(at: p), 3)
        XCTAssertNil(b.meterIndex(at: CGPoint(x: -10, y: -10)))
    }

    func testLevels() {
        XCTAssertEqual(DotMatrixLayout.level(status: .done, progress: nil, startedAt: nil, now: now, dots: 7), 7)
        XCTAssertEqual(DotMatrixLayout.level(status: .working, progress: 0.5, startedAt: nil, now: now, dots: 7), 4)
        let fresh = DotMatrixLayout.level(status: .working, progress: nil, startedAt: now.addingTimeInterval(-60), now: now, dots: 7)
        let old = DotMatrixLayout.level(status: .working, progress: nil, startedAt: now.addingTimeInterval(-86400), now: now, dots: 7)
        XCTAssertLessThan(fresh, old)
        XCTAssertEqual(old, 7)
    }

    func testHeadlineAndPaging() {
        XCTAssertEqual(DotMatrixLayout.headline(counts: [.waiting: 2], total: 5).first?.tone, .accent)
        XCTAssertEqual(DotMatrixLayout.headline(counts: [:], total: 0).first?.text, "NO DROIDS")
        let pages = DotMatrixLayout.pack(DotMatrixLayout.tallySegments(counts: [.waiting: 2, .working: 5, .done: 3]), maxColumns: 40)
        XCTAssertGreaterThan(pages.count, 1)
        XCTAssertTrue(pages.allSatisfy { DotMatrixText.width($0) <= 40 })
        XCTAssertEqual(DotMatrixLayout.pageIndex(now: now, pages: 1), 0)
        XCTAssertLessThan(DotMatrixLayout.scanDot(now: now, seed: 9, dots: 7), 7)
    }

    func testOrder() {
        let o = DotMatrixLayout.order(statuses: [.done, .working, .waiting], startedAt: [nil, nil, nil])
        XCTAssertEqual(o, [2, 1, 0])
    }
}
