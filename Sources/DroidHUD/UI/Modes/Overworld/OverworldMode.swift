import DroidHUDCore
import SwiftUI

// Overworld: each workstream is a region with one road. Landmarks appear only where someone is.
// - Road: working droids and droids that need you walk it. x is time on the job (start to now), log scale from
//   one minute at the left to two days at the right; milestones 10m, 1h, 6h, 1d are marked on every road and
//   labelled once under the map. Up to three droids at one spot stack; more become one party with the total.
// - Signpost: a droid that needs you stands at a lit signpost at its spot. Its region gets an orange beacon bar
//   on the left edge and an "n need you" count. Orange means needs-you and nothing else.
// - Ruin: a droid that hit an error is a red ruin where it fell (start to its last activity).
// - Inn: idle droids sit at the inn just before the road's end, drawn with their count only when there are some.
// - Keep: finished droids are counted at the keep at the road's end, drawn only when there are some; it gains a
//   step per five finished droids, up to three.
// - Size: a band grows with its droid count, up to what its road needs.
// - Text: the full region name, and one caption naming the droid that matters most (needs you, then error,
//   then latest activity) or the droid or party under the pointer.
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
    /// Figure and landmark scale.
    var k: CGFloat
    let inset: CGFloat = 12
    let header: CGFloat = 22
    let caption: CGFloat = 19
    var laneH: CGFloat { 11 * k }
    var figureGap: CGFloat { 9 * k }
    /// Room after the road for the inn and the keep.
    var endZone: CGFloat { 62 * k }
    var minBand: CGFloat { band(caption: false, lanes: 1) }
    func band(caption: Bool, lanes: Int) -> CGFloat { header + (caption ? self.caption : 0) + CGFloat(max(1, lanes)) * laneH + 8 }
    func roadX(width: CGFloat) -> (start: CGFloat, end: CGFloat) { (inset + 4, width - inset - endZone) }
}

struct OverworldView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?
    private var m: OWMetrics { OWMetrics(k: ctx.sizeClass == .large ? 1.6 : 1.3) }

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
        let axis: CGFloat = 16, footer: CGFloat = 18, gap: CGFloat = 0, top: CGFloat = 4
        let avail = ctx.size.height - top - axis
        let road = m.roadX(width: ctx.size.width)
        let caps = regions.map { r in
            m.band(caption: true, lanes: OW.road(r, now: ctx.now, roadLength: road.end - road.start, minGap: m.figureGap).lanesUsed)
        }
        // Prefer every band with a caption. When they don't all fit, captions go first from calm regions; a region
        // with someone waiting or an error keeps its caption, since it names that droid.
        let withCaption = m.band(caption: true, lanes: 1)
        let mins = regions.map { $0.count(.waiting) + $0.count(.error) > 0 ? withCaption : m.minBand }
        var heights = OW.bands(regions, height: avail, minBand: withCaption, caps: caps, gap: gap)
        if heights.count < regions.count { heights = OW.bands(regions, height: avail, minBand: m.minBand, mins: mins, caps: caps, gap: gap) }
        if heights.count < regions.count {
            heights = OW.bands(regions, height: avail - footer, minBand: m.minBand, mins: mins, caps: caps, gap: gap)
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
            if ctx.size.width > 360 {
                Text("on the job").font(pal.mono(10)).foregroundStyle(pal.faint).fixedSize().position(x: road.start + 28, y: 7)
            }
        }
        .frame(width: ctx.size.width, height: 16)
    }
}

