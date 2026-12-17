import DroidHUDCore
import SwiftUI

enum RTSMode {
    static let descriptor = ModeDescriptor(
        id: "rts", name: "RTS", blurb: "Top-down strategy map: workstreams are bases, droids are units.",
        symbol: "square.grid.3x3.topleft.filled", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(RTSView(ctx: $0)) })
}

struct RTSView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var selection: Set<String> = []
    @State private var hovered: String?
    @State private var camera: CGPoint = .zero

    private var units: [RTSUnit] { ctx.droids.map(RTSUnit.init) }
    private var byId: [String: ModeDroid] { Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    RTSResources(droids: ctx.droids, compact: true)
                    divider(vertical: true)
                    RTSRoster(ctx: ctx, units: units, selection: $selection, horizontal: true, onPick: pickGroup)
                }
                .padding(.horizontal, DS.space(3))
            case .column:
                VStack(spacing: 0) {
                    RTSResources(droids: ctx.droids, compact: true).padding(DS.space(2))
                    divider(vertical: false)
                    map(large: false).frame(height: ctx.size.height * 0.45)
                    divider(vertical: false)
                    RTSRoster(ctx: ctx, units: units, selection: $selection, horizontal: false, onPick: pickGroup)
                }
            case .compact:
                VStack(spacing: 0) {
                    RTSResources(droids: ctx.droids, compact: true).padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1))
                    divider(vertical: false)
                    map(large: false)
                }
            case .regular:
                VStack(spacing: 0) {
                    RTSResources(droids: ctx.droids, compact: false).padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                    divider(vertical: false)
                    map(large: false)
                    divider(vertical: false)
                    RTSRoster(ctx: ctx, units: units, selection: $selection, horizontal: true, onPick: pickGroup)
                        .frame(height: 44).padding(.horizontal, DS.space(2))
                }
            case .large:
                VStack(spacing: 0) {
                    RTSResources(droids: ctx.droids, compact: false, wide: true).padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                    divider(vertical: false)
                    map(large: true)
                    divider(vertical: false)
                    HStack(alignment: .top, spacing: 0) {
                        minimapPanel.frame(width: 180)
                        divider(vertical: true)
                        RTSSelectionPanel(ctx: ctx, selection: selection, hovered: hovered)
                            .frame(maxWidth: .infinity)
                        divider(vertical: true)
                        RTSRoster(ctx: ctx, units: units, selection: $selection, horizontal: false, onPick: pickGroup)
                            .frame(width: 240)
                    }
                    .frame(height: 132)
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private func divider(vertical: Bool) -> some View {
        Rectangle().fill(pal.line).frame(width: vertical ? DS.hairline : nil, height: vertical ? nil : DS.hairline)
    }

    // MARK: Map sizing (shared by the map and the minimap)

    private var mapViewport: CGSize {
        // The map's own frame in large: window minus the resource bar (≈41) and bottom panel (132 + hairlines).
        CGSize(width: ctx.size.width, height: max(120, ctx.size.height - 41 - 134))
    }

    private var largeWorld: CGSize {
        RTSLayout.worldSize(view: mapViewport, groupCount: RTSLayout.groups(units).count, minCell: RTSView.minCell)
    }

    // Small enough that four workstreams fit the large map without scrolling.
    static let minCell = CGSize(width: 240, height: 140)

    /// Fighters, enemies and camps draw larger where there is room for them.
    private var spriteScale: CGFloat { ctx.sizeClass == .regular || ctx.sizeClass == .large ? 1.7 : 1 }

    private func map(large: Bool) -> some View {
        GeometryReader { geo in
            let world = large ? RTSLayout.worldSize(view: geo.size, groupCount: RTSLayout.groups(units).count,
                                                    minCell: RTSView.minCell) : geo.size
            let cam = RTSLayout.camera(centeredOn: CGPoint(x: camera.x + geo.size.width / 2, y: camera.y + geo.size.height / 2),
                                       viewport: geo.size, world: world)
            RTSBattlefield(ctx: ctx, units: units, world: world, camera: cam, scale: spriteScale,
                           selection: $selection, hovered: $hovered)
        }
        .clipped()
    }

    private var minimapPanel: some View {
        VStack(alignment: .leading, spacing: DS.space(1)) {
            Text("Minimap").dsLabel(pal.faint, size: 9, in: pal)
            RTSMinimap(ctx: ctx, units: units, world: largeWorld, viewport: mapViewport,
                       camera: RTSLayout.camera(centeredOn: CGPoint(x: camera.x + mapViewport.width / 2, y: camera.y + mapViewport.height / 2),
                                                viewport: mapViewport, world: largeWorld),
                       onMove: { focus in camera = RTSLayout.camera(centeredOn: focus, viewport: mapViewport, world: largeWorld) })
        }
        .padding(DS.space(2))
    }

    private func pickGroup(_ number: Int) {
        let names = RTSLayout.groups(units)
        guard number >= 1, number <= names.count else { return }
        let name = names[number - 1]
        selection = Set(units.filter { $0.group == name }.map(\.id))
        if ctx.sizeClass == .large {
            let m = RTSLayout.map(units, world: largeWorld, at: nil)
            if let b = m.bases.first(where: { $0.group == number }) {
                withAnimation(ctx.reduceMotion ? nil : DS.Motion.slow) {
                    camera = RTSLayout.camera(centeredOn: CGPoint(x: b.cell.midX, y: b.cell.midY), viewport: mapViewport, world: largeWorld)
                }
            }
        }
    }
}

