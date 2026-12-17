import DroidHUDCore
import XCTest
@testable import DroidHUDTUI

/// A fixed demo fleet at a fixed time, so frames are reproducible.
enum Fixture {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func model(theme: String = HUDTheme.defaultTheme.id, mode: ColorMode = .truecolor) async throws -> (TopModel, FactoryClient) {
        let world = DemoWorld(seed: 7, clock: { now })
        let client = DemoTransport.client(world: world)
        let loader = SnapshotLoader(client: client)
        var model = TopModel(palette: .named(theme), colorMode: mode, isDemo: true)
        var history = ActivityHistory()
        var previous: HUDSnapshot?
        for k in 0..<20 {
            let t = now.addingTimeInterval(Double(k - 19) * 30)
            let snap = try await loader.load(includeFleet: k == 0 || k == 19, previous: previous, now: t)
            history.record(ActivitySample(snapshot: snap))
            model.apply(snapshot: snap, events: EventDiffer.diff(from: previous, to: snap), connection: .demo, history: history, now: t)
            previous = snap
        }
        return (model, client)
    }
}

final class LayoutTests: XCTestCase {
    func testSizeClasses() {
        XCTAssertEqual(TopLayout.compute(width: 160, height: 45).size, .wide)
        XCTAssertEqual(TopLayout.compute(width: 100, height: 30).size, .medium)
        XCTAssertEqual(TopLayout.compute(width: 60, height: 20).size, .narrow)
        XCTAssertEqual(TopLayout.compute(width: 30, height: 10).size, .tiny)
    }

    func testRectsStayInBoundsAndNeverOverlap() {
        for w in stride(from: 40, through: 240, by: 7) {
            for h in stride(from: 12, through: 80, by: 5) {
                for needs in [0, 1, 3, 9] {
                    let l = TopLayout.compute(width: w, height: h, needsCount: needs, workstreamCount: 3)
                    let rects = l.allRects.filter { !$0.isEmpty }
                    for r in rects {
                        XCTAssert(r.x >= 0 && r.y >= 0 && r.maxX <= w && r.maxY <= h, "\(r) outside \(w)×\(h)")
                    }
                    for (i, a) in rects.enumerated() {
                        for b in rects.dropFirst(i + 1) {
                            let overlap = a.x < b.maxX && b.x < a.maxX && a.y < b.maxY && b.y < a.maxY
                            XCTAssertFalse(overlap, "\(a) overlaps \(b) at \(w)×\(h) needs \(needs)")
                        }
                    }
                    if l.size != .tiny {
                        XCTAssertNotNil(l.panes[.needs]); XCTAssertNotNil(l.panes[.droids])
                        XCTAssertGreaterThanOrEqual(l.panes[.droids]!.height, 3, "droids pane too small at \(w)×\(h)")
                    }
                }
            }
        }
    }

    func testWideLayoutHasEverything() {
        let l = TopLayout.compute(width: 160, height: 45, needsCount: 2, workstreamCount: 3)
        XCTAssertEqual(Set(l.panes.keys), Set(TopPane.allCases))
        XCTAssertNotNil(l.activity); XCTAssertNotNil(l.credits); XCTAssertNotNil(l.detail)
        XCTAssertEqual(l.panes[.needs]!.height, 6, "two waiting droids take two lines each plus borders")
        // The body fills the screen between header and detail strip with no gaps.
        let left = l.panes[.needs]!.height + l.panes[.droids]!.height
        XCTAssertEqual(left, l.detail!.y - 1)
    }

    func testNeedsPaneIsCappedSoDroidsStayVisible() {
        let l = TopLayout.compute(width: 160, height: 45, needsCount: 40)
        XCTAssertLessThanOrEqual(l.panes[.needs]!.height, (l.detail!.y - 1) * 2 / 5)
    }

    func testZoomGivesTheFocusedPaneTheWholeBody() {
        let l = TopLayout.compute(width: 160, height: 45, zoomed: .events)
        XCTAssertEqual(Array(l.panes.keys), [.events])
        XCTAssertEqual(l.panes[.events]!.width, 160)
        XCTAssertNil(l.activity)
    }

