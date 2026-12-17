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

    func font(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: theme.monospaced ? .monospaced : .rounded).weight(weight)
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = HUDTheme.midnight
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
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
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