// MARK: - Glyphs

enum RTSGlyph {
    /// Working: a chevron along its route. Waiting: dot plus ring. Idle: hollow circle. Error: outlined square. Done: small square.
    static func draw(_ s: ModeStatus, at p: CGPoint, heading: Double, scale k: CGFloat = 1, pal: DS.Palette, in g: GraphicsContext) {
        let c = pal.status(s)
        switch s {
        case .working:
            var chev = Path()
            let r = 4.5 * k
            let tip = CGPoint(x: p.x + CGFloat(cos(heading)) * r, y: p.y + CGFloat(sin(heading)) * r)
            let l = CGPoint(x: p.x + CGFloat(cos(heading + 2.5)) * r, y: p.y + CGFloat(sin(heading + 2.5)) * r)
            let rr = CGPoint(x: p.x + CGFloat(cos(heading - 2.5)) * r, y: p.y + CGFloat(sin(heading - 2.5)) * r)
            let back = CGPoint(x: p.x - CGFloat(cos(heading)) * r * 0.35, y: p.y - CGFloat(sin(heading)) * r * 0.35)
            chev.move(to: tip); chev.addLine(to: l); chev.addLine(to: back); chev.addLine(to: rr); chev.closeSubpath()
            g.fill(chev, with: .color(c))
        case .waiting:
            let r = 3 * k
            g.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(c))
            let o = r * 1.8
            g.stroke(Path(ellipseIn: CGRect(x: p.x - o, y: p.y - o, width: o * 2, height: o * 2)), with: .color(c), lineWidth: DS.Stroke.line)
        case .idle:
            let r = 3 * k
            g.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(c), lineWidth: DS.Stroke.line)
        case .error:
            let r = 3 * k
            g.stroke(Path(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            let r = 2.5 * k
            g.fill(Path(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(c))
        }
    }

    /// A bug is a hexagonal creep with feelers, any other task a diamond structure, with an HP bar above.
    /// Enemies use line colours; one whose droid failed is red, because it is winning. A hit fills it briefly, flat.
    static func enemy(_ e: RTSEnemy, scale k: CGFloat = 1, pal: DS.Palette, in g: GraphicsContext) {
        let p = e.point
        let red = pal.status(.error)
        if !e.alive {
            if let pop = e.pop {
                g.drawLayer { l in
                    l.opacity = 1 - pop
                    l.draw(Text("✓").font(pal.mono(9 * k)).foregroundColor(pal.status(.working)),
                           at: CGPoint(x: p.x, y: p.y - CGFloat(pop) * 8 * k), anchor: .center)
                }
            }
            return
        }
        let c: Color = e.state == .winning ? red : (e.state == .engaged ? pal.text : pal.text2)
        var shape = Path()
        switch e.kind {
        case .bug:
            let r = 4.5 * k
            for i in 0..<6 {
                let a = Double(i) / 6 * .pi * 2 + .pi / 6
                let q = CGPoint(x: p.x + CGFloat(cos(a)) * r, y: p.y + CGFloat(sin(a)) * r)
                if i == 0 { shape.move(to: q) } else { shape.addLine(to: q) }
            }
            shape.closeSubpath()
            shape.move(to: CGPoint(x: p.x - 2 * k, y: p.y - r)); shape.addLine(to: CGPoint(x: p.x - 3.5 * k, y: p.y - r - 2.5 * k))
            shape.move(to: CGPoint(x: p.x + 2 * k, y: p.y - r)); shape.addLine(to: CGPoint(x: p.x + 3.5 * k, y: p.y - r - 2.5 * k))
        case .task:
            let r = 5 * k
            shape.move(to: CGPoint(x: p.x, y: p.y - r)); shape.addLine(to: CGPoint(x: p.x + r, y: p.y))
            shape.addLine(to: CGPoint(x: p.x, y: p.y + r)); shape.addLine(to: CGPoint(x: p.x - r, y: p.y)); shape.closeSubpath()
        }
        if e.state == .winning { g.fill(shape, with: .color(red.opacity(0.18))) }
        if let s = e.shot, s > 0.3, s < 0.8 { g.fill(shape, with: .color(pal.text.opacity(0.35))) }
        g.stroke(shape, with: .color(c), lineWidth: DS.Stroke.line)
        let bar = CGRect(x: p.x - 7 * k, y: p.y - 8 * k - 4, width: 14 * k, height: 2)
        g.fill(Path(bar), with: .color(pal.line))
        g.fill(Path(CGRect(x: bar.minX, y: bar.minY, width: bar.width * CGFloat(min(max(e.hp, 0), 1)), height: bar.height)),
               with: .color(e.state == .winning ? red : pal.text2))
    }

    /// An enemy camp: a dashed hairline ring with its count, red while an enemy there is winning.
    static func camp(_ c: RTSCamp, label: Bool, pal: DS.Palette, in g: GraphicsContext) {
        let ring = Path(ellipseIn: CGRect(x: c.center.x - c.radius, y: c.center.y - c.radius, width: c.radius * 2, height: c.radius * 2))
        g.stroke(ring, with: .color(c.winning ? pal.status(.error).opacity(0.7) : pal.lineStrong),
                 style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: [3, 3]))
        guard label else { return }
        var parts: [String] = []
        if c.bugs > 0 { parts.append("\(c.bugs) \(c.bugs == 1 ? "BUG" : "BUGS")") }
        if c.tasks > 0 { parts.append("\(c.tasks) \(c.tasks == 1 ? "TASK" : "TASKS")") }
        if c.overflow > 0 { parts.append("+\(c.overflow)") }
        g.draw(Text(parts.joined(separator: " · ")).font(pal.mono(9)).tracking(0.7)
                .foregroundColor(c.winning ? pal.status(.error) : pal.faint),
               at: CGPoint(x: c.center.x, y: c.center.y + c.radius + 3), anchor: .top)
    }
}
// MARK: - Battlefield

