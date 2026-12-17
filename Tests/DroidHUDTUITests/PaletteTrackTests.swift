import DroidHUDCore
import XCTest
@testable import DroidHUDTUI

final class PaletteTrackTests: XCTestCase {
    func testProgressTrackIsSubtleAndDoneIsVisibleInEveryTheme() {
        XCTAssertFalse(TUIPalette.all.isEmpty)
        for p in TUIPalette.all {
            let track = p.track.contrast(with: p.panel)
            XCTAssertGreaterThan(track, 1.05, "\(p.id): track is invisible")
            XCTAssertLessThan(track, 1.8, "\(p.id): track \(p.track) is too strong against the panel (\(track))")
            XCTAssertNotEqual(p.track, p.text, p.id)
            let done = p.done.contrast(with: p.panel)
            XCTAssertGreaterThan(done, track + 0.8, "\(p.id): finished part too close to the track")
            XCTAssertGreaterThan(p.done.contrast(with: p.text), 1.3, "\(p.id): finished part is the text color")
        }
    }

    func testFactoryLightBarsAreNotSolidBlack() async throws {
        let (m, _) = try await Fixture.model(theme: "factory-light")
        let p = m.palette
        let buf = TopRenderer(model: m, width: 160, height: 45, now: Fixture.now).render()
        let layout = TopLayout.compute(width: 160, height: 45, needsCount: m.needsQueue(now: Fixture.now).count, workstreamCount: 3)
        let ws = try XCTUnwrap(layout.panes[.workstreams])
        var barCells = 0
        for y in ws.y..<ws.maxY {
            for x in ws.x..<ws.maxX where buf[x, y].char == "█" {
                barCells += 1
                XCTAssertNotEqual(buf[x, y].style.fg, p.text, "bar cell at \(x),\(y) drawn in the text color")
            }
        }
        XCTAssertGreaterThan(barCells, 20)
    }

    func testModalShadowKeepsTheFooterText() async throws {
        var (m, _) = try await Fixture.model()
        m.mode = .help
        let lines = TopRenderer(model: m, width: 120, height: 36, now: Fixture.now).render().plainLines
        XCTAssertTrue(lines[35].contains("j/k move"), lines[35])
        XCTAssertTrue(lines[35].contains("allow"), lines[35])
    }
}
