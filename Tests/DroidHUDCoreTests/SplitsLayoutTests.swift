import DroidHUDCore
import XCTest

final class SplitsLayoutTests: XCTestCase {
    typealias L = SplitsLayout
    let now = Date(timeIntervalSince1970: 1_000_000)

    func entry(_ id: String, _ status: L.Status, started: Double?, last: Double? = nil, title: String? = nil) -> L.Entry {
        L.Entry(id: id, title: title ?? id, status: status,
                startedAt: started.map { now.addingTimeInterval(-$0) },
                lastActivity: last.map { now.addingTimeInterval(-$0) })
    }

    func testTimeStopsForFinishedPausedAndReset() {
        XCTAssertEqual(L.time(entry("a", .working, started: 100), now: now), 100)
        XCTAssertEqual(L.time(entry("b", .done, started: 100, last: 40), now: now), 60)
        XCTAssertEqual(L.time(entry("c", .waiting, started: 100, last: 70), now: now), 30)
        XCTAssertEqual(L.time(entry("d", .error, started: 100, last: 10), now: now), 90)
        XCTAssertNil(L.time(entry("e", .idle, started: 100), now: now))
        XCTAssertNil(L.time(entry("f", .working, started: nil), now: now))
    }

    func testPersonalBestIsMedianOfFinishedOrElseOfAllTimed() {
        let done = [entry("a", .done, started: 100, last: 90), entry("b", .done, started: 100, last: 70),
                    entry("c", .done, started: 100, last: 40), entry("w", .working, started: 1000)]
        XCTAssertEqual(L.personalBest(done, now: now), 30)
        let live = [entry("a", .working, started: 100), entry("b", .working, started: 300)]
        XCTAssertEqual(L.personalBest(live, now: now), 200)
        XCTAssertNil(L.personalBest([entry("i", .idle, started: 5)], now: now))
        XCTAssertNil(L.personalBest([], now: now))
    }

    func testGoldNeedsAFinishedSegmentWellUnderPB() {
        let es = [entry("fast", .done, started: 100, last: 90),    // 10s
                  entry("mid", .done, started: 100, last: 60),     // 40s
                  entry("slow", .done, started: 100, last: 0),     // 100s
                  entry("live", .working, started: 5)]             // 5s but running
        let segs = L.segments(es, now: now)
        let byID = Dictionary(uniqueKeysWithValues: segs.map { ($0.entry.id, $0) })
        XCTAssertTrue(byID["fast"]!.isGold)
        XCTAssertFalse(byID["mid"]!.isGold)       // equals PB
        XCTAssertFalse(byID["slow"]!.isGold)
        XCTAssertFalse(byID["live"]!.isGold)
        XCTAssertEqual(byID["fast"]!.delta, -30)
        XCTAssertEqual(byID["slow"]!.delta, 60)
        XCTAssertEqual(L.timeSave(segs), 30)
    }

    func testRunOrder() {
        let es = [entry("idle", .idle, started: 50),
                  entry("late", .working, started: 20),
                  entry("wait", .waiting, started: 80, last: 30),
                  entry("d2", .done, started: 300, last: 10),
                  entry("d1", .done, started: 300, last: 200)]
        XCTAssertEqual(L.segments(es, now: now).map(\.entry.id), ["d1", "d2", "wait", "late", "idle"])
    }

    func testCurrentPrefersNeedsYouThenRunningThenLastSplit() {
        let a = L.segments([entry("d", .done, started: 9, last: 5), entry("r", .working, started: 3),
                            entry("w", .waiting, started: 1, last: 0)], now: now)
        XCTAssertEqual(a[L.currentIndex(a)!].entry.id, "w")
        let b = L.segments([entry("d", .done, started: 9, last: 5), entry("r", .working, started: 3)], now: now)
        XCTAssertEqual(b[L.currentIndex(b)!].entry.id, "r")
        let c = L.segments([entry("d1", .done, started: 9, last: 5), entry("d2", .done, started: 9, last: 1),
                            entry("i", .idle, started: nil)], now: now)
        XCTAssertEqual(c[L.currentIndex(c)!].entry.id, "d2")
        XCTAssertNil(L.currentIndex([]))
    }

    func testTimerRunsPausesAndFinishes() {
        XCTAssertNil(L.timer([], now: now))
        let running = L.timer([entry("a", .working, started: 600), entry("b", .done, started: 100, last: 50)], now: now)
        XCTAssertEqual(running, L.Timer(seconds: 600, paused: false, finished: false))
        let paused = L.timer([entry("a", .working, started: 600), entry("w", .waiting, started: 300, last: 120),
                              entry("v", .waiting, started: 300, last: 60)], now: now)
        XCTAssertEqual(paused, L.Timer(seconds: 480, paused: true, finished: false))
        let done = L.timer([entry("a", .done, started: 600, last: 100), entry("b", .done, started: 300, last: 200)], now: now)
        XCTAssertEqual(done, L.Timer(seconds: 500, paused: false, finished: true))
    }

    func testClockFormatting() {
        XCTAssertEqual(L.clock(0), "0.0")
        XCTAssertEqual(L.clock(5.27), "5.2")
        XCTAssertEqual(L.clock(65.2), "1:05.2")
        XCTAssertEqual(L.clock(754.5), "12:34.5")
        XCTAssertEqual(L.clock(3723.4), "1:02:03.4")
        XCTAssertEqual(L.clock(3723.4, tenths: false), "1:02:03")
        XCTAssertEqual(L.clock(-4), "0.0")
        XCTAssertEqual(L.segmentTime(42), "0:42")
        XCTAssertEqual(L.segmentTime(3723), "1:02:03")
        XCTAssertEqual(L.segmentTime(nil), "—")
    }

    func testDeltaFormatting() {
        XCTAssertEqual(L.deltaText(-12.34), "−12.3")
        XCTAssertEqual(L.deltaText(12.34), "+12.3")
        XCTAssertEqual(L.deltaText(0), "+0.0")
        XCTAssertEqual(L.deltaText(-83), "−1:23")
        XCTAssertEqual(L.deltaText(3723), "+1:02:03")
        XCTAssertEqual(L.deltaText(nil), "")
    }

    func testWindowKeepsCurrentInViewWithHistory() {
        XCTAssertEqual(L.window(count: 0, current: nil, capacity: 5, before: 2), 0..<0)
        XCTAssertEqual(L.window(count: 4, current: 3, capacity: 5, before: 2), 0..<4)
        XCTAssertEqual(L.window(count: 20, current: 10, capacity: 5, before: 2), 8..<13)
        XCTAssertEqual(L.window(count: 20, current: 1, capacity: 5, before: 2), 0..<5)
        XCTAssertEqual(L.window(count: 20, current: 19, capacity: 5, before: 2), 15..<20)
        XCTAssertEqual(L.window(count: 20, current: 10, capacity: 1, before: 2), 10..<11)
        XCTAssertEqual(L.window(count: 20, current: 10, capacity: 0, before: 2), 0..<0)
    }

    func testTally() {
        let segs = L.segments([entry("f", .done, started: 100, last: 95), entry("s", .done, started: 100, last: 0),
                               entry("m", .done, started: 100, last: 50),
                               entry("w", .waiting, started: 9, last: 1), entry("r", .working, started: 3),
                               entry("i", .idle, started: nil)], now: now)
        XCTAssertEqual(L.tally(segs), L.Tally(splits: 3, golds: 1, live: 1, waiting: 1, total: 6))
    }
}
