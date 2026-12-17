import XCTest
@testable import DroidHUDCore

final class CandlesLayoutTests: XCTestCase {
    typealias L = CandlesLayout
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func d(_ id: String, _ s: ModeStatus = .working, ws: String? = "alpha", tokens: Int? = 3_000,
           startedAgo: Double? = 600, lastAgo: Double? = 0) -> ModeDroid {
        ModeDroid(id: id, title: "Droid \(id)", status: s, workstream: ws,
                  startedAt: startedAgo.map { now.addingTimeInterval(-$0) },
                  lastActivity: lastAgo.map { now.addingTimeInterval(-$0) }, tokens: tokens)
    }

    // MARK: Symbols

    func testBaseSymbols() {
        XCTAssertEqual(L.baseSymbol("droid-hud"), "DHUD")
        XCTAssertEqual(L.baseSymbol("billing"), "BLNG")
        XCTAssertEqual(L.baseSymbol("web"), "WEB")
        XCTAssertEqual(L.baseSymbol("Mobile App Store Release Train"), "MASR")
        XCTAssertEqual(L.baseSymbol("ai"), "AIX")
        XCTAssertEqual(L.baseSymbol("v2 api"), "VAPI")
        XCTAssertEqual(L.baseSymbol("2026 ✨"), "WSX")
        XCTAssertEqual(L.baseSymbol(""), "WSX")
    }

    func testSymbolsAreUniqueLettersAndStable() {
        let names = ["web", "Web", "w-e-b", "web!", "OTC", "billing", "billing two"]
        let a = L.symbols(for: names)
        let b = L.symbols(for: names.reversed())
        XCTAssertEqual(a, b)
        XCTAssertEqual(Set(a.values).count, names.count)
        XCTAssertFalse(a.values.contains(L.unassignedSymbol))
        for s in a.values {
            XCTAssertTrue((3...4).contains(s.count), s)
            XCTAssertTrue(s.allSatisfy { $0.isASCII && $0.isUppercase }, s)
        }
        // Clashes resolve in name order: "Web" < "w-e-b" < "web" < "web!".
        XCTAssertEqual(a["Web"], "WEB")
        XCTAssertEqual(a["w-e-b"], "WEBA")
        XCTAssertEqual(a["web"], "WEBB")
        XCTAssertEqual(a["OTC"], "OTCA")
        // Many clashing names still get unique symbols.
        let many = (0..<200).map { "same \(String(repeating: "x", count: $0))" }
        XCTAssertEqual(Set(L.symbols(for: many).values).count, 200)
    }

    // MARK: Candles

    func testSpendSpreadsEvenlyOverLife() {
        let x = d("a", tokens: 3_000, startedAgo: 600)
        let b0 = now.addingTimeInterval(-600), b1 = now.addingTimeInterval(-300)
        XCTAssertEqual(L.spend(x, from: b0, to: b1, now: now), 1_500, accuracy: 1e-6)
        XCTAssertEqual(L.spend(x, from: b1, to: now, now: now), 1_500, accuracy: 1e-6)
        XCTAssertEqual(L.spend(x, from: b0.addingTimeInterval(-300), to: b0, now: now), 0)
        XCTAssertEqual(L.spend(d("n", tokens: nil), from: b0, to: now, now: now), 0)
        XCTAssertEqual(L.spend(d("z", tokens: 0), from: b0, to: now, now: now), 0)
    }

    func testFinishedDroidStopsAtLastActivityAndPointMass() {
        let done = d("a", .done, tokens: 1_000, startedAgo: 900, lastAgo: 600)
        XCTAssertEqual(L.life(done, now: now)?.end, now.addingTimeInterval(-600))
        XCTAssertEqual(L.spend(done, from: now.addingTimeInterval(-600), to: now, now: now), 0)
        // An idle droid with no start date spends everything at its last activity.
        let point = d("p", .idle, tokens: 500, startedAgo: nil, lastAgo: 100)
        XCTAssertEqual(L.spend(point, from: now.addingTimeInterval(-300), to: now, now: now), 500)
        XCTAssertEqual(L.spend(point, from: now.addingTimeInterval(-600), to: now.addingTimeInterval(-300),
                               now: now), 0)
        // Future timestamps are clamped to now.
        let future = d("f", .done, tokens: 100, startedAgo: -50, lastAgo: -100)
        XCTAssertEqual(L.life(future, now: now)?.end, now)
    }

