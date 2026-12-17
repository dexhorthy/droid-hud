import DroidHUDCore
import SwiftUI

enum FishingMode {
    static let descriptor = ModeDescriptor(
        id: "fishing", name: "Fishing",
        blurb: "A calm pond from above: droids are bobbers, a bite means one needs you.",
        symbol: "water.waves", category: .ambient, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(FishingModeView(ctx: $0)) })
}

struct FishingModeView: View {
    private var pal: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var hovered: String?
    /// When each droid started needing you, so its bite ripples once on entry and then holds still.
    @State private var biteSince: [String: Date] = [:]
    @State private var rippleTick = 0

    private var bites: Int { ctx.droids.filter { $0.status == .waiting }.count }
    private var caught: Int { FishingLayout.creel(ctx.droids) }
    private var linesOut: Int { ctx.droids.count - caught }

    private var radius: Double {
        switch ctx.sizeClass {
        case .strip: return 5
        case .column, .compact: return 6
        case .regular: return 8
        case .large: return 9
        }
    }

    var body: some View {
        Group {
            if ctx.sizeClass == .strip { strip } else { board }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(pal.bg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fishing. \(FishingLayout.tally(ctx.droids))")
        .onAppear { syncBites(initial: true) }
        .onChange(of: ctx.droids.filter { $0.status == .waiting }.map(\.id)) { _, _ in syncBites(initial: false) }
    }

    /// Droids already waiting when the view appears don't ripple; ones that start waiting later do, once.
    private func syncBites(initial: Bool) {
        let waiting = Set(ctx.droids.filter { $0.status == .waiting }.map(\.id))
        var next = biteSince.filter { waiting.contains($0.key) }
        let now = Date()
        var fresh = false
        for id in waiting where next[id] == nil {
            next[id] = initial ? .distantPast : now
            fresh = fresh || !initial
        }
        biteSince = next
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
                Text("POND").dsLabel(pal.faint, in: pal)
                Spacer(minLength: DS.space(1))
                if bites > 0 { Text(bites == 1 ? "1 BITE" : "\(bites) BITES").dsLabel(pal.accent, in: pal).lineLimit(1) }
                if bites == 0 || ctx.size.width >= 400 {
                    Text(ctx.droids.isEmpty ? "CALM" : "\(linesOut) \(linesOut == 1 ? "LINE" : "LINES") OUT")
                        .dsLabel(pal.faint, in: pal).lineLimit(1)
                }
            }
            .frame(height: 16)
            pond
            creelRow
        }
        .padding(pad)
    }

