import DroidHUDCore
import SwiftUI

enum KitchenMode {
    static let descriptor = ModeDescriptor(
        id: "kitchen", name: "Kitchen",
        blurb: "An order rail: droids are tickets with cook timers, needs-you tickets wait for the chef.",
        symbol: "fork.knife", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(KitchenModeView(ctx: $0)) })
}

struct KitchenModeView: View {
    private var pal: DS.Palette { ctx.palette }
    let ctx: ModeContext

    /// How much a ticket can say at this size.
    enum Detail { case timer, brief, full }

    struct Metrics {
        let ticket: CGSize
        let detail: Detail
        let pad: CGFloat
        let gap: CGFloat = 6
        let clip: CGFloat = 6
        let label: CGFloat = 14
    }

    private var m: Metrics {
        switch ctx.sizeClass {
        case .strip: return Metrics(ticket: CGSize(width: 84, height: max(24, ctx.size.height - 22)), detail: .brief, pad: DS.space(3))
        case .column: return Metrics(ticket: CGSize(width: 58, height: 38), detail: .brief, pad: DS.space(3))
        case .compact: return Metrics(ticket: CGSize(width: 46, height: 30), detail: .timer, pad: DS.space(3))
        case .regular: return Metrics(ticket: CGSize(width: 84, height: 58), detail: .full, pad: DS.space(4))
        case .large: return Metrics(ticket: CGSize(width: 128, height: 70), detail: .full, pad: DS.space(4))
        }
    }

    private var served: [ModeDroid] { KitchenLayout.pass(ctx.droids) }
    private var waiting: Int { ctx.droids.filter { $0.status == .waiting }.count }