    func testCandlesOHLC() {
        let c = L.candles([d("a", tokens: 3_000, startedAgo: 600)], now: now, count: 4)
        XCTAssertEqual(c.count, 4)
        XCTAssertEqual(c.map(\.close), [0, 0, 1_500, 1_500])
        XCTAssertEqual(c.map(\.open), [0, 0, 0, 1_500])
        XCTAssertEqual(c.first?.start, now.addingTimeInterval(-1_200))
        XCTAssertEqual(c.last?.start, now.addingTimeInterval(-300))
        XCTAssertTrue(c[0].isEmpty)
        XCTAssertTrue(c.allSatisfy(\.isUp))
        for k in c {
            XCTAssertGreaterThanOrEqual(k.high, max(k.open, k.close))
            XCTAssertLessThanOrEqual(k.low, min(k.open, k.close))
            XCTAssertGreaterThanOrEqual(k.low, 0)
        }
        XCTAssertTrue(L.candles([], now: now, count: 3).allSatisfy(\.isEmpty))
        XCTAssertEqual(L.candles([d("a")], now: now, count: 0), [])
    }

    func testFallingSpendDrawsDownCandle() {
        let fleet = [d("a", tokens: 3_000, startedAgo: 600), d("b", .done, tokens: 9_000, startedAgo: 600, lastAgo: 300)]
        let c = L.candles(fleet, now: now, count: 2)
        XCTAssertEqual(c[0].close, 10_500, accuracy: 1e-6)
        XCTAssertEqual(c[1].close, 1_500, accuracy: 1e-6)
        XCTAssertFalse(c[1].isUp)
    }

    func testCandlesConserveTokensAndAreDeterministic() {
        let fleet = ModeDroid.demo(count: 60).map { $0 }
        let a = L.candles(fleet, now: ModeDroid.demoNow, count: 48)
        let b = L.candles(fleet.reversed(), now: ModeDroid.demoNow, count: 48)
        XCTAssertEqual(a, b)
        // Every demo droid starts within 2h05m and the window is 4h, so all tokens are charted.
        let charted = a.reduce(0) { $0 + $1.close }
        let total = fleet.reduce(0) { $0 + ($1.tokens ?? 0) }
        XCTAssertEqual(charted, Double(total), accuracy: 1)
        XCTAssertGreaterThan(Set(a.map(\.isUp)).count, 1, "a varied fleet has both up and down candles")
    }

    func testHashIsStable() {
        XCTAssertEqual(L.hash("demo-01", 3, salt: 1), L.hash("demo-01", 3, salt: 1))
        XCTAssertNotEqual(L.hash("demo-01", 3, salt: 1), L.hash("demo-01", 3, salt: 2))
        XCTAssertNotEqual(L.hash("demo-01", 3, salt: 1), L.hash("demo-01", 4, salt: 1))
        for i in 0..<100 { XCTAssertTrue((0..<1).contains(L.unit(L.hash("x\(i)", i, salt: 1)))) }
    }

    // MARK: Market

