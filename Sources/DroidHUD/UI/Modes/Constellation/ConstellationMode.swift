import DroidHUDCore
import SwiftUI

enum ConstellationMode {
    static let descriptor = ModeDescriptor(
        id: "constellation", name: "Constellation",
        blurb: "Droids as stars linked by workstream and machine; drag them into shape.",
        symbol: "point.3.connected.trianglepath.dotted", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(ConstellationView(ctx: $0)) })
}

/// Holds the force simulation across redraws; a class so a frame can step it without re-rendering.
final class ConstellationState {
    let sim = ConstellationSimulation()
    var dragging: String?
}

struct ConstellationView: View {
    let ctx: ModeContext
    @State private var state = ConstellationState()
    @State private var live = true
    @State private var hovered: String?
    @State private var hoverPoint: CGPoint = .zero
    @State private var pinned = 0

    private var p: DS.Palette { ctx.palette }
    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var showsChrome: Bool { ctx.sizeClass == .regular || ctx.sizeClass == .large }
    private var showsNames: Bool { ctx.sizeClass != .strip && ctx.sizeClass != .compact }
    private var starScale: CGFloat {
        switch ctx.sizeClass {
        case .strip, .compact: return 0.7
        case .column, .regular: return 0.85
        case .large: return 1
        }
    }

    private var field: CGRect {
        let w = ctx.size.width, h = ctx.size.height
        switch ctx.sizeClass {
        case .strip: return CGRect(x: 8, y: 6, width: w - 16, height: h - 12)
        case .compact: return CGRect(x: 12, y: 30, width: w - 24, height: h - 42)
        case .column: return CGRect(x: 12, y: 44, width: w - 24, height: h - 56)
        default: return CGRect(x: 16, y: 56, width: w - 32, height: h - 56 - 28 - 12)
        }
    }

    private var nodes: [ConstellationNode] {
        ctx.droids.map {
            ConstellationNode(id: $0.id, workstream: $0.workstream, machine: $0.machine,
                              order: $0.startedAt?.timeIntervalSince1970 ?? 0,
                              radius: ConstellationLayout.starRadius(tokens: $0.tokens, scale: starScale))
        }
    }

