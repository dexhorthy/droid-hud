import DroidHUDCore
import SwiftUI

enum SonarMode {
    static let descriptor = ModeDescriptor(
        id: "sonar", name: "Sonar", blurb: "A forward sonar arc and waterfall: droids are contacts, needs-you contacts ping.",
        symbol: "water.waves", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SonarView(ctx: $0)) })
}

struct SonarView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?

    var body: some View {
        let contacts = SonarLayout.contacts(ctx.droids, now: ctx.now)
        let log = SonarLayout.log(contacts)
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    SonarHeaderBlock(contacts: contacts)
                        .frame(width: 150, alignment: .leading)
                    vline
                    SonarTape(ctx: ctx, contacts: contacts, hovered: $hovered)
                    if let c = focus(log) {
                        vline
                        SonarLogRow(contact: c, droid: droid(c.id), ctx: ctx, hovered: $hovered, narrow: true).frame(width: 240)
                    }
                }
                .padding(.horizontal, DS.space(3))
            case .column:
                VStack(spacing: 0) {
                    SonarHeader(contacts: contacts, compact: true).padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1) + 2)
                    hline
                    SonarArc(ctx: ctx, contacts: contacts, hovered: $hovered, labels: false)
                        .frame(height: ctx.size.width * 0.62)
                    hline
                    SonarWaterfall(ctx: ctx, contacts: contacts, hovered: hovered, axisLabels: false).frame(height: 110)
                    hline
                    SonarLog(ctx: ctx, contacts: log, hovered: $hovered, compact: true)
                }
            case .compact:
                VStack(spacing: 0) {
                    SonarHeader(contacts: contacts, compact: true).padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1))
                    hline
                    SonarArc(ctx: ctx, contacts: contacts, hovered: $hovered, labels: false)
                }
            case .regular:
                VStack(spacing: 0) {
                    SonarHeader(contacts: contacts, compact: false).padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                    hline
                    SonarArc(ctx: ctx, contacts: contacts, hovered: $hovered, labels: true)
                    hline
                    SonarWaterfall(ctx: ctx, contacts: contacts, hovered: hovered, axisLabels: true).frame(height: 96)
                    if !log.isEmpty {
                        hline
                        VStack(spacing: DS.space(1)) {
                            ForEach(log.prefix(2), id: \.id) { c in
                                SonarLogRow(contact: c, droid: droid(c.id), ctx: ctx, hovered: $hovered)
                            }
                        }
                        .padding(DS.space(2))
                    }
                }
            case .large:
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        SonarHeader(contacts: contacts, compact: false).padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                        hline
                        SonarArc(ctx: ctx, contacts: contacts, hovered: $hovered, labels: true)
                        hline
                        SonarWaterfall(ctx: ctx, contacts: contacts, hovered: hovered, axisLabels: true)
                            .frame(height: max(120, ctx.size.height * 0.34))
                    }
                    vline
                    SonarLog(ctx: ctx, contacts: log, hovered: $hovered, compact: false).frame(width: 270)
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private func droid(_ id: String) -> ModeDroid? { ctx.droids.first { $0.id == id } }
    private func focus(_ log: [SonarLayout.Contact]) -> SonarLayout.Contact? {
        hovered.flatMap { h in log.first { $0.id == h } } ?? log.first
    }
    private var hline: some View { Rectangle().fill(pal.line).frame(height: DS.hairline) }
    private var vline: some View {
        Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, ctx.sizeClass == .strip ? DS.space(2) : 0)
    }
}

private func sonarTime(_ d: Date, _ reduceMotion: Bool) -> Double {
    reduceMotion ? 0 : d.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400)
}

private func sonarHelp(_ ctx: ModeContext, _ id: String?) -> String {
    id.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? ""
}

// MARK: - Glyphs