    func testMarketGroupsTickersBidsAndFills() {
        let fleet = [
            d("1", ws: "web", tokens: 100), d("2", .waiting, ws: "billing", tokens: 5_000, lastAgo: 60),
            d("3", .waiting, ws: nil, tokens: 10, lastAgo: 600), d("4", .done, ws: "web", tokens: 70, lastAgo: 30),
            d("5", .done, ws: "  ", tokens: nil, lastAgo: 10), d("6", .error, ws: "web", tokens: 50_000),
        ]
        let m = L.market(fleet, now: now, candles: 6)
        XCTAssertEqual(m.tickers.map(\.symbol), ["WEB", "BLNG", "OTC"])
        XCTAssertEqual(m.measure, .tokens)
        XCTAssertEqual(m.tickers.map(\.volume), [50_170, 5_000, 10])
        XCTAssertEqual(m.tickers.last?.name, L.unassignedName)
        XCTAssertEqual(m.tickers[0].errors, 1)
        XCTAssertEqual(m.tickers[0].lead?.id, "6", "error outranks working and done")
        XCTAssertEqual(m.tickers.map { $0.candles.count }, [6, 6, 6])
        XCTAssertEqual(m.bids.map(\.id), ["3", "2"])
        XCTAssertEqual(m.bids.map(\.symbol), ["OTC", "BLNG"])
        XCTAssertEqual(m.bids.first?.waited, 600)
        XCTAssertEqual(m.waiting, 2)
        XCTAssertEqual(m.fills.map(\.id), ["5", "4"])
        XCTAssertEqual(m.fills.map(\.symbol), ["OTC", "WEB"])
        XCTAssertEqual(m.totalVolume, 55_180)
        XCTAssertEqual(m.fills.map(\.volume), [nil, 70])
        XCTAssertFalse(m.isClosed)
    }

    func testLeadingQuietBucketsAreTrimmed() {
        let young = L.market([d("a", tokens: 3_000, startedAgo: 600)], now: now, candles: 24, minCandles: 8)
        XCTAssertEqual(young.tickers[0].candles.count, 8)
        XCTAssertEqual(young.tickers[0].candles.last?.close ?? 0, 1_500, accuracy: 1e-6)
        XCTAssertEqual(young.tickers[0].candles.first?.start, now.addingTimeInterval(-2_400))
        let old = L.market([d("a", tokens: 3_000, startedAgo: 7_000)], now: now, candles: 24, minCandles: 8)
        XCTAssertEqual(old.tickers[0].candles.count, 24)
        // Nothing measurable at all (no tokens, no dates) keeps the minimum.
        let quiet = L.market([d("a", tokens: nil, startedAgo: nil, lastAgo: nil)], now: now, candles: 24, minCandles: 8)
        XCTAssertEqual(quiet.tickers[0].candles.count, 8)
        XCTAssertTrue(quiet.tickers[0].candles.allSatisfy(\.isEmpty))
        XCTAssertFalse(quiet.tickers[0].isRising)
    }

    func testEmptyAndLargeFleets() {
        let empty = L.market([], now: now, candles: 24)
        XCTAssertTrue(empty.isClosed)
        XCTAssertEqual(empty.totalVolume, 0)
        XCTAssertTrue(empty.bids.isEmpty && empty.fills.isEmpty)

        let one = L.market(ModeDroid.demo(count: 1), now: ModeDroid.demoNow, candles: 24)
        XCTAssertEqual(one.tickers.count, 1)
        XCTAssertEqual(one.tickers[0].symbol, "DHUD")

        let big = L.market(ModeDroid.demo(count: 60), now: ModeDroid.demoNow, candles: 24)
        XCTAssertEqual(big.tickers.map(\.symbol).sorted(), ["BLNG", "DHUD", "OTC", "WEB"])
        XCTAssertEqual(big.tickers.last?.symbol, "OTC")
        XCTAssertEqual(big.tickers.reduce(0) { $0 + $1.droids.count }, 60)
        XCTAssertEqual(big.waiting, ModeDroid.demo(count: 60).filter { $0.status == .waiting }.count)
        XCTAssertEqual(L.market(ModeDroid.demo(count: 60), now: ModeDroid.demoNow, candles: 24), big)
    }

    // MARK: Activity fallback

    func testMeasureIsTokensOnlyWhenSomeoneReportsUsage() {
        XCTAssertEqual(L.Measure.of([d("a", tokens: nil), d("b", tokens: 0)]), .minutes)
        XCTAssertEqual(L.Measure.of([d("a", tokens: nil), d("b", tokens: 10)]), .tokens)
        XCTAssertEqual(L.Measure.of([]), .minutes)
        XCTAssertEqual(L.Measure.minutes.axis, "MIN / 5M")
        XCTAssertEqual(L.Measure.minutes.unit, "DROID-MIN")
        XCTAssertEqual(L.Measure.tokens.axis, "TOK / 5M")
    }

