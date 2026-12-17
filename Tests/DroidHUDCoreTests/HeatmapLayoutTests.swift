import XCTest
@testable import DroidHUDCore

final class HeatmapLayoutTests: XCTestCase {
    var utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    // 2026-01-01 15:30:00 UTC (Thursday)
    let now = Date(timeIntervalSince1970: 1_767_281_400)

    func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    func testSpanUsesNowForLiveDroidsAndWidensBlips() {
        let live = HeatmapLayout.span(id: "a", startedAt: ago(90), lastActivity: ago(30), live: true, now: now)!
        XCTAssertEqual(live.end, now)
        let done = HeatmapLayout.span(id: "b", startedAt: ago(90), lastActivity: ago(30), live: false, now: now)!
        XCTAssertEqual(done.end, ago(30))
        let blip = HeatmapLayout.span(id: "c", startedAt: ago(60), lastActivity: ago(60), live: false, now: now)!
        XCTAssertEqual(blip.duration, 300, accuracy: 0.001)
        XCTAssertNil(HeatmapLayout.span(id: "d", startedAt: nil, lastActivity: nil, live: true, now: now))
        let onlyLast = HeatmapLayout.span(id: "e", startedAt: nil, lastActivity: ago(10), live: true, now: now)!
        XCTAssertEqual(onlyLast.start, ago(10))
        let future = HeatmapLayout.span(id: "f", startedAt: now.addingTimeInterval(600), lastActivity: nil, live: true, now: now)!
        XCTAssertEqual(future.start, now)
    }

    func testBinsSplitOverlapAcrossBoundaries() {
        let s = HeatmapSpan(id: "a", start: ago(90), end: now)  // 14:00 .. 15:30
        let from = ago(150)  // 13:00
        let v = HeatmapLayout.bins([s, s], from: from, binSeconds: 3600, count: 3)
        XCTAssertEqual(v[0], 0, accuracy: 1e-9)
        XCTAssertEqual(v[1], 2, accuracy: 1e-9)
        XCTAssertEqual(v[2], 1, accuracy: 1e-9)
        XCTAssertEqual(HeatmapLayout.bins([s], from: from, binSeconds: 0, count: 3), [])
        XCTAssertEqual(HeatmapLayout.bins([], from: from, binSeconds: 60, count: 2), [0, 0])
    }

    func testLevelsMatchGitHubSteps() {
        XCTAssertEqual(HeatmapLayout.level(0, max: 4), 0)
        XCTAssertEqual(HeatmapLayout.level(0.01, max: 4), 1)
        XCTAssertEqual(HeatmapLayout.level(2, max: 4), 2)
        XCTAssertEqual(HeatmapLayout.level(4, max: 4), 4)
        XCTAssertEqual(HeatmapLayout.level(9, max: 4), 4)
        XCTAssertEqual(HeatmapLayout.level(1, max: 0), 0)
    }

    func testWeekGridPlacesNowAndValues() {
        let s = HeatmapSpan(id: "a", start: ago(90), end: now)
        let g = HeatmapLayout.week([s], now: now, days: 7, calendar: utc)
        XCTAssertEqual(g.rows, 7); XCTAssertEqual(g.cols, 24); XCTAssertEqual(g.values.count, 168)
        XCTAssertEqual(g.nowIndex, HeatmapIndex(row: 6, col: 15))
        XCTAssertEqual(g.nowFraction, 0.5, accuracy: 1e-9)
        XCTAssertEqual(g.value(HeatmapIndex(row: 6, col: 14)), 1, accuracy: 1e-9)
        XCTAssertEqual(g.value(HeatmapIndex(row: 6, col: 15)), 0.5, accuracy: 1e-9)
        XCTAssertEqual(g.total, 1.5, accuracy: 1e-9)
        XCTAssertEqual(g.peak, HeatmapIndex(row: 6, col: 14))
        XCTAssertEqual(g.start(HeatmapIndex(row: 6, col: 0)), utc.startOfDay(for: now))

        let t = HeatmapLayout.week([s], now: now, days: 7, calendar: utc, transposed: true)
        XCTAssertEqual(t.rows, 24); XCTAssertEqual(t.cols, 7)
        XCTAssertEqual(t.nowIndex, HeatmapIndex(row: 15, col: 6))
        XCTAssertEqual(t.value(HeatmapIndex(row: 14, col: 6)), 1, accuracy: 1e-9)
    }

    func testEmptyWeekHasNoPeak() {
        let g = HeatmapLayout.week([], now: now, calendar: utc)
        XCTAssertNil(g.peak)
        XCTAssertEqual(g.maxValue, 0)
    }

