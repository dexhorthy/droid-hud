import DroidHUDCore
import SwiftUI

enum BigNumbersMode {
    static let descriptor = ModeDescriptor(
        id: "big-numbers", name: "Big Numbers", blurb: "A typographic stat wall: working, needs you, idle, errors, tokens.",
        symbol: "textformat.123", category: .data, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(BigNumbersView(ctx: $0)) })
}

struct BigNumbersView: View {
    private var pal: DS.Palette { ctx.palette }
    let ctx: ModeContext

    var body: some View {
        let entries = ctx.droids.map {
            BigNumbersLayout.Entry(id: $0.id, status: $0.status.rawValue, startedAt: $0.startedAt,
                                   lastActivity: $0.lastActivity, progress: $0.progress, tokens: $0.tokens)
        }
        let tally = BigNumbersLayout.Tally(entries)
        let size = BigNumbersLayout.Size(rawValue: ctx.sizeClass.rawValue) ?? .regular
        let outer: CGFloat = ctx.sizeClass == .strip ? 0 : DS.space(2)
        let box = CGSize(width: max(0, ctx.size.width - outer * 2), height: max(0, ctx.size.height - outer * 2))
        let tiles = BigNumbersLayout.tiles(in: box, size: size, tally: tally)
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        ZStack(alignment: .topLeading) {
            ForEach(tiles, id: \.metric) { tile in
                BigNumberTile(tile: tile, tally: tally, entries: entries, byId: byId, size: size, ctx: ctx)
                    .frame(width: tile.rect.width, height: tile.rect.height)
                    .offset(x: tile.rect.minX, y: tile.rect.minY)
            }
            Canvas { c, _ in
                var rules = Path()
                for t in tiles {
                    if t.ruleTrailing {
                        rules.move(to: CGPoint(x: t.rect.maxX.rounded() + 0.25, y: t.rect.minY + 6))
                        rules.addLine(to: CGPoint(x: t.rect.maxX.rounded() + 0.25, y: t.rect.maxY - 6))
                    }
                    if t.ruleBottom {
                        rules.move(to: CGPoint(x: t.rect.minX + 6, y: t.rect.maxY.rounded() + 0.25))
                        rules.addLine(to: CGPoint(x: t.rect.maxX - 6, y: t.rect.maxY.rounded() + 0.25))
                    }
                }
                c.stroke(rules, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
            }
            .frame(width: box.width, height: box.height)
            .allowsHitTesting(false)
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .padding(outer)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }
}

private struct BigNumberTile: View {
    private var pal: DS.Palette { ctx.palette }
    let tile: BigNumbersLayout.Tile
    let tally: BigNumbersLayout.Tally
    let entries: [BigNumbersLayout.Entry]
    let byId: [String: ModeDroid]
    let size: BigNumbersLayout.Size
    let ctx: ModeContext
    @State private var hovered = false

    private var metric: BigNumbersLayout.Metric { tile.metric }
    private var value: Int { tally.value(metric) }
    /// Orange only when droids are waiting on you.
    private var hot: Bool { metric == .needsYou && value > 0 }
    private var members: [BigNumbersLayout.Entry] { BigNumbersLayout.members(metric, in: entries) }

    var body: some View {
        let pad = BigNumbersLayout.padding(size)
        Group {
            if tile.isInline {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        label
                        caption
                    }
                    .frame(width: tile.labelWidth, alignment: .leading)
                    figure.frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        label
                        Spacer(minLength: 4)
                        if tile.isHero { caption }
                    }
                    .frame(height: 14)
                    Spacer(minLength: 0)
                    figure
                    if !tile.isHero { caption }
                    if tile.showsPips { pips.frame(height: 12).padding(.top, 2) }
                }
            }
        }
        .padding(pad)
        .background(hovered ? pal.hover : .clear)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { if let first = members.first { ctx.open(first.id) } }
        .help(help)
    }

    private var label: some View {
        Text(tile.isInline ? metric.shortLabel : metric.label)
            .dsLabel(hot ? pal.accent : pal.text3, in: pal)
            .lineLimit(1).truncationMode(.tail)
    }

    private var caption: some View {
        Text(BigNumbersLayout.caption(metric, entries: entries, now: ctx.now))
            .font(pal.mono(9)).foregroundStyle(pal.text2)
            .lineLimit(1).truncationMode(.tail)
    }

    private var figure: some View {
        let text = BigNumbersLayout.figureText(metric, tally: tally)
        let color: Color = hot ? pal.accent : (value == 0 ? pal.faint : pal.text)
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(text.digits)
                .font(pal.sans(tile.numberSize, weight: .light))
                .tracking(-tile.numberSize * 0.03)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(ctx.reduceMotion ? nil : DS.Motion.base, value: text.digits)
            if !text.unit.isEmpty {
                Text(text.unit).font(pal.mono(max(10, tile.numberSize * 0.3))).foregroundStyle(pal.text2)
            }
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }

    /// One mark per member droid (tokens get a share bar instead).
    @ViewBuilder private var pips: some View {
        if metric == .tokens {
            GeometryReader { g in
                let segs = BigNumbersLayout.tokenSegments(entries, width: g.size.width)
                ZStack(alignment: .leading) {
                    ForEach(Array(segs.enumerated()), id: \.offset) { _, s in
                        Rectangle().fill(s.id == nil ? pal.faint : pal.text2)
                            .frame(width: max(1, s.width), height: 2)
                            .offset(x: s.x)
                            .help(s.id.flatMap { byId[$0] }.map { "\($0.title) · \($0.tokens ?? 0) tokens" } ?? "Others")
                    }
                }
                .frame(height: g.size.height)
            }
        } else {
            GeometryReader { g in
                let row = BigNumbersLayout.pipRow(count: members.count, width: g.size.width)
                HStack(spacing: 4) {
                    ForEach(members.prefix(row.shown), id: \.id) { e in
                        Pip(status: byId[e.id]?.status ?? .idle)
                            .help(byId[e.id].map { "\($0.title) · \($0.status.label)" } ?? e.id)
                            .onTapGesture { ctx.open(e.id) }
                    }
                    if row.overflow > 0 {
                        Text("+\(row.overflow)").font(pal.mono(9)).foregroundStyle(pal.text3).fixedSize()
                    }
                }
                .frame(height: g.size.height)
            }
        }
    }

    private var help: String {
        let names = members.prefix(8).compactMap { byId[$0.id]?.title }
        let head = "\(metric.label): \(metric == .tokens ? "\(tally.tokens)" : "\(value)")"
        return ([head] + names).joined(separator: "\n")
    }
}

/// 6pt status glyph: filled dot, ring, square, hollow circle or check.
private struct Pip: View {
    @Environment(\.modePalette) private var pal
    let status: ModeStatus
    var body: some View {
        ZStack {
            switch status {
            case .working: Circle().fill(pal.status(.working)).frame(width: 6, height: 6)
            case .waiting: Circle().fill(pal.status(.waiting)).frame(width: 6, height: 6)
            case .error: Rectangle().fill(pal.status(.error)).frame(width: 6, height: 6)
            case .idle: Circle().strokeBorder(pal.status(.idle), lineWidth: 1).frame(width: 6, height: 6)
            case .done:
                Image(systemName: "checkmark").font(.system(size: 6, weight: .light)).foregroundStyle(pal.status(.done))
            }
        }
        .frame(width: 6, height: 6)
    }
}

#Preview("Big Numbers · strip") { BigNumbersView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Big Numbers · column") { BigNumbersView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Big Numbers · compact") { BigNumbersView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Big Numbers · regular") { BigNumbersView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Big Numbers · large") { BigNumbersView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Big Numbers · 60 droids") { BigNumbersView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Big Numbers · empty") { BigNumbersView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
