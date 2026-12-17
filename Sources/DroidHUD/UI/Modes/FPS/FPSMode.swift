import DroidHUDCore
import SwiftUI

enum FPSMode {
    static let descriptor = ModeDescriptor(
        id: "fps", name: "FPS",
        blurb: "A first-person HUD: the reticle locks onto the droid that needs you, with a motion tracker, shield and ammo.",
        symbol: "scope", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(FPSView(ctx: $0)) })
}

struct FPSView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?

    var body: some View {
        let target = FPSLayout.target(ctx.droids)
        Group {
            switch ctx.sizeClass {
            case .large, .regular:
                FPSFullHUD(ctx: ctx, hovered: $hovered)
            case .compact:
                GeometryReader { geo in
                    let w = geo.size.width, h = geo.size.height
                    let trackerR = min(34, h * (h >= 260 ? 0.15 : 0.13))
                    ZStack {
                        FPSVisor(inset: 6).allowsHitTesting(false)
                        VStack(spacing: 4) {
                            FPSShield(health: FPSLayout.shield(ctx.droids), width: min(150, w - 60), showLabel: false)
                            FPSObjective(droids: ctx.droids, size: 9).frame(maxWidth: w - 36)
                        }
                        .position(x: w / 2, y: 30)
                        // Short windows drop the target's title (it stays in the tooltip) so the label clears the tracker.
                        FPSReticle(ctx: ctx, target: target, radius: 16, labelWidth: w - 40, showTitle: h >= 260)
                            .position(x: w / 2, y: h * (h >= 360 ? 0.36 : 0.46))
                        if h >= 360 {
                            // Tall compact windows have room between the reticle and the tracker.
                            let top = h * 0.36 + 60, bottom = h - 28 - 2 * trackerR
                            FPSFeed(ctx: ctx, limit: max(1, min(4, Int((bottom - top) / 18))), alignment: .leading)
                                .frame(width: w - 40, alignment: .leading)
                                .position(x: w / 2, y: (top + bottom) / 2)
                        }
                        FPSTracker(ctx: ctx, hovered: $hovered, radius: trackerR, showLabel: false)
                            .position(x: 14 + trackerR, y: h - 14 - trackerR)
                    }
                }
            case .column:
                VStack(spacing: DS.space(3)) {
                    VStack(spacing: 4) {
                        FPSShield(health: FPSLayout.shield(ctx.droids), width: ctx.size.width - 32, showLabel: true)
                        FPSObjective(droids: ctx.droids, size: 9)
                    }
                    FPSTracker(ctx: ctx, hovered: $hovered, radius: (ctx.size.width - 48) / 2, showLabel: true)
                        .frame(width: ctx.size.width - 32, height: ctx.size.width - 32)
                    FPSAmmo(ctx: ctx, compact: true)
                    Rectangle().fill(pal.line).frame(height: DS.hairline)
                    FPSFeed(ctx: ctx, limit: 10, alignment: .leading)
                    Spacer(minLength: 0)
                }
                .padding(DS.space(4))
            case .strip:
                HStack(spacing: DS.space(3)) {
                    FPSShield(health: FPSLayout.shield(ctx.droids), width: 150, showLabel: true)
                    Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
                    FPSObjective(droids: ctx.droids, size: 10).fixedSize()
                    Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
                    FPSFeedTicker(ctx: ctx)
                }
                .padding(.horizontal, DS.space(3))
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }
}

private func fpsTime(_ d: Date, _ reduceMotion: Bool) -> Double {
    reduceMotion ? 0 : d.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400)
}

private func fpsColour(_ s: ModeStatus, _ pal: DS.Palette) -> Color { s == .waiting ? pal.accent : pal.status(s) }

// MARK: - Full HUD

