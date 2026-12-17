import XCTest
@testable import DroidHUDCore

final class ModePaletteTests: XCTestCase {
    func testFactoryThemesMapToTheDesignTokens() {
        XCTAssertEqual(ModePalette(theme: .factory), .factoryDark)
        XCTAssertEqual(ModePalette(theme: .factoryLight), .factoryLight)
        // The theme and the tokens agree where both define a colour.
        let p = ModePalette.factoryDark, t = HUDTheme.factory
        XCTAssertEqual([p.bg, p.surface, p.text, p.text2, p.working, p.waiting, p.idle, p.error, p.line],
                       [t.background, t.panel, t.text, t.secondaryText, t.running, t.needsInput, t.idle, t.danger, t.border])
    }

    func testOtherThemesDeriveFromTheirColours() {
        for theme in HUDTheme.all where theme.id != "factory" && theme.id != "factory-light" {
            let p = ModePalette(theme: theme)
            XCTAssertEqual(p.bg, theme.background, theme.id)
            XCTAssertEqual(p.surface, theme.panel, theme.id)
            XCTAssertEqual(p.text, theme.text, theme.id)
            XCTAssertEqual(p.waiting, theme.needsInput, theme.id)
            XCTAssertEqual(p.accent, theme.needsInput, "the accent is the needs-you colour (\(theme.id))")
            XCTAssertEqual(p.working, theme.running, theme.id)
            XCTAssertEqual(p.isDark, theme.prefersDark, theme.id)
            for hex in [p.sunken, p.hover, p.line, p.lineStrong, p.text3, p.onAccent] {
                XCTAssertNotNil(RGBA(hex: hex), "\(theme.id): \(hex)")
            }
        }
    }

    func testStatusColours() {
        let p = ModePalette.factoryDark
        XCTAssertEqual(p.status(.waiting), p.waiting)
        XCTAssertEqual(p.status(.working), p.working)
        XCTAssertEqual(p.status(.idle), p.idle)
        XCTAssertEqual(p.status(.error), p.error)
        XCTAssertEqual(p.status(.done), p.done)
    }

    func testMix() {
        XCTAssertEqual(ModePalette.mix("#000000", "#FFFFFF", 0.5), "#808080")
        XCTAssertEqual(ModePalette.mix("#102030", "#102030", 0.7), "#102030")
        XCTAssertEqual(ModePalette.mix("nope", "#FFFFFF", 0.5), "nope")
    }

    func testLaunchOverride() {
        XCTAssertNil(HUDTheme.launchOverride(arguments: ["app"], environment: [:]))
        XCTAssertEqual(HUDTheme.launchOverride(arguments: ["app", "--theme", "factory-light"], environment: [:])?.id, "factory-light")
        XCTAssertEqual(HUDTheme.launchOverride(arguments: ["app"], environment: ["DROIDHUD_THEME": "Contrast"])?.id, "contrast")
        XCTAssertEqual(HUDTheme.launchOverride(arguments: ["app", "--theme", "contrast-light"],
                                               environment: ["DROIDHUD_THEME": "factory-light"])?.id, "contrast-light",
                       "the flag wins over the environment")
        XCTAssertEqual(HUDTheme.launchOverride(arguments: ["app", "--theme", "paper"], environment: [:])?.id, "factory-light",
                       "retired ids map to their replacement")
        XCTAssertNil(HUDTheme.launchOverride(arguments: ["app", "--theme", "no-such-theme"], environment: [:]))
        XCTAssertNil(HUDTheme.launchOverride(arguments: ["app", "--theme"], environment: [:]))
        XCTAssertNil(HUDTheme.launchOverride(arguments: ["app"], environment: ["DROIDHUD_THEME": ""]))
    }
}
