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
    var border: Color { theme.border.map { Color(widgetHex: $0) } ?? secondary.opacity(0.25) }
    func state(_ s: DroidState) -> Color { Color(widgetHex: theme.color(for: s)) }

    func font(_ size: CGFloat, _ weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        if mono || theme.monospaced {
            if let family = theme.monoFontFamily { return .custom(family, fixedSize: size).weight(weight) }
            return .system(size: size, weight: weight, design: .monospaced)
        }
        if let family = theme.fontFamily { return .custom(family, fixedSize: size).weight(weight) }
        return .system(size: size, weight: weight, design: .rounded)
    }

    /// Big counts: light Geist on the flat Factory themes, `weight` on the others.
    func numberFont(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        theme.isFlat ? font(size, size >= 30 ? .light : .regular) : font(size, weight)
    }
}

extension View {
    /// Small uppercase labels: tracked Geist Mono on the Factory themes, the widget font elsewhere.
    func widgetLabel(_ p: WidgetPalette, size: CGFloat = 9, weight: Font.Weight = .medium) -> some View {
        let mono = p.theme.usesUppercaseLabels
        return font(mono ? p.font(size, .regular, mono: true) : p.font(size, weight))
            .textCase(.uppercase)
            .tracking(mono ? 0.6 : 0)
    }

    /// The themed widget background: an opaque panel with a hairline on flat themes, a soft accent
    /// glow on the others.
    func droidBackground(_ p: WidgetPalette) -> some View {
        containerBackground(for: .widget) {
            if p.theme.isFlat {
                ZStack {
                    p.panel
                    ContainerRelativeShape().strokeBorder(p.border, lineWidth: 1)
                }
            } else {
                ZStack {
                    p.background
                    LinearGradient(colors: [p.accent.opacity(0.18), .clear], startPoint: .topLeading, endPoint: .center)
                }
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
            Text(title).widgetLabel(p, size: 10, weight: .semibold).foregroundStyle(p.secondary).lineLimit(1)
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
            Text("Updated " + HUDFormat.relative(snapshot.dataAt, now: date))
                .font(p.font(9, .medium)).foregroundStyle(p.danger).lineLimit(1)
        } else if let label = snapshot.connectionLabel {
            Text(label).widgetLabel(p)
                .foregroundStyle(snapshot.connection == .demo ? (p.theme.isFlat ? p.text : p.accent) : p.danger).lineLimit(1)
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
            if !p.theme.isFlat {
                SparklineShape(values: snapshot.sparkline, filled: true)
                    .fill(LinearGradient(colors: [p.state(.running).opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
            }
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
    /// The timeline entry's date; labels are computed for it, not drawn as live timers.
    let now: Date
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
        if droid.state == .needsInput || droid.state == .running || droid.state == .queued {
            Text(droid.timeLabel(now: now))
                .font(p.font(10, droid.state == .needsInput ? .semibold : .regular))
                .foregroundStyle(droid.state == .needsInput ? p.state(.needsInput) : p.secondary)
                .monospacedDigit().lineLimit(1).fixedSize()
        } else if droid.pullRequests > 0 {
            Label("\(droid.pullRequests)", systemImage: "arrow.triangle.pull").font(p.font(10)).foregroundStyle(p.secondary)
        }
    }
}

struct CountTile: View {
    let value: Int
    let label: String
    /// Color for a nonzero count; zero draws in secondary text.
    let color: Color
    let p: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(p.numberFont(22, .bold)).foregroundStyle(value > 0 ? color : p.secondary)
                .contentTransition(.numericText()).monospacedDigit()
            Text(label).widgetLabel(p).foregroundStyle(p.secondary).lineLimit(1)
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
                        bar.fill(p.secondary.opacity(0.25))
                        bar.fill(fraction >= 1 ? p.danger : p.accent)
                            .frame(width: geo.size.width * min(1, fraction))
                    }
                }
                .frame(height: 3)
            }
        }
    }

    private var bar: AnyShape { p.theme.isFlat ? AnyShape(Rectangle()) : AnyShape(Capsule()) }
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
                    .font(p.numberFont(44, .heavy)).monospacedDigit()
                    .foregroundStyle(needs > 0 ? p.state(.needsInput) : p.state(.running))
                    .shadow(color: p.theme.glow ? p.state(needs > 0 ? .needsInput : .running).opacity(0.7) : .clear, radius: 6)
                    .contentTransition(.numericText())
                caption(needs > 0 ? (needs == 1 ? "needs\nyou" : "need\nyou") : "running", p)
            }
            if let first = s.waiting.first {
                Text(first.title).font(p.font(11, .medium)).foregroundStyle(p.text).lineLimit(2).privacySensitive()
                Text(first.timeLabel(now: entry.date))
                    .font(p.font(10)).foregroundStyle(p.state(.needsInput)).lineLimit(1)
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

    @ViewBuilder private func caption(_ text: String, _ p: WidgetPalette) -> some View {
        if p.theme.usesUppercaseLabels {
            Text(text).widgetLabel(p).foregroundStyle(p.secondary).lineLimit(2)
        } else {
            Text(text).font(p.font(11, .semibold)).foregroundStyle(p.secondary).lineLimit(2)
        }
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
                    ForEach(rows) { DroidRow(droid: $0, now: entry.date, p: p, showSubtitle: rows.count <= 3) }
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
        // Five two-line rows fit above the credits line; extra large adds a second column.
        let wide = family == .systemExtraLarge
        let rows = Array(s.droids.prefix(wide ? 2 * Self.rowsPerColumn : Self.rowsPerColumn))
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
            ActivitySparkline(snapshot: s, p: p).frame(height: 30)
            Rectangle().fill(p.border).frame(height: 1)
            if s.droids.isEmpty {
                Spacer()
                Text("No droids at work. Enjoy it.").font(p.font(13, .medium)).foregroundStyle(p.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                HStack(alignment: .top, spacing: 16) {
                    column(Array(rows.prefix(Self.rowsPerColumn)), p)
                    if wide { column(Array(rows.dropFirst(Self.rowsPerColumn)), p) }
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

    private static let rowsPerColumn = 5

    private func column(_ rows: [WidgetDroid], _ p: WidgetPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows) { DroidRow(droid: $0, now: entry.date, p: p) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
#endif
