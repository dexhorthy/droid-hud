import DroidHUDCore
import SwiftUI

enum FogOfWarMode {
    static let descriptor = ModeDescriptor(
        id: "fog-of-war", name: "Fog of War", blurb: "A fogged map; working droids scout and push the fog back.",
        symbol: "cloud.fog", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(FogOfWarView(ctx: $0)) })
}

struct FogOfWarView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?

    private var units: [FogOfWarLayout.Unit] {
        ctx.droids.map { d in
            let last = d.lastActivity ?? d.startedAt ?? ctx.now
            return FogOfWarLayout.Unit(id: d.id, group: d.workstream ?? "unassigned", role: Self.role(d.status),
                                       age: ctx.now.timeIntervalSince(last), progress: d.progress)
        }
    }

    static func role(_ s: ModeStatus) -> FogOfWarLayout.Role {
        switch s {
        case .working: return .scout
        case .waiting: return .beacon
        case .idle: return .idle
        case .error: return .fallen
        case .done: return .done
        }
    }

    private var cellSize: CGFloat {
        switch ctx.sizeClass {
        case .strip: return 6
        case .compact, .column: return 10
        case .regular: return 12
        case .large: return 14
        }
    }

    var body: some View {
        let u = units
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    FogStats(ctx: ctx, units: u, cellSize: cellSize, vertical: true)
                    vline
                    FogMap(ctx: ctx, units: u, cellSize: cellSize, labels: false, hovered: $hovered)
                        .padding(.vertical, DS.space(1))
                    if let d = focusDroid { vline; FogReadout(droid: d, compact: true).frame(width: 180) }
                }
                .padding(.horizontal, DS.space(3))
            case .column, .compact:
                VStack(spacing: 0) {
                    FogStats(ctx: ctx, units: u, cellSize: cellSize, vertical: false)
                        .padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1) + 2)
                    hline
                    FogMap(ctx: ctx, units: u, cellSize: cellSize, labels: ctx.sizeClass == .column, hovered: $hovered)
                        .padding(DS.space(2))
                    if ctx.sizeClass == .column, let d = focusDroid {
                        hline
                        FogReadout(droid: d, compact: false).padding(DS.space(2))
                    }
                }
            case .regular:
                VStack(spacing: 0) {
                    FogStats(ctx: ctx, units: u, cellSize: cellSize, vertical: false)
                        .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                    hline
                    FogMap(ctx: ctx, units: u, cellSize: cellSize, labels: true, hovered: $hovered)
                        .padding(DS.space(3))
                    hline
                    Group {
                        if let d = focusDroid { FogReadout(droid: d, compact: false) } else { FogLegend() }
                    }
                    .padding(DS.space(3))
                }
            case .large:
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        FogStats(ctx: ctx, units: u, cellSize: cellSize, vertical: false)
                            .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                        hline
                        FogMap(ctx: ctx, units: u, cellSize: cellSize, labels: true, hovered: $hovered)
                            .padding(DS.space(4))
                    }
                    vline
                    VStack(alignment: .leading, spacing: 0) {
                        Group {
                            if let d = focusDroid { FogReadout(droid: d, compact: false) } else { Text("No units").dsLabel(pal.text2, in: pal) }
                        }
                        .padding(DS.space(3))
                        hline
                        FogLegend().padding(DS.space(3))
                        hline
                        FogUnitList(ctx: ctx, hovered: $hovered)
                    }
                    .frame(width: 240)
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private var hline: some View { Rectangle().fill(pal.line).frame(height: DS.hairline) }
    private var vline: some View { Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, ctx.sizeClass == .strip ? DS.space(2) : 0) }

    private var focusDroid: ModeDroid? {
        if let h = hovered, let d = ctx.droids.first(where: { $0.id == h }) { return d }
        return ctx.droids.min { ($0.status.urgency, $0.id) < ($1.status.urgency, $1.id) }
    }
}

// MARK: - Map

