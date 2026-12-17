import DroidHUDCore
import SwiftUI

enum StarMapMode {
    static let descriptor = ModeDescriptor(
        id: "star-map", name: "Star Map", blurb: "Workstreams are star systems; droids orbit them as planets.",
        symbol: "sparkles", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(StarMapView(ctx: $0)) })
}

/// Status marks that read without colour (design language: dot, ring, hollow, square, check).
enum StarMapGlyph {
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
            let h = Path(ellipseIn: CGRect(x: p.x - r + 0.5, y: p.y - r + 0.5, width: 2 * r - 1, height: 2 * r - 1))
            g.stroke(h, with: .color(palette.text3), lineWidth: DS.Stroke.line)
        case .error:
            let sq = CGRect(x: p.x - r + 0.5, y: p.y - r + 0.5, width: 2 * r - 1, height: 2 * r - 1)
            g.stroke(Path(sq), with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: p.x - r, y: p.y))
            check.addLine(to: CGPoint(x: p.x - r * 0.25, y: p.y + r * 0.75))
            check.addLine(to: CGPoint(x: p.x + r, y: p.y - r * 0.8))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round))
        }
    }

    /// The one allowed loop: a 1pt arc that turns once every 2.8s around a working droid.
    static func workingArc(_ g: GraphicsContext, at p: CGPoint, r: CGFloat, phase: Double, palette: DS.Palette) {
        var arc = Path()
        let a = Angle.radians(phase * 2 * .pi)
        arc.addArc(center: p, radius: r + 2.5, startAngle: a, endAngle: a + .degrees(100), clockwise: false)
        g.stroke(arc, with: .color(palette.status(.working)), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .butt))
    }
}

