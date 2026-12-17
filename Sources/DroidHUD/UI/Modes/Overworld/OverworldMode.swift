import DroidHUDCore
import SwiftUI

enum OverworldMode {
    static let descriptor = ModeDescriptor(
        id: "overworld", name: "Overworld",
        blurb: "A top-down map: each workstream is a town, and droids walk, wait at the signpost, rest at the inn or line up at the gate.",
        symbol: "map", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(OverworldView(ctx: $0)) })
}

private typealias OW = OverworldLayout

private func owColour(_ s: ModeStatus, _ pal: DS.Palette) -> Color { s == .waiting ? pal.accent : pal.status(s) }

/// Time for walking sprites, kept to a whole number of steps so the wrap never jumps.
private func owTime(_ d: Date) -> Double {
    d.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: OW.stepPeriod * 10_000)
}

struct OverworldView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?

    var body: some View {
        let towns = OW.towns(ctx.droids)
        Group {
            if towns.isEmpty {
                VStack(spacing: DS.space(2)) {
                    Image(systemName: "map").font(.system(size: 18, weight: .light)).foregroundStyle(pal.faint)
                    Text("No towns yet").dsLabel(pal.faint, size: 9, in: pal)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch ctx.sizeClass {
                case .strip: OverworldStrip(ctx: ctx, towns: towns)
                case .column: column(towns)
                case .compact: map(towns, minCell: CGSize(width: 112, height: 92))
                case .regular, .large: map(towns, minCell: CGSize(width: 136, height: 108))
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private func map(_ towns: [OW.Town], minCell: CGSize) -> some View {
        let pad = DS.space(3)
        let footer: CGFloat = 18
        let full = CGSize(width: ctx.size.width - pad * 2, height: ctx.size.height - pad * 2)
        var fit = OW.grid(count: towns.count, in: full, minCell: minCell)
        if fit.shown < towns.count {
            fit = OW.grid(count: towns.count, in: CGSize(width: full.width, height: full.height - footer), minCell: minCell)
        }
        let shown = Array(towns.prefix(fit.shown))
        return ZStack(alignment: .topLeading) {
            ForEach(Array(shown.enumerated()), id: \.element.name) { i, town in
                let cell = fit.cells[i]
                OverworldTownView(ctx: ctx, town: town, hovered: $hovered)
                    .frame(width: cell.width, height: cell.height)
                    .offset(x: cell.minX, y: cell.minY)
            }
            if fit.shown < towns.count {
                OverworldOverflow(hidden: Array(towns.dropFirst(fit.shown)))
                    .frame(width: full.width, height: footer, alignment: .leading)
                    .offset(y: full.height - footer + 4)
            }
        }
        .frame(width: full.width, height: full.height, alignment: .topLeading)
        .padding(pad)
    }

    private func column(_ towns: [OW.Town]) -> some View {
        let pad = DS.space(3), gap: CGFloat = 8, minH: CGFloat = 132, footer: CGFloat = 18
        let avail = ctx.size.height - pad * 2
        var n = max(1, Int((avail + gap) / (minH + gap)))
        if n < towns.count { n = max(1, Int((avail - footer + gap) / (minH + gap))) }
        let shown = Array(towns.prefix(n))
        // When every town fits, towns share the height (up to a comfortable maximum).
        let cellH = shown.count == towns.count ? min(240, max(minH, (avail - gap * CGFloat(shown.count - 1)) / CGFloat(shown.count))) : minH
        return VStack(alignment: .leading, spacing: gap) {
            ForEach(shown, id: \.name) { town in
                OverworldTownView(ctx: ctx, town: town, hovered: $hovered).frame(height: cellH)
            }
            if shown.count < towns.count {
                OverworldOverflow(hidden: Array(towns.dropFirst(shown.count))).frame(height: footer)
            }
            Spacer(minLength: 0)
        }
        .padding(pad)
    }
}

/// "+3 towns · 2 need you" under a map that could not show every town.
struct OverworldOverflow: View {
    @Environment(\.modePalette) private var pal
    let hidden: [OverworldLayout.Town]
    var body: some View {
        let waiting = hidden.reduce(0) { $0 + $1.count(.waiting) }
        HStack(spacing: DS.space(2)) {
            Text("+\(hidden.count) town\(hidden.count == 1 ? "" : "s")").dsLabel(pal.faint, size: 9, in: pal)
            if waiting > 0 { Text("\(waiting) need you").dsLabel(pal.accent, size: 9, in: pal) }
        }
        .help(hidden.map(\.name).joined(separator: ", "))
    }
}

// MARK: - Town

struct OverworldTownView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let town: OverworldLayout.Town
    @Binding var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DS.space(2)) {
                Text(town.name).dsLabel(town.isWilds ? pal.faint : pal.text2, size: 9, in: pal).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if town.count(.waiting) > 0 {
                    Text("\(town.count(.waiting)) ?").font(pal.mono(9)).foregroundStyle(pal.accent).fixedSize()
                }
                Text("\(town.droids.count)").font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.faint).fixedSize()
            }
            .padding(.horizontal, DS.space(2))
            .frame(height: 18)
            .contentShape(Rectangle())
            .help("\(town.name) · \(OW.summary(town))")
            GeometryReader { geo in
                let map = CGRect(x: 16, y: 14, width: max(1, geo.size.width - 32), height: max(1, geo.size.height - 20))
                let animate = !ctx.reduceMotion && town.count(.working) > 0
                Group {
                    if animate {
                        TimelineView(.animation(minimumInterval: 1.0 / 15)) { tl in
                            Canvas { g, _ in draw(g, map: map, t: owTime(tl.date)) }
                        }
                    } else {
                        Canvas { g, _ in draw(g, map: map, t: 0) }
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hovered = hit(p, map: map)
                    case .ended: hovered = nil
                    }
                }
                .gesture(SpatialTapGesture().onEnded { v in
                    if let id = hit(v.location, map: map) { ctx.open(id) }
                })
                .help(hovered.flatMap { id in town.droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? town.name)
            }
        }
        .background(pal.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(pal.line, lineWidth: DS.Stroke.line))
    }

    /// Glyph scale: 1 in small towns, up to 2 in big ones so a large map is not mostly empty.
    private func scale(_ map: CGRect) -> CGFloat { min(2, max(1, min(map.width / 170, map.height / 105))) }

    private func hit(_ p: CGPoint, map: CGRect) -> String? {
        let place = OW.place(town, in: map, t: ctx.reduceMotion ? 0 : owTime(Date()), reduceMotion: ctx.reduceMotion, spacing: 9 * scale(map))
        return OW.hitTest(place.sprites.map(\.position), at: p, radius: 7).map { place.sprites[$0].id }
    }

    private func draw(_ g: GraphicsContext, map: CGRect, t: Double) {
        let pt = { (l: OW.Landmark) in OW.point(l, in: map) }
        let k = scale(map)
        // Paths between houses and down to the gate.
        var road = Path()
        road.move(to: pt(.house1)); road.addLine(to: pt(.house3)); road.addLine(to: pt(.house2)); road.addLine(to: pt(.house1))
        road.move(to: pt(.house2)); road.addLine(to: pt(.gate))
        road.move(to: pt(.house3)); road.addLine(to: pt(.gate))
        road.move(to: pt(.sign)); road.addLine(to: pt(.house1)); road.addLine(to: pt(.inn))
        g.stroke(road, with: .color(pal.line), style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: [2, 3]))

        for h in OW.houses { house(g, at: pt(h), w: 14 * k, h: 9 * k, colour: pal.lineStrong) }
        house(g, at: pt(.inn), w: 20 * k, h: 11 * k, colour: town.count(.idle) > 0 ? pal.text2 : pal.lineStrong)
        g.draw(Text("INN").font(pal.mono(7 * k)).foregroundColor(pal.faint), at: CGPoint(x: pt(.inn).x - 13 * k, y: pt(.inn).y + 2 * k), anchor: .trailing)
        sign(g, at: pt(.sign), lit: town.count(.waiting) > 0, k: k)
        ruin(g, at: pt(.ruin), lit: town.count(.error) > 0, k: k)
        gate(g, at: pt(.gate), k: k)

        let place = OW.place(town, in: map, t: t, reduceMotion: ctx.reduceMotion, spacing: 9 * k)
        for s in place.sprites { sprite(g, s, k: k) }
        for (l, n) in place.overflow {
            guard let p = place.overflowLabel[l] else { continue }
            if l == .square {
                // More walkers than the town shows: one badge with how many more are working.
                let label = g.resolve(Text("+\(n)").font(pal.mono(8 * k)).foregroundColor(pal.status(.working)))
                let sz = label.measure(in: CGSize(width: 100, height: 40))
                let box = CGRect(x: p.x - sz.width / 2 - 4 * k, y: p.y - sz.height / 2 - 2 * k, width: sz.width + 8 * k, height: sz.height + 4 * k)
                g.fill(Path(roundedRect: box, cornerRadius: DS.Radius.sm), with: .color(pal.surface))
                g.stroke(Path(roundedRect: box, cornerRadius: DS.Radius.sm), with: .color(pal.status(.working)), lineWidth: DS.Stroke.line)
                g.draw(label, at: p)
                continue
            }
            g.draw(Text("+\(n)").font(pal.mono(8 * k)).foregroundColor(l == .sign ? pal.accent : pal.faint),
                   at: p, anchor: l == .gate && p.x < pt(.gate).x ? .trailing : .leading)
        }
    }

    private func house(_ g: GraphicsContext, at c: CGPoint, w: CGFloat, h: CGFloat, colour: Color) {
        let body = CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
        var roof = Path()
        roof.move(to: CGPoint(x: body.minX - 2, y: body.minY)); roof.addLine(to: CGPoint(x: c.x, y: body.minY - h * 0.6))
        roof.addLine(to: CGPoint(x: body.maxX + 2, y: body.minY))
        g.fill(Path(body), with: .color(pal.hover))
        g.stroke(Path(body), with: .color(colour), lineWidth: DS.Stroke.line)
        g.stroke(roof, with: .color(colour), lineWidth: DS.Stroke.line)
        g.stroke(Path(CGRect(x: c.x - w * 0.11, y: body.maxY - h * 0.44, width: w * 0.22, height: h * 0.44)), with: .color(colour), lineWidth: DS.Stroke.hairline)
    }

    private func sign(_ g: GraphicsContext, at c: CGPoint, lit: Bool, k: CGFloat) {
        let colour = lit ? pal.accent : pal.lineStrong
        var post = Path(); post.move(to: CGPoint(x: c.x, y: c.y - 2 * k)); post.addLine(to: CGPoint(x: c.x, y: c.y + 8 * k))
        g.stroke(post, with: .color(colour), lineWidth: DS.Stroke.line)
        let board = CGRect(x: c.x - 6 * k, y: c.y - 11 * k, width: 12 * k, height: 9 * k)
        g.fill(Path(board), with: .color(pal.hover))
        g.stroke(Path(board), with: .color(colour), lineWidth: DS.Stroke.line)
        g.draw(Text("?").font(pal.mono(8 * k)).foregroundColor(lit ? pal.accent : pal.faint), at: CGPoint(x: board.midX, y: board.midY))
    }

    /// A cracked floor tile: where droids that hit an error lie.
    private func ruin(_ g: GraphicsContext, at c: CGPoint, lit: Bool, k: CGFloat) {
        let colour = lit ? pal.status(.error) : pal.line
        let tile = CGRect(x: c.x - 7 * k, y: c.y - 7 * k, width: 14 * k, height: 14 * k)
        g.stroke(Path(tile), with: .color(colour), lineWidth: DS.Stroke.line)
        var crack = Path()
        crack.move(to: CGPoint(x: tile.minX + 2 * k, y: tile.minY)); crack.addLine(to: CGPoint(x: c.x, y: c.y - k))
        crack.addLine(to: CGPoint(x: c.x - 2 * k, y: c.y + 3 * k)); crack.addLine(to: CGPoint(x: tile.maxX, y: tile.maxY - 3 * k))
        g.stroke(crack, with: .color(colour), lineWidth: DS.Stroke.hairline)
    }

    private func gate(_ g: GraphicsContext, at c: CGPoint, k: CGFloat) {
        var p = Path()
        for dx in [-7 * k, 7 * k] {
            p.move(to: CGPoint(x: c.x + dx, y: c.y)); p.addLine(to: CGPoint(x: c.x + dx, y: c.y - 11 * k))
        }
        p.move(to: CGPoint(x: c.x - 9 * k, y: c.y - 11 * k)); p.addLine(to: CGPoint(x: c.x + 9 * k, y: c.y - 11 * k))
        g.stroke(p, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
    }

    private func sprite(_ g: GraphicsContext, _ s: OW.Sprite, k: CGFloat) {
        let c = s.position, col = owColour(s.status, pal)
        if s.status == .error {
            var x = Path()
            x.move(to: CGPoint(x: c.x - 3 * k, y: c.y - 3 * k)); x.addLine(to: CGPoint(x: c.x + 3 * k, y: c.y + 3 * k))
            x.move(to: CGPoint(x: c.x + 3 * k, y: c.y - 3 * k)); x.addLine(to: CGPoint(x: c.x - 3 * k, y: c.y + 3 * k))
            g.stroke(x, with: .color(col), lineWidth: DS.Stroke.emphasis)
        } else {
            // Head and body; idle droids sit, so their body is shorter.
            let bodyH = (s.status == .idle ? 2.5 : 4) * k
            g.fill(Path(ellipseIn: CGRect(x: c.x - 2 * k, y: c.y - 6 * k, width: 4 * k, height: 4 * k)), with: .color(col))
            g.fill(Path(roundedRect: CGRect(x: c.x - 2.5 * k, y: c.y - 1.5 * k, width: 5 * k, height: bodyH), cornerRadius: k), with: .color(col))
        }
        if s.id == hovered {
            g.stroke(Path(ellipseIn: CGRect(x: c.x - 6 * k, y: c.y - 8 * k, width: 12 * k, height: 12 * k)), with: .color(pal.text), lineWidth: DS.Stroke.line)
        }
    }
}

