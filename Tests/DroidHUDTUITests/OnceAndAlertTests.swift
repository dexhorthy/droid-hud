import DroidHUDCore
import XCTest
@testable import DroidHUDTUI

final class OnceAndAlertTests: XCTestCase {
    func render(_ m: TopModel, _ w: Int, _ h: Int) -> ScreenBuffer {
        TopRenderer(model: m, width: w, height: h, now: Fixture.now).render()
    }

    func testHeaderDropsWholeChipsAndKeepsNeedsYouLongest() async throws {
        let (m, _) = try await Fixture.model()
        let chip = #"((◆|◇) \d+ needs? you|● \d+ running|◷ \d+ quiet|◌ \d+ queued|○ \d+ idle|▣ \d+ workstreams|◈ \S+ cr|▲ \S+/h)"#
        let pattern = try NSRegularExpression(pattern: #"^ ◢◤ DROID HUD( {3}"# + chip + "( {2}" + chip + ")*)?$")
        for w in stride(from: 40, through: 200, by: 3) {
            let header = render(m, w, 30).plainLines[0]
            guard let cut = header.range(of: "◆ DEMO") else { return XCTFail("no connection chip at \(w): \(header)") }
            var left = String(header[..<cut.lowerBound])
            while left.last == " " { left.removeLast() }
            let range = NSRange(left.startIndex..., in: left)
            XCTAssertNotNil(pattern.firstMatch(in: left, range: range), "partial chip at width \(w): «\(left)»")
            if w >= 60 { XCTAssertTrue(left.contains("need"), "needs-you chip dropped at \(w): \(left)") }
        }
    }

    func testPrintedLinesWithoutColorHaveNoEscapesOrTrailingSpaces() async throws {
        var (m, _) = try await Fixture.model(mode: .none)
        m.colorMode = .none
        let lines = render(m, 100, 30).lines(mode: .none)
        XCTAssertEqual(lines.count, 30)
        for l in lines {
            XCTAssertFalse(l.contains("\u{1B}"))
            XCTAssertNotEqual(l.last, " ")
        }
        XCTAssertTrue(lines.joined().contains("NEEDS YOU"))
    }

    func testPrintedLinesIn256ColorsUseOnlyPaletteCodes() async throws {
        let (m, _) = try await Fixture.model(mode: .ansi256)
        let lines = render(m, 120, 30).lines(mode: .ansi256)
        XCTAssertEqual(lines.count, 30)
        XCTAssertTrue(lines.allSatisfy { $0.hasSuffix("\u{1B}[0m") && !$0.contains("[2J") && !$0.contains("H\u{1B}") })
        XCTAssertFalse(lines.joined().contains("38;2;"))
        XCTAssertTrue(lines.joined().contains("38;5;"))
    }

    func testMonoWorkstreamBarsUseDistinctShapes() async throws {
        let (m, _) = try await Fixture.model(mode: .none)
        var mono = m
        mono.colorMode = .none
        let text = render(mono, 160, 45).plainText
        let bars = text.split(separator: "\n").filter { $0.contains("█") || $0.contains("▓") || $0.contains("▒") }
        XCTAssertFalse(bars.isEmpty)
        let progress = m.snapshot.workstreams.map { m.snapshot.workstreamProgress()[$0.id] }
        if progress.contains(where: { ($0?.working ?? 0) > 0 }) { XCTAssertTrue(text.contains("▓"), text) }
    }

    func testNewWaitingDroidRaisesOneAlertButReplaysAndFirstLoadDoNot() async throws {
        var (m, _) = try await Fixture.model()
        XCTAssertFalse(m.waitingIds.isEmpty)
        let base = m.alertCount
        let someone = m.waitingIds.first!
        m.waitingIds.remove(someone)

        // A snapshot from long ago (demo warm-up) is history, not news.
        var old = m.snapshot
        old.fetchedAt = Fixture.now.addingTimeInterval(-300)
        m.apply(snapshot: old, events: [], connection: .demo, now: Fixture.now)
        XCTAssertEqual(m.alertCount, base)

        m.waitingIds.remove(someone)
        var fresh = m.snapshot
        fresh.fetchedAt = Fixture.now.addingTimeInterval(1)
        m.apply(snapshot: fresh, events: [], connection: .demo, now: Fixture.now.addingTimeInterval(1))
        XCTAssertEqual(m.alertCount, base + 1)

        // Same waiting set again: nothing new.
        fresh.fetchedAt = Fixture.now.addingTimeInterval(2)
        m.apply(snapshot: fresh, events: [], connection: .demo, now: Fixture.now.addingTimeInterval(2))
        XCTAssertEqual(m.alertCount, base + 1)

        var first = TopModel()
        first.apply(snapshot: fresh, events: [], connection: .demo, now: Fixture.now.addingTimeInterval(2))
        XCTAssertEqual(first.alertCount, 0)
        XCTAssertEqual(first.waitingIds, m.waitingIds)
    }

    func testWindowTitleCountsWhatNeedsYou() async throws {
        let (m, _) = try await Fixture.model()
        XCTAssertEqual(TopModel().windowTitle, "droidhud top")
        XCTAssertTrue(m.windowTitle.hasPrefix("◆ \(m.waitingIds.count) need you"), m.windowTitle)
        XCTAssertFalse(m.windowTitle.unicodeScalars.contains { $0.value < 0x20 })
    }

    func testFailedFirstLoadShowsTheErrorInsteadOfLoading() {
        var m = TopModel()
        m.apply(snapshot: .empty, events: [], connection: .unauthorized("401"), error: "The API key was rejected (401)", now: Fixture.now)
        let text = render(m, 100, 30).plainText
        XCTAssertTrue(text.contains("Can't load droids: The API key was rejected (401)"), text)
        XCTAssertTrue(text.contains("✗ key problem"))
        XCTAssertFalse(text.contains("Loading…"))
        XCTAssertTrue(TopRenderer(model: TopModel(), width: 100, height: 30, now: Fixture.now).render().plainText.contains("Loading…"))
    }

    func testRenderOnceInDemoModeDrawsAFullFrame() async {
        var opts = TopOptions()
        opts.demo = true
        opts.colorMode = .none
        let world = DemoWorld(seed: 7, clock: { Fixture.now })
        let client = DemoTransport.client(world: world)
        let app = TopApp(client: client, loader: SnapshotLoader(client: client), options: opts, open: { _ in })
        let frame = await app.renderOnce(width: 120, height: 34, now: Fixture.now)
        XCTAssertTrue(frame.ok)
        let lines = frame.text.split(separator: "\n", omittingEmptySubsequences: false)
        XCTAssertEqual(lines.count, 34)
        XCTAssertTrue(frame.text.contains("◆ DEMO"))
        XCTAssertTrue(frame.text.contains("DROIDS"))
        XCTAssertFalse(frame.text.contains("Loading…"))
    }
}
