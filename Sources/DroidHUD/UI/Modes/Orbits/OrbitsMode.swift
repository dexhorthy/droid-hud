import DroidHUDCore
import SwiftUI

enum OrbitsMode {
    static let descriptor = ModeDescriptor(
        id: "orbits", name: "Orbits", blurb: "A solar system: orbit radius is age, speed is activity, size is tokens.",
        symbol: "circle.circle", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(OrbitsView(ctx: $0)) })
}

/// Mutable per-view simulation state; a class so drawing can advance it without re-rendering.
final class OrbitsSim {
    let clock = OrbitsLayout.Clock()
    var hits: [OrbitsLayout.Hit] = []
}

struct OrbitsView: View {
    let ctx: ModeContext
    @State private var sim = OrbitsSim()
    @State private var hovered: String?
    @State private var hoverPoint: CGPoint = .zero

    private var p: DS.Palette { ctx.palette }
    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var isColumn: Bool { ctx.sizeClass == .column }
    private var showsChrome: Bool { ctx.sizeClass == .regular || ctx.sizeClass == .large }

    private var bodies: [OrbitsLayout.Body] {
        ctx.droids.map {
            OrbitsLayout.Body(id: $0.id, phase: OrbitsLayout.Phase(rawValue: $0.status.rawValue) ?? .idle,
                              startedAt: $0.startedAt, lastActivity: $0.lastActivity, tokens: $0.tokens)
        }
    }

    /// The area the orrery is drawn in, below the header and above the legend or list.
    private var orreryRect: CGRect {
        let w = ctx.size.width, h = ctx.size.height
        switch ctx.sizeClass {
        case .strip: return CGRect(x: 0, y: 0, width: w, height: h)
        case .column: return CGRect(x: 0, y: 28, width: w, height: min(w, h - 28))
        case .compact: return CGRect(x: 0, y: 22, width: w, height: h - 22)
        default: return CGRect(x: 0, y: 36, width: w, height: h - 36 - 28)
        }
    }

    var body: some View {
        let bodies = self.bodies
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let scale = OrbitsLayout.scale(for: bodies, now: ctx.now)
        let rect = orreryRect
        let ellipse = OrbitsLayout.ellipse(in: rect, inset: isStrip ? 10 : 18, flatten: isStrip)
        let inner = 0.16
        let targets = Dictionary(bodies.map {
            ($0.id, OrbitsLayout.Clock.Target(speed: OrbitsLayout.angularSpeed(of: $0, now: ctx.now),
                                              waiting: $0.phase == .waiting))
        }, uniquingKeysWith: { a, _ in a })

        ZStack(alignment: .topLeading) {
            if !isStrip { DSDotGrid(color: p.faint) }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                Canvas { g, _ in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    if !ctx.reduceMotion { sim.clock.advance(to: t, targets: targets) }
                    draw(g, t: t, bodies: bodies, byId: byId, scale: scale, ellipse: ellipse, inner: inner)
                }
            }
            .frame(width: ctx.size.width, height: ctx.size.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    hoverPoint = pt
                    let id = OrbitsLayout.hitTest(pt, in: sim.hits)
                    if id != hovered { hovered = id; if let id { ctx.focus(id) } }
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let id = OrbitsLayout.hitTest(v.location, in: sim.hits) { ctx.open(id) }
            })
            .help(hovered.flatMap { byId[$0] }.map { "\($0.title) · \($0.status.label)" } ?? "")

