import DroidHUDCore
import SwiftUI

enum AirTrafficMode {
    static let descriptor = ModeDescriptor(
        id: "air-traffic", name: "Air Traffic", blurb: "An ATC scope: droids are flights with data tags, holds and an approach.",
        symbol: "airplane", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(AirTrafficView(ctx: $0)) })
}

struct AirTrafficView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?

    private var flights: [AirTrafficLayout.Flight] {
        ctx.droids.map {
            AirTrafficLayout.Flight(id: $0.id, title: $0.title, status: AirTrafficLayout.Status(rawValue: $0.status.rawValue) ?? .idle,
                                    startedAt: $0.startedAt, lastActivity: $0.lastActivity, progress: $0.progress)
        }
    }

    var body: some View {
        let f = flights
        let still = AirTrafficLayout.tracks(f, now: ctx.now, t: 0)
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Approach").dsLabel(pal.text2, in: pal)
                        Text(AirTrafficLayout.atis(still, now: ctx.now)).font(pal.mono(9)).foregroundStyle(pal.faint).lineLimit(1)
                    }
                    .frame(width: 170, alignment: .leading)
                    vline
                    ATCProfile(ctx: ctx, tracks: still, hovered: $hovered)
                    if let t = focus(still) { vline; ATCStripRow(track: t, droid: droid(t.id), ctx: ctx, hovered: $hovered).frame(width: 220) }
                }
                .padding(.horizontal, DS.space(3))
            case .column:
                VStack(spacing: 0) {
                    ATCHeader(tracks: still, now: ctx.now, compact: true).padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1) + 2)
                    hline
                    ATCScope(ctx: ctx, flights: f, hovered: $hovered, detail: .minimal)
                        .frame(height: min(ctx.size.width, ctx.size.height * 0.42))
                    hline
                    ATCStripBay(ctx: ctx, tracks: still, hovered: $hovered)
                }
            case .compact:
                VStack(spacing: 0) {
                    ATCHeader(tracks: still, now: ctx.now, compact: true).padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1))
                    hline
                    ATCScope(ctx: ctx, flights: f, hovered: $hovered, detail: .minimal)
                }
            case .regular:
                VStack(spacing: 0) {
                    ATCHeader(tracks: still, now: ctx.now, compact: false).padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                    hline
                    ATCScope(ctx: ctx, flights: f, hovered: $hovered, detail: .tags)
                    hline
                    if !still.isEmpty {
                        VStack(spacing: DS.space(1)) {
                            ForEach(still.prefix(3), id: \.id) { t in
                                ATCStripRow(track: t, droid: droid(t.id), ctx: ctx, hovered: $hovered)
                            }
                        }
                        .padding(DS.space(2))
                    }
                }
            case .large:
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ATCHeader(tracks: still, now: ctx.now, compact: false).padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                        hline
                        ATCScope(ctx: ctx, flights: f, hovered: $hovered, detail: .full)
                    }
                    vline
                    ATCStripBay(ctx: ctx, tracks: still, hovered: $hovered).frame(width: 270)
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private func droid(_ id: String) -> ModeDroid? { ctx.droids.first { $0.id == id } }
    private func focus(_ tracks: [AirTrafficLayout.Track]) -> AirTrafficLayout.Track? {
        hovered.flatMap { h in tracks.first { $0.id == h } } ?? tracks.first
    }
    private var hline: some View { Rectangle().fill(pal.line).frame(height: DS.hairline) }
    private var vline: some View {
        Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, ctx.sizeClass == .strip ? DS.space(2) : 0)
    }
}

extension AirTrafficLayout.Status {
    var mode: ModeStatus { ModeStatus(rawValue: rawValue) ?? .idle }
}

// MARK: - Glyphs