struct FogMap: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let units: [FogOfWarLayout.Unit]
    let cellSize: CGFloat
    let labels: Bool
    @Binding var hovered: String?

    private func time(_ d: Date) -> TimeInterval { ctx.reduceMotion ? 0 : d.timeIntervalSinceReferenceDate }

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            let gap: CGFloat = ctx.sizeClass == .strip ? 4 : 8
            let territories = FogOfWarLayout.territories(groups: units.map(\.group), in: rect, gap: gap)
            ZStack {
                if ctx.reduceMotion {
                    Canvas { g, _ in draw(g, rect: rect, territories: territories, time: 0) }
                } else {
                    // Patrols take ~50s per loop, so 10 fps is plenty and keeps CPU low.
                    TimelineView(.animation(minimumInterval: 0.1)) { tl in
                        Canvas { g, _ in draw(g, rect: rect, territories: territories, time: time(tl.date)) }
                    }
                }
                if units.isEmpty { Text("Nothing scouted").dsLabel(pal.text2, in: pal) }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    let placed = FogOfWarLayout.place(units: units, territories: territories, time: time(Date()), cellSize: cellSize)
                    hovered = FogOfWarLayout.hit(p, in: placed, radius: 10)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                let placed = FogOfWarLayout.place(units: units, territories: territories, time: time(Date()), cellSize: cellSize)
                if let id = FogOfWarLayout.hit(v.location, in: placed, radius: 10) { ctx.open(id) }
            })
            .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    private func draw(_ g: GraphicsContext, rect: CGRect, territories: [FogOfWarLayout.Territory], time: TimeInterval) {
        let placed = FogOfWarLayout.place(units: units, territories: territories, time: time, cellSize: cellSize)
        let field = FogOfWarLayout.field(placed: placed, in: rect, cellSize: cellSize)

        // Fog: fully dark with a sparse hatch. Explored: sunken floor. Visible: lit floor with a dot per cell.
        var explored = Path(), visible = Path(), dots = Path(), hatch = Path()
        for r in 0..<field.rows {
            for c in 0..<field.cols {
                let cell = field.rect(col: c, row: r)
                switch field.state(col: c, row: r) {
                case .visible:
                    visible.addRect(cell)
                    dots.addRect(CGRect(x: cell.midX - 0.5, y: cell.midY - 0.5, width: 1, height: 1))
                case .explored:
                    explored.addRect(cell)
                case .fog:
                    if (r + c) % 2 == 0 {
                        hatch.move(to: CGPoint(x: cell.minX, y: cell.maxY))
                        hatch.addLine(to: CGPoint(x: cell.maxX, y: cell.minY))
                    }
                }
            }
        }
        g.fill(Path(rect), with: .color(pal.bg))
        g.stroke(hatch, with: .color(pal.line.opacity(0.5)), lineWidth: DS.Stroke.hairline)
        g.fill(explored, with: .color(pal.sunken))
        g.fill(visible, with: .color(pal.hover))
        g.fill(dots, with: .color(pal.faint.opacity(0.5)))

        // Frontier lines: hairline at the edge of charted ground, 1pt at the edge of sight.
        var charted = Path(), sight = Path()
        for (a, b) in FogOfWarLayout.frontier(field, level: .explored) { charted.move(to: a); charted.addLine(to: b) }
        for (a, b) in FogOfWarLayout.frontier(field, level: .visible) { sight.move(to: a); sight.addLine(to: b) }
        g.stroke(charted, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
        g.stroke(sight, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)

        // Territory borders and names.
        for t in territories {
            g.stroke(Path(roundedRect: t.rect, cornerRadius: DS.Radius.sm), with: .color(pal.line),
                     style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: [2, 3]))
            if labels {
                let name = g.resolve(Text(t.name.uppercased()).font(pal.mono(9)).tracking(0.7).foregroundColor(pal.text2))
                g.draw(name, in: CGRect(x: t.rect.minX + 4, y: t.rect.minY + 3, width: t.rect.width - 8, height: 12))
            }
        }

        // Scout trails in three discrete steps of opacity (no gradient).
        for p in placed where !p.trail.isEmpty {
            for (i, q) in p.trail.enumerated() {
                let a: Double = i < 2 ? 0.5 : (i < 5 ? 0.25 : 0.12)
                g.fill(Path(ellipseIn: CGRect(x: q.x - 1, y: q.y - 1, width: 2, height: 2)), with: .color(pal.status(.working).opacity(a)))
            }
        }

        let small = cellSize < 10
        for p in placed {
            guard let d = ctx.droids.first(where: { $0.id == p.id }) else { continue }
            FogGlyph.draw(d.status, at: p.point, heading: p.heading, scale: small ? 0.75 : 1, in: g, palette: pal)
            if p.id == hovered {
                g.stroke(Path(ellipseIn: CGRect(x: p.point.x - 8, y: p.point.y - 8, width: 16, height: 16)),
                         with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
            }
        }
    }
}