// MARK: - Strip

/// One row of towns: name, a "?" count when someone waits, and a dot per droid.
struct OverworldStrip: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let towns: [OverworldLayout.Town]

    var body: some View {
        HStack(spacing: DS.space(3)) {
            Image(systemName: "map").font(.system(size: 11, weight: .light)).foregroundStyle(pal.faint)
            ViewThatFits(in: .horizontal) {
                ForEach((1...max(1, towns.count)).reversed(), id: \.self) { n in
                    row(Array(towns.prefix(n)), hidden: towns.count - n)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.space(3))
    }

    private func row(_ shown: [OverworldLayout.Town], hidden: Int) -> some View {
        HStack(spacing: DS.space(3)) {
            ForEach(shown, id: \.name) { t in
                Button { if let d = t.droids.max(by: { $0.status.urgency < $1.status.urgency }) { ctx.open(d.id) } } label: {
                    HStack(spacing: DS.space(1)) {
                        Text(t.name).dsLabel(pal.text2, size: 9, in: pal).lineLimit(1).fixedSize()
                        if t.count(.waiting) > 0 { Text("\(t.count(.waiting)) ?").font(pal.mono(9)).foregroundStyle(pal.accent).fixedSize() }
                        HStack(spacing: 2) {
                            ForEach(t.droids.prefix(10), id: \.id) { d in
                                Circle().fill(owColour(d.status, pal)).frame(width: 4, height: 4)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("\(t.name) · \(OverworldLayout.summary(t))")
            }
            if hidden > 0 { Text("+\(hidden)").dsLabel(pal.faint, size: 9, in: pal).fixedSize() }
        }
        .fixedSize()
    }
}

#Preview("Overworld · strip") { OverworldView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Overworld · column") { OverworldView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Overworld · compact") { OverworldView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Overworld · regular") { OverworldView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Overworld · large") { OverworldView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Overworld · 60") { OverworldView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Overworld · empty") { OverworldView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
