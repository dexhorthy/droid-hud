import XCTest
@testable import DroidHUDCore

final class BigNumbersLayoutTests: XCTestCase {
    typealias L = BigNumbersLayout
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func e(_ id: String, _ status: String, started: TimeInterval? = nil, seen: TimeInterval? = nil,
           progress: Double? = nil, tokens: Int? = nil) -> L.Entry {
        L.Entry(id: id, status: status,
                startedAt: started.map { now.addingTimeInterval(-$0) },
                lastActivity: seen.map { now.addingTimeInterval(-$0) },
                progress: progress, tokens: tokens)
    }

    var sample: [L.Entry] {
        [e("a", "working", started: 8040, progress: 0.8, tokens: 120_000),
         e("b", "working", started: 600, progress: 0.4, tokens: 30_000),
         e("c", "waiting", seen: 720, tokens: 5_000),
         e("d", "waiting", seen: 60),
         e("e", "idle", seen: 30),
         e("f", "done", seen: 10, tokens: 1_000),
         e("g", "error", seen: 240),
         e("h", "error", seen: 3600)]
    }

    // MARK: Tally

    func testTallyCountsEveryStatusAndSumsTokens() {
        let t = L.Tally(sample)
        XCTAssertEqual(t, L.Tally(working: 2, waiting: 2, idle: 1, done: 1, error: 2, tokens: 156_000))
        XCTAssertEqual(t.value(.idle), 2, "done droids sit in the idle tile")
        XCTAssertEqual(t.value(.tokens), 156_000)
    }

    func testUnknownStatusCountsAsIdleAndNegativeTokensIgnored() {
        let t = L.Tally([e("x", "mystery", tokens: -5)])
        XCTAssertEqual(t.idle, 1)
        XCTAssertEqual(t.tokens, 0)
    }

    func testHeroFollowsUrgency() {
        XCTAssertEqual(L.Tally(working: 3, waiting: 1, error: 1).hero, .needsYou)
        XCTAssertEqual(L.Tally(working: 3, error: 1).hero, .errors)
        XCTAssertEqual(L.Tally(working: 3, idle: 9).hero, .working)
        XCTAssertEqual(L.Tally().hero, .idle)
    }

    // MARK: Formatting

    func testCompactKeepsFourSignificantCharacters() {
        XCTAssertEqual(L.compact(0).digits, "0")
        XCTAssertEqual(L.compact(987).digits + L.compact(987).unit, "987")
        func s(_ n: Int) -> String { let c = L.compact(n); return c.digits + c.unit }
        XCTAssertEqual(s(1_234), "1.23K")
        XCTAssertEqual(s(12_345), "12.3K")
        XCTAssertEqual(s(123_456), "123K")
        XCTAssertEqual(s(999_999), "1.00M", "rounding up promotes the unit")
        XCTAssertEqual(s(4_560_000), "4.56M")
        XCTAssertEqual(s(2_000_000_000), "2.00B")
        XCTAssertEqual(s(-4), "0")
        XCTAssertEqual(s(9_999), "10.0K")
        XCTAssertEqual(s(99_950), "100K")
        for n in [1, 999, 1000, 9_999, 99_950, 999_500, 12_345_678, Int(Int32.max)] {
            XCTAssertLessThanOrEqual(L.compact(n).digits.count, 4, "\(n)")
        }
    }

    func testAge() {
        XCTAssertEqual(L.age(-3), "0s")
        XCTAssertEqual(L.age(42), "42s")
        XCTAssertEqual(L.age(720), "12m")
        XCTAssertEqual(L.age(7200), "2h")
        XCTAssertEqual(L.age(8040), "2h 14m")
        XCTAssertEqual(L.age(3 * 86_400 + 5), "3d")
    }

    // MARK: Members and captions

    func testMembersAreMostUrgentFirst() {
        XCTAssertEqual(L.members(.needsYou, in: sample).map(\.id), ["c", "d"], "longest wait first")
        XCTAssertEqual(L.members(.working, in: sample).map(\.id), ["a", "b"], "closest to done first")
        XCTAssertEqual(L.members(.errors, in: sample).map(\.id), ["g", "h"], "freshest failure first")
        XCTAssertEqual(L.members(.idle, in: sample).map(\.id), ["e", "f"], "idle before done")
        XCTAssertEqual(L.members(.tokens, in: sample).map(\.id), ["a", "b", "c", "f"])
    }