struct FPSFullHUD: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @Binding var hovered: String?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let large = ctx.sizeClass == .large
            let trackerR = min(large ? 72 : 54, h * 0.16)
            let target = FPSLayout.target(ctx.droids)
            ZStack {
                FPSVisor(inset: 8).allowsHitTesting(false)
                VStack(spacing: 6) {
                    FPSShield(health: FPSLayout.shield(ctx.droids), width: min(320, w * 0.5), showLabel: true)
                    FPSObjective(droids: ctx.droids, size: 10)
                }
                .position(x: w / 2, y: 40)
                let feedW = min(260, w * 0.36)
                let avoid = [
                    CGRect(x: 0, y: (h - 44 - trackerR * 2 - 22) / h, width: (trackerR * 2 + 44) / w, height: 1),
                    CGRect(x: (w - 20 - feedW) / w, y: (large ? 150.0 - 70 : 120 - 45) / h, width: feedW / w, height: (large ? 140 : 90) / h),
                    CGRect(x: (w - 200) / w, y: (h - 110) / h, width: 200 / w, height: 110 / h),
                    // The reticle and the target's name and distance under it.
                    CGRect(x: 0.5 - 140 / w, y: 0.5 - 45 / h, width: 280 / w, height: 110 / h),
                ]
                ForEach(FPSLayout.waypoints(ctx.droids, now: ctx.now, limit: large ? 6 : 4, avoid: avoid).filter { !$0.isTarget }, id: \.id) { wp in
                    FPSWaypoint(ctx: ctx, waypoint: wp, hovered: $hovered)
                        .position(x: CGFloat(wp.x) * w, y: CGFloat(wp.y) * h)
                }
                FPSReticle(ctx: ctx, target: target, radius: large ? 22 : 18, labelWidth: 220)
                    .position(x: w / 2, y: h / 2)
                FPSFeed(ctx: ctx, limit: large ? 5 : 3, alignment: .trailing)
                    .frame(width: feedW, alignment: .trailing)
                    .position(x: w - 20 - feedW / 2, y: large ? 150 : 120)
                FPSTracker(ctx: ctx, hovered: $hovered, radius: trackerR, showLabel: true)
                    .frame(width: trackerR * 2 + 4, height: trackerR * 2 + 22)
                    .position(x: 22 + trackerR, y: h - 22 - trackerR)
                FPSAmmo(ctx: ctx, compact: !large)
                    .fixedSize()
                    .position(x: w - 22 - (large ? 80 : 64), y: h - 22 - (large ? 38 : 30))
            }
        }
    }
}

// MARK: - Visor

/// A thin visor outline: shallow curves top and bottom, straight sides, clipped corners.
struct FPSVisor: View {
    @Environment(\.modePalette) private var pal
    let inset: CGFloat
    var body: some View {
        Canvas { g, size in
            let w = size.width, h = size.height, i = inset, c: CGFloat = 14
            var p = Path()
            p.move(to: CGPoint(x: i + c, y: i + 6))
            p.addQuadCurve(to: CGPoint(x: w - i - c, y: i + 6), control: CGPoint(x: w / 2, y: i - 4))
            p.addLine(to: CGPoint(x: w - i, y: i + 6 + c))
            p.addLine(to: CGPoint(x: w - i, y: h - i - 6 - c))
            p.addLine(to: CGPoint(x: w - i - c, y: h - i - 6))
            p.addQuadCurve(to: CGPoint(x: i + c, y: h - i - 6), control: CGPoint(x: w / 2, y: h - i + 4))
            p.addLine(to: CGPoint(x: i, y: h - i - 6 - c))
            p.addLine(to: CGPoint(x: i, y: i + 6 + c))
            p.closeSubpath()
            g.stroke(p, with: .color(pal.line), lineWidth: DS.Stroke.line)
        }
    }
}

// MARK: - Shield and objective

struct FPSShield: View {
    @Environment(\.modePalette) private var pal
    let health: Double
    let width: CGFloat
    let showLabel: Bool

