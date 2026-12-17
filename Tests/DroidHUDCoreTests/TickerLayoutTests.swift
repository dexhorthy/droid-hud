import XCTest
@testable import DroidHUDCore

final class TickerLayoutTests: XCTestCase {
    typealias T = TickerLayout

    func testTrendFromStatus() {
        XCTAssertEqual(T.Trend(status: "working"), .up)
        XCTAssertEqual(T.Trend(status: "waiting"), .halt)
        XCTAssertEqual(T.Trend(status: "error"), .down)
        XCTAssertEqual(T.Trend(status: "idle"), .flat)
        XCTAssertEqual(T.Trend(status: "done"), .settled)
        XCTAssertEqual(T.Trend(status: "???"), .flat)
        XCTAssertEqual(T.Trend.allCases.sorted { $0.rank < $1.rank }.first, .halt)
    }

    func testDelta() {
        XCTAssertNil(T.delta(old: nil, new: 5))
        XCTAssertNil(T.delta(old: 5, new: nil))
        XCTAssertNil(T.delta(old: 5, new: 5))
        XCTAssertEqual(T.delta(old: 362_000, new: 374_000), 12_000)
        XCTAssertEqual(T.deltaText(12_000), "▲12.0K")
        XCTAssertEqual(T.deltaText(-820), "▼820")
        XCTAssertEqual(T.deltaText(nil), "")
        XCTAssertEqual(T.deltaText(0), "")
        let plain = T.itemWidth(symbol: "FAB", price: "12.4K", change: "+62%", advance: 6)
        let withDelta = T.itemWidth(symbol: "FAB", price: "12.4K", delta: "▲1.0K", change: "+62%", advance: 6)
        let noPrice = T.itemWidth(symbol: "FAB", price: "", change: "+62%", advance: 6)
        XCTAssertGreaterThan(withDelta, plain)
        XCTAssertLessThan(noPrice, plain)
    }

    func testBaseSymbols() {
        XCTAssertEqual(T.baseSymbol(for: "Fix auth bug"), "FAB")
        XCTAssertEqual(T.baseSymbol(for: "Refactor"), "RFCT")
        XCTAssertEqual(T.baseSymbol(for: "Add the login page for users"), "ALPU")
        XCTAssertEqual(T.baseSymbol(for: "Fix auth"), "FXAU")
        XCTAssertEqual(T.baseSymbol(for: "UI"), "UI")
        XCTAssertEqual(T.baseSymbol(for: ""), "DRD")
        XCTAssertEqual(T.baseSymbol(for: "🚀 ✨"), "DRD")
        XCTAssertEqual(T.baseSymbol(for: "the"), "THE")
    }

    func testSymbolsAreUniqueAndAtMostFourChars() {
        let items = (0..<60).map { (id: "d\($0)", title: "Fix auth bug") }
        let syms = T.symbols(for: items)
        XCTAssertEqual(syms.count, 60)
        XCTAssertEqual(Set(syms.values).count, 60)
        XCTAssertTrue(syms.values.allSatisfy { $0.count <= 4 && !$0.isEmpty })
        XCTAssertEqual(syms["d0"], "FAB")
        XCTAssertEqual(syms["d1"], "FAB2")
    }

    func testPrice() {
        XCTAssertEqual(T.price(nil), "")
        XCTAssertEqual(T.price(-3), "")
        XCTAssertEqual(T.price(0), "0")
        XCTAssertEqual(T.price(820), "820")
        XCTAssertEqual(T.price(12_400), "12.4K")
        XCTAssertEqual(T.price(240_000), "240K")
        XCTAssertEqual(T.price(1_204_000), "1.20M")
        XCTAssertEqual(T.price(250_000_000), "250M")
    }

    func testChange() {
        XCTAssertEqual(T.change(progress: 0.62, trend: .up), "+62%")
        XCTAssertEqual(T.change(progress: nil, trend: .up), "LIVE")
        XCTAssertEqual(T.change(progress: 0.4, trend: .halt), "HALT")
        XCTAssertEqual(T.change(progress: 0.4, trend: .down), "FAIL")
        XCTAssertEqual(T.change(progress: 1, trend: .settled), "CLOSE")
        XCTAssertEqual(T.change(progress: 2, trend: .up), "+100%")
        XCTAssertEqual(T.change(progress: .nan, trend: .flat), "IDLE")
    }