    func testMediumDropsSidebarButKeepsSparkline() {
        let l = TopLayout.compute(width: 100, height: 34, workstreamCount: 2)
        XCTAssertNotNil(l.sparkStrip)
        XCTAssertNil(l.activity)
        XCTAssertNotNil(l.panes[.workstreams]); XCTAssertNotNil(l.panes[.events])
    }
}

final class TextAndWidgetTests: XCTestCase {
    func testWidths() {
        XCTAssertEqual(TextWidth.of("abc"), 3)
        XCTAssertEqual(TextWidth.of("日本"), 4)
        XCTAssertEqual(TextWidth.of("⚡"), 2)
        XCTAssertEqual(TextWidth.of("◆●○◌│╭"), 6)
        XCTAssertEqual(TextWidth.of("e\u{301}"), 1)
        XCTAssertEqual(TextWidth.of("🚀"), 2)
    }

    func testTruncateFitAndWrap() {
        XCTAssertEqual(TextWidth.truncate("hello world", 8), "hello w…")
        XCTAssertEqual(TextWidth.truncate("日本語テキスト", 7), "日本語…")
        XCTAssertEqual(TextWidth.fit("ab", 4), "ab  ")
        XCTAssertEqual(TextWidth.fitRight("ab", 4), "  ab")
        XCTAssertEqual(TextWidth.of(TextWidth.fit("日本語テキスト", 6)), 6)
        XCTAssertEqual(TextWidth.wrap("the quick brown fox jumps", 10), ["the quick", "brown fox", "jumps"])
        XCTAssertEqual(TextWidth.wrap("the quick brown fox jumps", 10, maxLines: 2).count, 2)
        XCTAssertEqual(TextWidth.wrap("abcdefghijkl", 5), ["abcde", "fghij", "kl"])
    }

    func testBarUsesEighthBlocks() {
        let half = Widgets.bar(0.5, width: 10)
        XCTAssertEqual(half.filled, "█████")
        XCTAssertEqual(TextWidth.of(half.filled + half.empty), 10)
        XCTAssertEqual(Widgets.bar(0.0625, width: 10).filled, "▋")
        XCTAssertEqual(Widgets.bar(2, width: 4).filled, "████")
        XCTAssertEqual(Widgets.bar(.nan, width: 4).empty, "    ")
    }

    func testColumnsChart() {
        let rows = Widgets.columns([0, 4, 8], width: 3, height: 2)
        XCTAssertEqual(rows, ["  █", " ██"])
        XCTAssertEqual(Widgets.columns([1], width: 4, height: 1).first?.count, 4)
    }

    func testSegmentsAlwaysFillTheWidth() {
        for w in 1...60 {
            for counts in [[2, 0, 1, 0], [2, 1, 1, 0], [1, 1, 1, 1], [0, 0, 0, 5], [7, 3, 0, 1]] {
                XCTAssertEqual(Widgets.segments(counts, width: w).reduce(0, +), w, "\(counts) in \(w)")
            }
        }
        XCTAssertEqual(Widgets.segments([0, 0], width: 5), [0, 0])
    }

    func testScrollKeepsSelectionVisible() {
        XCTAssertEqual(Widgets.scrollOffset(selected: 0, count: 50, visible: 10), 0)
        XCTAssertEqual(Widgets.scrollOffset(selected: 25, count: 50, visible: 10), 16)
        XCTAssertEqual(Widgets.scrollOffset(selected: 49, count: 50, visible: 10), 40)
        XCTAssertEqual(Widgets.scrollOffset(selected: 3, count: 5, visible: 10), 0)
    }