            if ctx.droids.isEmpty {
                Text("NO BODIES IN ORBIT").dsLabel(p.text3, in: p).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !isStrip { header }
            if showsChrome && !ctx.droids.isEmpty { legend }
            if isColumn && !ctx.droids.isEmpty { columnList(byId: byId, below: rect.maxY + 4) }
            if let id = hovered, let d = byId[id], !isStrip { callout(d) }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Drawing

    private func draw(_ g: GraphicsContext, t: TimeInterval, bodies: [OrbitsLayout.Body], byId: [String: ModeDroid],
                      scale: OrbitsLayout.AgeScale, ellipse: OrbitsLayout.Ellipse, inner: Double) {
        guard !bodies.isEmpty else { sim.hits = []; return }
        // Age rings at readable ticks.
        var lastLabelY = -CGFloat.infinity
        for tick in scale.visibleTicks.reversed() {
            let f = inner + (1 - inner) * scale.fraction(tick)
            g.stroke(Path(ellipseIn: ellipse.rect(fraction: f)), with: .color(p.line), lineWidth: DS.Stroke.hairline)
            let labelY = ellipse.point(fraction: f, angle: -.pi / 2).y
            // Skip a tick label that would collide with the previous one on a small orrery.
            if !isStrip && ctx.sizeClass != .compact && labelY - lastLabelY >= 14 {
                lastLabelY = labelY
                let at = ellipse.point(fraction: f, angle: -.pi / 2)
                g.draw(Text(OrbitsLayout.tickLabel(tick)).font(p.mono(9)).foregroundColor(p.text3),
                       at: CGPoint(x: at.x + 3, y: at.y - 1), anchor: .bottomLeading)
            }
        }
        if isStrip {
            g.draw(Text("AGE →").font(p.mono(9)).tracking(0.7).foregroundColor(p.text3),
                   at: CGPoint(x: ellipse.center.x + ellipse.rx, y: ellipse.center.y), anchor: .trailing)
        }

        let minR: Double = isStrip ? 2 : (ctx.sizeClass == .large ? 3 : 2.5)
        let maxR: Double = isStrip ? 4 : (ctx.sizeClass == .large ? 7 : 5.5)
        var placed: [(body: OrbitsLayout.Body, pt: CGPoint, r: CGFloat, depth: Double)] = bodies.map { b in
            let f = OrbitsLayout.orbitFraction(of: b, scale: scale, now: ctx.now, inner: inner)
            let a = sim.clock.angle(of: b.id)
            let r = CGFloat(OrbitsLayout.planetRadius(tokens: b.tokens, minRadius: minR, maxRadius: maxR, count: bodies.count))
            return (b, ellipse.point(fraction: f, angle: a), r, ellipse.depth(angle: a))
        }
        placed.sort { $0.depth < $1.depth }

        let sunR: CGFloat = isStrip ? 4 : 6
        let sunRect = CGRect(x: ellipse.center.x - sunR, y: ellipse.center.y - sunR, width: 2 * sunR, height: 2 * sunR)
        let behind = placed.filter { $0.depth < 0 }, front = placed.filter { $0.depth >= 0 }
        let arcPhase = ctx.reduceMotion ? 0.125
            : t.truncatingRemainder(dividingBy: DS.Motion.workingArcPeriod) / DS.Motion.workingArcPeriod

        var labelRects: [CGRect] = []
        func planet(_ e: (body: OrbitsLayout.Body, pt: CGPoint, r: CGFloat, depth: Double)) {
            guard let d = byId[e.body.id] else { return }
            if ellipse.isEdgeOn && e.depth < 0 {
                // Far side of an edge-on orbit reads dimmer (a discrete step, not a gradient).
                var gg = g
                gg.opacity = 0.5
                OrbitsGlyph.draw(gg, d.status, at: e.pt, r: e.r, palette: p)
            } else {
                OrbitsGlyph.draw(g, d.status, at: e.pt, r: e.r, palette: p)
            }
            if d.status == .working && !ctx.reduceMotion { OrbitsGlyph.workingArc(g, at: e.pt, r: e.r, phase: arcPhase, palette: p) }
            if d.status == .waiting, let rp = sim.clock.ripple(of: d.id, at: t) {
                let rr = e.r * (1 + 0.8 * CGFloat(rp)) * 1.7
                var gg = g
                gg.opacity = 0.4 * (1 - rp)
                gg.stroke(Path(ellipseIn: CGRect(x: e.pt.x - rr, y: e.pt.y - rr, width: 2 * rr, height: 2 * rr)),
                          with: .color(p.accent), lineWidth: DS.Stroke.line)
            }
            if d.id == hovered {
                let rr = e.r + 5
                g.stroke(Path(ellipseIn: CGRect(x: e.pt.x - rr, y: e.pt.y - rr, width: 2 * rr, height: 2 * rr)),
                         with: .color(p.text), lineWidth: DS.Stroke.emphasis)
            }
            if ctx.sizeClass == .large, d.status == .waiting {
                let age = d.startedAt.map { OrbitsLayout.ageLabel(ctx.now.timeIntervalSince($0)) } ?? "—"
                let label = Text("\(d.title.uppercased()) · \(age)").font(p.mono(9)).tracking(0.6).foregroundColor(p.text2)
                let res = g.resolve(label)
                let s = res.measure(in: CGSize(width: 180, height: 12))
                let leftSide = e.pt.x + e.r + 8 + s.width > ctx.size.width - 8
                let x = leftSide ? e.pt.x - e.r - 8 - s.width : e.pt.x + e.r + 8
                let rect = CGRect(x: x, y: e.pt.y - s.height / 2, width: s.width, height: s.height)
                // Crowded skies: drop a label rather than overprint another one; hover still names it.
                if !labelRects.contains(where: { $0.insetBy(dx: -4, dy: -2).intersects(rect) }) {
                    labelRects.append(rect)
                    g.draw(res, in: rect)
                }
            }
        }
        behind.forEach(planet)
        g.fill(Path(ellipseIn: sunRect), with: .color(p.bg))
        g.fill(Path(ellipseIn: sunRect.insetBy(dx: 1.5, dy: 1.5)), with: .color(p.text))
        g.stroke(Path(ellipseIn: sunRect.insetBy(dx: -3, dy: -3)), with: .color(p.lineStrong), lineWidth: DS.Stroke.line)
        front.forEach(planet)

        sim.hits = placed.map { OrbitsLayout.Hit(id: $0.body.id, center: $0.pt, radius: $0.r) }
    }

    // MARK: Chrome

    private var bodiesLabel: String { "\(ctx.droids.count) \(ctx.droids.count == 1 ? "BODY" : "BODIES")" }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Orbits").dsLabel(p.text2, in: p)
            Spacer(minLength: 4)
            Text(ctx.sizeClass == .compact || isColumn ? bodiesLabel : "RADIUS = AGE · " + bodiesLabel)
                .font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3).monospacedDigit().lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.top, showsChrome ? 12 : 8)
        .frame(width: ctx.size.width, alignment: .leading)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([ModeStatus.waiting, .working, .idle, .error, .done], id: \.self) { s in
                HStack(spacing: 5) {
                    Canvas { g, size in OrbitsGlyph.draw(g, s, at: CGPoint(x: size.width / 2, y: size.height / 2), r: 3, palette: p) }
                        .frame(width: 12, height: 12)
                    Text(s.label).font(p.mono(9)).tracking(0.7).textCase(.uppercase).foregroundStyle(p.text3)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if ctx.sizeClass == .large {
                Text("SIZE = TOKENS").font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3).lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: ctx.size.width, height: 28, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(p.line).frame(height: DS.Stroke.line) }
        .offset(y: ctx.size.height - 28)
    }

    /// Column: the orrery on top, the droids listed below it youngest first, as the orbits read outward.
    private func columnList(byId: [String: ModeDroid], below y: CGFloat) -> some View {
        let sorted = ctx.droids.sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        let fit = max(0, Int((ctx.size.height - y - 8) / 24))
        let rows = sorted.count > fit ? max(0, fit - 1) : fit
        return VStack(spacing: 0) {
            Rectangle().fill(p.line).frame(height: DS.Stroke.line)
            ForEach(sorted.prefix(rows)) { d in
                HStack(spacing: 8) {
                    Canvas { g, size in OrbitsGlyph.draw(g, d.status, at: CGPoint(x: size.width / 2, y: size.height / 2), r: 3, palette: p) }
                        .frame(width: 12, height: 12)
                    Text(d.title).font(p.sans(11)).foregroundStyle(p.text2).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text(d.startedAt.map { OrbitsLayout.ageLabel(ctx.now.timeIntervalSince($0)) } ?? "—")
                        .font(p.mono(9)).foregroundStyle(p.text3).monospacedDigit()
                }
                .padding(.horizontal, 12)
                .frame(height: 24)
                .background(d.id == hovered ? p.hover : Color.clear)
                .contentShape(Rectangle())
                .onHover { inside in if inside { hovered = d.id } else if hovered == d.id { hovered = nil } }
                .onTapGesture { ctx.open(d.id) }
                .help("\(d.title) · \(d.status.label)")
            }
            if sorted.count > rows && rows > 0 {
                Text("+\(sorted.count - rows) MORE").font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 4)
            }
        }
        .frame(width: ctx.size.width)
        .offset(y: y)
    }

    private func callout(_ d: ModeDroid) -> some View {
        let w: CGFloat = min(210, ctx.size.width - 16)
        let x = min(max(hoverPoint.x + 12, 8), ctx.size.width - w - 8)
        let y = hoverPoint.y + 56 > ctx.size.height ? max(hoverPoint.y - 52, 0) : hoverPoint.y + 12
        let age = d.startedAt.map { OrbitsLayout.ageLabel(ctx.now.timeIntervalSince($0)) } ?? "—"
        let tokens = d.tokens.map { OrbitsLayout.tokenLabel($0) } ?? "—"
        return VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(p.sans(11)).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
            Text("\(d.status.label) · AGE \(age) · \(tokens) TOK")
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
enum OrbitsGlyph {
    static func draw(_ g: GraphicsContext, _ s: ModeStatus, at p: CGPoint, r: CGFloat, palette: DS.Palette) {
        let c = palette.status(s)
        let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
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

    static func workingArc(_ g: GraphicsContext, at p: CGPoint, r: CGFloat, phase: Double, palette: DS.Palette) {
        var arc = Path()
        let a = Angle.radians(phase * 2 * .pi)
        arc.addArc(center: p, radius: r + 2.5, startAngle: a, endAngle: a + .degrees(100), clockwise: false)
        g.stroke(arc, with: .color(palette.status(.working)), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .butt))
    }
}

#Preview("Orbits · strip") { OrbitsView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Orbits · column") { OrbitsView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Orbits · compact") { OrbitsView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Orbits · regular") { OrbitsView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Orbits · large") { OrbitsView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Orbits · 60") { OrbitsView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Orbits · empty") { OrbitsView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
