import XCTest
@testable import DroidHUDCore

/// The palettes must stay readable and inside the design language: flat, hairlines, and orange only
/// for a droid that needs you.
final class ThemePaletteTests: XCTestCase {
    private func hue(_ hex: String) -> Double {
        let c = RGBA(hex: hex)!
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
        guard d > 0 else { return 0 }
        var h: Double
        if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
        h *= 60
        return h < 0 ? h + 360 : h
    }

    private func distance(_ a: String, _ b: String) -> Double {
        let x = RGBA(hex: a)!, y = RGBA(hex: b)!
        return ((x.r - y.r) * (x.r - y.r) + (x.g - y.g) * (x.g - y.g) + (x.b - y.b) * (x.b - y.b)).squareRoot()
    }

    func testThereAreAtLeastTwelveDistinctThemes() {
        XCTAssertGreaterThanOrEqual(HUDTheme.all.count, 12)
        XCTAssertEqual(Set(HUDTheme.all.map(\.background)).count, HUDTheme.all.count, "every theme has its own surface")
        XCTAssertEqual(Set(HUDTheme.all.map(\.name)).count, HUDTheme.all.count)
    }

    func testEveryThemeHasReadableTextAndStateColours() {
        for t in HUDTheme.all {
            for bg in [t.background, t.panel] {
                XCTAssertGreaterThanOrEqual(Contrast.ratio(t.text, bg), 7, "\(t.id) text")
                XCTAssertGreaterThanOrEqual(Contrast.ratio(t.secondaryText, bg), 4.5, "\(t.id) secondary text")
                for (role, c) in [("running", t.running), ("queued", t.queued), ("needsInput", t.needsInput), ("danger", t.danger)] {
                    XCTAssertGreaterThanOrEqual(Contrast.ratio(c, bg), 3, "\(t.id) \(role)")
                }
                // Idle is deliberately quiet in the Factory tokens (it always carries a label); the new palettes
                // keep it at the 3:1 state-colour bar.
                let idleFloor = HUDTheme.palettes.contains(t) ? 3.0 : 2.0
                XCTAssertGreaterThanOrEqual(Contrast.ratio(t.idle, bg), idleFloor, "\(t.id) idle")
            }
        }
    }

    func testNeedsYouStandsApartFromTheOtherStates() {
        for t in HUDTheme.all {
            for (role, c) in [("running", t.running), ("queued", t.queued), ("idle", t.idle), ("text", t.text)] {
                XCTAssertGreaterThan(distance(t.needsInput, c), 0.2, "\(t.id): needs-you vs \(role)")
            }
        }
    }

    func testPalettesFollowTheDesignLanguage() {
        for t in HUDTheme.palettes {
            XCTAssertTrue(t.isFlat && !t.glow && !t.scanlines, t.id)
            XCTAssertNotNil(t.border, "\(t.id) draws hairlines")
            XCTAssertLessThanOrEqual(t.cornerRadius, 8, t.id)
            XCTAssertEqual(t.accent, t.text, "\(t.id): ink is the accent, orange is not")
            let h = hue(t.needsInput)
            XCTAssertTrue((10...35).contains(h), "\(t.id): needs-you is orange (hue \(Int(h)))")
            for (role, c) in [("running", t.running), ("queued", t.queued), ("idle", t.idle)] {
                let s = hue(c)
                XCTAssertFalse((10...35).contains(s) && distance(c, t.needsInput) < 0.35, "\(t.id): \(role) reads as orange")
            }
            XCTAssertEqual(t.style.family, .palettes)
            XCTAssertEqual(t.contrastIssues(.standard), [], t.id)
            let p = ModePalette(theme: t)
            XCTAssertNotEqual(p.line, p.bg, "\(t.id): hairlines show")
            XCTAssertEqual(p.isDark, t.prefersDark)
        }
    }

    func testLaunchOverrideFindsThePalettes() {
        for t in HUDTheme.palettes {
            XCTAssertEqual(HUDTheme.launchOverride(arguments: ["app", "--theme", t.id], environment: [:]), t)
        }
    }
}
