import DroidHUDCore
import XCTest
@testable import DroidHUDTUI

final class MouseTests: XCTestCase {
    func render(_ m: TopModel, _ w: Int = 160, _ h: Int = 45) -> ScreenBuffer {
        TopRenderer(model: m, width: w, height: h, now: Fixture.now).render()
    }

    func testParsesSGRMouseReports() {
        var p = KeyParser()
        let keys = p.feed(Array("\u{1B}[<0;12;5M\u{1B}[<0;12;5m\u{1B}[<64;3;4M\u{1B}[<65;3;4M\u{1B}[<2;1;1M\u{1B}[<32;9;9Mj".utf8))
        XCTAssertEqual(keys, [.mouse(Mouse(.press, button: 0, x: 11, y: 4)), .mouse(Mouse(.release, button: 0, x: 11, y: 4)),
                              .mouse(Mouse(.wheelUp, button: 0, x: 2, y: 3)), .mouse(Mouse(.wheelDown, button: 1, x: 2, y: 3)),
                              .mouse(Mouse(.press, button: 2, x: 0, y: 0)), .mouse(Mouse(.other, button: 0, x: 8, y: 8)), .char("j")])
    }

    func testMouseReportSplitAcrossReads() {
        var p = KeyParser()
        XCTAssertEqual(p.feed(Array("\u{1B}[<0;1".utf8)), [])
        XCTAssertTrue(p.hasPending)
        XCTAssertEqual(p.feed(Array("20;45M".utf8)), [.mouse(Mouse(.press, x: 119, y: 44))])
        XCTAssertFalse(p.hasPending)
    }

    func testRowHitsLineUpWithWhatIsDrawn() async throws {
        let (m, _) = try await Fixture.model()
        let buf = render(m)
        let lines = buf.plainLines
        var rows = 0
        for region in buf.hits {
            guard case .row(let pane, let id) = region.target, pane == .needs || pane == .droids else { continue }
            let s = try XCTUnwrap(m.snapshot.session(id))
            let line = lines[region.rect.y]
            XCTAssertTrue(line.contains(String(s.title.prefix(12))), "\(pane) row at y=\(region.rect.y) is not \(s.title): \(line)")
            rows += 1
        }
        XCTAssertGreaterThan(rows, 5)
    }

    func testClickSelectsThenOpens() async throws {
        var (m, _) = try await Fixture.model()
        let buf = render(m)
        let droidRows = buf.hits.filter { if case .row(.droids, _) = $0.target { return true }; return false }
        let target = droidRows[2]
        guard case .row(_, let id) = target.target else { return XCTFail() }
        let click = Mouse(.press, x: target.rect.x + 3, y: target.rect.y)
        XCTAssertEqual(buf.hit(x: click.x, y: click.y), target.target)

        XCTAssertEqual(m.handleMouse(click, target: buf.hit(x: click.x, y: click.y), now: Fixture.now), [])
        XCTAssertEqual(m.focus, .droids)
        XCTAssertEqual(m.selection[.droids], id)
        XCTAssertEqual(m.mode, .normal)

        // Second click on the same row acts like Enter.
        let effects = m.handleMouse(click, target: render(m).hit(x: click.x, y: click.y), now: Fixture.now)
        XCTAssertNotEqual(m.mode, .normal, "second click should open something, effects: \(effects)")
    }

    func testWheelScrollsThePaneUnderThePointer() async throws {
        var (m, _) = try await Fixture.model()
        m.focus = .needs
        let buf = render(m)
        let droids = try XCTUnwrap(buf.hits.first { $0.target == .pane(.droids) })
        let ids = m.ids(for: .droids, now: Fixture.now)
        m.selection[.droids] = ids[0]
        _ = m.handleMouse(Mouse(.wheelDown, x: droids.rect.x + 2, y: droids.rect.y + 1), target: .pane(.droids), now: Fixture.now)
        XCTAssertEqual(m.focus, .droids)
        XCTAssertEqual(m.selection[.droids], ids[3])
        _ = m.handleMouse(Mouse(.wheelUp, x: 0, y: 0), target: .pane(.droids), now: Fixture.now)
        XCTAssertEqual(m.selection[.droids], ids[0])
    }

    func testModalsAndEmptySpaceIgnoreTheMouse() async throws {
        var (m, _) = try await Fixture.model()
        m.mode = .help
        let before = m.selection
        XCTAssertEqual(m.handleMouse(Mouse(.press, x: 5, y: 5), target: .pane(.droids), now: Fixture.now), [])
        XCTAssertEqual(m.mode, .help)
        m.mode = .normal
        XCTAssertEqual(m.handleMouse(Mouse(.press, x: 0, y: 0), target: nil, now: Fixture.now), [])
        XCTAssertEqual(m.selection, before)
        XCTAssertNil(render(m).hit(x: 0, y: 0), "the header is not clickable")
    }
}
