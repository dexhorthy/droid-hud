import DroidHUDCore
import XCTest
@testable import DroidHUDTUI

final class RenderTests: XCTestCase {
    func render(_ m: TopModel, _ w: Int, _ h: Int) -> ScreenBuffer {
        TopRenderer(model: m, width: w, height: h, now: Fixture.now).render()
    }

    func assertRectangular(_ buf: ScreenBuffer, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let lines = buf.plainLines
        XCTAssertEqual(lines.count, buf.height, label, file: file, line: line)
        for (i, l) in lines.enumerated() where TextWidth.of(l) != buf.width {
            XCTFail("\(label): row \(i) is \(TextWidth.of(l)) wide, not \(buf.width): \(l)", file: file, line: line)
            return
        }
    }

    func testWideFrameShowsEveryPane() async throws {
        let (m, _) = try await Fixture.model()
        let text = render(m, 160, 45).plainText
        for title in ["DROID HUD", "NEEDS YOU", "DROIDS", "WORKSTREAMS", "EVENTS", "ACTIVITY", "CREDITS", "◆ DEMO", "q quit"] {
            XCTAssertTrue(text.contains(title), "missing \(title)\n\(text)")
        }
        let waiting = m.needsQueue(now: Fixture.now)
        XCTAssertFalse(waiting.isEmpty)
        XCTAssertTrue(text.contains(String(waiting[0].title.prefix(20))))
        XCTAssertTrue(text.contains("QUESTION") || text.contains("PERMISSION"))
        XCTAssertTrue(text.contains("▣ Payments v3 rollout"))
    }

    func testEveryFrameIsExactlyTheTerminalSize() async throws {
        var (m, _) = try await Fixture.model()
        let sizes = [(160, 45), (220, 60), (120, 28), (100, 30), (80, 24), (76, 20), (60, 18), (40, 12), (30, 8)]
        let needs = m.needsQueue(now: Fixture.now)
        let modes: [TopMode] = [.normal, .help, .themes(2), .filter("is:running"), .reply(sessionId: needs[0].id, text: "ship it 🚀"),
                                .prompt(PromptState(sessionId: needs[0].id, elicitation: needs[0].elicitations[0])),
                                .confirm(ConfirmState(write: .interrupt(sessionId: needs[0].id), title: "Interrupt?", detail: ["x"], strong: true)),
                                .detail(needs[0].id)]
        for mode in modes {
            m.mode = mode
            for (w, h) in sizes { assertRectangular(render(m, w, h), "\(mode) at \(w)×\(h)") }
        }
        m.mode = .normal
        m.zoomed = true
        for pane in TopPane.allCases {
            m.focus = pane
            assertRectangular(render(m, 120, 40), "zoomed \(pane)")
        }
    }

    func testPaneBordersLineUp() async throws {
        let (m, _) = try await Fixture.model()
        let buf = render(m, 160, 45)
        let layout = TopLayout.compute(width: 160, height: 45, needsCount: m.needsQueue(now: Fixture.now).count, workstreamCount: 3)
        for (_, r) in layout.panes {
            XCTAssertEqual(buf[r.x, r.y].char, "╭")
            XCTAssertEqual(buf[r.maxX - 1, r.y].char, "╮")
            XCTAssertEqual(buf[r.x, r.maxY - 1].char, "╰")
            XCTAssertEqual(buf[r.maxX - 1, r.maxY - 1].char, "╯")
            for y in (r.y + 1)..<(r.maxY - 1) {
                XCTAssertEqual(buf[r.maxX - 1, y].char, "│", "right border broken at row \(y) of \(r)")
            }
        }
    }

    func testFilterThatHidesWaitingDroidsSaysSo() async throws {
        var (m, _) = try await Fixture.model()
        let waiting = m.snapshot.needsInput.count
        m.filter = "is:idle"
        let text = render(m, 140, 40).plainText
        XCTAssertFalse(text.contains("Nobody is waiting on you."))
        XCTAssertTrue(text.contains("\(waiting) waiting on you outside the filter."))
    }

    func testTinyTerminalExplainsItself() async throws {
        let (m, _) = try await Fixture.model()
        XCTAssertTrue(render(m, 30, 8).plainText.contains("needs at least 40×12"))
    }

