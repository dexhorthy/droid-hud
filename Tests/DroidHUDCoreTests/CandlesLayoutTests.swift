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
        XCTAssertEqual(m.tickers.map(\.tokens), [50_170, 5_000, 10])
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
        XCTAssertEqual(m.totalTokens, 55_180)
        XCTAssertFalse(m.isClosed)
    }

    func testLeadingQuietBucketsAreTrimmed() {
        let young = L.market([d("a", tokens: 3_000, startedAgo: 600)], now: now, candles: 24, minCandles: 8)
        XCTAssertEqual(young.tickers[0].candles.count, 8)
        XCTAssertEqual(young.tickers[0].candles.last?.close ?? 0, 1_500, accuracy: 1e-6)
        XCTAssertEqual(young.tickers[0].candles.first?.start, now.addingTimeInterval(-2_400))
        let old = L.market([d("a", tokens: 3_000, startedAgo: 7_000)], now: now, candles: 24, minCandles: 8)
        XCTAssertEqual(old.tickers[0].candles.count, 24)
        // No usage at all keeps the minimum.
        let quiet = L.market([d("a", tokens: nil)], now: now, candles: 24, minCandles: 8)
        XCTAssertEqual(quiet.tickers[0].candles.count, 8)
        XCTAssertTrue(quiet.tickers[0].candles.allSatisfy(\.isEmpty))
        XCTAssertFalse(quiet.tickers[0].isRising)
    }

    func testEmptyAndLargeFleets() {
        let empty = L.market([], now: now, candles: 24)
        XCTAssertTrue(empty.isClosed)
        XCTAssertEqual(empty.totalTokens, 0)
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
        for n in [0, 1, 12, 60] {
            for h in stride(from: 0.0, through: 400, by: 23) {
                let f = L.fit(count: n, space: h, item: 22)
                XCTAssertEqual(f.visible + f.overflow, n)
                // The "+N more" row is only drawn when at least one row fits.
                let used = Double(f.visible + (f.overflow > 0 && h >= 22 ? 1 : 0)) * 22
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
