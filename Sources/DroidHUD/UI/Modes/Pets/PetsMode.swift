import DroidHUDCore
import SwiftUI

enum PetsMode {
    static let descriptor = ModeDescriptor(
        id: "pets", name: "Pets",
        blurb: "Line-drawn virtual pets: busy pets hop, a pet that needs you calls with a !, idle pets sleep.",
        symbol: "pawprint", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(PetsView(ctx: $0)) })
}

private typealias PT = PetsLayout

struct PetsView: View {
    let ctx: ModeContext

    var body: some View {
        let calling = ctx.droids.filter { $0.status == .waiting }.count
        ZStack(alignment: .topLeading) {
            DS.bg
            if ctx.droids.isEmpty {
                VStack(spacing: DS.space(2)) {
                    PetCreature(id: "empty-pen", status: .idle, hop: 0).frame(width: 40, height: 40).opacity(0.6)
                    Text("The pen is empty").dsLabel(DS.textFaint, size: 9)
                }
                .frame(width: ctx.size.width, height: ctx.size.height)
            } else if ctx.sizeClass == .strip {
                HStack(spacing: DS.space(2)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pets").dsLabel(DS.text, size: 9)
                        Text(calling > 0 ? "\(calling) calling" : "\(ctx.droids.count) in pen")
                            .dsLabel(calling > 0 ? DS.accent : DS.textFaint, size: 8).lineLimit(1)
                    }
                    .frame(width: 76, alignment: .leading)
                    pen(aspect: 1.0, minWidth: 36, maxWidth: 52, labels: false)
                }
                .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(1))
            } else {
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    HStack(spacing: DS.space(2)) {
                        Text("Pets").dsLabel(DS.text)
                        Text("\(ctx.droids.count)").font(DS.mono(10)).monospacedDigit().foregroundStyle(DS.textFaint)
                        Spacer(minLength: 0)
                        if calling > 0 { Text("\(calling) calling").dsLabel(DS.accent, size: 9).lineLimit(1).fixedSize() }
                    }
                    pen(aspect: ctx.sizeClass == .compact ? 1.3 : 1.4,
                        minWidth: ctx.sizeClass == .compact ? 40 : 52,
                        maxWidth: ctx.sizeClass == .large ? 120 : 104, labels: true)
                }
                .padding(ctx.sizeClass == .compact ? DS.space(2) : DS.space(3))
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    private func pen(aspect: CGFloat, minWidth: CGFloat, maxWidth: CGFloat, labels: Bool) -> some View {
        GeometryReader { geo in
            let order = PT.ordered(ctx.droids)
            let gap = DS.space(1)
            let p = PT.pen(count: order.count, in: geo.size, gap: gap, minWidth: minWidth, maxWidth: maxWidth,
                           aspect: aspect)
            let animate = !ctx.reduceMotion && order.prefix(p.visible).contains { ctx.droids[$0].status == .working }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animate)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                ZStack(alignment: .topLeading) {
                    ForEach(Array(order.prefix(p.visible).enumerated()), id: \.element) { k, i in
                        let d = ctx.droids[i]
                        let o = PT.origin(k, in: p, gap: gap)
                        PetCell(droid: d, labels: labels && p.cell.width >= 48,
                                hop: d.status == .working ? PT.hop(t, id: d.id, reduceMotion: ctx.reduceMotion) : 0,
                                ctx: ctx)
                            .frame(width: p.cell.width, height: p.cell.height)
                            .offset(x: o.x, y: o.y)
                    }
                    if p.overflow > 0 {
                        let o = PT.origin(p.visible, in: p, gap: gap)
                        Text("+\(p.overflow)").font(DS.mono(10)).monospacedDigit().foregroundStyle(DS.textDim)
                            .frame(width: p.cell.width, height: p.cell.height)
                            .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg)
                                .strokeBorder(DS.line, style: StrokeStyle(lineWidth: DS.hairline, dash: [2, 3])))
                            .help("\(p.overflow) more pets")
                            .offset(x: o.x, y: o.y)
                    }
                }
            }
        }
    }
}

/// One pen: the creature, its fed meter and, when there is room, its name.
struct PetCell: View {
    let droid: ModeDroid
    let labels: Bool
    let hop: Double
    let ctx: ModeContext
    @State private var hover = false

    var body: some View {
        VStack(spacing: 3) {
            PetCreature(id: droid.id, status: droid.status, hop: hop)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            PetFedMeter(value: PT.fed(droid)).frame(height: 3).padding(.horizontal, 6)
            if labels {
                Text(droid.title).font(DS.mono(9)).foregroundStyle(droid.status == .waiting ? DS.text : DS.textDim)
                    .lineLimit(1).truncationMode(.tail).padding(.horizontal, 3)
            }
        }
        .padding(.vertical, 4)
        .background(hover ? DS.surface2 : DS.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg)
            .strokeBorder(droid.status == .waiting ? DS.accent : (hover ? DS.lineStrong : DS.line),
                          lineWidth: droid.status == .waiting ? DS.Stroke.emphasis : DS.hairline))
        .contentShape(Rectangle())
        .onTapGesture { ctx.open(droid.id) }
        .onHover { h in withAnimation(DS.Motion.fast) { hover = h }; if h { ctx.focus(droid.id) } }
        .help("\(droid.title) · \(droid.status.label)")
    }
}

