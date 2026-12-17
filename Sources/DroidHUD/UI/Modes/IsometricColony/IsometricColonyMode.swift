import DroidHUDCore
import SwiftUI

enum IsometricColonyMode {
    static let descriptor = ModeDescriptor(
        id: "isometric-colony", name: "Colony",
        blurb: "An isometric colony: each droid is a building that rises as it works.",
        symbol: "building.2", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(IsometricColonyView(ctx: $0)) })
}

struct IsometricColonyView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var arrangement: IsoColonyLayout.Arrangement {
        switch ctx.sizeClass {
        case .strip: return .strip
        case .column: return .staggered
        default: return .grid
        }
    }
    private var showLegend: Bool { ctx.sizeClass == .regular || ctx.sizeClass == .large }
    private var padding: CGFloat {
        switch ctx.sizeClass {
        case .strip: return DS.space(1)
        case .compact, .column: return DS.space(2)
        case .regular, .large: return DS.space(3)
        }
    }

    /// Done buildings at the back, droids that need you at the front where nothing hides them.
    private var droids: [ModeDroid] {
        ctx.droids.enumerated()
            .sorted { a, b in
                a.element.status.urgency != b.element.status.urgency
                    ? a.element.status.urgency > b.element.status.urgency : a.offset < b.offset
            }
            .map(\.element)
    }

    var body: some View {
        let droids = droids
        Group {
            if isStrip {
                HStack(spacing: DS.space(3)) {
                    Text("Colony").dsLabel(pal.text2, in: pal)
                    map(droids)
                    stripSummary(droids)
                }
            } else {
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header(droids)
                    map(droids)
                    if showLegend { ColonyLegend(showKey: ctx.sizeClass == .large) }
                }
            }
        }
        .padding(.horizontal, isStrip ? DS.space(3) : padding)
        .padding(.vertical, padding)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }

    // MARK: Chrome

    private func header(_ droids: [ModeDroid]) -> some View {
        HStack(spacing: DS.space(2)) {
            if let d = droids.first(where: { $0.id == hovered }) {
                ColonyGlyph(status: d.status).frame(width: 10, height: 10)
                Text(d.title).font(pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: DS.space(1))
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            } else {
                Text("Colony").dsLabel(pal.text2, in: pal)
                Spacer(minLength: DS.space(1))
                counts(droids)
            }
        }
        .frame(height: 16)
    }

    @ViewBuilder private func counts(_ droids: [ModeDroid]) -> some View {
        let waiting = droids.filter { $0.status == .waiting }.count
        HStack(spacing: DS.space(2)) {
            Text("\(droids.count) bldg").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
            if waiting > 0 && ctx.sizeClass != .compact {
                Text("\(waiting) need you").dsLabel(pal.accent, size: 9, in: pal).monospacedDigit()
            }
        }
        .lineLimit(1)
    }

    private func stripSummary(_ droids: [ModeDroid]) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let d = droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.mono(10)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal)
            } else {
                counts(droids)
            }
        }
        .frame(width: 150, alignment: .trailing)
    }

    // MARK: Map

    private func map(_ droids: [ModeDroid]) -> some View {
        GeometryReader { geo in
            let heights = droids.map { IsoColonyLayout.height(status: $0.status, progress: $0.progress) }
            let layout = IsoColonyLayout.layout(heights: heights, in: geo.size, arrangement: arrangement)
            let animate = !ctx.reduceMotion && droids.contains { $0.status == .working }
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animate)) { tl in
                    Canvas { g, size in
                        draw(in: &g, size: size, layout: layout, droids: droids,
                             time: animate ? tl.date.timeIntervalSinceReferenceDate : 0)
                    }
                }
                ForEach(layout.plots, id: \.index) { p in
                    let d = droids[p.index]
                    let b = layout.tile * Self.footprint
                    Color.clear
                        .frame(width: b * 2, height: p.height + b)
                        .contentShape(Rectangle())
                        .position(x: p.ground.x, y: p.ground.y - p.height / 2)
                        .onTapGesture { ctx.open(d.id) }
                        .onHover { inside in
                            if inside { hovered = d.id; ctx.focus(d.id) } else if hovered == d.id { hovered = nil }
                        }
                        .help("\(d.title) · \(d.status.label)")
                }
                if droids.isEmpty {
                    Text("No colonists").dsLabel(pal.text2, in: pal)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
    }

    /// A building covers this share of its plot, leaving a margin of ground around it.
    static let footprint: CGFloat = 0.62

    private func draw(in g: inout GraphicsContext, size: CGSize, layout: IsoColonyLayout.Layout, droids: [ModeDroid], time: Double) {
        let a = layout.tile
        var floor = Path()
        for c in layout.floor { floor.addPath(Self.diamond(c, half: a)) }
        g.stroke(floor, with: .color(pal.line), lineWidth: 0.5)

        for p in layout.plots {
            let d = droids[p.index]
            let isHovered = d.id == hovered
            Self.building(in: &g, ground: p.ground, half: a * Self.footprint, height: p.height,
                          outline: isHovered ? pal.text : pal.lineStrong, width: isHovered ? 1.5 : 1, pal: pal)
            let r = min(max(a * 0.11, 1.8), 4)
            ColonyGlyph.draw(d.status, in: &g, at: p.roof, radius: r, time: time, pal: pal)
        }
        // Labels go on top of every building so a taller one in front never hides them. The hovered
        // label is placed first and always shows; a flagged label that would overlap one already placed is dropped.
        guard !isStrip else { return }
        let ordered = layout.plots.filter { droids[$0.index].id == hovered }
            + layout.plots.reversed().filter { droids[$0.index].id != hovered }
        var taken: [CGRect] = []
        for p in ordered {
            let d = droids[p.index]
            let isHovered = d.id == hovered
            let flagged = d.status == .waiting || d.status == .error
            guard isHovered || (ctx.sizeClass != .compact && flagged && a >= 14) else { continue }
            let x = p.roof.x + a * Self.footprint + 4
            // Geist Mono 9 is about 5.5pt per character; never run past the right edge.
            let fit = Int((size.width - x) / 5.5)
            let limit = min(ctx.sizeClass == .large ? 28 : 18, fit)
            guard limit >= 4 else { continue }
            let title = Self.short(d.title, max: limit)
            let rect = CGRect(x: x - 2, y: p.roof.y - 6, width: CGFloat(title.count) * 5.5 + 4, height: 12)
            if !isHovered && taken.contains(where: { $0.intersects(rect) }) { continue }
            taken.append(rect)
            g.fill(Path(rect), with: .color(pal.bg))
            let text = Text(title)
                .font(pal.mono(9)).foregroundColor(d.status == .waiting ? pal.accent : pal.text)
            g.draw(text, at: CGPoint(x: x, y: p.roof.y), anchor: .leading)
        }
    }

    static func short(_ s: String, max n: Int) -> String {
        s.count <= n ? s : String(s.prefix(n - 1)) + "…"
    }

    static func diamond(_ c: CGPoint, half a: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: c.x, y: c.y - a / 2))
            p.addLine(to: CGPoint(x: c.x + a, y: c.y))
            p.addLine(to: CGPoint(x: c.x, y: c.y + a / 2))
            p.addLine(to: CGPoint(x: c.x - a, y: c.y))
            p.closeSubpath()
        }
    }

    /// A flat-shaded isometric block: three faces in neutral fills, 1pt outline, hairline floors.
    static func building(in g: inout GraphicsContext, ground c: CGPoint, half b: CGFloat, height h: CGFloat,
                         outline: Color, width: CGFloat, pal: DS.Palette) {
        let left = Path { p in
            p.move(to: CGPoint(x: c.x - b, y: c.y))
            p.addLine(to: CGPoint(x: c.x, y: c.y + b / 2))
            p.addLine(to: CGPoint(x: c.x, y: c.y + b / 2 - h))
            p.addLine(to: CGPoint(x: c.x - b, y: c.y - h))
            p.closeSubpath()
        }
        let right = Path { p in
            p.move(to: CGPoint(x: c.x, y: c.y + b / 2))
            p.addLine(to: CGPoint(x: c.x + b, y: c.y))
            p.addLine(to: CGPoint(x: c.x + b, y: c.y - h))
            p.addLine(to: CGPoint(x: c.x, y: c.y + b / 2 - h))
            p.closeSubpath()
        }
        let top = diamond(CGPoint(x: c.x, y: c.y - h), half: b)
        g.fill(left, with: .color(pal.surface))
        g.fill(right, with: .color(pal.sunken))
        g.fill(top, with: .color(pal.hover))
        // Storeys: a hairline every ~10pt up the two visible walls.
        let storey = max(b * 0.7, 7)
        if h > storey * 1.5 {
            var floors = Path()
            var y = storey
            while y < h - storey * 0.5 {
                floors.move(to: CGPoint(x: c.x - b, y: c.y - y))
                floors.addLine(to: CGPoint(x: c.x, y: c.y + b / 2 - y))
                floors.addLine(to: CGPoint(x: c.x + b, y: c.y - y))
                y += storey
            }
            g.stroke(floors, with: .color(pal.line), lineWidth: 0.5)
        }
        var edges = left
        edges.addPath(right)
        edges.addPath(top)
        g.stroke(edges, with: .color(outline), lineWidth: width)
    }
}

