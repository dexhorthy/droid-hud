#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Everything behind the HUD's content: glass, solid fill, scanlines, a CRT tube, or a Tron grid.
struct HUDBackdrop: View {
    var theme: HUDTheme
    @Environment(\.hudVisuals) private var visuals

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let animated = visuals.motion != .off
        let backdrop = visuals.backdropEffects ? theme.style.backdrop : (theme.style.backdrop == .solid ? .solid : .glass)
        ZStack {
            switch backdrop {
            case .glass:
                VisualEffectBackground(material: theme.prefersDark ? .hudWindow : .popover)
                colors.background.opacity(0.55)
            case .solid:
                colors.background
            case .scanlines:
                VisualEffectBackground(material: .hudWindow)
                colors.background.opacity(0.92)
                ScanlineOverlay(color: colors.accent, animated: animated)
            case .crt:
                colors.background
                CRTOverlay(color: colors.accent, animated: animated)
            case .grid:
                colors.background
                GridFloor(color: colors.accent, sun: theme.id == "synthwave" ? colors.danger : nil, animated: animated)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A CRT tube: phosphor bloom, scanlines, rolling refresh bar, faint flicker, RGB fringe and a dark vignette.
struct CRTOverlay: View {
    var color: Color
    var animated: Bool

    var body: some View {
        ZStack {
            RadialGradient(colors: [color.opacity(0.10), .clear], center: .top, startRadius: 0, endRadius: 320)
            ScanlineOverlay(color: color, animated: animated)
            if animated {
                TimelineView(.animation(minimumInterval: 1.0 / 12)) { ctx in
                    // Cheap, deterministic flicker: two incommensurate sines, never more than 3% dimming.
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    Color.black.opacity(0.015 + 0.015 * sin(t * 47) * sin(t * 13.3))
                }
            }
            // Chromatic fringe along the glass edge.
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.red.opacity(0.10), lineWidth: 2).offset(x: -0.75)
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.cyan.opacity(0.10), lineWidth: 2).offset(x: 0.75)
            RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center, startRadius: 120, endRadius: 420)
        }
        .allowsHitTesting(false)
    }
}

/// A perspective grid floor scrolling toward the viewer, with an optional striped synthwave sun.
struct GridFloor: View {
    var color: Color
    var sun: Color?
    var animated: Bool

    var body: some View {
        Group {
            if animated {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                    canvas(phase: (ctx.date.timeIntervalSinceReferenceDate / 2.4).truncatingRemainder(dividingBy: 1))
                }
            } else {
                canvas(phase: 0)
            }
        }
        .allowsHitTesting(false)
    }

    private func canvas(phase: Double) -> some View {
        Canvas { ctx, size in
            let horizon = size.height * 0.42
            let vanish = CGPoint(x: size.width / 2, y: horizon)
            if let sun {
                let r = min(size.width, size.height) * 0.22
                let sunRect = CGRect(x: vanish.x - r, y: horizon - r * 1.4, width: r * 2, height: r * 2)
                var stripes = Path(ellipseIn: sunRect)
                ctx.fill(stripes, with: .linearGradient(Gradient(colors: [Color.yellow.opacity(0.55), sun.opacity(0.55)]),
                                                        startPoint: CGPoint(x: 0, y: sunRect.minY), endPoint: CGPoint(x: 0, y: horizon)))
                stripes = Path()
                var y = horizon - r * 0.55
                var gap = 1.5
                while y < horizon {
                    stripes.addRect(CGRect(x: sunRect.minX, y: y, width: sunRect.width, height: gap))
                    y += gap * 3
                    gap += 0.8
                }
                ctx.blendMode = .destinationOut
                ctx.fill(stripes, with: .color(.black))
                ctx.blendMode = .normal
            }
            // Horizon glow.
            ctx.fill(Path(CGRect(x: 0, y: horizon - 1, width: size.width, height: 2)), with: .color(color.opacity(0.6)))
            ctx.fill(Path(CGRect(x: 0, y: horizon - 30, width: size.width, height: 60)),
                     with: .linearGradient(Gradient(colors: [.clear, color.opacity(0.12), .clear]),
                                           startPoint: CGPoint(x: 0, y: horizon - 30), endPoint: CGPoint(x: 0, y: horizon + 30)))
            var lines = Path()
            // Rays from the vanishing point.
            let rays = 14
            for i in 0...rays {
                let x = size.width * (Double(i) / Double(rays) * 3 - 1)
                lines.move(to: vanish)
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            // Cross lines, spaced by depth so they crowd toward the horizon; `phase` scrolls them forward.
            let depth = size.height - horizon
            for k in 0..<12 {
                let z = (Double(k) + phase) / 12
                let y = horizon + depth * z * z
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            var floor = ctx
            floor.clip(to: Path(CGRect(x: 0, y: horizon, width: size.width, height: depth)))
            floor.stroke(lines, with: .linearGradient(Gradient(colors: [color.opacity(0.05), color.opacity(0.35)]),
                                                      startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: size.height)),
                         lineWidth: 1)
        }
    }
}
#endif