    func testSeriesCarriesValuesAcrossEmptySlices() {
        let now = Date(timeIntervalSince1970: 1000)
        var h = ActivityHistory()
        for (t, n) in [(450.0, 3), (700.0, 5)] {
            h.record(ActivitySample(date: Date(timeIntervalSince1970: t), running: n, needsInput: 0, queued: 0, idle: 0, credits: 0))
        }
        // Ten 60-second slices from t=400 to t=1000: nothing before 450, 3 until 700, then 5.
        XCTAssertEqual(Widgets.series(h, count: 10, window: 600, now: now) { Double($0.active) }, [3, 3, 3, 3, 3, 5, 5, 5, 5, 5])
        XCTAssertEqual(Widgets.series(h, count: 4, window: 100, now: now) { Double($0.active) }, [0, 0, 0, 0])
    }

    func testSparklineWidth() {
        XCTAssertEqual(Widgets.sparkline([1, 2, 3], width: 6).count, 6)
        XCTAssertEqual(Widgets.sparkline(Array(repeating: 1, count: 100), width: 6), "██████")
    }
}

final class ColorAndKeyTests: XCTestCase {
    func testAnsi256Quantization() {
        XCTAssertEqual(RGB(255, 0, 0).ansi256, 196)
        XCTAssertEqual(RGB(0, 0, 0).ansi256, 16)
        XCTAssertEqual(RGB(255, 255, 255).ansi256, 231)
        XCTAssertEqual(RGB(128, 128, 128).ansi256, 244)
        XCTAssertEqual(RGB(hex: "#7C5CFF"), RGB(124, 92, 255))
    }

    func testColorModeDetection() {
        XCTAssertEqual(ColorMode.detect(["NO_COLOR": "1", "COLORTERM": "truecolor"]), ColorMode.none)
        XCTAssertEqual(ColorMode.detect(["COLORTERM": "truecolor"]), .truecolor)
        XCTAssertEqual(ColorMode.detect(["TERM": "xterm-256color", "TERM_PROGRAM": "Apple_Terminal"]), .ansi256)
        XCTAssertEqual(ColorMode.detect(["TERM": "xterm-256color", "TERM_PROGRAM": "iTerm.app"]), .truecolor)
        XCTAssertEqual(ColorMode.detect(["TERM": "dumb"]), ColorMode.none)
    }

    func testEveryThemeHasAPalette() {
        XCTAssertEqual(TUIPalette.all.map(\.id), HUDTheme.all.map(\.id))
        XCTAssertEqual(TUIPalette.named("nope").id, HUDTheme.defaultTheme.id)
        XCTAssertEqual(TUIPalette.named("contrast").id, "contrast")
        XCTAssertEqual(TUIPalette.named("midnight").id, "factory")
        XCTAssertTrue(TUIPalette.named("paper").isLight)
    }

    func testKeyParsing() {
        var p = KeyParser()
        XCTAssertEqual(p.feed(Array("jk".utf8)), [.char("j"), .char("k")])
        XCTAssertEqual(p.feed([0x1B, 0x5B, 0x41, 0x1B, 0x5B, 0x5A]), [.up, .backTab])
        XCTAssertEqual(p.feed([0x0D, 0x09, 0x7F, 0x03]), [.enter, .tab, .backspace, .ctrl("c")])
        XCTAssertEqual(p.feed([0x1B, 0x5B, 0x35, 0x7E, 0x1B, 0x5B, 0x33, 0x7E]), [.pageUp, .delete])
        XCTAssertEqual(p.feed([0x1B, 0x4F, 0x48]), [.home])
    }

    func testSplitSequencesWaitForTheRest() {
        var p = KeyParser()
        XCTAssertEqual(p.feed([0x1B]), [])
        XCTAssertTrue(p.hasPending)
        XCTAssertEqual(p.feed([0x5B]), [])
        XCTAssertEqual(p.feed([0x42]), [.down])
        let e = Array("é".utf8)
        XCTAssertEqual(p.feed([e[0]]), [])
        XCTAssertEqual(p.feed([e[1]]), [.char("é")])
        XCTAssertEqual(p.feed([0x1B]), [])
        XCTAssertEqual(p.flush(), [.escape])
        XCTAssertFalse(p.hasPending)
    }
}