    func testStripEndsAtCurrentHour() {
        let s = HeatmapSpan(id: "a", start: ago(45), end: now)  // 14:45 .. 15:30
        let g = HeatmapLayout.strip([s], now: now, columns: 3, rows: 4, calendar: utc)
        XCTAssertEqual(g.rows, 4); XCTAssertEqual(g.cols, 3)
        XCTAssertEqual(g.nowIndex, HeatmapIndex(row: 2, col: 2))
        XCTAssertEqual(g.nowFraction, 0, accuracy: 1e-9)
        XCTAssertEqual(g.value(HeatmapIndex(row: 3, col: 1)), 1, accuracy: 1e-9)  // 14:45-15:00
        XCTAssertEqual(g.value(HeatmapIndex(row: 0, col: 2)), 1, accuracy: 1e-9)
        XCTAssertEqual(g.value(HeatmapIndex(row: 1, col: 2)), 1, accuracy: 1e-9)
        XCTAssertEqual(g.value(HeatmapIndex(row: 2, col: 2)), 0, accuracy: 1e-9)
        XCTAssertEqual(g.value(HeatmapIndex(row: 2, col: 1)), 0, accuracy: 1e-9)
        XCTAssertEqual(g.start(HeatmapIndex(row: 0, col: 2)), ago(30))
    }

    func testLaneEndsWithCurrentBin() {
        let s = HeatmapSpan(id: "a", start: ago(90), end: now)
        let v = HeatmapLayout.lane(s, now: now, binSeconds: 3600, count: 3)
        XCTAssertEqual(v, [0, 1, 0.5])
        XCTAssertEqual(HeatmapLayout.lane(nil, now: now, binSeconds: 3600, count: 2), [0, 0])
    }

    func testContributorsSortedBusiestFirst() {
        let a = HeatmapSpan(id: "a", start: ago(20), end: now)
        let b = HeatmapSpan(id: "b", start: ago(60), end: now)
        let c = HeatmapSpan(id: "c", start: ago(600), end: ago(400))
        let list = HeatmapLayout.contributors([a, b, c], from: ago(30), to: now)
        XCTAssertEqual(list.map(\.id), ["b", "a"])
        XCTAssertEqual(list[0].seconds, 1800, accuracy: 1e-9)
    }

    func testGeometryFitsAndHitTests() {
        let g = HeatmapGeometry.fit(rows: 7, cols: 24, in: CGSize(width: 240, height: 100))
        XCTAssertLessThanOrEqual(g.width, 240)
        XCTAssertLessThanOrEqual(g.height, 100)
        XCTAssertGreaterThanOrEqual(g.cell, 1)
        XCTAssertEqual(g.rect(row: 0, col: 0).origin, g.origin)
        let mid = g.rect(row: 3, col: 10)
        XCTAssertEqual(g.index(at: CGPoint(x: mid.midX, y: mid.midY)), HeatmapIndex(row: 3, col: 10))
        XCTAssertNil(g.index(at: CGPoint(x: g.origin.x - 2, y: g.origin.y)))
        XCTAssertNil(g.index(at: CGPoint(x: g.frame.maxX + g.gap, y: g.origin.y)))
        let capped = HeatmapGeometry.fit(rows: 2, cols: 2, in: CGSize(width: 1000, height: 1000), maxCell: 20)
        XCTAssertEqual(capped.cell, 20)
        let tiny = HeatmapGeometry.fit(rows: 7, cols: 24, in: .zero)
        XCTAssertEqual(tiny.cell, 1)
    }

    func testStripColumnsAndRevealAndLabels() {
        XCTAssertEqual(HeatmapLayout.stripColumns(width: 100, cell: 8, gap: 2), 10)
        XCTAssertEqual(HeatmapLayout.stripColumns(width: 1e6, cell: 8, gap: 2), 168)
        XCTAssertEqual(HeatmapLayout.stripColumns(width: 0, cell: 8, gap: 2), 1)
        XCTAssertEqual(HeatmapLayout.reveal(col: 0, cols: 10, elapsed: 0), 0)
        XCTAssertEqual(HeatmapLayout.reveal(col: 9, cols: 10, elapsed: 0.7), 1, accuracy: 1e-9)
        XCTAssertLessThan(HeatmapLayout.reveal(col: 9, cols: 10, elapsed: 0.3), HeatmapLayout.reveal(col: 0, cols: 10, elapsed: 0.3))
        XCTAssertEqual(HeatmapLayout.breathe(0), 0, accuracy: 1e-9)
        XCTAssertEqual(HeatmapLayout.breathe(1.2), 1, accuracy: 1e-9)
        XCTAssertEqual(HeatmapLayout.ageLabel(30), "1m")
        XCTAssertEqual(HeatmapLayout.ageLabel(7200), "2h")
        XCTAssertEqual(HeatmapLayout.ageLabel(200_000), "2d")
        XCTAssertEqual(HeatmapLayout.droidHours(0), "0")
        XCTAssertEqual(HeatmapLayout.droidHours(2.34), "2.3")
        XCTAssertEqual(HeatmapLayout.droidHours(12.6), "13")
    }

    func testSixtyDroidsWeekIsFast() {
        let spans = (0..<60).map { i in HeatmapSpan(id: "\(i)", start: ago(Double(i * 97 % 9000)), end: ago(Double(i % 7))) }
        measure { _ = HeatmapLayout.week(spans, now: now, calendar: utc) }
    }
}