    func testEmptyFleetIsFriendly() {
        var m = TopModel()
        m.apply(snapshot: HUDSnapshot(fetchedAt: Fixture.now), events: [], connection: .live, now: Fixture.now)
        let text = render(m, 120, 30).plainText
        XCTAssertTrue(text.contains("Nobody is waiting on you."))
        XCTAssertTrue(text.contains("No droids yet."))
        XCTAssertTrue(text.contains("● LIVE"))
    }

    func testColorModes() async throws {
        let (m, _) = try await Fixture.model()
        let truecolor = render(m, 120, 30).diff(from: nil, mode: .truecolor)
        XCTAssertTrue(truecolor.contains("38;2;"))
        let c256 = render(m, 120, 30).diff(from: nil, mode: .ansi256)
        XCTAssertTrue(c256.contains("38;5;"))
        XCTAssertFalse(c256.contains("38;2;"))
        var mono = m
        mono.colorMode = .none
        let plain = render(mono, 120, 30).diff(from: nil, mode: .none)
        XCTAssertFalse(plain.contains("38;"))
        XCTAssertFalse(plain.contains("48;"))
    }

    func testThemesChangeColorsNotLayout() async throws {
        var (m, _) = try await Fixture.model()
        let a = render(m, 140, 40)
        m.palette = .named("factory-light")
        let b = render(m, 140, 40)
        XCTAssertEqual(a.plainLines.dropLast(), b.plainLines.dropLast(), "only the theme name in the footer differs")
        XCTAssertNotEqual(a.cells.map(\.style), b.cells.map(\.style))
        XCTAssertTrue(b.plainText.contains("Factory Light"))
    }

    func testDiffRedrawsOnlyChangedRows() {
        var a = ScreenBuffer(width: 10, height: 3)
        a.put("hello", x: 0, y: 0, style: .plain)
        var b = a
        XCTAssertEqual(b.diff(from: a, mode: .truecolor), "")
        b.put("X", x: 2, y: 1, style: CellStyle(fg: RGB(255, 0, 0)))
        let out = b.diff(from: a, mode: .truecolor)
        XCTAssertTrue(out.hasPrefix("\u{1B}[2;1H"))
        XCTAssertFalse(out.contains("\u{1B}[1;1H"))
        XCTAssertTrue(b.diff(from: ScreenBuffer(width: 9, height: 3), mode: .none).contains("\u{1B}[2J"), "a resize redraws everything")
    }

    func testWideCharactersOccupyTwoCells() {
        var b = ScreenBuffer(width: 6, height: 1)
        b.put("a日b", x: 0, y: 0, style: .plain)
        XCTAssertEqual(b.plainLines[0], "a日b  ")
        XCTAssertTrue(b[2, 0].isContinuation)
        b.put("x", x: 2, y: 0, style: .plain)
        XCTAssertEqual(b.plainLines[0], "a xb  ", "overwriting half a wide character blanks the other half")
        b.put("日日日日", x: 0, y: 0, style: .plain)
        XCTAssertEqual(TextWidth.of(b.plainLines[0]), 6)
    }

    func testPromptModalShowsOnlyOptionsTheAPIAccepts() async throws {
        var (m, _) = try await Fixture.model()
        guard let s = m.snapshot.needsInput.first(where: { $0.attention?.kind == .permission }), case .permission(let p)? = s.elicitations.first else {
            return XCTFail("fixture has no permission prompt")
        }
        m.mode = .prompt(PromptState(sessionId: s.id, elicitation: s.elicitations[0]))
        let text = render(m, 140, 40).plainText
        for o in p.answerableOptions { XCTAssertTrue(text.contains(o.label), o.label) }
        XCTAssertTrue(text.contains("wants to:"))
        XCTAssertFalse(text.contains("Always allow"))
    }

    func testConfirmShowsTheEndpoint() async throws {
        var (m, _) = try await Fixture.model()
        let s = m.needsQueue(now: Fixture.now)[0]
        m.mode = .confirm(ConfirmState(write: .message(sessionId: s.id, text: "hi"), title: "Send?", detail: ["“hi”"]))
        XCTAssertTrue(render(m, 140, 40).plainText.contains("POST /api/v0/sessions/{sessionId}/messages"))
    }
}
