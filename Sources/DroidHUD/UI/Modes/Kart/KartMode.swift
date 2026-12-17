import DroidHUDCore
import SwiftUI

enum KartMode {
    static let descriptor = ModeDescriptor(
        id: "kart", name: "Kart", blurb: "A kart race: laps are progress, karts spun out in the pit need you.",
        symbol: "flag.checkered", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(KartView(ctx: $0)) })
}

struct KartView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var p: DS.Palette { .dark }
    private var sc: HUDSizeClass { ctx.sizeClass }
    private var W: CGFloat { ctx.size.width }
    private var H: CGFloat { ctx.size.height }
    private var small: Bool { sc == .compact || sc == .column }
    private var kartL: CGFloat { sc == .large ? 12 : (small ? 8 : 10) }
    private var kartW: CGFloat { (kartL * 0.6).rounded() }
    private var lanePitch: CGFloat { kartW + 3 }
    private var trackW: CGFloat { lanePitch * 3 + 4 }
    private var headerH: CGFloat { small ? 26 : 36 }

    /// Outer bounds of the tarmac.
    private var trackBox: CGRect {
        let top = headerH + 2
        switch sc {
        case .large:
            return CGRect(x: 14, y: top, width: W * 0.6 - 14, height: H - top - 14)
        case .regular:
            return CGRect(x: 14, y: top, width: W - 28, height: min(H * 0.58, H - top - 120))
        case .column:
            let w = W - 16
            return CGRect(x: 8, y: top, width: w, height: min(w * 1.35, H - top - 160))
        case .compact:
            return CGRect(x: 8, y: top, width: W - 16, height: H - top - 8)
        case .strip:
            return .zero
        }
    }

    private var circuit: KartLayout.Circuit {
        let c = trackBox.insetBy(dx: trackW / 2, dy: trackW / 2)
        return KartLayout.Circuit(rect: c, radius: Double(min(c.width, c.height)) * 0.42)
    }

    var body: some View {
        let race = KartLayout.race(ctx.droids, now: ctx.now)
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        ZStack(alignment: .topLeading) {
            if sc == .strip {
                strip(race, byId: byId)
            } else {
                let c = circuit
                let marks = self.marks(race, circuit: c)
                Canvas { g, _ in
                    drawTrack(g, c)
                    for m in marks.items { drawKart(g, m) }
                    for (label, rect) in marks.boxes { drawBoxLabel(g, label, rect) }
                    if marks.hiddenPit > 0 { overflow(g, "+\(marks.hiddenPit)", at: marks.pitOverflowAt, color: p.accent) }
                    if marks.hiddenDone > 0 { overflow(g, "+\(marks.hiddenDone)", at: marks.doneOverflowAt, color: p.text3) }
                }
                .allowsHitTesting(false)
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                    Canvas { g, _ in
                        let phase = ctx.reduceMotion ? 0.125
                            : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: DS.Motion.workingArcPeriod)
                                / DS.Motion.workingArcPeriod
                        for m in marks.items where m.kart.status == .working { workingArc(g, at: m.point, phase: phase) }
                    }
                }
                .allowsHitTesting(false)
                ForEach(marks.items, id: \.kart.id) { m in hitTarget(m.kart.id, at: m.point, byId: byId) }
                if race.isEmpty {
                    emptyLabel("NO KARTS ON TRACK", at: CGPoint(x: trackBox.midX, y: trackBox.midY))
                }
                header(race)
                if sc == .large { standings(race, maxRows: max(1, Int((H - headerH - 150) / 26)))
                    .frame(width: max(W - trackBox.maxX - 34, 0), height: H - headerH - 16, alignment: .topLeading)
                    .offset(x: trackBox.maxX + 20, y: headerH + 6) }
                if sc == .regular || sc == .column {
                    let top = trackBox.maxY + 8
                    standings(race, maxRows: max(1, Int((H - top - 48) / (sc == .column ? 22 : 24))))
                        .padding(.horizontal, sc == .column ? 8 : 14)
                        .frame(width: W, height: max(H - top - 6, 0), alignment: .topLeading)
                        .offset(y: top)
                }
                if let id = hovered, let d = byId[id], let m = marks.items.first(where: { $0.kart.id == id }) { callout(d, at: m.point) }
            }
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
    }

    // MARK: Placement

    struct Mark { let kart: KartLayout.Kart; let point: CGPoint; let angle: Double }

    struct Marks {
        var items: [Mark] = []
        var boxes: [(String, CGRect)] = []
        var hiddenPit = 0
        var hiddenDone = 0
        var pitOverflowAt = CGPoint.zero
        var doneOverflowAt = CGPoint.zero
    }

    private func marks(_ race: [KartLayout.Kart], circuit c: KartLayout.Circuit) -> Marks {
        var out = Marks()
        let inner = trackBox.insetBy(dx: trackW + 6, dy: trackW + 6)
        let pitch = Double(kartL + 6)
        let label: CGFloat = small ? 12 : 14
        // Infield: winners' row in the top half, pit box in the bottom half next to the start line.
        let half = inner.height / 2
        let doneBox = CGRect(x: inner.minX, y: inner.minY + label, width: inner.width, height: max(half - label - 2, 0))
        let pitBox = CGRect(x: inner.minX, y: inner.midY + label, width: inner.width, height: max(half - label, 0))
        let pit = race.filter { if case .pit = $0.place { return true } else { return false } }
        let done = race.filter { if case .finished = $0.place { return true } else { return false } }
        if inner.width > 20 && inner.height > 30 {
            if !done.isEmpty { out.boxes.append(("FINISHED", CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: label))) }
            out.boxes.append(("PIT", CGRect(x: inner.minX, y: inner.midY, width: inner.width, height: label)))
        }
        let ps = KartLayout.slots(count: pit.count, in: pitBox.insetBy(dx: 4, dy: 2), pitch: pitch * 1.3)
        let ds = KartLayout.slots(count: done.count, in: doneBox.insetBy(dx: 4, dy: 2), pitch: pitch)
        out.hiddenPit = ps.hidden
        out.hiddenDone = ds.hidden
        out.pitOverflowAt = CGPoint(x: pitBox.maxX - 4, y: pitBox.maxY - 6)
        out.doneOverflowAt = CGPoint(x: doneBox.maxX - 4, y: doneBox.maxY - 6)
        for (i, k) in pit.enumerated() where i < ps.points.count {
            out.items.append(Mark(kart: k, point: ps.points[i], angle: KartLayout.spin(k.id)))
        }
        for (i, k) in done.enumerated() where i < ds.points.count {
            out.items.append(Mark(kart: k, point: ds.points[i], angle: 0))
        }
        for k in race {
            switch k.place {
            case .track(let t, let lane):
                let pose = c.pose(t)
                let pt = c.point(t, lateral: Double(lane) * Double(lanePitch))
                out.items.append(Mark(kart: k, point: pt, angle: pose.heading))
            case .crashed(let t):
                let pt = c.point(t, lateral: Double(trackW / 2 + kartW * 0.5 + 3))
                out.items.append(Mark(kart: k, point: pt, angle: c.pose(t).heading + 0.6))
            default:
                break
            }
        }
        return out
    }

    // MARK: Drawing

    private func drawTrack(_ g: GraphicsContext, _ c: KartLayout.Circuit) {
        let r = CGFloat(c.radius)
        let outer = c.rect.insetBy(dx: -trackW / 2, dy: -trackW / 2)
        let inner = c.rect.insetBy(dx: trackW / 2, dy: trackW / 2)
        g.stroke(Path(roundedRect: outer, cornerRadius: r + trackW / 2), with: .color(p.lineStrong), lineWidth: DS.Stroke.line)
        if inner.width > 2 && inner.height > 2 {
            g.stroke(Path(roundedRect: inner, cornerRadius: max(r - trackW / 2, 0)), with: .color(p.lineStrong), lineWidth: DS.Stroke.line)
        }
        // Chequered start/finish line across the bottom straight.
        let sq = trackW / 6
        let x0 = c.rect.midX - sq
        for row in 0..<6 {
            for col in 0..<2 where (row + col) % 2 == 0 {
                let rect = CGRect(x: x0 + CGFloat(col) * sq, y: c.rect.maxY - trackW / 2 + CGFloat(row) * sq, width: sq, height: sq)
                g.fill(Path(rect), with: .color(p.text3))
            }
        }
        // Item boxes: one per lane at each quarter of the lap.
        let bs = max(kartW - 1, 4)
        for q in 1..<KartLayout.steps {
            let t = Double(q) / Double(KartLayout.steps)
            for lane in -1...1 {
                let pt = c.point(t, lateral: Double(lane) * Double(lanePitch))
                var box = Path(CGRect(x: -bs / 2, y: -bs / 2, width: bs, height: bs))
                box = box.applying(CGAffineTransform(rotationAngle: .pi / 4)).applying(CGAffineTransform(translationX: pt.x, y: pt.y))
                g.stroke(box, with: .color(p.line), lineWidth: DS.Stroke.line)
            }
        }
    }

    private func kartPath(at pt: CGPoint, angle: Double, length: CGFloat, width: CGFloat) -> Path {
        let body = Path(roundedRect: CGRect(x: -length / 2, y: -width / 2, width: length, height: width), cornerRadius: DS.Radius.xs)
        let rot = CGAffineTransform(rotationAngle: CGFloat(angle))
        return body.applying(rot.concatenating(CGAffineTransform(translationX: pt.x, y: pt.y)))
    }

    private func drawKart(_ g: GraphicsContext, _ m: Mark) {
        let k = m.kart
        let c = DS.status(k.status)
        switch k.status {
        case .working:
            g.fill(kartPath(at: m.point, angle: m.angle, length: kartL, width: kartW), with: .color(c))
        case .waiting:
            g.fill(kartPath(at: m.point, angle: m.angle, length: kartL, width: kartW), with: .color(c))
            let q = g.resolve(Text("?").font(DS.Typeface.mono(small ? 8 : 9, .medium)).foregroundColor(p.accent))
            g.draw(q, at: CGPoint(x: m.point.x + kartL * 0.6 + 2, y: m.point.y - kartL * 0.45), anchor: .center)
        case .idle:
            g.stroke(kartPath(at: m.point, angle: m.angle, length: kartL - 1, width: kartW - 1), with: .color(p.text3), lineWidth: DS.Stroke.line)
        case .error:
            let s = kartW
            g.stroke(Path(CGRect(x: m.point.x - s / 2, y: m.point.y - s / 2, width: s, height: s)), with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            let r = kartW * 0.6
            var check = Path()
            check.move(to: CGPoint(x: m.point.x - r, y: m.point.y))
            check.addLine(to: CGPoint(x: m.point.x - r * 0.25, y: m.point.y + r * 0.75))
            check.addLine(to: CGPoint(x: m.point.x + r, y: m.point.y - r * 0.8))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round))
        }
        if k.id == hovered {
            let rr = kartL / 2 + 5
            g.stroke(Path(ellipseIn: CGRect(x: m.point.x - rr, y: m.point.y - rr, width: 2 * rr, height: 2 * rr)),
                     with: .color(p.text), lineWidth: DS.Stroke.emphasis)
        }
    }

    private func workingArc(_ g: GraphicsContext, at pt: CGPoint, phase: Double) {
        var arc = Path()
        let a = Angle.radians(phase * 2 * .pi)
        arc.addArc(center: pt, radius: kartL / 2 + 2.5, startAngle: a, endAngle: a + .degrees(100), clockwise: false)
        g.stroke(arc, with: .color(DS.status(.working)), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .butt))
    }

    private func drawBoxLabel(_ g: GraphicsContext, _ s: String, _ rect: CGRect) {
        let color: Color = s == "PIT" ? p.text3 : p.text3
        let t = g.resolve(Text(s).font(DS.Typeface.micro).tracking(0.7).foregroundColor(color))
        g.draw(t, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
        let lineY = rect.maxY
        var underline = Path()
        underline.move(to: CGPoint(x: rect.minX + 4, y: lineY))
        underline.addLine(to: CGPoint(x: rect.maxX - 4, y: lineY))
        g.stroke(underline, with: .color(p.line), style: StrokeStyle(lineWidth: DS.Stroke.line, dash: s == "PIT" ? [3, 3] : []))
    }

    private func overflow(_ g: GraphicsContext, _ s: String, at pt: CGPoint, color: Color) {
        let t = g.resolve(Text(s).font(DS.Typeface.micro).foregroundColor(color))
        g.draw(t, at: pt, anchor: .trailing)
    }

    private func hitTarget(_ id: String, at pt: CGPoint, byId: [String: ModeDroid]) -> some View {
        Color.clear
            .frame(width: kartL + 6, height: kartL + 6)
            .contentShape(Circle())
            .help(byId[id].map { "\($0.title) · \($0.status.label)" } ?? "")
            .onHover { inside in
                if inside { hovered = id; ctx.focus(id) } else if hovered == id { hovered = nil }
            }
            .onTapGesture { ctx.open(id) }
            .position(pt)
    }

    // MARK: Chrome

    private func count(_ race: [KartLayout.Kart], _ s: ModeStatus) -> Int { race.filter { $0.status == s }.count }

    private func header(_ race: [KartLayout.Kart]) -> some View {
        let pit = count(race, .waiting)
        let racing = count(race, .working) + count(race, .idle)
        return HStack(spacing: 10) {
            Text("Kart").dsLabel(p.text2).lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            if pit > 0 {
                Text("PIT \(pit)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.accent).lineLimit(1).fixedSize()
            }
            if sc != .compact {
                Text("RACING \(racing)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).lineLimit(1).fixedSize()
            }
            Text("FIN \(count(race, .done))").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.top, small ? 6 : 10)
        .frame(width: W, alignment: .leading)
    }

    private func kartIcon(_ k: KartLayout.Kart) -> some View {
        Canvas { g, size in
            let m = Mark(kart: k, point: CGPoint(x: size.width / 2, y: size.height / 2),
                         angle: k.status == .waiting ? KartLayout.spin(k.id) : 0)
            drawKart(g, m)
        }
        .frame(width: 22, height: 14)
    }

    private func ticks(_ n: Int) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<KartLayout.steps, id: \.self) { i in
                Rectangle().fill(i < n ? p.text2 : Color.clear)
                    .overlay(Rectangle().strokeBorder(p.line, lineWidth: DS.Stroke.line))
                    .frame(width: 5, height: 5)
            }
        }
    }

    private func row(_ k: KartLayout.Kart) -> some View {
        HStack(spacing: 6) {
            Text(String(format: "P%-2d", k.position)).font(DS.Typeface.micro).foregroundStyle(p.text3).monospacedDigit().fixedSize()
            kartIcon(k)
            Text(k.title).font(DS.Typeface.micro).foregroundStyle(p.text2).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if sc != .column { ticks(k.ticks) }
            Text(KartLayout.statText(k)).font(DS.Typeface.micro).tracking(0.5)
                .foregroundStyle(k.status == .waiting ? p.accent : p.text3).monospacedDigit()
                .frame(width: 40, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .help("\(k.title) · \(k.status.label)")
        .onHover { inside in if inside { hovered = k.id; ctx.focus(k.id) } else if hovered == k.id { hovered = nil } }
        .onTapGesture { ctx.open(k.id) }
    }

    private func standings(_ race: [KartLayout.Kart], maxRows: Int) -> some View {
        // Needs-you rows first, then the live race, then finishers; positions stay as raced.
        let rank: (KartLayout.Kart) -> Int = { k in k.status == .waiting ? 0 : (k.status == .done ? 2 : 1) }
        let ordered = race.enumerated().sorted { a, b in
            rank(a.element) != rank(b.element) ? rank(a.element) < rank(b.element) : a.offset < b.offset
        }.map(\.element)
        let shown = Array(ordered.prefix(maxRows))
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("STANDINGS").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3)
                Spacer()
                if sc != .column { Text("ITEMS").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3) }
            }
            .padding(.bottom, 6)
            Rectangle().fill(p.line).frame(height: DS.Stroke.line)
            ForEach(shown) { k in
                row(k).padding(.vertical, sc == .column ? 4 : 5)
                    .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: DS.Stroke.hairline) }
            }
            if race.count > shown.count {
                Text("+\(race.count - shown.count) MORE").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).padding(.top, 5)
            }
        }
    }

    private func emptyLabel(_ s: String, at pt: CGPoint) -> some View {
        Text(s).dsLabel(p.text3)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(p.bg, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.line, lineWidth: DS.Stroke.line))
            .position(pt)
    }

    private func callout(_ d: ModeDroid, at pt: CGPoint) -> some View {
        let w: CGFloat = min(210, W - 16)
        let x = min(max(pt.x + 12, 8), W - w - 8)
        let y = pt.y + 56 > H ? max(pt.y - 52, 0) : pt.y + 12
        return VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(DS.Typeface.caption).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
            Text(d.status.label).dsLabel(d.status == .waiting ? p.accent : p.text3, size: 9).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(width: w, alignment: .leading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).strokeBorder(p.line, lineWidth: DS.Stroke.line))
        .offset(x: x, y: y)
        .allowsHitTesting(false)
    }

    // MARK: Strip

    /// A straight drag strip: start on the left, finish on the right, pit box before the start.
    private func strip(_ race: [KartLayout.Kart], byId: [String: ModeDroid]) -> some View {
        let pit = race.filter { $0.status == .waiting }
        let top3 = race.prefix(3)
        let pitShown = min(pit.count, 5)
        return HStack(spacing: 12) {
            Text("Kart").dsLabel(p.text2).lineLimit(1).fixedSize()
            HStack(spacing: 4) {
                Text("PIT").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(pit.isEmpty ? p.text3 : p.accent)
                ForEach(pit.prefix(pitShown)) { k in kartIcon(k).frame(width: 16) }
                if pit.count > pitShown {
                    Text("+\(pit.count - pitShown)").font(DS.Typeface.micro).foregroundStyle(p.accent).monospacedDigit()
                }
            }
            .fixedSize()
            GeometryReader { geo in
                let lw = geo.size.width
                let onTrack = race.filter { k in
                    switch k.place { case .track, .crashed: return true; default: return false }
                }
                let lanes = KartLayout.assignLanes(onTrack.map { ($0.id, $0.lap) }, kartLength: Double((kartL + 2) / max(lw, 1)))
                let pts: [(KartLayout.Kart, CGPoint)] = onTrack.map { k in
                    let a = lanes[k.id] ?? (k.lap, 0)
                    let y = k.status == .error ? geo.size.height / 2 + trackW / 2 + kartW / 2 + 2 : geo.size.height / 2 + CGFloat(a.1) * lanePitch
                    return (k, CGPoint(x: 4 + CGFloat(max(a.0, 0)) * (lw - 8), y: y))
                }
                ZStack(alignment: .topLeading) {
                    Canvas { g, size in
                        var edges = Path()
                        let half = trackW / 2
                        edges.move(to: CGPoint(x: 0, y: size.height / 2 - half)); edges.addLine(to: CGPoint(x: size.width, y: size.height / 2 - half))
                        edges.move(to: CGPoint(x: 0, y: size.height / 2 + half)); edges.addLine(to: CGPoint(x: size.width, y: size.height / 2 + half))
                        g.stroke(edges, with: .color(p.lineStrong), lineWidth: DS.Stroke.line)
                        let sq = trackW / 6
                        for row in 0..<6 {
                            for col in 0..<2 where (row + col) % 2 == 0 {
                                g.fill(Path(CGRect(x: size.width - 2 * sq + CGFloat(col) * sq, y: size.height / 2 - half + CGFloat(row) * sq,
                                                   width: sq, height: sq)), with: .color(p.text3))
                            }
                        }
                        for (k, pt) in pts { drawKart(g, Mark(kart: k, point: pt, angle: k.status == .error ? 0.6 : 0)) }
                    }
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                        Canvas { g, _ in
                            let phase = ctx.reduceMotion ? 0.125
                                : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: DS.Motion.workingArcPeriod)
                                    / DS.Motion.workingArcPeriod
                            for (k, pt) in pts where k.status == .working { workingArc(g, at: pt, phase: phase) }
                        }
                    }
                    .allowsHitTesting(false)
                    ForEach(pts, id: \.0.id) { k, pt in hitTarget(k.id, at: pt, byId: byId) }
                }
            }
            .frame(minWidth: 120)
            HStack(spacing: 10) {
                if race.isEmpty {
                    Text("NO KARTS ON TRACK").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3)
                }
                ForEach(Array(top3)) { k in
                    HStack(spacing: 4) {
                        Text("P\(k.position)").font(DS.Typeface.micro).foregroundStyle(p.text3)
                        Text(k.title.count > 12 ? String(k.title.prefix(11)) + "…" : k.title)
                            .font(DS.Typeface.micro).foregroundStyle(p.text2).lineLimit(1)
                        Text(KartLayout.statText(k)).font(DS.Typeface.micro)
                            .foregroundStyle(k.status == .waiting ? p.accent : p.text3).monospacedDigit()
                    }
                    .fixedSize()
                }
            }
            .fixedSize()
        }
        .padding(.leading, 12)
        .padding(.trailing, 70)
        .frame(width: W, height: H, alignment: .leading)
        .clipped()
    }
}

#Preview("Kart · strip") { KartView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Kart · column") { KartView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Kart · compact") { KartView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Kart · regular") { KartView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Kart · large") { KartView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Kart · 60") { KartView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Kart · empty") { KartView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