    func testCaptions() {
        XCTAssertEqual(L.caption(.working, entries: sample, now: now), "60% avg · longest 2h 14m")
        XCTAssertEqual(L.caption(.needsYou, entries: sample, now: now), "Oldest 12m")
        XCTAssertEqual(L.caption(.idle, entries: sample, now: now), "1 done")
        XCTAssertEqual(L.caption(.errors, entries: sample, now: now), "Latest 4m ago")
        XCTAssertEqual(L.caption(.tokens, entries: sample, now: now), "39.0K avg · 4 droids")
    }

    func testCaptionsWithNoDroids() {
        XCTAssertEqual(L.caption(.working, entries: [], now: now), "No droids yet")
        XCTAssertEqual(L.caption(.needsYou, entries: [], now: now), "All clear")
        XCTAssertEqual(L.caption(.idle, entries: [], now: now), "None")
        XCTAssertEqual(L.caption(.errors, entries: [], now: now), "None")
        XCTAssertEqual(L.caption(.tokens, entries: [], now: now), "No usage yet")
    }

    // MARK: Tiles

    let sizes: [(L.Size, CGSize)] = [
        (.strip, CGSize(width: 900, height: 60)), (.strip, CGSize(width: 1400, height: 120)),
        (.column, CGSize(width: 220, height: 700)), (.compact, CGSize(width: 240, height: 240)),
        (.regular, CGSize(width: 420, height: 520)), (.large, CGSize(width: 800, height: 600)),
        (.large, CGSize(width: 1600, height: 1000)),
    ]

    func testTilesCoverTheContainerWithoutOverlap() {
        for tally in [L.Tally(), L.Tally(sample), L.Tally(working: 40, idle: 20, tokens: 9_000_000)] {
            for (size, box) in sizes {
                let tiles = L.tiles(in: box, size: size, tally: tally)
                XCTAssertEqual(tiles.map(\.metric), L.Metric.allCases, "fixed reading order")
                XCTAssertEqual(tiles.filter(\.isHero).map(\.metric), [tally.hero])
                let area = tiles.map { $0.rect.width * $0.rect.height }.reduce(0, +)
                XCTAssertEqual(area, box.width * box.height, accuracy: 1, "\(size)")
                for (i, a) in tiles.enumerated() {
                    XCTAssertTrue(CGRect(origin: .zero, size: box).insetBy(dx: -0.5, dy: -0.5).contains(a.rect))
                    for b in tiles[(i + 1)...] {
                        let o = a.rect.intersection(b.rect)
                        XCTAssertTrue(o.isNull || o.width * o.height < 0.5, "\(size) \(a.metric) \(b.metric)")
                    }
                }
            }
        }
    }

    func testHeroIsTheBiggestTile() {
        let tally = L.Tally(sample)
        for (size, box) in sizes {
            let tiles = L.tiles(in: box, size: size, tally: tally)
            let hero = tiles.first { $0.isHero }!
            for t in tiles where !t.isHero {
                XCTAssertGreaterThan(hero.rect.width * hero.rect.height, t.rect.width * t.rect.height, "\(size)")
                XCTAssertGreaterThanOrEqual(hero.numberSize, t.numberSize, "\(size) \(t.metric)")
            }
        }
    }

    func testFiguresFitTheirTiles() {
        let tally = L.Tally(working: 60, waiting: 12, idle: 3, error: 1, tokens: 123_456_789)
        for (size, box) in sizes {
            for t in L.tiles(in: box, size: size, tally: tally) {
                let f = L.figureText(t.metric, tally: tally)
                let chars = CGFloat(max(f.digits.count + (f.unit.isEmpty ? 0 : 1), 2))
                let pad = L.padding(size)
                XCTAssertLessThanOrEqual(chars * t.numberSize * L.digitAdvance,
                                         t.rect.width - 2 * pad - t.labelWidth + 0.5,
                                         "\(size) \(t.metric)")
                XCTAssertGreaterThanOrEqual(t.numberSize, L.minNumber)
                XCTAssertLessThanOrEqual(t.numberSize, L.maxNumber)
            }
        }
    }

