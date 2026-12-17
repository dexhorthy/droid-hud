import XCTest
@testable import DroidHUDCore

final class HighScoresLayoutTests: XCTestCase {
    typealias L = HighScoresLayout
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func e(_ id: String, _ title: String, _ s: L.Status = .working, tokens: Int? = nil,
           progress: Double? = nil, startedAgo: Double? = nil) -> L.Entry {
        L.Entry(id: id, title: title, status: s,
                startedAt: startedAgo.map { now.addingTimeInterval(-$0) },
                lastActivity: now, progress: progress, tokens: tokens)
    }

    func testInitials() {
        XCTAssertEqual(L.initials("Fix login bug"), "FLB")
        XCTAssertEqual(L.initials("refactor"), "REF")
        XCTAssertEqual(L.initials("UI polish"), "UPI")
        XCTAssertEqual(L.initials("go"), "GO-")
        XCTAssertEqual(L.initials(""), "---")
        XCTAssertEqual(L.initials("  ✨ — "), "---")
        XCTAssertEqual(L.initials("api/v2: retry-policy & tests"), "AVR")
    }

    func testUniqueInitialsUseDistinctiveTail() {
        let titles = ["Mac views: sonar", "Mac views: stack", "Mac views: radar", "Mac views: sonar", "Fix login bug", "Mac views review"]
        XCTAssertEqual(L.uniqueInitials(titles), ["SON", "STA", "RAD", "SO2", "FLB", "REV"])
        XCTAssertEqual(L.uniqueInitials(["Fix login bug", "Fix lint build", "Fix log bus"]), ["LBO", "LBI", "LB2"])
        XCTAssertEqual(L.uniqueInitials(["Fix login bug", "Find lost bags"]), ["FLB", "FL2"], "no shared words: digits")
        XCTAssertEqual(L.uniqueInitials(["go", "go"]), ["GO-", "GO2"])
        XCTAssertEqual(L.uniqueInitials([]), [])
        let many = L.uniqueInitials(Array(repeating: "Same title here", count: 12))
        XCTAssertEqual(Set(many).count, 12); XCTAssertEqual(many[11], "S12")
        XCTAssertTrue(many.allSatisfy { $0.count == 3 })
    }

    func testRankRowsHaveUniqueInitials() {
        let rows = L.rank([e("a", "Mac views: sonar", tokens: 5), e("b", "Mac views: stack", tokens: 9), e("c", "Mac views: skyline", tokens: 1)], metric: .tokens, now: now)
        XCTAssertEqual(rows.map(\.initials), ["STA", "SON", "SKY"])
    }

    func testOrdinals() {
        let cases = [1: "1ST", 2: "2ND", 3: "3RD", 4: "4TH", 11: "11TH", 12: "12TH", 13: "13TH",
                     21: "21ST", 22: "22ND", 23: "23RD", 60: "60TH", 101: "101ST", 112: "112TH"]
        for (n, s) in cases { XCTAssertEqual(L.ordinal(n), s, "\(n)") }
    }

    func testScoreText() {
        XCTAssertEqual(L.scoreText(1234, metric: .tokens), "0001234")
        XCTAssertEqual(L.scoreText(123_456_789, metric: .tokens), "123456789")
        XCTAssertEqual(L.scoreText(nil, metric: .tokens), "-------")
        XCTAssertEqual(L.scoreText(875, metric: .tasks), "087.5%")
        XCTAssertEqual(L.scoreText(1000, metric: .tasks), "100.0%")
        XCTAssertEqual(L.scoreText(3 * 3600 + 5 * 60 + 9, metric: .time), "03:05:09")
    }

    func testScores() {
        XCTAssertEqual(L.score(e("a", "A", .done, progress: 0.2), metric: .tasks, now: now), 1000)
        XCTAssertEqual(L.score(e("a", "A", progress: 1.7), metric: .tasks, now: now), 1000)
        XCTAssertEqual(L.score(e("a", "A", progress: 0.4567), metric: .tasks, now: now), 457)
        XCTAssertNil(L.score(e("a", "A"), metric: .tasks, now: now))
        XCTAssertEqual(L.score(e("a", "A", startedAgo: 90), metric: .time, now: now), 90)
        XCTAssertEqual(L.score(e("a", "A", tokens: -5), metric: .tokens, now: now), 0)
    }