    var body: some View {
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let sim = state.sim
        let _ = prepare(sim)

        ZStack(alignment: .topLeading) {
            if !isStrip { DSDotGrid(color: p.faint) }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !live || ctx.reduceMotion)) { _ in
                Canvas { g, _ in
                    if live && !ctx.reduceMotion {
                        sim.tick()
                        if sim.isSettled && state.dragging == nil { DispatchQueue.main.async { live = false } }
                    }
                    draw(g, sim: sim, byId: byId)
                }
            }
            .frame(width: ctx.size.width, height: ctx.size.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    hoverPoint = pt
                    let id = sim.hit(pt)
                    if id != hovered { hovered = id; if let id { ctx.focus(id) } }
                case .ended: hovered = nil
                }
            }
            .gesture(drag(sim))
            .simultaneousGesture(SpatialTapGesture().onEnded { v in
                if let id = sim.hit(v.location) { ctx.open(id) }
            })
            .help(hovered.flatMap { byId[$0] }.map { "\($0.title) · \($0.status.label)" } ?? "")

            if ctx.droids.isEmpty {
                Text("NO STARS IN VIEW").dsLabel(p.text3, in: p).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !isStrip { header(sim) }
            if showsChrome && !ctx.droids.isEmpty { legend }
            if let id = hovered, let d = byId[id], !isStrip, state.dragging == nil { callout(d) }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
        .onChange(of: ctx.droids) { _, _ in live = true }
        .onChange(of: ctx.size) { _, _ in live = true }
    }

    /// Feeds the current droids and bounds into the simulation; runs it to rest when motion is off.
    private func prepare(_ sim: ConstellationSimulation) {
        sim.resize(to: field)
        let changed = sim.sync(nodes: nodes)
        if ctx.reduceMotion && (changed || !sim.isSettled) { sim.settle() }
    }

    private func drag(_ sim: ConstellationSimulation) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { v in
                if state.dragging == nil { state.dragging = sim.hit(v.startLocation) }
                guard let id = state.dragging else { return }
                sim.drag(id, to: v.location)
                if ctx.reduceMotion { sim.settle() }
                live = true
                hovered = id
            }
            .onEnded { _ in
                state.dragging = nil
                sim.endDrag()
                pinned = sim.pinnedIDs.count
            }
    }

    // MARK: Drawing

    private func draw(_ g: GraphicsContext, sim: ConstellationSimulation, byId: [String: ModeDroid]) {
        let pos = sim.positions
        guard !pos.isEmpty else { return }
        for l in sim.links where l.a < pos.count && l.b < pos.count {
            var path = Path()
            path.move(to: pos[l.a])
            path.addLine(to: pos[l.b])
            if l.kind == .workstream {
                g.stroke(path, with: .color(p.lineStrong), lineWidth: DS.Stroke.line)
            } else {
                g.stroke(path, with: .color(p.line), lineWidth: DS.Stroke.hairline)
            }
        }
        if showsNames {
            for c in sim.clusters() where c.name != "" {
                let t = Text(ConstellationLayout.truncate(c.name.uppercased(), max: ctx.sizeClass == .column ? 18 : 24))
                    .font(p.mono(9)).tracking(0.8).foregroundColor(p.text3)
                let r = g.resolve(t)
                let s = r.measure(in: CGSize(width: 200, height: 12))
                let x = min(max(c.top.x - s.width / 2, 4), ctx.size.width - s.width - 4)
                g.draw(r, in: CGRect(x: x, y: max(c.top.y - s.height - 6, field.minY - 14), width: s.width, height: s.height))
            }
        }
        var labelRects: [CGRect] = []
        let pinnedIDs = sim.pinnedIDs
        for (i, n) in sim.nodes.enumerated() where i < pos.count {
            guard let d = byId[n.id] else { continue }
            let pt = pos[i]
            // Stars quiet for a while sit one discrete step dimmer.
            let dim = d.status == .working && ConstellationLayout.brightness(lastActivity: d.lastActivity, now: ctx.now) < 0.5
            var gg = g
            if dim { gg.opacity = 0.5 }
            ConstellationGlyph.draw(gg, d.status, at: pt, r: n.radius, palette: p)
            if pinnedIDs.contains(n.id) {
                // A pinned star gets a small tick below it.
                var tick = Path()
                tick.move(to: CGPoint(x: pt.x - 3, y: pt.y + n.radius + 4))
                tick.addLine(to: CGPoint(x: pt.x + 3, y: pt.y + n.radius + 4))
                g.stroke(tick, with: .color(p.text3), lineWidth: DS.Stroke.line)
            }
            if n.id == hovered {
                let rr = n.radius + 5
                g.stroke(Path(ellipseIn: CGRect(x: pt.x - rr, y: pt.y - rr, width: 2 * rr, height: 2 * rr)),
                         with: .color(p.text), lineWidth: DS.Stroke.emphasis)
            }
            if ctx.sizeClass == .large && d.status == .waiting {
                let side = ConstellationLayout.labelSide(for: pt, in: field)
                let t = Text(ConstellationLayout.truncate(d.title.uppercased(), max: 26))
                    .font(p.mono(9)).tracking(0.6).foregroundColor(p.text2)
                let r = g.resolve(t)
                let s = r.measure(in: CGSize(width: 220, height: 12))
                let x = side == .trailing ? pt.x + n.radius + 8 : pt.x - n.radius - 8 - s.width
                let rect = CGRect(x: x, y: pt.y - s.height / 2, width: s.width, height: s.height)
                // Drop a label rather than overprint another one; hover still names the star.
                if !labelRects.contains(where: { $0.insetBy(dx: -4, dy: -2).intersects(rect) }) {
                    labelRects.append(rect)
                    g.draw(r, in: rect)
                }
            }
        }
    }

    // MARK: Chrome

    private func header(_ sim: ConstellationSimulation) -> some View {
        HStack(spacing: 8) {
            Text("Constellation").dsLabel(p.text2, in: p).lineLimit(1)
            Spacer(minLength: 4)
            if pinned > 0 && ctx.sizeClass != .compact {
                Button {
                    sim.releaseAll()
                    pinned = 0
                    live = true
                } label: {
                    Text("RELEASE \(pinned)").font(p.mono(9)).tracking(0.7).foregroundStyle(p.text2)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.line, lineWidth: DS.Stroke.line))
                }
                .buttonStyle(.plain)
                .help("Let pinned stars drift back")
            } else if ctx.sizeClass != .column {
                Text("\(ctx.droids.count) \(ctx.droids.count == 1 ? "STAR" : "STARS")").font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3)
                    .monospacedDigit().lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, showsChrome ? 12 : 8)
        .frame(width: ctx.size.width, alignment: .leading)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([ModeStatus.waiting, .working, .idle, .error, .done], id: \.self) { s in
                HStack(spacing: 5) {
                    Canvas { g, size in ConstellationGlyph.draw(g, s, at: CGPoint(x: size.width / 2, y: size.height / 2), r: 3, palette: p) }
                        .frame(width: 12, height: 12)
                    Text(s.label).font(p.mono(9)).tracking(0.7).textCase(.uppercase).foregroundStyle(p.text3)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if ctx.sizeClass == .large {
                HStack(spacing: 5) {
                    Rectangle().fill(p.lineStrong).frame(width: 14, height: 1)
                    Text("WORKSTREAM").font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3)
                    Rectangle().fill(p.line).frame(width: 14, height: 0.5).padding(.leading, 6)
                    Text("MACHINE").font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3)
                }
                .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: ctx.size.width, height: 28, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(p.line).frame(height: DS.Stroke.line) }
        .offset(y: ctx.size.height - 28)
    }

    private func callout(_ d: ModeDroid) -> some View {
        let w: CGFloat = min(210, ctx.size.width - 16)
        let x = min(max(hoverPoint.x + 12, 8), ctx.size.width - w - 8)
        let y = hoverPoint.y + 56 > ctx.size.height ? max(hoverPoint.y - 52, 0) : hoverPoint.y + 12
        let where_ = [d.workstream, d.machine].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(p.sans(11)).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
            Text("\(d.status.label)\(where_.isEmpty ? "" : " · " + where_)")
                .dsLabel(d.status == .waiting ? p.accent : p.text3, size: 9, in: p).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(width: w, alignment: .leading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).strokeBorder(p.line, lineWidth: DS.Stroke.line))
        .offset(x: x, y: y)
        .allowsHitTesting(false)
    }
}