enum ATCGlyph {
    /// ATC-style targets: working is a filled dot, needs-you a dot in a ring, idle a hollow circle,
    /// error an outlined square, landed a small filled square.
    static func draw(_ s: AirTrafficLayout.Status, at p: CGPoint, r: CGFloat, in g: GraphicsContext, palette pal: DS.Palette) {
        let c = pal.status(s.mode)
        let box = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        switch s {
        case .working: g.fill(Path(ellipseIn: box), with: .color(c))
        case .waiting:
            g.fill(Path(ellipseIn: box), with: .color(c))
            g.stroke(Path(ellipseIn: box.insetBy(dx: -r * 0.8, dy: -r * 0.8)), with: .color(c), lineWidth: DS.Stroke.line)
        case .idle: g.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .error: g.stroke(Path(box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .done: g.fill(Path(box.insetBy(dx: r * 0.25, dy: r * 0.25)), with: .color(c))
        }
    }
}

// MARK: - Scope

struct ATCScope: View {
    @Environment(\.modePalette) private var pal
    enum Detail { case minimal, tags, full }
    let ctx: ModeContext
    let flights: [AirTrafficLayout.Flight]
    @Binding var hovered: String?
    let detail: Detail

    private func time(_ d: Date) -> Double { ctx.reduceMotion ? 0 : d.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400) }

    var body: some View {
        GeometryReader { geo in
            let pad: CGFloat = detail == .full ? 24 : 10
            let radius = max(10, min(geo.size.width, geo.size.height) / 2 - pad)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                Canvas { g, size in drawFloor(g, center: center, radius: radius, size: size) }
                if ctx.reduceMotion {
                    Canvas { g, size in drawTraffic(g, center: center, radius: radius, size: size, t: 0) }
                } else {
                    // Holds take 40s a lap and history dots are 3s apart, so 10 fps is plenty.
                    TimelineView(.animation(minimumInterval: 0.1)) { tl in
                        Canvas { g, size in drawTraffic(g, center: center, radius: radius, size: size, t: time(tl.date)) }
                    }
                }
                if flights.isEmpty { Text("No traffic").dsLabel(pal.text2, in: pal).offset(y: radius * 0.4) }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = hit(p, center: center, radius: radius)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let id = hit(v.location, center: center, radius: radius) { ctx.open(id) }
            })
            .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    private func screen(_ p: CGPoint, _ c: CGPoint, _ r: CGFloat) -> CGPoint { CGPoint(x: c.x + p.x * r, y: c.y + p.y * r) }

    private func hit(_ p: CGPoint, center: CGPoint, radius: CGFloat) -> String? {
        let tracks = AirTrafficLayout.tracks(flights, now: ctx.now, t: time(Date())).filter(\.onScope)
        return AirTrafficLayout.hitTest(tracks.map { screen($0.position, center, radius) }, at: p, radius: 10).map { tracks[$0].id }
    }

    private func drawFloor(_ g: GraphicsContext, center c: CGPoint, radius r: CGFloat, size: CGSize) {
        g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(pal.sunken))
        // Range rings every 10 NM (the scope edge is 40 NM).
        for k in 1...4 {
            let rr = r * CGFloat(k) / 4
            g.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                     with: .color(pal.line), lineWidth: k == 4 ? DS.Stroke.line : DS.Stroke.hairline)
            if detail != .minimal && k < 4 {
                g.draw(Text("\(k * 10)").font(pal.mono(9)).foregroundColor(pal.faint),
                       at: CGPoint(x: c.x - rr * 0.707 - 2, y: c.y + rr * 0.707 + 2), anchor: .topTrailing)
            }
        }
        // Compass rose: ticks every 10°, labels every 30° on the full scope.
        var ticks = Path()
        for d in stride(from: 0, to: 360, by: 10) {
            let a = Double(d) * .pi / 180
            let len: CGFloat = d % 30 == 0 ? 6 : 3
            ticks.move(to: screen(AirTrafficLayout.point(bearing: a, range: 1), c, r))
            ticks.addLine(to: screen(AirTrafficLayout.point(bearing: a, range: 1 + len / r), c, r))
            if detail == .full && d % 30 == 0 {
                g.draw(Text(AirTrafficLayout.degrees(a)).font(pal.mono(9)).foregroundColor(pal.faint),
                       at: screen(AirTrafficLayout.point(bearing: a, range: 1 + 15 / r), c, r), anchor: .center)
            }
        }
        g.stroke(ticks, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
        // Extended centreline of runway 27: a dashed planned path from the east edge to the threshold.
        var course = Path()
        course.move(to: screen(CGPoint(x: AirTrafficLayout.runwayHalfLength, y: 0), c, r))
        course.addLine(to: screen(CGPoint(x: 1, y: 0), c, r))
        g.stroke(course, with: .color(pal.lineStrong), style: StrokeStyle(lineWidth: DS.Stroke.line, dash: [2, 3]))
        // Runway and apron.
        let hl = CGFloat(AirTrafficLayout.runwayHalfLength) * r
        var runway = Path()
        runway.move(to: CGPoint(x: c.x - hl, y: c.y)); runway.addLine(to: CGPoint(x: c.x + hl, y: c.y))
        g.stroke(runway, with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
        let apron = CGRect(x: c.x - hl - 4, y: c.y + 0.045 * r - 5, width: 0.02 * r * 8 + 4, height: 10)
        g.stroke(Path(roundedRect: apron, cornerRadius: DS.Radius.xs), with: .color(pal.line), lineWidth: DS.Stroke.hairline)
        if detail != .minimal {
            g.draw(Text("27").font(pal.mono(9)).foregroundColor(pal.text2), at: CGPoint(x: c.x + hl + 3, y: c.y - 3), anchor: .bottomLeading)
        }
    }

    private func drawTraffic(_ g: GraphicsContext, center c: CGPoint, radius r: CGFloat, size: CGSize, t: Double) {
        let tracks = AirTrafficLayout.tracks(flights, now: ctx.now, t: t).filter(\.onScope)
        let dense = tracks.count > 24
        let tr: CGFloat = dense ? 2.5 : 3
        for tk in tracks {
            let p = screen(tk.position, c, r)
            // History dots in discrete opacity steps (no fading trail).
            for (i, h) in tk.history.enumerated() {
                let q = screen(h, c, r)
                g.fill(Path(ellipseIn: CGRect(x: q.x - 1, y: q.y - 1, width: 2, height: 2)),
                       with: .color(pal.status(tk.status.mode).opacity(i < 2 ? 0.5 : 0.25)))
            }
            // Velocity leader along the heading, longer when faster.
            if tk.groundSpeed > 0 {
                let len = 6 + CGFloat(tk.groundSpeed) / 40
                var v = Path()
                v.move(to: p)
                v.addLine(to: CGPoint(x: p.x + CGFloat(sin(tk.heading)) * len, y: p.y - CGFloat(cos(tk.heading)) * len))
                g.stroke(v, with: .color(pal.status(tk.status.mode)), lineWidth: DS.Stroke.line)
            }
            ATCGlyph.draw(tk.status, at: p, r: tr, in: g, palette: pal)
            if tk.id == hovered {
                g.stroke(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)), with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
            }
        }
        // Most important tags claim space first; a tag that can't find a clear slot is hidden.
        let tagged = tracks.filter { tk in
            if tk.id == hovered { return true }
            switch detail {
            case .full: return tk.status != .done && (!dense || tk.status == .waiting || tk.status == .error)
            case .tags: return tk.status == .waiting || tk.status == .error || (!dense && tk.status == .working)
            case .minimal: return tk.status == .waiting
            }
        }.sorted { a, b in
            if (a.id == hovered) != (b.id == hovered) { return a.id == hovered }
            return AirTrafficLayout.priority(a.status) < AirTrafficLayout.priority(b.status)
        }
        let texts = tagged.map { tk -> GraphicsContext.ResolvedText in
            let colour: Color = tk.status == .waiting ? pal.accent : (tk.status == .error ? pal.status(.error) : pal.text2)
            let lines = detail == .minimal ? [tk.callsign] : AirTrafficLayout.dataBlock(tk)
            return g.resolve(Text(lines.joined(separator: "\n")).font(pal.mono(9)).foregroundColor(colour))
        }
        let sizes = texts.map { $0.measure(in: CGSize(width: 200, height: 40)) }
        let anchors = tagged.map { screen($0.position, c, r) }
        let hl = CGFloat(AirTrafficLayout.runwayHalfLength) * r
        let runway = CGRect(x: c.x - hl - 6, y: c.y - 16, width: hl * 2 + 28, height: 0.045 * r + 22)
        let rects = AirTrafficLayout.placeTagsHidingCollisions(anchors: anchors, sizes: sizes, bounds: CGRect(origin: .zero, size: size),
                                                               obstacles: [runway], gap: 8)
        for (i, slot) in rects.enumerated() {
            guard let rect = slot else { continue }
            let a = anchors[i]
            let near = CGPoint(x: min(max(a.x, rect.minX), rect.maxX), y: min(max(a.y, rect.minY), rect.maxY))
            var leader = Path(); leader.move(to: a); leader.addLine(to: near)
            g.stroke(leader, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
            g.draw(texts[i], in: rect)
        }
    }
}

// MARK: - Header

struct ATCHeader: View {
    @Environment(\.modePalette) private var pal
    let tracks: [AirTrafficLayout.Track]
    let now: Date
    let compact: Bool