struct RTSBattlefield: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    let units: [RTSUnit]
    let world: CGSize
    let camera: CGPoint
    var scale: CGFloat = 1
    @Binding var selection: Set<String>
    @Binding var hovered: String?
    @State private var drag: CGRect?

    private func time(_ date: Date) -> TimeInterval? { ctx.reduceMotion ? nil : date.timeIntervalSinceReferenceDate }

    var body: some View {
        ZStack {
            Canvas { g, size in drawFloor(g, size: size) }
            if ctx.reduceMotion {
                Canvas { g, _ in drawUnits(g, map: RTSLayout.map(units, world: world, at: nil, scale: scale), time: nil) }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { tl in
                    Canvas { g, _ in
                        let t = time(tl.date)
                        drawUnits(g, map: RTSLayout.map(units, world: world, at: t, scale: scale), time: t)
                    }
                }
            }
            if let drag {
                Rectangle().fill(pal.text.opacity(0.04))
                    .overlay(Rectangle().strokeBorder(pal.text, lineWidth: DS.Stroke.line))
                    .frame(width: drag.width, height: drag.height)
                    .position(x: drag.midX, y: drag.midY)
                    .allowsHitTesting(false)
            }
            if ctx.droids.isEmpty {
                Text("No units deployed").dsLabel(pal.text2, in: pal)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let p): hovered = hit(p)
            case .ended: hovered = nil
            }
        }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if hypot(v.translation.width, v.translation.height) > 4 {
                    drag = CGRect(origin: v.startLocation, size: CGSize(width: v.translation.width, height: v.translation.height)).standardized
                }
            }
            .onEnded { v in
                if let rect = drag {
                    let worldRect = rect.offsetBy(dx: camera.x, dy: camera.y)
                    selection = Set(RTSLayout.select(RTSLayout.map(units, world: world, at: time(Date()), scale: scale).units, in: worldRect))
                    if selection.count == 1, let id = selection.first { ctx.focus(id) }
                } else if let id = hit(v.location) {
                    ctx.open(id)
                } else {
                    selection = []
                }
                drag = nil
            })
        .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \(RTSUnit($0).role.label)" } ?? "")
    }

    private func hit(_ p: CGPoint) -> String? {
        RTSLayout.hitTest(RTSLayout.map(units, world: world, at: time(Date()), scale: scale).units,
                          at: CGPoint(x: p.x + camera.x, y: p.y + camera.y), tolerance: 9)
    }

    private func drawFloor(_ g: GraphicsContext, size: CGSize) {
        var g = g
        g.translateBy(x: -camera.x, y: -camera.y)
        // Line grid: hairlines every 32pt, every 4th at full line opacity.
        var minor = Path(), major = Path()
        var i = 0
        for x in stride(from: CGFloat(0), through: world.width, by: 32) {
            if i % 4 == 0 { major.move(to: CGPoint(x: x, y: 0)); major.addLine(to: CGPoint(x: x, y: world.height)) }
            else { minor.move(to: CGPoint(x: x, y: 0)); minor.addLine(to: CGPoint(x: x, y: world.height)) }
            i += 1
        }
        i = 0
        for y in stride(from: CGFloat(0), through: world.height, by: 32) {
            if i % 4 == 0 { major.move(to: CGPoint(x: 0, y: y)); major.addLine(to: CGPoint(x: world.width, y: y)) }
            else { minor.move(to: CGPoint(x: 0, y: y)); minor.addLine(to: CGPoint(x: world.width, y: y)) }
            i += 1
        }
        g.stroke(minor, with: .color(pal.line.opacity(0.45)), lineWidth: DS.Stroke.hairline)
        g.stroke(major, with: .color(pal.line), lineWidth: DS.Stroke.hairline)

        let map = RTSLayout.map(units, world: world, at: nil, scale: scale)
        let small = min(size.width, size.height) < 200
        for c in map.camps {
            let cell = map.bases.first { $0.group == c.group }?.cell.width ?? 0
            RTSGlyph.camp(c, label: !small && cell >= 180, pal: pal, in: g)
        }
        for b in map.bases {
            // Planned route base → field, dashed.
            var route = Path()
            route.move(to: CGPoint(x: b.base.maxX + 4, y: b.base.midY))
            route.addLine(to: CGPoint(x: b.field.x - b.fieldRadius, y: b.field.y))
            g.stroke(route, with: .color(pal.line), style: StrokeStyle(lineWidth: DS.Stroke.line, dash: [2, 3]))
            // Resource field: a ring of small diamonds.
            var crystals = Path()
            let count = b.fieldRadius >= 14 ? 6 : (b.fieldRadius >= 8 ? 4 : 0)
            for k in 0..<count {
                let a = Double(k) / Double(count) * .pi * 2 + (count == 4 ? .pi / 4 : 0)
                let c = CGPoint(x: b.field.x + CGFloat(cos(a)) * b.fieldRadius * 0.55, y: b.field.y + CGFloat(sin(a)) * b.fieldRadius * 0.55)
                let s: CGFloat = count == 6 ? 3 : 2
                crystals.move(to: CGPoint(x: c.x, y: c.y - s)); crystals.addLine(to: CGPoint(x: c.x + s, y: c.y))
                crystals.addLine(to: CGPoint(x: c.x, y: c.y + s)); crystals.addLine(to: CGPoint(x: c.x - s, y: c.y)); crystals.closeSubpath()
            }
            g.stroke(crystals, with: .color(pal.faint), lineWidth: DS.Stroke.line)
            g.stroke(Path(ellipseIn: CGRect(x: b.field.x - b.fieldRadius, y: b.field.y - b.fieldRadius,
                                            width: b.fieldRadius * 2, height: b.fieldRadius * 2)),
                     with: .color(pal.line), lineWidth: DS.Stroke.hairline)
            // The base.
            let rr = Path(roundedRect: b.base, cornerRadius: DS.Radius.sm)
            g.fill(rr, with: .color(pal.surface))
            g.stroke(rr, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
            // Gate: a short bar under the base where waiting units queue.
            var gate = Path()
            gate.move(to: CGPoint(x: b.base.midX - 6, y: b.base.maxY + 3)); gate.addLine(to: CGPoint(x: b.base.midX + 6, y: b.base.maxY + 3))
            g.stroke(gate, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
            if !small {
                // Keep the name clear of the resource field: about 6pt per mono character at 9pt.
                let room = max(4, Int((b.field.x - b.fieldRadius - b.base.minX - 6) / 6.2))
                var name = (b.name ?? "unassigned").uppercased()
                if name.count + 4 > room { name = String(name.prefix(max(1, room - 5))) + "…" }
                let label = "\(b.group) · \(name)"
                g.draw(Text(label).font(pal.mono(9)).tracking(0.7).foregroundColor(pal.text2),
                       at: CGPoint(x: b.base.minX, y: b.base.minY - 6), anchor: .bottomLeading)
                if let extra = map.overflow[b.group] {
                    g.draw(Text("+\(extra)").font(pal.mono(9)).foregroundColor(pal.faint),
                           at: CGPoint(x: b.base.maxX + 3, y: b.base.minY), anchor: .topLeading)
                }
            } else {
                g.draw(Text("\(b.group)").font(pal.mono(9)).foregroundColor(pal.text2),
                       at: CGPoint(x: b.base.minX - 2, y: b.base.minY - 2), anchor: .bottomTrailing)
            }
        }
    }

    private func drawUnits(_ g: GraphicsContext, map: RTSMap, time: TimeInterval?) {
        var g = g
        g.translateBy(x: -camera.x, y: -camera.y)
        let k = scale
        let foes = Dictionary(map.enemies.map { ($0.unitId, $0) }, uniquingKeysWith: { a, _ in a })
        for e in map.enemies { RTSGlyph.enemy(e, scale: k, pal: pal, in: g) }
        for u in map.units {
            RTSGlyph.draw(u.status, at: u.point, heading: u.heading, scale: u.role == .fighter || u.role == .routed ? k : 1, pal: pal, in: g)
            if u.role == .fighter, let t = u.target, let shot = foes[u.id]?.shot {
                // Tracer from barrel to target and a muzzle tick: flat strokes, gone within a third of a shot.
                let dx = t.x - u.point.x, dy = t.y - u.point.y
                let len = max(hypot(dx, dy), 1)
                let ux = dx / len, uy = dy / len
                let from = CGPoint(x: u.point.x + ux * 6 * k, y: u.point.y + uy * 6 * k)
                let to = CGPoint(x: t.x - ux * 5 * k, y: t.y - uy * 5 * k)
                var tracer = Path(); tracer.move(to: from); tracer.addLine(to: to)
                g.stroke(tracer, with: .color(pal.text.opacity(0.55 * (1 - shot))), lineWidth: DS.Stroke.hairline)
                var muzzle = Path()
                muzzle.move(to: CGPoint(x: from.x - uy * 2 * k, y: from.y + ux * 2 * k))
                muzzle.addLine(to: CGPoint(x: from.x + uy * 2 * k, y: from.y - ux * 2 * k))
                g.stroke(muzzle, with: .color(pal.text), lineWidth: DS.Stroke.line)
            }
            if u.role == .needsYou {
                g.draw(Text("?").font(pal.mono(9)).foregroundColor(pal.accent), at: CGPoint(x: u.point.x, y: u.point.y - 7), anchor: .bottom)
            }
            if selection.contains(u.id) || u.id == hovered {
                let r: CGFloat = u.status == .waiting ? 8 : (u.role == .fighter ? 6.5 * k : 6.5)
                g.stroke(Path(ellipseIn: CGRect(x: u.point.x - r, y: u.point.y - r, width: r * 2, height: r * 2)),
                         with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
            }
        }
        if let id = hovered, let u = map.units.first(where: { $0.id == id }),
           let d = ctx.droids.first(where: { $0.id == id }) {
            let t = g.resolve(Text("\(d.title) · \(u.role.label)").font(pal.mono(9))
                .foregroundColor(d.status == .waiting ? pal.accent : pal.text))
            let sz = t.measure(in: CGSize(width: 300, height: 20))
            let box = CGRect(x: u.point.x + 10, y: u.point.y - sz.height / 2 - 3, width: sz.width + 10, height: sz.height + 6)
            let path = Path(roundedRect: box, cornerRadius: DS.Radius.sm)
            g.fill(path, with: .color(pal.surface)); g.stroke(path, with: .color(pal.line), lineWidth: DS.Stroke.line)
            g.draw(t, at: CGPoint(x: box.minX + 5, y: box.midY), anchor: .leading)
        }
    }}

// MARK: - Minimap

struct RTSMinimap: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    let units: [RTSUnit]
    let world: CGSize
    let viewport: CGSize
    let camera: CGPoint
    let onMove: (CGPoint) -> Void

    var body: some View {
        GeometryReader { geo in
            let k = min(geo.size.width / max(world.width, 1), geo.size.height / max(world.height, 1))
            let frame = CGRect(x: 0, y: 0, width: world.width * k, height: world.height * k)
            Canvas { g, _ in
                g.fill(Path(frame), with: .color(pal.sunken))
                let map = RTSLayout.map(units, world: world, at: nil)
                for b in map.bases {
                    g.stroke(Path(CGRect(x: b.base.minX * k, y: b.base.minY * k, width: max(b.base.width * k, 3), height: max(b.base.height * k, 3))),
                             with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
                }
                for e in map.enemies {
                    let c = e.state == .winning ? pal.status(.error) : pal.text2
                    g.stroke(Path(CGRect(x: e.point.x * k - 1.5, y: e.point.y * k - 1.5, width: 3, height: 3)), with: .color(c), lineWidth: DS.Stroke.hairline)
                }
                for u in map.units {
                    let c = u.status == .waiting ? pal.accent : pal.status(u.status)
                    g.fill(Path(CGRect(x: u.point.x * k - 1, y: u.point.y * k - 1, width: 2, height: 2)), with: .color(c))
                }
                let view = CGRect(x: camera.x * k, y: camera.y * k, width: min(viewport.width, world.width) * k,
                                  height: min(viewport.height, world.height) * k)
                g.stroke(Path(frame.insetBy(dx: 0.5, dy: 0.5)), with: .color(pal.line), lineWidth: DS.Stroke.line)
                g.stroke(Path(view.insetBy(dx: 0.5, dy: 0.5)), with: .color(pal.text), lineWidth: DS.Stroke.line)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                onMove(CGPoint(x: v.location.x / k, y: v.location.y / k))
            })
            .help("Click or drag to move the camera")
        }
    }
}

// MARK: - Resource bar

struct RTSResources: View {
    @Environment(\.modePalette) private var pal
    let droids: [ModeDroid]
    let compact: Bool
    var wide = false

    var body: some View {
        let tokens = droids.compactMap(\.tokens).reduce(0, +)
        let waiting = droids.filter { $0.status == .waiting }.count
        let units = droids.map(RTSUnit.init)
        let fighting = units.filter { $0.role == .fighter }.count
        let bugs = units.filter { $0.isBug && $0.role != .done }.count
        HStack(spacing: compact ? DS.space(2) : DS.space(4)) {
            if wide {
                item("Units", "\(droids.count)", color: pal.text)
                item("Tokens", tokens > 0 ? RTSLayout.tokens(tokens) : "—", color: pal.text)
            }
            if !compact {
                item("Fighting", "\(fighting)", color: fighting > 0 ? pal.text : pal.faint)
            }
            if wide {
                item("Bugs", "\(bugs)", color: bugs > 0 ? pal.text : pal.faint)
            }
            ForEach([ModeStatus.working, .idle, .error, .done], id: \.self) { s in
                let n = droids.filter { $0.status == s }.count
                HStack(spacing: DS.space(1)) {
                    Canvas { g, sz in RTSGlyph.draw(s, at: CGPoint(x: sz.width / 2, y: sz.height / 2), heading: 0, pal: pal, in: g) }
                        .frame(width: 10, height: 10)
                    Text("\(n)").font(pal.mono(compact ? 10 : 12)).monospacedDigit().foregroundStyle(n > 0 ? pal.text : pal.faint)
                }
                .fixedSize()
                .help("\(n) \(s.label.lowercased())")
            }
            Spacer(minLength: 0)
            HStack(spacing: DS.space(1)) {
                Text(compact ? "Need" : "Need you").dsLabel(waiting > 0 ? pal.accent : pal.faint, size: 9, in: pal)
                Text("\(waiting)").font(pal.mono(compact ? 10 : 12)).monospacedDigit().foregroundStyle(waiting > 0 ? pal.accent : pal.faint)
            }
            .fixedSize()
        }
        .lineLimit(1)
    }

    private func item(_ k: String, _ v: String, color: Color) -> some View {
        HStack(spacing: DS.space(1)) {
            Text(k).dsLabel(pal.faint, size: 9, in: pal)
            Text(v).font(pal.mono(12)).monospacedDigit().foregroundStyle(color)
        }
        .fixedSize()
    }
}

// MARK: - Control-group roster

struct RTSRoster: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    let units: [RTSUnit]
    @Binding var selection: Set<String>
    let horizontal: Bool
    let onPick: (Int) -> Void

    var body: some View {
        let names = RTSLayout.groups(units)
        if names.isEmpty {
            Text("No control groups").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if horizontal {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.space(2)) {
                    ForEach(Array(names.enumerated()), id: \.offset) { i, name in group(i + 1, name) }
                }
                .padding(.vertical, DS.space(1))
            }
            .frame(maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.space(1)) {
                    ForEach(Array(names.enumerated()), id: \.offset) { i, name in group(i + 1, name) }
                }
                .padding(DS.space(2))
            }
        }
    }

    private func group(_ number: Int, _ name: String?) -> some View {
        let members = units.filter { $0.group == name }.sorted { ($0.status.urgency, $0.id) < ($1.status.urgency, $1.id) }
        let selected = !members.isEmpty && members.allSatisfy { selection.contains($0.id) }
        let waiting = members.contains { $0.status == .waiting }
        return Button { onPick(number) } label: {
            HStack(spacing: DS.space(2)) {
                Text("\(number)").font(pal.mono(10)).foregroundStyle(pal.text)
                    .frame(width: 16, height: 16)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(pal.lineStrong, lineWidth: DS.Stroke.line))
                Text((name ?? "unassigned").uppercased()).font(pal.mono(9)).tracking(0.7)
                    .foregroundStyle(waiting ? pal.accent : pal.text2).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: horizontal ? 110 : .infinity, alignment: .leading)
                Canvas { g, sz in
                    let shown = members.prefix(Int(sz.width / 10))
                    for (i, u) in shown.enumerated() {
                        RTSGlyph.draw(u.status, at: CGPoint(x: 5 + CGFloat(i) * 10, y: sz.height / 2), heading: 0, scale: 0.8, pal: pal, in: g)
                    }
                }
                .frame(width: CGFloat(min(members.count, horizontal ? 8 : 10)) * 10, height: 14)
                Text("\(members.count)").font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.faint)
            }
            .padding(.horizontal, DS.space(2))
            .frame(height: 26)
            .background(selected ? pal.hover : pal.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.md)
                .strokeBorder(selected ? pal.text : pal.line, lineWidth: selected ? DS.Stroke.emphasis : DS.Stroke.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Control group \(number): \(name ?? "unassigned") · \(members.count) units")
    }
}

// MARK: - Selection panel

struct RTSSelectionPanel: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    let selection: Set<String>
    let hovered: String?

    var body: some View {
        let picked = ctx.droids.filter { selection.contains($0.id) }.sorted { ($0.status.urgency, $0.id) < ($1.status.urgency, $1.id) }
        VStack(alignment: .leading, spacing: DS.space(1)) {
            Text(picked.isEmpty ? "Selection" : "Selection · \(picked.count)").dsLabel(pal.faint, size: 9, in: pal)
            if picked.isEmpty {
                if let d = hovered.flatMap({ id in ctx.droids.first { $0.id == id } }) {
                    ModeDroidRow(droid: d, ctx: ctx)
                } else {
                    Text("Drag on the map to select units, or pick a control group.")
                        .font(pal.sans(11)).foregroundStyle(pal.text2).lineLimit(2)
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) { ForEach(picked) { ModeDroidRow(droid: $0, ctx: ctx) } }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(DS.space(2))
    }
}

#Preview("RTS · strip") { RTSView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("RTS · column") { RTSView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("RTS · compact") { RTSView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("RTS · regular") { RTSView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("RTS · large") { RTSView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("RTS · 60") { RTSView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("RTS · empty") { RTSView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
