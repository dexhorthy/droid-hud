import SwiftUI

/// Factory design tokens. Values mirror factory.ai's CSS (neutral scale, --accent-*, --radius-*).
/// The flat names (`DS.bg`, `DS.status(_:)`, `DS.space(_:)`, ...) are the view-mode contract and use the dark palette.
enum DS {
    // MARK: Contract tokens

    static let bg = Palette.dark.bg
    static let surface = Palette.dark.surface
    static let surface2 = Palette.dark.hover
    static let sunken = Palette.dark.sunken
    /// Every border and divider.
    static let line = Palette.dark.line
    static let lineStrong = Palette.dark.lineStrong
    static let text = Palette.dark.text
    static let textDim = Palette.dark.text2
    static let textFaint = Palette.dark.faint
    /// Orange: a droid is waiting on you, and nothing else.
    static let accent = Palette.dark.accent

    static func status(_ s: ModeStatus) -> Color { Palette.dark.status(s) }

    /// Chips, buttons, rows.
    static let radius: CGFloat = Radius.md
    /// Cards, panels.
    static let radiusLarge: CGFloat = Radius.xl
    /// Stroke width for borders and rings.
    static let hairline: CGFloat = Stroke.line

    /// The 4pt grid: `space(2)` is 8.
    static func space(_ n: Int) -> CGFloat { CGFloat(n) * 4 }

    static func mono(_ size: CGFloat) -> Font { Typeface.mono(size) }
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font { Typeface.sans(size, weight) }

    // MARK: Full design language

    struct Palette {
        let bg, surface, sunken, hover, line, lineStrong, text, text2, text3, faint: Color
        let accent, accentStrong, onAccent, working, waiting, queued, idle, error, done: Color

        static let dark = Palette(
            bg: Color(hex: "#020202"), surface: Color(hex: "#101010"), sunken: Color(hex: "#0A0A0A"),
            hover: Color(hex: "#161413"), line: Color(hex: "#2E2C2B"), lineStrong: Color(hex: "#3D3A39"),
            text: Color(hex: "#EEEEEE"), text2: Color(hex: "#A49D9A"), text3: Color(hex: "#8A8380"),
            faint: Color(hex: "#5C5855"), accent: Color(hex: "#EF6F2E"), accentStrong: Color(hex: "#EE6018"),
            onAccent: Color(hex: "#020202"), working: Color(hex: "#6FAB78"), waiting: Color(hex: "#EF6F2E"),
            queued: Color(hex: "#A49D9A"), idle: Color(hex: "#5C5855"), error: Color(hex: "#D9363E"),
            done: Color(hex: "#8A8380"))
        static let light = Palette(
            bg: Color(hex: "#F9F9F9"), surface: Color(hex: "#FFFFFF"), sunken: Color(hex: "#EBEBEB"),
            hover: Color(hex: "#F4F1EF"), line: Color(hex: "#D6D3D2"), lineStrong: Color(hex: "#B8B3B0"),
            text: Color(hex: "#1F1D1C"), text2: Color(hex: "#5C5855"), text3: Color(hex: "#8A8380"),
            faint: Color(hex: "#B8B3B0"), accent: Color(hex: "#EE6018"), accentStrong: Color(hex: "#D15010"),
            onAccent: Color(hex: "#FFFFFF"), working: Color(hex: "#4E8A58"), waiting: Color(hex: "#EE6018"),
            queued: Color(hex: "#8A8380"), idle: Color(hex: "#B8B3B0"), error: Color(hex: "#D9363E"),
            done: Color(hex: "#8A8380"))
        static func `for`(_ scheme: ColorScheme) -> Palette { scheme == .dark ? dark : light }

        func status(_ s: ModeStatus) -> Color {
            switch s {
            case .working: return working
            case .waiting: return waiting
            case .idle: return idle
            case .error: return error
            case .done: return done
            }
        }
    }

    enum Radius {
        static let xs: CGFloat = 2, sm: CGFloat = 3, md: CGFloat = 4
        static let lg: CGFloat = 6, xl: CGFloat = 8, max: CGFloat = 12
    }
    enum Stroke { static let hairline: CGFloat = 0.5, line: CGFloat = 1, emphasis: CGFloat = 1.5 }
    enum Space {
        static let xxs: CGFloat = 2, xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12
        static let l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32, xxxl: CGFloat = 48
    }

    /// Geist and Geist Mono ship in the app bundle; `.custom` falls back to SF Pro / SF Mono if they fail to load.
    enum Typeface {
        static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
            .custom("Geist", fixedSize: size).weight(weight)
        }
        static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
            .custom("Geist Mono", fixedSize: size).weight(weight)
        }
        static let label = mono(10), micro = mono(9), caption = sans(11), body = sans(13)
        static let bodyStrong = sans(13, .medium), title = sans(16, .medium)
        static let headline = sans(22), display = sans(30, .light)
    }

    enum Motion {
        static let fast = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.15)
        static let base = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.20)
        static let slow = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.30)
        static let workingArcPeriod: Double = 2.8
    }
}

extension View {
    /// Uppercase tracked mono label, Factory's nav/button/section style.
    func dsLabel(_ color: Color, size: CGFloat = 10) -> some View {
        font(DS.Typeface.mono(size)).textCase(.uppercase).tracking(size * 0.14).foregroundStyle(color)
    }
    /// Flat card: solid fill, 1pt border, no shadow.
    func dsCard(_ p: DS.Palette, radius: CGFloat = DS.Radius.lg, padding: CGFloat = DS.Space.m) -> some View {
        self.padding(padding)
            .background(p.surface, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(p.line, lineWidth: DS.Stroke.line))
    }
}

/// Dot-grid floor for maps and canvases.
struct DSDotGrid: View {
    var color: Color
    var pitch: CGFloat = 16
    var body: some View {
        Canvas { ctx, size in
            var dots = Path()
            for x in stride(from: pitch / 2, to: size.width, by: pitch) {
                for y in stride(from: pitch / 2, to: size.height, by: pitch) {
                    dots.addRect(CGRect(x: x - 0.5, y: y - 0.5, width: 1, height: 1))
                }
            }
            ctx.fill(dots, with: .color(color.opacity(0.5)))
        }
        .allowsHitTesting(false)
    }
}