    var body: some View {
        Group {
            if ctx.sizeClass == .strip { strip } else { board }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(pal.bg)
        .animation(ctx.reduceMotion ? nil : DS.Motion.slow, value: ctx.droids.map(\.status))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kitchen. \(KitchenLayout.tally(ctx.droids))")
    }

    // MARK: Board (column, compact, regular, large)

    private var board: some View {
        GeometryReader { geo in
            let m = self.m
            let width = geo.size.width - 2 * m.pad
            let railsHeight = geo.size.height - 2 * m.pad - 16 - 22 - 2 * DS.space(2)
            let per = KitchenLayout.perLine(width: Double(width), ticket: Double(m.ticket.width), gap: Double(m.gap))
            let plan = KitchenLayout.plan(KitchenLayout.rails(ctx.droids), perLine: per, height: Double(railsHeight),
                                          lineHeight: Double(m.ticket.height + m.clip + m.gap),
                                          railOverhead: Double(m.label))
            VStack(alignment: .leading, spacing: DS.space(2)) {
                header
                if ctx.droids.isEmpty {
                    emptyRail(width: width)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(plan.rails.enumerated()), id: \.element.name) { i, rail in
                            railView(rail, shown: plan.shown(i), hidden: plan.hidden(i), perLine: plan.perLine,
                                     width: width)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .clipped()
                }
                Spacer(minLength: 0)
                passRow(width: width)
            }
            .padding(m.pad)
        }
    }

    private var header: some View {
        HStack(spacing: DS.space(2)) {
            Text("KITCHEN").dsLabel(pal.faint, in: pal)
            Spacer(minLength: DS.space(1))
            if waiting > 0 {
                Text("\(waiting) ASK CHEF").dsLabel(pal.accent, in: pal).lineLimit(1)
            }
            if waiting == 0 || ctx.size.width >= 400 {
                Text(lineTally).dsLabel(pal.faint, in: pal).lineLimit(1)
            }
        }
        .frame(height: 16)
    }

    private var lineTally: String {
        let line = ctx.droids.count - waiting - served.count
        return ctx.droids.isEmpty ? "CLOSED" : "\(line) ON THE LINE"
    }

    private func railView(_ rail: KitchenLayout.Rail, shown: Int, hidden: Int, perLine: Int, width: CGFloat) -> some View {
        let m = self.m
        let tickets = Array(rail.droids.prefix(shown))
        let lines = stride(from: 0, to: max(tickets.count + (hidden > 0 ? 1 : 0), 1), by: max(perLine, 1)).map { $0 }
        let ask = rail.kind == .ask
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DS.space(1)) {
                Text(rail.name.uppercased()).dsLabel(ask ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
                Text("\(rail.droids.count)").dsLabel(pal.faint, size: 9, in: pal)
            }
            .frame(height: m.label, alignment: .leading)
            ForEach(lines, id: \.self) { start in
                let slice = Array(tickets[min(start, tickets.count)..<min(start + perLine, tickets.count)])
                let showMore = hidden > 0 && start + perLine >= tickets.count + 1 && start <= tickets.count
                RailLine(width: width, accent: ask) {
                    HStack(alignment: .top, spacing: m.gap) {
                        ForEach(slice) { d in
                            ticket(d).transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        if showMore { more(hidden) }
                    }
                }
                .frame(height: m.ticket.height + m.clip + m.gap, alignment: .topLeading)
            }
        }
    }

    private func emptyRail(width: CGFloat) -> some View {
        RailLine(width: width, accent: false) {
            Text("No orders").font(pal.sans(11)).foregroundStyle(pal.text2)
                .padding(.top, m.clip + DS.space(2))
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Strip

    private var strip: some View {
        GeometryReader { geo in
            let m = self.m
            let summaryW: CGFloat = geo.size.width >= 600 ? 112 : 0
            let passW: CGFloat = 64
            let width = geo.size.width - summaryW - passW - 2 * m.pad - 2 * DS.space(3)
            let all = KitchenLayout.rails(ctx.droids).flatMap(\.droids)
            let cap = KitchenLayout.perLine(width: Double(width), ticket: Double(m.ticket.width), gap: Double(m.gap))
            let shown = all.count <= cap ? all.count : max(0, cap - 1)
            HStack(alignment: .center, spacing: DS.space(3)) {
                if summaryW > 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("KITCHEN").dsLabel(pal.faint, in: pal)
                        if waiting > 0 {
                            Text("\(waiting) ASK CHEF").dsLabel(pal.accent, in: pal)
                        } else {
                            Text(lineTally).dsLabel(pal.text2, in: pal).lineLimit(1)
                        }
                    }
                    .frame(width: summaryW, alignment: .leading)
                }
                RailLine(width: width, accent: false) {
                    HStack(alignment: .top, spacing: m.gap) {
                        if all.isEmpty {
                            Text("No orders").font(pal.sans(11)).foregroundStyle(pal.text2).padding(.top, m.clip)
                        }
                        ForEach(all.prefix(shown)) { d in
                            ticket(d).transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        if shown < all.count { more(all.count - shown) }
                    }
                }
                .frame(width: width, height: m.ticket.height + m.clip, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PASS").dsLabel(pal.faint, in: pal)
                    Text("✓ \(served.count)").font(pal.mono(13)).foregroundStyle(served.isEmpty ? pal.faint : pal.text)
                        .contentTransition(ctx.reduceMotion ? .identity : .numericText())
                }
                .frame(width: passW, alignment: .leading)
            }
            .padding(.horizontal, m.pad)
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: Pieces

    private func ticket(_ d: ModeDroid) -> some View {
        KitchenTicket(droid: d, detail: m.detail, size: m.ticket, clip: m.clip, now: ctx.now)
            .onTapGesture { ctx.open(d.id) }
    }

    private func more(_ n: Int) -> some View {
        Text("+\(n)")
            .font(pal.mono(9))
            .foregroundStyle(pal.text2)
            .frame(width: min(m.ticket.width, 40), height: m.ticket.height)
            .padding(.top, m.clip)
    }

    private func passRow(width: CGFloat) -> some View {
        let plate: CGFloat = 16
        let labelW: CGFloat = 40, countW: CGFloat = 80, moreW: CGFloat = 28
        let fit = KitchenLayout.plates(served.count, width: Double(width - labelW - countW - moreW - 8),
                                       plate: Double(plate), gap: 4)
        return HStack(spacing: 4) {
            Text("PASS").dsLabel(pal.faint, in: pal).frame(width: labelW, alignment: .leading)
            ForEach(served.prefix(fit.shown)) { d in
                ZStack {
                    Circle().stroke(pal.text3, lineWidth: DS.Stroke.line)
                    Text("✓").font(pal.mono(8)).foregroundStyle(pal.text2)
                }
                .frame(width: plate, height: plate)
                .help(d.title)
                .onTapGesture { ctx.open(d.id) }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
            if fit.hidden > 0 { Text("+\(fit.hidden)").font(pal.mono(9)).foregroundStyle(pal.text2) }
            Spacer(minLength: 0)
            Text("\(served.count) SERVED").dsLabel(served.isEmpty ? pal.faint : pal.text2, in: pal)
                .lineLimit(1).frame(width: countW, alignment: .trailing)
        }
        .frame(height: 22)
        .overlay(alignment: .top) { Rectangle().fill(pal.line).frame(height: DS.Stroke.line).offset(y: -DS.space(1)) }
    }
}

/// A 1pt rail with tickets hanging from it.
private struct RailLine<Content: View>: View {
    @Environment(\.modePalette) private var pal
    let width: CGFloat
    let accent: Bool
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(accent ? pal.accent : pal.lineStrong).frame(width: width, height: DS.Stroke.line).offset(y: 2)
            content
        }
        .frame(width: width, alignment: .topLeading)
    }
}

/// One order ticket clipped to the rail.
private struct KitchenTicket: View {
    @Environment(\.modePalette) private var pal
    let droid: ModeDroid
    let detail: KitchenModeView.Detail
    let size: CGSize
    let clip: CGFloat
    let now: Date

    private var p: DS.Palette { pal }
    private var seconds: TimeInterval? { KitchenLayout.elapsed(droid, now: now) }

    private var ink: Color {
        switch droid.status {
        case .waiting: return p.accent
        case .error: return p.error
        case .working: return p.text
        case .idle, .done: return p.text3
        }
    }

    private var tag: String {
        switch droid.status {
        case .waiting: return "ASK CHEF"
        case .error: return "86'D"
        case .working: return "COOKING"
        case .idle: return "RESTING"
        case .done: return "SERVED"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(droid.status == .waiting ? p.accent : p.lineStrong).frame(width: 8, height: clip)
            card.frame(width: size.width, height: size.height)
        }
        .help("\(droid.title) · \(tag.lowercased()) · \(KitchenLayout.timer(seconds))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(droid.title), \(tag.lowercased()), \(KitchenLayout.timer(seconds))")
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 2) {
            if detail == .full {
                Text(tag).font(pal.mono(8)).tracking(0.6).foregroundStyle(droid.status == .working ? p.text3 : ink)
                    .lineLimit(1)
            }
            if detail != .timer {
                Text(droid.title)
                    .font(detail == .full ? pal.sans(11) : pal.mono(9))
                    .foregroundStyle(droid.status == .idle ? p.text2 : p.text)
                    .lineLimit(detail == .full ? 2 : 1)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                Text(detail == .timer && droid.status == .waiting ? "ASK" : KitchenLayout.timer(seconds))
                    .font(pal.mono(detail == .full ? 10 : 9))
                    .monospacedDigit()
                    .foregroundStyle(droid.status == .working ? p.text2 : ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if droid.status == .waiting && detail != .timer {
                    Text("!").font(pal.mono(10, weight: .medium)).foregroundStyle(p.accent)
                }
            }
            if droid.status == .working { heatBar }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: DS.Radius.xs).fill(p.surface))
        .overlay(border)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var border: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.xs)
        switch droid.status {
        case .waiting: shape.stroke(p.accent, lineWidth: DS.Stroke.line)
        case .error: shape.stroke(p.error, lineWidth: DS.Stroke.line)
        case .idle: shape.stroke(p.line, style: StrokeStyle(lineWidth: DS.Stroke.line, dash: [2, 2]))
        default: shape.stroke(p.line, lineWidth: DS.Stroke.line)
        }
    }

    private var heatBar: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(p.line)
                Rectangle().fill(p.text2).frame(width: g.size.width * KitchenLayout.heat(seconds))
            }
        }
        .frame(height: 1)
    }
}

private func kitchenPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return KitchenModeView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Kitchen · strip") { kitchenPreview(.strip) }
#Preview("Kitchen · column") { kitchenPreview(.column) }
#Preview("Kitchen · compact") { kitchenPreview(.compact) }
#Preview("Kitchen · regular") { kitchenPreview(.regular) }
#Preview("Kitchen · large") { kitchenPreview(.large) }
#Preview("Kitchen · large · 60") { kitchenPreview(.large, count: 60) }
#Preview("Kitchen · regular · 1") { kitchenPreview(.regular, count: 1) }
#Preview("Kitchen · regular · empty") { kitchenPreview(.regular, count: 0) }