    func testMinutesCountActiveTimePerBucket() {
        let working = d("w", tokens: nil, startedAgo: 3 * 3_600, lastAgo: 3_000)
        XCTAssertEqual(L.spend(working, from: now.addingTimeInterval(-300), to: now, now: now, measure: .minutes), 5)
        XCTAssertEqual(L.volume(working, now: now, measure: .minutes), 180, accuracy: 1e-9)
        // A finished droid counts from start to last activity only.
        let done = d("x", .done, tokens: nil, startedAgo: 900, lastAgo: 720)
        XCTAssertEqual(L.spend(done, from: now.addingTimeInterval(-900), to: now.addingTimeInterval(-600),
                               now: now, measure: .minutes), 3, accuracy: 1e-9)
        XCTAssertEqual(L.spend(done, from: now.addingTimeInterval(-600), to: now, now: now, measure: .minutes), 0)
        // No dates, no minutes.
        let undated = d("u", tokens: nil, startedAgo: nil, lastAgo: nil)
        XCTAssertNil(L.life(undated, now: now, measure: .minutes))
        XCTAssertEqual(L.volume(undated, now: now, measure: .minutes), 0)
    }

    func testFleetWithoutTokensTradesDroidMinutes() {
        // The shape of a real account: tokens are nil everywhere, droids started hours ago.
        let fleet = [
            d("1", tokens: nil, startedAgo: 4 * 3_600, lastAgo: 60),
            d("2", tokens: nil, startedAgo: 3 * 3_600, lastAgo: 30),
            d("3", .waiting, ws: "beta", tokens: nil, startedAgo: 2 * 3_600, lastAgo: 600),
            d("4", .done, ws: "beta", tokens: nil, startedAgo: 7_200, lastAgo: 3_600),
        ]
        let m = L.market(fleet, now: now, candles: 24)
        XCTAssertEqual(m.measure, .minutes)
        XCTAssertEqual(m.tickers.map(\.symbol), ["ALPH", "BETA"])
        XCTAssertEqual(m.tickers[0].volume, 420, accuracy: 1e-6)
        XCTAssertEqual(m.tickers[1].volume, 180, accuracy: 1e-6)
        XCTAssertEqual(m.totalVolume, 600, accuracy: 1e-6)
        XCTAssertTrue(m.tickers.allSatisfy { $0.measure == .minutes })
        // Two droids working through every bucket: 10 droid-minutes, flat.
        XCTAssertEqual(m.tickers[0].candles.count, 24)
        XCTAssertTrue(m.tickers[0].candles.allSatisfy { abs($0.close - 10) < 1e-6 && !$0.isEmpty })
        XCTAssertEqual(L.change(open: m.tickers[0].previous, close: m.tickers[0].last), "+0.0%")
        XCTAssertEqual(L.price(m.tickers[0].last, measure: m.measure), "10")
        // beta: the waiting droid all the way, plus the finished one until an hour ago.
        XCTAssertEqual(m.tickers[1].last, 5, accuracy: 1e-6)
        XCTAssertEqual(m.tickers[1].candles.first?.close ?? 0, 10, accuracy: 1e-6)
        XCTAssertEqual(m.fills.first?.volume ?? 0, 60, accuracy: 1e-6)
        XCTAssertEqual(L.fillSize(m.fills.first?.volume, measure: m.measure), "1h")

        // The demo fleet with tokens stripped still charts something on every ticker.
        let stripped = ModeDroid.demo(count: 24).map {
            ModeDroid(id: $0.id, title: $0.title, status: $0.status, workstream: $0.workstream,
                      startedAt: $0.startedAt, lastActivity: $0.lastActivity, tokens: nil)
        }
        let dm = L.market(stripped, now: ModeDroid.demoNow, candles: 24)
        XCTAssertEqual(dm.measure, .minutes)
        XCTAssertGreaterThan(dm.totalVolume, 0)
        XCTAssertTrue(dm.tickers.allSatisfy { $0.volume > 0 && $0.candles.contains { !$0.isEmpty } })
    }