/// "+3 more regions · 2 need you" under a map that could not show every region.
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

    /// Something on the road that can be pointed at: a figure, a party or a ruin.
    private struct Target { let key: String; let ids: [String]; let at: CGPoint }

    var body: some View {
        GeometryReader { geo in
            let m = metrics
            let w = geo.size.width, h = geo.size.height
            let showCaption = h >= m.band(caption: true, lanes: 1) - 0.5
            let roadTop = m.header + (showCaption ? m.caption : 0)
            let roadY = h - 6
            let road = m.roadX(width: w)
            let length = road.end - road.start
            let lanesFit = Int((roadY - roadTop - 2) / m.laneH)
            let plan = OW.road(region, now: ctx.now, roadLength: length, minGap: m.figureGap, stack: lanesFit)
            let x = { (a: Double) in road.start + CGFloat(a) * length }
            let foot = roadY - 1
            let figureAt = { (f: OW.Figure) in CGPoint(x: x(f.along), y: foot - 5 * m.k - CGFloat(f.lane) * m.laneH) }
            let targets: [Target] = plan.figures.map { Target(key: $0.id, ids: [$0.id], at: figureAt($0)) }
                + plan.parties.map { Target(key: "party:" + $0.ids[0], ids: $0.ids, at: CGPoint(x: x($0.along), y: foot - 5 * m.k)) }
                + plan.ruins.map { Target(key: $0.id, ids: [$0.id], at: CGPoint(x: x($0.along), y: foot - 3 * m.k)) }
            let waiting = region.count(.waiting)

            ZStack(alignment: .topLeading) {
                if waiting > 0 { Rectangle().fill(pal.accent).frame(width: 2, height: h) }
                header(waiting: waiting).frame(width: w - m.inset * 2, height: m.header).offset(x: m.inset)
                if showCaption { caption(plan).frame(width: w - m.inset * 2, height: m.caption, alignment: .leading).offset(x: m.inset, y: m.header - 2) }
                roadLine(road: road, y: roadY)
                ForEach(plan.ruins, id: \.id) { r in
                    OverworldRuin(k: m.k, hovered: hovered == r.id).position(x: x(r.along), y: foot - 3 * m.k)
                }
                ForEach(plan.figures.filter { $0.status == .waiting }, id: \.id) { f in
                    OverworldSignpost(k: m.k).position(x: x(f.along) - 6 * m.k, y: foot - 8 * m.k)
                }
                ForEach(plan.parties.filter(\.needsYou), id: \.ids) { p in
                    OverworldSignpost(k: m.k).position(x: x(p.along) - 6 * m.k, y: foot - 8 * m.k)
                }
                ForEach(plan.figures, id: \.id) { f in
                    OverworldFigure(status: f.status, k: m.k, hovered: f.id == hovered)
                        .position(figureAt(f))
                        .animation(ctx.reduceMotion ? nil : .easeInOut(duration: 0.9), value: figureAt(f))
                }
                ForEach(plan.parties, id: \.ids) { p in
                    OverworldParty(party: p, k: m.k, hovered: hovered == "party:" + p.ids[0])
                        .position(x: x(p.along), y: foot - 5 * m.k)
                        .animation(ctx.reduceMotion ? nil : .easeInOut(duration: 0.9), value: p.along)
                }
                landmarks(plan: plan, from: road.end, foot: foot)
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = OW.hitTest(targets.map(\.at), at: p, radius: 8 * m.k).map { targets[$0].key }
                case .ended: if let k = hovered, targets.contains(where: { $0.key == k }) { hovered = nil }
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let i = OW.hitTest(targets.map(\.at), at: v.location, radius: 8 * m.k) {
                    let ids = targets[i].ids
                    let pick = ids.first { id in region.droids.first { $0.id == id }?.status == .waiting } ?? ids[0]
                    ctx.open(pick)
                } else if let d = OW.focus(region), v.location.y < roadTop { ctx.open(d.id) }
            })
            .help(help(targets))
        }
    }

    private func droid(_ id: String) -> ModeDroid? { region.droids.first { $0.id == id } }

    private func help(_ targets: [Target]) -> String {
        guard let key = hovered, let t = targets.first(where: { $0.key == key }) else { return region.name }
        return t.ids.compactMap(droid).map { "\($0.title) · \($0.status.label)" }.joined(separator: "\n")
    }

    private func header(waiting: Int) -> some View {
        HStack(spacing: DS.space(2)) {
            // The full name at title size when it fits; otherwise body size before anything is cut.
            ViewThatFits(in: .horizontal) {
                name(15)
                name(13)
            }
            Spacer(minLength: DS.space(2))
            if waiting > 0 {
                Text("\(waiting) need\(waiting == 1 ? "s" : "") you").font(pal.mono(10)).foregroundStyle(pal.accent).fixedSize()
            } else {
                Text("\(region.droids.count)").font(pal.mono(10)).monospacedDigit().foregroundStyle(pal.faint).fixedSize()
            }
        }
    }

    private func name(_ size: CGFloat) -> some View {
        Text(region.name).font(pal.sans(size, weight: .medium))
            .foregroundStyle(region.isUnassigned ? pal.text2 : pal.text)
            .lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func caption(_ plan: OW.Road) -> some View {
        if let key = hovered, let ids = plan.parties.first(where: { "party:" + $0.ids[0] == key })?.ids {
            let members = ids.compactMap(droid)
            let need = members.filter { $0.status == .waiting }.count
            HStack(spacing: DS.space(2)) {
                Text("\(members.count) droids at \(age(members.first?.startedAt))").font(pal.sans(13)).foregroundStyle(pal.text)
                Spacer(minLength: 0)
                Text(need > 0 ? "\(need) need\(need == 1 ? "s" : "") you" : "working").font(pal.mono(10))
                    .foregroundStyle(need > 0 ? pal.accent : pal.faint).fixedSize()
            }
        } else if let d = hovered.flatMap(droid) ?? OW.focus(region) {
            let colour: Color = d.status == .waiting ? pal.accent : d.status == .error ? pal.status(.error) : pal.faint
            HStack(spacing: DS.space(2)) {
                DroidTitle(d, ctx: ctx, size: 13, weight: .regular,
                           color: d.id == hovered || d.status == .waiting || d.status == .error ? pal.text : pal.text2)
                Spacer(minLength: 0)
                Text(stateLine(d)).font(pal.mono(10)).foregroundStyle(colour).fixedSize()
            }
        }
    }

    private func age(_ since: Date?) -> String { since.map { HUDFormat.shortAge(ctx.now.timeIntervalSince($0)) } ?? "the start" }

    private func stateLine(_ d: ModeDroid) -> String {
        let since = d.status == .working || d.status == .waiting ? d.startedAt : d.lastActivity
        return [d.status.label.lowercased(), since.map { HUDFormat.shortAge(ctx.now.timeIntervalSince($0)) }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func roadLine(road: (start: CGFloat, end: CGFloat), y: CGFloat) -> some View {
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

    /// Inn and keep after the road's end, each only when someone is there.
    private func landmarks(plan: OW.Road, from start: CGFloat, foot: CGFloat) -> some View {
        let k = metrics.k
        return HStack(alignment: .bottom, spacing: 4 * k) {
            if plan.idle > 0 {
                HStack(alignment: .bottom, spacing: 2) {
                    OverworldInn(k: k)
                    Text("\(plan.idle)").font(pal.mono(10)).monospacedDigit().foregroundStyle(pal.text2).fixedSize()
                }
                .help("\(plan.idle) idle at the inn")
            }
            if plan.done > 0 {
                HStack(alignment: .bottom, spacing: 2) {
                    OverworldKeep(steps: OW.keepSteps(done: plan.done), k: k)
                    Text("\(plan.done)").font(pal.mono(10)).monospacedDigit().foregroundStyle(pal.text2).fixedSize()
                }
                .help("\(plan.done) finished")
            }
        }
        .fixedSize()
        .alignmentGuide(.leading) { _ in 0 }
        .offset(x: start + 6 * k)
        .frame(height: foot, alignment: .bottomLeading)
    }
}

// MARK: - Glyphs

/// One droid: head and body. Needs-you is orange.
private struct OverworldFigure: View {
    @Environment(\.modePalette) private var pal
    let status: ModeStatus
    let k: CGFloat
    let hovered: Bool

    var body: some View {
        let colour = owColour(status, pal)
        ZStack {
            VStack(spacing: k) {
                Circle().fill(colour).frame(width: 4 * k, height: 4 * k)
                RoundedRectangle(cornerRadius: k).fill(colour).frame(width: 5 * k, height: 5 * k)
            }
            if hovered { Circle().strokeBorder(pal.text, lineWidth: DS.Stroke.line).frame(width: 15 * k, height: 15 * k) }
        }
        .frame(width: 15 * k, height: 15 * k)
    }
}

/// More than three droids at one spot: three overlapping figures and the total.
private struct OverworldParty: View {
    @Environment(\.modePalette) private var pal
    let party: OverworldLayout.Party
    let k: CGFloat
    let hovered: Bool

    var body: some View {
        let colour = party.needsYou ? pal.accent : pal.status(.working)
        HStack(alignment: .bottom, spacing: 3 * k) {
            ZStack(alignment: .bottomLeading) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: k) {
                        Circle().fill(colour).frame(width: 4 * k, height: 4 * k)
                        RoundedRectangle(cornerRadius: k).fill(colour).frame(width: 5 * k, height: 5 * k)
                    }
                    .overlay(VStack(spacing: k) {
                        Circle().stroke(pal.bg, lineWidth: 1).frame(width: 4 * k, height: 4 * k)
                        RoundedRectangle(cornerRadius: k).stroke(pal.bg, lineWidth: 1).frame(width: 5 * k, height: 5 * k)
                    })
                    .offset(x: CGFloat(i) * 4 * k)
                }
            }
            .frame(width: 13 * k, height: 10 * k, alignment: .bottomLeading)
            Text("\(party.count)").font(pal.mono(10)).monospacedDigit().foregroundStyle(party.needsYou ? pal.accent : pal.text2).fixedSize()
        }
        .padding(3)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(pal.text, lineWidth: DS.Stroke.line).opacity(hovered ? 1 : 0))
        .fixedSize()
        // Centre the figures, not the count, on the party's spot.
        .offset(x: 8 * k)
    }
}