    private var strip: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 600
            HStack(spacing: DS.space(3)) {
                if wide {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("POND").dsLabel(pal.faint, in: pal)
                        if bites > 0 {
                            Text(bites == 1 ? "1 BITE" : "\(bites) BITES").dsLabel(pal.accent, in: pal)
                        } else {
                            Text(ctx.droids.isEmpty ? "CALM" : "\(linesOut) OUT").dsLabel(pal.text2, in: pal)
                        }
                    }
                    .frame(width: 96, alignment: .leading)
                }
                pond
                HStack(spacing: DS.space(1)) {
                    FishGlyph().stroke(caught > 0 ? pal.text3 : pal.faint, lineWidth: DS.Stroke.line)
                        .frame(width: 16, height: 8)
                    Text("\(caught)").font(pal.mono(13)).foregroundStyle(caught > 0 ? pal.text : pal.faint)
                        .contentTransition(ctx.reduceMotion ? .identity : .numericText())
                }
                .frame(width: 56, alignment: .leading)
                .help("\(caught) in the creel")
            }
            .padding(.horizontal, DS.space(3))
            .padding(.vertical, DS.space(2))
        }
    }

    // MARK: Pond

    private var pond: some View {
        GeometryReader { geo in
            let inset = 4.0
            // Extra room above so a bite's "!" never clips at the pond's top edge.
            let top = inset + radius * 1.6
            let w = Double(geo.size.width) - 2 * inset, h = Double(geo.size.height) - inset - top
            let layout = FishingLayout.pond(ctx.droids, width: max(0, w), height: max(0, h), radius: radius)
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: DS.Radius.lg)
                    .stroke(pal.line, lineWidth: DS.Stroke.line)
                if ctx.droids.isEmpty || (layout.droids.isEmpty && layout.hidden == 0) {
                    Text(ctx.droids.isEmpty ? "Nothing biting" : "Everything's in the creel")
                        .font(pal.sans(11)).foregroundStyle(pal.text2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                PondCanvas(pond: layout, inset: inset, top: top, hovered: hovered, reduceMotion: ctx.reduceMotion,
                           start: ctx.now, biteSince: biteSince, tick: rippleTick, showLines: layout.droids.count <= 24 && ctx.sizeClass != .strip,
                           labels: labelPolicy(count: layout.droids.count))
                if layout.hidden > 0 {
                    Text("+\(layout.hidden)").font(pal.mono(9)).foregroundStyle(pal.text2)
                        .padding(.horizontal, 4).background(pal.bg).padding(4)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    hovered = layout.index(at: .init(x: Double(p.x) - inset, y: Double(p.y) - top)).map { layout.droids[$0].id }
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let i = layout.index(at: .init(x: Double(v.location.x) - inset, y: Double(v.location.y) - top)) {
                    ctx.open(layout.droids[i].id)
                }
            })
            .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \(Self.word($0.status))" } ?? "")
        }
    }

    private var creelRow: some View {
        GeometryReader { geo in
            let labelW: CGFloat = 44, countW: CGFloat = 80, moreW: CGFloat = 28
            let fit = FishingLayout.fish(caught, width: Double(geo.size.width - labelW - countW - moreW - 8), glyph: 16, gap: 4)
            HStack(spacing: 4) {
                Text("CREEL").dsLabel(pal.faint, in: pal).frame(width: labelW, alignment: .leading)
                ForEach(0..<fit.shown, id: \.self) { _ in
                    FishGlyph().stroke(pal.text3, lineWidth: DS.Stroke.line)
                        .frame(width: 16, height: 8)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                if fit.hidden > 0 { Text("+\(fit.hidden)").font(pal.mono(9)).foregroundStyle(pal.text2) }
                Spacer(minLength: 0)
                Text("\(caught) CAUGHT").dsLabel(caught > 0 ? pal.text2 : pal.faint, in: pal).lineLimit(1)
                    .frame(width: countW, alignment: .trailing)
            }
            .frame(maxHeight: .infinity)
            .animation(ctx.reduceMotion ? nil : DS.Motion.slow, value: caught)
        }
        .frame(height: 20)
    }

    /// Which bobbers get a title beside them: everyone at regular and large while that stays legible,
    /// otherwise only bites. The strip has no room, so it relies on tooltips.
    private func labelPolicy(count: Int) -> PondLabels {
        switch ctx.sizeClass {
        case .strip: return .none
        case .column, .compact: return .bites(maxChars: 12)
        case .regular: return count <= 24 ? .all(maxChars: 16) : .bites(maxChars: 14)
        case .large: return count <= 24 ? .all(maxChars: 22) : .bites(maxChars: 18)
        }
    }

    static func word(_ s: ModeStatus) -> String {
        switch s {
        case .waiting: return "a bite: needs you"
        case .working: return "line out"
        case .idle: return "resting"
        case .error: return "snagged"
        case .done: return "in the creel"
        }
    }
}

enum PondLabels {
    case none
    case bites(maxChars: Int)
    case all(maxChars: Int)
}

/// The water, drawn in one Canvas so 60 bobbers cost one layer.
private struct PondCanvas: View {
    @Environment(\.modePalette) private var pal
    let pond: FishingLayout.Pond
    let inset: Double
    let top: Double
    let hovered: String?
    let reduceMotion: Bool
    let start: Date
    let biteSince: [String: Date]
    let tick: Int
    let showLines: Bool
    let labels: PondLabels

