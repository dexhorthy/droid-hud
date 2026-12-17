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
    /// Wells and input fields: one step darker than the panel in dark themes, a light grey in light ones.
    var sunken: Color { theme.prefersDark ? background.mix(with: panel, by: 0.5) : Color(hex: "#EBEBEB") }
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

/// Text-only button: an uppercase mono label that brightens on hover. Used for footers and toolbars.
struct HUDTextButtonStyle: ButtonStyle {
    var colors: ThemeColors

    func makeBody(configuration: Configuration) -> some View {
        HoverLabel(configuration: configuration, colors: colors)
    }

    private struct HoverLabel: View {
        let configuration: Configuration
        let colors: ThemeColors
        @State private var hovering = false

        var body: some View {
            configuration.label
                .hudLabel(colors, size: 10)
                .lineLimit(1)
                .foregroundStyle(hovering || configuration.isPressed ? colors.text : colors.secondary)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.15), value: hovering)
        }
    }
}

/// Factory-style tabs: uppercase mono labels over a hairline, with a 1pt ink underline on the selected tab.
struct HUDTabBar<Tab: Hashable>: View {
    @Binding var selection: Tab
    var tabs: [Tab]
    var title: (Tab) -> String
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        HStack(spacing: 20) {
            ForEach(tabs, id: \.self) { tab in
                let selected = tab == selection
                Button { selection = tab } label: {
                    Text(title(tab))
                        .hudLabel(colors, size: 10)
                        .foregroundStyle(selected ? colors.text : colors.tertiary)
                        .padding(.vertical, 6)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(selected ? colors.text : .clear).frame(height: 1)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(colors.border).frame(height: 1) }
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}

extension View {
    /// Flat text field: sunken fill, 1pt hairline, 4pt radius, no focus glow.
    func hudField(_ colors: ThemeColors, mono: Bool = false) -> some View {
        textFieldStyle(.plain)
            .font(colors.font(size: 11, mono: mono))
            .foregroundStyle(colors.text)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(colors.sunken, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(colors.border, lineWidth: 1))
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