struct StarMapView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var p: DS.Palette { ctx.palette }
    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var showsChrome: Bool { ctx.sizeClass == .regular || ctx.sizeClass == .large }
    private var topInset: CGFloat { showsChrome ? 36 : (ctx.sizeClass == .compact ? 22 : 12) }

    var body: some View {
        let field = CGSize(width: ctx.size.width, height: max(ctx.size.height - topInset - (showsChrome ? 28 : 0), 1))
        let systems = StarMapLayout.layout(droids: ctx.droids, size: field, sizeClass: ctx.sizeClass,
                                           inset: isStrip ? 8 : 12)
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let pr = StarMapLayout.planetRadius(ctx.sizeClass)

        ZStack(alignment: .topLeading) {
            if !isStrip { DSDotGrid(color: p.faint) }
            ZStack(alignment: .topLeading) {
                Canvas { g, _ in drawStatic(g, systems, byId, pr) }
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                    Canvas { g, _ in
                        let phase = ctx.reduceMotion ? 0.125
                            : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: DS.Motion.workingArcPeriod)
                                / DS.Motion.workingArcPeriod
                        for sys in systems {
                            for pl in sys.planets where byId[pl.id]?.status == .working {
                                StarMapGlyph.workingArc(g, at: pl.position, r: pr, phase: phase, palette: p)
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
                hitTargets(systems, byId, pr)
                if let id = hovered, let d = byId[id],
                   let pl = systems.lazy.flatMap(\.planets).first(where: { $0.id == id }) {
                    callout(d, at: pl.position, field: field)
                }
            }
            .frame(width: field.width, height: field.height)
            .offset(y: topInset)

            if ctx.droids.isEmpty {
                Text("NO SYSTEMS IN RANGE").dsLabel(p.text3, in: p)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !isStrip { header }
            if showsChrome && !ctx.droids.isEmpty { legend }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Drawing

    private func drawStatic(_ g: GraphicsContext, _ systems: [StarMapLayout.System],
                            _ byId: [String: ModeDroid], _ pr: CGFloat) {
        for sys in systems {
            for rr in sys.rings {
                let ring = Path(ellipseIn: CGRect(x: sys.center.x - rr, y: sys.center.y - rr, width: 2 * rr, height: 2 * rr))
                g.stroke(ring, with: .color(p.line), lineWidth: DS.Stroke.hairline)
            }
            // The star: a crosshair with a 2pt core.
            let arm = max(3, min(6, sys.radius * 0.14))
            var cross = Path()
            cross.move(to: CGPoint(x: sys.center.x - arm, y: sys.center.y))
            cross.addLine(to: CGPoint(x: sys.center.x + arm, y: sys.center.y))
            cross.move(to: CGPoint(x: sys.center.x, y: sys.center.y - arm))
            cross.addLine(to: CGPoint(x: sys.center.x, y: sys.center.y + arm))
            g.stroke(cross, with: .color(p.text3), lineWidth: DS.Stroke.line)
            g.fill(Path(ellipseIn: CGRect(x: sys.center.x - 1.5, y: sys.center.y - 1.5, width: 3, height: 3)),
                   with: .color(p.text))

            for pl in sys.planets {
                guard let d = byId[pl.id] else { continue }
                StarMapGlyph.draw(g, d.status, at: pl.position, r: pr, palette: p)
                if pl.id == hovered {
                    let rr = pr + 5
                    g.stroke(Path(ellipseIn: CGRect(x: pl.position.x - rr, y: pl.position.y - rr, width: 2 * rr, height: 2 * rr)),
                             with: .color(p.text), lineWidth: DS.Stroke.emphasis)
                }
            }
            if sys.showLabel { drawLabel(g, sys) }
        }
    }

    private func drawLabel(_ g: GraphicsContext, _ sys: StarMapLayout.System) {
        let name = Text(sys.name.uppercased()).font(p.mono(9)).tracking(0.8).foregroundColor(p.text2)
        var count = Text(" · \(sys.droidCount)").font(p.mono(9)).foregroundColor(p.text3)
        if sys.overflow > 0 { count = count + Text(" +\(sys.overflow)").font(p.mono(9)).foregroundColor(p.text3) }
        if sys.waiting > 0 && ctx.sizeClass != .compact && ctx.sizeClass != .strip { count = count + Text(" · \(sys.waiting) WAITING").font(p.mono(9)).foregroundColor(p.accent) }
        let label = name + count
        switch sys.labelSide {
        case .below:
            let maxW = min(ctx.size.width - 16, sys.labelWidth)
            let r = g.resolve(label)
            let s = r.measure(in: CGSize(width: maxW, height: 12))
            let x = min(max(sys.center.x - s.width / 2, 8), ctx.size.width - 8 - s.width)
            let rect = CGRect(x: x, y: sys.center.y + (sys.rings.last ?? sys.radius) + 8, width: s.width, height: s.height)
            g.draw(r, in: rect)
        case .right:
            let x = sys.center.x + sys.radius + 8
            let r = g.resolve(label)
            let s = r.measure(in: CGSize(width: sys.labelWidth, height: 12))
            g.draw(r, in: CGRect(x: x, y: sys.center.y - s.height / 2, width: s.width, height: s.height))
        }
    }

    // MARK: Interaction

    private func hitTargets(_ systems: [StarMapLayout.System], _ byId: [String: ModeDroid], _ pr: CGFloat) -> some View {
        let planets = systems.flatMap(\.planets)
        let side = max(pr * 2 + 6, 12)
        return ForEach(planets, id: \.id) { pl in
            let d = byId[pl.id]
            Color.clear
                .frame(width: side, height: side)
                .contentShape(Circle())
                .help(d.map { "\($0.title) · \($0.status.label)" } ?? "")
                .onHover { inside in
                    if inside { hovered = pl.id } else if hovered == pl.id { hovered = nil }
                    if inside { ctx.focus(pl.id) }
                }
                .onTapGesture { ctx.open(pl.id) }
                .position(pl.position)
        }
    }

    private func callout(_ d: ModeDroid, at pt: CGPoint, field: CGSize) -> some View {
        let w: CGFloat = min(200, field.width - 16)
        let h: CGFloat = 40
        let x = min(max(pt.x + 12, 8), field.width - w - 8)
        let y = pt.y + 12 + h > field.height ? max(pt.y - 12 - h, 0) : pt.y + 12
        return VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(p.sans(11)).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
            Text("\(d.status.label) · \(d.workstream ?? StarMapLayout.unassigned)").dsLabel(d.status == .waiting ? p.accent : p.text3, size: 9, in: p)
                .lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(width: w, alignment: .leading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).strokeBorder(p.line, lineWidth: DS.Stroke.line))
        .offset(x: x, y: isStrip ? 0 : y)
        .allowsHitTesting(false)
    }

    // MARK: Chrome

    private var systemsCount: Int { Set(ctx.droids.map { $0.workstream ?? StarMapLayout.unassigned }).count }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Star map").dsLabel(p.text2, in: p)
            Spacer(minLength: 4)
            Text("\(systemsCount) SYS · \(ctx.droids.count) \(ctx.droids.count == 1 ? "DROID" : "DROIDS")")
                .font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3).monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.top, showsChrome ? 12 : 8)
        .frame(width: ctx.size.width, alignment: .leading)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([ModeStatus.waiting, .working, .idle, .error, .done], id: \.self) { s in
                HStack(spacing: 5) {
                    Canvas { g, size in StarMapGlyph.draw(g, s, at: CGPoint(x: size.width / 2, y: size.height / 2), r: 3, palette: p) }
                        .frame(width: 12, height: 12)
                    Text(s.label).font(p.mono(9)).tracking(0.7).textCase(.uppercase).foregroundStyle(p.text3)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(width: ctx.size.width, height: 28, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(p.line).frame(height: DS.Stroke.line) }
        .offset(y: ctx.size.height - 28)
    }
}

#Preview("Star Map · strip") { StarMapView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Star Map · column") { StarMapView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Star Map · compact") { StarMapView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Star Map · regular") { StarMapView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Star Map · large") { StarMapView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Star Map · 60") { StarMapView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Star Map · empty") { StarMapView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
