import XCTest
@testable import DroidHUDCore

final class TickerLayoutTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func droid(_ id: String, _ status: ModeStatus = .working, ws: String? = "Payments", tokens: Int? = 1_000,
               title: String? = nil, activeAgo: Double = 60) -> ModeDroid {
        ModeDroid(id: id, title: title ?? "Droid \(id)", status: status, workstream: ws,
                  startedAt: t0.addingTimeInterval(-3_600), lastActivity: t0.addingTimeInterval(-activeAgo), tokens: tokens)
    }

    // MARK: History

    func testSpendInterpolatesBetweenReadings() {
        let h = TokenHistory()
        h.record([droid("a", tokens: 1_000)], at: t0)
        h.record([droid("a", tokens: 7_000)], at: t0.addingTimeInterval(60))
        XCTAssertEqual(h.spend(["a"], from: t0, to: t0.addingTimeInterval(60)) ?? -1, 6_000, accuracy: 1e-6)
        XCTAssertEqual(h.spend(["a"], from: t0.addingTimeInterval(30), to: t0.addingTimeInterval(90)) ?? -1, 3_000, accuracy: 1e-6)
        XCTAssertNil(h.spend(["a"], from: t0.addingTimeInterval(61), to: t0.addingTimeInterval(120)), "no readings cover that window")
        XCTAssertNil(h.spend(["b"], from: t0, to: t0.addingTimeInterval(60)))
    }

    func testOneReadingIsNotAPrice() {
        let h = TokenHistory()
        h.record([droid("a")], at: t0)
        XCTAssertNil(h.measuredSince(["a"]))
        XCTAssertNil(TickerLayout.price(["a"], history: h, now: t0))
        XCTAssertEqual(TickerLayout.spark(["a"], history: h, now: t0), [])
    }

    func testRecordingTheSameSnapshotTwiceIsHarmless() {
        let h = TokenHistory()
        h.record([droid("a", tokens: 0)], at: t0)
        h.record([droid("a", tokens: 600)], at: t0.addingTimeInterval(60))
        h.record([droid("a", tokens: 600)], at: t0.addingTimeInterval(60))
        XCTAssertEqual(TickerLayout.price(["a"], history: h, now: t0.addingTimeInterval(60)) ?? -1, 600, accuracy: 1e-6)
    }

    func testTimeGoingBackwardsOrUsageDroppingRestarts() {
        let h = TokenHistory()
        h.record([droid("a", tokens: 0)], at: t0)
        h.record([droid("a", tokens: 600)], at: t0.addingTimeInterval(60))
        h.record([droid("a", tokens: 100)], at: t0.addingTimeInterval(120))
        XCTAssertNil(h.measuredSince(["a"]), "a reset leaves one reading")
        h.record([droid("a", tokens: 50)], at: t0.addingTimeInterval(-500))
        XCTAssertNil(h.measuredSince(["a"]))
        XCTAssertEqual(h.droidCount, 1)
    }

    func testOldReadingsArePrunedButKeepABaseline() {
        let h = TokenHistory()
        for m in 0...60 { h.record([droid("a", tokens: m * 100)], at: t0.addingTimeInterval(Double(m) * 60)) }
        let now = t0.addingTimeInterval(3_600)
        let since = h.measuredSince(["a"])!
        XCTAssertLessThan(since, now.addingTimeInterval(-TokenHistory.keep))
        XCTAssertGreaterThan(since, now.addingTimeInterval(-TokenHistory.keep - 61))
        // A droid not seen for the whole window is forgotten.
        h.record([droid("b")], at: now.addingTimeInterval(TokenHistory.keep + 1))
        XCTAssertNil(h.measuredSince(["a"]))
    }

    // MARK: Price and sparkline

    func testPriceIsTokensPerMinuteOverTheLastFiveMinutes() {
        let h = TokenHistory()
        // 1,000 tokens a minute for 10 minutes, then 4,000 a minute for 5.
        var tokens = 0
        for m in 0...15 {
            h.record([droid("a", tokens: tokens)], at: t0.addingTimeInterval(Double(m) * 60))
            tokens += m < 10 ? 1_000 : 4_000
        }
        XCTAssertEqual(TickerLayout.price(["a"], history: h, now: t0.addingTimeInterval(15 * 60)) ?? -1, 4_000, accuracy: 1e-6)
        // With only two minutes watched, the price covers those two.
        XCTAssertEqual(TickerLayout.price(["a"], history: h, now: t0.addingTimeInterval(2 * 60)) ?? -1, 1_000, accuracy: 1e-6)
        XCTAssertNil(TickerLayout.price(["a"], history: h, now: t0.addingTimeInterval(20)), "under 30 s of measurement")
    }

    func testSparkIsBlankBeforeWatchingBegan() {
        let h = TokenHistory()
        for m in 0...5 { h.record([droid("a", tokens: m * 500)], at: t0.addingTimeInterval(Double(m) * 60)) }
        let s = TickerLayout.spark(["a"], history: h, now: t0.addingTimeInterval(5 * 60))
        XCTAssertEqual(s.count, TickerLayout.sparkMinutes)
        XCTAssertEqual(s.prefix(25).compactMap { $0 }, [])
        XCTAssertEqual(s.suffix(5).map { $0 ?? -1 }, [500, 500, 500, 500, 500])
    }

    // MARK: Rows

    func testRowsGroupByWorkstreamAndOrderByUrgencyThenPrice() {
        let h = TokenHistory()
        let a = [droid("p1", ws: "Payments", tokens: 0), droid("p2", ws: "Payments", tokens: 0),
                 droid("d1", ws: "Docs", tokens: 0), droid("m1", .waiting, ws: "Mobile", tokens: 0),
                 droid("s1", .error, ws: "Search", tokens: 0), droid("r1", .idle, ws: "Reliability", tokens: 0, activeAgo: 900),
                 droid("x1", .idle, ws: nil, tokens: 0, activeAgo: 60), droid("o1", ws: nil, tokens: 0, title: "Payments")]
        h.record(a, at: t0)
        let b = a.map { d in droid(d.id, d.status, ws: d.workstream, tokens: d.id == "d1" ? 9_000 : 3_000, title: d.title,
                                   activeAgo: d.status == .idle ? (d.id == "r1" ? 900 : 60) : 60) }
        h.record(b, at: t0.addingTimeInterval(60))
        let rows = TickerLayout.rows(b, history: h, now: t0.addingTimeInterval(60))
        XCTAssertEqual(rows.map(\.id), ["Mobile", "Search", "Docs", "Payments", "Reliability", TickerLayout.otherName],
                       "the catch-all row comes last within its state")
        XCTAssertEqual(rows.map(\.state), [.halt, .error, .trading, .trading, .idle, .idle])
        let pay = rows.first { $0.id == "Payments" }!
        XCTAssertEqual(pay.droidIDs, ["o1", "p1", "p2"], "the orchestrator named after a workstream joins its row")
        XCTAssertEqual(pay.price ?? -1, 9_000, accuracy: 1e-6)
        XCTAssertEqual(pay.working, 3)
        XCTAssertNil(rows.last?.price, "idle rows have no price")
        XCTAssertEqual(rows.last?.spark, [])
    }

    func testDetailWords() {
        let now = t0
        var r = TickerLayout.Row(id: "W", state: .halt, droidIDs: ["a"], working: 2, waiting: 1, errors: 0, price: nil,
                                 spark: [], waitedSince: now.addingTimeInterval(-240), lastActivity: now)
        XCTAssertEqual(TickerLayout.detail(r, now: now), "HALT · waiting 4m")
        r.waiting = 2
        XCTAssertEqual(TickerLayout.detail(r, now: now), "HALT · 2 waiting 4m")
        r.state = .error; r.errors = 1
        XCTAssertEqual(TickerLayout.detail(r, now: now), "1 error")
        r.state = .trading
        XCTAssertEqual(TickerLayout.detail(r, now: now), "2 working")
        r.state = .idle; r.lastActivity = now.addingTimeInterval(-7_200)
        XCTAssertEqual(TickerLayout.detail(r, now: now), "2h")
    }

    func testCalmFleetHasNoZeros() {
        let rows = TickerLayout.rows([droid("a", .idle), droid("b", .idle, ws: "Docs")], history: TokenHistory(), now: t0)
        XCTAssertTrue(rows.allSatisfy { $0.state == .idle && $0.price == nil })
        XCTAssertTrue(rows.allSatisfy { !TickerLayout.detail($0, now: t0).contains("0 ") })
        XCTAssertEqual(TickerLayout.rows([], history: TokenHistory(), now: t0), [])
    }

    func testPriceFormat() {
        XCTAssertEqual(TickerLayout.price(820), "820")
        XCTAssertEqual(TickerLayout.price(12_400), "12.4K")
        XCTAssertEqual(TickerLayout.price(312_000), "312K")
        XCTAssertEqual(TickerLayout.price(1_200_000), "1.20M")
        XCTAssertEqual(TickerLayout.price(-5), "0")
    }

    func testSixtyDroidsStayQuick() {
        let h = TokenHistory()
        let ws: [String?] = ["A", "B", "C", "D", "E", "F", nil]
        let start = Date()
        for k in 0..<40 {
            let droids: [ModeDroid] = (0..<60).map { (i: Int) -> ModeDroid in
                let status: ModeStatus = i % 9 == 0 ? .idle : .working
                let tokens: Int = k * (i + 1) * 100
                return droid("d\(i)", status, ws: ws[i % ws.count], tokens: tokens)
            }
            h.record(droids, at: t0.addingTimeInterval(Double(k) * 15))
            _ = TickerLayout.rows(droids, history: h, now: t0.addingTimeInterval(Double(k) * 15))
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    // MARK: Tape

    func testTapeThatFitsStandsStill() {
        let tape = TickerLayout.Tape(widths: [40, 60], gap: 10)
        XCTAssertFalse(tape.scrolls(in: 200))
        XCTAssertEqual(tape.placements(offset: 999, viewport: 200).map(\.x), [0, 50])
    }

    func testScrollingTapeWrapsAndHits() {
        let tape = TickerLayout.Tape(widths: [100, 100, 100], gap: 20)
        XCTAssertTrue(tape.scrolls(in: 150))
        let p = tape.placements(offset: 350, viewport: 150)
        XCTAssertFalse(p.isEmpty)
        XCTAssertTrue(p.allSatisfy { $0.x + $0.width > 0 && $0.x < 150 })
        XCTAssertEqual(tape.hit(x: 5, offset: 0, viewport: 150), 0)
        XCTAssertNil(tape.hit(x: 105, offset: 0, viewport: 150))
    }

    func testClockPausesWithoutJumping() {
        var c = TickerLayout.Clock(speed: 10, start: t0)
        XCTAssertEqual(c.offset(at: t0.addingTimeInterval(2)), 20)
        c.pause(at: t0.addingTimeInterval(2))
        XCTAssertEqual(c.offset(at: t0.addingTimeInterval(10)), 20)
        c.resume(at: t0.addingTimeInterval(10))
        XCTAssertEqual(c.offset(at: t0.addingTimeInterval(11)), 30)
    }
}
