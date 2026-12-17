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

    func testDurationLabel() {
        XCTAssertEqual(SwimlanesLayout.durationLabel(20), "1m")
        XCTAssertEqual(SwimlanesLayout.durationLabel(45 * 60), "45m")
        XCTAssertEqual(SwimlanesLayout.durationLabel(3 * 3600 + 600), "3h 10m")
        XCTAssertEqual(SwimlanesLayout.durationLabel(7200), "2h")
        XCTAssertEqual(SwimlanesLayout.durationLabel(3 * 86_400), "3d")
    }
    // MARK: Lane list

    func d(_ id: String, _ s: ModeStatus, ws: String? = nil, start: Double? = nil, last: Double? = nil) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, workstream: ws, startedAt: start.map(ago), lastActivity: last.map(ago))
    }

    func testRecentWindowEndsAtNow() {
        let w = SwimlanesLayout.recent(now: now)
        XCTAssertEqual(w.to, now)
        XCTAssertEqual(w.duration, 3 * 3600)
    }

    func testSpanShowsWhereMostLanesBeganAndIgnoresOneOutlier() {
        XCTAssertEqual(SwimlanesLayout.span([], now: now), 3 * 3600)
        // The live fleet: eleven droids started 3h26m ago, one reviewer 15h ago.
        let batch = (0..<11).map { d("w\($0)", .working, start: 206) } + [d("r", .working, start: 945)]
        XCTAssertEqual(SwimlanesLayout.span(batch, now: now), 6 * 3600)
        XCTAssertEqual(SwimlanesLayout.span([d("a", .working, start: 20), d("b", .working, start: 50)], now: now), 3600)
        XCTAssertEqual(SwimlanesLayout.span([d("a", .working, start: 60 * 24 * 5)], now: now), 24 * 3600)
    }

    func testSectionsPutNeedsYouFirstThenErrorsThenBusiest() {
        let list = [d("w1", .working, ws: "web", start: 30), d("w2", .working, ws: "web", start: 90),
                    d("x", .error, ws: "ops", start: 10), d("n", .working, start: 5), d("n2", .working, start: 6),
                    d("a", .waiting, ws: "web", last: 2), d("b", .waiting, ws: "ops", last: 9),
                    d("i", .idle, ws: "web"), d("q", .idle, ws: "docs"), d("f", .done, ws: "docs")]
        let s = SwimlanesLayout.sections(list)
        XCTAssertEqual(s.map(\.name), ["Needs you", "ops", "web", SwimlanesLayout.noWorkstream])
        XCTAssertEqual(s[0].droids.map(\.id), ["b", "a"])  // longest wait first
        XCTAssertEqual(s[2].droids.map(\.id), ["w2", "w1"])  // longest running first
        XCTAssertEqual(s[2].resting, 1)
        XCTAssertFalse(s.flatMap(\.droids).contains { $0.status == .idle || $0.status == .done })
        XCTAssertEqual(SwimlanesLayout.quiet(list), [.init(name: "docs", resting: 2)])
    }

    func testRowsHideFromTheBottomAndNeverOrphanAHeader() {
        let sections = SwimlanesLayout.sections((0..<3).map { d("a\($0)", .waiting, last: Double($0)) }
            + (0..<4).map { d("w\($0)", .working, ws: "hud", start: Double($0)) })
        // Header 24, lanes 37: the needs-you block (24 + 3 × 37 = 135), then one hud lane needs 61.
        let rows = SwimlanesLayout.rows(sections, height: 190, header: 24) { _ in 37 }
        XCTAssertEqual(rows, [.header(0), .lane("a2"), .lane("a1"), .lane("a0")])
        let more = SwimlanesLayout.rows(sections, height: 200, header: 24) { _ in 37 }
        XCTAssertEqual(more.suffix(2), [.header(1), .lane("w3")])  // longest running first
    }

    func testQuietRowsOnlyOnceEveryLaneShows() {
        let list = [d("w", .working, ws: "hud", start: 5), d("i", .idle, ws: "hud"),
                    d("q1", .idle, ws: "docs"), d("q2", .idle, ws: "docs"), d("q3", .done, ws: "ops")]
        let sections = SwimlanesLayout.sections(list), quiet = SwimlanesLayout.quiet(list)
        let roomy = SwimlanesLayout.fit(sections, quiet: quiet, height: 400, header: 24, quietHeight: 22, footer: 32) { _ in 37 }
        XCTAssertEqual(roomy.rows, [.header(0), .lane("w"), .quiet(0), .quiet(1)])
        XCTAssertFalse(roomy.hasFooter)  // every resting droid has its number beside its workstream
        // 24 + 37 + 22 = 83: one quiet row folds, so the bottom line shows and its 32pt are held back.
        let tight = SwimlanesLayout.fit(sections, quiet: quiet, height: 100, header: 24, quietHeight: 22, footer: 32) { _ in 37 }
        XCTAssertEqual(tight.rows, [.header(0), .lane("w")])
        XCTAssertEqual(tight.resting, 3)
        XCTAssertEqual(SwimlanesLayout.footerParts(hidden: tight.hidden, resting: tight.resting,
                                                   labelledElsewhere: tight.labelled).map(\.text), ["3 more resting"])
    }

    /// No lane is hidden while the room left over would hold it (and its header, when it starts a block).
    func testNoLaneHiddenWhileItFits() {
        let all = ModeDroid.demo(count: 60)
        let sections = SwimlanesLayout.sections(all), quiet = SwimlanesLayout.quiet(all)
        func cost(_ x: ModeDroid) -> Double { x.id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 3 == 0 ? 54 : 37 }
        for h in stride(from: 80.0, through: 900, by: 11) {
            let f = SwimlanesLayout.fit(sections, quiet: quiet, height: h, header: 24, quietHeight: 22, footer: 32, lane: cost)
            guard let next = f.hidden.first else { continue }
            var used = 0.0
            for r in f.rows {
                switch r {
                case .header: used += 24
                case .lane(let id): used += cost(all.first { $0.id == id }!)
                case .quiet: used += 22
                }
            }
            let startsBlock = sections.contains { $0.droids.first?.id == next.id }
            XCTAssertGreaterThan(used + cost(next) + (startsBlock ? 24 : 0), h - 32, "h=\(h)")
        }
    }

    func testFooterCountsByKindAndShortens() {
        let hidden = [d("x", .error), d("w", .working), d("w2", .working), d("a", .waiting)]
        let full = SwimlanesLayout.footerParts(hidden: hidden, resting: 14, labelledElsewhere: false)
        XCTAssertEqual(full.map(\.text), ["1 more need you", "1 more error", "2 more running", "14 resting"])
        XCTAssertEqual(full.map(\.status), [.waiting, .error, .working, .idle])
        XCTAssertEqual(SwimlanesLayout.footerParts(hidden: hidden, resting: 14, labelledElsewhere: true, level: 1).map(\.text),
                       ["+1 need you", "+1 error", "+2 running", "14 resting"])
        XCTAssertEqual(SwimlanesLayout.footerParts(hidden: [], resting: 0, labelledElsewhere: true, level: 2).count, 0)
    }

    func testEveryDroidIsShownOrCountedAt0_1_12_60() {
        for n in [0, 1, 12, 60] {
            let all = ModeDroid.demo(count: n)
            let sections = SwimlanesLayout.sections(all), quiet = SwimlanesLayout.quiet(all)
            for h in [60.0, 240, 520, 900] {
                let f = SwimlanesLayout.fit(sections, quiet: quiet, height: h, header: 24, quietHeight: 22, footer: 32) { _ in 37 }
                let lanes = f.rows.filter { if case .lane = $0 { return true }; return false }.count
                var labelled = 0
                for r in f.rows {
                    if case .header(let i) = r { labelled += sections[i].resting }
                    if case .quiet(let q) = r { labelled += quiet[q].resting }
                }
                XCTAssertEqual(lanes + f.hidden.count + labelled + f.resting, n, "n=\(n) h=\(h)")
            }
        }
    }
}
