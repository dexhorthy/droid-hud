import DroidHUDCore
import SwiftUI

// Overworld: each workstream is a region crossed by one road.
// - Position: a droid's distance along its region's road is how long it has been on the job (log scale,
//   one minute at the left to two days at the right; milestones 10m, 1h, 6h, 1d are labelled once under the map).
//   Lanes above the road only keep figures from covering each other.
// - Size: a band grows with its droid count, up to the lanes its road needs; more than three droids on one
//   stretch of road collapse into a "+n" there.
// - Colour: working green, idle grey, error red. Orange only for droids that need you, plus the beacon
//   bar on that region's edge and its "n need you" count.
// - Finished droids leave the road and are counted at the keep at its right end.
// - Text: the region name in full, and one caption naming the droid that matters most there (needs you,
//   then error, then latest activity) or the one under the pointer.
// - Motion: a figure steps to its new place when the data changes. Nothing loops.

enum OverworldMode {
    static let descriptor = ModeDescriptor(
        id: "overworld", name: "Overworld",
        blurb: "Each workstream is a region with one road: how far a droid has walked is how long it has been on the job.",
        symbol: "map", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(OverworldView(ctx: $0)) })
}

private typealias OW = OverworldLayout

private func owColour(_ s: ModeStatus, _ pal: DS.Palette) -> Color { s == .waiting ? pal.accent : pal.status(s) }

/// Geometry shared by every band so roads and the milestone row line up.
private struct OWMetrics {
    /// Figure scale: the large window draws bigger people rather than more empty road.
    var k: CGFloat = 1
    let inset: CGFloat = 12
    let header: CGFloat = 20
    let caption: CGFloat = 18
    var laneH: CGFloat { 11 * k }
    let keepW: CGFloat = 34
    var figureGap: CGFloat { 9 * k }
    var minBand: CGFloat { band(caption: false, lanes: 1) }
    func band(caption: Bool, lanes: Int) -> CGFloat { header + (caption ? self.caption : 0) + CGFloat(lanes) * laneH + 12 }
    func roadX(width: CGFloat) -> (start: CGFloat, end: CGFloat) { (inset + 4, width - inset - keepW) }
}

