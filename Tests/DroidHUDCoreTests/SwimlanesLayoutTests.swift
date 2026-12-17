import XCTest
@testable import DroidHUDCore

final class SwimlanesLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_768_478_400)  // 2026-01-15 12:00 UTC

    func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    func testBarRunsToNowWhenLiveAndWidensBlips() {
        let live = SwimlanesLayout.bar(id: "a", startedAt: ago(60), lastActivity: ago(10), live: true, now: now)!
        XCTAssertEqual(live.end, now)
        let done = SwimlanesLayout.bar(id: "b", startedAt: ago(60), lastActivity: ago(10), live: false, now: now)!
        XCTAssertEqual(done.end, ago(10))
        let blip = SwimlanesLayout.bar(id: "c", startedAt: ago(30), lastActivity: ago(30), live: false, now: now)!
        XCTAssertEqual(blip.end.timeIntervalSince(blip.start), 120, accuracy: 0.001)
        XCTAssertNil(SwimlanesLayout.bar(id: "d", startedAt: nil, lastActivity: nil, live: true, now: now))
        let future = SwimlanesLayout.bar(id: "e", startedAt: now.addingTimeInterval(600), lastActivity: nil, live: true, now: now)!
        XCTAssertEqual(future.start, now)
    }

    func testWindowPadsBothSidesAndHasAMinimum() {
        let bars = [SwimBar(id: "a", start: ago(120), end: now, live: true)]
        let w = SwimlanesLayout.window(bars, now: now)
        XCTAssertEqual(w.from, now.addingTimeInterval(-7200 * 1.03))
        XCTAssertEqual(w.to, now.addingTimeInterval(7200 * 0.06))
        let empty = SwimlanesLayout.window([], now: now)
        XCTAssertEqual(empty.duration, 3600 * 1.09, accuracy: 0.001)
        // The now-line sits inside the right edge.
        XCTAssertLessThan(w.x(now, width: 100), 100)
        XCTAssertGreaterThan(w.x(now, width: 100), 90)
    }

    func testXClampsAndRoundTrips() {
        let w = SwimWindow(from: ago(60), to: now)
        XCTAssertEqual(w.x(ago(30), width: 200), 100, accuracy: 0.001)
        XCTAssertEqual(w.x(ago(600), width: 200), 0)
        XCTAssertEqual(w.x(now.addingTimeInterval(600), width: 200), 200)
        XCTAssertEqual(w.date(atX: 50, width: 200), ago(45))
        XCTAssertEqual(SwimWindow(from: now, to: ago(5)).duration, 1)
    }

    func testTicksAreWholeStepsInLocalTime() {
        let w = SwimWindow(from: ago(130), to: now.addingTimeInterval(300))
        let step = SwimlanesLayout.tickStep(w, width: 400)
        XCTAssertEqual(step, 1800)  // 135 min over 400pt: 30 min ticks are about 89pt apart
        let ticks = SwimlanesLayout.ticks(w, step: 1800)
        XCTAssertEqual(ticks.first, ago(120))
        XCTAssertEqual(ticks.last, now)
        // A +5:30 zone puts ticks on local half hours, which are UTC hours and half hours shifted by 30m.
        let india = SwimlanesLayout.ticks(w, step: 3600, utcOffset: 19_800)
        XCTAssertTrue(india.allSatisfy { Int($0.timeIntervalSince1970 + 19_800) % 3600 == 0 })
        XCTAssertEqual(SwimlanesLayout.tickStep(w, width: 0), 86_400)
    }

    func testPackPutsOverlapsOnSeparateTracks() {
        let bars = [
            SwimBar(id: "a", start: ago(60), end: ago(30), live: false),
            SwimBar(id: "b", start: ago(50), end: now, live: true),
            SwimBar(id: "c", start: ago(20), end: now, live: true),
            SwimBar(id: "d", start: ago(55), end: ago(40), live: false),
        ]
        let p = SwimlanesLayout.pack(bars)
        XCTAssertEqual(p.count, 3)
        // By start: a (track 0), d (1), b (2), then c reuses track 0 once a has ended.
        XCTAssertEqual(p.tracks, [0, 2, 0, 1])
        XCTAssertEqual(SwimlanesLayout.pack([]).count, 0)
    }

    func testPackLimitedKeepsPriorityBarsWithinTrackBudget() {
        let bars = (0..<10).map { SwimBar(id: "b\($0)", start: ago(60), end: now, live: true) }  // all overlap
        let p = SwimlanesLayout.packLimited(bars, maxTracks: 3)
        XCTAssertEqual(p.kept, [0, 1, 2])
        XCTAssertEqual(p.count, 3)
        let later = [SwimBar(id: "x", start: ago(60), end: ago(40), live: false),
                     SwimBar(id: "y", start: ago(50), end: now, live: true),
                     SwimBar(id: "z", start: ago(30), end: now, live: true)]
        // z fits after x on the first track even though y already filled the budget's second track.
        XCTAssertEqual(SwimlanesLayout.packLimited(later, maxTracks: 2).kept, [0, 1, 2])
        XCTAssertEqual(SwimlanesLayout.packLimited(later, maxTracks: 0).kept, [])
    }

    func testGroupsKeepOrderAndPutUnassignedLast() {
        let items: [(String, String?)] = [("1", "web"), ("2", nil), ("3", "billing"), ("4", "web"), ("5", nil)]
        let g = SwimlanesLayout.groups(items) { $0.1 }
        XCTAssertEqual(g.map(\.key), ["web", "billing", nil])
        XCTAssertEqual(g[0].items.map(\.0), ["1", "4"])
        XCTAssertEqual(g[2].items.map(\.0), ["2", "5"])
    }

    func testVisibleRowsLeavesRoomForOverflow() {
        XCTAssertEqual(SwimlanesLayout.visibleRows(total: 5, height: 100, rowHeight: 20), 5)
        XCTAssertEqual(SwimlanesLayout.visibleRows(total: 60, height: 100, rowHeight: 20), 4)
        XCTAssertEqual(SwimlanesLayout.visibleRows(total: 0, height: 100, rowHeight: 20), 0)
        XCTAssertEqual(SwimlanesLayout.visibleRows(total: 3, height: 10, rowHeight: 20), 0)
    }

    func testDurationLabel() {
        XCTAssertEqual(SwimlanesLayout.durationLabel(20), "1m")
        XCTAssertEqual(SwimlanesLayout.durationLabel(45 * 60), "45m")
        XCTAssertEqual(SwimlanesLayout.durationLabel(3 * 3600 + 600), "3h 10m")
        XCTAssertEqual(SwimlanesLayout.durationLabel(7200), "2h")
        XCTAssertEqual(SwimlanesLayout.durationLabel(3 * 86_400), "3d")
    }
}
