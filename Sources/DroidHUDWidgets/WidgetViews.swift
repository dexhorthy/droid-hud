#if os(macOS)
import DroidHUDCore
import SwiftUI
import WidgetKit

// MARK: Styling

extension Color {
    init(widgetHex hex: String) {
        let c = RGBA(hex: hex) ?? RGBA(hex: "#FF00FF")!
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
}

struct WidgetPalette {
    let theme: HUDTheme
    var background: Color { Color(widgetHex: theme.background) }
    var panel: Color { Color(widgetHex: theme.panel) }
    var text: Color { Color(widgetHex: theme.text) }
    var secondary: Color { Color(widgetHex: theme.secondaryText) }
    var accent: Color { Color(widgetHex: theme.accent) }
    var danger: Color { Color(widgetHex: theme.danger) }
    func state(_ s: DroidState) -> Color { Color(widgetHex: theme.color(for: s)) }
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: theme.monospaced ? .monospaced : .rounded)
    }
}

extension View {
    /// The themed widget background, with a soft glow in the accent color.
    func droidBackground(_ p: WidgetPalette) -> some View {
        containerBackground(for: .widget) {
            ZStack {
                p.background
                LinearGradient(colors: [p.accent.opacity(0.18), .clear], startPoint: .topLeading, endPoint: .center)
            }
        }
    }
}

// MARK: Pieces

struct WidgetHeader: View {
    let snapshot: WidgetSnapshot
    let date: Date
    let p: WidgetPalette
    var title = "Droid HUD"

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "dot.radiowaves.left.and.right").font(p.font(10, .bold)).foregroundStyle(p.accent)
            Text(title).font(p.font(10, .semibold)).foregroundStyle(p.secondary).textCase(.uppercase)
            Spacer(minLength: 2)
            StatusTag(snapshot: snapshot, date: date, p: p)
        }
    }
}

/// "Demo", "Offline", "Updated 14 min ago" when the data can't be trusted to be live.
struct StatusTag: View {
    let snapshot: WidgetSnapshot
    let date: Date
    let p: WidgetPalette

    var body: some View {
        if case .stale = snapshot.freshness(now: date) {
            (Text(snapshot.dataAt, style: .relative) + Text(" ago"))
                .font(p.font(9, .medium)).foregroundStyle(p.danger).lineLimit(1)
        } else if let label = snapshot.connectionLabel {
            Text(label).font(p.font(9, .medium))
                .foregroundStyle(snapshot.connection == .demo ? p.accent : p.danger).lineLimit(1)
        }
    }
}