/// Status marks that read without colour (design language: dot, ring, hollow, square, check).
enum ConstellationGlyph {
    static func draw(_ g: GraphicsContext, _ s: ModeStatus, at p: CGPoint, r: CGFloat, palette: DS.Palette) {
        let c = palette.status(s)
        let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        // Clear the links behind every star so lines end at its edge.
        g.fill(Path(ellipseIn: CGRect(x: p.x - r - 1.5, y: p.y - r - 1.5, width: 2 * r + 3, height: 2 * r + 3)),
               with: .color(palette.bg))
        switch s {
        case .working:
            g.fill(dot, with: .color(c))
        case .waiting:
            g.fill(dot, with: .color(c))
            let rr = r * 1.7 + 1
            g.stroke(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: 2 * rr, height: 2 * rr)),
                     with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .butt))
        case .idle:
            g.stroke(Path(ellipseIn: CGRect(x: p.x - r + 0.5, y: p.y - r + 0.5, width: 2 * r - 1, height: 2 * r - 1)),
                     with: .color(palette.text3), lineWidth: DS.Stroke.line)
        case .error:
            g.stroke(Path(CGRect(x: p.x - r + 0.5, y: p.y - r + 0.5, width: 2 * r - 1, height: 2 * r - 1)),
                     with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: p.x - r, y: p.y))
            check.addLine(to: CGPoint(x: p.x - r * 0.25, y: p.y + r * 0.75))
            check.addLine(to: CGPoint(x: p.x + r, y: p.y - r * 0.8))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round))
        }
    }
}

#Preview("Constellation · strip") { ConstellationView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Constellation · column") { ConstellationView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Constellation · compact") { ConstellationView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Constellation · regular") { ConstellationView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Constellation · large") { ConstellationView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Constellation · 60") { ConstellationView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Constellation · empty") { ConstellationView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
