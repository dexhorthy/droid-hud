#if os(macOS)
import DroidHUDCore
import SwiftUI

/// A droid's status as a small glyph that reads without colour:
/// working is a dot with a 1pt arc turning once every 2.8s, needs-you is a dot inside a steady 1pt ring
/// (with one ripple when the state begins), queued is a hollow dot with a dashed ring, and idle is a
/// hollow circle. With motion off every pose is still.
struct StatusRing: View {
    var state: DroidState
    var size: CGFloat = 9
    @Environment(\.hudTheme) private var theme
    @Environment(\.hudVisuals) private var visuals
    @State private var rippleScale: CGFloat = 1
    @State private var rippleOpacity: Double = 0

    var body: some View {
        let motion = MotionSpec.status(state, level: visuals.motion)
        Group {
            if motion.spin {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                    pose(angle: (ctx.date.timeIntervalSinceReferenceDate / motion.period * 360).truncatingRemainder(dividingBy: 360))
                }
            } else {
                pose(angle: -90)
            }
        }
        .frame(width: size, height: size)
        .onAppear { if state == .needsInput { rippleOnce() } }
        .onChange(of: state) { _, new in if new == .needsInput { rippleOnce() } }
        .animation(.easeOut(duration: 0.2), value: state)
        .accessibilityElement()
        .accessibilityLabel(state.label)
    }

    private func rippleOnce() {
        guard visuals.motion != .off else { return }
        rippleScale = 1
        rippleOpacity = 0.4
        withAnimation(.easeOut(duration: 0.6)) {
            rippleScale = 1.8
            rippleOpacity = 0
        }
    }

    private func pose(angle: Double) -> some View {
        let color = ThemeColors(theme: theme).state(state)
        let ring = size * 1.7
        return dot(color)
            .overlay {
                switch (state, theme.style.ring) {
                case (.running, .arc):
                    Circle()
                        .trim(from: 0, to: 0.25)
                        .stroke(color, style: StrokeStyle(lineWidth: 1, lineCap: .butt))
                        .frame(width: ring, height: ring)
                        .rotationEffect(.degrees(angle))
                case (.needsInput, _):
                    Circle().stroke(color, lineWidth: 1).frame(width: ring, height: ring)
                    Circle().stroke(color.opacity(rippleOpacity), lineWidth: 1)
                        .frame(width: ring, height: ring)
                        .scaleEffect(rippleScale)
                case (.queued, _):
                    Circle()
                        .stroke(color, style: StrokeStyle(lineWidth: 1, lineCap: .butt, dash: [2, 3]))
                        .frame(width: ring, height: ring)
                default:
                    EmptyView()
                }
            }
    }

    @ViewBuilder private func dot(_ color: Color) -> some View {
        if visuals.shapes {
            Image(systemName: state.shapeSymbol)
                .resizable()
                .scaledToFit()
                .foregroundStyle(color)
        } else {
            switch state {
            case .idle, .archived, .queued:
                Circle().strokeBorder(color, lineWidth: 1)
            case .running, .needsInput:
                Circle().fill(color)
            }
        }
    }
}
#endif