struct OverworldView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?
    private var m: OWMetrics { OWMetrics(k: ctx.sizeClass == .large ? 1.5 : 1) }

    var body: some View {
        let regions = OW.regions(ctx.droids)
        Group {
            if regions.isEmpty {
                VStack(spacing: DS.space(2)) {
                    Image(systemName: "map").font(.system(size: 18, weight: .light)).foregroundStyle(pal.faint)
                    Text("No droids on the road").font(pal.sans(13)).foregroundStyle(pal.faint)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if ctx.sizeClass == .strip {
                OverworldStrip(ctx: ctx, regions: regions)
            } else {
                map(regions)
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private func map(_ regions: [OW.Region]) -> some View {
        let axis: CGFloat = 16, footer: CGFloat = 18, gap: CGFloat = 0
        let top: CGFloat = 4
        let avail = ctx.size.height - top - axis
        let road = m.roadX(width: ctx.size.width)
        let caps = regions.map { r in
            let lanes = OW.road(r, now: ctx.now, roadLength: road.end - road.start, lanes: OW.maxLanes, minGap: m.figureGap).lanesUsed
            return m.band(caption: true, lanes: max(1, lanes))
        }
        // Prefer every band with a caption; drop captions before dropping regions.
        var heights = OW.bands(regions, height: avail, minBand: m.band(caption: true, lanes: 1), caps: caps, gap: gap)
        if heights.count < regions.count {
            heights = OW.bands(regions, height: avail, minBand: m.minBand, caps: caps, gap: gap)
        }
        if heights.count < regions.count {
            heights = OW.bands(regions, height: avail - footer, minBand: m.minBand, caps: caps, gap: gap)
        }
        let shown = Array(regions.prefix(heights.count))
        return VStack(alignment: .leading, spacing: gap) {
            ForEach(Array(shown.enumerated()), id: \.element.name) { i, region in
                OverworldBand(ctx: ctx, region: region, metrics: m, hovered: $hovered)
                    .frame(height: heights[i])
                if i < shown.count - 1 { Rectangle().fill(pal.line).frame(height: DS.Stroke.hairline) }
            }
            if shown.count < regions.count {
                OverworldOverflow(hidden: Array(regions.dropFirst(shown.count))).padding(.horizontal, m.inset).frame(height: footer)
            }
            milestones.frame(height: axis)
            Spacer(minLength: 0)
        }
        .padding(.top, top)
    }

    /// Milestone labels under the map, at the same x as the marks on every road.
    private var milestones: some View {
        let road = m.roadX(width: ctx.size.width)
        return ZStack(alignment: .topLeading) {
            ForEach(OW.milestones, id: \.label) { ms in
                Text(ms.label).font(pal.mono(10)).foregroundStyle(pal.faint).fixedSize()
                    .position(x: road.start + CGFloat(OW.fraction(seconds: ms.seconds)) * (road.end - road.start), y: 7)
            }
            Text("on the job").font(pal.mono(10)).foregroundStyle(pal.faint).fixedSize()
                .position(x: road.start + 28, y: 7)
                .opacity(ctx.size.width > 360 ? 1 : 0)
        }
        .frame(width: ctx.size.width, height: 16)
    }
}

/// "+3 regions · 2 need you" under a map that could not show every region.
struct OverworldOverflow: View {
    @Environment(\.modePalette) private var pal
    let hidden: [OverworldLayout.Region]
    var body: some View {
        let waiting = hidden.reduce(0) { $0 + $1.count(.waiting) }
        HStack(spacing: DS.space(2)) {
            Text("+\(hidden.count) more region\(hidden.count == 1 ? "" : "s")").font(pal.mono(10)).foregroundStyle(pal.faint)
            if waiting > 0 { Text("\(waiting) need\(waiting == 1 ? "s" : "") you").font(pal.mono(10)).foregroundStyle(pal.accent) }
            Spacer(minLength: 0)
        }
        .help(hidden.map(\.name).joined(separator: ", "))
    }
}

// MARK: - Band

private struct OverworldBand: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let region: OverworldLayout.Region
    let metrics: OWMetrics
    @Binding var hovered: String?

    var body: some View {
        GeometryReader { geo in
            let m = metrics
            let w = geo.size.width, h = geo.size.height
            let showCaption = h >= m.minBand + m.caption
            let roadTop = m.header + (showCaption ? m.caption : 0)
            let roadY = h - 7
            let lanes = min(OW.maxLanes, max(1, Int((roadY - roadTop) / m.laneH)))
            let road = m.roadX(width: w)
            let length = road.end - road.start
            let plan = OW.road(region, now: ctx.now, roadLength: length, lanes: lanes, minGap: m.figureGap)
            let figures = plan.figures
            let point = { (f: OW.Figure) in CGPoint(x: road.start + CGFloat(f.along) * length, y: roadY - 4 * m.k - CGFloat(f.lane) * m.laneH) }
            let waiting = region.count(.waiting)

            ZStack(alignment: .topLeading) {
                if waiting > 0 {
                    Rectangle().fill(pal.accent).frame(width: 2, height: h)
                }
                header(waiting: waiting).frame(width: w - m.inset * 2, height: m.header).offset(x: m.inset)
                if showCaption, let d = captionDroid {
                    caption(d).frame(width: w - m.inset * 2, height: m.caption, alignment: .leading).offset(x: m.inset, y: m.header - 2)
                }
                roadShape(road: road, y: roadY)
                keep(at: CGPoint(x: road.end + 10, y: roadY))
                ForEach(figures, id: \.id) { f in
                    OverworldFigure(status: f.status, hovered: f.id == hovered)
                        .scaleEffect(m.k)
                        .position(point(f))
                        .animation(ctx.reduceMotion ? nil : .easeInOut(duration: 0.9), value: point(f))
                }
                ForEach(Array(plan.crowds.enumerated()), id: \.offset) { _, c in
                    Text("+\(c.count)").font(pal.mono(10)).monospacedDigit()
                        .foregroundStyle(c.statuses.contains(.waiting) ? pal.accent : pal.text2).fixedSize()
                        .position(x: road.start + CGFloat(c.along) * length + 12 * m.k, y: roadY - 4 * m.k - CGFloat(lanes - 1) * m.laneH)
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    hovered = OW.hitTest(figures.map(point), at: p, radius: 7 * m.k).map { figures[$0].id }
                case .ended:
                    if let id = hovered, region.droids.contains(where: { $0.id == id }) { hovered = nil }
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let i = OW.hitTest(figures.map(point), at: v.location, radius: 7 * m.k) { ctx.open(figures[i].id) }
                else if let d = captionDroid, v.location.y < roadTop { ctx.open(d.id) }
            })
            .help(hoveredDroid.map { "\($0.title) · \($0.status.label)" } ?? region.name)
        }
    }

    private var hoveredDroid: ModeDroid? { hovered.flatMap { id in region.droids.first { $0.id == id } } }
    private var captionDroid: ModeDroid? { hoveredDroid ?? OW.focus(region) }

    private func header(waiting: Int) -> some View {
        HStack(spacing: DS.space(2)) {
            Text(region.name).font(pal.sans(13, weight: .medium))
                .foregroundStyle(region.isUnassigned ? pal.text2 : pal.text)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: DS.space(2))
            if waiting > 0 {
                Text("\(waiting) need\(waiting == 1 ? "s" : "") you").font(pal.mono(10)).foregroundStyle(pal.accent).fixedSize()
            } else {
                Text("\(region.droids.count)").font(pal.mono(10)).monospacedDigit().foregroundStyle(pal.faint).fixedSize()
            }
        }
    }

    private func caption(_ d: ModeDroid) -> some View {
        let peers = region.droids.map(\.title)
        let colour: Color = d.status == .waiting ? pal.accent : d.status == .error ? pal.status(.error) : pal.faint
        return HStack(spacing: DS.space(2)) {
            Text(OW.shortTitle(d.title, among: peers)).font(pal.sans(12))
                .foregroundStyle(d.id == hovered || d.status == .waiting || d.status == .error ? pal.text : pal.text2)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Text(stateLine(d)).font(pal.mono(10)).foregroundStyle(colour).fixedSize()
        }
    }

    private func stateLine(_ d: ModeDroid) -> String {
        let since = d.status == .working || d.status == .waiting ? d.startedAt : d.lastActivity
        let age = since.map { HUDFormat.shortAge(ctx.now.timeIntervalSince($0)) }
        return [d.status.label.lowercased(), age].compactMap { $0 }.joined(separator: " · ")
    }

    private func roadShape(road: (start: CGFloat, end: CGFloat), y: CGFloat) -> some View {
        Canvas { g, _ in
            var p = Path()
            p.move(to: CGPoint(x: road.start, y: y)); p.addLine(to: CGPoint(x: road.end, y: y))
            g.stroke(p, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
            var marks = Path()
            marks.move(to: CGPoint(x: road.start, y: y - 3)); marks.addLine(to: CGPoint(x: road.start, y: y + 3))
            for ms in OW.milestones {
                let x = road.start + CGFloat(OW.fraction(seconds: ms.seconds)) * (road.end - road.start)
                marks.move(to: CGPoint(x: x, y: y)); marks.addLine(to: CGPoint(x: x, y: y + 3))
            }
            g.stroke(marks, with: .color(pal.lineStrong), lineWidth: DS.Stroke.hairline)
        }
        .allowsHitTesting(false)
    }

    /// The keep at the road's end: finished droids are counted here.
    private func keep(at c: CGPoint) -> some View {
        let done = region.count(.done)
        let colour = done > 0 ? pal.status(.done) : pal.line
        return HStack(alignment: .bottom, spacing: 3) {
            Canvas { g, size in
                let w = size.width, h = size.height
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: w * 0.25, y: 0)); p.addLine(to: CGPoint(x: w * 0.25, y: 2.5))
                p.addLine(to: CGPoint(x: w * 0.5, y: 2.5)); p.addLine(to: CGPoint(x: w * 0.5, y: 0))
                p.addLine(to: CGPoint(x: w * 0.75, y: 0)); p.addLine(to: CGPoint(x: w * 0.75, y: 2.5))
                p.addLine(to: CGPoint(x: w, y: 2.5)); p.addLine(to: CGPoint(x: w, y: h))
                g.stroke(p, with: .color(colour), lineWidth: DS.Stroke.line)
            }
            .frame(width: 10, height: 10)
            if done > 0 { Text("\(done)").font(pal.mono(10)).monospacedDigit().foregroundStyle(pal.text2).fixedSize() }
        }
        .fixedSize()
        .position(x: c.x + (done > 0 ? 8 : 0), y: c.y - 5)
        .help(done > 0 ? "\(done) finished" : "")
    }
}

/// One droid on the road: head and body; idle droids sit, errors are a cross.
private struct OverworldFigure: View {
    @Environment(\.modePalette) private var pal
    let status: ModeStatus
    let hovered: Bool

    var body: some View {
        let colour = owColour(status, pal)
        ZStack {
            if status == .error {
                Canvas { g, s in
                    var x = Path()
                    x.move(to: CGPoint(x: 1, y: 1)); x.addLine(to: CGPoint(x: s.width - 1, y: s.height - 1))
                    x.move(to: CGPoint(x: s.width - 1, y: 1)); x.addLine(to: CGPoint(x: 1, y: s.height - 1))
                    g.stroke(x, with: .color(colour), lineWidth: DS.Stroke.emphasis)
                }
                .frame(width: 7, height: 7)
            } else {
                VStack(spacing: 1) {
                    Circle().fill(colour).frame(width: 4, height: 4)
                    RoundedRectangle(cornerRadius: 1).fill(colour).frame(width: 5, height: status == .idle ? 3 : 5)
                }
                .frame(height: 10, alignment: .bottom)
            }
            if hovered {
                Circle().strokeBorder(pal.text, lineWidth: DS.Stroke.line).frame(width: 14, height: 14)
            }
        }
        .frame(width: 14, height: 14)
    }
}

// MARK: - Strip

/// One row of regions: name, a "need you" count when someone waits, and a dot per droid.
struct OverworldStrip: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let regions: [OverworldLayout.Region]

    var body: some View {
        HStack(spacing: DS.space(3)) {
            Image(systemName: "map").font(.system(size: 11, weight: .light)).foregroundStyle(pal.faint)
            ViewThatFits(in: .horizontal) {
                ForEach((1...max(1, regions.count)).reversed(), id: \.self) { n in
                    row(Array(regions.prefix(n)), hidden: regions.count - n)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.space(3))
    }

    private func row(_ shown: [OverworldLayout.Region], hidden: Int) -> some View {
        HStack(spacing: DS.space(4)) {
            ForEach(shown, id: \.name) { r in
                Button { if let d = OverworldLayout.focus(r) { ctx.open(d.id) } } label: {
                    HStack(spacing: DS.space(2)) {
                        Text(r.name).font(pal.sans(12)).foregroundStyle(pal.text2).lineLimit(1).fixedSize()
                        if r.count(.waiting) > 0 {
                            Text("\(r.count(.waiting)) need\(r.count(.waiting) == 1 ? "s" : "") you").font(pal.mono(10)).foregroundStyle(pal.accent).fixedSize()
                        }
                        HStack(spacing: 2) {
                            ForEach(r.droids.prefix(10), id: \.id) { d in
                                Circle().fill(owColour(d.status, pal)).frame(width: 4, height: 4)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(r.name)
            }
            if hidden > 0 { Text("+\(hidden)").font(pal.mono(10)).foregroundStyle(pal.faint).fixedSize() }
        }
        .fixedSize()
    }
}

#Preview("Overworld · strip") { OverworldView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Overworld · column") { OverworldView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Overworld · compact") { OverworldView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Overworld · regular") { OverworldView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Overworld · large") { OverworldView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Overworld · 60") { OverworldView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Overworld · empty") { OverworldView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
