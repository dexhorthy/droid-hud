#if os(macOS)
import DroidHUDCore
import SwiftUI

/// A droid's status indicator. Kept as a thin wrapper so existing call sites pick up `StatusRing`.
struct PulsingDot: View {
    var state: DroidState
    var size: CGFloat = 9

    var body: some View { StatusRing(state: state, size: size) }
}

struct StateBadge: View {
    var state: DroidState
    @Environment(\.hudTheme) private var theme
    var body: some View {
        let colors = ThemeColors(theme: theme)
        let c = colors.state(state)
        Text(state.label.uppercased())
            .font(colors.font(size: 9, mono: true))
            .tracking(9 * 0.14)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(c.opacity(0.1), in: RoundedRectangle(cornerRadius: 3))
            .foregroundStyle(state == .idle || state == .archived ? colors.secondary : c)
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
        .font(colors.font(size: 10, mono: true))
        .padding(.horizontal, 6).padding(.vertical, 2)
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(tint?.opacity(0.4) ?? colors.border, lineWidth: 1))
        .foregroundStyle(tint ?? colors.secondary)
    }
}

/// "waiting 18m" / "running 2h" / "updated 5m ago", refreshed every 15 seconds. `short` drops the verb.
struct ActivityText: View {
    var session: DroidSession
    var short = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            Text(short ? session.shortActivityLabel(now: ctx.date) : session.activityLabel(now: ctx.date)).monospacedDigit()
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
    /// Ignored: sparklines are a 1pt line with no area fill.
    var fill = true

    var body: some View {
        GeometryReader { geo in
            let pts = points(in: geo.size)
            Path { p in
                guard let first = pts.first else { return }
                p.move(to: first)
                pts.dropFirst().forEach { p.addLine(to: $0) }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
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
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .hudLabel(colors)
                .foregroundStyle(colors.tertiary)
                .lineLimit(1)
            Text(value)
                .font(colors.font(size: 30, weight: .light))
                .tracking(-0.9)
                .monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
            if let footnote {
                Text(footnote).font(colors.font(size: 11)).foregroundStyle(colors.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).strokeBorder(colors.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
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
        .frame(height: 2)
        .clipShape(RoundedRectangle(cornerRadius: 1))
    }
}

/// Transient confirmation/error banner.
struct ToastView: View {
    var toast: HUDStore.Toast
    @Environment(\.hudTheme) private var theme
    var body: some View {
        let colors = ThemeColors(theme: theme)
        Label(toast.text, systemImage: toast.isError ? "exclamationmark.triangle" : "checkmark")
            .font(colors.font(size: 11))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(colors.panel, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(colors.border, lineWidth: 1))
            .foregroundStyle(toast.isError ? colors.danger : colors.text)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Connection indicator. Quiet while there is data to show, stale or not; red only when there is none.
/// Never orange: that colour means a droid needs you.
struct ConnectionBadge: View {
    var state: ConnectionState
    var lastUpdated: Date?
    /// `HUDSnapshot.staleSince`: when set, the roster on screen is from an earlier refresh.
    var staleSince: Date?
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let stale = staleSince != nil && state.showsStaleness
        let (color, icon): (Color, String) = {
            if stale { return (colors.secondary, "clock.arrow.circlepath") }
            switch state {
            case .live: return (colors.secondary, "dot.radiowaves.left.and.right")
            case .demo: return (colors.secondary, "theatermasks")
            case .connecting: return (colors.secondary, "antenna.radiowaves.left.and.right")
            case .degraded: return (colors.secondary, "exclamationmark.triangle")
            case .offline, .unauthorized, .noKey: return (colors.danger, "wifi.slash")
            }
        }()
        HStack(spacing: 4) {
            Image(systemName: icon)
            if stale {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(state.badgeText(lastUpdated: lastUpdated, staleSince: staleSince, now: ctx.date))
                }
            } else if case .offline(_, let retryAt) = state {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text("Offline · retry \(HUDFormat.shortAge(retryAt.timeIntervalSince(ctx.date)))")
                }
            } else {
                Text(state.badgeText(lastUpdated: lastUpdated))
            }
        }
        .font(colors.font(size: 10, mono: true))
        .foregroundStyle(color)
        .lineLimit(1)
        .help(state.label)
    }
}
#endif
