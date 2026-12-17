import DroidHUDCore
import SwiftUI

/// Kitchen: the order rail of a busy kitchen, read top to bottom.
///
/// What each thing means:
/// - **Ticket** = a droid on the line: cooking (working) or stuck (error). The ticket's text is the
///   droid's title, with a prefix its neighbours share dropped. Idle and finished droids are not
///   tickets; they're counted in the quiet bottom line ("14 resting · 3 served").
/// - **Position**: the orange "Ask chef" rail sits at the top and exists only while a droid needs you,
///   longest wait first. Below it, one rail per station (workstream): stations with an error first,
///   then the busiest. Within a rail, stuck tickets first, then the longest cooking.
/// - **Timer** = time in the current state: cooking since start, asking or stuck since last activity.
///   It steps once a second while it shows seconds, otherwise once a minute.
/// - **Colour**: orange only for needs-you, the error colour for stuck, everything else neutral.
/// - **Size**: every ticket is the same size; size means nothing.
/// - **Motion**: a ticket slides on or off its rail when its state changes, and timers step. Nothing loops.
enum KitchenMode {
    static let descriptor = ModeDescriptor(
        id: "kitchen", name: "Kitchen",
        blurb: "An order rail: tickets are droids on the line with real timers; the top rail is what needs you.",
        symbol: "fork.knife", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(KitchenModeView(ctx: $0)) })
}