    var body: some View {
        let hold = tracks.filter { $0.status == .waiting }.count
        HStack(spacing: DS.space(3)) {
            if !compact { Text("Approach").dsLabel(pal.text2, in: pal) }
            Text(AirTrafficLayout.atis(tracks, now: now)).font(pal.mono(9)).foregroundStyle(pal.text2)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if hold > 0 && !compact { Text("\(hold) holding").dsLabel(pal.accent, size: 9, in: pal).fixedSize() }
            Text(AirTrafficLayout.zulu(now)).font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.faint).fixedSize()
        }
    }
}

// MARK: - Flight strips

struct ATCStripRow: View {
    @Environment(\.modePalette) private var pal
    let track: AirTrafficLayout.Track
    let droid: ModeDroid?
    let ctx: ModeContext
    @Binding var hovered: String?

    var body: some View {
        let colour = pal.status(track.status.mode)
        Button { ctx.open(track.id) } label: {
            HStack(spacing: 0) {
                Rectangle().fill(colour).frame(width: 2)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: DS.space(2)) {
                        Text(track.callsign).font(pal.mono(10)).foregroundStyle(track.status == .waiting ? pal.accent : pal.text).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(track.squawk).font(pal.mono(9)).monospacedDigit()
                            .foregroundStyle(track.status == .waiting ? pal.accent : (track.status == .error ? pal.status(.error) : pal.faint))
                    }
                    HStack(spacing: DS.space(2)) {
                        Text(droid?.title ?? "").font(pal.sans(11)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                        Text(phaseLabel).dsLabel(pal.faint, size: 9, in: pal).fixedSize()
                    }
                }
                .padding(.horizontal, DS.space(2))
                .padding(.vertical, DS.space(1))
            }
            .background(hovered == track.id ? pal.hover : pal.surface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(pal.line, lineWidth: DS.Stroke.line))
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .onHover { hovered = $0 ? track.id : (hovered == track.id ? nil : hovered) }
        .help("\(droid?.title ?? track.callsign) · \(track.status.mode.label)")
    }

