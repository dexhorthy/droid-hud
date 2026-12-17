import DroidHUDCore
import SwiftUI

enum SkylineMode {
    static let descriptor = ModeDescriptor(
        id: "skyline", name: "Skyline", blurb: "A city at night: each droid is a tower, as tall as the work it has done.",
        symbol: "building.2", category: .ambient, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SkylineView(ctx: $0)) })
}

struct SkylineView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    private var metrics: SkylineMetrics {
        switch ctx.sizeClass {
        case .strip: return .strip
        case .column, .compact: return .small
        case .regular: return .medium
        case .large: return .large
        }
    }

    private var inputs: [SkylineInput] {
        ctx.droids.map {
            SkylineInput(id: $0.id, status: SkylineStatus(rawValue: $0.status.rawValue) ?? .idle, tokens: $0.tokens,
                         startedAt: $0.startedAt, lastActivity: $0.lastActivity, progress: $0.progress)
        }
    }

    private var byId: [String: ModeDroid] { Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    caption.frame(width: 150, alignment: .leading)
                    city
                }
                .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(1))
            default:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    city
                    if ctx.sizeClass != .compact { footer }
                }
                .padding(ctx.sizeClass == .large || ctx.sizeClass == .regular ? DS.space(4) : DS.space(3))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pal.bg)
    }

    // MARK: Chrome

    private var hoveredDroid: ModeDroid? { hovered.flatMap { byId[$0] } }

    private var header: some View {
        HStack(spacing: DS.space(2)) {
            Text("Skyline").dsLabel(pal.text2, in: pal)
            Spacer(minLength: 0)
            if let d = hoveredDroid {
                Text(d.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Text(d.status.label).dsLabel(ink(d.status), size: 9, in: pal).lineLimit(1).fixedSize()
            } else {
                Text(ctx.droids.count == 1 ? "1 tower" : "\(ctx.droids.count) towers").dsLabel(pal.faint, size: 9, in: pal).monospacedDigit()
            }
        }
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let d = hoveredDroid {
                Text(d.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text).lineLimit(1)
                detail(d)
            } else {
                HStack(spacing: DS.space(2)) {
                    Text("Skyline").dsLabel(pal.text2, in: pal)
                    Text("\(ctx.droids.count)").dsLabel(pal.faint, size: 9, in: pal).monospacedDigit()
                }
                let waiting = ctx.droids.filter { $0.status == .waiting }.count
                let working = ctx.droids.filter { $0.status == .working }.count
                Text(waiting > 0 ? "\(waiting) need you" : "\(working) building")
                    .dsLabel(waiting > 0 ? pal.accent : pal.faint, size: 9, in: pal).monospacedDigit().lineLimit(1)
            }
        }
    }

    private func detail(_ d: ModeDroid) -> some View {
        let work = SkylineLayout.work(inputs.first { $0.id == d.id }!, now: ctx.now)
        return HStack(spacing: DS.space(2)) {
            Text(d.status.label).dsLabel(ink(d.status), size: 9, in: pal)
            Text(SkylineLayout.tokens(work) + " tok").dsLabel(pal.faint, size: 9, in: pal)
            Text(SkylineLayout.age(from: d.startedAt, now: ctx.now)).dsLabel(pal.faint, size: 9, in: pal)
        }
        .monospacedDigit().lineLimit(1)
    }

    private var counts: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let working = ctx.droids.filter { $0.status == .working }.count
        return HStack(spacing: DS.space(2)) {
            Text(ctx.droids.count == 1 ? "1 tower" : "\(ctx.droids.count) towers").dsLabel(pal.faint, size: 9, in: pal)
            if ctx.sizeClass != .column { Text("\(working) building").dsLabel(pal.faint, size: 9, in: pal) }
            if waiting > 0 { Text("\(waiting) need you").dsLabel(pal.accent, size: 9, in: pal) }
        }
        .monospacedDigit().lineLimit(1)
    }

    private var footer: some View {
        HStack(spacing: DS.space(3)) {
            if let d = hoveredDroid { detail(d) } else { counts }
            Spacer(minLength: 0)
            if ctx.sizeClass == .large {
                Text("Height = tokens · moon = done").dsLabel(pal.faint, size: 9, in: pal).lineLimit(1)
            }
        }
    }

    // MARK: City

    private var city: some View {
        GeometryReader { geo in
            let m = metrics
            let full = CGRect(origin: .zero, size: geo.size)
            // Leave a band of sky above the tallest towers for the moon on larger views.
            let sky: CGFloat = ctx.sizeClass == .strip ? 0 : min(36, geo.size.height * 0.12)
            // A few droids shouldn't become a few slabs: cap each lot's width and centre the street.
            let maxLot: CGFloat = ctx.sizeClass == .strip ? 36 : (ctx.sizeClass == .large ? 72 : 56)
            let width = min(geo.size.width, maxLot * CGFloat(max(ctx.droids.count, 1)))
            let rect = CGRect(x: (geo.size.width - width) / 2, y: sky, width: width, height: geo.size.height - sky)
            let scene = SkylineLayout.scene(inputs, in: rect, now: ctx.now, metrics: m,
                                            rows: ctx.sizeClass == .strip ? 1 : nil)
            Canvas { gc, _ in draw(gc, scene: scene, full: full) }
                .overlay {
                    if ctx.droids.isEmpty { Text("Lights out").dsLabel(pal.faint, size: 9, in: pal) }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hovered = SkylineLayout.hit(p, in: scene)
                    case .ended: hovered = nil
                    }
                }
                .onTapGesture(coordinateSpace: .local) { p in
                    if let id = SkylineLayout.hit(p, in: scene) { ctx.open(id) }
                }
                .help(hoveredDroid.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    private func draw(_ gc: GraphicsContext, scene: SkylineScene, full: CGRect) {
        let m = scene.metrics
        // Stars: 1pt dots in the faint ink, like the design language's dot grid.
        var stars = Path()
        let starField = ctx.sizeClass == .strip ? full : CGRect(x: 0, y: 0, width: full.width, height: full.height * 0.6)
        for s in SkylineLayout.stars(in: starField, density: ctx.sizeClass == .strip ? 0.0016 : 0.0009) {
            stars.addRect(CGRect(x: s.x.rounded(), y: s.y.rounded(), width: 1, height: 1))
        }
        gc.fill(stars, with: .color(pal.faint.opacity(0.5)))

        // Moon: lit share = droids done.
        if ctx.sizeClass != .strip && !ctx.droids.isEmpty {
            let r: CGFloat = ctx.sizeClass == .large ? 12 : 9
            let c = CGPoint(x: full.maxX - r - 4, y: r + 4)
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            var lit = gc
            lit.clip(to: disc)
            let f = SkylineLayout.moonFill(inputs)
            lit.fill(Path(CGRect(x: c.x + r - 2 * r * f, y: c.y - r, width: 2 * r * f, height: 2 * r)),
                     with: .color(pal.text2.opacity(0.35)))
            gc.stroke(disc, with: .color(pal.faint), lineWidth: 1)
        }

        for row in scene.rows {
            var ground = Path()
            ground.move(to: CGPoint(x: row.minX, y: row.ground - 0.5))
            ground.addLine(to: CGPoint(x: row.maxX, y: row.ground - 0.5))
            gc.stroke(ground, with: .color(pal.line), lineWidth: 1)
        }

        let labels = ctx.sizeClass == .large || ctx.sizeClass == .regular
        for b in scene.buildings {
            let isHover = hovered == b.id
            let outline: Color = b.status == .waiting ? pal.accent : b.status == .error ? pal.status(.error)
                : isHover ? pal.text : pal.lineStrong
            let width: CGFloat = isHover ? 1.5 : 1
            let built = b.floors == 0 ? b.body
                : bodySlice(b, floors: b.builtFloors, metrics: m)
            // Finished floors are solid; unbuilt floors are a dashed scaffold outline.
            gc.fill(Path(built), with: .color(pal.surface))
            gc.stroke(Path(built.insetBy(dx: 0.5, dy: 0.5)), with: .color(outline), lineWidth: width)
            if built.minY > b.body.minY + 0.5 {
                let scaffold = CGRect(x: b.body.minX, y: b.body.minY, width: b.body.width, height: built.minY - b.body.minY)
                gc.stroke(Path(scaffold.insetBy(dx: 0.5, dy: 0.5)), with: .color(pal.faint),
                          style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
            }
            drawRoof(gc, b, top: b.body.minY, color: b.builtFloors < b.floors ? pal.faint : outline)
            if b.hasCrane { drawCrane(gc, b, top: built.minY) }

            // Windows.
            var lit = Path(), alert = Path()
            for f in 0..<min(b.builtFloors, b.floors) {
                for bay in 0..<b.bays {
                    let r = SkylineLayout.windowRect(b, floor: f, bay: bay, metrics: m)
                    switch SkylineLayout.window(b, floor: f, bay: bay, phase: 0, animated: false) {
                    case .lit: lit.addRect(r)
                    case .alert: alert.addRect(r)
                    default: break
                    }
                }
            }
            let litColor: Color = b.status == .waiting ? pal.accent.opacity(0.8)
                : b.status == .done || b.status == .idle ? pal.faint : pal.text2
            gc.fill(lit, with: .color(litColor))
            gc.fill(alert, with: .color(pal.status(.error)))

            // Needs you: a steady beacon on the roof, ringed.
            if b.hasBeacon {
                let top = roofTip(b)
                let dot = CGRect(x: top.x - 2, y: top.y - 6, width: 4, height: 4)
                gc.fill(Path(ellipseIn: dot), with: .color(pal.accent))
                gc.stroke(Path(ellipseIn: dot.insetBy(dx: -2.5, dy: -2.5)), with: .color(pal.accent), lineWidth: 1)
            }

            if labels, b.lot.width >= 30, let d = byId[b.id] {
                let chars = max(2, Int(b.lot.width / 6))
                let t = Text(Self.short(d.title, chars)).font(pal.mono(8))
                    .foregroundStyle(isHover ? pal.text : pal.faint)
                gc.draw(t, at: CGPoint(x: b.lot.midX, y: b.lot.maxY + 6))
            }
        }
    }

    /// The bottom `floors` floors of a tower's body.
    private func bodySlice(_ b: SkylineBuilding, floors: Int, metrics m: SkylineMetrics) -> CGRect {
        guard floors < b.floors else { return b.body }
        let h = min(b.body.height, m.window * 2 + CGFloat(floors) * m.pitch)
        return CGRect(x: b.body.minX, y: b.body.maxY - h, width: b.body.width, height: h)
    }

    private func roofTip(_ b: SkylineBuilding) -> CGPoint {
        let top = b.body.minY
        switch b.roof {
        case .flat: return CGPoint(x: b.body.midX, y: top)
        case .setback: return CGPoint(x: b.body.midX, y: top - min(8, b.body.height * 0.08))
        case .spire: return CGPoint(x: b.body.midX, y: top - min(14, b.body.width * 0.6))
        case .mast: return CGPoint(x: b.body.midX, y: top - min(12, b.body.height * 0.12))
        }
    }

    private func drawRoof(_ gc: GraphicsContext, _ b: SkylineBuilding, top: CGFloat, color: Color) {
        var p = Path()
        let tip = roofTip(b)
        switch b.roof {
        case .flat: return
        case .setback:
            let w = b.body.width * 0.6
            let r = CGRect(x: b.body.midX - w / 2, y: tip.y, width: w, height: top - tip.y)
            gc.fill(Path(r), with: .color(pal.surface))
            p.addRect(r.insetBy(dx: 0.5, dy: 0.5))
        case .spire:
            p.move(to: CGPoint(x: b.body.minX + b.body.width * 0.25, y: top))
            p.addLine(to: tip)
            p.addLine(to: CGPoint(x: b.body.maxX - b.body.width * 0.25, y: top))
        case .mast:
            p.move(to: CGPoint(x: tip.x, y: top))
            p.addLine(to: tip)
        }
        gc.stroke(p, with: .color(color), lineWidth: 1)
    }

    private func drawCrane(_ gc: GraphicsContext, _ b: SkylineBuilding, top: CGFloat) {
        let h = min(16, max(8, b.body.width * 0.8))
        let x = b.body.minX + b.body.width * 0.3
        var p = Path()
        p.move(to: CGPoint(x: x, y: top))
        p.addLine(to: CGPoint(x: x, y: top - h))
        let jib = min(b.lot.width * 0.6, 22)
        p.move(to: CGPoint(x: x - jib * 0.3, y: top - h))
        p.addLine(to: CGPoint(x: x + jib, y: top - h))
        p.move(to: CGPoint(x: x + jib * 0.8, y: top - h))
        p.addLine(to: CGPoint(x: x + jib * 0.8, y: top - h + 5))
        gc.stroke(p, with: .color(pal.status(.working)), lineWidth: 1)
    }

    static func short(_ s: String, _ n: Int) -> String { s.count > n ? String(s.prefix(n - 1)) + "…" : s }

    func ink(_ s: ModeStatus) -> Color {
        switch s {
        case .working: return pal.text2
        case .idle, .done: return pal.faint
        default: return pal.status(s)
        }
    }
}

#Preview("Skyline · strip") { SkylineView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Skyline · column") { SkylineView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Skyline · compact") { SkylineView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Skyline · regular") { SkylineView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Skyline · large") { SkylineView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
