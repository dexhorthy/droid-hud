import DroidHUDCore
import SwiftUI

enum KanbanMode {
    static let descriptor = ModeDescriptor(
        id: "kanban", name: "Kanban", blurb: "A board with one column per status; crowded columns taper to chips.",
        symbol: "rectangle.split.3x1", category: .classic, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(KanbanView(ctx: $0)) })
}

extension KanbanStatus {
    init(_ s: ModeStatus) {
        switch s {
        case .working: self = .working
        case .waiting: self = .waiting
        case .idle: self = .idle
        case .error: self = .error
        case .done: self = .done
        }
    }

    var mode: ModeStatus {
        switch self {
        case .working: return .working
        case .waiting: return .waiting
        case .idle: return .idle
        case .error: return .error
        case .done: return .done
        }
    }
}

struct KanbanView: View {
    private var pal: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var hovered: String?

    private var arrangement: KanbanArrangement {
        switch ctx.sizeClass {
        case .strip: return .strip
        // Five side-by-side lanes need about 110pt each before a title is readable; narrower windows stack them.
        case .column: return .stack
        case .regular: return ctx.size.width >= 600 ? .columns : .stack
        default: return .columns
        }
    }

    private var metrics: KanbanMetrics {
        var m = KanbanMetrics()
        m.cardHeight = 46
        if ctx.sizeClass == .large { m.cardHeight = 50; m.laneGap = 8 }
        if ctx.sizeClass == .compact { m.laneGap = 4; m.collapsedWidth = 22; m.headerHeight = 20 }
        return m
    }

    var body: some View {
        let pad: CGFloat = ctx.sizeClass == .strip ? DS.space(2) : DS.space(3)
        let rect = CGRect(x: 0, y: 0, width: max(0, ctx.size.width - pad * 2), height: max(0, ctx.size.height - pad * 2))
        let items = ctx.droids.map {
            KanbanItem(id: $0.id, status: KanbanStatus($0.status), startedAt: $0.startedAt,
                       lastActivity: $0.lastActivity, progress: $0.progress)
        }
        let board = KanbanLayout.board(items, in: rect, arrangement: arrangement, metrics: metrics)
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        ZStack(alignment: .topLeading) {
            ForEach(board.lanes, id: \.status) { lane in
                KanbanLaneView(lane: lane, strip: arrangement == .strip)
                ForEach(lane.cards, id: \.id) { slot in
                    if let d = byId[slot.id] {
                        KanbanCard(droid: d, slot: slot, now: ctx.now, hovered: hovered == d.id)
                            .frame(width: slot.rect.width, height: slot.rect.height)
                            .offset(x: slot.rect.minX, y: slot.rect.minY)
                            .onHover { inside in
                                if inside { hovered = d.id } else if hovered == d.id { hovered = nil }
                            }
                            .onTapGesture { ctx.open(d.id) }
                            .help("\(d.title) · \(d.status.label) · \(KanbanLayout.ageLabel(KanbanLayout.timeInLane(item(d), now: ctx.now)))")
                    }
                }
                if let r = lane.overflowRect, !lane.hidden.isEmpty {
                    Text("+\(lane.hidden.count)").font(pal.mono(9)).foregroundStyle(pal.text2)
                        .lineLimit(1).fixedSize()
                        .frame(width: r.width, height: r.height, alignment: .leading)
                        .offset(x: r.minX, y: r.minY)
                        .help(lane.hidden.compactMap { byId[$0]?.title }.prefix(12).joined(separator: "\n"))
                }
            }
            if ctx.droids.isEmpty {
                Text("No droids on the board").font(pal.sans(11)).foregroundStyle(pal.text2)
                    .frame(width: rect.width, height: rect.height)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .padding(pad)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }

    private func item(_ d: ModeDroid) -> KanbanItem {
        KanbanItem(id: d.id, status: KanbanStatus(d.status), startedAt: d.startedAt, lastActivity: d.lastActivity,
                   progress: d.progress)
    }
}

/// A flat lane panel with its header. Orange appears only on the "Needs you" header when it has droids.
private struct KanbanLaneView: View {
    @Environment(\.modePalette) private var pal
    let lane: KanbanLane
    let strip: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: strip ? DS.Radius.md : DS.Radius.lg)
        let hot = lane.status == .waiting && lane.count > 0
        ZStack(alignment: .topLeading) {
            shape.fill(lane.collapsed ? pal.bg : pal.surface)
            shape.strokeBorder(pal.line, lineWidth: DS.Stroke.line)
            header(hot: hot)
                .frame(width: lane.header.width, height: lane.header.height)
            if !strip && !lane.collapsed {
                Rectangle().fill(pal.line).frame(width: lane.frame.width, height: DS.Stroke.hairline)
                    .offset(y: lane.header.height - 1)
            }
        }
        .frame(width: lane.frame.width, height: lane.frame.height)
        .offset(x: lane.frame.minX, y: lane.frame.minY)
        .help("\(lane.status.label) · \(lane.count)")
    }