    func testAge() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        XCTAssertEqual(T.age(since: nil, now: now), "—")
        XCTAssertEqual(T.age(since: now.addingTimeInterval(10), now: now), "now")
        XCTAssertEqual(T.age(since: now.addingTimeInterval(-45), now: now), "45s")
        XCTAssertEqual(T.age(since: now.addingTimeInterval(-720), now: now), "12m")
        XCTAssertEqual(T.age(since: now.addingTimeInterval(-3 * 3_600), now: now), "3h")
        XCTAssertEqual(T.age(since: now.addingTimeInterval(-2 * 86_400), now: now), "2d")
    }

    func testTruncate() {
        XCTAssertEqual(T.truncate("hello", maxChars: 10), "hello")
        XCTAssertEqual(T.truncate("hello world", maxChars: 7), "hello…")
        XCTAssertEqual(T.truncate("hello", maxChars: 1), "…")
        XCTAssertEqual(T.truncate("hello", maxChars: 0), "")
    }

    func testItemWidthGrowsWithText() {
        let a = T.itemWidth(symbol: "FAB", price: "12.4K", change: "+62%", advance: 6)
        let b = T.itemWidth(symbol: "FAB2", price: "12.4K", change: "+62%", advance: 6)
        XCTAssertEqual(b - a, 6, accuracy: 1e-9)
    }

    func testEmptyTape() {
        let tape = T.Tape(widths: [], gap: 20)
        XCTAssertEqual(tape.cycle, 0)
        XCTAssertFalse(tape.scrolls(in: 100))
        XCTAssertTrue(tape.placements(offset: 50, viewport: 100).isEmpty)
        XCTAssertNil(tape.hit(x: 10, offset: 0, viewport: 100))
    }

    func testTapeThatFitsStandsStill() {
        let tape = T.Tape(widths: [50, 60], gap: 20)
        XCTAssertEqual(tape.naturalWidth, 130)
        XCTAssertFalse(tape.scrolls(in: 200))
        let p = tape.placements(offset: 999, viewport: 200)
        XCTAssertEqual(p, [.init(index: 0, x: 0, width: 50), .init(index: 1, x: 70, width: 60)])
        XCTAssertEqual(tape.hit(x: 75, offset: 999, viewport: 200), 1)
        XCTAssertNil(tape.hit(x: 55, offset: 0, viewport: 200))
    }

    func testScrollingTapeWrapsAndCoversViewport() {
        let tape = T.Tape(widths: [100, 100, 100], gap: 20)   // cycle 360
        XCTAssertTrue(tape.scrolls(in: 300))
        for offset in stride(from: -400.0, through: 1_200, by: 7) {
            let p = tape.placements(offset: offset, viewport: 300)
            XCTAssertFalse(p.isEmpty)
            // Every visible point that isn't in a gap is covered.
            for x in stride(from: 0.0, to: 300, by: 3) {
                let covered = p.contains { x >= $0.x && x < $0.x + $0.width }
                let inCycle = ((x + offset).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
                let inItem = (0..<3).contains { i in inCycle >= Double(i) * 120 && inCycle < Double(i) * 120 + 100 }
                XCTAssertEqual(covered, inItem, "offset \(offset) x \(x)")
            }
        }
        // One full cycle later the tape looks the same.
        XCTAssertEqual(tape.placements(offset: 37, viewport: 300), tape.placements(offset: 37 + 360, viewport: 300))
    }

    func testScrollingHit() {
        let tape = T.Tape(widths: [100, 100, 100], gap: 20)
        XCTAssertEqual(tape.hit(x: 10, offset: 0, viewport: 300), 0)
        XCTAssertEqual(tape.hit(x: 10, offset: 120, viewport: 300), 1)
        XCTAssertEqual(tape.hit(x: 10, offset: 360, viewport: 300), 0)
        XCTAssertNil(tape.hit(x: 105, offset: 0, viewport: 300))
        // Wrap: item 0 reappears after item 2 (cycle position 400).
        XCTAssertEqual(tape.hit(x: 100, offset: 300, viewport: 300), 0)
        XCTAssertEqual(tape.hit(x: 250, offset: 300, viewport: 300), 1)
    }

    func testTapeWithSixtyItemsDrawsOnlyVisible() {
        let tape = T.Tape(widths: Array(repeating: 120, count: 60), gap: 24)
        let p = tape.placements(offset: 5_000, viewport: 1_400)
        XCTAssertLessThanOrEqual(p.count, 12)
        XCTAssertGreaterThanOrEqual(p.count, 9)
    }

    func testClockPausesWithoutJumping() {
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        var c = T.Clock(speed: 20, start: t0)
        XCTAssertEqual(c.offset(at: t0.addingTimeInterval(2)), 40)
        c.pause(at: t0.addingTimeInterval(2))
        XCTAssertEqual(c.offset(at: t0.addingTimeInterval(10)), 40)
        c.pause(at: t0.addingTimeInterval(11))       // no-op while paused
        c.resume(at: t0.addingTimeInterval(10))
        XCTAssertEqual(c.offset(at: t0.addingTimeInterval(10)), 40)
        XCTAssertEqual(c.offset(at: t0.addingTimeInterval(11)), 60)
        XCTAssertEqual(c.offset(at: t0.addingTimeInterval(9)), 40)  // clock skew never runs backwards
    }

    func testChangedIDs() {
        let old = [T.Quote(id: "a", status: "working", tokens: 10),
                   T.Quote(id: "b", status: "idle", tokens: nil),
                   T.Quote(id: "c", status: "done", tokens: 5)]
        let new = [T.Quote(id: "a", status: "working", tokens: 12),   // price moved
                   T.Quote(id: "b", status: "waiting", tokens: nil),  // status moved
                   T.Quote(id: "d", status: "working", tokens: 1)]    // listed
        XCTAssertEqual(T.changedIDs(old: old, new: new), ["a", "b", "d"])
        XCTAssertTrue(T.changedIDs(old: new, new: new).isEmpty)
        XCTAssertTrue(T.changedIDs(old: [], new: []).isEmpty)
    }

    func testFlashSteps() {
        XCTAssertEqual(T.flashLevel(elapsed: -0.1), 0)
        XCTAssertEqual(T.flashLevel(elapsed: 0), 1)
        XCTAssertEqual(T.flashLevel(elapsed: 0.3), 0.5)
        XCTAssertEqual(T.flashLevel(elapsed: 0.5), 0.25)
        XCTAssertEqual(T.flashLevel(elapsed: 0.6), 0)
        XCTAssertEqual(T.flashLevel(elapsed: 5), 0)
    }
}
