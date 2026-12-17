import DroidHUDCore
import SwiftUI

enum InvadersMode {
    static let descriptor = ModeDescriptor(
        id: "invaders", name: "Invaders",
        blurb: "A marching formation, one row per workstream; droids that need you drop toward the cannon.",
        symbol: "gamecontroller", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(InvadersView(ctx: $0)) })
}

struct InvadersView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var narrow: Bool { ctx.sizeClass == .compact || ctx.sizeClass == .column }
    private var roomy: Bool { ctx.sizeClass == .regular || ctx.sizeClass == .large }
    private var padding: CGFloat {
        switch ctx.sizeClass {
        case .strip: return DS.space(1)
        case .compact, .column: return DS.space(2)
        case .regular, .large: return DS.space(3)
        }
    }
    private var maxCell: CGFloat {
        switch ctx.sizeClass {
        case .strip: return 12
        case .compact: return 18
        case .column: return 20
        case .regular: return 28
        case .large: return 40
        }
    }
    /// Left gutter for workstream names.
    private var gutter: CGFloat { roomy ? 76 : 0 }
    /// Height of the cannon zone under the formation.
    private var cannonZone: CGFloat { isStrip ? 0 : 22 }

    var body: some View {
        let droids = ctx.droids
        Group {
            if isStrip {
                HStack(spacing: DS.space(3)) {
                    Text("Invaders").dsLabel(pal.text2, in: pal)
                    field(droids)
                    summary(droids).frame(width: 190, alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header(droids)
                    field(droids)
                    if roomy { legend }
                }
            }
        }
        .padding(.horizontal, isStrip ? DS.space(3) : padding)
        .padding(.vertical, padding)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }

    // MARK: Chrome

    private func header(_ droids: [ModeDroid]) -> some View {
        HStack(spacing: DS.space(2)) {
            if let d = droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: DS.space(1))
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            } else {
                Text("Invaders").dsLabel(pal.text2, in: pal).lineLimit(1)
                Spacer(minLength: DS.space(1))
                summary(droids)
            }
        }
        .frame(height: 16)
    }

    private func summary(_ droids: [ModeDroid]) -> some View {
        let waiting = droids.filter { $0.status == .waiting }.count
        let done = droids.filter { $0.status == .done }.count
        let left = droids.count - done
        return HStack(spacing: DS.space(2)) {
            if isStrip, let d = droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.mono(10)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
            } else {
                Text(verbatim: narrow ? "\(InvadersLayout.score(done: done))" : "Score \(InvadersLayout.score(done: done))")
                    .dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
                if !narrow && !isStrip { Text("\(left) left").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit() }
                if waiting > 0 {
                    Text(narrow ? "\(waiting) need" : "\(waiting) need you").dsLabel(pal.accent, size: 9, in: pal).monospacedDigit()
                }
            }
        }
        .lineLimit(1)
    }

    private var legend: some View {
        HStack(spacing: DS.space(3)) {
            ForEach(ModeStatus.allCases, id: \.self) { s in
                HStack(spacing: DS.space(1)) {
                    Canvas { g, size in
                        Self.legendGlyph(s, in: &g, size: size, pal: pal)
                    }
                    .frame(width: 12, height: 10)
                    Text(s.label).dsLabel(pal.text2, size: 9, in: pal).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if ctx.sizeClass == .large { Text("Dropped = needs you · upside down = error").dsLabel(pal.faint, size: 9, in: pal).lineLimit(1) }
        }
    }

    // MARK: Field

    private func groups(_ droids: [ModeDroid]) -> [InvadersLayout.Group] {
        let base = isStrip
            ? [InvadersLayout.Group(name: "all", members: Array(droids.indices))]
            : InvadersLayout.groups(workstreams: droids.map(\.workstream), maxGroups: narrow ? 4 : 6)
        return InvadersLayout.formation(base, done: { droids[$0].status == .done },
                                        lastActivity: { droids[$0].lastActivity })
    }

    private struct Scene {
        let groups: [InvadersLayout.Group]
        let layout: InvadersLayout.Layout
        /// Centre y of each droid that needs you, by droid index.
        let drops: [Int: CGFloat]
        /// The droid the cannon tracks: the one that has waited longest.
        let target: Int?
    }

    private func scene(_ droids: [ModeDroid], in size: CGSize) -> Scene {
        let groups = groups(droids)
        let layout = InvadersLayout.layout(groups: groups, in: size, gutter: gutter, bottom: cannonZone,
                                           maxCell: maxCell, share: isStrip ? 1 : 0.5, centered: isStrip)
        let waiting = layout.slots.map(\.index).filter { droids[$0].status == .waiting }
            .map { (index: $0, wait: ctx.now.timeIntervalSince(droids[$0].lastActivity ?? ctx.now)) }
        let target = waiting.max { a, b in a.wait < b.wait || (a.wait == b.wait && a.index > b.index) }?.index
        return Scene(groups: groups, layout: layout, drops: InvadersLayout.descents(layout, waiting: waiting), target: target)
    }

    private func field(_ droids: [ModeDroid]) -> some View {
        GeometryReader { geo in
            let scene = scene(droids, in: geo.size)
            let layout = scene.layout
            let animate = !ctx.reduceMotion && !droids.isEmpty
            TimelineView(.periodic(from: .distantPast, by: InvadersLayout.stepPeriod)) { tl in
                let step = animate ? InvadersLayout.step(at: tl.date.timeIntervalSinceReferenceDate) : 0
                ZStack(alignment: .topLeading) {
                    Canvas { g, size in
                        draw(in: &g, size: size, scene: scene, droids: droids, step: step)
                    }
                    ForEach(layout.slots, id: \.index) { s in
                        let d = droids[s.index]
                        Color.clear
                            .frame(width: layout.pitchX, height: layout.pitchY)
                            .contentShape(Rectangle())
                            .position(position(s, scene, step))
                            .onTapGesture { ctx.open(d.id) }
                            .onHover { inside in
                                if inside { hovered = d.id; ctx.focus(d.id) } else if hovered == d.id { hovered = nil }
                            }
                            .help("\(d.title) · \(d.status.label)")
                    }
                    if droids.isEmpty {
                        Text("Sky is clear").dsLabel(pal.text2, in: pal)
                            .frame(width: geo.size.width, height: max(geo.size.height - cannonZone, 0))
                    }
                }
            }
        }
    }

    /// Where an invader is drawn: its slot moved by the formation's step, or its descent if it needs you.
    private func position(_ s: InvadersLayout.Slot, _ scene: Scene, _ step: Int) -> CGPoint {
        CGPoint(x: s.center.x + CGFloat(step) * scene.layout.stepSize, y: scene.drops[s.index] ?? s.center.y)
    }

    private func draw(in g: inout GraphicsContext, size: CGSize, scene: Scene, droids: [ModeDroid], step: Int) {
        let layout = scene.layout
        let c = layout.cell
        let shift = CGFloat(step) * layout.stepSize
        // Workstream names in the gutter.
        if gutter > 0 && !isStrip {
            for (i, y) in layout.groupY.enumerated() where i < scene.groups.count && scene.groups[i].slotCount > 0 {
                let name = Text(Self.short(scene.groups[i].name.uppercased(), max: 12)).font(pal.mono(9)).foregroundColor(pal.faint)
                g.draw(name, at: CGPoint(x: 0, y: y), anchor: .leading)
            }
        }
        // Invaders; a finished one leaves a small burst with its score.
        for s in layout.slots {
            let d = droids[s.index]
            let p = position(s, scene, step)
            if d.status == .done {
                Self.burst(in: &g, at: p, size: c, pal: pal)
                if c >= 16 {
                    g.draw(Text(verbatim: "100").font(pal.mono(8)).foregroundColor(pal.faint),
                           at: CGPoint(x: p.x, y: p.y + c * 0.75), anchor: .center)
                }
                continue
            }
            if d.status == .waiting, scene.drops[s.index] != nil, c >= 8 {
                // A hairline marks the empty slot it left in the formation.
                let home = CGPoint(x: s.center.x + shift, y: s.center.y)
                var trail = Path()
                trail.move(to: CGPoint(x: home.x, y: home.y + c * 0.5))
                trail.addLine(to: CGPoint(x: p.x, y: p.y - c * 0.6))
                g.stroke(trail, with: .color(pal.line), style: StrokeStyle(lineWidth: 0.5, dash: [1, 3]))
            }
            let legsOut = (d.status == .working || d.status == .waiting) && step % 2 == 1
            Self.sprite(in: &g, center: p, width: c, color: Self.color(d.status, pal: pal),
                        legsOut: legsOut, flipped: d.status == .error)
            if d.id == hovered {
                let r = CGRect(x: p.x - c * 0.75, y: p.y - c * 0.65, width: c * 1.5, height: c * 1.3)
                g.stroke(Path(roundedRect: r, cornerRadius: 2), with: .color(pal.text), lineWidth: 1)
            }
            if let pr = d.progress, d.status == .working, c >= 14 {
                let bar = CGRect(x: p.x - c / 2, y: p.y + c * 0.5, width: c, height: 1)
                g.fill(Path(bar), with: .color(pal.line))
                g.fill(Path(CGRect(x: bar.minX, y: bar.minY, width: c * CGFloat(min(max(pr, 0), 1)), height: 1)),
                       with: .color(pal.status(.working)))
            }
        }
        // Older finished droids fold into "+N" at the end of their row.
        for (gi, p) in layout.more where gi < scene.groups.count {
            let n = scene.groups[gi].collapsed
            g.draw(Text(verbatim: "+\(n)").font(pal.mono(c >= 12 ? 9 : 8)).foregroundColor(pal.faint),
                   at: CGPoint(x: p.x + shift, y: p.y), anchor: .center)
        }
        guard !isStrip else { return }
        // Cannon line: the cannon tracks the droid that has waited longest and aims at it.
        let baseY = size.height - 3
        var base = Path()
        base.move(to: CGPoint(x: 0, y: baseY)); base.addLine(to: CGPoint(x: size.width, y: baseY))
        g.stroke(base, with: .color(pal.lineStrong), lineWidth: 1)
        let target = scene.target.flatMap { i in layout.slots.first { $0.index == i } }.map { position($0, scene, step) }
        let cx = min(max(target?.x ?? size.width / 2, 9), size.width - 9)
        let body = CGRect(x: cx - 8, y: baseY - 7, width: 16, height: 6)
        let barrel = CGRect(x: cx - 1.5, y: baseY - 11, width: 3, height: 4)
        g.fill(Path(body), with: .color(pal.surface))
        g.stroke(Path(body), with: .color(pal.text2), lineWidth: 1)
        g.fill(Path(barrel), with: .color(pal.text2))
        if let t = target, t.y + c * 0.6 < baseY - 13 {
            var aim = Path()
            aim.move(to: CGPoint(x: cx, y: baseY - 13))
            aim.addLine(to: CGPoint(x: t.x, y: t.y + c * 0.6))
            g.stroke(aim, with: .color(pal.line), style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
        }
        // The hovered invader's title sits on the cannon line.
        if let d = droids.first(where: { $0.id == hovered }), ctx.sizeClass != .compact {
            let fit = Int((size.width - 4) / 5.5)
            let label = Text(Self.short(d.title, max: min(fit, 40))).font(pal.mono(9))
                .foregroundColor(d.status == .waiting ? pal.accent : pal.text)
            g.draw(label, at: CGPoint(x: 0, y: baseY - 8), anchor: .leading)
        }
    }
    static func short(_ s: String, max n: Int) -> String { s.count <= n ? s : String(s.prefix(max(n - 1, 1))) + "…" }

    static func color(_ s: ModeStatus, pal: DS.Palette) -> Color {
        switch s {
        case .waiting: return pal.accent
        case .idle: return pal.faint
        default: return pal.status(s)
        }
    }

    // A 9x7 pixel invader in two leg poses.
    private static let body: [String] = ["..#...#..", "...#.#...", "..#####..", ".##.#.##.", "#########"]
    private static let legsIn: [String] = ["#.#...#.#", "...#.#..."]
    private static let legsOut: [String] = ["..#...#..", ".#.....#."]

    /// Draws the invader `width` wide, centred on `center`; error invaders are drawn upside down.
    static func sprite(in g: inout GraphicsContext, center: CGPoint, width: CGFloat, color: Color,
                       legsOut out: Bool, flipped: Bool) {
        let rows = body + (out ? legsOut : legsIn)
        let px = width / 9
        let h = px * CGFloat(rows.count)
        var path = Path()
        for (r, row) in rows.enumerated() {
            let rr = flipped ? rows.count - 1 - r : r
            for (k, ch) in row.enumerated() where ch == "#" {
                path.addRect(CGRect(x: center.x - width / 2 + CGFloat(k) * px, y: center.y - h / 2 + CGFloat(rr) * px,
                                    width: px, height: px))
            }
        }
        g.fill(path, with: .color(color))
    }

    /// Four short hairlines where a finished invader popped.
    static func burst(in g: inout GraphicsContext, at p: CGPoint, size c: CGFloat, pal: DS.Palette) {
        var path = Path()
        let a = c * 0.18, b = c * 0.38
        for (dx, dy) in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
            path.move(to: CGPoint(x: p.x + a * dx, y: p.y + a * dy))
            path.addLine(to: CGPoint(x: p.x + b * dx, y: p.y + b * dy))
        }
        g.stroke(path, with: .color(pal.faint), lineWidth: 1)
    }

    static func legendGlyph(_ s: ModeStatus, in g: inout GraphicsContext, size: CGSize, pal: DS.Palette) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        if s == .done { burst(in: &g, at: c, size: 11, pal: pal); return }
        sprite(in: &g, center: c, width: 9, color: color(s, pal: pal), legsOut: false, flipped: s == .error)
    }
}

#Preview("Invaders · strip") { InvadersView(ctx: .demo(.strip)) }
#Preview("Invaders · column") { InvadersView(ctx: .demo(.column)) }
#Preview("Invaders · compact") { InvadersView(ctx: .demo(.compact)) }
#Preview("Invaders · regular") { InvadersView(ctx: .demo(.regular)) }
#Preview("Invaders · large") { InvadersView(ctx: .demo(.large)) }
#Preview("Invaders · 60") { InvadersView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))) }
#Preview("Invaders · empty") { InvadersView(ctx: .demo(.regular, droids: [])) }
