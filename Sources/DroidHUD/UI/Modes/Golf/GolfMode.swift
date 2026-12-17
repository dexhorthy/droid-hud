import DroidHUDCore
import SwiftUI

enum GolfMode {
    static let descriptor = ModeDescriptor(
        id: "golf", name: "Golf",
        blurb: "A course from above: droids are balls, holes are tasks done, bunkers are errors, a ? flag needs you.",
        symbol: "flag", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(GolfModeView(ctx: $0)) })
}

struct GolfModeView: View {
    let ctx: ModeContext
    @State private var hovered: String?
    /// When each droid started needing you, so its flag ripples once on entry and then holds still.
    @State private var flagSince: [String: Date] = [:]
    @State private var rippleTick = 0

    private var pal: DS.Palette { ctx.palette }
    private var flags: Int { ctx.droids.filter { $0.status == .waiting }.count }
    private var holed: Int { GolfLayout.holed(ctx.droids) }
    private var inPlay: Int { ctx.droids.count - holed }

    private var radius: Double {
        switch ctx.sizeClass {
        case .strip: return 4.5
        case .column, .compact: return 5
        case .regular: return 6
        case .large: return 7
        }
    }

    var body: some View {
        Group {
            if ctx.sizeClass == .strip { strip } else { board }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(pal.bg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Golf. \(GolfLayout.tally(ctx.droids))")
        .onAppear { syncFlags(initial: true) }
        .onChange(of: ctx.droids.filter { $0.status == .waiting }.map(\.id)) { _, _ in syncFlags(initial: false) }
    }

    /// Droids already waiting when the view appears don't ripple; ones that start waiting later do, once.
    private func syncFlags(initial: Bool) {
        let waiting = Set(ctx.droids.filter { $0.status == .waiting }.map(\.id))
        var next = flagSince.filter { waiting.contains($0.key) }
        let now = Date()
        var fresh = false
        for id in waiting where next[id] == nil {
            next[id] = initial ? .distantPast : now
            fresh = fresh || !initial
        }
        flagSince = next
        if fresh {
            // Re-render after the ripple so the timeline can pause again.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { rippleTick += 1 }
        }
    }

    // MARK: Layouts

    private var board: some View {
        let pad = ctx.sizeClass == .regular || ctx.sizeClass == .large ? DS.space(4) : DS.space(3)
        return VStack(alignment: .leading, spacing: DS.space(2)) {
            HStack(spacing: DS.space(2)) {
                Text("COURSE").dsLabel(pal.faint, in: pal)
                Spacer(minLength: DS.space(1))
                if flags > 0 { Text("\(flags) NEED\(flags == 1 ? "S" : "") YOU").dsLabel(pal.accent, in: pal).lineLimit(1) }
                if flags == 0 || ctx.size.width >= 400 {
                    Text(ctx.droids.isEmpty ? "EMPTY" : "\(inPlay) IN PLAY").dsLabel(pal.faint, in: pal).lineLimit(1)
                }
            }
            .frame(height: 16)
            course
            footer
        }
        .padding(pad)
    }

    private var strip: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 600
            HStack(spacing: DS.space(3)) {
                if wide {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("COURSE").dsLabel(pal.faint, in: pal)
                        if flags > 0 {
                            Text("\(flags) NEED\(flags == 1 ? "S" : "") YOU").dsLabel(pal.accent, in: pal)
                        } else {
                            Text(ctx.droids.isEmpty ? "EMPTY" : "\(inPlay) IN PLAY").dsLabel(pal.text2, in: pal)
                        }
                    }
                    .frame(width: 104, alignment: .leading)
                }
                course
            }
            .padding(.horizontal, DS.space(3))
            .padding(.vertical, DS.space(1))
        }
    }

    private var footer: some View {
        let tee = ctx.droids.filter { $0.status == .idle }.count
        let sand = ctx.droids.filter { $0.status == .error }.count
        let row = { (bunker: String, spacing: CGFloat) in
            HStack(spacing: spacing) {
                Text("TEE \(tee)").dsLabel(tee > 0 ? pal.text2 : pal.faint, in: pal)
                Text("\(bunker) \(sand)").dsLabel(sand > 0 ? pal.error : pal.faint, in: pal)
                Spacer(minLength: DS.space(1))
                Text("\(holed) HOLED").dsLabel(holed > 0 ? pal.text2 : pal.faint, in: pal)
                    .contentTransition(ctx.reduceMotion ? .identity : .numericText())
            }
        }
        return ViewThatFits(in: .horizontal) {
            row("BUNKER", DS.space(3))
            row("SAND", DS.space(2))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
        .frame(height: 16)
        .animation(ctx.reduceMotion ? nil : DS.Motion.slow, value: holed)
    }

    // MARK: Course

    private var course: some View {
        GeometryReader { geo in
            let inset = 2.0
            let w = max(0, Double(geo.size.width) - 2 * inset), h = max(0, Double(geo.size.height) - 2 * inset)
            let layout = GolfLayout.course(ctx.droids, width: w, height: h, radius: radius, now: ctx.now)
            ZStack(alignment: .topLeading) {
                CourseCanvas(course: layout, inset: inset, hovered: hovered, reduceMotion: ctx.reduceMotion,
                             flagSince: flagSince, tick: rippleTick, pal: pal, strip: ctx.sizeClass == .strip,
                             showPaths: layout.balls.count <= 24 && ctx.sizeClass != .strip,
                             labels: labelPolicy(count: layout.balls.filter { $0.area != .tee }.count))
                if ctx.droids.isEmpty {
                    Text("Course is empty").font(pal.sans(11)).foregroundStyle(pal.text2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if layout.hidden > 0 {
                    Text("+\(layout.hidden)").font(pal.mono(9)).foregroundStyle(pal.text2)
                        .padding(.horizontal, 4).background(pal.bg)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    hovered = layout.index(at: .init(x: Double(p.x) - inset, y: Double(p.y) - inset)).map { layout.balls[$0].droid.id }
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let i = layout.index(at: .init(x: Double(v.location.x) - inset, y: Double(v.location.y) - inset)) {
                    ctx.open(layout.balls[i].droid.id)
                }
            })
            .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \(Self.word($0.status))" } ?? "")
        }
    }

    /// Which balls get a title beside them: everyone at regular and large while that stays legible,
    /// otherwise only the ones that need you. The strip relies on tooltips.
    private func labelPolicy(count: Int) -> CourseLabels {
        switch ctx.sizeClass {
        case .strip: return .none
        case .column, .compact: return count <= 16 ? .all(maxChars: 12) : .flags(maxChars: 12)
        case .regular: return count <= 24 ? .all(maxChars: 16) : .flags(maxChars: 14)
        case .large: return count <= 24 ? .all(maxChars: 22) : .flags(maxChars: 18)
        }
    }

    static func word(_ s: ModeStatus) -> String {
        switch s {
        case .waiting: return "flag up: needs you"
        case .working: return "on the fairway"
        case .idle: return "on the tee"
        case .error: return "in the bunker"
        case .done: return "holed"
        }
    }
}

enum CourseLabels {
    case none
    case flags(maxChars: Int)
    case all(maxChars: Int)
}

/// The course, drawn in one Canvas so 60 balls cost one layer.
private struct CourseCanvas: View {
    let course: GolfLayout.Course
    let inset: Double
    let hovered: String?
    let reduceMotion: Bool
    let flagSince: [String: Date]
    let tick: Int
    let pal: DS.Palette
    let strip: Bool
    let showPaths: Bool
    let labels: CourseLabels

    var body: some View {
        let now = Date()
        let rippling = !reduceMotion
            && flagSince.values.contains { GolfLayout.entryRipple(elapsed: now.timeIntervalSince($0)) != nil }
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !rippling)) { tl in
            Canvas { gc, _ in
                gc.translateBy(x: inset, y: inset)
                grounds(in: &gc)
                if showPaths { paths(in: &gc) }
                for (i, b) in course.balls.enumerated() { draw(b, i, date: tl.date, in: &gc) }
                drawLabels(in: &gc)
            }
        }
        .allowsHitTesting(false)
    }

    private func cg(_ r: GolfLayout.Rect) -> CGRect { CGRect(x: r.x, y: r.y, width: r.w, height: r.h) }
    private func pt(_ p: GolfLayout.Point) -> CGPoint { CGPoint(x: p.x, y: p.y) }
    private func ring(_ c: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }

    private func grounds(in gc: inout GraphicsContext) {
        let g = course.grounds
        let tee = cg(g.tee), fair = cg(g.fairway), sand = cg(g.bunker), green = cg(g.green)
        let fairR = min(24, min(fair.width, fair.height) * 0.3)
        gc.stroke(Path(roundedRect: tee, cornerRadius: DS.Radius.sm), with: .color(pal.line), lineWidth: DS.Stroke.line)
        gc.stroke(Path(roundedRect: fair, cornerRadius: fairR), with: .color(pal.line), lineWidth: DS.Stroke.line)
        // Sand: a stipple of faint dots inside the bunker outline.
        let sandR = min(16, min(sand.width, sand.height) * 0.35)
        let sandPath = Path(roundedRect: sand, cornerRadius: sandR)
        gc.stroke(sandPath, with: .color(pal.line), style: StrokeStyle(lineWidth: DS.Stroke.line, dash: [3, 3]))
        var dots = Path()
        let step = 7.0
        var y = sand.minY + step / 2
        var row = 0
        while y < sand.maxY {
            var x = sand.minX + (row % 2 == 0 ? step / 2 : step)
            while x < sand.maxX {
                dots.addEllipse(in: CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2))
                x += step
            }
            y += step; row += 1
        }
        gc.drawLayer { l in
            l.clip(to: sandPath)
            l.fill(dots, with: .color(pal.faint.opacity(0.7)))
        }
        // The green, its cup and the flagstick (never orange: the pin is not a request).
        let d = min(green.width, green.height) - 4
        let gRect = CGRect(x: green.midX - d / 2, y: green.midY - d / 2, width: d, height: d)
        gc.stroke(Path(ellipseIn: gRect), with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
        let cup = CGPoint(x: gRect.midX, y: gRect.midY + d * (strip ? 0.18 : 0.22))
        gc.fill(ring(cup, max(2, d * 0.05)), with: .color(pal.text))
        var stick = Path()
        let top = CGPoint(x: cup.x, y: cup.y - d * (strip ? 0.5 : 0.42))
        stick.move(to: cup); stick.addLine(to: top)
        gc.stroke(stick, with: .color(pal.text2), lineWidth: DS.Stroke.line)
        var pennant = Path()
        let pw = max(6, d * 0.16), ph = max(4, d * 0.1)
        pennant.move(to: top); pennant.addLine(to: CGPoint(x: top.x + pw, y: top.y + ph / 2))
        pennant.addLine(to: CGPoint(x: top.x, y: top.y + ph)); pennant.closeSubpath()
        gc.fill(pennant, with: .color(pal.text2))
        // Holed count on the green.
        let size = strip ? 13.0 : max(13, min(30, d * 0.2))
        let count = gc.resolve(Text("\(course.holed)").font(pal.mono(size)).foregroundStyle(pal.text))
        if strip {
            gc.draw(count, at: CGPoint(x: gRect.maxX + 2, y: green.midY), anchor: .leading)
        } else {
            gc.draw(count, at: CGPoint(x: gRect.midX - max(4, d * 0.06), y: gRect.midY - d * 0.02), anchor: .trailing)
            let word = gc.resolve(Text("HOLED").font(pal.mono(9)).tracking(1.2).foregroundStyle(pal.faint))
            gc.draw(word, at: CGPoint(x: gRect.midX, y: gRect.maxY + 2), anchor: .top)
        }
        if !strip {
            if tee.height > 24 {
                gc.draw(Text("TEE").font(pal.mono(8)).tracking(1).foregroundStyle(pal.faint),
                        at: CGPoint(x: tee.minX + 4, y: tee.minY + 3), anchor: .topLeading)
            }
            if sand.height > 24 {
                gc.draw(Text("BUNKER").font(pal.mono(8)).tracking(1).foregroundStyle(pal.faint),
                        at: CGPoint(x: sand.minX + 6, y: sand.minY + 3), anchor: .topLeading)
            }
        }
    }

    /// Hairline shot paths from the tee to each ball on the fairway.
    private func paths(in gc: inout GraphicsContext) {
        let t = cg(course.grounds.tee)
        let start = CGPoint(x: t.midX, y: t.midY)
        for b in course.balls where b.area == .fairway {
            let c = pt(b.center)
            var p = Path()
            p.move(to: start)
            let mid = CGPoint(x: (start.x + c.x) / 2, y: (start.y + c.y) / 2)
            let ctrl = course.grounds.vertical ? CGPoint(x: mid.x + 14, y: mid.y) : CGPoint(x: mid.x, y: mid.y - 14)
            p.addQuadCurve(to: c, control: ctrl)
            let color = b.droid.status == .waiting ? pal.accent.opacity(0.5) : pal.line
            gc.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: [2, 3]))
        }
    }

    private func draw(_ b: GolfLayout.Ball, _ i: Int, date: Date, in gc: inout GraphicsContext) {
        let c = pt(b.center), r = course.radius
        switch b.droid.status {
        case .working:
            gc.fill(ring(c, r), with: .color(pal.text))
        case .idle:
            gc.stroke(ring(c, r), with: .color(pal.faint), style: StrokeStyle(lineWidth: DS.Stroke.line, dash: [2, 2]))
            gc.fill(ring(c, r * 0.3), with: .color(pal.faint))
        case .error:
            gc.stroke(ring(c, r), with: .color(pal.error), lineWidth: DS.Stroke.line)
            var x = Path()
            let k = r * 0.45
            x.move(to: CGPoint(x: c.x - k, y: c.y - k)); x.addLine(to: CGPoint(x: c.x + k, y: c.y + k))
            x.move(to: CGPoint(x: c.x + k, y: c.y - k)); x.addLine(to: CGPoint(x: c.x - k, y: c.y + k))
            gc.stroke(x, with: .color(pal.error), lineWidth: DS.Stroke.line)
        case .waiting:
            gc.fill(ring(c, r), with: .color(pal.accent))
            if let f = course.flag(i) {
                var pole = Path()
                pole.move(to: CGPoint(x: c.x, y: c.y - r)); pole.addLine(to: CGPoint(x: c.x, y: f.y))
                gc.stroke(pole, with: .color(pal.accent), lineWidth: DS.Stroke.line)
                let pr = CGRect(x: c.x + 0.5, y: f.y, width: f.w - 1, height: min(f.h * 0.6, max(8, r * 1.7)))
                gc.fill(Path(pr), with: .color(pal.accent))
                let q = gc.resolve(Text("?").font(pal.mono(max(7, pr.height - 1), weight: .medium)).foregroundStyle(pal.onAccent))
                gc.draw(q, at: CGPoint(x: pr.midX, y: pr.midY), anchor: .center)
            }
            if !reduceMotion, let since = flagSince[b.droid.id],
               let ph = GolfLayout.entryRipple(elapsed: date.timeIntervalSince(since)) {
                gc.stroke(ring(c, r * (1 + 0.8 * ph)), with: .color(pal.accent.opacity(1 - ph)), lineWidth: DS.Stroke.line)
            }
        case .done:
            break
        }
        if b.droid.id == hovered {
            gc.stroke(ring(c, r + 3), with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
        }
    }

    private func drawLabels(in gc: inout GraphicsContext) {
        let maxChars: Int
        let flagsOnly: Bool
        switch labels {
        case .none: return
        case .flags(let n): maxChars = n; flagsOnly = true
        case .all(let n): maxChars = n; flagsOnly = false
        }
        let texts: [GraphicsContext.ResolvedText?] = course.balls.map { b in
            let d = b.droid
            guard !flagsOnly || d.status == .waiting else { return nil }
            // A crowded tee stays unlabelled; its balls are waiting, not news.
            if d.status == .idle && course.balls.count > 12 { return nil }
            let ink: Color = d.status == .waiting ? pal.accent : d.status == .error ? pal.error
                : d.status == .idle ? pal.faint : pal.text2
            return gc.resolve(Text(GolfLayout.shortTitle(d.title, max: maxChars)).font(pal.mono(9)).foregroundStyle(ink))
        }
        let sizes: [(w: Double, h: Double)?] = texts.map { t in
            t.map { let s = $0.measure(in: CGSize(width: 400, height: 40)); return (w: Double(s.width), h: Double(s.height)) }
        }
        let g = course.grounds
        let bounds = GolfLayout.Rect(x: 0, y: 0, w: max(g.green.maxX, g.bunker.maxX), h: max(g.tee.maxY, g.bunker.maxY, g.green.maxY))
        let rects = GolfLayout.labels(course, sizes: sizes, bounds: bounds, avoid: [g.disc])
        for (i, rect) in rects.enumerated() {
            guard let rect, let text = texts[i] else { continue }
            gc.draw(text, at: CGPoint(x: rect.x, y: rect.y), anchor: .topLeading)
        }
    }
}

private func golfPreview(_ size: HUDSizeClass, count: Int = 12, palette: DS.Palette = .dark) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count), palette: palette)
    return GolfModeView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Golf · strip") { golfPreview(.strip) }
#Preview("Golf · column") { golfPreview(.column) }
#Preview("Golf · compact") { golfPreview(.compact) }
#Preview("Golf · regular") { golfPreview(.regular) }
#Preview("Golf · large") { golfPreview(.large) }
#Preview("Golf · large · 60") { golfPreview(.large, count: 60) }
#Preview("Golf · regular · 1") { golfPreview(.regular, count: 1) }
#Preview("Golf · regular · empty") { golfPreview(.regular, count: 0) }
#Preview("Golf · regular · light") { golfPreview(.regular, palette: .light) }