    func testRankingOrderTiesAndUnscored() {
        let rows = L.rank([
            e("1", "Bravo", tokens: 500), e("2", "Alpha", tokens: 900),
            e("3", "Charlie", tokens: 500), e("4", "Delta"), e("5", "Echo", tokens: 100),
        ], metric: .tokens, now: now)
        XCTAssertEqual(rows.map(\.entry.id), ["2", "1", "3", "5", "4"])
        XCTAssertEqual(rows.map(\.rank), [1, 2, 2, 4, 5])
        XCTAssertEqual(rows.map(\.isHigh), [true, false, false, false, false])
        XCTAssertNil(rows.last?.score)
    }

    func testRankingIsDeterministicAndHandlesEmptyAndLarge() {
        XCTAssertTrue(L.rank([], metric: .tokens, now: now).isEmpty)
        let many = (0..<60).map { e("d\($0)", "Droid \($0)", tokens: ($0 * 7919) % 1000) }
        let a = L.rank(many, metric: .tokens, now: now)
        let b = L.rank(many.reversed(), metric: .tokens, now: now)
        XCTAssertEqual(a.map(\.entry.id), b.map(\.entry.id))
        XCTAssertEqual(a.count, 60)
        for (x, y) in zip(a, a.dropFirst()) { XCTAssertGreaterThanOrEqual(x.score ?? -1, y.score ?? -1) }
    }

    func testMetricCycles() {
        XCTAssertEqual(L.Metric.tokens.next, .tasks)
        XCTAssertEqual(L.Metric.tasks.next, .time)
        XCTAssertEqual(L.Metric.time.next, .tokens)
    }

    func testCreditLine() {
        XCTAssertEqual(L.credit([]), .insertCoin)
        XCTAssertEqual(L.credit([e("a", "A", .idle), e("b", "B", .done)]), .insertCoin)
        XCTAssertEqual(L.credit([e("a", "A"), e("b", "B", .done)]), .playing(1))
        XCTAssertEqual(L.credit([e("a", "A", .waiting), e("b", "B"), e("c", "C", .waiting)]), .needsYou(2))
        XCTAssertEqual(L.Credit.insertCoin.text, "INSERT COIN")
        XCTAssertEqual(L.Credit.needsYou(1).text, "1 CREDIT · NEEDS YOU")
        XCTAssertEqual(L.waitingCount([e("a", "A", .waiting), e("b", "B"), e("c", "C", .waiting)]), 2)
    }

    func testDefaultMetric() {
        XCTAssertEqual(L.defaultMetric([]), .time)
        XCTAssertEqual(L.defaultMetric([e("a", "A"), e("b", "B", tokens: 0)]), .time)
        XCTAssertEqual(L.defaultMetric([e("a", "A"), e("b", "B", tokens: 12)]), .tokens)
    }

    func testMarquee() {
        let m = L.marquee(widths: [100, 50, 80], gap: 20)
        XCTAssertEqual(m.starts, [0, 120, 190])
        XCTAssertEqual(m.cycle, 290)
        XCTAssertEqual(L.marquee(widths: [], gap: 20).cycle, 0)
        XCTAssertEqual(L.marqueeOffset(elapsed: 2, speed: 30, cycle: 290), 60)
        XCTAssertEqual(L.marqueeOffset(elapsed: 10, speed: 30, cycle: 290), 10)
        XCTAssertEqual(L.marqueeOffset(elapsed: 5, speed: 30, cycle: 0), 0)
        XCTAssertEqual(L.marqueeOffset(elapsed: -5, speed: 30, cycle: 100), 0)
    }

    func testAgeText() {
        XCTAssertEqual(L.ageText(since: nil, now: now), "--")
        XCTAssertEqual(L.ageText(since: now, now: now), "NOW")
        XCTAssertEqual(L.ageText(since: now.addingTimeInterval(-45), now: now), "45S")
        XCTAssertEqual(L.ageText(since: now.addingTimeInterval(-720), now: now), "12M")
        XCTAssertEqual(L.ageText(since: now.addingTimeInterval(-3 * 3600), now: now), "3H")
        XCTAssertEqual(L.ageText(since: now.addingTimeInterval(-2 * 86_400), now: now), "2D")
    }