struct KitchenModeView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }

    enum Style { case card, slip }

    struct Metrics {
        let style: Style
        let minTicket: CGFloat
        let ticketHeight: CGFloat
        let pad: CGFloat
        let gap: CGFloat = 4
        let clip: CGFloat = 5
        let label: CGFloat = 18
    }

    private var m: Metrics {
        switch ctx.sizeClass {
        case .strip: return Metrics(style: .slip, minTicket: 168, ticketHeight: max(24, ctx.size.height - 24), pad: DS.space(3))
        case .compact: return Metrics(style: .slip, minTicket: 150, ticketHeight: 30, pad: DS.space(3))
        // Cards are at least 200pt wide so a two-line title stays whole; narrow windows get one per line.
        case .column: return Metrics(style: .card, minTicket: 120, ticketHeight: 44, pad: DS.space(3))
        case .regular: return Metrics(style: .card, minTicket: 200, ticketHeight: 44, pad: DS.space(4))
        case .large: return Metrics(style: .card, minTicket: 200, ticketHeight: 44, pad: DS.space(4))
        }
    }

    /// Wall-clock moment `ctx.now` was last refreshed, so timers step between data updates.
    @State private var wallAnchor = Date()

    private var titles: [String: String] { KitchenLayout.ticketTitles(ctx.droids) }
    private var tickets: [ModeDroid] { KitchenLayout.rails(ctx.droids).flatMap(\.droids) }

    var body: some View {
        let tick = KitchenLayout.tick(tickets.map { KitchenLayout.elapsed($0, now: ctx.now) })
        TimelineView(.periodic(from: ctx.now, by: tick)) { tl in
            let now = ctx.now.addingTimeInterval(max(0, tl.date.timeIntervalSince(wallAnchor)))
            Group {
                if ctx.sizeClass == .strip { strip(now: now) } else { board(now: now) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(pal.bg)
        .onChange(of: ctx.now) { _, _ in wallAnchor = Date() }
        .animation(ctx.reduceMotion ? nil : DS.Motion.slow, value: ctx.droids.map(\.status))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kitchen. \(KitchenLayout.summary(ctx.droids))")
    }

    // MARK: Board (column, compact, regular, large)

    private func board(now: Date) -> some View {
        GeometryReader { geo in
            let m = self.m
            let width = geo.size.width - 2 * m.pad
            let footer = KitchenLayout.footer(ctx.droids)
            let railsHeight = geo.size.height - 2 * m.pad - 18 - DS.space(2) - (footer == nil ? 0 : 24)
            let fit = KitchenLayout.fit(width: Double(width), minTicket: Double(m.minTicket), gap: Double(m.gap))
            let plan = KitchenLayout.plan(KitchenLayout.rails(ctx.droids), perLine: fit.perLine, height: Double(railsHeight),
                                          lineHeight: Double(m.ticketHeight + m.clip + m.gap),
                                          railOverhead: Double(m.label))
            VStack(alignment: .leading, spacing: DS.space(2)) {
                header
                if ctx.droids.isEmpty {
                    quiet("Kitchen closed")
                } else if plan.rails.isEmpty {
                    quiet("Nothing cooking")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(plan.rails.enumerated()), id: \.element.name) { i, rail in
                            railView(rail, shown: plan.shown(i), hidden: plan.hidden(i), perLine: plan.perLine,
                                     ticketWidth: CGFloat(fit.ticket), width: width, now: now)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .clipped()
                }
                if let footer { footerRow(footer) }
            }
            .padding(m.pad)
        }
    }

    /// Only counts that aren't zero; on a calm kitchen this is just "12 cooking".
    /// When the words don't fit, the cooking count goes first (the rails show it anyway).
    private var header: some View {
        let all = KitchenLayout.headline(ctx.droids)
        return ViewThatFits(in: .horizontal) {
            headerRow(all)
            headerRow(all.filter { $0.status != .working })
        }
        .frame(maxWidth: .infinity, minHeight: 18, maxHeight: 18, alignment: .leading)
    }

    private func headerRow(_ items: [(count: Int, word: String, status: ModeStatus)]) -> some View {
        HStack(spacing: DS.space(3)) {
            ForEach(items, id: \.word) { item in
                Text("\(item.count) \(item.word)")
                    .dsLabel(item.status == .waiting ? pal.accent : item.status == .error ? pal.error : pal.text2, in: pal)
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(ctx.reduceMotion ? .identity : .numericText())
            }
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(pal.sans(13)).foregroundStyle(pal.text2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func railView(_ rail: KitchenLayout.Rail, shown: Int, hidden: Int, perLine: Int, ticketWidth: CGFloat,
                          width: CGFloat, now: Date) -> some View {
        let m = self.m
        let list = Array(rail.droids.prefix(shown))
        let starts = Array(stride(from: 0, to: max(list.count, 1), by: max(perLine, 1)))
        let ask = rail.kind == .ask
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DS.space(1)) {
                Text(rail.name).dsLabel(ask ? pal.accent : pal.text2, in: pal).lineLimit(1).truncationMode(.tail)
                Text("\(rail.droids.count)").dsLabel(ask ? pal.accent : pal.faint, in: pal)
                Spacer(minLength: DS.space(2))
                if hidden > 0 { more(hidden, of: rail) }
            }
            .frame(width: width, height: m.label, alignment: .bottomLeading)
            ForEach(starts, id: \.self) { start in
                let slice = Array(list[min(start, list.count)..<min(start + perLine, list.count)])
                RailLine(width: width, accent: ask, drawn: start == 0) {
                    HStack(alignment: .top, spacing: m.gap) {
                        ForEach(slice) { d in
                            ticket(d, width: ticketWidth, now: now)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                }
                .frame(height: m.ticketHeight + m.clip + m.gap, alignment: .topLeading)
            }
        }
    }

    private func footerRow(_ text: String) -> some View {
        let names = (KitchenLayout.resting(ctx.droids) + KitchenLayout.pass(ctx.droids)).map { titles[$0.id] ?? $0.title }
        return Text(text).dsLabel(pal.faint, in: pal).lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 16, alignment: .leading)
            .padding(.top, DS.space(2))
            .overlay(alignment: .top) { Rectangle().fill(pal.line).frame(height: DS.Stroke.line) }
            .help(names.prefix(20).joined(separator: "\n") + (names.count > 20 ? "\n+\(names.count - 20) more" : ""))
    }

    // MARK: Strip

    private func strip(now: Date) -> some View {
        GeometryReader { geo in
            let m = self.m
            let footer = KitchenLayout.footer(ctx.droids)
            let summaryW: CGFloat = geo.size.width >= 600 ? 120 : 0
            let footW: CGFloat = footer == nil ? 0 : 110
            let width = geo.size.width - summaryW - footW - 2 * m.pad - 2 * DS.space(3)
            let all = tickets
            let fit = KitchenLayout.fit(width: Double(width), minTicket: Double(m.minTicket), gap: Double(m.gap))
            let cap = fit.perLine
            let shown = all.count <= cap ? all.count : max(0, cap - 1)
            HStack(alignment: .center, spacing: DS.space(3)) {
                if summaryW > 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(KitchenLayout.headline(ctx.droids).prefix(2), id: \.word) { item in
                            Text("\(item.count) \(item.word)")
                                .dsLabel(item.status == .waiting ? pal.accent : item.status == .error ? pal.error : pal.text2, in: pal)
                                .lineLimit(1)
                        }
                    }
                    .frame(width: summaryW, alignment: .leading)
                }
                RailLine(width: width, accent: all.first?.status == .waiting) {
                    HStack(alignment: .top, spacing: m.gap) {
                        if all.isEmpty {
                            Text(ctx.droids.isEmpty ? "Kitchen closed" : "Nothing cooking")
                                .font(pal.sans(13)).foregroundStyle(pal.text2).padding(.top, m.clip + 4)
                        }
                        ForEach(all.prefix(shown)) { d in
                            ticket(d, width: CGFloat(fit.ticket), now: now)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        if shown < all.count {
                            more(all.count - shown, of: nil).frame(minHeight: m.ticketHeight).padding(.top, m.clip)
                        }
                    }
                }
                .frame(width: width, height: m.ticketHeight + m.clip, alignment: .topLeading)
                if let footer {
                    Text(footer).dsLabel(pal.faint, in: pal).lineLimit(2).frame(width: footW, alignment: .leading)
                }
            }
            .padding(.horizontal, m.pad)
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: Pieces

    private func ticket(_ d: ModeDroid, width: CGFloat, now: Date) -> some View {
        KitchenTicket(droid: d, title: titles[d.id] ?? d.title, style: m.style,
                      size: CGSize(width: width, height: m.ticketHeight), clip: m.clip,
                      seconds: KitchenLayout.elapsed(d, now: now), pal: pal)
            .onTapGesture { ctx.open(d.id) }
    }

    private func more(_ n: Int, of rail: KitchenLayout.Rail?) -> some View {
        Text("+\(n) more")
            .dsLabel(pal.text2, in: pal)
            .lineLimit(1)
            .fixedSize()
            .help(rail.map { r in r.droids.suffix(n).map { titles[$0.id] ?? $0.title }.joined(separator: "\n") } ?? "")
    }
}

/// A 1pt rail with tickets hanging from it.
private struct RailLine<Content: View>: View {
    @Environment(\.modePalette) private var pal
    let width: CGFloat
    let accent: Bool
    /// Only a rail's first line draws the bar; wrapped lines hang from the same rail.
    var drawn = true
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            if drawn {
                Rectangle().fill(accent ? pal.accent : pal.lineStrong).frame(width: width, height: DS.Stroke.line).offset(y: 2)
            }
            content
        }
        .frame(width: width, alignment: .topLeading)
    }
}

/// One order ticket clipped to the rail: the order (title) and its timer.
private struct KitchenTicket: View {
    let droid: ModeDroid
    let title: String
    let style: KitchenModeView.Style
    let size: CGSize
    let clip: CGFloat
    let seconds: TimeInterval?
    let pal: DS.Palette

    private var state: String {
        switch droid.status {
        case .waiting: return "needs you"
        case .error: return "error"
        case .working: return "cooking"
        case .idle: return "resting"
        case .done: return "served"
        }
    }

    private var timerInk: Color {
        droid.status == .waiting ? pal.accent : droid.status == .error ? pal.error : pal.text2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(droid.status == .waiting ? pal.accent : pal.lineStrong)
                .frame(width: 8, height: clip).padding(.leading, 8)
            Group { if style == .card { card } else { slip } }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: DS.Radius.xs).fill(pal.surface))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).stroke(border, lineWidth: DS.Stroke.line))
                .contentShape(Rectangle())
        }
        .help("\(droid.title)\n\(state) · \(KitchenLayout.timer(seconds))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(droid.title), \(state), \(KitchenLayout.timer(seconds))")
    }

    private var border: Color {
        droid.status == .waiting ? pal.accent : droid.status == .error ? pal.error : pal.line
    }

    private var card: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.space(2)) {
            Text(title).font(pal.sans(13)).foregroundStyle(pal.text)
                .lineLimit(2).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                Text(KitchenLayout.timer(seconds)).font(pal.mono(10)).monospacedDigit().foregroundStyle(timerInk)
                if droid.status == .error { Text("error").dsLabel(pal.error, in: pal) }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private var slip: some View {
        HStack(spacing: DS.space(2)) {
            Text(title).font(pal.sans(13)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            Text(KitchenLayout.timer(seconds)).font(pal.mono(10)).monospacedDigit().foregroundStyle(timerInk).lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity)
    }
}

private func kitchenPreview(_ size: HUDSizeClass, count: Int = 12, palette: DS.Palette = .dark) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count), palette: palette)
    return KitchenModeView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
        .environment(\.modePalette, palette)
}

#Preview("Kitchen · strip") { kitchenPreview(.strip) }
#Preview("Kitchen · column") { kitchenPreview(.column) }
#Preview("Kitchen · compact") { kitchenPreview(.compact) }
#Preview("Kitchen · regular") { kitchenPreview(.regular) }
#Preview("Kitchen · large") { kitchenPreview(.large) }
#Preview("Kitchen · large · 60") { kitchenPreview(.large, count: 60) }
#Preview("Kitchen · regular · 1") { kitchenPreview(.regular, count: 1) }
#Preview("Kitchen · regular · empty") { kitchenPreview(.regular, count: 0) }
#Preview("Kitchen · regular · light") { kitchenPreview(.regular, palette: .light) }