    func testMinutesPrice() {
        XCTAssertEqual(L.price(0, measure: .minutes), "0")
        XCTAssertEqual(L.price(4.62, measure: .minutes), "4.6")
        XCTAssertEqual(L.price(10, measure: .minutes), "10")
        XCTAssertEqual(L.price(2_880, measure: .minutes), "2.9K")
        XCTAssertEqual(L.price(4.62, measure: .tokens), "5")
        XCTAssertEqual(L.fillSize(nil, measure: .minutes), "--")
        XCTAssertEqual(L.fillSize(42, measure: .minutes), "42m")
        XCTAssertEqual(L.fillSize(1_500, measure: .tokens), "1.5K")
    }

    // MARK: Wicks

    func testSteadyTradingHasNoWicks() {
        let steady = L.candles([d("a", tokens: 24_000, startedAgo: 7_200)], now: now, count: 12)
        for c in steady {
            XCTAssertEqual(c.high, max(c.open, c.close), accuracy: 1e-9)
            XCTAssertEqual(c.low, min(c.open, c.close), accuracy: 1e-9)
        }
    }

    func testWicksAreCappedByValueAndRange() {
        for fleet in [ModeDroid.demo(count: 12), ModeDroid.demo(count: 60)] {
            for ws in Set(fleet.map(L.groupKey)) {
                let c = L.candles(fleet.filter { L.groupKey($0) == ws }, now: ModeDroid.demoNow, count: 24)
                let traded = c.filter { max($0.open, $0.close) > 0 }
                let range = (traded.map { max($0.open, $0.close) }.max() ?? 0)
                    - (traded.map { min($0.open, $0.close) }.min() ?? 0)
                for k in c {
                    let up = k.high - max(k.open, k.close), down = min(k.open, k.close) - k.low
                    XCTAssertLessThanOrEqual(up, k.close * L.wickShare + 1e-6, ws)
                    XCTAssertLessThanOrEqual(down, k.close * L.wickShare + 1e-6, ws)
                    XCTAssertLessThanOrEqual(up, range * L.wickRangeShare + 1e-6, ws)
                    XCTAssertLessThanOrEqual(down, range * L.wickRangeShare + 1e-6, ws)
                    XCTAssertGreaterThanOrEqual(k.low, 0)
                }
            }
        }
    }

    // MARK: Ticker plan

    func testTickerPlanUsesCardsOnlyWhenAllFit() {
        let card = (width: 170.0, height: 116.0)
        // The regular preset (420x520) has room for a 2x2 grid of cards.
        XCTAssertEqual(L.tickerPlan(count: 4, width: 404, height: 253, minCard: card, gap: 8, maxColumns: 2, rowHeight: 26),
                       .cards(L.Grid(columns: 2, rows: 2, visible: 4, overflow: 0)))
        // Under the HUD's chrome (420x370) the same four go to rows, never a "+N MORE" card.
        XCTAssertEqual(L.tickerPlan(count: 4, width: 404, height: 170, minCard: card, gap: 8, maxColumns: 2, rowHeight: 26),
                       .rows(L.Fit(visible: 4, overflow: 0)))
        // A wide, short space lines the cards up in one row.
        XCTAssertEqual(L.tickerPlan(count: 4, width: 784, height: 200, minCard: card, gap: 8, maxColumns: 4, rowHeight: 26),
                       .cards(L.Grid(columns: 4, rows: 1, visible: 4, overflow: 0)))
        // Rows that don't all fit keep one line for "+N more".
        XCTAssertEqual(L.tickerPlan(count: 10, width: 200, height: 100, minCard: card, gap: 8, maxColumns: 1, rowHeight: 26),
                       .rows(L.Fit(visible: 2, overflow: 8)))
        XCTAssertEqual(L.tickerPlan(count: 0, width: 400, height: 400, minCard: card, gap: 8, maxColumns: 2, rowHeight: 26),
                       .rows(L.Fit(visible: 0, overflow: 0)))
        for n in [1, 4, 12, 60] {
            for h in stride(from: 0.0, through: 600, by: 37) {
                switch L.tickerPlan(count: n, width: 400, height: h, minCard: card, gap: 8, maxColumns: 2, rowHeight: 26) {
                case .cards(let g):
                    XCTAssertEqual(g.overflow, 0)
                    XCTAssertGreaterThanOrEqual((h - Double(g.rows - 1) * 8) / Double(g.rows), card.height - 1e-9)
                case .rows(let f):
                    XCTAssertEqual(f.visible + f.overflow, n)
                }
            }
        }
    }

