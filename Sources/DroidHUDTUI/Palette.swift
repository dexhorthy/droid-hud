import DroidHUDCore
import Foundation

public struct RGB: Hashable, Sendable {
    public var r: UInt8, g: UInt8, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }

    public init?(hex: String) {
        guard let c = RGBA(hex: hex) else { return nil }
        self.init(UInt8((c.r * 255).rounded()), UInt8((c.g * 255).rounded()), UInt8((c.b * 255).rounded()))
    }

    /// Linear mix toward `other` by `t` (0 = self, 1 = other).
    public func mix(_ other: RGB, _ t: Double) -> RGB {
        func m(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8(max(0, min(255, (Double(a) + (Double(b) - Double(a)) * t).rounded()))) }
        return RGB(m(r, other.r), m(g, other.g), m(b, other.b))
    }

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let rl = 0.2126 * lin(r)
        return rl + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio, 1 (same) to 21 (black on white).
    public func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The nearest color in the xterm 256-color palette (6×6×6 cube or gray ramp).
    public var ansi256: UInt8 {
        func cubeIndex(_ v: UInt8) -> Int { v < 48 ? 0 : (v < 115 ? 1 : (Int(v) - 35) / 40) }
        let levels = [0, 95, 135, 175, 215, 255]
        let (ci, cj, ck) = (cubeIndex(r), cubeIndex(g), cubeIndex(b))
        let cube = (levels[ci], levels[cj], levels[ck])
        let avg = (Int(r) + Int(g) + Int(b)) / 3
        let grayIndex = avg > 238 ? 23 : max(0, (avg - 3) / 10)
        let gray = 8 + grayIndex * 10
        func dist(_ a: (Int, Int, Int)) -> Int {
            let dr = a.0 - Int(r), dg = a.1 - Int(g), db = a.2 - Int(b)
            return dr * dr + dg * dg + db * db
        }
        let cubeCode = 16 + 36 * ci + 6 * cj + ck
        return dist(cube) <= dist((gray, gray, gray)) ? UInt8(cubeCode) : UInt8(232 + grayIndex)
    }
}

/// How much color the terminal can show.
public enum ColorMode: String, Sendable, CaseIterable {
    case truecolor, ansi256, none

    /// Picks a mode from the environment: NO_COLOR wins, then COLORTERM, then TERM.
    public static func detect(_ env: [String: String]) -> ColorMode {
        if env["NO_COLOR"] != nil { return .none }
        let colorterm = env["COLORTERM"]?.lowercased() ?? ""
        if colorterm.contains("truecolor") || colorterm.contains("24bit") { return .truecolor }
        let term = env["TERM"]?.lowercased() ?? ""
        if term == "dumb" { return .none }
        if term.contains("direct") { return .truecolor }
        // macOS Terminal.app reports xterm-256color and can't draw 24-bit color.
        if env["TERM_PROGRAM"] == "Apple_Terminal" { return .ansi256 }
        if ["iTerm.app", "WezTerm", "ghostty", "vscode", "Hyper", "WarpTerminal", "tmux"].contains(env["TERM_PROGRAM"] ?? "") { return .truecolor }
        return .ansi256
    }
}

/// The colors `droidhud top` draws with, derived from one of the app's themes so the terminal
/// and the Mac app look like the same product.
public struct TUIPalette: Hashable, Sendable {
    public var id: String
    public var name: String
    public var background: RGB
    public var panel: RGB
    public var border: RGB
    public var borderFocus: RGB
    public var text: RGB
    public var dim: RGB
    public var accent: RGB
    public var running: RGB
    public var queued: RGB
    public var needs: RGB
    public var idle: RGB
    public var danger: RGB
    public var selection: RGB
    /// The empty part of progress bars: one subtle step off the panel, never the text color.
    public var track: RGB
    /// The finished part of progress bars.
    public var done: RGB
    public var isLight: Bool

    public init(theme: HUDTheme) {
        let bg = RGB(hex: theme.background) ?? RGB(0, 0, 0)
        let text = RGB(hex: theme.text) ?? RGB(255, 255, 255)
        let accent = RGB(hex: theme.accent) ?? text
        id = theme.id
        name = theme.name
        background = bg
        panel = RGB(hex: theme.panel) ?? bg
        self.text = text
        dim = RGB(hex: theme.secondaryText) ?? text
        self.accent = accent
        running = RGB(hex: theme.running) ?? text
        queued = RGB(hex: theme.queued) ?? text
        needs = RGB(hex: theme.needsInput) ?? text
        idle = RGB(hex: theme.idle) ?? dim
        danger = RGB(hex: theme.danger) ?? text
        border = theme.border.flatMap(RGB.init(hex:)) ?? bg.mix(dim, 0.62)
        borderFocus = accent
        selection = bg.mix(accent, theme.prefersDark ? 0.28 : 0.18)
        // Step toward the secondary color until the track just shows (about 1.3:1); a fixed mix
        // is too loud on near-black panels and too faint on light ones.
        var t = 0.05
        while t < 0.4 && panel.mix(dim, t).contrast(with: panel) < 1.3 { t += 0.025 }
        track = panel.mix(dim, t)
        // The Factory themes use their text color as the accent; a finished bar in that color reads
        // as a solid black (light) or white (dark) block, so those get the muted secondary color.
        done = accent.contrast(with: text) < 1.5 ? dim : accent
        isLight = !theme.prefersDark
    }

    public static let all: [TUIPalette] = HUDTheme.all.map(TUIPalette.init)

    public static func named(_ id: String) -> TUIPalette {
        let theme = HUDTheme.named(id)
        return all.first { $0.id == theme.id } ?? TUIPalette(theme: theme)
    }

    public func color(for state: DroidState) -> RGB {
        switch state {
        case .needsInput: return needs
        case .running: return running
        case .queued: return queued
        case .idle, .archived: return idle
        }
    }
}