enum SonarGlyph {
    /// working: filled dot; needs you: filled dot (the ping ring is drawn separately); idle: hollow
    /// circle; error: outlined diamond; done: small faint square.
    static func draw(_ s: ModeStatus, at p: CGPoint, r: CGFloat, in g: GraphicsContext, palette pal: DS.Palette) {
        let c = pal.status(s)
        let box = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        switch s {
        case .working, .waiting: g.fill(Path(ellipseIn: box), with: .color(c))
        case .idle: g.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .error:
            var d = Path()
            d.move(to: CGPoint(x: p.x, y: p.y - r - 1)); d.addLine(to: CGPoint(x: p.x + r + 1, y: p.y))
            d.addLine(to: CGPoint(x: p.x, y: p.y + r + 1)); d.addLine(to: CGPoint(x: p.x - r - 1, y: p.y)); d.closeSubpath()
            g.stroke(d, with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            g.fill(Path(box.insetBy(dx: r * 0.3, dy: r * 0.3)), with: .color(c.opacity(0.6)))
        }
    }
}

// MARK: - Header

struct SonarHeader: View {
    @Environment(\.modePalette) private var pal
    let contacts: [SonarLayout.Contact]
    let compact: Bool

    var body: some View {
        let pinging = contacts.filter { $0.status == .waiting }.count
        let live = contacts.filter { $0.status != .done }.count
        HStack(spacing: DS.space(3)) {
            if !compact { Text("Sonar").dsLabel(pal.text2, in: pal) }
            Text((compact ? "" : "Passive BB · ") + "\(live) contact\(live == 1 ? "" : "s")").font(pal.mono(9)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if pinging > 0 { Text("\(pinging) pinging").dsLabel(pal.accent, size: 9, in: pal).fixedSize() }
        }
    }
}

struct SonarHeaderBlock: View {
    @Environment(\.modePalette) private var pal
    let contacts: [SonarLayout.Contact]
    static func count(_ n: Int) -> String { "\(n) contact\(n == 1 ? "" : "s")" }
    var body: some View {
        let pinging = contacts.filter { $0.status == .waiting }.count
        VStack(alignment: .leading, spacing: 2) {
            Text("Sonar").dsLabel(pal.text2, in: pal)
            HStack(spacing: DS.space(2)) {
                Text(SonarHeaderBlock.count(contacts.filter { $0.status != .done }.count)).font(pal.mono(9)).foregroundStyle(pal.faint)
                if pinging > 0 { Text("\(pinging) pinging").font(pal.mono(9)).foregroundStyle(pal.accent) }
            }
            .lineLimit(1)
        }
    }
}

// MARK: - Forward arc

struct SonarArc: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let contacts: [SonarLayout.Contact]
    @Binding var hovered: String?
    let labels: Bool

    private struct Geometry {
        let origin: CGPoint
        let radius: CGFloat
        func point(_ c: SonarLayout.Contact) -> CGPoint {
            let u = SonarLayout.arcPoint(bearing: c.bearing, range: c.range)
            return CGPoint(x: origin.x + u.x * radius, y: origin.y + u.y * radius)
        }
        func point(bearing: Double, range: Double) -> CGPoint {
            let u = SonarLayout.arcPoint(bearing: bearing, range: range)
            return CGPoint(x: origin.x + u.x * radius, y: origin.y + u.y * radius)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let side: CGFloat = labels ? 30 : 10, top: CGFloat = labels ? 22 : 10, bottom: CGFloat = labels ? 18 : 10
            let radius = max(10, min(geo.size.width / 2 - side, geo.size.height - top - bottom))
            let slack = max(0, geo.size.height - top - bottom - radius)
            let geom = Geometry(origin: CGPoint(x: geo.size.width / 2, y: geo.size.height - bottom - slack / 2), radius: radius)
            ZStack {
                Canvas { g, _ in drawFloor(g, geom) }
                if ctx.reduceMotion {
                    Canvas { g, size in drawContacts(g, geom, size: size, t: 0) }
                } else {
                    // Pings take 3 s to expand, so 10 fps keeps the rings smooth enough.
                    TimelineView(.animation(minimumInterval: 0.1)) { tl in
                        Canvas { g, size in drawContacts(g, geom, size: size, t: sonarTime(tl.date, ctx.reduceMotion)) }
                    }
                }
                if contacts.isEmpty {
                    Text("No contacts").dsLabel(pal.text2, in: pal).position(x: geom.origin.x, y: geom.origin.y - radius * 0.45)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = hit(p, geom)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in if let id = hit(v.location, geom) { ctx.open(id) } })
            .help(sonarHelp(ctx, hovered))
        }
    }

