import DroidHUDCore
import SwiftUI

enum ConveyorMode {
    static let descriptor = ModeDescriptor(
        id: "conveyor", name: "Conveyor",
        blurb: "A factory floor: droids ride one belt from intake through assembly to shipping.",
        symbol: "shippingbox", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(ConveyorView(ctx: $0)) })
}

struct ConveyorView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var narrow: Bool { ctx.sizeClass == .compact || ctx.sizeClass == .column }
    private var padding: CGFloat {
        switch ctx.sizeClass {
        case .strip: return DS.space(1)
        case .compact, .column: return DS.space(2)
        case .regular, .large: return DS.space(3)
        }
    }

    /// Droids per station, each station in flow order (least progress first).
    private var byStation: [[ModeDroid]] {
        ConveyorLayout.stations.map { s in
            ctx.droids.filter { $0.status == s }.sorted { ($0.progress ?? 0) < ($1.progress ?? 0) }
        }
    }

    var body: some View {
        let groups = byStation
        Group {
            if isStrip {
                HStack(spacing: DS.space(3)) {
                    Text("Floor").dsLabel(pal.text2, in: pal)
                    floor(groups)
                    summary(groups).frame(width: 170, alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header(groups)
                    floor(groups)
                }
            }
        }
        .padding(.horizontal, isStrip ? DS.space(3) : padding)
        .padding(.vertical, padding)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }

    private func header(_ groups: [[ModeDroid]]) -> some View {
        HStack(spacing: DS.space(2)) {
            if let d = ctx.droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: DS.space(1))
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            } else {
                Text(narrow ? "Floor" : "Factory floor").dsLabel(pal.text2, in: pal).lineLimit(1)
                Spacer(minLength: DS.space(1))
                summary(groups)
            }
        }
        .frame(height: 16)
    }

    private func summary(_ groups: [[ModeDroid]]) -> some View {
        let shipped = groups[4].count, waiting = groups[2].count
        return HStack(spacing: DS.space(2)) {
            if isStrip, let d = ctx.droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.mono(10)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
            } else {
                Text(narrow ? "\(shipped)/\(ctx.droids.count)" : "\(shipped)/\(ctx.droids.count) shipped")
                    .dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
                if waiting > 0 {
                    Text(narrow ? "\(waiting) need" : "\(waiting) need you").dsLabel(pal.accent, size: 9, in: pal).monospacedDigit()
                }
            }
        }
        .lineLimit(1)
    }

    private func floor(_ groups: [[ModeDroid]]) -> some View {
        GeometryReader { geo in
            let layout = ConveyorLayout.layout(counts: groups.map(\.count), in: geo.size, strip: isStrip)
            let animate = !ctx.reduceMotion && !groups[1].isEmpty
            let crates: [(ModeDroid, CGPoint)] = zip(groups, layout.belts).flatMap { g, b in Array(zip(g, b.crates)) }
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animate)) { tl in
                    Canvas { g, size in
                        draw(in: &g, size: size, layout: layout, crates: crates,
                             time: animate ? tl.date.timeIntervalSinceReferenceDate : 0)
                    }
                }
                ForEach(crates, id: \.0.id) { d, p in
                    let s = max(layout.crateSize + 4, 12)
                    Color.clear
                        .frame(width: s, height: s)
                        .contentShape(Rectangle())
                        .position(p)
                        .onTapGesture { ctx.open(d.id) }
                        .onHover { inside in
                            if inside { hovered = d.id; ctx.focus(d.id) } else if hovered == d.id { hovered = nil }
                        }
                        .help("\(d.title) · \(d.status.label)")
                }
                if ctx.droids.isEmpty && !isStrip {
                    Text("Floor is quiet").dsLabel(pal.text2, in: pal)
                        .padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1))
                        .background(pal.bg)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }
        }
    }

    private func draw(in g: inout GraphicsContext, size: CGSize, layout: ConveyorLayout.Layout,
                      crates: [(ModeDroid, CGPoint)], time: Double) {
        let s = layout.crateSize
        let half = s / 2 + 3
        // Belts: two edge lines, with hairline rollers between them.
        var edges = Path(), rollers = Path()
        for b in layout.belts {
            let minX = min(b.start.x, b.end.x), maxX = max(b.start.x, b.end.x)
            edges.move(to: CGPoint(x: minX, y: b.start.y - half)); edges.addLine(to: CGPoint(x: maxX, y: b.start.y - half))
            edges.move(to: CGPoint(x: minX, y: b.start.y + half)); edges.addLine(to: CGPoint(x: maxX, y: b.start.y + half))
            var x = minX + 4
            while x < maxX - 2 {
                rollers.move(to: CGPoint(x: x, y: b.start.y - half)); rollers.addLine(to: CGPoint(x: x, y: b.start.y + half))
                x += 8
            }
        }
        // Turns: a vertical run of belt joining one row to the next.
        for (a, b) in layout.turns {
            edges.move(to: CGPoint(x: a.x - half, y: a.y - half))
            edges.addLine(to: CGPoint(x: a.x - half, y: b.y + half))
            edges.move(to: CGPoint(x: a.x + half, y: a.y - half))
            edges.addLine(to: CGPoint(x: a.x + half, y: b.y + half))
        }
        g.stroke(rollers, with: .color(pal.line), lineWidth: 0.5)
        g.stroke(edges, with: .color(pal.lineStrong), lineWidth: 1)

        // Station gates (strip) or labels (rows).
        for (i, b) in layout.belts.enumerated() {
            let n = crates.filter { $0.0.status == b.station }.count
            let name = ConveyorLayout.stationName(b.station).uppercased()
            let color = b.station == .waiting && n > 0 ? pal.accent : pal.faint
            if isStrip {
                if i > 0 {
                    var gate = Path()
                    gate.move(to: CGPoint(x: b.start.x, y: b.start.y - half - 4))
                    gate.addLine(to: CGPoint(x: b.start.x, y: b.start.y + half + 4))
                    g.stroke(gate, with: .color(pal.faint), lineWidth: 1)
                }
                let width = abs(b.end.x - b.start.x)
                if width > CGFloat(name.count) * 5 + 8 {
                    g.draw(Text(name).font(pal.mono(8)).foregroundColor(color),
                           at: CGPoint(x: b.start.x + 4, y: 0), anchor: .topLeading)
                }
            } else {
                let label = Text("0\(i + 1) \(name)").font(pal.mono(9)).foregroundColor(color)
                    + Text("  \(n)").font(pal.mono(9)).foregroundColor(pal.text2)
                g.draw(label, at: b.label, anchor: .topLeading)
                // Flow chevron at the belt's start.
                let dir: CGFloat = b.end.x > b.start.x ? 1 : -1
                var chev = Path()
                let c = CGPoint(x: b.start.x + dir * 4, y: b.start.y)
                chev.move(to: CGPoint(x: c.x - dir * 2, y: c.y - 2))
                chev.addLine(to: CGPoint(x: c.x + dir * 1, y: c.y))
                chev.addLine(to: CGPoint(x: c.x - dir * 2, y: c.y + 2))
                g.stroke(chev, with: .color(pal.text2), lineWidth: 1)
            }
        }

        // Crates.
        for (d, p) in crates {
            let rect = CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)
            let box = Path(roundedRect: rect, cornerRadius: min(2, s / 4))
            let isHovered = d.id == hovered
            g.fill(box, with: .color(pal.surface))
            g.stroke(box, with: .color(isHovered ? pal.text : pal.lineStrong), lineWidth: isHovered ? 1.5 : 1)
            if s >= 9 {
                // Tape across the lid, so it reads as a box.
                var tape = Path()
                tape.move(to: CGPoint(x: rect.minX, y: rect.minY + s * 0.28))
                tape.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + s * 0.28))
                g.stroke(tape, with: .color(pal.line), lineWidth: 0.5)
            }
            Self.glyph(d.status, in: &g, at: CGPoint(x: p.x, y: p.y + (s >= 9 ? s * 0.1 : 0)),
                       radius: max(min(s * 0.17, 3), 1.3), time: time, pal: pal)
            if d.status == .working, let pr = d.progress, s >= 8 {
                let bar = CGRect(x: rect.minX, y: rect.maxY + 4, width: s, height: 2)
                g.fill(Path(bar), with: .color(pal.line))
                g.fill(Path(CGRect(x: bar.minX, y: bar.minY, width: s * CGFloat(min(max(pr, 0), 1)), height: 2)),
                       with: .color(pal.status(.working)))
            }
        }
        // Hovered crate's name, above everything.
        if !isStrip, let (d, p) = crates.first(where: { $0.0.id == hovered }) {
            let fit = Int((size.width - 8) / 5.5)
            let text = Text(Self.short(d.title, max: min(32, fit))).font(pal.mono(9)).foregroundColor(pal.text)
            let leftHalf = p.x < size.width / 2
            g.draw(text, at: CGPoint(x: leftHalf ? p.x - s / 2 : p.x + s / 2, y: p.y - s / 2 - 6),
                   anchor: leftHalf ? .bottomLeading : .bottomTrailing)
        }
    }

    static func short(_ s: String, max n: Int) -> String { s.count <= n ? s : String(s.prefix(max(n - 1, 1))) + "…" }

    /// Status glyphs from the design language; they read without colour.
    static func glyph(_ s: ModeStatus, in g: inout GraphicsContext, at c: CGPoint, radius r: CGFloat, time: Double, pal: DS.Palette) {
        let dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        let color = pal.status(s)
        switch s {
        case .working:
            g.fill(dot, with: .color(color))
            let start = Angle.degrees(time / DS.Motion.workingArcPeriod * 360)
            var arc = Path()
            arc.addArc(center: c, radius: r * 1.9, startAngle: start, endAngle: start + .degrees(110), clockwise: false)
            g.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: 1, lineCap: .butt))
        case .waiting:
            g.fill(dot, with: .color(color))
            let ring = r * 1.7
            g.stroke(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: 2 * ring, height: 2 * ring)),
                     with: .color(color), lineWidth: 1)
        case .idle:
            g.stroke(dot, with: .color(color), lineWidth: 1)
        case .error:
            g.fill(Path(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: c.x - r * 1.1, y: c.y))
            check.addLine(to: CGPoint(x: c.x - r * 0.3, y: c.y + r * 0.8))
            check.addLine(to: CGPoint(x: c.x + r * 1.2, y: c.y - r * 0.9))
            g.stroke(check, with: .color(color), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
        }
    }
}

#Preview("Conveyor · strip") { ConveyorView(ctx: .demo(.strip)) }
#Preview("Conveyor · column") { ConveyorView(ctx: .demo(.column)) }
#Preview("Conveyor · compact") { ConveyorView(ctx: .demo(.compact)) }
#Preview("Conveyor · regular") { ConveyorView(ctx: .demo(.regular)) }
#Preview("Conveyor · large") { ConveyorView(ctx: .demo(.large)) }
#Preview("Conveyor · 60") { ConveyorView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))) }
#Preview("Conveyor · empty") { ConveyorView(ctx: .demo(.regular, droids: [])) }
