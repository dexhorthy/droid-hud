import DroidHUDCore
import SwiftUI

enum TowerMode {
    static let descriptor = ModeDescriptor(
        id: "tower", name: "Tower", blurb: "A building cross-section: a floor per workstream, the lift goes where you're needed.",
        symbol: "building", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(TowerView(ctx: $0)) })
}

struct TowerView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?
    @State private var lift: TowerElevator?
    @State private var moving = false

    private var axis: TowerAxis { ctx.sizeClass == .strip ? .horizontal : .vertical }
    private var byId: [String: ModeDroid] { Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    private var occupants: [TowerOccupant] {
        ctx.droids.map {
            TowerOccupant(id: $0.id, status: TowerStatus(rawValue: $0.status.rawValue) ?? .idle,
                          workstream: $0.workstream, lastActivity: $0.lastActivity, progress: $0.progress)
        }
    }

    /// Size of one standing spot.
    private var pitch: CGSize {
        switch ctx.sizeClass {
        case .strip: return CGSize(width: 9, height: 15)
        case .compact, .column: return CGSize(width: 11, height: 18)
        case .regular: return CGSize(width: 13, height: 22)
        case .large: return CGSize(width: 15, height: 26)
        }
    }

    private var labelled: Bool { ctx.sizeClass == .regular || ctx.sizeClass == .large }

    var body: some View {
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    caption.frame(width: 150, alignment: .leading)
                    building
                }
                .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(1))
            default:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    building
                    if ctx.sizeClass != .compact { footer }
                }
                .padding(labelled ? DS.space(4) : DS.space(3))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pal.bg)
    }

    // MARK: Chrome

    private var hoveredDroid: ModeDroid? { hovered.flatMap { byId[$0] } }
    private var waiting: Int { ctx.droids.filter { $0.status == .waiting }.count }

    private var header: some View {
        HStack(spacing: DS.space(2)) {
            Text("Tower").dsLabel(pal.text2, in: pal)
            Spacer(minLength: 0)
            if let d = hoveredDroid {
                Text(d.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Text(d.status.label).dsLabel(ink(d.status), size: 9, in: pal).lineLimit(1).fixedSize()
            } else {
                Text("\(ctx.droids.count) aboard").dsLabel(pal.faint, size: 9, in: pal).monospacedDigit()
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
                    Text("Tower").dsLabel(pal.text2, in: pal)
                    Text("\(ctx.droids.count)").dsLabel(pal.faint, size: 9, in: pal).monospacedDigit()
                }
                Text(waiting > 0 ? "Lift called · \(waiting) need you" : "Lift idle")
                    .dsLabel(waiting > 0 ? pal.accent : pal.faint, size: 9, in: pal).monospacedDigit().lineLimit(1)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: DS.space(2)) {
            if let d = hoveredDroid {
                Text(d.workstream ?? "Lobby").dsLabel(pal.faint, size: 9, in: pal)
                Text(TowerLayout.age(since: d.lastActivity, now: ctx.now)).dsLabel(pal.faint, size: 9, in: pal)
            } else if let call = TowerLayout.call(floorsFor(maxFloors: 99), now: ctx.now), let d = byId[call.occupantID] {
                Text("Lift →").dsLabel(call.reason == .waiting ? pal.accent : pal.status(.error), size: 9, in: pal)
                Text(d.title).font(pal.sans(11)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
            } else {
                Text("Lift idle").dsLabel(pal.faint, size: 9, in: pal)
            }
        }
        .monospacedDigit().lineLimit(1)
    }

    private func floorsFor(maxFloors: Int) -> [TowerFloor] { TowerLayout.floors(occupants, maxFloors: maxFloors) }

    // MARK: Building

    private var building: some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size).insetBy(dx: 0.5, dy: 0.5)
            let minPitch: CGFloat = axis == .horizontal ? 70 : pitch.height + (labelled ? 16 : 6)
            let maxF = TowerLayout.maxFloors(extent: axis == .horizontal ? rect.width : rect.height, minPitch: minPitch)
            let floors = floorsFor(maxFloors: maxF)
            let shaft: CGFloat = axis == .horizontal ? 10 : (ctx.sizeClass == .compact || ctx.sizeClass == .column ? 18 : 26)
            let g = TowerLayout.geometry(floorCount: floors.count, in: rect, axis: axis, shaft: shaft, gap: 0)
            let call = TowerLayout.call(floors, now: ctx.now)
            let people = place(floors, g)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving || ctx.reduceMotion)) { tl in
                Canvas { gc, _ in draw(gc, floors: floors, g: g, call: call, people: people, now: tl.date) }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = hit(p, people)
                case .ended: hovered = nil
                }
            }
            .onTapGesture(coordinateSpace: .local) { p in
                if let id = hit(p, people) { ctx.open(id) }
            }
            .help(hoveredDroid.map { "\($0.title) · \($0.status.label)" } ?? "")
            .onAppear { lift = TowerElevator(at: Double(call?.floorIndex ?? 0), now: Date()) }
            .onChange(of: call?.floorIndex ?? 0) { _, target in sendLift(to: target) }
        }
    }

    private func sendLift(to floor: Int) {
        let now = Date()
        let current = lift ?? TowerElevator(at: 0, now: now)
        let next = current.retarget(to: Double(floor), at: now)
        lift = next
        guard !ctx.reduceMotion else { lift = TowerElevator(at: Double(floor), now: now); return }
        moving = true
        Task {
            try? await Task.sleep(for: .seconds(next.travelTime + TowerElevator.doorTime + 0.1))
            moving = false
        }
    }

    private struct Person { let id: String; let at: CGPoint; let floor: Int }

    private func peopleRect(_ r: CGRect) -> CGRect {
        switch axis {
        case .vertical:
            let left: CGFloat = labelled ? 6 : 22
            let top: CGFloat = labelled ? 14 : 2
            return CGRect(x: r.minX + left, y: r.minY + top, width: max(0, r.width - left - 4), height: max(0, r.height - top - 1))
        case .horizontal:
            return CGRect(x: r.minX + 18, y: r.minY + 1, width: max(0, r.width - 20), height: max(0, r.height - 2))
        }
    }

    private func place(_ floors: [TowerFloor], _ g: TowerGeometry) -> (people: [Person], overflow: [Int: (Int, CGPoint)]) {
        var out: [Person] = []
        var overflow: [Int: (Int, CGPoint)] = [:]
        for (i, f) in floors.enumerated() where i < g.floors.count {
            let slots = TowerLayout.slots(count: f.occupants.count, in: peopleRect(g.floors[i]), pitch: pitch)
            let shown = slots.overflow > 0 ? slots.points.count - 1 : slots.points.count
            for k in 0..<max(0, shown) { out.append(Person(id: f.occupants[k].id, at: slots.points[k], floor: i)) }
            if slots.overflow > 0, let last = slots.points.last { overflow[i] = (slots.overflow, last) }
        }
        return (out, overflow)
    }

    private func hit(_ p: CGPoint, _ placed: (people: [Person], overflow: [Int: (Int, CGPoint)])) -> String? {
        placed.people.first { abs($0.at.x - p.x) <= pitch.width / 2 && abs($0.at.y - p.y) <= pitch.height / 2 }?.id
    }

    private func draw(_ gc: GraphicsContext, floors: [TowerFloor], g: TowerGeometry, call: TowerCall?,
                      people placed: (people: [Person], overflow: [Int: (Int, CGPoint)]), now: Date) {
        // Shaft: a sunken well with a hairline guide rail.
        gc.fill(Path(g.shaft), with: .color(pal.sunken))
        gc.stroke(Path(g.shaft.insetBy(dx: 0.5, dy: 0.5)), with: .color(pal.line), lineWidth: 1)

        for (i, f) in floors.enumerated() where i < g.floors.count {
            let r = g.floors[i]
            let called = call?.floorIndex == i
            gc.fill(Path(r), with: .color(i == 0 ? pal.sunken : pal.surface))
            gc.stroke(Path(r.insetBy(dx: 0.5, dy: 0.5)), with: .color(pal.line), lineWidth: 1)
            // Floor code and name.
            let codeColor: Color = f.needsYou ? pal.accent : (called ? pal.text : pal.faint)
            switch axis {
            case .vertical:
                if labelled {
                    gc.draw(Text(f.code).font(pal.mono(9)).foregroundStyle(codeColor),
                            at: CGPoint(x: r.minX + 6, y: r.minY + 3), anchor: .topLeading)
                    let chars = max(4, Int((r.width - 70) / 5.6))
                    gc.draw(Text(Self.short(f.label.uppercased(), chars)).font(pal.mono(9)).tracking(0.8)
                        .foregroundStyle(pal.faint), at: CGPoint(x: r.minX + 24, y: r.minY + 3), anchor: .topLeading)
                    let n = f.occupants.count
                    gc.draw(Text("\(n)").font(pal.mono(9)).foregroundStyle(pal.faint),
                            at: CGPoint(x: r.maxX - 6, y: r.minY + 3), anchor: .topTrailing)
                } else {
                    gc.draw(Text(f.code).font(pal.mono(8)).foregroundStyle(codeColor),
                            at: CGPoint(x: r.minX + 4, y: r.midY), anchor: .leading)
                }
            case .horizontal:
                gc.draw(Text(f.code).font(pal.mono(8)).foregroundStyle(codeColor),
                        at: CGPoint(x: r.minX + 3, y: r.minY + 2), anchor: .topLeading)
            }
        }

        // The lift car, eased between floors; the cable runs from the roof.
        // Before the first appearance callback (and in snapshot renders) the car waits at its call floor.
        let lift = self.lift ?? TowerElevator(at: Double(call?.floorIndex ?? 0), now: now)
        do {
            let car = g.car(at: lift.position(at: ctx.reduceMotion ? .distantFuture : now)).insetBy(dx: 2, dy: 2)
            let tint: Color = call?.reason == .waiting ? pal.accent : call?.reason == .error ? pal.status(.error) : pal.text2
            var cable = Path()
            if axis == .vertical {
                cable.move(to: CGPoint(x: car.midX, y: g.shaft.minY)); cable.addLine(to: CGPoint(x: car.midX, y: car.minY))
            } else {
                cable.move(to: CGPoint(x: g.shaft.minX, y: car.midY)); cable.addLine(to: CGPoint(x: car.minX, y: car.midY))
            }
            gc.stroke(cable, with: .color(pal.line), lineWidth: 0.5)
            gc.fill(Path(car), with: .color(pal.bg))
            gc.stroke(Path(car), with: .color(tint), lineWidth: call == nil ? 1 : 1.5)
            // Doors: a centre split that opens once the car arrives.
            let open = CGFloat(ctx.reduceMotion ? 1 : lift.doorOpening(at: now)) * (call == nil ? 0 : 1)
            var doors = Path()
            if axis == .vertical {
                let gap = car.width * 0.3 * open
                doors.move(to: CGPoint(x: car.midX - gap, y: car.minY + 2)); doors.addLine(to: CGPoint(x: car.midX - gap, y: car.maxY - 2))
                doors.move(to: CGPoint(x: car.midX + gap, y: car.minY + 2)); doors.addLine(to: CGPoint(x: car.midX + gap, y: car.maxY - 2))
            } else {
                doors.move(to: CGPoint(x: car.midX, y: car.minY + 1)); doors.addLine(to: CGPoint(x: car.midX, y: car.maxY - 1))
            }
            gc.stroke(doors, with: .color(tint.opacity(0.7)), lineWidth: 0.5)
        }

        for p in placed.people {
            guard let d = byId[p.id] else { continue }
            drawPerson(gc, d, at: p.at)
        }
        for (_, o) in placed.overflow {
            gc.draw(Text("+\(o.0)").font(pal.mono(8)).foregroundStyle(pal.faint), at: o.1)
        }
        if floors.allSatisfy({ $0.occupants.isEmpty }) {
            let r = g.floors.first ?? .zero
            gc.draw(Text("EMPTY BUILDING").font(pal.mono(9)).tracking(1.2).foregroundStyle(pal.faint),
                    at: CGPoint(x: r.midX, y: r.midY))
        }
    }

    /// A 1pt stick figure: head, body, legs. Status reads from the head glyph as well as the colour.
    private func drawPerson(_ gc: GraphicsContext, _ d: ModeDroid, at c: CGPoint) {
        let s = pitch.height / 22
        let isHover = hovered == d.id
        let fade = TowerLayout.staleness(lastActivity: d.lastActivity, now: ctx.now)
        let ink: Color = isHover ? pal.text : ink(d.status).opacity(d.status == .working || d.status == .idle ? fade : 1)
        let headR = 2.6 * s
        let head = CGRect(x: c.x - headR, y: c.y - 8 * s - headR, width: 2 * headR, height: 2 * headR)
        var body = Path()
        body.move(to: CGPoint(x: c.x, y: c.y - 8 * s + headR)); body.addLine(to: CGPoint(x: c.x, y: c.y + 3 * s))
        body.move(to: CGPoint(x: c.x - 3 * s, y: c.y + 8 * s)); body.addLine(to: CGPoint(x: c.x, y: c.y + 3 * s))
        body.addLine(to: CGPoint(x: c.x + 3 * s, y: c.y + 8 * s))
        if d.status == .working {
            // Arms forward: at a desk.
            body.move(to: CGPoint(x: c.x, y: c.y - 2 * s)); body.addLine(to: CGPoint(x: c.x + 3.5 * s, y: c.y))
        } else if d.status == .waiting {
            // Hand up: needs you.
            body.move(to: CGPoint(x: c.x, y: c.y - 3 * s)); body.addLine(to: CGPoint(x: c.x + 3 * s, y: c.y - 9 * s))
        }
        let lw: CGFloat = isHover ? 1.5 : 1
        gc.stroke(body, with: .color(ink), style: StrokeStyle(lineWidth: lw, lineCap: .round))
        switch d.status {
        case .working, .waiting: gc.fill(Path(ellipseIn: head), with: .color(ink))
        case .error: gc.stroke(Path(head), with: .color(ink), lineWidth: lw)
        default: gc.stroke(Path(ellipseIn: head), with: .color(ink), lineWidth: lw)
        }
        if d.status == .waiting {
            gc.stroke(Path(ellipseIn: head.insetBy(dx: -2, dy: -2)), with: .color(pal.accent), lineWidth: 1)
        }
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

#Preview("Tower · strip") { TowerView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Tower · column") { TowerView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Tower · compact") { TowerView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Tower · regular") { TowerView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Tower · large") { TowerView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