/// Hairline "fed" meter: outline only when progress is unknown.
struct PetFedMeter: View {
    let value: Double?
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1).strokeBorder(DS.line, lineWidth: DS.hairline)
                if let value {
                    Rectangle().fill(DS.textDim).frame(width: geo.size.width * value)
                        .clipShape(RoundedRectangle(cornerRadius: 1))
                }
            }
        }
        .help(value.map { "Fed \(Int($0 * 100))%" } ?? "Fed: unknown")
    }
}

/// The creature, drawn with 1pt lines. Shape comes from the id; face and props from the status.
struct PetCreature: View {
    let id: String
    let status: ModeStatus
    let hop: Double

    var body: some View {
        Canvas { gc, size in
            let t = PT.traits(id: id)
            let mood = PT.mood(status)
            let side = min(size.width, size.height)
            let ink: Color = status == .idle ? DS.textFaint : DS.textDim
            let lw: CGFloat = side >= 40 ? 1 : 0.75
            let stroke = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)

            var bw = side * t.scale * 0.78
            var bh = bw * 0.9
            switch t.body {
            case 1: bh = bw * 0.85
            case 2: bw *= 0.85; bh = bw * 1.2
            case 3: bw = min(side * 0.86, bw * 1.15); bh = bw * 0.68
            default: break
            }
            let floorY = size.height / 2 + side * 0.36
            let lift = CGFloat(hop) * side * 0.1
            let feetH = side * 0.07
            let body = CGRect(x: size.width / 2 - bw / 2, y: floorY - feetH - bh - lift, width: bw, height: bh)

            gc.translateBy(x: body.midX, y: body.maxY)
            if mood == .sick { gc.rotate(by: .degrees(-10)) }
            gc.translateBy(x: -body.midX, y: -body.maxY)

            // Ground shadow line stays put while the pet hops.
            var ground = Path()
            ground.move(to: CGPoint(x: size.width / 2 - bw * 0.35, y: floorY + 1))
            ground.addLine(to: CGPoint(x: size.width / 2 + bw * 0.35, y: floorY + 1))
            gc.stroke(ground, with: .color(DS.line), lineWidth: DS.Stroke.hairline)

            let shape: Path = t.body == 1
                ? Path(roundedRect: body, cornerRadius: bw * 0.28)
                : Path(ellipseIn: body)
            gc.fill(shape, with: .color(DS.bg))
            gc.stroke(shape, with: .color(ink), style: stroke)

            // Ears.
            var ears = Path()
            let ex = bw * 0.26
            switch t.ears {
            case 1:
                for s in [-1.0, 1.0] {
                    let bx = body.midX + CGFloat(s) * ex
                    ears.move(to: CGPoint(x: bx - bw * 0.1, y: body.minY + bh * 0.08))
                    ears.addLine(to: CGPoint(x: bx + CGFloat(s) * bw * 0.04, y: body.minY - bh * 0.22))
                    ears.addLine(to: CGPoint(x: bx + bw * 0.1, y: body.minY + bh * 0.06))
                }
            case 2:
                for s in [-1.0, 1.0] {
                    let r = bw * 0.1
                    ears.addEllipse(in: CGRect(x: body.midX + CGFloat(s) * ex - r, y: body.minY - r * 1.2,
                                               width: r * 2, height: r * 2))
                }
            case 3:
                ears.move(to: CGPoint(x: body.midX, y: body.minY))
                ears.addLine(to: CGPoint(x: body.midX + bw * 0.06, y: body.minY - bh * 0.25))
                let r = bw * 0.05
                ears.addEllipse(in: CGRect(x: body.midX + bw * 0.06 - r, y: body.minY - bh * 0.25 - r * 2,
                                           width: r * 2, height: r * 2))
            default: break
            }
            gc.stroke(ears, with: .color(ink), style: stroke)

            // Feet and tail.
            var legs = Path()
            let footXs: [CGFloat] = t.feet == 4 ? [-0.32, -0.12, 0.12, 0.32] : [-0.2, 0.2]
            for fx in footXs {
                let x = body.midX + fx * bw
                let top = body.maxY - (abs(fx) > 0.25 ? bh * 0.08 : 0)
                legs.move(to: CGPoint(x: x, y: top))
                legs.addLine(to: CGPoint(x: x, y: body.maxY + feetH))
            }
            if t.tail {
                legs.move(to: CGPoint(x: body.maxX - bw * 0.04, y: body.midY + bh * 0.15))
                legs.addQuadCurve(to: CGPoint(x: body.maxX + bw * 0.18, y: body.midY - bh * 0.2),
                                  control: CGPoint(x: body.maxX + bw * 0.2, y: body.midY + bh * 0.2))
            }
            gc.stroke(legs, with: .color(ink), style: stroke)

            // Face.
            let eyeY = body.minY + bh * 0.42
            let gap = bw * t.eyeGap
            let e = max(1.2, side * 0.035)
            for s in [-1.0, 1.0] {
                let c = CGPoint(x: body.midX + CGFloat(s) * gap, y: eyeY)
                switch mood {
                case .asleep:
                    var p = Path(); p.move(to: CGPoint(x: c.x - e, y: c.y)); p.addLine(to: CGPoint(x: c.x + e, y: c.y))
                    gc.stroke(p, with: .color(ink), style: stroke)
                case .sick:
                    var p = Path()
                    p.move(to: CGPoint(x: c.x - e, y: c.y - e)); p.addLine(to: CGPoint(x: c.x + e, y: c.y + e))
                    p.move(to: CGPoint(x: c.x + e, y: c.y - e)); p.addLine(to: CGPoint(x: c.x - e, y: c.y + e))
                    gc.stroke(p, with: .color(DS.status(.error)), style: stroke)
                case .happy:
                    var p = Path()
                    p.move(to: CGPoint(x: c.x - e, y: c.y + e * 0.4))
                    p.addQuadCurve(to: CGPoint(x: c.x + e, y: c.y + e * 0.4), control: CGPoint(x: c.x, y: c.y - e))
                    gc.stroke(p, with: .color(ink), style: stroke)
                default:
                    gc.fill(Path(ellipseIn: CGRect(x: c.x - e * 0.7, y: c.y - e * 0.7, width: e * 1.4, height: e * 1.4)),
                            with: .color(DS.text))
                }
            }
            var mouth = Path()
            let my = eyeY + bh * 0.2
            switch mood {
            case .calling:
                mouth.addEllipse(in: CGRect(x: body.midX - e * 0.8, y: my - e * 0.6, width: e * 1.6, height: e * 1.6))
            case .busy, .happy:
                mouth.move(to: CGPoint(x: body.midX - e * 1.2, y: my))
                mouth.addQuadCurve(to: CGPoint(x: body.midX + e * 1.2, y: my), control: CGPoint(x: body.midX, y: my + e * 1.2))
            case .sick:
                mouth.move(to: CGPoint(x: body.midX - e * 1.2, y: my + e * 0.6))
                mouth.addQuadCurve(to: CGPoint(x: body.midX + e * 1.2, y: my + e * 0.6), control: CGPoint(x: body.midX, y: my - e * 0.6))
            case .asleep:
                mouth.move(to: CGPoint(x: body.midX - e * 0.6, y: my)); mouth.addLine(to: CGPoint(x: body.midX + e * 0.6, y: my))
            }
            gc.stroke(mouth, with: .color(ink), style: stroke)

            // Props, top right of the head.
            let px = min(size.width - side * 0.12, body.maxX + side * 0.02), py = max(side * 0.12, body.minY - side * 0.02)
            switch mood {
            case .calling:
                let r = CGRect(x: px - side * 0.12, y: py - side * 0.1, width: side * 0.2, height: side * 0.2)
                var tail = Path()
                tail.move(to: CGPoint(x: r.minX + r.width * 0.25, y: r.maxY))
                tail.addLine(to: CGPoint(x: r.minX + r.width * 0.05, y: r.maxY + side * 0.06))
                tail.addLine(to: CGPoint(x: r.minX + r.width * 0.5, y: r.maxY))
                gc.fill(Path(roundedRect: r, cornerRadius: DS.Radius.sm), with: .color(DS.bg))
                gc.stroke(Path(roundedRect: r, cornerRadius: DS.Radius.sm), with: .color(DS.accent), lineWidth: lw)
                gc.stroke(tail, with: .color(DS.accent), style: stroke)
                gc.draw(Text("!").font(DS.mono(max(7, side * 0.15))).foregroundColor(DS.accent),
                        at: CGPoint(x: r.midX, y: r.midY))
            case .asleep:
                gc.draw(Text("z").font(DS.mono(max(6, side * 0.11))).foregroundColor(DS.textFaint),
                        at: CGPoint(x: px - side * 0.06, y: py + side * 0.04))
                gc.draw(Text("z").font(DS.mono(max(7, side * 0.15))).foregroundColor(DS.textFaint),
                        at: CGPoint(x: px + side * 0.02, y: py - side * 0.06))
            case .happy:
                if let heart = gc.resolveSymbol(id: "heart") {
                    gc.draw(heart, at: CGPoint(x: px, y: py))
                }
            default: break
            }
        } symbols: {
            Image(systemName: "heart").font(.system(size: 9, weight: .light)).foregroundStyle(DS.textDim).tag("heart")
        }
        .accessibilityLabel("\(status.label) pet")
    }
}

#Preview("Pets · strip") { PetsView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Pets · column") { PetsView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Pets · compact") { PetsView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Pets · regular") { PetsView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Pets · large") { PetsView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Pets · 60") { PetsView(ctx: .demo(.regular, droids: ModeDroid.demo(count: 60))).frame(width: 420, height: 520) }