    func testStripReadsLeftToRightAndHasNoPipsWhenShort() {
        let tiles = L.tiles(in: CGSize(width: 900, height: 60), size: .strip, tally: L.Tally(sample))
        XCTAssertEqual(tiles.map(\.rect.minX), tiles.map(\.rect.minX).sorted())
        XCTAssertTrue(tiles.allSatisfy { $0.rect.height == 60 })
        XCTAssertTrue(tiles.allSatisfy { !$0.showsPips })
        let tall = L.tiles(in: CGSize(width: 1400, height: 120), size: .strip, tally: L.Tally(sample))
        XCTAssertTrue(tall.allSatisfy(\.showsPips))
    }

    func testOneAndTwoDigitCountsShareASize() {
        XCTAssertEqual(L.numberSize(characters: 1, in: CGSize(width: 100, height: 300)),
                       L.numberSize(characters: 2, in: CGSize(width: 100, height: 300)))
        XCTAssertEqual(L.numberSize(characters: 2, in: .zero), L.minNumber)
        XCTAssertEqual(L.numberSize(characters: 2, in: CGSize(width: 9999, height: 9999)), L.maxNumber)
    }

    func testRulesOnlyOnSharedEdges() {
        let box = CGSize(width: 900, height: 60)
        let strip = L.tiles(in: box, size: .strip, tally: L.Tally())
        XCTAssertEqual(strip.map(\.ruleTrailing), [true, true, true, true, false])
        XCTAssertTrue(strip.allSatisfy { !$0.ruleBottom })
        let reg = CGSize(width: 420, height: 520)
        let tiles = L.tiles(in: reg, size: .regular, tally: L.Tally())
        XCTAssertEqual(tiles.filter(\.ruleTrailing).count + tiles.filter(\.ruleBottom).count, 5)
    }

    func testShortStripGoesInlineWithAReadableFigure() {
        let tiles = L.tiles(in: CGSize(width: 900, height: 60), size: .strip, tally: L.Tally(sample))
        for t in tiles {
            XCTAssertTrue(t.isInline, "\(t.metric)")
            XCTAssertGreaterThanOrEqual(t.labelWidth, 60, "room for a mono label")
            XCTAssertGreaterThanOrEqual(t.numberSize, 32, "\(t.metric) figure stays big in a 60pt strip")
        }
        XCTAssertTrue(L.tiles(in: CGSize(width: 420, height: 520), size: .regular, tally: L.Tally(sample))
            .allSatisfy { !$0.isInline && $0.labelWidth == 0 })
    }

    // MARK: Pips and segments

    func testPipRow() {
        XCTAssertEqual(L.pipRow(count: 0, width: 200).shown, 0)
        XCTAssertEqual(L.pipRow(count: 5, width: 200).shown, 5)
        let r = L.pipRow(count: 60, width: 200)
        XCTAssertEqual(r.shown + r.overflow, 60)
        XCTAssertGreaterThan(r.overflow, 0)
        XCTAssertLessThanOrEqual(CGFloat(r.shown) * 10 - 4 + 28, 200)
        XCTAssertEqual(L.pipRow(count: 3, width: 2).overflow, 3)
    }

    func testTokenSegmentsFillTheBarAndMergeSlivers() {
        let segs = L.tokenSegments(sample, width: 200)
        XCTAssertEqual(segs.first?.id, "a")
        XCTAssertEqual(segs.last.map { $0.x + $0.width } ?? 0, 200, accuracy: 0.01)
        XCTAssertEqual(segs.last?.id, nil, "1K out of 156K is a sliver at 200pt")
        let many = (0..<60).map { e("d\($0)", "working", tokens: 1000 + $0) }
        let m = L.tokenSegments(many, width: 120)
        XCTAssertLessThanOrEqual(m.count, 60)
        XCTAssertTrue(m.allSatisfy { $0.width >= 0 })
        XCTAssertEqual(m.last.map { $0.x + $0.width } ?? 0, 120, accuracy: 0.01)
        XCTAssertEqual(L.tokenSegments([], width: 100), [])
    }
}
