#if os(macOS)
import DroidHUDCore
import SwiftUI

/// A droid's status: a dot (or a state shape) with a ring that sweeps while it works and a ripple
/// while it needs you. Motion comes from `MotionSpec`, so Reduce Motion gives a still but distinct pose.
struct StatusRing: View {
    var state: DroidState
    var size: CGFloat = 9
    @Environment(\.hudTheme) private var theme
    @Environment(\.hudVisuals) private var visuals

    var body: some View {
        let motion = MotionSpec.status(state, level: visuals.motion)
        Group {
            if motion.isAnimated {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                    pose(motion: motion, t: ctx.date.timeIntervalSinceReferenceDate)
                }
            } else {
                pose(motion: motion, t: 0)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(state.label)
    }

    private func pose(motion: StatusMotion, t: Double) -> some View {
        let color = ThemeColors(theme: theme).state(state)
        let breath = motion.breathe ? MotionSpec.breath(at: t, period: motion.period) : 1
        return dot(color)
            .opacity(breath)
            .hudGlow(color, enabled: theme.glow, radius: 4 * max(0.4, theme.style.glowStrength))
            .overlay { ring(color, motion: motion, t: t) }
            .overlay { ripple(color, motion: motion, t: t) }
    }

    @ViewBuilder private func dot(_ color: Color) -> some View {
        if visuals.shapes {
            Image(systemName: state.shapeSymbol)
                .resizable()
                .scaledToFit()
                .foregroundStyle(color)
        } else {
            Circle().fill(color)
        }
    }

    @ViewBuilder private func ripple(_ color: Color, motion: StatusMotion, t: Double) -> some View {
        if motion.ripple {
            let r = MotionSpec.ripple(at: t, period: motion.period, maxScale: motion.rippleScale)
            Circle()
                .stroke(color.opacity(r.opacity), lineWidth: theme.isFlat ? 1 : 1.5)
                .frame(width: size, height: size)
                .scaleEffect(r.scale)
        } else if state == .needsInput {
            // Still pose: a steady halo so "needs you" never relies on motion alone.
            Circle().stroke(color.opacity(0.5), lineWidth: theme.isFlat ? 1 : 1.5).frame(width: size * 1.7, height: size * 1.7)
        }
    }

    @ViewBuilder private func ring(_ color: Color, motion: StatusMotion, t: Double) -> some View {
        let d = size * 1.7
        // Factory's flat themes use hairlines with square ends; the rest get a slightly heavier stroke.
        let w: CGFloat = theme.isFlat ? 1 : 1.5
        let cap: CGLineCap = theme.isFlat ? .butt : .round
        switch (state, theme.style.ring) {
        case (_, .plain), (.idle, _), (.archived, _), (.needsInput, _):
            EmptyView()
        case (.queued, _):
            Circle()
                .stroke(color.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [1.5, 2.5]))
                .frame(width: d, height: d)
                .rotationEffect(.degrees(motion.spin ? (t * 40).truncatingRemainder(dividingBy: 360) : 0))
        case (.running, .arc):
            let s = motion.spin ? MotionSpec.arcSweep(at: t, period: motion.period) : (rotation: -90, start: 0, end: 0.75)
            Circle()
                .trim(from: s.start, to: s.end)
                .stroke(color, style: StrokeStyle(lineWidth: w, lineCap: cap))
                .frame(width: d, height: d)
                .rotationEffect(.degrees(s.rotation))
        case (.running, .ticks):
            Circle()
                .stroke(color.opacity(0.85), style: StrokeStyle(lineWidth: w, dash: [1, 2.2]))
                .frame(width: d, height: d)
                .rotationEffect(.degrees(motion.spin ? (t / motion.period * 360).truncatingRemainder(dividingBy: 360) : 0))
        case (.running, .orbit):
            let angle = motion.spin ? (t / motion.period * 360).truncatingRemainder(dividingBy: 360) : 45
            ZStack {
                Circle().stroke(color.opacity(0.25), lineWidth: 0.75).frame(width: d, height: d)
                Circle().fill(color).frame(width: size * 0.38, height: size * 0.38)
                    .offset(x: d / 2)
                    .rotationEffect(.degrees(angle))
            }
        }
    }
}
#endif