enum FogGlyph {
    static func draw(_ s: ModeStatus, at p: CGPoint, heading: Double, scale k: CGFloat, in g: GraphicsContext, palette pal: DS.Palette) {
        let c = pal.status(s)
        let r = 3.5 * k
        let box = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        switch s {
        case .working:
            var tri = Path()
            tri.move(to: CGPoint(x: p.x + CGFloat(cos(heading)) * r * 1.3, y: p.y + CGFloat(sin(heading)) * r * 1.3))
            tri.addLine(to: CGPoint(x: p.x + CGFloat(cos(heading + 2.4)) * r, y: p.y + CGFloat(sin(heading + 2.4)) * r))
            tri.addLine(to: CGPoint(x: p.x + CGFloat(cos(heading - 2.4)) * r, y: p.y + CGFloat(sin(heading - 2.4)) * r))
            tri.closeSubpath()
            g.fill(tri, with: .color(c))
        case .waiting:
            g.fill(Path(ellipseIn: box), with: .color(c))
            g.stroke(Path(ellipseIn: box.insetBy(dx: -r * 0.8, dy: -r * 0.8)), with: .color(c), lineWidth: DS.Stroke.line)
        case .idle:
            g.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .error:
            g.stroke(Path(box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: box.minX, y: box.midY))
            check.addLine(to: CGPoint(x: box.minX + r * 0.8, y: box.maxY - r * 0.3))
            check.addLine(to: CGPoint(x: box.maxX, y: box.minY + r * 0.3))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Chrome

struct FogStats: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let units: [FogOfWarLayout.Unit]
    let cellSize: CGFloat
    let vertical: Bool

    var body: some View {
        // Charted share is measured on a fixed reference map so the number doesn't jump with window size.
        let ref = CGRect(x: 0, y: 0, width: 400, height: 300)
        let terr = FogOfWarLayout.territories(groups: units.map(\.group), in: ref, gap: 8)
        let field = FogOfWarLayout.field(placed: FogOfWarLayout.place(units: units, territories: terr, time: 0, cellSize: 12),
                                         in: ref, cellSize: 12)
        let scouts = units.filter { $0.role == .scout }.count
        let beacons = units.filter { $0.role == .beacon }.count
        let dense = ctx.sizeClass == .column || ctx.sizeClass == .compact
        let layout = vertical ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: DS.space(4)))
        layout {
            if !vertical && !dense { Text("Fog of war").dsLabel(pal.text2, in: pal) }
            stat("Charted", "\(Int((field.chartedFraction * 100).rounded()))%", pal.text)
            if !vertical && ctx.sizeClass != .column { stat("Scouts", "\(scouts)", pal.text) }
            stat("Beacons", "\(beacons)", beacons > 0 ? pal.accent : pal.faint)
            if !vertical { Spacer(minLength: 0) }
        }
        .lineLimit(1)
        .fixedSize(horizontal: vertical, vertical: false)
    }

    private func stat(_ k: String, _ v: String, _ c: Color) -> some View {
        HStack(spacing: DS.space(1)) {
            Text(k).dsLabel(pal.faint, size: 9, in: pal)
            Text(v).font(pal.mono(11)).monospacedDigit().foregroundStyle(c)
        }
        .fixedSize()
    }
}

struct FogReadout: View {
    @Environment(\.modePalette) private var pal
    let droid: ModeDroid
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\((droid.workstream ?? "unassigned").uppercased()) · \(droid.status.label)")
                .dsLabel(droid.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            Text(droid.title).font(compact ? pal.sans(11) : pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                .lineLimit(compact ? 1 : 2).truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FogLegend: View {
    @Environment(\.modePalette) private var pal
    var body: some View {
        VStack(alignment: .leading, spacing: DS.space(1)) {
            HStack(spacing: DS.space(3)) {
                swatch(pal.hover, "In sight")
                swatch(pal.sunken, "Charted")
                swatch(pal.bg, "Fog")
            }
            ForEach([[ModeStatus.working, .waiting, .idle], [.error, .done]], id: \.self) { row in
                HStack(spacing: DS.space(3)) { ForEach(row, id: \.self) { glyph($0) } }
            }
        }
    }

    private func glyph(_ s: ModeStatus) -> some View {
        HStack(spacing: 4) {
            Canvas { g, sz in FogGlyph.draw(s, at: CGPoint(x: sz.width / 2, y: sz.height / 2), heading: 0, scale: 0.8, in: g, palette: pal) }
                .frame(width: 12, height: 12)
            Text(s == .working ? "Scout" : s.label).font(pal.mono(9)).foregroundStyle(pal.text2).lineLimit(1)
        }
        .fixedSize()
    }

    private func swatch(_ c: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: DS.Radius.xs).fill(c)
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(pal.line, lineWidth: DS.Stroke.line))
                .frame(width: 10, height: 10)
            Text(label).font(pal.mono(9)).foregroundStyle(pal.text2)
        }
        .fixedSize()
    }
}

struct FogUnitList: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @Binding var hovered: String?

    var body: some View {
        let rows = ctx.droids.sorted { ($0.status.urgency, $0.id) < ($1.status.urgency, $1.id) }
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { d in
                    ModeDroidRow(droid: d, ctx: ctx)
                        .background(hovered == d.id ? pal.hover : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.md))
                        .onHover { hovered = $0 ? d.id : (hovered == d.id ? nil : hovered) }
                }
            }
            .padding(DS.space(1))
        }
    }
}

#Preview("Fog · strip") { FogOfWarView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Fog · column") { FogOfWarView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Fog · compact") { FogOfWarView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Fog · regular") { FogOfWarView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Fog · large") { FogOfWarView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Fog · 60") { FogOfWarView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Fog · empty") { FogOfWarView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
