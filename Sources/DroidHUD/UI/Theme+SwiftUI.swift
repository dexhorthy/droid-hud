#if os(macOS)
import DroidHUDCore
import SwiftUI

extension Color {
    init(hex: String) {
        let c = RGBA(hex: hex) ?? RGBA(hex: "#FF00FF")!
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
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
    /// Fill for a selected row: a faint wash of the text color on flat themes, the accent elsewhere.
    var selection: Color { theme.isFlat ? text.opacity(0.08) : accent.opacity(0.18) }
    /// Chart and bar fill. Flat themes draw data in neutral ink and keep color for state.
    func chartFill(_ tint: Color) -> Color { theme.isFlat ? text.opacity(0.72) : tint }

    func font(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        let size = Self.size(of: style) * HUDTextScale.current
        if theme.monospaced { return .system(size: size, weight: weight, design: .monospaced) }
        if let family = theme.fontFamily { return .custom(family, fixedSize: size).weight(weight) }
        return .system(size: size, weight: weight, design: .rounded)
    }

    /// A font at a fixed point size (times the user's text size) in the theme's family.
    func font(size: CGFloat, weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        let size = scaled(size)
        if mono || theme.monospaced {
            if let family = theme.monoFontFamily { return .custom(family, fixedSize: size).weight(weight) }
            return .system(size: size, weight: weight, design: .monospaced)
        }
        if let family = theme.fontFamily { return .custom(family, fixedSize: size).weight(weight) }
        return .system(size: size, weight: weight, design: .rounded)
    }

    /// A fixed point size scaled by the user's text size (for the few places that use explicit sizes).
    func scaled(_ points: CGFloat) -> CGFloat { points * HUDTextScale.current }

    /// Small label type: Geist Mono on the Factory themes, the caption style elsewhere.
    func labelFont(size: CGFloat = 10) -> Font {
        theme.usesUppercaseLabels ? font(size: size, mono: true) : font(.caption, weight: .medium)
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
    /// The theme's label treatment: uppercase, tracked Geist Mono on the Factory themes.
    func hudLabel(_ colors: ThemeColors, size: CGFloat = 10) -> some View {
        font(colors.labelFont(size: size))
            .textCase(colors.theme.usesUppercaseLabels ? .uppercase : nil)
            .tracking(colors.theme.usesUppercaseLabels ? 0.6 : 0)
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
        let radius = max(2, min(6, colors.theme.cornerRadius))
        configuration.label
            .hudLabel(colors, size: 10)
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(kind == .primary ? onFill : colors.text)
            .background(kind == .primary ? Color(hex: hex) : Color.clear, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(kind == .primary ? Color.clear : colors.border, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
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

    /// Soft neon glow used by the retro themes.
    @ViewBuilder func hudGlow(_ color: Color, enabled: Bool, radius: CGFloat = 6) -> some View {
        if enabled { self.shadow(color: color.opacity(0.75), radius: radius) } else { self }
    }
}

/// CRT-style horizontal scanlines with a slow-moving refresh bar.
struct ScanlineOverlay: View {
    var color: Color
    var animated = true
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animated)) { context in
            Canvas { ctx, size in
                var y: CGFloat = 0
                while y < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.22)))
                    y += 3
                }
                let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) / 6
                let barY = size.height * t
                let bar = CGRect(x: 0, y: barY - 30, width: size.width, height: 60)
                ctx.fill(Path(bar), with: .linearGradient(Gradient(colors: [.clear, color.opacity(0.06), .clear]),
                                                         startPoint: CGPoint(x: 0, y: bar.minY), endPoint: CGPoint(x: 0, y: bar.maxY)))
            }
        }
        .allowsHitTesting(false)
    }
}
#endif