    var body: some View {
        let lit = FPSLayout.shieldLit(health)
        let n = FPSLayout.shieldSegments
        let colour = health < 0.5 ? pal.status(.error) : pal.text
        HStack(spacing: DS.space(2)) {
            if showLabel { Text("Shield").dsLabel(pal.faint, size: 9, in: pal).fixedSize() }
            HStack(spacing: 2) {
                ForEach(0..<n, id: \.self) { i in
                    Rectangle()
                        .fill(i < lit ? colour : Color.clear)
                        .overlay(Rectangle().strokeBorder(i < lit ? colour : pal.line, lineWidth: DS.Stroke.line))
                        .frame(height: 7)
                }
            }
            Text("\(Int((health * 100).rounded()))%").font(pal.mono(9)).monospacedDigit().foregroundStyle(health < 0.5 ? pal.status(.error) : pal.text2).fixedSize()
        }
        .frame(width: width)
        .help("Fleet health: errors drain the shield")
    }
}

struct FPSObjective: View {
    @Environment(\.modePalette) private var pal
    let droids: [ModeDroid]
    let size: CGFloat
    var body: some View {
        let waiting = droids.contains { $0.status == .waiting }
        Text(FPSLayout.objective(droids)).dsLabel(waiting ? pal.accent : pal.text2, size: size, in: pal).lineLimit(1).truncationMode(.tail)
    }
}

// MARK: - Reticle

struct FPSReticle: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let target: ModeDroid?
    let radius: CGFloat
    let labelWidth: CGFloat
    var showTitle = true

    var body: some View {
        let colour = target.map { fpsColour($0.status, pal) } ?? pal.text2
        VStack(spacing: 6) {
            Canvas { g, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2), r = radius
                // Four arcs with gaps at the cardinal points.
                for q in 0..<4 {
                    let a0 = Double(q) * 90 + 14, a1 = Double(q) * 90 + 76
                    var p = Path()
                    for (k, a) in stride(from: a0, through: a1, by: 4).enumerated() {
                        let rad = a * .pi / 180
                        let pt = CGPoint(x: c.x + cos(rad) * r, y: c.y + sin(rad) * r)
                        if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                    g.stroke(p, with: .color(colour), lineWidth: DS.Stroke.line)
                }
                for (dx, dy) in [(0.0, -1.0), (0, 1), (-1, 0), (1, 0)] {
                    var t = Path()
                    t.move(to: CGPoint(x: c.x + dx * (r - 5), y: c.y + dy * (r - 5)))
                    t.addLine(to: CGPoint(x: c.x + dx * (r + 5), y: c.y + dy * (r + 5)))
                    g.stroke(t, with: .color(colour), lineWidth: DS.Stroke.line)
                }
                g.fill(Path(ellipseIn: CGRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)), with: .color(colour))
                if target != nil {
                    // Lock brackets.
                    let b = r + 10, l: CGFloat = 6
                    for (sx, sy) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] {
                        var p = Path()
                        p.move(to: CGPoint(x: c.x + sx * b, y: c.y + sy * (b - l)))
                        p.addLine(to: CGPoint(x: c.x + sx * b, y: c.y + sy * b))
                        p.addLine(to: CGPoint(x: c.x + sx * (b - l), y: c.y + sy * b))
                        g.stroke(p, with: .color(colour), lineWidth: DS.Stroke.line)
                    }
                }
            }
            .frame(width: radius * 2 + 26, height: radius * 2 + 26)
            if let t = target {
                Button { ctx.open(t.id) } label: {
                    VStack(spacing: 2) {
                        if showTitle {
                            Text(t.title).font(pal.sans(11)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
                        }
                        Text(t.status == .waiting ? "Needs you · \(FPSLayout.minutes(t, now: ctx.now))m" : "Down · \(FPSLayout.minutes(t, now: ctx.now))m")
                            .dsLabel(colour, size: 9, in: pal)
                    }
                    .frame(maxWidth: labelWidth)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(t.title) · \(t.status.label)")
            } else if let t = FPSLayout.tracking(ctx.droids) {
                Button { ctx.open(t.id) } label: {
                    Text("Tracking · \(t.title)").dsLabel(pal.text2, size: 9, in: pal)
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: labelWidth)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(t.title) · running longest")
            } else {
                Text("No target").dsLabel(pal.faint, size: 9, in: pal)
            }
        }
        .fixedSize()
    }
}

// MARK: - Waypoints

