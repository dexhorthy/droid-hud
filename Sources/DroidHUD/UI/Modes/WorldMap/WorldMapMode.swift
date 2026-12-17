import DroidHUDCore
import SwiftUI

enum WorldMapMode {
    static let descriptor = ModeDescriptor(
        id: "world-map", name: "World Map", blurb: "A dotted world map with one pin per machine and its droids around it.",
        symbol: "globe", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(WorldMapView(ctx: $0)) })
}

struct WorldMapView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var p: DS.Palette { ctx.palette }
    private var sc: HUDSizeClass { ctx.sizeClass }
    private var showsChrome: Bool { sc == .regular || sc == .large }
    private var markR: CGFloat { sc == .large ? 3 : 2.5 }

    /// Where the map goes; the rest of the window holds the header, the machine list or the legend.
    private var mapArea: CGRect {
        let w = ctx.size.width, h = ctx.size.height
        switch sc {
        case .strip: return CGRect(x: 8, y: 6, width: min(w * 0.3, (h - 12) * CGFloat(WorldMapLayout.aspect)), height: h - 12)
        case .column: return CGRect(x: 8, y: 32, width: w - 16, height: (w - 16) / CGFloat(WorldMapLayout.aspect))
        case .compact: return CGRect(x: 8, y: 26, width: w - 16, height: h - 26 - 8)
        case .regular: return CGRect(x: 12, y: 40, width: w - 24, height: min(h * 0.45, (w - 24) / CGFloat(WorldMapLayout.aspect) + 8))
        case .large: return CGRect(x: 16, y: 44, width: w - 32, height: h - 44 - 28 - 12)
        }
    }

    var body: some View {
        let map = WorldMapLayout.mapRect(fitting: mapArea)
        let pins = WorldMapLayout.pins(for: ctx.droids, in: map, markPitch: markR * 2 + 2)
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let homeless = ctx.droids.filter { ($0.machine ?? "").isEmpty }

        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Canvas { g, _ in drawMap(g, map: map) ; drawPins(g, pins, byId: byId, map: map, labels: sc == .large || sc == .regular) }
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                    Canvas { g, _ in
                        let phase = ctx.reduceMotion ? 0.125
                            : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: DS.Motion.workingArcPeriod)
                                / DS.Motion.workingArcPeriod
                        for pin in pins {
                            for (id, pt) in zip(pin.droidIDs, pin.marks) where byId[id]?.status == .working {
                                WorldMapGlyph.workingArc(g, at: pt, r: markR, phase: phase, palette: p)
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
                ForEach(pins, id: \.machine) { pin in
                    ForEach(Array(zip(pin.droidIDs, pin.marks)), id: \.0) { id, pt in
                        hitTarget(id: id, at: pt, byId: byId)
                    }
                }
            }

            if !ctx.droids.isEmpty && pins.isEmpty && homeless.isEmpty == false && sc != .strip {
                emptyLabel("NO MACHINES REPORTED", at: CGPoint(x: map.midX, y: map.midY))
            }
            if ctx.droids.isEmpty {
                emptyLabel(sc == .strip ? "NO MACHINES" : "NO MACHINES ONLINE", at: CGPoint(x: map.midX, y: map.midY))
            }
            if sc != .strip { header(pins: pins) }
            switch sc {
            case .strip: stripChips(pins, homeless: homeless, byId: byId, x: mapArea.maxX + 12)
            case .column, .regular:
                if !ctx.droids.isEmpty { machineList(pins, homeless: homeless, byId: byId, top: mapArea.maxY + 8) }
            case .large: legend(homeless: homeless.count)
            case .compact: EmptyView()
            }
            if let id = hovered, let d = byId[id] { callout(d, pins: pins) }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Map

    private func drawMap(_ g: GraphicsContext, map: CGRect) {
        let dotR: CGFloat = sc == .large ? 1.1 : 0.9
        var dots = Path()
        for d in WorldMapLayout.landDots(in: map, minPitch: sc == .strip ? 3 : 5) {
            dots.addEllipse(in: CGRect(x: d.x - dotR, y: d.y - dotR, width: dotR * 2, height: dotR * 2))
        }
        g.fill(dots, with: .color(p.faint))
        if sc == .large || sc == .regular {
            // Equator and the tropics as hairlines.
            for lat in [0.0] {
                let y = WorldMapLayout.project(lat: lat, lon: 0, in: map).y
                var line = Path()
                line.move(to: CGPoint(x: map.minX, y: y)); line.addLine(to: CGPoint(x: map.maxX, y: y))
                g.stroke(line, with: .color(p.line), style: StrokeStyle(lineWidth: DS.Stroke.hairline))
            }
        }
    }

    private func drawPins(_ g: GraphicsContext, _ pins: [WorldMapLayout.Pin], byId: [String: ModeDroid], map: CGRect, labels: Bool) {
        var placedLabels: [CGRect] = []
        for pin in pins {
            // The pin: a 1pt square on a short stem, Factory diagram style.
            let a = pin.anchor
            let head = CGRect(x: a.x - 2.5, y: a.y - 2.5, width: 5, height: 5)
            g.fill(Path(head), with: .color(p.bg))
            g.stroke(Path(head), with: .color(p.text2), lineWidth: DS.Stroke.line)
            for (id, pt) in zip(pin.droidIDs, pin.marks) {
                guard let d = byId[id] else { continue }
                WorldMapGlyph.draw(g, d.status, at: pt, r: markR, palette: p)
                if id == hovered {
                    let rr = markR + 5
                    g.stroke(Path(ellipseIn: CGRect(x: pt.x - rr, y: pt.y - rr, width: 2 * rr, height: 2 * rr)),
                             with: .color(p.text), lineWidth: DS.Stroke.emphasis)
                }
            }
            guard labels else { continue }
            let extent = pin.marks.map { hypot($0.x - a.x, $0.y - a.y) }.max() ?? 0
            var t = Text(pin.machine.uppercased()).font(p.mono(9)).tracking(0.7).foregroundColor(p.text2)
                + Text(" · \(pin.droidIDs.count)").font(p.mono(9)).foregroundColor(p.text3)
            if pin.waiting > 0 { t = t + Text(" · \(pin.waiting) WAITING").font(p.mono(9)).foregroundColor(p.accent) }
            let code = Text(pin.site.code).font(p.mono(9)).tracking(0.7).foregroundColor(p.text3)
            let r1 = g.resolve(t), r2 = g.resolve(code)
            let s1 = r1.measure(in: CGSize(width: 220, height: 12)), s2 = r2.measure(in: CGSize(width: 220, height: 12))
            let w = max(s1.width, s2.width), h = s1.height + s2.height + 1
            // Try right, left, below, above; take the first spot that doesn't hit another label.
            let gap = extent + 10
            let candidates = [CGPoint(x: a.x + gap, y: a.y - h / 2), CGPoint(x: a.x - gap - w, y: a.y - h / 2),
                              CGPoint(x: a.x - w / 2, y: a.y + gap), CGPoint(x: a.x - w / 2, y: a.y - gap - h)]
            let bounds = CGRect(origin: .zero, size: ctx.size).insetBy(dx: 4, dy: 4)
            guard let o = candidates.first(where: { c in
                let r = CGRect(x: c.x, y: c.y, width: w, height: h)
                return bounds.contains(r) && !placedLabels.contains { $0.intersects(r.insetBy(dx: -4, dy: -2)) }
            }) else { continue }
            let rect = CGRect(x: o.x, y: o.y, width: w, height: h)
            placedLabels.append(rect)
            // 1pt leader from the cluster edge to the label.
            var leader = Path()
            let end = CGPoint(x: min(max(a.x, rect.minX), rect.maxX), y: min(max(a.y, rect.minY), rect.maxY))
            let dx = end.x - a.x, dy = end.y - a.y, len = max(hypot(dx, dy), 0.01)
            leader.move(to: CGPoint(x: a.x + dx / len * (extent + 4), y: a.y + dy / len * (extent + 4)))
            leader.addLine(to: CGPoint(x: end.x - dx / len * 3, y: end.y - dy / len * 3))
            g.stroke(leader, with: .color(p.line), lineWidth: DS.Stroke.line)
            g.draw(r1, in: CGRect(x: o.x, y: o.y, width: s1.width, height: s1.height))
            g.draw(r2, in: CGRect(x: o.x, y: o.y + s1.height + 1, width: s2.width, height: s2.height))
        }
    }

    private func hitTarget(id: String, at pt: CGPoint, byId: [String: ModeDroid]) -> some View {
        Color.clear
            .frame(width: markR * 2 + 4, height: markR * 2 + 4)
            .contentShape(Circle())
            .help(byId[id].map { "\($0.title) · \($0.status.label)" } ?? "")
            .onHover { inside in
                if inside { hovered = id; ctx.focus(id) } else if hovered == id { hovered = nil }
            }
            .onTapGesture { ctx.open(id) }
            .position(pt)
    }

    // MARK: Chrome

    private func machines(_ n: Int) -> String { "\(n) \(n == 1 ? "MACHINE" : "MACHINES")" }

    private func emptyLabel(_ s: String, at pt: CGPoint) -> some View {
        Text(s).dsLabel(p.text3, in: p)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(p.bg, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.line, lineWidth: DS.Stroke.line))
            .position(pt)
    }

    private func header(pins: [WorldMapLayout.Pin]) -> some View {
        HStack(spacing: 8) {
            Text("World map").dsLabel(p.text2, in: p).lineLimit(1)
            Spacer(minLength: 4)
            if sc != .column {
                Text(sc == .compact ? machines(pins.count) : machines(pins.count) + " · \(ctx.droids.count) \(ctx.droids.count == 1 ? "DROID" : "DROIDS")")
                    .font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3).monospacedDigit().lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, showsChrome ? 12 : 8)
        .frame(width: ctx.size.width, alignment: .leading)
    }

    private func droidDots(_ ids: [String], byId: [String: ModeDroid], max n: Int) -> some View {
        HStack(spacing: 3) {
            ForEach(ids.prefix(n), id: \.self) { id in
                if let d = byId[id] {
                    Canvas { g, size in WorldMapGlyph.draw(g, d.status, at: CGPoint(x: size.width / 2, y: size.height / 2), r: 3, palette: p) }
                        .frame(width: 12, height: 12)
                        .contentShape(Rectangle())
                        .help("\(d.title) · \(d.status.label)")
                        .onHover { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
                        .onTapGesture { ctx.open(id) }
                }
            }
            if ids.count > n {
                Text("+\(ids.count - n)").font(p.mono(9)).foregroundStyle(p.text3).monospacedDigit()
            }
        }
    }

    private func machineList(_ pins: [WorldMapLayout.Pin], homeless: [ModeDroid], byId: [String: ModeDroid], top: CGFloat) -> some View {
        let rows: [(name: String, code: String, ids: [String])] =
            pins.map { ($0.machine, $0.site.code, $0.droidIDs) }
            + (homeless.isEmpty ? [] : [("No machine", "—", homeless.map(\.id))])
        let narrow = sc == .column
        let maxDots = narrow ? 8 : 14
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(p.line).frame(height: DS.Stroke.line)
            ForEach(rows, id: \.name) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Rectangle().strokeBorder(p.text2, lineWidth: DS.Stroke.line).frame(width: 6, height: 6)
                        Text(row.name.uppercased()).font(p.mono(9)).tracking(0.7).foregroundStyle(p.text2).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(row.code).font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3).lineLimit(1)
                    }
                    droidDots(row.ids, byId: byId, max: maxDots).padding(.leading, 12)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: DS.Stroke.hairline) }
            }
        }
        .frame(width: ctx.size.width, alignment: .leading)
        .offset(y: top)
    }

    private func stripChips(_ pins: [WorldMapLayout.Pin], homeless: [ModeDroid], byId: [String: ModeDroid], x: CGFloat) -> some View {
        HStack(spacing: 16) {
            ForEach(pins, id: \.machine) { pin in
                HStack(spacing: 6) {
                    Rectangle().strokeBorder(p.text2, lineWidth: DS.Stroke.line).frame(width: 6, height: 6)
                    Text(pin.machine.uppercased()).font(p.mono(9)).tracking(0.7).foregroundStyle(p.text2).lineLimit(1)
                    droidDots(pin.droidIDs, byId: byId, max: 6)
                }
                .fixedSize()
            }
            if !homeless.isEmpty {
                Text("NO MACHINE · \(homeless.count)").font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3)
                    .fixedSize()
            }
        }
        .frame(width: max(ctx.size.width - x - 8, 0), height: ctx.size.height, alignment: .leading)
        .clipped()
        .offset(x: x)
    }

    private func legend(homeless: Int) -> some View {
        HStack(spacing: 12) {
            ForEach([ModeStatus.waiting, .working, .idle, .error, .done], id: \.self) { s in
                HStack(spacing: 5) {
                    Canvas { g, size in WorldMapGlyph.draw(g, s, at: CGPoint(x: size.width / 2, y: size.height / 2), r: 3, palette: p) }
                        .frame(width: 12, height: 12)
                    Text(s.label).font(p.mono(9)).tracking(0.7).textCase(.uppercase).foregroundStyle(p.text3).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if homeless > 0 {
                Text("NO MACHINE · \(homeless)").font(p.mono(9)).tracking(0.7).foregroundStyle(p.text3).lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: ctx.size.width, height: 28, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(p.line).frame(height: DS.Stroke.line) }
        .offset(y: ctx.size.height - 28)
    }

    private func callout(_ d: ModeDroid, pins: [WorldMapLayout.Pin]) -> some View {
        let pt = pins.lazy.compactMap { pin in pin.droidIDs.firstIndex(of: d.id).map { pin.marks[$0] } }.first
            ?? CGPoint(x: ctx.size.width / 2, y: ctx.size.height / 2)
        let w: CGFloat = min(210, ctx.size.width - 16)
        let x = min(max(pt.x + 12, 8), ctx.size.width - w - 8)
        let y = sc == .strip ? 4 : (pt.y + 56 > ctx.size.height ? max(pt.y - 52, 0) : pt.y + 12)
        return VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(p.sans(11)).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
            Text("\(d.status.label) · \(d.machine ?? "no machine")")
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
enum WorldMapGlyph {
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

#Preview("World Map · strip") { WorldMapView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("World Map · column") { WorldMapView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("World Map · compact") { WorldMapView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("World Map · regular") { WorldMapView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("World Map · large") { WorldMapView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("World Map · 60") { WorldMapView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("World Map · empty") { WorldMapView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