    @ViewBuilder private func header(hot: Bool) -> some View {
        let color = hot ? pal.accent : pal.text3
        // Tracked mono labels need more room than the layout's width rule assumes.
        let style: KanbanHeaderStyle = lane.headerStyle == .short && lane.frame.width < 72 ? .glyph : lane.headerStyle
        switch style {
        case .glyph:
            HStack(spacing: 4) {
                KanbanStatusMark(status: lane.status.mode)
                if lane.count > 0 { Text("\(lane.count)").font(pal.mono(9)).monospacedDigit().foregroundStyle(color) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .short, .full:
            HStack(spacing: 4) {
                Text(style == .full ? lane.status.label : lane.status.shortLabel)
                    .dsLabel(color, size: strip ? 9 : 10, in: pal).lineLimit(1)
                Spacer(minLength: 2)
                Text("\(lane.count)").font(pal.mono(9)).monospacedDigit().foregroundStyle(color)
            }
            .padding(.horizontal, strip ? 4 : 8)
            .frame(maxHeight: .infinity)
        }
    }
}

/// A droid at the density its slot allows: card, row, pill or chip.
private struct KanbanCard: View {
    @Environment(\.modePalette) private var pal
    let droid: ModeDroid
    let slot: KanbanCardSlot
    let now: Date
    let hovered: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: slot.density == .chip ? DS.Radius.xs : DS.Radius.md)
        let age = KanbanLayout.timeInLane(
            KanbanItem(id: droid.id, status: KanbanStatus(droid.status), startedAt: droid.startedAt,
                       lastActivity: droid.lastActivity), now: now)
        ZStack(alignment: .topLeading) {
            shape.fill(hovered ? pal.hover : pal.bg)
            shape.strokeBorder(hovered ? pal.lineStrong : pal.line, lineWidth: DS.Stroke.line)
            switch slot.density {
            case .card: card(age)
            case .row, .pill: row(age)
            case .chip: KanbanStatusMark(status: droid.status, small: true).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .contentShape(shape)
    }

    private func card(_ age: TimeInterval?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                KanbanStatusMark(status: droid.status)
                Text(droid.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
            }
            HStack(spacing: 6) {
                Text((droid.workstream ?? droid.machine ?? "—").uppercased())
                    .font(pal.mono(9)).tracking(0.7).foregroundStyle(pal.text3)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 2)
                AgingDots(level: KanbanLayout.agingLevel(age))
                Text(KanbanLayout.ageLabel(age)).font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.text2)
            }
            Spacer(minLength: 0)
            if let p = droid.progress, droid.status == .working {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(pal.line)
                        Rectangle().fill(pal.text2).frame(width: g.size.width * CGFloat(min(max(p, 0), 1)))
                    }
                }
                .frame(height: 2)
            }
        }
        .padding(.horizontal, 8).padding(.top, 7).padding(.bottom, 6)
    }

    private func row(_ age: TimeInterval?) -> some View {
        HStack(spacing: 6) {
            KanbanStatusMark(status: droid.status, small: slot.density == .pill)
            Text(droid.title).font(pal.sans(slot.density == .pill ? 10 : 11)).foregroundStyle(pal.text2)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 2)
            if slot.rect.width >= 110 {
                Text(KanbanLayout.ageLabel(age)).font(pal.mono(9)).monospacedDigit()
                    .foregroundStyle(pal.text3).fixedSize()
            }
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity)
    }
}

/// Kanban "aging" dots: how long the droid has sat in this column (4 steps, filled = older).
private struct AgingDots: View {
    @Environment(\.modePalette) private var pal
    let level: Int
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(i < level ? pal.text2 : pal.line).frame(width: 3, height: 3)
            }
        }
    }
}

/// Status glyph that reads without colour.
private struct KanbanStatusMark: View {
    @Environment(\.modePalette) private var pal
    let status: ModeStatus
    var small = false
    var body: some View {
        let s: CGFloat = small ? 5 : 6
        ZStack {
            switch status {
            case .working: Circle().fill(pal.status(.working)).frame(width: s, height: s)
            case .waiting:
                Circle().fill(pal.status(.waiting)).frame(width: s, height: s)
                if !small { Circle().strokeBorder(pal.status(.waiting), lineWidth: 1).frame(width: 10, height: 10) }
            case .idle: Circle().strokeBorder(pal.status(.idle), lineWidth: 1).frame(width: s, height: s)
            case .error: Rectangle().fill(pal.status(.error)).frame(width: s, height: s)
            case .done:
                Image(systemName: "checkmark").font(.system(size: small ? 6 : 7, weight: .light))
                    .foregroundStyle(pal.status(.done))
            }
        }
        .frame(width: small ? 8 : 10, height: small ? 8 : 10)
    }
}

#Preview("Kanban · strip") { KanbanView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Kanban · column") { KanbanView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Kanban · compact") { KanbanView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Kanban · regular") { KanbanView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Kanban · large") { KanbanView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Kanban · 60 droids") { KanbanView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Kanban · empty") { KanbanView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
