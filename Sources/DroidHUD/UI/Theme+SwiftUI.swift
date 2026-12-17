#if os(macOS)
import DroidHUDCore
import SwiftUI

extension Color {
    init(hex: String) {
        let c = RGBA(hex: hex) ?? RGBA(hex: "#FF00FF")!
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
}

extension Color {
    /// Linear blend toward `other` in sRGB, for deriving one-step-stronger hairlines.
    func mix(with other: Color, by t: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let b = NSColor(other).usingColorSpace(.sRGB) ?? .black
        func m(_ x: CGFloat, _ y: CGFloat) -> Double { Double(x + (y - x) * t) }
        return Color(.sRGB, red: m(a.redComponent, b.redComponent), green: m(a.greenComponent, b.greenComponent),
                     blue: m(a.blueComponent, b.blueComponent), opacity: m(a.alphaComponent, b.alphaComponent))
    }
}

extension NSColor {
    convenience init(hex: String) {
        let c = RGBA(hex: hex) ?? RGBA(hex: "#FF00FF")!
        self.init(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
    }
}

/// SwiftUI-ready colors and fonts for a `HUDTheme`.
struct ThemeColors {
    let theme: HUDTheme
    var background: Color { Color(hex: theme.background) }
    var panel: Color { Color(hex: theme.panel) }
    var text: Color { Color(hex: theme.text) }
    var secondary: Color { Color(hex: theme.secondaryText) }
    var accent: Color { Color(hex: theme.accent) }
    var danger: Color { Color(hex: theme.danger) }
    func state(_ s: DroidState) -> Color { Color(hex: theme.color(for: s)) }
    var border: Color { theme.border.map { Color(hex: $0) } ?? secondary.opacity(0.2) }
    /// A stronger hairline for hovered cards and focused fields.
    var borderStrong: Color { border.mix(with: text, by: 0.12) }
    /// Labels, metadata and axis ticks: one step quieter than `secondary`.
    var tertiary: Color { secondary.opacity(0.8) }
    /// Fill for a hovered or selected row: a faint wash of the text color.
    var selection: Color { text.opacity(0.06) }
    /// Chart and bar fill. Data is drawn in neutral ink; color is kept for state.
    func chartFill(_ tint: Color) -> Color { text.opacity(0.72) }

    func font(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        font(size: Self.size(of: style), weight: weight)
    }

    /// A font at a fixed point size (times the user's text size) in the theme's family.
    /// Weights above medium are drawn as medium: Factory type uses 300, 400 and 500 only.
    func font(size: CGFloat, weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        let size = scaled(size)
        let weight = Self.calm(weight)
        if mono || theme.monospaced {
            if let family = theme.monoFontFamily { return .custom(family, fixedSize: size).weight(weight) }
            return .system(size: size, weight: weight, design: .monospaced)
        }
        if let family = theme.fontFamily { return .custom(family, fixedSize: size).weight(weight) }
        return .system(size: size, weight: weight, design: .default)
    }

    static func calm(_ weight: Font.Weight) -> Font.Weight {
        [.semibold, .bold, .heavy, .black].contains(weight) ? .medium : weight
    }

    /// A fixed point size scaled by the user's text size (for the few places that use explicit sizes).
    func scaled(_ points: CGFloat) -> CGFloat { points * HUDTextScale.current }

    /// Small label type: Geist Mono on the Factory themes, the caption style elsewhere.
    func labelFont(size: CGFloat = 10) -> Font {
        theme.usesUppercaseLabels ? font(size: size, mono: true) : font(size: size + 1, weight: .medium)
    }

    /// macOS default point sizes for each text style.
    static func size(of style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 26
        case .title: return 22
        case .title2: return 17
        case .title3: return 15
        case .headline: return 13
        case .subheadline, .callout: return 12
        case .caption, .caption2, .footnote: return 10
        default: return 13
        }
    }
}

extension View {
    /// The theme's label treatment: uppercase Geist Mono tracked +0.14em on the Factory themes.
    func hudLabel(_ colors: ThemeColors, size: CGFloat = 10) -> some View {
        font(colors.labelFont(size: size))
            .textCase(colors.theme.usesUppercaseLabels ? .uppercase : nil)
            .tracking(colors.theme.usesUppercaseLabels ? size * 0.14 : 0)
    }
}

/// Filled or outlined button with the theme's radius. The label on a filled button is black or
/// white depending on the fill, so light accents (Factory Dark) stay readable.
struct HUDButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var colors: ThemeColors
    var kind: Kind = .primary
    /// Fill for primary buttons as "#RRGGBB"; defaults to the theme accent.
    var fillHex: String?

    func makeBody(configuration: Configuration) -> some View {
        let hex = fillHex ?? colors.theme.accent
        let onFill: Color = (RGBA(hex: hex)?.prefersDarkText ?? false) ? Color(hex: "#111111") : .white
        let radius: CGFloat = 4
        configuration.label
            .hudLabel(colors, size: 10)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .foregroundStyle(kind == .primary ? onFill : colors.text)
            .background(kind == .primary ? Color(hex: hex) : Color.clear, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(kind == .primary ? Color.clear : colors.border, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = HUDTheme.defaultTheme
}

extension EnvironmentValues {
    var hudTheme: HUDTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

extension View {
    func hudTheme(_ theme: HUDTheme) -> some View { environment(\.hudTheme, theme) }

    /// No-op kept for call sites that have not been restyled yet. Nothing in the app glows.
    func hudGlow(_ color: Color, enabled: Bool, radius: CGFloat = 6) -> some View { self }
}
#endif