struct SparklineShape: Shape {
    var values: [Double]
    var filled: Bool
    /// Top of the scale; defaults to the largest value.
    var ceiling: Double? = nil

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }
        let hi = max(ceiling ?? values.max() ?? 0, 1)
        let step = rect.width / CGFloat(values.count - 1)
        func point(_ i: Int) -> CGPoint {
            CGPoint(x: rect.minX + CGFloat(i) * step, y: rect.maxY - CGFloat(values[i] / hi) * rect.height)
        }
        path.move(to: point(0))
        for i in 1..<values.count { path.addLine(to: point(i)) }
        if filled {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

struct ActivitySparkline: View {
    let snapshot: WidgetSnapshot
    let p: WidgetPalette

    var body: some View {
        ZStack {
            SparklineShape(values: snapshot.sparkline, filled: true)
                .fill(LinearGradient(colors: [p.state(.running).opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
            SparklineShape(values: snapshot.sparkline, filled: false)
                .stroke(p.state(.running), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            // Same scale as the active line, so the two are comparable.
            SparklineShape(values: snapshot.needsSparkline, filled: false, ceiling: snapshot.sparkline.max())
                .stroke(p.state(.needsInput), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [2, 2]))
        }
        .accessibilityLabel("Activity over the last \(Int(snapshot.sparklineWindow / 3600)) hours")
    }
}

struct StateDot: View {
    let state: DroidState
    let p: WidgetPalette
    var body: some View {
        Circle().fill(p.state(state)).frame(width: 7, height: 7)
            .shadow(color: p.theme.glow ? p.state(state).opacity(0.8) : .clear, radius: 3)
    }
}

struct DroidRow: View {
    let droid: WidgetDroid
    let p: WidgetPalette
    var showSubtitle = true

    var body: some View {
        Link(destination: droid.link) {
            HStack(spacing: 6) {
                StateDot(state: droid.state, p: p)
                VStack(alignment: .leading, spacing: 0) {
                    Text(droid.title).font(p.font(12, .medium)).foregroundStyle(p.text).lineLimit(1).privacySensitive()
                    if showSubtitle {
                        Text(droid.subtitle).font(p.font(10)).foregroundStyle(p.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                timeLabel
            }
        }
    }

    @ViewBuilder private var timeLabel: some View {
        // .timer counts up as mm:ss / h:mm:ss, the same clock the HUD cards show.
        if let since = droid.waitingSince {
            Text(since, style: .timer).font(p.font(10, .semibold)).foregroundStyle(p.state(.needsInput))
                .monospacedDigit().lineLimit(1).multilineTextAlignment(.trailing).frame(maxWidth: 60, alignment: .trailing)
        } else if droid.state == .running || droid.state == .queued {
            Text(droid.startedAt, style: .timer).font(p.font(10)).foregroundStyle(p.secondary)
                .monospacedDigit().lineLimit(1).multilineTextAlignment(.trailing).frame(maxWidth: 60, alignment: .trailing)
        } else if droid.pullRequests > 0 {
            Label("\(droid.pullRequests)", systemImage: "arrow.triangle.pull").font(p.font(10)).foregroundStyle(p.secondary)
        }
    }
}

struct CountTile: View {
    let value: Int
    let label: String
    let color: Color
    let p: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)").font(p.font(22, .bold)).foregroundStyle(value > 0 ? color : p.secondary)
                .contentTransition(.numericText()).monospacedDigit()
            Text(label).font(p.font(9, .medium)).foregroundStyle(p.secondary).textCase(.uppercase).lineLimit(1)
        }
    }
}

struct CreditsLine: View {
    let snapshot: WidgetSnapshot
    let p: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "bolt.circle").foregroundStyle(p.accent)
                Text(HUDFormat.credits(snapshot.creditsToday)).foregroundStyle(p.text).monospacedDigit()
                Text("today").foregroundStyle(p.secondary)
                if let burn = snapshot.creditBurnPerHour, burn > 0 {
                    Text("· \(HUDFormat.credits(burn))/h").foregroundStyle(p.secondary).lineLimit(1)
                }
            }
            .font(p.font(10, .medium))
            if let fraction = snapshot.budgetFraction {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(p.secondary.opacity(0.25))
                        Capsule().fill(fraction >= 1 ? p.danger : p.accent)
                            .frame(width: geo.size.width * min(1, fraction))
                    }
                }
                .frame(height: 3)
            }
        }
    }
}

/// Shown before the app has written anything.
struct NoDataView: View {
    let p: WidgetPalette
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.title2).foregroundStyle(p.accent)
            Text("Open Droid HUD").font(p.font(13, .semibold)).foregroundStyle(p.text)
            Text("Widgets show your droids once the app is running.").font(p.font(10)).foregroundStyle(p.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(DeepLink.show.url)
    }
}

// MARK: Small

struct NeedsYouView: View {
    let entry: FleetEntry

    var body: some View {
        let s = entry.snapshot
        let p = WidgetPalette(theme: s?.theme ?? .defaultTheme)
        Group {
            if let s { content(s, p) } else { NoDataView(p: p) }
        }
        .droidBackground(p)
    }

    @ViewBuilder private func content(_ s: WidgetSnapshot, _ p: WidgetPalette) -> some View {
        let needs = s.counts.needsYou
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(snapshot: s, date: entry.date, p: p)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(needs > 0 ? needs : s.counts.running)")
                    .font(p.font(44, .heavy)).monospacedDigit()
                    .foregroundStyle(needs > 0 ? p.state(.needsInput) : p.state(.running))
                    .shadow(color: p.theme.glow ? p.state(needs > 0 ? .needsInput : .running).opacity(0.7) : .clear, radius: 6)
                    .contentTransition(.numericText())
                Text(needs > 0 ? (needs == 1 ? "needs\nyou" : "need\nyou") : "running")
                    .font(p.font(11, .semibold)).foregroundStyle(p.secondary).lineLimit(2)
            }
            if let first = s.waiting.first {
                Text(first.title).font(p.font(11, .medium)).foregroundStyle(p.text).lineLimit(2).privacySensitive()
                if let since = first.waitingSince {
                    (Text("waiting ") + Text(since, style: .relative))
                        .font(p.font(10)).foregroundStyle(p.state(.needsInput)).lineLimit(1)
                }
            } else {
                Label(s.counts.running > 0 ? "Nothing needs you" : "All quiet", systemImage: "checkmark.circle")
                    .font(p.font(11, .medium)).foregroundStyle(p.secondary)
                if s.counts.finishedLastHour > 0 {
                    Text("\(s.counts.finishedLastHour) finished this hour").font(p.font(10)).foregroundStyle(p.secondary)
                }
            }
        }
        .widgetURL(needs > 0 ? DeepLink.next.url : DeepLink.show.url)
    }
}