/// The status glyphs from the design language, drawn flat so they read without colour.
struct ColonyGlyph: View {
    @Environment(\.modePalette) private var pal
    let status: ModeStatus

    var body: some View {
        Canvas { g, size in
            Self.draw(status, in: &g, at: CGPoint(x: size.width / 2, y: size.height / 2),
                      radius: min(size.width, size.height) * 0.22, time: 0, pal: pal)
        }
    }

    static func draw(_ s: ModeStatus, in g: inout GraphicsContext, at c: CGPoint, radius r: CGFloat, time: Double, pal: DS.Palette) {
        let dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        let color = pal.status(s)
        switch s {
        case .working:
            g.fill(dot, with: .color(color))
            let start = Angle.degrees(time / DS.Motion.workingArcPeriod * 360)
            var arc = Path()
            arc.addArc(center: c, radius: r * 1.9, startAngle: start, endAngle: start + .degrees(110), clockwise: false)
            g.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: 1, lineCap: .butt))
        case .waiting:
            g.fill(dot, with: .color(color))
            let ring = r * 1.7
            g.stroke(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: 2 * ring, height: 2 * ring)),
                     with: .color(color), lineWidth: 1)
        case .idle:
            g.stroke(dot, with: .color(color), lineWidth: 1)
        case .error:
            g.fill(Path(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: c.x - r * 1.1, y: c.y))
            check.addLine(to: CGPoint(x: c.x - r * 0.3, y: c.y + r * 0.8))
            check.addLine(to: CGPoint(x: c.x + r * 1.2, y: c.y - r * 0.9))
            g.stroke(check, with: .color(color), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct ColonyLegend: View {
    @Environment(\.modePalette) private var pal
    var showKey = true
    var body: some View {
        HStack(spacing: showKey ? DS.space(3) : DS.space(2)) {
            ForEach(ModeStatus.allCases, id: \.self) { s in
                HStack(spacing: DS.space(1)) {
                    ColonyGlyph(status: s).frame(width: 10, height: 10)
                    Text(s.label).dsLabel(pal.text2, size: 9, in: pal).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if showKey { Text("Height = progress").dsLabel(pal.faint, size: 9, in: pal).lineLimit(1) }
        }
    }
}

#Preview("Colony · strip") { IsometricColonyView(ctx: .demo(.strip)) }
#Preview("Colony · column") { IsometricColonyView(ctx: .demo(.column)) }
#Preview("Colony · compact") { IsometricColonyView(ctx: .demo(.compact)) }
#Preview("Colony · regular") { IsometricColonyView(ctx: .demo(.regular)) }
#Preview("Colony · large") { IsometricColonyView(ctx: .demo(.large)) }
#Preview("Colony · 60") { IsometricColonyView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))) }
#Preview("Colony · empty") { IsometricColonyView(ctx: .demo(.regular, droids: [])) }