/// A lit signpost beside a droid that needs you.
private struct OverworldSignpost: View {
    @Environment(\.modePalette) private var pal
    let k: CGFloat
    var body: some View {
        Canvas { g, s in
            var post = Path(); post.move(to: CGPoint(x: s.width / 2, y: 5 * k)); post.addLine(to: CGPoint(x: s.width / 2, y: s.height))
            g.stroke(post, with: .color(pal.accent), lineWidth: DS.Stroke.line)
            let board = CGRect(x: 0.5, y: 0.5, width: s.width - 1, height: 5 * k)
            g.fill(Path(board), with: .color(pal.accent))
        }
        .frame(width: 7 * k, height: 16 * k)
        .allowsHitTesting(false)
    }
}

/// A cracked tile where a droid hit an error.
private struct OverworldRuin: View {
    @Environment(\.modePalette) private var pal
    let k: CGFloat
    let hovered: Bool
    var body: some View {
        Canvas { g, s in
            // Two broken wall stubs, one taller than the other.
            let c = pal.status(.error), stub = s.width * 0.38
            g.fill(Path(CGRect(x: 0, y: 0, width: stub, height: s.height)), with: .color(c))
            g.fill(Path(CGRect(x: s.width - stub, y: s.height * 0.45, width: stub, height: s.height * 0.55)), with: .color(c))
        }
        .frame(width: 8 * k, height: 7 * k)
        .overlay(Circle().strokeBorder(pal.text, lineWidth: DS.Stroke.line).frame(width: 15 * k, height: 15 * k).opacity(hovered ? 1 : 0))
    }
}

