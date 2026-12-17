import DroidHUDCore
import SwiftUI

enum TowerDefenseMode {
    static let descriptor = ModeDescriptor(
        id: "tower-defense", name: "Tower Defense",
        blurb: "Lanes per workstream; each droid is a tower guarding the path.",
        symbol: "shield.lefthalf.filled", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(TowerDefenseView(ctx: $0)) })
}

struct TowerDefenseView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var vertical: Bool { ctx.sizeClass == .column }
    /// Strip and column have room for one lane only.
    private var singleLane: Bool { isStrip || vertical }
    private var narrow: Bool { ctx.sizeClass == .compact || ctx.sizeClass == .column }
    private var padding: CGFloat {
        switch ctx.sizeClass {
        case .strip: return DS.space(1)
        case .compact, .column: return DS.space(2)
        case .regular, .large: return DS.space(3)
        }
    }

    var body: some View {
        let droids = ctx.droids
        Group {
            if isStrip {
                HStack(spacing: DS.space(3)) {
                    Text("Defense").dsLabel(pal.text2, in: pal)
                    field(droids)
                    summary(droids).frame(width: 190, alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header(droids)
                    field(droids)
                    if ctx.sizeClass == .regular || ctx.sizeClass == .large { legend }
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
                Text(d.title).font(pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: DS.space(1))
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            } else {
                Text(narrow ? "Defense" : "Tower defense").dsLabel(pal.text2, in: pal).lineLimit(1)
                Spacer(minLength: DS.space(1))
                summary(droids)
            }
        }
        .frame(height: 16)
    }

    private func summary(_ droids: [ModeDroid]) -> some View {
        let waiting = droids.filter { $0.status == .waiting }.count
        let wave = droids.filter { $0.status == .done }.count + 1
        return HStack(spacing: DS.space(2)) {
            if let d = droids.first(where: { $0.id == hovered }), isStrip {
                Text(d.title).font(pal.mono(10)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
            } else {
                if !narrow && !isStrip {
                    Text("Wave \(wave)").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
                }
                Text(narrow ? "\(droids.count)" : "\(droids.count) towers").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
                if waiting > 0 {
                    Text(narrow ? "\(waiting) need" : "\(waiting) need you").dsLabel(pal.accent, size: 9, in: pal).monospacedDigit()
                }
            }
        }
        .lineLimit(1)
    }

    private var legend: some View {
        HStack(spacing: DS.space(3)) {
            ForEach(ModeStatus.allCases, id: \.self) { s in
                HStack(spacing: DS.space(1)) {
                    Canvas { g, size in
                        Self.glyph(s, in: &g, at: CGPoint(x: size.width / 2, y: size.height / 2), radius: 2.5, time: 0, pal: pal)
                    }
                    .frame(width: 10, height: 10)
                    Text(s.label).dsLabel(pal.text2, size: 9, in: pal).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if ctx.sizeClass == .large { Text("Ring = range · bar = progress").dsLabel(pal.faint, size: 9, in: pal).lineLimit(1) }
        }
    }

    // MARK: Field

    private func layout(_ droids: [ModeDroid], in size: CGSize) -> TowerDefenseLayout.Layout {
        let groups: [TowerDefenseLayout.Group]
        if singleLane {
            groups = [TowerDefenseLayout.Group(name: "all", members: Array(droids.indices))]
        } else {
            groups = TowerDefenseLayout.groups(workstreams: droids.map(\.workstream),
                                               maxLanes: TowerDefenseLayout.maxLanes(across: size.height))
        }
        return TowerDefenseLayout.layout(groups: groups, in: size, vertical: vertical)
    }

    private func field(_ droids: [ModeDroid]) -> some View {
        GeometryReader { geo in
            let layout = layout(droids, in: geo.size)
            let animate = !ctx.reduceMotion
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animate)) { tl in
                    Canvas { g, size in
                        draw(in: &g, size: size, layout: layout, droids: droids,
                             time: animate ? tl.date.timeIntervalSinceReferenceDate : 0)
                    }
                }
                ForEach(layout.towers, id: \.index) { t in
                    let d = droids[t.index]
                    let s = max(layout.towerSize + 6, 14)
                    Color.clear
                        .frame(width: s, height: s)
                        .contentShape(Rectangle())
                        .position(t.center)
                        .onTapGesture { ctx.open(d.id) }
                        .onHover { inside in
                            if inside { hovered = d.id; ctx.focus(d.id) } else if hovered == d.id { hovered = nil }
                        }
                        .help("\(d.title) · \(d.status.label)")
                }
                if droids.isEmpty {
                    Text("No towers").dsLabel(pal.text2, in: pal).frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
    }

    private func draw(in g: inout GraphicsContext, size: CGSize, layout: TowerDefenseLayout.Layout,
                      droids: [ModeDroid], time: Double) {
        let s = layout.towerSize
        // Lane dividers and names.
        for (i, lane) in layout.lanes.enumerated() {
            if i > 0 {
                var div = Path()
                if layout.vertical {
                    div.move(to: CGPoint(x: lane.band.minX, y: 0)); div.addLine(to: CGPoint(x: lane.band.minX, y: size.height))
                } else {
                    div.move(to: CGPoint(x: 0, y: lane.band.minY)); div.addLine(to: CGPoint(x: size.width, y: lane.band.minY))
                }
                g.stroke(div, with: .color(pal.line), lineWidth: 0.5)
            }
            if !singleLane && ctx.sizeClass != .compact {
                let name = Text("L\(i + 1) · \(lane.name.uppercased())").font(pal.mono(9)).foregroundColor(pal.faint)
                g.draw(name, at: CGPoint(x: lane.band.minX + 2, y: lane.band.minY + 4), anchor: .topLeading)
            }
        }
        // Paths, direction chevrons and the base.
        for lane in layout.lanes {
            var path = Path()
            path.move(to: lane.start); path.addLine(to: lane.end)
            g.stroke(path, with: .color(pal.lineStrong), lineWidth: 1)
            let length = hypot(lane.end.x - lane.start.x, lane.end.y - lane.start.y)
            let ux = (lane.end.x - lane.start.x) / max(length, 1), uy = (lane.end.y - lane.start.y) / max(length, 1)
            var chevrons = Path()
            var d: CGFloat = 16
            while d < length - 12 {
                let c = CGPoint(x: lane.start.x + ux * d, y: lane.start.y + uy * d)
                // Open chevron 4pt wide pointing along the path.
                chevrons.move(to: CGPoint(x: c.x - ux * 2 - uy * 2, y: c.y - uy * 2 + ux * 2))
                chevrons.addLine(to: CGPoint(x: c.x + ux * 1, y: c.y + uy * 1))
                chevrons.addLine(to: CGPoint(x: c.x - ux * 2 + uy * 2, y: c.y - uy * 2 - ux * 2))
                d += 32
            }
            g.stroke(chevrons, with: .color(pal.line), lineWidth: 1)
            let b: CGFloat = 8
            let base = CGRect(x: lane.end.x + ux * 6 - b / 2, y: lane.end.y + uy * 6 - b / 2, width: b, height: b)
            g.stroke(Path(base), with: .color(pal.text2), lineWidth: 1)
            g.fill(Path(base.insetBy(dx: 2.5, dy: 2.5)), with: .color(pal.text2))
        }
        // Creeps: faint hollow squares walking to the base; working towers shoot them down.
        if !droids.isEmpty {
            for (li, lane) in layout.lanes.enumerated() {
                let length = hypot(lane.end.x - lane.start.x, lane.end.y - lane.start.y)
                guard length > 0 else { continue }
                let ux = (lane.end.x - lane.start.x) / length, uy = (lane.end.y - lane.start.y) / length
                let mine = layout.towers.filter { $0.lane == li }
                let towers = mine.map { t -> (along: CGFloat, working: Bool) in
                    ((t.center.x - lane.start.x) * ux + (t.center.y - lane.start.y) * uy, droids[t.index].status == .working)
                }
                let creeps = TowerDefenseLayout.creeps(length: length, towers: towers, range: max(s * 3, 36),
                                                       time: time, lane: li)
                var squares = Path(), shots = Path()
                for c in creeps {
                    let p = CGPoint(x: lane.start.x + ux * c.along, y: lane.start.y + uy * c.along)
                    squares.addRect(CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5))
                    if let j = c.shooter {
                        shots.move(to: mine[j].center)
                        shots.addLine(to: p)
                    }
                }
                g.stroke(shots, with: .color(pal.status(.working).opacity(0.6)), lineWidth: 0.5)
                g.stroke(squares, with: .color(pal.text2), lineWidth: 1)
            }
        }
        // Range rings for towers that are working.
        var rings = Path()
        let laneSizes = Dictionary(grouping: layout.towers, by: \.lane).mapValues(\.count)
        // Rings only where a lane is roomy enough that they don't pile into each other.
        for t in layout.towers where droids[t.index].status == .working && !isStrip && (laneSizes[t.lane] ?? 0) <= 6 {
            let r = s * 1.6
            rings.addEllipse(in: CGRect(x: t.center.x - r, y: t.center.y - r, width: 2 * r, height: 2 * r))
        }
        g.stroke(rings, with: .color(pal.line), lineWidth: 0.5)
        // Towers.
        for t in layout.towers {
            let d = droids[t.index]
            let isHovered = d.id == hovered
            // A 1pt stub joins each tower to the path.
            let lane = layout.lanes[t.lane]
            var stub = Path()
            stub.move(to: t.center)
            stub.addLine(to: layout.vertical ? CGPoint(x: lane.start.x, y: t.center.y) : CGPoint(x: t.center.x, y: lane.start.y))
            g.stroke(stub, with: .color(pal.line), lineWidth: 0.5)
            let rect = CGRect(x: t.center.x - s / 2, y: t.center.y - s / 2, width: s, height: s)
            let shape = Path(roundedRect: rect, cornerRadius: min(2, s / 4))
            g.fill(shape, with: .color(pal.surface))
            g.stroke(shape, with: .color(isHovered ? pal.text : pal.lineStrong), lineWidth: isHovered ? 1.5 : 1)
            Self.glyph(d.status, in: &g, at: t.center, radius: max(min(s * 0.18, 3.5), 1.5), time: time, pal: pal)
            if let p = d.progress, s >= 8 {
                let bar = CGRect(x: rect.minX, y: rect.maxY + 2, width: s, height: 2)
                g.fill(Path(bar), with: .color(pal.line))
                g.fill(Path(CGRect(x: bar.minX, y: bar.minY, width: s * CGFloat(min(max(p, 0), 1)), height: 2)),
                       with: .color(pal.status(d.status)))
            }
        }
        // Labels last: the hovered tower always, towers that need you only where the label touches
        // no other tower or label.
        guard !isStrip else { return }
        let boxes = layout.towers.map { CGRect(x: $0.center.x - s / 2 - 2, y: $0.center.y - s / 2 - 2, width: s + 4, height: s + 8) }
        var taken: [CGRect] = []
        let candidates = layout.towers.enumerated().filter { _, t in
            let d = droids[t.index]
            return d.id == hovered || (d.status == .waiting && ctx.sizeClass != .compact)
        }
        // The hovered label claims its space first.
        for (k, t) in candidates.sorted(by: { a, _ in droids[a.element.index].id == hovered }) {
            let d = droids[t.index]
            let x = t.center.x + s / 2 + 4
            let fit = Int((size.width - x) / 5.5)
            guard fit >= 4 else { continue }
            let string = Self.short(d.title, max: min(ctx.sizeClass == .large ? 28 : 18, fit))
            let rect = CGRect(x: x, y: t.center.y - 6, width: CGFloat(string.count) * 5.5, height: 12)
            let isHovered = d.id == hovered
            if !isHovered {
                let hitsTower = boxes.enumerated().contains { i, b in i != k && b.intersects(rect) }
                if hitsTower || taken.contains(where: { $0.intersects(rect) }) { continue }
            }
            taken.append(rect)
            if isHovered { g.fill(Path(rect.insetBy(dx: -2, dy: 0)), with: .color(pal.bg)) }
            let label = Text(string).font(pal.mono(9)).foregroundColor(d.status == .waiting ? pal.accent : pal.text)
            g.draw(label, at: CGPoint(x: x, y: t.center.y), anchor: .leading)
        }
    }

    static func short(_ s: String, max n: Int) -> String { s.count <= n ? s : String(s.prefix(n - 1)) + "…" }

    /// Status glyphs from the design language; they read without colour.
    static func glyph(_ s: ModeStatus, in g: inout GraphicsContext, at c: CGPoint, radius r: CGFloat, time: Double, pal: DS.Palette) {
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

#Preview("Tower Defense · strip") { TowerDefenseView(ctx: .demo(.strip)) }
#Preview("Tower Defense · column") { TowerDefenseView(ctx: .demo(.column)) }
#Preview("Tower Defense · compact") { TowerDefenseView(ctx: .demo(.compact)) }
#Preview("Tower Defense · regular") { TowerDefenseView(ctx: .demo(.regular)) }
#Preview("Tower Defense · large") { TowerDefenseView(ctx: .demo(.large)) }
#Preview("Tower Defense · 60") { TowerDefenseView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))) }
#Preview("Tower Defense · empty") { TowerDefenseView(ctx: .demo(.regular, droids: [])) }
