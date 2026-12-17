import DroidHUDCore
import SwiftUI

enum RaidFramesMode {
    static let descriptor = ModeDescriptor(
        id: "raid-frames", name: "Raid Frames",
        blurb: "MMO party frames: health is progress, mana is tokens, aggro means a droid needs you.",
        symbol: "square.grid.3x2", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(RaidFramesView(ctx: $0)) })
}

private typealias RF = RaidFramesLayout

struct RaidFramesView: View {

    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    private var units: [RF.Unit] {
        ctx.droids.map {
            RF.Unit(id: $0.id, title: $0.title, status: RF.Status(rawValue: $0.status.rawValue) ?? .idle,
                    group: $0.workstream, startedAt: $0.startedAt, lastActivity: $0.lastActivity,
                    progress: $0.progress, tokens: $0.tokens)
        }
    }

    var body: some View {
        let units = self.units
        let size = ctx.size
        ZStack(alignment: .topLeading) {
            palette.bg
            if units.isEmpty {
                VStack(spacing: DS.space(1)) {
                    Text("Raid empty").dsLabel(palette.text2, in: palette)
                    Text("0 units in range").font(palette.mono(9)).foregroundStyle(palette.faint)
                }
                .frame(width: size.width, height: size.height)
            } else if ctx.sizeClass == .strip {
                strip(units, size: size)
            } else {
                stacked(units, size: size)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Layouts

    private func strip(_ units: [RF.Unit], size: CGSize) -> some View {
        let pad = DS.space(2)
        let summaryW: CGFloat = size.width >= 700 ? 120 : 0
        let rect = CGRect(x: pad + summaryW + (summaryW > 0 ? DS.space(2) : 0), y: pad,
                          width: max(0, size.width - pad * 2 - summaryW - (summaryW > 0 ? DS.space(2) : 0)),
                          height: max(0, size.height - pad * 2))
        let plan = RF.flat(order: RF.ordered(units), in: rect, gap: DS.space(1),
                           minCell: CGSize(width: 108, height: min(24, rect.height)),
                           maxCell: CGSize(width: 150, height: min(48, rect.height)))
        return ZStack(alignment: .topLeading) {
            if summaryW > 0 {
                summaryBlock(RF.summary(units), vertical: true)
                    .frame(width: summaryW, height: rect.height, alignment: .leading)
                    .offset(x: pad, y: pad)
            }
            frames(plan, units: units)
        }
    }

    private func stacked(_ units: [RF.Unit], size: CGSize) -> some View {
        let pad = ctx.sizeClass == .compact ? DS.space(2) : DS.space(3)
        let headerH: CGFloat = 18
        let rect = CGRect(x: pad, y: pad + headerH + DS.space(2), width: max(0, size.width - pad * 2),
                          height: max(0, size.height - pad * 2 - headerH - DS.space(2)))
        let plan: RF.Plan
        switch ctx.sizeClass {
        case .regular, .large:
            plan = RF.grouped(RF.parties(units), in: rect, gap: DS.space(1), headerHeight: 18,
                              minCell: CGSize(width: 96, height: 28),
                              maxCell: CGSize(width: ctx.sizeClass == .large ? 180 : 200, height: 50))
        case .column:
            plan = RF.flat(order: RF.ordered(units), in: rect, gap: DS.space(1),
                           minCell: CGSize(width: 90, height: 24), maxCell: CGSize(width: 240, height: 50))
        default:
            plan = RF.flat(order: RF.ordered(units), in: rect, gap: DS.space(1),
                           minCell: CGSize(width: 48, height: 18), maxCell: CGSize(width: 220, height: 44))
        }
        return ZStack(alignment: .topLeading) {
            HStack(spacing: DS.space(2)) {
                Text("Raid").dsLabel(palette.text, in: palette)
                Rectangle().fill(palette.line).frame(width: DS.hairline, height: 10)
                summaryBlock(RF.summary(units), vertical: false)
                Spacer(minLength: 0)
            }
            .frame(width: rect.width, height: headerH)
            .offset(x: pad, y: pad)
            frames(plan, units: units)
        }
    }

    private func frames(_ plan: RF.Plan, units: [RF.Unit]) -> some View {
        let maxTokens = units.compactMap(\.tokens).max() ?? 0
        return ZStack(alignment: .topLeading) {
            ForEach(Array(plan.headers.enumerated()), id: \.offset) { _, h in
                HStack(spacing: DS.space(1)) {
                    Text(h.name).dsLabel(palette.text2, size: 9, in: palette).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    Text("\(h.count)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                }
                .frame(width: h.rect.width, height: h.rect.height - 4, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: DS.Stroke.hairline) }
                .offset(x: h.rect.minX, y: h.rect.minY)
            }
            ForEach(plan.cells, id: \.member) { cell in
                RaidUnitFrame(unit: units[cell.member], maxTokens: maxTokens, now: ctx.now,
                              reduceMotion: ctx.reduceMotion)
                    .frame(width: cell.rect.width, height: cell.rect.height)
                    .contentShape(Rectangle())
                    .onTapGesture { ctx.open(units[cell.member].id) }
                    .help("\(units[cell.member].title) · \(ModeStatus(rawValue: units[cell.member].status.rawValue)?.label ?? "")")
                    .offset(x: cell.rect.minX, y: cell.rect.minY)
            }
            if let r = plan.overflowRect, plan.overflow > 0 {
                Text("+\(plan.overflow)")
                    .font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.text2)
                    .frame(width: r.width, height: r.height)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                        .strokeBorder(palette.line, style: StrokeStyle(lineWidth: DS.hairline, dash: [2, 3])))
                    .help("\(plan.overflow) more droids")
                    .offset(x: r.minX, y: r.minY)
            }
        }
    }

    private func summaryBlock(_ s: RF.Summary, vertical: Bool) -> some View {
        let items: [(String, Int, Color)] = [
            ("Agr", s.aggro, s.aggro > 0 ? palette.accent : palette.faint),
            ("Dn", s.down, s.down > 0 ? palette.status(.error) : palette.faint),
            ("Cst", s.casting, palette.text2),
            ("Clr", s.clear, palette.text2),
        ]
        let shown = ctx.sizeClass == .compact || ctx.sizeClass == .column ? Array(items.prefix(2)) : items
        return Group {
            if vertical {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Raid · \(s.total)").dsLabel(palette.text, size: 9, in: palette)
                    HStack(spacing: DS.space(2)) {
                        ForEach(shown, id: \.0) { item in stat(item) }
                    }
                }
            } else {
                HStack(spacing: DS.space(2)) {
                    Text("\(s.total)").font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.text2)
                    ForEach(shown, id: \.0) { item in stat(item) }
                }
            }
        }
    }

