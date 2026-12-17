#if os(macOS)
import DroidHUDCore
import SwiftUI

/// A status dot that breathes while a droid is working and blinks when it needs you.
struct PulsingDot: View {
    var state: DroidState
    var size: CGFloat = 9
    @Environment(\.hudTheme) private var theme
    @State private var animate = false

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let color = colors.state(state)
        ZStack {
            if state == .running || state == .needsInput {
                Circle()
                    .stroke(color.opacity(animate ? 0 : 0.7), lineWidth: 2)
                    .scaleEffect(animate ? 2.4 : 1)
            }
            Circle().fill(color).hudGlow(color, enabled: theme.glow, radius: 4)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard state == .running || state == .needsInput else { return }
            withAnimation(.easeOut(duration: state == .needsInput ? 0.9 : 1.6).repeatForever(autoreverses: false)) { animate = true }
        }
        .accessibilityLabel(state.label)
    }
}

struct StateBadge: View {
    var state: DroidState
    @Environment(\.hudTheme) private var theme
    var body: some View {
        let c = ThemeColors(theme: theme).state(state)
        Text(state.label.uppercased())
            .font(theme.usesUppercaseLabels ? ThemeColors(theme: theme).font(size: 9, weight: .medium, mono: true)
                  : .system(size: 9, weight: .bold, design: theme.monospaced ? .monospaced : .rounded))
            .tracking(theme.usesUppercaseLabels ? 0.6 : 0)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(c.opacity(0.16), in: RoundedRectangle(cornerRadius: theme.isFlat ? 2 : 8))
            .foregroundStyle(c)
    }
}

struct Chip: View {
    var text: String
    var systemImage: String?
    var tint: Color?
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        HStack(spacing: 3) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text).lineLimit(1)
        }
        .font(theme.isFlat ? colors.font(size: 10, mono: true) : .system(size: 10, weight: .medium, design: theme.monospaced ? .monospaced : .default))
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background((tint ?? colors.secondary).opacity(theme.isFlat ? 0.12 : 0.14), in: RoundedRectangle(cornerRadius: min(5, theme.cornerRadius)))
        .foregroundStyle(tint ?? colors.secondary)
    }
}

/// Live-updating elapsed time ("04:12") for running droids.
struct ElapsedText: View {
    var since: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Text(HUDFormat.clock(ctx.date.timeIntervalSince(since))).monospacedDigit()
        }
    }
}

/// "3m ago" that refreshes itself.
struct RelativeText: View {
    var date: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            Text(HUDFormat.relative(date, now: ctx.date))
        }
    }
}

struct SparklineView: View {
    var values: [Double]
    var color: Color
    var fill = true
    @Environment(\.hudTheme) private var theme

    var body: some View {
        GeometryReader { geo in
            let pts = points(in: geo.size)
            ZStack {
                if fill, !theme.isFlat, pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: first)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        let norm = Sparkline.normalized(values)
        guard norm.count > 1 else { return [] }
        let step = size.width / CGFloat(norm.count - 1)
        return norm.enumerated().map { i, v in CGPoint(x: CGFloat(i) * step, y: size.height - CGFloat(v) * (size.height - 2) - 1) }
    }
}

struct MetricTile: View {
    var title: String
    var value: String
    var systemImage: String
    var tint: Color
    var footnote: String?
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .hudLabel(colors)
                .foregroundStyle(colors.secondary)
            Text(value)
                .font(theme.isFlat ? colors.font(size: 30, weight: .light) : .system(size: 26, weight: .bold, design: theme.monospaced ? .monospaced : .rounded))
                .foregroundStyle(tint)
                .hudGlow(tint, enabled: theme.glow)
                .contentTransition(.numericText())
            if let footnote {
                Text(footnote).font(colors.font(.caption2)).foregroundStyle(colors.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.isFlat ? colors.border : tint.opacity(0.25), lineWidth: 1))
    }
}

/// Capsule of colored segments showing the fleet's state mix.
struct StateMixBar: View {
    var snapshot: HUDSnapshot
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let states: [DroidState] = [.needsInput, .running, .queued, .idle]
        let counts = states.map { snapshot.count($0) }
        let total = max(1, counts.reduce(0, +))
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(Array(states.enumerated()), id: \.offset) { i, s in
                    if counts[i] > 0 {
                        Rectangle().fill(colors.state(s))
                            .frame(width: max(2, geo.size.width * CGFloat(counts[i]) / CGFloat(total)))
                    }
                }
            }
        }
        .frame(height: 4)
        .clipShape(Capsule())
    }
}

/// Transient confirmation/error banner.
struct ToastView: View {
    var toast: HUDStore.Toast
    @Environment(\.hudTheme) private var theme
    var body: some View {
        let colors = ThemeColors(theme: theme)
        Label(toast.text, systemImage: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(colors.font(.caption, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background {
                if theme.isFlat {
                    RoundedRectangle(cornerRadius: theme.cornerRadius).fill(colors.panel)
                        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(colors.border, lineWidth: 1))
                } else {
                    Capsule().fill(.ultraThinMaterial)
                }
            }
            .foregroundStyle(toast.isError ? colors.danger : colors.state(.running))
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Connection indicator: green when live, amber when degraded, red when offline.
struct ConnectionBadge: View {
    var state: ConnectionState
    var lastUpdated: Date?
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let (color, icon): (Color, String) = {
            switch state {
            case .live: return (colors.state(.running), "dot.radiowaves.left.and.right")
            case .demo: return (colors.accent, "theatermasks.fill")
            case .connecting: return (colors.secondary, "antenna.radiowaves.left.and.right")
            case .degraded: return (colors.state(.needsInput), "exclamationmark.triangle")
            case .offline, .unauthorized, .noKey: return (colors.danger, "wifi.slash")
            }
        }()
        HStack(spacing: 4) {
            Image(systemName: icon)
            if case .offline(_, let retryAt) = state {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text("Offline · retry \(HUDFormat.shortAge(retryAt.timeIntervalSince(ctx.date)))")
                }
            } else {
                Text(state.badgeText(lastUpdated: lastUpdated))
            }
        }
        .font(colors.font(.caption2, weight: .medium))
        .foregroundStyle(color)
        .lineLimit(1)
        .help(state.label)
    }
}
#endif
