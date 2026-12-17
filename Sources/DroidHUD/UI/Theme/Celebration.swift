#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Confetti from one point, drawn from a deterministic `ConfettiBurst`.
struct ConfettiView: View {
    var burst: ConfettiBurst
    var colors: [Color]
    /// Launch point as a fraction of the view's size.
    var origin: UnitPoint = .init(x: 0.5, y: 0.6)
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            Canvas { gc, size in
                let o = CGPoint(x: size.width * origin.x, y: size.height * origin.y)
                for p in burst.particles {
                    guard let pose = burst.pose(p, at: t) else { continue }
                    var g = gc
                    g.opacity = pose.opacity
                    g.translateBy(x: o.x + pose.x, y: o.y + pose.y)
                    g.rotate(by: .degrees(pose.rotation))
                    g.scaleBy(x: pose.scale, y: pose.scale)
                    let s = p.size
                    let color = colors.isEmpty ? Color.white : colors[p.colorIndex % colors.count]
                    let path: Path
                    switch p.shape {
                    case .rect: path = Path(CGRect(x: -s / 2, y: -s / 4, width: s, height: s / 2))
                    case .circle: path = Path(ellipseIn: CGRect(x: -s / 3, y: -s / 3, width: s / 1.5, height: s / 1.5))
                    case .triangle:
                        var tri = Path()
                        tri.move(to: CGPoint(x: 0, y: -s / 2))
                        tri.addLine(to: CGPoint(x: s / 2, y: s / 2))
                        tri.addLine(to: CGPoint(x: -s / 2, y: s / 2))
                        tri.closeSubpath()
                        path = tri
                    case .streamer: path = Path(roundedRect: CGRect(x: -s / 8, y: -s, width: s / 4, height: s * 2), cornerRadius: s / 8)
                    }
                    g.fill(path, with: .color(color))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Shown over a session card when its droid finishes or opens a pull request: a flash, a badge that
/// pops in, and (with motion on) a small confetti burst.
struct CardCelebration: View {
    var celebration: Celebration
    @Environment(\.hudTheme) private var theme
    @Environment(\.hudVisuals) private var visuals
    @State private var shown = false

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let count = CelebrationPolicy.particleCount(celebration.kind, level: visuals.motion)
        let palette = Self.palette(colors)
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(colors.state(.running), lineWidth: 2)
                .opacity(shown ? 0 : 0.9)
            if count > 0 {
                ConfettiView(burst: ConfettiBurst(seed: UInt64(truncatingIfNeeded: celebration.id.hashValue), count: count,
                                                  colors: palette.count, power: 380, duration: 1.6),
                             colors: palette, origin: UnitPoint(x: 0.12, y: 0.5))
            }
            // A sticker on the card's top edge, so it never covers the header's timestamp.
            Label(celebration.kind == .pullRequest ? "PR opened" : "Done", systemImage: celebration.kind == .pullRequest ? "arrow.triangle.pull" : "checkmark.seal.fill")
                .hudLabel(colors, size: 9)
                .fontWeight(.semibold)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.isFlat ? 2 : 8))
                .background(colors.state(.running).opacity(0.2), in: RoundedRectangle(cornerRadius: theme.isFlat ? 2 : 8))
                .overlay(RoundedRectangle(cornerRadius: theme.isFlat ? 2 : 8).stroke(colors.state(.running).opacity(0.6), lineWidth: 1))
                .foregroundStyle(colors.state(.running))
                .scaleEffect(shown ? 1 : (visuals.motion == .off ? 1 : 0.4))
                .opacity(shown ? 1 : 0)
                .offset(x: -10, y: -9)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(visuals.motion == .off ? .easeOut(duration: 0.25) : .spring(response: 0.35, dampingFraction: 0.55)) { shown = true }
        }
        .accessibilityElement()
        .accessibilityLabel(celebration.kind == .pullRequest ? "\(celebration.title) opened a pull request" : "\(celebration.title) finished")
    }

    /// Confetti colors. Flat (Factory) themes keep to their neutrals plus the one orange.
    static func palette(_ colors: ThemeColors) -> [Color] {
        if colors.theme.isFlat { return [colors.text, colors.secondary, colors.state(.needsInput), colors.state(.running)] }
        return [colors.state(.running), colors.accent, colors.state(.needsInput), colors.state(.queued), colors.text]
    }
}

/// Full-panel confetti for the all-clear banner.
struct AllClearConfetti: View {
    @Environment(\.hudTheme) private var theme
    @Environment(\.hudVisuals) private var visuals

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let count = CelebrationPolicy.particleCount(.allClear, level: visuals.motion)
        if count > 0 {
            let palette = CardCelebration.palette(colors)
            ConfettiView(burst: ConfettiBurst(seed: 7, count: count, colors: palette.count, spread: .pi / 2.2, power: 640,
                                              duration: CelebrationPolicy.duration(.allClear, level: visuals.motion)),
                         colors: palette, origin: UnitPoint(x: 0.5, y: 0.85))
        }
    }
}
#endif
