import DroidHUDCore
import SwiftUI

enum AquariumMode {
    static let descriptor = ModeDescriptor(
        id: "aquarium", name: "Aquarium", blurb: "A line-art fish tank: busy droids swim, the ones that need you wait at the glass.",
        symbol: "fish", category: .ambient, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(AquariumView(ctx: $0)) })
}

/// Holds the simulation outside SwiftUI state, so stepping it each frame doesn't invalidate the view.
private final class AquariumBox {
    var sim = AquariumSim(size: .zero)
    var last: Date?
    var signature: [String] = []
}

struct AquariumView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var box = AquariumBox()
    @State private var hovered: String?

    private var byId: [String: ModeDroid] { Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    private var inputs: [AquariumFishInput] {
        ctx.droids.map {
            AquariumFishInput(id: $0.id, status: AquariumStatus(rawValue: $0.status.rawValue) ?? .idle,
                              startedAt: $0.startedAt, lastActivity: $0.lastActivity,
                              progress: $0.progress, tokens: $0.tokens)
        }
    }

    var body: some View {
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    caption.frame(width: 150, alignment: .leading)
                    tank
                }
                .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(1))
            default:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    tank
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
    private var waiting: Int { ctx.droids.filter { $0.status == .waiting }.count }
    private var working: Int { ctx.droids.filter { $0.status == .working }.count }

    private var header: some View {
        HStack(spacing: DS.space(2)) {
            Text("Aquarium").dsLabel(pal.text2, in: pal)
            Spacer(minLength: 0)
            if let d = hoveredDroid {
                Text(d.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Text(d.status.label).dsLabel(ink(d.status), size: 9, in: pal).lineLimit(1).fixedSize()
            } else {
                Text("\(ctx.droids.count) fish").dsLabel(pal.faint, size: 9, in: pal).monospacedDigit()
            }
        }
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let d = hoveredDroid {
                Text(d.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text).lineLimit(1)
                Text(d.status.label).dsLabel(ink(d.status), size: 9, in: pal).lineLimit(1)
            } else {
                HStack(spacing: DS.space(2)) {
                    Text("Aquarium").dsLabel(pal.text2, in: pal)
                    Text("\(ctx.droids.count)").dsLabel(pal.faint, size: 9, in: pal).monospacedDigit()
                }
                Text(waiting > 0 ? "\(waiting) at the glass" : "\(working) swimming")
                    .dsLabel(waiting > 0 ? pal.accent : pal.faint, size: 9, in: pal).monospacedDigit().lineLimit(1)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: DS.space(2)) {
            if let d = hoveredDroid {
                Text(d.status.label).dsLabel(ink(d.status), size: 9, in: pal)
                if let w = d.workstream { Text(w).dsLabel(pal.faint, size: 9, in: pal) }
            } else {
                Text("\(working) swimming").dsLabel(pal.faint, size: 9, in: pal)
                if waiting > 0 { Text("\(waiting) at the glass").dsLabel(pal.accent, size: 9, in: pal) }
            }
            Spacer(minLength: 0)
            if ctx.sizeClass == .large {
                Text("Top = done · floor = error · front = needs you").dsLabel(pal.faint, size: 9, in: pal)
            }
        }
        .monospacedDigit().lineLimit(1)
    }

    // MARK: Tank

    private var tank: some View {
        GeometryReader { geo in
            let size = geo.size
            let inputs = self.inputs
            let still = ctx.reduceMotion || ctx.droids.isEmpty
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { tl in
                Canvas { gc, _ in
                    let fish = advance(inputs, size: size, now: tl.date, still: still)
                    draw(gc, fish: fish, tank: AquariumTank(size: size))
                }
            }
            .overlay {
                if ctx.droids.isEmpty { Text("Empty tank").dsLabel(pal.faint, size: 9, in: pal) }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = box.sim.hit(p)
                case .ended: hovered = nil
                }
            }
            .onTapGesture(coordinateSpace: .local) { p in
                if let id = box.sim.hit(p) { ctx.open(id) } else if !ctx.reduceMotion { box.sim.poke(at: p) }
            }
            .help(hoveredDroid.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    private func advance(_ inputs: [AquariumFishInput], size: CGSize, now: Date, still: Bool) -> [AquariumFish] {
        if still {
            let fish = AquariumSim.restingLayout(inputs, size: size, now: ctx.now)
            box.sim.resize(size)
            box.sim.sync(inputs, now: ctx.now)
            return fish.sorted { ($0.z, $0.id) < ($1.z, $1.id) }
        }
        box.sim.resize(size)
        let sig = inputs.map { "\($0.id):\($0.status.rawValue)" }
        if sig != box.signature || box.sim.fish.isEmpty {
            box.sim.sync(inputs, now: ctx.now)
            box.signature = sig
        }
        let dt = box.last.map { now.timeIntervalSince($0) } ?? 0
        box.last = now
        box.sim.step(dt: dt)
        return box.sim.paintOrder
    }

    private func draw(_ gc: GraphicsContext, fish: [AquariumFish], tank t: AquariumTank) {
        // Glass, water line and sand: flat hairlines.
        let glass = CGRect(x: t.left, y: t.surfaceY - min(6, t.inset * 2), width: t.right - t.left,
                           height: t.size.height - t.surfaceY + min(6, t.inset * 2) - 0.5)
        gc.fill(Path(CGRect(x: glass.minX, y: t.surfaceY, width: glass.width, height: t.sandY - t.surfaceY)),
                with: .color(pal.sunken))
        var water = Path()
        water.move(to: CGPoint(x: t.left, y: t.surfaceY)); water.addLine(to: CGPoint(x: t.right, y: t.surfaceY))
        gc.stroke(water, with: .color(pal.lineStrong), lineWidth: 1)
        var sand = Path()
        sand.move(to: CGPoint(x: t.left, y: t.sandY)); sand.addLine(to: CGPoint(x: t.right, y: t.sandY))
        gc.stroke(sand, with: .color(pal.line), lineWidth: 1)
        var grains = Path()
        let gw = t.right - t.left
        for i in 0..<Int(gw / 9) {
            let x = t.left + CGFloat(i) * 9 + CGFloat(AquariumSim.seed("g\(i)")) * 6
            let y = t.sandY + 3 + CGFloat(AquariumSim.seed("h\(i)")) * max(1, t.size.height - t.sandY - 6)
            grains.addRect(CGRect(x: x, y: y, width: 1, height: 1))
        }
        gc.fill(grains, with: .color(pal.faint.opacity(0.6)))
        gc.stroke(Path(roundedRect: glass, cornerRadius: DS.Radius.sm), with: .color(pal.line), lineWidth: 1)

        // A few static weeds and a rock, so the tank has a floor.
        var weeds = Path()
        let weedCount = max(2, Int(gw / 120))
        for i in 0..<weedCount {
            let x = t.left + gw * (CGFloat(i) + 0.3 + 0.4 * CGFloat(AquariumSim.seed("w\(i)"))) / CGFloat(weedCount)
            let h = t.waterHeight * (0.2 + 0.25 * CGFloat(AquariumSim.seed("v\(i)")))
            for k in 0..<2 {
                let dx: CGFloat = k == 0 ? -3 : 3
                weeds.move(to: CGPoint(x: x + dx * 0.3, y: t.sandY))
                weeds.addCurve(to: CGPoint(x: x + dx * 2, y: t.sandY - h * (k == 0 ? 1 : 0.75)),
                               control1: CGPoint(x: x + dx * 3, y: t.sandY - h * 0.35),
                               control2: CGPoint(x: x - dx * 2, y: t.sandY - h * 0.65))
            }
        }
        gc.stroke(weeds, with: .color(pal.line), lineWidth: 1)

        for f in fish { drawFish(gc, f) }
    }

    private func drawFish(_ gc: GraphicsContext, _ f: AquariumFish) {
        let isHover = hovered == f.id
        let status = ModeStatus(rawValue: f.status.rawValue) ?? .idle
        let ink: Color = isHover ? pal.text : ink(status)
        let len = f.drawLength
        let h = len * 0.38
        let face = f.facing >= 0 ? 1.0 : -1.0
        // Squash the body through a turn so the fish flips instead of popping.
        let sx = CGFloat(max(0.15, abs(f.facing)) * face)
        var gcf = gc
        gcf.translateBy(x: f.x, y: f.y)
        gcf.rotate(by: .radians(Double(f.tilt) * face))
        gcf.scaleBy(x: sx, y: 1)

        var body = Path()
        let nose = CGPoint(x: len * 0.5, y: 0), tail = CGPoint(x: -len * 0.28, y: 0)
        body.move(to: tail)
        body.addQuadCurve(to: nose, control: CGPoint(x: len * 0.1, y: -h))
        body.addQuadCurve(to: tail, control: CGPoint(x: len * 0.1, y: h))
        var fin = Path()
        fin.move(to: tail)
        fin.addLine(to: CGPoint(x: -len * 0.5, y: -h * 0.55))
        fin.addLine(to: CGPoint(x: -len * 0.5, y: h * 0.55))
        fin.closeSubpath()
        if status == .waiting { gcf.fill(body, with: .color(pal.accent.opacity(0.14))) }
        else { gcf.fill(body, with: .color(pal.sunken)) }
        let lw: CGFloat = isHover ? 1.5 : 1
        gcf.stroke(body, with: .color(ink), lineWidth: lw)
        gcf.stroke(fin, with: .color(ink), lineWidth: lw)
        // Gill line and eye.
        var gill = Path()
        gill.move(to: CGPoint(x: len * 0.24, y: -h * 0.42))
        gill.addQuadCurve(to: CGPoint(x: len * 0.24, y: h * 0.42), control: CGPoint(x: len * 0.18, y: 0))
        gcf.stroke(gill, with: .color(ink.opacity(0.6)), lineWidth: 0.5)
        let e = max(1.5, len * 0.05)
        let eye = CGRect(x: len * 0.34 - e / 2, y: -h * 0.22 - e / 2, width: e, height: e)
        if status == .done || status == .error {
            // Done and error fish rest with an open eye, so the glyph reads without colour.
            gcf.stroke(Path(ellipseIn: eye), with: .color(ink), lineWidth: 0.75)
        } else {
            gcf.fill(Path(ellipseIn: eye), with: .color(ink))
        }

        // Needs you: a steady 1pt ring around the fish at the glass.
        if status == .waiting {
            let r = len * 0.62
            gc.stroke(Path(ellipseIn: CGRect(x: f.x - r, y: f.y - r * 0.62, width: 2 * r, height: r * 1.24)),
                      with: .color(pal.accent), lineWidth: 1)
        }
        if status == .working, let p = f.progress, len >= 18 {
            // Progress as a 2pt bar under the fish.
            let w = len * 0.7
            let y = f.y + h + 3
            gc.fill(Path(CGRect(x: f.x - w / 2, y: y, width: w, height: 1)), with: .color(pal.line))
            gc.fill(Path(CGRect(x: f.x - w / 2, y: y - 0.5, width: w * CGFloat(p), height: 2)),
                    with: .color(pal.status(.working)))
        }
    }

    func ink(_ s: ModeStatus) -> Color {
        switch s {
        case .working: return pal.text2
        case .idle, .done: return pal.faint
        default: return pal.status(s)
        }
    }
}

#Preview("Aquarium · strip") { AquariumView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Aquarium · column") { AquariumView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Aquarium · compact") { AquariumView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Aquarium · regular") { AquariumView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Aquarium · large") { AquariumView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
