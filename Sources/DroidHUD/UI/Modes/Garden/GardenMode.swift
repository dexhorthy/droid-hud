import DroidHUDCore
import SwiftUI

enum GardenMode {
    static let descriptor = ModeDescriptor(
        id: "garden", name: "Garden", blurb: "A line-art zen garden: each droid is a plant that grows with its work.",
        symbol: "leaf", category: .ambient, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(GardenView(ctx: $0)) })
}

struct GardenView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var byId: [String: ModeDroid] { Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    private var plants: [GardenPlant] {
        let inputs = ctx.droids.map {
            GardenPlantInput(id: $0.id, status: GardenStatus(rawValue: $0.status.rawValue) ?? .idle,
                             startedAt: $0.startedAt, lastActivity: $0.lastActivity, progress: $0.progress)
        }
        return GardenLayout.ordered(inputs).map { GardenLayout.plant($0, now: ctx.now) }
    }

    var body: some View {
        let plants = self.plants
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    caption(plants).frame(width: 150, alignment: .leading)
                    bed(plants)
                }
                .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(1))
            default:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header(plants)
                    bed(plants)
                    if ctx.sizeClass != .compact { footer(plants) }
                }
                .padding(ctx.sizeClass == .large || ctx.sizeClass == .regular ? DS.space(4) : DS.space(3))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.bg)
    }

    // MARK: Chrome

    private var hoveredDroid: ModeDroid? { hovered.flatMap { byId[$0] } }

    private func header(_ plants: [GardenPlant]) -> some View {
        HStack(spacing: DS.space(2)) {
            Text("Garden").dsLabel(DS.textDim)
            Spacer(minLength: 0)
            if let d = hoveredDroid {
                Text(d.title).font(DS.sans(12, weight: .medium)).foregroundStyle(DS.text)
                    .lineLimit(1).truncationMode(.tail)
                Text(d.status.label).dsLabel(Self.ink(d.status), size: 9).lineLimit(1).fixedSize()
            } else {
                Text(plants.count == 1 ? "1 plant" : "\(plants.count) plants").dsLabel(DS.textFaint, size: 9).monospacedDigit()
            }
        }
    }

    private func caption(_ plants: [GardenPlant]) -> some View {
        let c = GardenLayout.census(plants)
        return VStack(alignment: .leading, spacing: 2) {
            if let d = hoveredDroid {
                Text(d.title).font(DS.sans(12, weight: .medium)).foregroundStyle(DS.text).lineLimit(1)
                Text(d.status.label).dsLabel(Self.ink(d.status), size: 9).lineLimit(1)
            } else {
                HStack(spacing: DS.space(2)) {
                    Text("Garden").dsLabel(DS.textDim)
                    Text("\(plants.count)").dsLabel(DS.textFaint, size: 9).monospacedDigit()
                }
                Text(c.needsYou > 0 ? "\(c.needsYou) need you" : "\(c.growing) growing")
                    .dsLabel(c.needsYou > 0 ? DS.accent : DS.textFaint, size: 9).monospacedDigit().lineLimit(1)
            }
        }
    }

    private func footer(_ plants: [GardenPlant]) -> some View {
        let c = GardenLayout.census(plants)
        return HStack(spacing: DS.space(2)) {
            if let d = hoveredDroid, let p = plants.first(where: { $0.id == d.id }) {
                Text(d.status.label).dsLabel(Self.ink(d.status), size: 9)
                Text("Planted \(GardenLayout.ageLabel(p.ageSeconds)) ago").dsLabel(DS.textFaint, size: 9)
                if p.idleSeconds > 60 { Text("Still \(GardenLayout.ageLabel(p.idleSeconds))").dsLabel(DS.textFaint, size: 9) }
            } else {
                Text("\(c.growing) growing").dsLabel(DS.textFaint, size: 9)
                if ctx.sizeClass != .column { Text("\(c.blooming) bloomed").dsLabel(DS.textFaint, size: 9) }
                if c.needsYou > 0 { Text("\(c.needsYou) need you").dsLabel(DS.accent, size: 9) }
                if c.dry > 0 && ctx.sizeClass != .column { Text("\(c.dry) dry").dsLabel(DS.status(.error), size: 9) }
            }
        }
        .monospacedDigit().lineLimit(1)
    }

    // MARK: Bed

    private func bed(_ plants: [GardenPlant]) -> some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            let strip = ctx.sizeClass == .strip
            let slots = GardenLayout.slots(count: plants.count, in: rect, plantAspect: strip ? 0.7 : 0.6,
                                           maxRows: strip ? 1 : .max)
            Canvas { gc, size in draw(gc, plants: plants, slots: slots, size: size) }
                .overlay {
                    if plants.isEmpty { Text("Raked sand, nothing planted").dsLabel(DS.textFaint, size: 9) }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hovered = GardenLayout.hit(p, slots: slots).map { plants[$0].id }
                    case .ended: hovered = nil
                    }
                }
                .onTapGesture(coordinateSpace: .local) { p in
                    if let i = GardenLayout.hit(p, slots: slots) { ctx.open(plants[i].id) }
                }
                .help(hoveredDroid.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    private func draw(_ gc: GraphicsContext, plants: [GardenPlant], slots: [CGRect], size: CGSize) {
        let labels = ctx.sizeClass == .regular || ctx.sizeClass == .large
        let labelH: CGFloat = labels ? 14 : 0
        // Raked sand: straight hairline furrows; around each plant they part into rings.
        let pitch: CGFloat = ctx.sizeClass == .strip ? 6 : 8
        var furrows = Path()
        var rings = Path()
        var rocks: [CGRect] = []
        for (i, slot) in slots.enumerated() where i < plants.count {
            let baseY = slot.maxY - labelH - max(3, slot.height * 0.08)
            let ringW = min(slot.width * 0.8, 40), ringH = min(slot.height * 0.08, ringW * 0.3)
            rocks.append(CGRect(x: slot.midX - ringW / 2, y: baseY - ringH / 2, width: ringW, height: ringH))
        }
        var y = pitch
        while y < size.height {
            var x: CGFloat = 0
            furrows.move(to: CGPoint(x: 0, y: y))
            // Break each furrow where it crosses a plant's rings, so the rings read as raked around it.
            for r in rocks.sorted(by: { $0.minX < $1.minX }) where r.insetBy(dx: -6, dy: -6).minY < y && r.insetBy(dx: -6, dy: -6).maxY > y {
                furrows.addLine(to: CGPoint(x: max(x, r.minX - 6), y: y))
                x = r.maxX + 6
                furrows.move(to: CGPoint(x: x, y: y))
            }
            furrows.addLine(to: CGPoint(x: size.width, y: y))
            y += pitch
        }
        for r in rocks {
            rings.addEllipse(in: r)
            rings.addEllipse(in: r.insetBy(dx: -5, dy: -3))
        }
        gc.stroke(furrows, with: .color(DS.line.opacity(0.6)), lineWidth: 0.5)
        gc.stroke(rings, with: .color(DS.line), lineWidth: 0.5)

        for (i, p) in plants.enumerated() where i < slots.count {
            let slot = slots[i]
            let base = CGPoint(x: slot.midX, y: rocks[i].midY)
            let headR = max(2, min(7, min(slot.width, slot.height) * 0.07))
            let maxH = max(8, base.y - slot.minY - headR * 1.5 - 3)
            let height = maxH * CGFloat(0.22 + 0.78 * p.growth)
            let stem = GardenLayout.stem(base: base, height: height, lean: p.lean, wilt: p.wilt, sway: 0,
                                         droopSide: GardenLayout.droopSide(p))
            let isHover = hovered == p.id
            let ink: Color = isHover ? DS.text : Self.plantInk(p.status)
            let lw: CGFloat = isHover ? 1.5 : 1

            if p.stage == .seed {
                gc.fill(Path(ellipseIn: CGRect(x: base.x - 2, y: base.y - 3, width: 4, height: 3)), with: .color(ink))
            } else {
                var s = Path()
                s.move(to: stem.base)
                s.addQuadCurve(to: stem.tip, control: stem.control)
                gc.stroke(s, with: .color(ink), style: StrokeStyle(lineWidth: lw, lineCap: .round))
                for (k, leaf) in GardenLayout.leaves(for: p).enumerated() {
                    let at = stem.point(at: leaf.t)
                    let heading = stem.heading(at: leaf.t) + leaf.side * leaf.angle
                    let len = height * CGFloat(leaf.length)
                    let tip = CGPoint(x: at.x + len * CGFloat(sin(heading)), y: at.y - len * CGFloat(cos(heading)))
                    let nx = -(tip.y - at.y) * 0.28, ny = (tip.x - at.x) * 0.28
                    let mid = CGPoint(x: (at.x + tip.x) / 2, y: (at.y + tip.y) / 2)
                    var l = Path()
                    l.move(to: at)
                    l.addQuadCurve(to: tip, control: CGPoint(x: mid.x + nx, y: mid.y + ny))
                    l.addQuadCurve(to: at, control: CGPoint(x: mid.x - nx, y: mid.y - ny))
                    // An erroring droid has one dry leaf, in the error colour.
                    let leafInk = p.dryLeaf && k == 0 ? DS.status(.error) : ink
                    gc.stroke(l, with: .color(leafInk), lineWidth: lw)
                }
            }
            drawHead(gc, p, at: stem.tip, ink: ink, size: min(slot.width, slot.height))

            if labels, let d = byId[p.id], slot.width >= 34 {
                let chars = max(3, Int(slot.width / 6))
                gc.draw(Text(GardenLayout.truncate(d.title, maxChars: chars)).font(DS.mono(8))
                    .foregroundStyle(isHover ? DS.text : DS.textFaint),
                        at: CGPoint(x: slot.midX, y: slot.maxY - labelH / 2))
            }
        }
    }

    private func drawHead(_ gc: GraphicsContext, _ p: GardenPlant, at tip: CGPoint, ink: Color, size: CGFloat) {
        let r = max(2, min(7, size * 0.07))
        if p.status == .waiting {
            // Needs you: an orange bud with a steady ring.
            let dot = CGRect(x: tip.x - r * 0.6, y: tip.y - r * 0.6, width: r * 1.2, height: r * 1.2)
            gc.fill(Path(ellipseIn: dot), with: .color(DS.accent))
            gc.stroke(Path(ellipseIn: dot.insetBy(dx: -r * 0.6, dy: -r * 0.6)), with: .color(DS.accent), lineWidth: 1)
            return
        }
        switch p.stage {
        case .seed, .sprout: return
        case .stem:
            gc.fill(Path(ellipseIn: CGRect(x: tip.x - 1.5, y: tip.y - 1.5, width: 3, height: 3)), with: .color(ink))
        case .bud:
            var bud = Path()
            bud.move(to: CGPoint(x: tip.x, y: tip.y + r * 0.3))
            bud.addQuadCurve(to: CGPoint(x: tip.x, y: tip.y - r * 1.4), control: CGPoint(x: tip.x - r, y: tip.y - r * 0.4))
            bud.addQuadCurve(to: CGPoint(x: tip.x, y: tip.y + r * 0.3), control: CGPoint(x: tip.x + r, y: tip.y - r * 0.4))
            gc.stroke(bud, with: .color(ink), lineWidth: 1)
        case .bloom:
            // Done: a five-petal outline in neutral grey, not green.
            var petals = Path()
            for k in 0..<5 {
                let a = Double(k) / 5 * 2 * .pi + Double(GardenLayout.unit(p.seed, 7))
                let c = CGPoint(x: tip.x + r * 0.8 * CGFloat(cos(a)), y: tip.y + r * 0.8 * CGFloat(sin(a)))
                petals.addEllipse(in: CGRect(x: c.x - r * 0.55, y: c.y - r * 0.55, width: r * 1.1, height: r * 1.1))
            }
            gc.stroke(petals, with: .color(ink), lineWidth: 1)
            gc.fill(Path(ellipseIn: CGRect(x: tip.x - 1.5, y: tip.y - 1.5, width: 3, height: 3)), with: .color(ink))
        }
    }

    static func plantInk(_ s: GardenStatus) -> Color {
        switch s {
        case .working: return DS.textDim
        case .waiting: return DS.textDim
        case .idle, .done: return DS.textFaint
        case .error: return DS.textFaint
        }
    }

    static func ink(_ s: ModeStatus) -> Color {
        switch s {
        case .working: return DS.textDim
        case .idle, .done: return DS.textFaint
        default: return DS.status(s)
        }
    }
}

#Preview("Garden · strip") { GardenView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Garden · column") { GardenView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Garden · compact") { GardenView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Garden · regular") { GardenView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Garden · large") { GardenView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