    private func hit(_ p: CGPoint, _ geom: Geometry) -> String? {
        SonarLayout.hitTest(contacts.map(geom.point), at: p, radius: 10).map { contacts[$0].id }
    }

    private func arcPath(_ geom: Geometry, range: Double) -> Path {
        var p = Path()
        for (i, b) in stride(from: -90.0, through: 90, by: 3).enumerated() {
            let q = geom.point(bearing: b, range: range)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }

    private func drawFloor(_ g: GraphicsContext, _ geom: Geometry) {
        var disc = arcPath(geom, range: 1)
        disc.closeSubpath()
        g.fill(disc, with: .color(pal.sunken))
        g.stroke(disc, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
        // Range rings at 1 min, 10 min and 1 h of quiet.
        for (age, label) in [(60.0, "1m"), (600.0, "10m"), (3600.0, "1h")] {
            let r = SonarLayout.range(age: age)
            g.stroke(arcPath(geom, range: r), with: .color(pal.line), lineWidth: DS.Stroke.hairline)
            if labels {
                let q = geom.point(bearing: -90, range: r)
                g.draw(Text(label).font(pal.mono(9)).foregroundColor(pal.faint), at: CGPoint(x: q.x, y: q.y + 3), anchor: .top)
            }
        }
        // Bearing spokes every 30°, ticks every 10°.
        for b in stride(from: -90.0, through: 90, by: 10) {
            let major = Int(b) % 30 == 0
            var tick = Path()
            tick.move(to: geom.point(bearing: b, range: major ? 0.12 : 0.96)); tick.addLine(to: geom.point(bearing: b, range: 1))
            g.stroke(tick, with: .color(pal.line), lineWidth: major ? DS.Stroke.hairline : DS.Stroke.line)
            if labels && major {
                let q = geom.point(bearing: b, range: 1.07)
                g.draw(Text(SonarLayout.bearingLabel(b)).font(pal.mono(9)).foregroundColor(pal.faint), at: q, anchor: .center)
            }
        }
        // Own ship: a small hull outline pointing ahead.
        let o = geom.origin
        var hull = Path()
        hull.move(to: CGPoint(x: o.x, y: o.y - 7)); hull.addLine(to: CGPoint(x: o.x + 3, y: o.y - 1))
        hull.addLine(to: CGPoint(x: o.x + 3, y: o.y + 3)); hull.addLine(to: CGPoint(x: o.x - 3, y: o.y + 3))
        hull.addLine(to: CGPoint(x: o.x - 3, y: o.y - 1)); hull.closeSubpath()
        g.stroke(hull, with: .color(pal.text), lineWidth: DS.Stroke.line)
    }

    private func drawContacts(_ g: GraphicsContext, _ geom: Geometry, size: CGSize, t: Double) {
        // Own-ship active ping: a wavefront arc moving out across the sector, fading in steps.
        if !ctx.reduceMotion {
            let w = SonarLayout.wavefront(t: t)
            let step = (1 - (w * 4).rounded(.down) / 4) * 0.5
            g.stroke(arcPath(geom, range: w), with: .color(pal.lineStrong.opacity(step)), lineWidth: DS.Stroke.line)
        }
        let dense = contacts.count > 24
        let r: CGFloat = dense ? 2.5 : 3
        let pts = contacts.map(geom.point)
        for (i, c) in contacts.enumerated() where c.status == .waiting {
            let ph = SonarLayout.pingPhase(id: c.id, t: t)
            let rr = r + CGFloat(ctx.reduceMotion ? 0.5 : ph) * 16
            g.stroke(Path(ellipseIn: CGRect(x: pts[i].x - rr, y: pts[i].y - rr, width: rr * 2, height: rr * 2)),
                     with: .color(pal.accent.opacity(ctx.reduceMotion ? 0.8 : 1 - ph)), lineWidth: DS.Stroke.line)
        }
        for (i, c) in contacts.enumerated() {
            SonarGlyph.draw(c.status, at: pts[i], r: r, in: g, palette: pal)
            if c.id == hovered {
                g.stroke(Path(ellipseIn: CGRect(x: pts[i].x - 8, y: pts[i].y - 8, width: 16, height: 16)), with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
            }
        }
        // Designation labels, most urgent first; a label that would land on another is skipped.
        let order = contacts.indices.filter { i in
            let c = contacts[i]
            if c.id == hovered { return true }
            if c.status == .waiting || c.status == .error { return true }
            return labels && !dense && c.status == .working
        }.sorted { a, b in
            if (contacts[a].id == hovered) != (contacts[b].id == hovered) { return contacts[a].id == hovered }
            return contacts[a].status.urgency < contacts[b].status.urgency
        }
        let hull = CGRect(x: geom.origin.x - 6, y: geom.origin.y - 10, width: 12, height: 16)
        var taken: [CGRect] = pts.map { CGRect(x: $0.x - 4, y: $0.y - 4, width: 8, height: 8) } + [hull]
        for i in order {
            let c = contacts[i]
            let colour = c.status == .waiting ? pal.accent : (c.status == .error ? pal.status(.error) : pal.text2)
            let text = g.resolve(Text(c.designation).font(pal.mono(9)).foregroundColor(colour))
            let s = text.measure(in: CGSize(width: 80, height: 20))
            let p = pts[i]
            let slots = [CGRect(x: p.x + 7, y: p.y - s.height / 2, width: s.width, height: s.height),
                         CGRect(x: p.x - 7 - s.width, y: p.y - s.height / 2, width: s.width, height: s.height),
                         CGRect(x: p.x - s.width / 2, y: p.y - 7 - s.height, width: s.width, height: s.height),
                         CGRect(x: p.x - s.width / 2, y: p.y + 7, width: s.width, height: s.height)]
            let own = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
            let bounds = CGRect(origin: .zero, size: size)
            guard let slot = slots.first(where: { rect in
                bounds.contains(rect) && !taken.contains { $0 != own && $0.intersects(rect) }
            }) else { continue }
            taken.append(slot)
            g.draw(text, in: slot)
        }
    }
}

// MARK: - Waterfall

struct SonarWaterfall: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let contacts: [SonarLayout.Contact]
    let hovered: String?
    let axisLabels: Bool

    var body: some View {
        if ctx.reduceMotion {
            Canvas { g, size in draw(g, size: size, tick: 0) }
        } else {
            // The waterfall moves down one row every 2 s; it doesn't need a faster clock.
            TimelineView(.periodic(from: .now, by: 2)) { tl in
                Canvas { g, size in draw(g, size: size, tick: Int(sonarTime(tl.date, false) / 2)) }
            }
        }
    }

    private func draw(_ g: GraphicsContext, size: CGSize, tick: Int) {
        let left: CGFloat = axisLabels ? 26 : 4, right: CGFloat = 4
        let top: CGFloat = axisLabels ? 14 : 4, bottom: CGFloat = 4
        let plot = CGRect(x: left, y: top, width: max(1, size.width - left - right), height: max(1, size.height - top - bottom))
        g.fill(Path(plot), with: .color(pal.sunken))
        let rowH: CGFloat = 3
        let rows = Int(plot.height / rowH)
        let x = { (b: Double) in plot.minX + CGFloat(SonarLayout.waterfallX(b)) * plot.width }
        for b in stride(from: -60.0, through: 60, by: 30) {
            var p = Path(); p.move(to: CGPoint(x: x(b), y: plot.minY)); p.addLine(to: CGPoint(x: x(b), y: plot.maxY))
            g.stroke(p, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
            if axisLabels {
                g.draw(Text(SonarLayout.bearingLabel(b)).font(pal.mono(9)).foregroundColor(pal.faint),
                       at: CGPoint(x: x(b), y: plot.minY - 2), anchor: .bottom)
            }
        }
        if axisLabels {
            let minutesPerRow = SonarLayout.rowSeconds / 60
            for k in stride(from: 0, to: rows, by: 20) {
                let label = k == 0 ? "now" : "-\(Int(Double(k) * minutesPerRow))m"
                g.draw(Text(label).font(pal.mono(9)).foregroundColor(pal.faint),
                       at: CGPoint(x: plot.minX - 3, y: plot.minY + CGFloat(k) * rowH), anchor: .topTrailing)
            }
        }
        // Background noise: sparse single-pixel speckle, so the display reads as a sensor and not a chart.
        let cols = Int(plot.width / 3)
        for k in 0..<rows {
            for col in 0..<cols where SonarLayout.noise(col, tick - k) > 0.94 {
                g.fill(Path(CGRect(x: plot.minX + CGFloat(col) * 3, y: plot.minY + CGFloat(k) * rowH + 1, width: 1, height: 1)),
                       with: .color(pal.faint.opacity(0.5)))
            }
        }
        let wf = SonarLayout.waterfall(contacts, rows: rows, tick: tick)
        for (k, row) in wf.enumerated() {
            for tr in row {
                let colour = tr.status == .waiting ? pal.accent : pal.status(tr.status)
                let w: CGFloat = tr.id == hovered ? 3 : 2
                g.fill(Path(CGRect(x: x(tr.bearing) - w / 2, y: plot.minY + CGFloat(k) * rowH, width: w, height: rowH)),
                       with: .color(colour.opacity(tr.strength)))
            }
        }
        if contacts.isEmpty {
            g.draw(Text("NO CONTACTS").font(pal.mono(9)).foregroundColor(pal.text2), at: CGPoint(x: plot.midX, y: plot.midY), anchor: .center)
        }
    }
}

// MARK: - Strip: bearing tape

struct SonarTape: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let contacts: [SonarLayout.Contact]
    @Binding var hovered: String?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let pts = contacts.map { c in
                CGPoint(x: CGFloat(SonarLayout.waterfallX(c.bearing)) * (w - 8) + 4, y: 6 + CGFloat(c.range) * (h - 20))
            }
            ZStack {
                if ctx.reduceMotion {
                    Canvas { g, _ in draw(g, w: w, h: h, pts: pts, t: 0) }
                } else {
                    TimelineView(.animation(minimumInterval: 0.1)) { tl in
                        Canvas { g, _ in draw(g, w: w, h: h, pts: pts, t: sonarTime(tl.date, false)) }
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = SonarLayout.hitTest(pts, at: p, radius: 8).map { contacts[$0].id }
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let i = SonarLayout.hitTest(pts, at: v.location, radius: 8) { ctx.open(contacts[i].id) }
            })
            .help(sonarHelp(ctx, hovered))
        }
    }

    private func draw(_ g: GraphicsContext, w: CGFloat, h: CGFloat, pts: [CGPoint], t: Double) {
        var base = Path(); base.move(to: CGPoint(x: 0, y: h - 12)); base.addLine(to: CGPoint(x: w, y: h - 12))
        g.stroke(base, with: .color(pal.line), lineWidth: DS.Stroke.line)
        for b in stride(from: -90.0, through: 90, by: 30) {
            let x = CGFloat(SonarLayout.waterfallX(b)) * (w - 8) + 4
            var tick = Path(); tick.move(to: CGPoint(x: x, y: h - 15)); tick.addLine(to: CGPoint(x: x, y: h - 12))
            g.stroke(tick, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
            g.draw(Text(SonarLayout.bearingLabel(b)).font(pal.mono(9)).foregroundColor(pal.faint),
                   at: CGPoint(x: min(max(x, 10), w - 10), y: h - 1), anchor: .bottom)
        }
        for (i, c) in contacts.enumerated() {
            if c.status == .waiting {
                let ph = SonarLayout.pingPhase(id: c.id, t: t)
                let rr = 2.5 + CGFloat(ctx.reduceMotion ? 0.5 : ph) * 8
                g.stroke(Path(ellipseIn: CGRect(x: pts[i].x - rr, y: pts[i].y - rr, width: rr * 2, height: rr * 2)),
                         with: .color(pal.accent.opacity(ctx.reduceMotion ? 0.8 : 1 - ph)), lineWidth: DS.Stroke.line)
            }
            SonarGlyph.draw(c.status, at: pts[i], r: 2.5, in: g, palette: pal)
            if c.id == hovered {
                g.stroke(Path(ellipseIn: CGRect(x: pts[i].x - 6, y: pts[i].y - 6, width: 12, height: 12)), with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
            }
        }
        if contacts.isEmpty {
            g.draw(Text("NO CONTACTS").font(pal.mono(9)).foregroundColor(pal.text2), at: CGPoint(x: w / 2, y: (h - 12) / 2), anchor: .center)
        }
    }
}

// MARK: - Contact log

struct SonarLogRow: View {
    @Environment(\.modePalette) private var pal
    let contact: SonarLayout.Contact
    let droid: ModeDroid?
    let ctx: ModeContext
    @Binding var hovered: String?
    /// Narrow rows drop the bearing and range readouts so the designation never truncates.
    var narrow = false

    var body: some View {
        let c = contact
        let colour = c.status == .waiting ? pal.accent : pal.status(c.status)
        Button { ctx.open(c.id) } label: {
            HStack(spacing: 0) {
                Rectangle().fill(colour).frame(width: 2)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: DS.space(2)) {
                        Text(c.designation).font(pal.mono(10)).fixedSize().foregroundStyle(c.status == .waiting ? pal.accent : pal.text)
                        if !narrow {
                            Text("BRG \(SonarLayout.bearingLabel(c.bearing))").font(pal.mono(9)).foregroundStyle(pal.faint)
                            Text(String(format: "RNG %.1f", c.range * 10)).font(pal.mono(9)).foregroundStyle(pal.faint)
                        }
                        Spacer(minLength: 0)
                        Text(classLabel).dsLabel(c.status == .waiting ? pal.accent : pal.faint, size: 9, in: pal).fixedSize()
                    }
                    .lineLimit(1)
                    Text(droid?.title ?? "").font(pal.sans(11)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
                }
                .padding(.horizontal, DS.space(2))
                .padding(.vertical, DS.space(1))
            }
            .background(hovered == c.id ? pal.hover : pal.surface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(pal.line, lineWidth: DS.Stroke.line))
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .onHover { hovered = $0 ? c.id : (hovered == c.id ? nil : hovered) }
        .help("\(droid?.title ?? c.designation) · \(c.status.label)")
    }

    private var classLabel: String {
        switch contact.status {
        case .waiting: return "Ping · needs you"
        case .error: return "Lost"
        case .working: return "Tracking"
        case .idle: return "Drifting"
        case .done: return "Surfaced"
        }
    }
}

struct SonarLog: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let contacts: [SonarLayout.Contact]
    @Binding var hovered: String?
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Contact log · \(contacts.count)").dsLabel(pal.faint, size: 9, in: pal)
                .padding(.horizontal, compact ? DS.space(2) : DS.space(3)).padding(.top, DS.space(2))
            if contacts.isEmpty {
                Text("No contacts").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: DS.space(1)) {
                        ForEach(contacts, id: \.id) { c in
                            SonarLogRow(contact: c, droid: ctx.droids.first { $0.id == c.id }, ctx: ctx, hovered: $hovered, narrow: compact)
                        }
                    }
                    .padding(DS.space(2))
                }
            }
        }
    }
}

#Preview("Sonar · strip") { SonarView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Sonar · column") { SonarView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Sonar · compact") { SonarView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Sonar · regular") { SonarView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Sonar · large") { SonarView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Sonar · 60") { SonarView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Sonar · empty") { SonarView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