    private var phaseLabel: String {
        switch track.phase {
        case .holding: return "Hold · needs you"
        case .emergency: return "Emergency"
        case .landed: return "Landed"
        case .parked: return "Parked"
        default: return "FL\(String(format: "%03d", track.flightLevel)) · \(track.phase.rawValue)"
        }
    }
}

struct ATCStripBay: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let tracks: [AirTrafficLayout.Track]
    @Binding var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Flight strips · \(tracks.count)").dsLabel(pal.faint, size: 9, in: pal).padding(.horizontal, DS.space(3)).padding(.top, DS.space(2))
            if tracks.isEmpty {
                Text("No traffic").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: DS.space(1)) {
                        ForEach(tracks, id: \.id) { t in
                            ATCStripRow(track: t, droid: ctx.droids.first { $0.id == t.id }, ctx: ctx, hovered: $hovered)
                        }
                    }
                    .padding(DS.space(2))
                }
            }
        }
    }
}

// MARK: - Strip: approach profile (side view)

struct ATCProfile: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let tracks: [AirTrafficLayout.Track]
    @Binding var hovered: String?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let pts = AirTrafficLayout.profile(tracks)
            let toScreen: (AirTrafficLayout.ProfilePoint) -> CGPoint = { p in
                CGPoint(x: CGFloat(p.x / 1.12) * (w - 8) + 4, y: (h - 8) - CGFloat(p.y) * (h - 14))
            }
            let screenPts = pts.map(toScreen)
            Canvas { g, _ in
                var ground = Path(); ground.move(to: CGPoint(x: 0, y: h - 7)); ground.addLine(to: CGPoint(x: w, y: h - 7))
                g.stroke(ground, with: .color(pal.line), lineWidth: DS.Stroke.line)
                let threshold = CGFloat(1 / 1.12) * (w - 8) + 4
                var slope = Path()
                slope.move(to: CGPoint(x: CGFloat(0.12 / 1.12) * (w - 8) + 4, y: (h - 8) - 0.88 * (h - 14)))
                slope.addLine(to: CGPoint(x: threshold, y: h - 8))
                g.stroke(slope, with: .color(pal.lineStrong), style: StrokeStyle(lineWidth: DS.Stroke.line, dash: [2, 3]))
                var rwy = Path(); rwy.move(to: CGPoint(x: threshold, y: h - 7)); rwy.addLine(to: CGPoint(x: w, y: h - 7))
                g.stroke(rwy, with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
                for (i, t) in tracks.enumerated() {
                    ATCGlyph.draw(t.status, at: screenPts[i], r: 2.5, in: g, palette: pal)
                    if t.id == hovered {
                        let p = screenPts[i]
                        g.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
                    }
                }
                g.draw(Text("HOLD").font(pal.mono(9)).foregroundColor(pal.faint), at: CGPoint(x: 2, y: h - 9), anchor: .bottomLeading)
                g.draw(Text("RWY 27").font(pal.mono(9)).foregroundColor(pal.faint), at: CGPoint(x: w - 2, y: h - 9), anchor: .bottomTrailing)
                if tracks.isEmpty {
                    g.draw(Text("NO TRAFFIC").font(pal.mono(9)).foregroundColor(pal.text2), at: CGPoint(x: w / 2, y: h / 2), anchor: .center)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = AirTrafficLayout.hitTest(screenPts, at: p, radius: 8).map { tracks[$0].id }
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let i = AirTrafficLayout.hitTest(screenPts, at: v.location, radius: 8) { ctx.open(tracks[i].id) }
            })
            .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }
}

#Preview("Air Traffic · strip") { AirTrafficView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Air Traffic · column") { AirTrafficView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Air Traffic · compact") { AirTrafficView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Air Traffic · regular") { AirTrafficView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Air Traffic · large") { AirTrafficView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Air Traffic · 60") { AirTrafficView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Air Traffic · empty") { AirTrafficView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