    func testSideBySide() {
        XCTAssertTrue(L.sideBySide(width: 800, height: 600))
        XCTAssertTrue(L.sideBySide(width: 800, height: 450))
        XCTAssertFalse(L.sideBySide(width: 420, height: 520))
        XCTAssertFalse(L.sideBySide(width: 420, height: 370))
        XCTAssertFalse(L.sideBySide(width: 700, height: 700))
        XCTAssertFalse(L.sideBySide(width: 900, height: 200))
    }

    // MARK: Formatting

    func testPrice() {
        XCTAssertEqual(L.price(0.0), "0")
        XCTAssertEqual(L.price(820.4), "820")
        XCTAssertEqual(L.price(12_400.0), "12.4K")
        XCTAssertEqual(L.price(99_960.0), "100K")
        XCTAssertEqual(L.price(412_000.0), "412K")
        XCTAssertEqual(L.price(999_600.0), "1.00M")
        XCTAssertEqual(L.price(1_204_000.0), "1.20M")
        XCTAssertEqual(L.price(120_000_000.0), "120M")
        XCTAssertEqual(L.price(-5.0), "0")
        XCTAssertEqual(L.price(Double.nan), "0")
        XCTAssertEqual(L.price(nil as Int?), "--")
        XCTAssertEqual(L.price(1_500 as Int?), "1.5K")
    }

    func testChangeAgeAndClock() {
        XCTAssertEqual(L.change(open: 0, close: 0), "0.0%")
        XCTAssertEqual(L.change(open: 0, close: 10), "NEW")
        XCTAssertEqual(L.change(open: 200, close: 225), "+12.5%")
        XCTAssertEqual(L.change(open: 200, close: 120), "-40.0%")
        XCTAssertEqual(L.change(open: 200, close: 200), "+0.0%")
        XCTAssertEqual(L.age(2), "now")
        XCTAssertEqual(L.age(45), "45s")
        XCTAssertEqual(L.age(720), "12m")
        XCTAssertEqual(L.age(3 * 3_600 + 5), "3h")
        XCTAssertEqual(L.age(2 * 86_400), "2d")
        XCTAssertEqual(L.age(-30), "now")
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(L.clock(ModeDroid.demoNow, timeZone: utc), "12:00")
        XCTAssertEqual(L.clock(ModeDroid.demoNow.addingTimeInterval(-61), timeZone: utc), "11:58")
        XCTAssertEqual(L.clock(nil, timeZone: utc), "--:--")
    }

    // MARK: Charts and fitting

    func testRangeYAndSparkline() {
        XCTAssertEqual(L.range([]).lo, 0)
        XCTAssertEqual(L.range([]).hi, 1)
        let flat = [L.Candle(start: now, open: 0, high: 0, low: 0, close: 0)]
        let r = L.range(flat)
        XCTAssertEqual(r.lo, 0)
        XCTAssertGreaterThan(r.hi, 0)
        XCTAssertEqual(L.y(0, range: (0, 100), height: 50), 50)
        XCTAssertEqual(L.y(100, range: (0, 100), height: 50), 0)
        XCTAssertEqual(L.y(500, range: (0, 100), height: 50), 0)
        XCTAssertEqual(L.y(5, range: (5, 5), height: 50), 25)
        XCTAssertEqual(L.sparkline([]), [])
        XCTAssertEqual(L.sparkline([3, 3]), [0.5, 0.5])
        XCTAssertEqual(L.sparkline([0, 5, 10]), [0, 0.5, 1])
    }