struct FPSWaypoint: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let waypoint: FPSLayout.Waypoint
    @Binding var hovered: String?

    var body: some View {
        let d = ctx.droids.first { $0.id == waypoint.id }
        Button { ctx.open(waypoint.id) } label: {
            VStack(spacing: 2) {
                Text("Needs you · \(waypoint.minutes)m").dsLabel(pal.accent, size: 9, in: pal).fixedSize()
                Canvas { g, size in
                    var p = Path()
                    p.move(to: CGPoint(x: 1, y: 1)); p.addLine(to: CGPoint(x: size.width / 2, y: size.height - 1))
                    p.addLine(to: CGPoint(x: size.width - 1, y: 1))
                    g.stroke(p, with: .color(pal.accent), lineWidth: hovered == waypoint.id ? DS.Stroke.emphasis : DS.Stroke.line)
                }
                .frame(width: 12, height: 7)
                Text(d?.title ?? "").font(pal.mono(9)).foregroundStyle(hovered == waypoint.id ? pal.text : pal.text2)
                    .lineLimit(1).truncationMode(.tail).frame(maxWidth: 120)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? waypoint.id : (hovered == waypoint.id ? nil : hovered) }
        .help(d.map { "\($0.title) · \($0.status.label)" } ?? "")
    }
}

// MARK: - Motion tracker

struct FPSTracker: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @Binding var hovered: String?
    let radius: CGFloat
    let showLabel: Bool

    var body: some View {
        let blips = FPSLayout.blips(ctx.droids, now: ctx.now)
        VStack(spacing: 4) {
            GeometryReader { geo in
                let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let pts = blips.map { CGPoint(x: c.x + $0.position.x * radius, y: c.y + $0.position.y * radius) }
                Group {
                    if ctx.reduceMotion {
                        Canvas { g, _ in draw(g, c: c, blips: blips, pts: pts, t: 0) }
                    } else {
                        // The pulse crosses the tracker every 2 s; 10 fps keeps it readable.
                        TimelineView(.animation(minimumInterval: 0.1)) { tl in
                            Canvas { g, _ in draw(g, c: c, blips: blips, pts: pts, t: fpsTime(tl.date, false)) }
                        }
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hovered = FPSLayout.hitTest(pts, at: p, radius: 8).map { blips[$0].id }
                    case .ended: hovered = nil
                    }
                }
                .gesture(SpatialTapGesture().onEnded { v in
                    if let i = FPSLayout.hitTest(pts, at: v.location, radius: 8) { ctx.open(blips[i].id) }
                })
                .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? "")
            }
            .frame(width: radius * 2 + 4, height: radius * 2 + 4)
            if showLabel {
                Text("Tracker · \(blips.count)").dsLabel(pal.faint, size: 9, in: pal)
            }
        }
    }

    private func draw(_ g: GraphicsContext, c: CGPoint, blips: [FPSLayout.Blip], pts: [CGPoint], t: Double) {
        let r = radius
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        g.fill(disc, with: .color(pal.sunken))
        g.stroke(disc, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
        g.stroke(Path(ellipseIn: CGRect(x: c.x - r / 2, y: c.y - r / 2, width: r, height: r)), with: .color(pal.line), lineWidth: DS.Stroke.hairline)
        var cross = Path()
        cross.move(to: CGPoint(x: c.x - r, y: c.y)); cross.addLine(to: CGPoint(x: c.x + r, y: c.y))
        cross.move(to: CGPoint(x: c.x, y: c.y - r)); cross.addLine(to: CGPoint(x: c.x, y: c.y + r))
        g.stroke(cross, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
        // Forward marker.
        var fwd = Path()
        fwd.move(to: CGPoint(x: c.x - 4, y: c.y - r - 1)); fwd.addLine(to: CGPoint(x: c.x, y: c.y - r + 5)); fwd.addLine(to: CGPoint(x: c.x + 4, y: c.y - r - 1))
        g.stroke(fwd, with: .color(pal.text2), lineWidth: DS.Stroke.line)
        if !ctx.reduceMotion {
            let pr = CGFloat(FPSLayout.pulse(t: t, period: DS.Motion.workingArcPeriod)) * r
            g.stroke(Path(ellipseIn: CGRect(x: c.x - pr, y: c.y - pr, width: pr * 2, height: pr * 2)),
                     with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
        }
        let br: CGFloat = blips.count > 24 ? 2.2 : 3
        for (i, b) in blips.enumerated() {
            let range = Double(hypot(b.position.x, b.position.y))
            let o = ctx.reduceMotion ? 1 : FPSLayout.blipBrightness(range: range, t: t, period: DS.Motion.workingArcPeriod)
            let col = fpsColour(b.status, pal)
            let box = CGRect(x: pts[i].x - br, y: pts[i].y - br, width: br * 2, height: br * 2)
            if b.status == .idle {
                g.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(col.opacity(o)), lineWidth: DS.Stroke.line)
            } else {
                g.fill(Path(ellipseIn: box), with: .color(col.opacity(o)))
            }
            if b.id == hovered {
                g.stroke(Path(ellipseIn: box.insetBy(dx: -4, dy: -4)), with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
            }
        }
        // Own position.
        g.fill(Path(CGRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)), with: .color(pal.text))
    }
}

// MARK: - Ammo

struct FPSAmmo: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let compact: Bool

    var body: some View {
        let a = FPSLayout.ammo(ctx.droids, now: ctx.now)
        let ticks = compact ? 16 : 24
        let lit = Int((a.fraction * Double(ticks)).rounded())
        VStack(alignment: .trailing, spacing: 3) {
            Text("Tokens left").dsLabel(pal.faint, size: 9, in: pal)
            Text(FPSLayout.tokens(a.left)).font(pal.mono(compact ? 20 : 26)).monospacedDigit().foregroundStyle(pal.text)
            HStack(spacing: 2) {
                ForEach(0..<ticks, id: \.self) { i in
                    Rectangle().fill(i < lit ? pal.text : pal.line).frame(width: 2, height: compact ? 8 : 10)
                }
            }
            Text("\(FPSLayout.tokens(a.used)) used today").font(pal.mono(9)).foregroundStyle(pal.faint)
        }
        .help("Tokens used today against a \(FPSLayout.tokens(a.budget)) daily budget")
    }
}