// MARK: Medium

struct FleetView: View {
    let entry: FleetEntry

    var body: some View {
        let s = entry.snapshot
        let p = WidgetPalette(theme: s?.theme ?? .defaultTheme)
        Group {
            if let s { content(s, p) } else { NoDataView(p: p) }
        }
        .droidBackground(p)
    }

    @ViewBuilder private func content(_ s: WidgetSnapshot, _ p: WidgetPalette) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeader(snapshot: s, date: entry.date, p: p, title: "Droids")
                HStack(spacing: 12) {
                    CountTile(value: s.counts.needsYou, label: "need you", color: p.state(.needsInput), p: p)
                    CountTile(value: s.counts.running, label: "running", color: p.state(.running), p: p)
                }
                ActivitySparkline(snapshot: s, p: p).frame(height: 22)
                CreditsLine(snapshot: s, p: p)
            }
            .frame(width: 128)
            VStack(alignment: .leading, spacing: 5) {
                let rows = Array(s.droids.prefix(4))
                if rows.isEmpty {
                    Spacer()
                    Text("No droids at work").font(p.font(12, .medium)).foregroundStyle(p.secondary)
                    Spacer()
                } else {
                    ForEach(rows) { DroidRow(droid: $0, p: p, showSubtitle: rows.count <= 3) }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .widgetURL(s.counts.needsYou > 0 ? DeepLink.next.url : DeepLink.show.url)
    }
}

// MARK: Large

struct DroidBoardView: View {
    let entry: FleetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let s = entry.snapshot
        let p = WidgetPalette(theme: s?.theme ?? .defaultTheme)
        Group {
            if let s { content(s, p) } else { NoDataView(p: p) }
        }
        .droidBackground(p)
    }

    @ViewBuilder private func content(_ s: WidgetSnapshot, _ p: WidgetPalette) -> some View {
        let limit = family == .systemExtraLarge ? 10 : 7
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(snapshot: s, date: entry.date, p: p, title: s.profileName.map { "Droid HUD · \($0)" } ?? "Droid HUD")
            HStack(spacing: 16) {
                CountTile(value: s.counts.needsYou, label: "need you", color: p.state(.needsInput), p: p)
                CountTile(value: s.counts.running, label: "running", color: p.state(.running), p: p)
                CountTile(value: s.counts.queued, label: "queued", color: p.state(.queued), p: p)
                CountTile(value: s.counts.finishedLastHour, label: "done 1h", color: p.text, p: p)
                if s.counts.quiet > 0 {
                    CountTile(value: s.counts.quiet, label: "quiet", color: p.danger, p: p)
                }
            }
            ActivitySparkline(snapshot: s, p: p).frame(height: 34)
            Divider().overlay(p.secondary.opacity(0.3))
            if s.droids.isEmpty {
                Spacer()
                Text("No droids at work. Enjoy it.").font(p.font(13, .medium)).foregroundStyle(p.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(s.droids.prefix(limit)) { DroidRow(droid: $0, p: p) }
                }
                Spacer(minLength: 0)
            }
            HStack {
                CreditsLine(snapshot: s, p: p).frame(maxWidth: 220)
                Spacer()
                if s.counts.activeWorkstreams > 0 {
                    Label("\(s.counts.activeWorkstreams) workstream\(s.counts.activeWorkstreams == 1 ? "" : "s")",
                          systemImage: "square.stack.3d.up").font(p.font(10)).foregroundStyle(p.secondary)
                }
            }
        }
        .widgetURL(DeepLink.dashboard.url)
    }
}
#endif