    func testFit() {
        XCTAssertEqual(L.fit(count: 3, space: 100, item: 20), L.Fit(visible: 3, overflow: 0))
        XCTAssertEqual(L.fit(count: 5, space: 100, item: 20), L.Fit(visible: 5, overflow: 0))
        XCTAssertEqual(L.fit(count: 6, space: 100, item: 20), L.Fit(visible: 4, overflow: 2))
        XCTAssertEqual(L.fit(count: 0, space: 100, item: 20), L.Fit(visible: 0, overflow: 0))
        XCTAssertEqual(L.fit(count: 4, space: 10, item: 20), L.Fit(visible: 0, overflow: 4))
        XCTAssertEqual(L.fit(count: 4, space: 0, item: 20), L.Fit(visible: 0, overflow: 4))
        // One slot shows a row, not just a count.
        XCTAssertEqual(L.fit(count: 3, space: 30, item: 20), L.Fit(visible: 1, overflow: 2))
        XCTAssertFalse(L.showsMore(L.fit(count: 3, space: 30, item: 20), space: 30, item: 20))
        XCTAssertTrue(L.showsMore(L.fit(count: 6, space: 100, item: 20), space: 100, item: 20))
        for n in [0, 1, 12, 60] {
            for h in stride(from: 0.0, through: 400, by: 23) {
                let f = L.fit(count: n, space: h, item: 22)
                XCTAssertEqual(f.visible + f.overflow, n)
                let used = Double(f.visible + (L.showsMore(f, space: h, item: 22) ? 1 : 0)) * 22
                if n > 0 && h >= 22 { XCTAssertGreaterThan(f.visible, 0, "n=\(n) h=\(h)") }
                XCTAssertLessThanOrEqual(used, h + 1e-9, "n=\(n) h=\(h)")
            }
        }
    }

    func testGrid() {
        // Four tickers in a wide panel go 2x2 rather than one tall stack.
        XCTAssertEqual(L.grid(count: 4, width: 510, height: 540, minCellWidth: 200, minCellHeight: 110, maxColumns: 3),
                       L.Grid(columns: 2, rows: 2, visible: 4, overflow: 0))
        // A narrow column stacks them.
        XCTAssertEqual(L.grid(count: 4, width: 204, height: 400, minCellWidth: 180, minCellHeight: 80, maxColumns: 1),
                       L.Grid(columns: 1, rows: 4, visible: 4, overflow: 0))
        // One ticker takes the whole panel.
        XCTAssertEqual(L.grid(count: 1, width: 500, height: 500, minCellWidth: 200, minCellHeight: 110, maxColumns: 3),
                       L.Grid(columns: 1, rows: 1, visible: 1, overflow: 0))
        // Too many tickers keep the last cell for "+N more".
        XCTAssertEqual(L.grid(count: 20, width: 400, height: 300, minCellWidth: 200, minCellHeight: 100, maxColumns: 3),
                       L.Grid(columns: 2, rows: 3, visible: 5, overflow: 15))
        XCTAssertEqual(L.grid(count: 0, width: 400, height: 300, minCellWidth: 200, minCellHeight: 100, maxColumns: 3).visible, 0)
        XCTAssertEqual(L.grid(count: 3, width: 400, height: 50, minCellWidth: 200, minCellHeight: 100, maxColumns: 3).overflow, 3)
        for n in [1, 4, 12, 60] {
            let g = L.grid(count: n, width: 800, height: 500, minCellWidth: 180, minCellHeight: 90, maxColumns: 4)
            XCTAssertEqual(g.visible + g.overflow, n)
            XCTAssertLessThanOrEqual(g.visible + (g.overflow > 0 ? 1 : 0), g.columns * g.rows)
            XCTAssertLessThanOrEqual(Double(g.rows) * 90, 500)
            XCTAssertLessThanOrEqual(Double(g.columns) * 180, 800)
        }
    }
}
