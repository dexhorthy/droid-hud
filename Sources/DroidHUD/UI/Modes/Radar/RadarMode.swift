import DroidHUDCore
import SwiftUI

enum RadarMode {
    static let descriptor = ModeDescriptor(
        id: "radar", name: "Radar", blurb: "A rotating sweep; distance from the centre is time since activity.",
        symbol: "dot.radiowaves.left.and.right", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(RadarView(ctx: $0)) })

    /// One sweep revolution, in seconds (the design language asks for 6s or longer).
    static let period: TimeInterval = 6
}

struct RadarView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?

    private var picture: RadarPicture {
        RadarLayout.picture(ctx.droids.map {
            RadarContact(id: $0.id, group: $0.workstream, lastActivity: $0.lastActivity, startedAt: $0.startedAt)
        }, now: ctx.now)
    }

    private var byId: [String: ModeDroid] { Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        let pic = picture
        Group {
            switch ctx.sizeClass {
            case .strip: RadarStrip(ctx: ctx, picture: pic, hovered: $hovered)
            case .column:
                VStack(spacing: 0) {
                    RadarScope(ctx: ctx, picture: pic, hovered: $hovered, labels: false)
                        .frame(height: min(ctx.size.width, ctx.size.height * 0.45))
                    hairline
                    RadarContactList(ctx: ctx, picture: pic, hovered: $hovered)
                }
            case .compact:
                ZStack(alignment: .topLeading) {
                    RadarScope(ctx: ctx, picture: pic, hovered: $hovered, labels: false)
                    RadarReadout(droid: hovered.flatMap { byId[$0] }, plot: pic.plots.first { $0.id == hovered }, ctx: ctx, compact: true)
                        .padding(DS.space(2))
                }
            case .regular:
                VStack(spacing: 0) {
                    RadarScope(ctx: ctx, picture: pic, hovered: $hovered, labels: true)
                    hairline
                    RadarReadout(droid: (hovered ?? mostUrgent).flatMap { byId[$0] },
                                 plot: pic.plots.first { $0.id == (hovered ?? mostUrgent) }, ctx: ctx, compact: false)
                        .padding(DS.space(3))
                }
            case .large:
                HStack(spacing: 0) {
                    RadarScope(ctx: ctx, picture: pic, hovered: $hovered, labels: true)
                    Rectangle().fill(pal.line).frame(width: DS.hairline)
                    VStack(spacing: 0) {
                        RadarReadout(droid: (hovered ?? mostUrgent).flatMap { byId[$0] },
                                     plot: pic.plots.first { $0.id == (hovered ?? mostUrgent) }, ctx: ctx, compact: false)
                            .padding(DS.space(3))
                        hairline
                        RadarContactList(ctx: ctx, picture: pic, hovered: $hovered)
                    }
                    .frame(width: min(280, ctx.size.width * 0.36))
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private var hairline: some View { Rectangle().fill(pal.line).frame(height: DS.hairline) }

    private var mostUrgent: String? {
        ctx.droids.min { ($0.status.urgency, $0.lastActivity.map { -$0.timeIntervalSince1970 } ?? 0) <
                         ($1.status.urgency, $1.lastActivity.map { -$0.timeIntervalSince1970 } ?? 0) }?.id
    }
}

// MARK: - Glyphs

/// Status marks that read without colour: filled dot (working), dot plus ring (needs you),
/// hollow circle (idle), outlined square (error), check (done).
enum RadarGlyph {
    static func draw(_ s: ModeStatus, at p: CGPoint, size r: CGFloat, opacity: Double, in g: GraphicsContext, palette pal: DS.Palette) {
        let c = pal.status(s).opacity(opacity)
        let box = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        switch s {
        case .working:
            g.fill(Path(ellipseIn: box), with: .color(c))
        case .waiting:
            g.fill(Path(ellipseIn: box), with: .color(c))
            g.stroke(Path(ellipseIn: box.insetBy(dx: -r * 0.7, dy: -r * 0.7)), with: .color(c), lineWidth: DS.Stroke.line)
        case .idle:
            g.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .error:
            g.stroke(Path(box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: box.minX, y: box.midY))
            check.addLine(to: CGPoint(x: box.minX + r * 0.8, y: box.maxY - r * 0.3))
            check.addLine(to: CGPoint(x: box.maxX, y: box.minY + r * 0.3))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Scope

struct RadarScope: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let picture: RadarPicture
    @Binding var hovered: String?
    let labels: Bool

    private func geometry(_ size: CGSize) -> (center: CGPoint, radius: CGFloat) {
        let pad: CGFloat = labels ? 28 : 12
        let r = max(10, min(size.width, size.height) / 2 - pad)
        return (CGPoint(x: size.width / 2, y: size.height / 2), r)
    }

    var body: some View {
        GeometryReader { geo in
            let (center, radius) = geometry(geo.size)
            let points = picture.plots.map {
                (id: $0.id, point: RadarLayout.point(bearing: $0.bearing, range: $0.range, center: center, radius: radius))
            }
            ZStack {
                Canvas { g, _ in drawFloor(g, center: center, radius: radius) }
                if ctx.reduceMotion {
                    Canvas { g, _ in drawLive(g, center: center, radius: radius, sweep: nil) }
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                        Canvas { g, _ in
                            drawLive(g, center: center, radius: radius,
                                     sweep: RadarLayout.sweepBearing(at: tl.date, period: RadarMode.period))
                        }
                    }
                }
                if ctx.droids.isEmpty {
                    Text("No contacts").dsLabel(pal.text2, in: pal).offset(y: radius * 0.35)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = RadarLayout.hitTest(points, at: p, tolerance: 10)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let id = RadarLayout.hitTest(points, at: v.location, tolerance: 10) { ctx.open(id) }
            })
            .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    private func drawFloor(_ g: GraphicsContext, center: CGPoint, radius: CGFloat) {
        let disc = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        g.fill(Path(ellipseIn: disc), with: .color(pal.sunken))
        let scale = picture.scale
        for (i, age) in scale.rings.enumerated() {
            let r = radius * CGFloat(scale.fraction(forAge: age))
            let isRim = i == scale.rings.count - 1
            g.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                     with: .color(pal.line), lineWidth: isRim ? DS.Stroke.line : DS.Stroke.hairline)
            if labels || isRim {
                g.draw(Text(RadarScale.label(age)).font(pal.mono(9)).foregroundColor(pal.faint),
                       at: CGPoint(x: center.x + 3, y: center.y - r + 2), anchor: .topLeading)
            }
        }
        // Inner clear zone and crosshair.
        let hub = radius * CGFloat(RadarScale.innerFraction)
        var cross = Path()
        cross.move(to: CGPoint(x: center.x - radius, y: center.y)); cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        cross.move(to: CGPoint(x: center.x, y: center.y - radius)); cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        g.stroke(cross, with: .color(pal.line.opacity(0.6)), lineWidth: DS.Stroke.hairline)
        g.stroke(Path(ellipseIn: CGRect(x: center.x - hub, y: center.y - hub, width: hub * 2, height: hub * 2)),
                 with: .color(pal.line), lineWidth: DS.Stroke.hairline)
        // Bearing ticks every 10°, longer every 30°.
        var ticks = Path()
        for d in stride(from: 0, to: 360, by: 10) {
            let a = Double(d) * .pi / 180
            let len: CGFloat = d % 30 == 0 ? 6 : 3
            ticks.move(to: RadarLayout.point(bearing: a, range: 1, center: center, radius: radius))
            ticks.addLine(to: RadarLayout.point(bearing: a, range: 1, center: center, radius: radius + len))
        }
        g.stroke(ticks, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
        // Sector dividers (one per workstream) and their names outside the rim.
        guard picture.sectors.count > 1 || labels else { return }
        var dividers = Path()
        for s in picture.sectors {
            let gapStart = s.start - (picture.sectors.count > 1 ? 0 : 0)
            dividers.move(to: RadarLayout.point(bearing: gapStart, range: RadarScale.innerFraction, center: center, radius: radius))
            dividers.addLine(to: RadarLayout.point(bearing: gapStart, range: 1, center: center, radius: radius))
        }
        if picture.sectors.count > 1 {
            g.stroke(dividers, with: .color(pal.line), style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: [2, 3]))
        }
        if labels {
            for s in picture.sectors {
                var p = RadarLayout.point(bearing: s.mid, range: 1, center: center, radius: radius + 16)
                let label = g.resolve(Text((s.name ?? "unassigned").uppercased()).font(pal.mono(9)).tracking(0.7)
                    .foregroundColor(pal.text2))
                let half = label.measure(in: CGSize(width: 400, height: 40)).width / 2 + 4
                p.x = min(max(p.x, half), center.x * 2 - half)
                g.draw(label, at: p, anchor: .center)
            }
        }
    }

    private func drawLive(_ g: GraphicsContext, center: CGPoint, radius: CGFloat, sweep: Double?) {
        if let sweep {
            // A 12° wedge at 4% ink behind a single 1pt beam line.
            let wedge = 12.0 * .pi / 180
            var w = Path()
            w.move(to: center)
            w.addArc(center: center, radius: radius, startAngle: .radians(sweep - wedge - .pi / 2),
                     endAngle: .radians(sweep - .pi / 2), clockwise: false)
            w.closeSubpath()
            g.fill(w, with: .color(pal.text.opacity(0.04)))
            var beam = Path()
            beam.move(to: center)
            beam.addLine(to: RadarLayout.point(bearing: sweep, range: 1, center: center, radius: radius))
            g.stroke(beam, with: .color(pal.text2), lineWidth: DS.Stroke.line)
        }
        let droids = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let dense = picture.plots.count > 24
        var labelPlan: [(text: GraphicsContext.ResolvedText, at: CGPoint, anchor: UnitPoint)] = []
        if labels {
            // Greedy placement, most urgent first: a label that would overlap one already placed is dropped.
            var taken: [CGRect] = []
            let ordered = picture.plots.sorted {
                (($0.id == hovered ? -1 : droids[$0.id]?.status.urgency ?? 9), $0.range) <
                (($1.id == hovered ? -1 : droids[$1.id]?.status.urgency ?? 9), $1.range)
            }
            for plot in ordered {
                guard let d = droids[plot.id], !dense || plot.id == hovered || d.status == .waiting else { continue }
                let p = RadarLayout.point(bearing: plot.bearing, range: plot.range, center: center, radius: radius)
                let t = g.resolve(Text("\(shortId(d.id)) · \(plot.age.map(RadarScale.label) ?? "—")")
                    .font(pal.mono(9)).foregroundColor(d.status == .waiting ? pal.accent : pal.text2))
                let sz = t.measure(in: CGSize(width: 300, height: 30))
                let preferRight = p.x <= center.x
                for right in [preferRight, !preferRight] {
                    let x = right ? p.x + 8 : p.x - 8 - sz.width
                    let rect = CGRect(x: x, y: p.y - sz.height / 2, width: sz.width, height: sz.height).insetBy(dx: -2, dy: -1)
                    if !taken.contains(where: { $0.intersects(rect) }) || plot.id == hovered {
                        taken.append(rect)
                        labelPlan.append((t, CGPoint(x: right ? p.x + 8 : p.x - 8, y: p.y), right ? .leading : .trailing))
                        break
                    }
                }
            }
        }
        for plot in picture.plots {
            guard let d = droids[plot.id] else { continue }
            let p = RadarLayout.point(bearing: plot.bearing, range: plot.range, center: center, radius: radius)
            var opacity = 1.0
            if let sweep {
                let dt = RadarLayout.sinceSwept(bearing: plot.bearing, sweep: sweep, period: RadarMode.period)
                opacity = RadarLayout.illumination(sinceSwept: dt, step: RadarMode.period / 6, floor: 0.5)
                if let ping = RadarLayout.entryPing(age: plot.age, sinceSwept: dt, period: RadarMode.period, duration: 0.6) {
                    let rr = 4 + 6 * CGFloat(ping)
                    g.stroke(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2)),
                             with: .color(pal.status(d.status).opacity(0.4 * (1 - ping))), lineWidth: DS.Stroke.line)
                }
            }
            // "Needs you" never dims: it's the one thing on the scope that must stay readable.
            if d.status == .waiting { opacity = 1 }
            RadarGlyph.draw(d.status, at: p, size: dense ? 2.5 : 3.5, opacity: opacity, in: g, palette: pal)
            if plot.id == hovered {
                g.stroke(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)),
                         with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
            }
        }
        for l in labelPlan { g.draw(l.text, at: l.at, anchor: l.anchor) }
    }
}

func shortId(_ id: String) -> String {
    let tail = id.split(separator: "-").last.map(String.init) ?? id
    return "D-" + String(tail.suffix(3)).uppercased()
}

// MARK: - Readout and list

struct RadarReadout: View {
    @Environment(\.modePalette) private var pal
    let droid: ModeDroid?
    let plot: RadarPlot?
    let ctx: ModeContext
    let compact: Bool

    var body: some View {
        if let d = droid {
            VStack(alignment: .leading, spacing: DS.space(1)) {
                HStack(spacing: DS.space(2)) {
                    Text(shortId(d.id)).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal)
                    Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal)
                    Spacer(minLength: 0)
                }
                Text(d.title).font(pal.sans(13, weight: .medium)).foregroundStyle(pal.text).lineLimit(compact ? 1 : 2)
                    .truncationMode(.tail)
                if !compact, let plot {
                    HStack(spacing: DS.space(3)) {
                        field("BRG", RadarLayout.degrees(plot.bearing))
                        field("RNG", plot.age.map(RadarScale.label) ?? "—")
                        field("WS", d.workstream ?? "—")
                    }
                }
            }
            .frame(maxWidth: compact ? 200 : .infinity, alignment: .leading)
            .padding(compact ? DS.space(2) : 0)
            .background(compact ? pal.surface : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
            .overlay(compact ? RoundedRectangle(cornerRadius: DS.Radius.lg).strokeBorder(pal.line, lineWidth: DS.hairline) : nil)
        } else if !compact {
            HStack {
                Text("\(ctx.droids.count) contacts").dsLabel(pal.text2, in: pal)
                Spacer()
                Text("Range = time since activity").font(pal.mono(9)).foregroundStyle(pal.faint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func field(_ k: String, _ v: String) -> some View {
        HStack(spacing: DS.space(1)) {
            Text(k).dsLabel(pal.faint, size: 9, in: pal)
            Text(v).font(pal.mono(9)).foregroundStyle(pal.text).monospacedDigit().lineLimit(1)
        }
    }
}

struct RadarContactList: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let picture: RadarPicture
    @Binding var hovered: String?

    var body: some View {
        let plots = Dictionary(picture.plots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = ctx.droids.sorted { ($0.status.urgency, plots[$0.id]?.range ?? 1) < ($1.status.urgency, plots[$1.id]?.range ?? 1) }
        if rows.isEmpty {
            Text("No contacts").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { d in
                        Button { ctx.open(d.id) } label: {
                            HStack(spacing: DS.space(2)) {
                                Canvas { g, s in
                                    RadarGlyph.draw(d.status, at: CGPoint(x: s.width / 2, y: s.height / 2), size: 3, opacity: 1, in: g, palette: pal)
                                }
                                .frame(width: 12, height: 12)
                                Text(d.title).font(pal.sans(11)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: DS.space(1))
                                Text(plots[d.id].flatMap { $0.age }.map(RadarScale.label) ?? "—")
                                    .font(pal.mono(9)).monospacedDigit()
                                    .foregroundStyle(d.status == .waiting ? pal.accent : pal.text2)
                            }
                            .padding(.horizontal, DS.space(2))
                            .frame(height: 24)
                            .background(hovered == d.id ? pal.hover : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.md))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovered = $0 ? d.id : (hovered == d.id ? nil : hovered) }
                        .help("\(d.title) · \(d.status.label)")
                    }
                }
                .padding(DS.space(1))
            }
        }
    }
}

// MARK: - Strip: a horizontal range-finder

struct RadarStrip: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let picture: RadarPicture
    @Binding var hovered: String?

    var body: some View {
        HStack(spacing: DS.space(3)) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Radar").dsLabel(pal.text2, in: pal)
                Text("\(ctx.droids.count) contacts").font(pal.mono(9)).foregroundStyle(pal.faint)
            }
            .fixedSize()
            Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let laneCount = max(1, min(4, Int((h - 14) / 9)))
                let xs = picture.plots.map { CGFloat($0.range) * (w - 8) + 4 }
                let lanes = RadarLayout.lanes(for: xs, minGap: 9, laneCount: laneCount)
                let laneH = (h - 14) / CGFloat(laneCount)
                let points = picture.plots.indices.map {
                    (id: picture.plots[$0].id, point: CGPoint(x: xs[$0], y: laneH * (CGFloat(lanes[$0]) + 0.5)))
                }
                ZStack {
                    Canvas { g, _ in
                        var axis = Path()
                        axis.move(to: CGPoint(x: 0, y: h - 12)); axis.addLine(to: CGPoint(x: w, y: h - 12))
                        g.stroke(axis, with: .color(pal.line), lineWidth: DS.Stroke.line)
                        for age in picture.scale.rings {
                            let x = CGFloat(picture.scale.fraction(forAge: age)) * (w - 8) + 4
                            var t = Path(); t.move(to: CGPoint(x: x, y: 0)); t.addLine(to: CGPoint(x: x, y: h - 12))
                            g.stroke(t, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
                            g.draw(Text(RadarScale.label(age)).font(pal.mono(9)).foregroundColor(pal.faint),
                                   at: CGPoint(x: x, y: h - 1), anchor: .bottomTrailing)
                        }
                    }
                    if ctx.reduceMotion {
                        Canvas { g, _ in drawBlips(g, points: points, sweepX: nil, width: w) }
                    } else {
                        TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                            Canvas { g, _ in
                                let phase = RadarLayout.sweepBearing(at: tl.date, period: RadarMode.period) / RadarLayout.twoPi
                                drawBlips(g, points: points, sweepX: CGFloat(phase) * w, width: w)
                            }
                        }
                    }
                    if ctx.droids.isEmpty { Text("No contacts").dsLabel(pal.text2, in: pal) }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hovered = RadarLayout.hitTest(points, at: p, tolerance: 8)
                    case .ended: hovered = nil
                    }
                }
                .gesture(SpatialTapGesture().onEnded { v in
                    if let id = RadarLayout.hitTest(points, at: v.location, tolerance: 8) { ctx.open(id) }
                })
            }
            if let d = hovered.flatMap({ id in ctx.droids.first { $0.id == id } }) ?? ctx.droids.first(where: { $0.status == .waiting }) {
                Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(shortId(d.id)) · \(d.status.label)").dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal)
                    Text(d.title).font(pal.sans(11)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
                }
                .frame(width: 180, alignment: .leading)
            }
        }
        .padding(.horizontal, DS.space(3))
        .padding(.vertical, DS.space(1))
    }

    private func drawBlips(_ g: GraphicsContext, points: [(id: String, point: CGPoint)], sweepX: CGFloat?, width: CGFloat) {
        if let sweepX {
            var beam = Path(); beam.move(to: CGPoint(x: sweepX, y: 0)); beam.addLine(to: CGPoint(x: sweepX, y: 10_000))
            g.stroke(beam, with: .color(pal.text2.opacity(0.6)), lineWidth: DS.Stroke.line)
        }
        let droids = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, p) in points {
            guard let d = droids[id] else { continue }
            var opacity = 1.0
            if let sweepX, d.status != .waiting {
                let dt = Double((sweepX - p.x + width).truncatingRemainder(dividingBy: max(width, 1)) / max(width, 1)) * RadarMode.period
                opacity = RadarLayout.illumination(sinceSwept: dt, step: RadarMode.period / 6, floor: 0.5)
            }
            RadarGlyph.draw(d.status, at: p, size: 3, opacity: opacity, in: g, palette: pal)
            if id == hovered {
                g.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(pal.text),
                         lineWidth: DS.Stroke.emphasis)
            }
        }
    }
}

#Preview("Radar · strip") { RadarView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Radar · column") { RadarView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Radar · compact") { RadarView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Radar · regular") { RadarView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Radar · large") { RadarView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Radar · 60") { RadarView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Radar · empty") { RadarView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