    func testTableFitting() {
        // All fit in one column.
        XCTAssertEqual(L.table(count: 12, width: 420, height: 400, rowHeight: 20, minColumnWidth: 300),
                       L.Table(columns: 1, rowsPerColumn: 12, visible: 12, overflow: 0))
        // Overflow in one column reserves a row for "+N MORE".
        XCTAssertEqual(L.table(count: 60, width: 420, height: 200, rowHeight: 20, minColumnWidth: 300),
                       L.Table(columns: 1, rowsPerColumn: 10, visible: 9, overflow: 51))
        // Large spills into balanced columns.
        XCTAssertEqual(L.table(count: 60, width: 1000, height: 500, rowHeight: 20, minColumnWidth: 300),
                       L.Table(columns: 3, rowsPerColumn: 20, visible: 60, overflow: 0))
        XCTAssertEqual(L.table(count: 30, width: 1000, height: 500, rowHeight: 20, minColumnWidth: 300),
                       L.Table(columns: 2, rowsPerColumn: 15, visible: 30, overflow: 0))
        // Degenerate.
        XCTAssertEqual(L.table(count: 0, width: 100, height: 100, rowHeight: 20, minColumnWidth: 50).visible, 0)
        XCTAssertEqual(L.table(count: 5, width: 100, height: 10, rowHeight: 20, minColumnWidth: 50).overflow, 5)
        // Never draws more than fits.
        for n in [0, 1, 12, 60] {
            for h in stride(from: 0.0, through: 600, by: 37) {
                let t = L.table(count: n, width: 800, height: h, rowHeight: 18, minColumnWidth: 260)
                XCTAssertEqual(t.visible + t.overflow, n)
                XCTAssertLessThanOrEqual(Double(t.rowsPerColumn) * 18, max(h, 0) + 0.001)
            }
        }
    }

    func testStripSlots() {
        XCTAssertEqual(L.stripSlots(count: 3, width: 900, leading: 200, slotWidth: 150, overflowWidth: 60).visible, 3)
        let r = L.stripSlots(count: 12, width: 900, leading: 200, slotWidth: 150, overflowWidth: 60)
        XCTAssertEqual(r.visible, 4)
        XCTAssertEqual(r.overflow, 8)
        XCTAssertEqual(L.stripSlots(count: 0, width: 900, leading: 200, slotWidth: 150, overflowWidth: 60).visible, 0)
        XCTAssertEqual(L.stripSlots(count: 5, width: 100, leading: 200, slotWidth: 150, overflowWidth: 60).overflow, 5)
    }
}

final class HighScoresPixelTypeTests: XCTestCase {
    typealias L = HighScoresLayout

    func testEveryGlyphIsFiveBySeven() {
        for ch in "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ -:.%/+?" {
            let g = L.glyph(ch)
            XCTAssertEqual(g.count, 7, "\(ch)")
            XCTAssertTrue(g.allSatisfy { $0 < 32 }, "\(ch)")
            if ch != " " { XCTAssertTrue(g.contains { $0 != 0 }, "\(ch)") }
        }
        XCTAssertEqual(L.glyph("a"), L.glyph("A"))
        XCTAssertEqual(L.glyph("é"), L.glyph("?"))
    }

    func testPixelCellsAndLitCells() {
        XCTAssertEqual(L.pixelCells("").columns, 0)
        XCTAssertEqual(L.pixelCells("1").columns, 5)
        XCTAssertEqual(L.pixelCells("HI").columns, 11)
        let lit = L.pixelOn("-")
        XCTAssertEqual(lit.count, 5)
        XCTAssertTrue(lit.allSatisfy { $0.y == 3 })
        let two = L.pixelOn("--")
        XCTAssertEqual(two.map(\.x).max(), 10)
        XCTAssertTrue(L.pixelOn("HIGH SCORES").allSatisfy { $0.x < L.pixelCells("HIGH SCORES").columns && $0.y < 7 })
    }
}