    var body: some View {
        let now = Date()
        let rippling = biteSince.values.contains { FishingLayout.entryRipple(elapsed: now.timeIntervalSince($0)) != nil }
        let moving = !reduceMotion && (rippling || pond.droids.contains { $0.status == .working })
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !moving)) { tl in
            Canvas { gc, size in
                let t = reduceMotion ? 0 : tl.date.timeIntervalSince(start) + 1000
                if showLines { lines(in: &gc, size: size, t: t) }
                for (i, d) in pond.droids.enumerated() {
                    draw(d, at: center(i, t: t), t: t, date: tl.date, in: &gc)
                }
                drawLabels(in: &gc, size: size, t: t)
            }
        }
        .allowsHitTesting(false)
    }

    private func center(_ i: Int, t: Double) -> CGPoint {
        let c = pond.centers[i]
        let d = pond.droids[i]
        let off = d.status == .working ? FishingLayout.drift(d.id, t: t, amplitude: reduceMotion ? 0 : pond.radius * 0.35)
                                       : .init(x: 0, y: 0)
        return CGPoint(x: c.x + off.x + inset, y: c.y + off.y + top)
    }

    /// Hairline fishing lines from each bobber down to the bank.
    private func lines(in gc: inout GraphicsContext, size: CGSize, t: Double) {
        let p = pal
        for (i, d) in pond.droids.enumerated() where d.status != .idle {
            let c = center(i, t: t)
            var path = Path()
            path.move(to: c)
            let bank = CGPoint(x: size.width / 2 + (c.x - size.width / 2) * 0.6, y: size.height)
            path.addQuadCurve(to: bank, control: CGPoint(x: c.x, y: (c.y + bank.y) / 2 + 6))
            let color = d.status == .waiting ? p.accent.opacity(0.7) : p.line
            gc.stroke(path, with: .color(color), lineWidth: DS.Stroke.hairline)
        }
    }

    private func drawLabels(in gc: inout GraphicsContext, size: CGSize, t: Double) {
        let maxChars: Int
        let bitesOnly: Bool
        switch labels {
        case .none: return
        case .bites(let n): maxChars = n; bitesOnly = true
        case .all(let n): maxChars = n; bitesOnly = false
        }
        let p = pal
        let texts: [GraphicsContext.ResolvedText?] = pond.droids.map { d in
            guard !bitesOnly || d.status == .waiting else { return nil }
            let ink: Color = d.status == .waiting ? p.accent : d.status == .error ? p.error
                : d.status == .idle ? p.faint : p.text2
            return gc.resolve(Text(FishingLayout.shortTitle(d.title, max: maxChars))
                .font(pal.mono(9)).foregroundStyle(ink))
        }
        let sizes: [(w: Double, h: Double)?] = texts.map { t in
            t.map { let s = $0.measure(in: CGSize(width: 400, height: 40)); return (w: Double(s.width), h: Double(s.height)) }
        }
        let w = Double(size.width) - 2 * inset, h = Double(size.height) - top - inset
        let rects = FishingLayout.labels(pond, sizes: sizes, width: w, height: h)
        for (i, rect) in rects.enumerated() {
            guard let rect, let text = texts[i] else { continue }
            let d = pond.droids[i]
            let off = d.status == .working
                ? FishingLayout.drift(d.id, t: t, amplitude: reduceMotion ? 0 : pond.radius * 0.35) : .init(x: 0, y: 0)
            gc.draw(text, at: CGPoint(x: rect.x + off.x + inset, y: rect.y + off.y + top), anchor: .topLeading)
        }
    }

    private func ring(_ c: CGPoint, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    private func draw(_ d: ModeDroid, at c: CGPoint, t: Double, date: Date, in gc: inout GraphicsContext) {
        let p = pal
        let r = pond.radius
        switch d.status {
        case .working:
            gc.fill(ring(c, r), with: .color(p.surface))
            gc.stroke(ring(c, r), with: .color(p.text2), lineWidth: DS.Stroke.line)
            gc.fill(ring(c, r * 0.35), with: .color(p.text))
        case .idle:
            gc.stroke(ring(c, r), with: .color(p.faint), style: StrokeStyle(lineWidth: DS.Stroke.line, dash: [2, 2]))
            gc.fill(ring(c, r * 0.25), with: .color(p.faint))
        case .waiting:
            // A bite: the bobber is pulled under, leaving a ring and an orange "!". One ripple on entry, then still.
            gc.stroke(ring(c, r * 0.9), with: .color(p.accent), lineWidth: DS.Stroke.line)
            if !reduceMotion, let since = biteSince[d.id],
               let ph = FishingLayout.entryRipple(elapsed: date.timeIntervalSince(since)) {
                gc.stroke(ring(c, r * 0.9 * (1 + 0.8 * ph)), with: .color(p.accent.opacity(1 - ph)), lineWidth: DS.Stroke.line)
            }
            gc.fill(ring(c, r * 0.3), with: .color(p.accent))
            let mark = gc.resolve(Text("!").font(pal.mono(max(9, r * 1.3), weight: .medium)).foregroundStyle(p.accent))
            gc.draw(mark, at: CGPoint(x: c.x, y: c.y - r * 2.1), anchor: .center)
        case .error:
            gc.stroke(ring(c, r), with: .color(p.error), lineWidth: DS.Stroke.line)
            var x = Path()
            let k = r * 0.45
            x.move(to: CGPoint(x: c.x - k, y: c.y - k)); x.addLine(to: CGPoint(x: c.x + k, y: c.y + k))
            x.move(to: CGPoint(x: c.x + k, y: c.y - k)); x.addLine(to: CGPoint(x: c.x - k, y: c.y + k))
            gc.stroke(x, with: .color(p.error), lineWidth: DS.Stroke.line)
        case .done:
            break
        }
        if d.id == hovered {
            gc.stroke(ring(c, r + 3), with: .color(p.lineStrong), lineWidth: DS.Stroke.line)
        }
    }
}

/// A fish seen from above: a lens body and a forked tail.
private struct FishGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let bodyW = rect.width * 0.72
        p.addEllipse(in: CGRect(x: rect.minX, y: rect.minY + rect.height * 0.1, width: bodyW, height: rect.height * 0.8))
        p.move(to: CGPoint(x: rect.minX + bodyW, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private func fishingPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return FishingModeView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Fishing · strip") { fishingPreview(.strip) }
#Preview("Fishing · column") { fishingPreview(.column) }
#Preview("Fishing · compact") { fishingPreview(.compact) }
#Preview("Fishing · regular") { fishingPreview(.regular) }
#Preview("Fishing · large") { fishingPreview(.large) }
#Preview("Fishing · large · 60") { fishingPreview(.large, count: 60) }
#Preview("Fishing · regular · 1") { fishingPreview(.regular, count: 1) }
#Preview("Fishing · regular · empty") { fishingPreview(.regular, count: 0) }