// MARK: - Kill feed

struct FPSFeed: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let limit: Int
    let alignment: HorizontalAlignment

    var body: some View {
        let feed = FPSLayout.killFeed(ctx.droids, now: ctx.now, limit: limit)
        VStack(alignment: alignment, spacing: 4) {
            ForEach(feed, id: \.id) { f in
                Button { ctx.open(f.id) } label: {
                    HStack(spacing: DS.space(1)) {
                        Text(f.mark).font(pal.mono(9)).foregroundStyle(pal.status(f.status))
                        Text(f.text).font(pal.sans(11)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
                        Text(f.age).font(pal.mono(9)).foregroundStyle(pal.faint).fixedSize()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct FPSFeedTicker: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var width: CGFloat = 0

    var body: some View {
        let feed = FPSLayout.killFeed(ctx.droids, now: ctx.now, limit: 8)
        GeometryReader { geo in
            if feed.isEmpty {
                Text("Feed quiet").dsLabel(pal.faint, size: 9, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let row = HStack(spacing: DS.space(5)) {
                    ForEach(feed, id: \.id) { f in
                        HStack(spacing: DS.space(1)) {
                            Text(f.mark).font(pal.mono(9)).foregroundStyle(pal.status(f.status))
                            Text(f.text).font(pal.sans(11)).foregroundStyle(pal.text2)
                        }
                    }
                }
                .fixedSize()
                .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width } })
                if ctx.reduceMotion || width <= geo.size.width {
                    row.frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                        let span = Double(width + geo.size.width)
                        let x = (tl.date.timeIntervalSinceReferenceDate * 30).truncatingRemainder(dividingBy: span)
                        row.offset(x: geo.size.width - CGFloat(x))
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                    }
                }
            }
        }
        .clipped()
    }
}

#Preview("FPS · strip") { FPSView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("FPS · column") { FPSView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("FPS · compact") { FPSView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("FPS · regular") { FPSView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("FPS · large") { FPSView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("FPS · 60") { FPSView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("FPS · empty") { FPSView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
