import DroidHUDCore
import SwiftUI

enum PinballMode {
    static let descriptor = ModeDescriptor(
        id: "pinball", name: "Pinball", blurb: "A playfield: bumpers are workstreams, balls in the flipper lane need you.",
        symbol: "circle.circle", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(PinballView(ctx: $0)) })
}

struct PinballView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var p: DS.Palette { .dark }
    private var sc: HUDSizeClass { ctx.sizeClass }
    private var W: CGFloat { ctx.size.width }
    private var H: CGFloat { ctx.size.height }
    private var markR: CGFloat { sc == .large ? 3 : (sc == .compact ? 2.2 : 2.5) }
    private var pitch: Double { sc == .large ? 10 : (sc == .compact ? 7.5 : 9) }
    private var ballR: CGFloat { sc == .compact ? 4 : 5 }

    private var maxBumpers: Int {
        switch sc {
        case .compact: return 4
        case .strip: return 5
        default: return 6
        }
    }

    private var reelH: CGFloat { sc == .compact || sc == .column ? 30 : 44 }

    /// The playfield's bounding box (portrait, about 0.66 wide per 1 tall where there is room).
    private var field: CGRect {
        let top = reelH + 4
        switch sc {
        case .large:
            let h = H - top - 12, w = min(h * 0.72, W * 0.55)
            return CGRect(x: 16, y: top, width: w, height: h)
        case .column:
            let w = W - 16, h = min(H - top - 8, w * 1.75)
            return CGRect(x: 8, y: top, width: w, height: h)
        case .regular, .compact:
            let h = H - top - 8, w = min(W - 24, h * (sc == .compact ? 1.1 : 0.8))
            return CGRect(x: (W - w) / 2, y: top, width: w, height: h)
        case .strip:
            return .zero
        }
    }

    struct Geometry {
        let field: CGRect
        let flipperY: CGFloat
        let gap: CGFloat
        let flipperLen: CGFloat
        let bumperArea: CGRect
        let laneCenter: CGPoint
        let laneWidth: CGFloat
    }

    private func geometry(_ f: CGRect) -> Geometry {
        let flipperLen = min(f.width * 0.26, 70)
        let gap = max(f.width * 0.12, 14)
        let flipperY = f.maxY - max(f.height * 0.08, 14)
        let archTop = f.minY + f.width * 0.18
        let bumperBottom = flipperY - max(f.height * 0.26, 46)
        let area = CGRect(x: f.minX + f.width * 0.08, y: archTop, width: f.width * 0.84, height: max(bumperBottom - archTop, 20))
        return Geometry(field: f, flipperY: flipperY, gap: gap, flipperLen: flipperLen, bumperArea: area,
                        laneCenter: CGPoint(x: f.midX, y: flipperY - flipperLen * 0.5 - ballR - 4),
                        laneWidth: gap + flipperLen * 1.4)
    }

    var body: some View {
        let bumpers = PinballLayout.bumpers(for: ctx.droids, maxBumpers: maxBumpers)
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let balls = PinballLayout.laneBalls(ctx.droids)
        let score = PinballLayout.score(ctx.droids, bumpers: bumpers)
        let mult = PinballLayout.multiplier(bumpers)

        ZStack(alignment: .topLeading) {
            if sc == .strip {
                strip(bumpers, balls: balls, byId: byId, score: score, mult: mult)
            } else {
                let geo = geometry(field)
                let placed = PinballLayout.place(bumpers, in: geo.bumperArea, maxRadius: sc == .large ? 34 : 28)
                let marks = self.marks(bumpers, placed, balls: balls, geo: geo, byId: byId)
                Canvas { g, _ in
                    drawTable(g, geo)
                    drawBumpers(g, bumpers, placed)
                    for m in marks.items { drawMark(g, m, byId: byId) }
                    if marks.hiddenBalls > 0 {
                        let t = g.resolve(Text("+\(marks.hiddenBalls)").font(DS.Typeface.micro).foregroundColor(p.accent))
                        g.draw(t, at: CGPoint(x: geo.laneCenter.x + geo.laneWidth / 2 + 4, y: geo.laneCenter.y), anchor: .leading)
                    }
                }
                .allowsHitTesting(false)
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                    Canvas { g, _ in
                        let phase = ctx.reduceMotion ? 0.125
                            : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: DS.Motion.workingArcPeriod)
                                / DS.Motion.workingArcPeriod
                        for m in marks.items where byId[m.id]?.status == .working {
                            PinballGlyph.workingArc(g, at: m.point, r: markR, phase: phase)
                        }
                    }
                }
                .allowsHitTesting(false)
                ForEach(marks.items, id: \.id) { m in hitTarget(m.id, at: m.point, r: m.isBall ? ballR : markR, byId: byId) }
                if bumpers.isEmpty {
                    emptyLabel("NO BALLS IN PLAY", at: CGPoint(x: geo.bumperArea.midX, y: geo.bumperArea.midY))
                }
                reel(score: score, mult: mult, balls: balls.count)
                if sc == .large { sidePanel(bumpers, x: field.maxX + 20) }
                if sc == .column { columnList(bumpers, top: field.maxY + 8) }
                if let id = hovered, let d = byId[id], let m = marks.items.first(where: { $0.id == id }) { callout(d, at: m.point) }
            }
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
    }

    // MARK: Placement

    struct Mark { let id: String; let point: CGPoint; let isBall: Bool }

    private func marks(_ bumpers: [PinballLayout.Bumper], _ placed: [PinballLayout.PlacedBumper], balls: [String],
                       geo: Geometry, byId: [String: ModeDroid]) -> (items: [Mark], hiddenBalls: Int) {
        var out: [Mark] = []
        for (b, pl) in zip(bumpers, placed) {
            let pts = PinballLayout.ring(count: b.droidIDs.count, center: pl.center, radius: pl.radius, pitch: pitch)
            out += zip(b.droidIDs, pts).map { Mark(id: $0, point: $1, isBall: false) }
        }
        let lane = PinballLayout.lane(count: balls.count, center: geo.laneCenter, width: Double(geo.laneWidth), pitch: Double(ballR * 2 + 4))
        out += zip(balls, lane.points).map { Mark(id: $0, point: $1, isBall: true) }
        return (out, lane.hidden)
    }

    // MARK: Drawing

    private func drawTable(_ g: GraphicsContext, _ geo: Geometry) {
        let f = geo.field
        let r = f.width / 2
        let sideBottom = geo.flipperY - geo.flipperLen * 0.9
        let leftPivot = CGPoint(x: f.midX - geo.gap / 2 - geo.flipperLen, y: geo.flipperY - geo.flipperLen * 0.45)
        let rightPivot = CGPoint(x: f.midX + geo.gap / 2 + geo.flipperLen, y: leftPivot.y)

        // Cabinet: arched top, straight sides, then inlanes sloping to the flipper pivots.
        var table = Path()
        table.move(to: leftPivot)
        table.addLine(to: CGPoint(x: f.minX, y: sideBottom))
        table.addLine(to: CGPoint(x: f.minX, y: f.minY + r))
        table.addArc(center: CGPoint(x: f.midX, y: f.minY + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        table.addLine(to: CGPoint(x: f.maxX, y: sideBottom))
        table.addLine(to: rightPivot)
        g.stroke(table, with: .color(p.lineStrong), lineWidth: DS.Stroke.line)

        // Flippers, resting down toward the drain.
        for (pivot, dir) in [(leftPivot, 1.0), (rightPivot, -1.0)] {
            let tip = CGPoint(x: pivot.x + dir * geo.flipperLen * 0.92, y: pivot.y + geo.flipperLen * 0.38)
            g.stroke(flipper(from: pivot, to: tip, r0: 4, r1: 2), with: .color(p.text2), lineWidth: DS.Stroke.line)
        }

        // Slingshots above the flippers.
        let sh = min(geo.flipperLen * 0.8, (geo.flipperY - geo.bumperArea.maxY) * 0.55)
        for dir in [1.0, -1.0] {
            let baseX = dir > 0 ? f.minX + f.width * 0.14 : f.maxX - f.width * 0.14
            var s = Path()
            s.move(to: CGPoint(x: baseX, y: leftPivot.y - sh * 1.4))
            s.addLine(to: CGPoint(x: baseX, y: leftPivot.y - sh * 0.4))
            s.addLine(to: CGPoint(x: baseX + dir * sh * 0.55, y: leftPivot.y - sh * 0.2))
            s.closeSubpath()
            g.stroke(s, with: .color(p.line), lineWidth: DS.Stroke.line)
        }

        // Rollover lanes under the arch.
        if sc != .compact {
            var lanes = Path()
            for i in 1...3 {
                let x = f.minX + f.width * CGFloat(i) / 4
                lanes.move(to: CGPoint(x: x, y: f.minY + r * 0.42)); lanes.addLine(to: CGPoint(x: x, y: f.minY + r * 0.42 + 12))
            }
            g.stroke(lanes, with: .color(p.line), lineWidth: DS.Stroke.line)
        }
    }

    private func flipper(from a: CGPoint, to b: CGPoint, r0: CGFloat, r1: CGFloat) -> Path {
        let dx = b.x - a.x, dy = b.y - a.y, len = max(hypot(dx, dy), 0.01)
        let nx = -dy / len, ny = dx / len
        let ang = Angle.radians(atan2(Double(dy), Double(dx)))
        var path = Path()
        path.move(to: CGPoint(x: a.x + nx * r0, y: a.y + ny * r0))
        path.addLine(to: CGPoint(x: b.x + nx * r1, y: b.y + ny * r1))
        path.addArc(center: b, radius: r1, startAngle: ang + .degrees(90), endAngle: ang - .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: a.x - nx * r0, y: a.y - ny * r0))
        path.addArc(center: a, radius: r0, startAngle: ang - .degrees(90), endAngle: ang + .degrees(90), clockwise: true)
        path.closeSubpath()
        return path
    }

    private func drawBumpers(_ g: GraphicsContext, _ bumpers: [PinballLayout.Bumper], _ placed: [PinballLayout.PlacedBumper]) {
        var labels: [CGRect] = []
        for (b, pl) in zip(bumpers, placed) {
            let c = pl.center, r = CGFloat(pl.radius)
            let outer = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            let ir = r * 0.55
            let inner = Path(ellipseIn: CGRect(x: c.x - ir, y: c.y - ir, width: 2 * ir, height: 2 * ir))
            g.stroke(outer, with: .color(b.isLit ? p.text2 : p.lineStrong), lineWidth: DS.Stroke.line)
            if b.isLit {
                g.fill(inner, with: .color(DS.status(.working)))
            } else {
                g.stroke(inner, with: .color(p.line), lineWidth: DS.Stroke.line)
            }
            guard sc != .compact else { continue }
            let ext = CGFloat(PinballLayout.extent(count: b.droidIDs.count, radius: pl.radius, pitch: pitch))
            let maxChars = max(4, Int(field.width * 0.46 / 6.4))
            let name = b.name.uppercased()
            var t = Text(name.count > maxChars ? String(name.prefix(maxChars - 1)) + "…" : name)
                .font(DS.Typeface.micro).tracking(0.6).foregroundColor(p.text3)
            if !b.waitingIDs.isEmpty { t = t + Text(" \(b.waitingIDs.count)").font(DS.Typeface.micro).foregroundColor(p.accent) }
            let rt = g.resolve(t)
            let s = rt.measure(in: CGSize(width: 200, height: 12))
            let w = min(s.width, field.width * 0.48)
            let rect = CGRect(x: c.x - w / 2, y: c.y + ext + 2, width: w, height: s.height)
            guard !labels.contains(where: { $0.intersects(rect.insetBy(dx: -3, dy: -1)) }) else { continue }
            labels.append(rect)
            g.drawLayer { l in
                l.clip(to: Path(rect))
                l.draw(rt, in: CGRect(x: rect.minX, y: rect.minY, width: s.width, height: s.height))
            }
        }
    }

    private func drawMark(_ g: GraphicsContext, _ m: Mark, byId: [String: ModeDroid]) {
        guard let d = byId[m.id] else { return }
        if m.isBall {
            let c = DS.status(.waiting)
            g.fill(Path(ellipseIn: CGRect(x: m.point.x - ballR, y: m.point.y - ballR, width: 2 * ballR, height: 2 * ballR)), with: .color(c))
        } else {
            PinballGlyph.draw(g, d.status, at: m.point, r: markR)
        }
        if m.id == hovered {
            let rr = (m.isBall ? ballR : markR) + 5
            g.stroke(Path(ellipseIn: CGRect(x: m.point.x - rr, y: m.point.y - rr, width: 2 * rr, height: 2 * rr)),
                     with: .color(p.text), lineWidth: DS.Stroke.emphasis)
        }
    }

    private func hitTarget(_ id: String, at pt: CGPoint, r: CGFloat, byId: [String: ModeDroid]) -> some View {
        Color.clear
            .frame(width: r * 2 + 4, height: r * 2 + 4)
            .contentShape(Circle())
            .help(byId[id].map { "\($0.title) · \($0.status.label)" } ?? "")
            .onHover { inside in
                if inside { hovered = id; ctx.focus(id) } else if hovered == id { hovered = nil }
            }
            .onTapGesture { ctx.open(id) }
            .position(pt)
    }

    // MARK: Chrome

    private func reelDigits(_ score: Int, size: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(PinballLayout.reelDigits(score).enumerated()), id: \.offset) { _, digit in
                Text(String(digit)).font(DS.Typeface.mono(size, .medium)).foregroundStyle(p.text).monospacedDigit()
                    .frame(width: size * 0.9, height: size * 1.45)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(p.line, lineWidth: DS.Stroke.line))
            }
        }
    }

    private func reel(score: Int, mult: Int, balls: Int) -> some View {
        let small = sc == .compact || sc == .column
        return HStack(spacing: 8) {
            Text("Pinball").dsLabel(p.text2).lineLimit(1)
            Spacer(minLength: 4)
            if !small {
                Text("BALLS \(balls)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(balls > 0 ? p.accent : p.text3)
                    .lineLimit(1).fixedSize()
                Text("×\(mult)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).fixedSize()
            }
            reelDigits(score, size: small ? 10 : 13)
        }
        .padding(.horizontal, 12)
        .padding(.top, small ? 6 : 10)
        .frame(width: W, alignment: .leading)
    }

    private func emptyLabel(_ s: String, at pt: CGPoint) -> some View {
        Text(s).dsLabel(p.text3)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(p.bg, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.line, lineWidth: DS.Stroke.line))
            .position(pt)
    }

    private func bumperIcon(_ b: PinballLayout.Bumper, size: CGFloat = 12) -> some View {
        ZStack {
            Circle().strokeBorder(b.isLit ? p.text2 : p.lineStrong, lineWidth: DS.Stroke.line)
            if b.isLit {
                Circle().fill(DS.status(.working)).frame(width: size * 0.5, height: size * 0.5)
            } else {
                Circle().strokeBorder(p.line, lineWidth: DS.Stroke.line).frame(width: size * 0.5, height: size * 0.5)
            }
        }
        .frame(width: size, height: size)
    }

    private func bumperRow(_ b: PinballLayout.Bumper) -> some View {
        HStack(spacing: 6) {
            bumperIcon(b)
            Text(b.name.uppercased()).font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text2).lineLimit(1)
            Spacer(minLength: 4)
            if !b.waitingIDs.isEmpty {
                Text("\(b.waitingIDs.count) IN LANE").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.accent).lineLimit(1).fixedSize()
            }
            Text("\(b.working)/\(b.total)").font(DS.Typeface.micro).foregroundStyle(p.text3).monospacedDigit().fixedSize()
        }
    }

    private func sidePanel(_ bumpers: [PinballLayout.Bumper], x: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("BUMPERS · WORKING/ALL").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).padding(.bottom, 8)
            Rectangle().fill(p.line).frame(height: DS.Stroke.line)
            ForEach(bumpers) { b in
                bumperRow(b).padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: DS.Stroke.hairline) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 6) {
                legendRow { g, c in g.fill(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(DS.status(.waiting))) }
                    label: { "BALL IN LANE · NEEDS YOU" }
                ForEach([ModeStatus.working, .idle, .error, .done], id: \.self) { s in
                    legendRow { g, c in PinballGlyph.draw(g, s, at: c, r: 3) } label: { s.label.uppercased() }
                }
                legendRow { g, c in
                    let r: CGFloat = 5
                    g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(p.text2), lineWidth: 1)
                    g.fill(Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)), with: .color(DS.status(.working)))
                } label: { "LIT BUMPER · SOMETHING WORKING" }
            }
        }
        .frame(width: max(W - x - 16, 0), height: H - reelH - 24, alignment: .topLeading)
        .offset(x: x, y: reelH + 12)
    }

    private func legendRow(_ draw: @escaping (GraphicsContext, CGPoint) -> Void, label: () -> String) -> some View {
        HStack(spacing: 6) {
            Canvas { g, size in draw(g, CGPoint(x: size.width / 2, y: size.height / 2)) }.frame(width: 14, height: 14)
            Text(label()).font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).lineLimit(1)
        }
    }

    private func columnList(_ bumpers: [PinballLayout.Bumper], top: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(p.line).frame(height: DS.Stroke.line)
            ForEach(bumpers) { b in
                bumperRow(b).padding(.horizontal, 12).padding(.vertical, 7)
                    .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: DS.Stroke.hairline) }
            }
        }
        .frame(width: W, alignment: .leading)
        .offset(y: top)
    }

    private func callout(_ d: ModeDroid, at pt: CGPoint) -> some View {
        let w: CGFloat = min(210, W - 16)
        let x = min(max(pt.x + 12, 8), W - w - 8)
        let y = sc == .strip ? 4 : (pt.y + 56 > H ? max(pt.y - 52, 0) : pt.y + 12)
        return VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(DS.Typeface.caption).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
            Text("\(d.status.label) · \(d.workstream ?? PinballLayout.unassignedName)")
                .dsLabel(d.status == .waiting ? p.accent : p.text3, size: 9).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(width: w, alignment: .leading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).strokeBorder(p.line, lineWidth: DS.Stroke.line))
        .offset(x: x, y: y)
        .allowsHitTesting(false)
    }

    // MARK: Strip

    private func strip(_ bumpers: [PinballLayout.Bumper], balls: [String], byId: [String: ModeDroid], score: Int, mult: Int) -> some View {
        HStack(spacing: 14) {
            Text("Pinball").dsLabel(p.text2).lineLimit(1).fixedSize()
            reelDigits(score, size: 11).fixedSize()
            Text("×\(mult)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).fixedSize()
            Rectangle().fill(p.line).frame(width: DS.Stroke.line, height: 24)
            if bumpers.isEmpty {
                Text("NO BALLS IN PLAY").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).fixedSize()
            }
            ForEach(bumpers) { b in
                HStack(spacing: 5) {
                    bumperIcon(b)
                    Text(b.name.count > 14 ? String(b.name.prefix(13)).uppercased() + "…" : b.name.uppercased())
                        .font(DS.Typeface.micro).tracking(0.6).foregroundStyle(p.text2).lineLimit(1)
                    Text("\(b.working)/\(b.total)").font(DS.Typeface.micro).foregroundStyle(p.text3).monospacedDigit()
                }
                .fixedSize()
            }
            Spacer(minLength: 8)
            if !balls.isEmpty {
                HStack(spacing: 3) {
                    ForEach(balls.prefix(6), id: \.self) { id in
                        Circle().fill(DS.status(.waiting)).frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(p.text, lineWidth: hovered == id ? DS.Stroke.emphasis : 0).padding(-3))
                            .frame(width: 13, height: 13)
                            .contentShape(Circle())
                            .help(byId[id].map { "\($0.title) · \($0.status.label)" } ?? "")
                            .onHover { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
                            .onTapGesture { ctx.open(id) }
                    }
                    if balls.count > 6 {
                        Text("+\(balls.count - 6)").font(DS.Typeface.micro).foregroundStyle(p.accent).monospacedDigit()
                    }
                }
                .fixedSize()
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 70)
        .frame(width: W, height: H, alignment: .leading)
        .clipped()
    }
}

/// Status marks that read without colour (design language: dot, ring, hollow, square, check).
enum PinballGlyph {
    static func draw(_ g: GraphicsContext, _ s: ModeStatus, at p: CGPoint, r: CGFloat) {
        let c = DS.status(s)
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
                     with: .color(DS.Palette.dark.text3), lineWidth: DS.Stroke.line)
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

    static func workingArc(_ g: GraphicsContext, at p: CGPoint, r: CGFloat, phase: Double) {
        var arc = Path()
        let a = Angle.radians(phase * 2 * .pi)
        arc.addArc(center: p, radius: r + 2.5, startAngle: a, endAngle: a + .degrees(100), clockwise: false)
        g.stroke(arc, with: .color(DS.status(.working)), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .butt))
    }
}

#Preview("Pinball · strip") { PinballView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Pinball · column") { PinballView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Pinball · compact") { PinballView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Pinball · regular") { PinballView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Pinball · large") { PinballView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Pinball · 60") { PinballView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Pinball · empty") { PinballView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