    private func stat(_ item: (String, Int, Color)) -> some View {
        HStack(spacing: 3) {
            Text(item.0).dsLabel(palette.faint, size: 8, in: palette)
            Text("\(item.1)").font(palette.mono(9)).monospacedDigit().foregroundStyle(item.2)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// One unit frame: the health bar fills the body, names sit on top, mana runs underneath.
struct RaidUnitFrame: View {
    @Environment(\.modePalette) private var palette
    let unit: RaidFramesLayout.Unit
    let maxTokens: Int
    let now: Date
    let reduceMotion: Bool
    @State private var hover = false

    var body: some View {
        GeometryReader { geo in
            let m = RF.metrics(for: geo.size)
            let health = RF.health(unit)
            let status = ModeStatus(rawValue: unit.status.rawValue) ?? .idle
            let down = RF.isDown(unit)
            let dim = down || RF.isOutOfRange(unit, now: now)
            let aggro = RF.isAggro(unit)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(hover ? palette.hover : palette.surface)
                    .frame(width: m.health.width, height: m.health.height).offset(x: m.health.minX, y: m.health.minY)
                if let h = health, !down {
                    Rectangle().fill(palette.text.opacity(0.07))
                        .frame(width: m.health.width * h, height: m.health.height)
                        .offset(x: m.health.minX, y: m.health.minY)
                    Rectangle().fill(palette.status(status))
                        .frame(width: m.health.width * h, height: 2)
                        .offset(x: m.health.minX, y: m.health.maxY - 2)
                }
                if let r = m.resource {
                    Rectangle().fill(palette.sunken).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                    Rectangle().fill(palette.faint)
                        .frame(width: r.width * RF.resource(tokens: unit.tokens, maxTokens: maxTokens), height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }
                if m.maxNameChars > 0 {
                    HStack(spacing: 4) {
                        if status == .working, m.density != .micro {
                            RaidWorkingArc(reduceMotion: reduceMotion).frame(width: 7, height: 7)
                        }
                        Text(RF.truncate(unit.title, maxChars: m.maxNameChars - (status == .working && m.density != .micro ? 2 : 0)))
                            .font(palette.mono(m.fontSize)).foregroundStyle(dim ? palette.faint : palette.text)
                            .lineLimit(1)
                    }
                    .frame(width: m.name.width, height: m.name.height, alignment: .leading)
                    .offset(x: m.name.minX, y: m.name.minY)
                }
                if m.badge.width > 0 {
                    Text(RF.badge(unit, now: now))
                        .font(palette.mono(m.fontSize - 1)).tracking(0.6).monospacedDigit()
                        .foregroundStyle(aggro ? palette.accent : down ? palette.status(.error) : palette.text2)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: m.badge.width, height: m.badge.height, alignment: .trailing)
                        .offset(x: m.badge.minX, y: m.badge.minY)
                }
                if let d = m.detail, m.maxDetailChars > 0 {
                    Text(RF.truncate(RF.detail(unit, now: now), maxChars: m.maxDetailChars))
                        .font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint).lineLimit(1)
                        .frame(width: d.width, height: d.height, alignment: .leading)
                        .offset(x: d.minX, y: d.minY)
                }
                let debuffs = Array(RF.debuffs(unit, now: now).prefix(m.maxDebuffs))
                ForEach(Array(debuffs.enumerated()), id: \.offset) { i, deb in
                    let r = m.debuffRect(i)
                    Text(deb.glyph).font(palette.mono(6)).foregroundStyle(deb == .crashed ? palette.status(.error) : palette.text2)
                        .frame(width: r.width, height: r.height)
                        .overlay(RoundedRectangle(cornerRadius: 1)
                            .strokeBorder(deb == .crashed ? palette.status(.error) : palette.line, lineWidth: DS.hairline))
                        .help(deb.label)
                        .offset(x: r.minX, y: r.minY)
                }
                if m.density == .micro {
                    Circle().fill(palette.status(status)).frame(width: 4, height: 4)
                        .offset(x: geo.size.width - 7, y: 3)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                .strokeBorder(aggro ? palette.accent : (hover ? palette.lineStrong : palette.line),
                              lineWidth: aggro ? DS.Stroke.emphasis : DS.hairline))
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
        }
        .onHover { h in withAnimation(DS.Motion.fast) { hover = h } }
    }
}

/// The one allowed loop: a 1pt arc that turns once every 2.8s while a droid works.
struct RaidWorkingArc: View {
    @Environment(\.modePalette) private var palette
    let reduceMotion: Bool
    @State private var spin = false

    var body: some View {
        ZStack {
            Circle().strokeBorder(palette.line, lineWidth: DS.hairline)
            Circle().trim(from: 0, to: 0.3)
                .stroke(palette.status(.working), style: StrokeStyle(lineWidth: 1, lineCap: .butt))
                .rotationEffect(.degrees(spin ? 360 : 0))
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: DS.Motion.workingArcPeriod).repeatForever(autoreverses: false)) { spin = true }
        }
    }
}

#Preview("Raid · strip") { RaidFramesView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Raid · column") { RaidFramesView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Raid · compact") { RaidFramesView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Raid · regular") { RaidFramesView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Raid · large") { RaidFramesView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Raid · 60") { RaidFramesView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