/// The inn: a house where idle droids rest.
private struct OverworldInn: View {
    @Environment(\.modePalette) private var pal
    let k: CGFloat
    var body: some View {
        Canvas { g, s in
            let wall = CGRect(x: 1, y: s.height * 0.45, width: s.width - 2, height: s.height * 0.55 - 0.5)
            var roof = Path()
            roof.move(to: CGPoint(x: 0, y: wall.minY)); roof.addLine(to: CGPoint(x: s.width / 2, y: 0.5)); roof.addLine(to: CGPoint(x: s.width, y: wall.minY))
            g.stroke(Path(wall), with: .color(pal.text2), lineWidth: DS.Stroke.line)
            g.stroke(roof, with: .color(pal.text2), lineWidth: DS.Stroke.line)
            g.stroke(Path(CGRect(x: s.width / 2 - 1.5 * k, y: wall.maxY - 3.5 * k, width: 3 * k, height: 3.5 * k)), with: .color(pal.text2), lineWidth: DS.Stroke.hairline)
        }
        .frame(width: 12 * k, height: 11 * k)
    }
}

/// The keep: a tower one to three steps tall.
private struct OverworldKeep: View {
    @Environment(\.modePalette) private var pal
    let steps: Int
    let k: CGFloat
    var body: some View {
        let h = (5 + 3 * CGFloat(steps)) * k
        Canvas { g, s in
            let w = s.width, h = s.height, notch = 2 * k
            var p = Path()
            p.move(to: CGPoint(x: 0.5, y: h)); p.addLine(to: CGPoint(x: 0.5, y: 0.5))
            p.addLine(to: CGPoint(x: w * 0.3, y: 0.5)); p.addLine(to: CGPoint(x: w * 0.3, y: notch))
            p.addLine(to: CGPoint(x: w * 0.7, y: notch)); p.addLine(to: CGPoint(x: w * 0.7, y: 0.5))
            p.addLine(to: CGPoint(x: w - 0.5, y: 0.5)); p.addLine(to: CGPoint(x: w - 0.5, y: h))
            g.stroke(p, with: .color(pal.status(.done)), lineWidth: DS.Stroke.line)
        }
        .frame(width: 9 * k, height: h)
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
                        Text(r.name).font(pal.sans(13)).foregroundStyle(pal.text2).lineLimit(1).fixedSize()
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
