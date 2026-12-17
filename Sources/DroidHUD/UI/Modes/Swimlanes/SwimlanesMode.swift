import DroidHUDCore
import SwiftUI

enum SwimlanesMode {
    static let descriptor = ModeDescriptor(
        id: "swimlanes", name: "Swimlanes", blurb: "Gantt lanes per droid, grouped by workstream, with a now-line.",
        symbol: "chart.bar.xaxis", category: .data, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SwimlanesView(ctx: $0)) })
}

/// Bars, time window and ticks shared by every size.
struct SwimModel {
    let ctx: ModeContext
    let bars: [String: SwimBar]
    let window: SwimWindow
    /// Droids most urgent first, then oldest first.
    let sorted: [ModeDroid]

    init(_ ctx: ModeContext) {
        self.ctx = ctx
        var bars: [String: SwimBar] = [:]
        for d in ctx.droids {
            bars[d.id] = SwimlanesLayout.bar(id: d.id, startedAt: d.startedAt, lastActivity: d.lastActivity,
                                             live: d.status == .working || d.status == .waiting, now: ctx.now)
        }
        self.bars = bars
        window = SwimlanesLayout.window(Array(bars.values), now: ctx.now)
        sorted = ctx.droids.sorted { a, b in
            if a.status.urgency != b.status.urgency { return a.status.urgency < b.status.urgency }
            let sa = bars[a.id]?.start ?? ctx.now, sb = bars[b.id]?.start ?? ctx.now
            return sa != sb ? sa < sb : a.id < b.id
        }
    }

    var live: Int { ctx.droids.filter { $0.status == .working || $0.status == .waiting }.count }

    func ticks(width: CGFloat, minSpacing: CGFloat = 64) -> [Date] {
        let step = SwimlanesLayout.tickStep(window, width: width, minSpacing: minSpacing)
        return SwimlanesLayout.ticks(window, step: step, utcOffset: TimeInterval(TimeZone.current.secondsFromGMT(for: ctx.now)))
    }

    func help(_ d: ModeDroid) -> String {
        guard let b = bars[d.id] else { return "\(d.title) · \(d.status.label)" }
        return "\(d.title) · \(d.status.label) · \(SwimlanesLayout.durationLabel(b.end.timeIntervalSince(b.start)))"
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

/// Row in a lane list: a workstream header or one droid's lane.
private enum SwimRow: Identifiable {
    case header(String)
    case lane(ModeDroid)
    case more(Int)

    var id: String {
        switch self {
        case .header(let s): return "h:" + s
        case .lane(let d): return d.id
        case .more: return "more"
        }
    }
}

struct SwimlanesView: View {
    private var pal: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var hovered: String?

    var body: some View {
        let m = SwimModel(ctx)
        Group {
            switch ctx.sizeClass {
            case .strip: strip(m)
            case .compact: compact(m)
            case .column: column(m)
            case .regular, .large: full(m)
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }

    // MARK: Size classes

    private func strip(_ m: SwimModel) -> some View {
        let side: CGFloat = 104, trail: CGFloat = 72, pad = DS.space(3)
        let trackW = max(40, ctx.size.width - side - trail - pad * 4)
        return HStack(spacing: pad) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Swimlanes").dsLabel(pal.text3, in: pal).lineLimit(1)
                liveLine(m, size: 13)
            }
            .frame(width: side, alignment: .leading)
            PackedTrack(model: m, hovered: $hovered, maxBar: 5, tickLabels: false)
                .frame(width: trackW)
                .padding(.vertical, DS.space(2))
            VStack(alignment: .trailing, spacing: 2) {
                Text(SwimModel.clock.string(from: m.window.from)).foregroundStyle(pal.text3)
                Text("Now \(SwimModel.clock.string(from: ctx.now))").foregroundStyle(pal.text2)
            }
            .font(pal.mono(9)).lineLimit(1)
            .frame(width: trail, alignment: .trailing)
        }
        .padding(.horizontal, pad)
        .frame(maxHeight: .infinity)
    }

    private func compact(_ m: SwimModel) -> some View {
        VStack(alignment: .leading, spacing: DS.space(2)) {
            header(m)
            PackedTrack(model: m, hovered: $hovered, maxBar: 6, tickLabels: true)
            HStack {
                Text(hoverTitle(m) ?? "\(ctx.droids.count) \(ctx.droids.count == 1 ? "droid" : "droids") · \(SwimlanesLayout.durationLabel(m.window.duration))")
                    .font(pal.mono(9)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
            }
        }
        .padding(DS.space(3))
    }

    private func column(_ m: SwimModel) -> some View {
        VStack(alignment: .leading, spacing: DS.space(2)) {
            header(m)
            LaneList(model: m, rows: rows(m), hovered: $hovered, gutter: 0, rowHeight: 30, headerHeight: 22,
                     barHeight: 5, stacked: true)
        }
        .padding(DS.space(3))
    }

    private func full(_ m: SwimModel) -> some View {
        let large = ctx.sizeClass == .large
        return VStack(alignment: .leading, spacing: DS.space(3)) {
            header(m)
            LaneList(model: m, rows: rows(m), hovered: $hovered, gutter: large ? 200 : 132,
                     rowHeight: large ? 22 : 20, headerHeight: 24, barHeight: large ? 8 : 6, stacked: false)
        }
        .padding(DS.space(4))
    }

    // MARK: Pieces

    private func rows(_ m: SwimModel) -> [SwimRow] {
        let grouped = SwimlanesLayout.groups(m.sorted) { $0.workstream }
        let showHeaders = grouped.count > 1 || grouped.first?.key != nil
        var out: [SwimRow] = []
        for g in grouped {
            if showHeaders { out.append(.header(g.key ?? "No workstream")) }
            out += g.items.map { .lane($0) }
        }
        return out
    }

    private func liveLine(_ m: SwimModel, size: CGFloat) -> some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        return HStack(spacing: 6) {
            Text("\(m.live) live").font(pal.mono(size)).monospacedDigit().foregroundStyle(pal.text).lineLimit(1)
            if waiting > 0 { Circle().fill(pal.accent).frame(width: 6, height: 6).help("\(waiting) need you") }
        }
    }

    private func header(_ m: SwimModel) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Swimlanes").dsLabel(pal.text3, in: pal).lineLimit(1)
            Spacer(minLength: 4)
            liveLine(m, size: 12)
        }
    }

    private func hoverTitle(_ m: SwimModel) -> String? {
        guard let id = hovered, let d = ctx.droids.first(where: { $0.id == id }) else { return nil }
        return m.help(d)
    }
}

/// Vertical tick hairlines and the now-line, drawn behind and over a track.
private struct SwimGrid: View {
    @Environment(\.modePalette) private var pal
    let model: SwimModel
    let ticks: [Date]
    var body: some View {
        Canvas { c, size in
            var lines = Path()
            for t in ticks {
                let x = model.window.x(t, width: size.width).rounded() + 0.25
                lines.move(to: CGPoint(x: x, y: 0)); lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            c.stroke(lines, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
            let nx = model.window.x(model.ctx.now, width: size.width).rounded() + 0.5
            var now = Path()
            now.move(to: CGPoint(x: nx, y: 0)); now.addLine(to: CGPoint(x: nx, y: size.height))
            c.stroke(now, with: .color(pal.text), lineWidth: DS.Stroke.line)
        }
        .allowsHitTesting(false)
    }
}

/// Tick labels along the top of a track, plus "NOW" at the now-line.
private struct SwimAxis: View {
    @Environment(\.modePalette) private var pal
    let model: SwimModel
    let ticks: [Date]
    var body: some View {
        GeometryReader { geo in
            let nx = model.window.x(model.ctx.now, width: geo.size.width)
            ZStack(alignment: .topLeading) {
                ForEach(ticks, id: \.self) { t in
                    let x = model.window.x(t, width: geo.size.width)
                    // Labels that would collide with NOW are dropped.
                    if abs(x - nx) > 34 {
                        Text(SwimModel.clock.string(from: t)).font(pal.mono(9))
                            .foregroundStyle(pal.text3).fixedSize()
                            .position(x: x, y: 6)
                    }
                }
                Text("NOW").font(pal.mono(9)).tracking(0.7).foregroundStyle(pal.text).fixedSize()
                    .position(x: min(nx, geo.size.width - 12), y: 6)
            }
        }
        .frame(height: 12)
    }
}

/// One bar: neutral for working, orange for "needs you", hollow for done, with a glyph at the end
/// for error (square) and done (check) so status reads without colour.
private struct SwimBarView: View {
    @Environment(\.modePalette) private var pal
    let droid: ModeDroid
    let bar: SwimBar
    let window: SwimWindow
    let height: CGFloat
    let highlighted: Bool

    var body: some View {
        GeometryReader { geo in
            let x0 = window.x(bar.start, width: geo.size.width)
            let x1 = max(window.x(bar.end, width: geo.size.width), x0 + 2)
            let rect = CGRect(x: x0, y: (geo.size.height - height) / 2, width: x1 - x0, height: height)
            let shape = RoundedRectangle(cornerRadius: DS.Radius.xs)
            ZStack(alignment: .topLeading) {
                switch droid.status {
                case .done:
                    shape.strokeBorder(highlighted ? pal.text : pal.faint, lineWidth: DS.Stroke.line)
                        .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                default:
                    shape.fill(fill).frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                    if highlighted {
                        shape.strokeBorder(pal.text, lineWidth: DS.Stroke.line)
                            .frame(width: rect.width + 2, height: rect.height + 2)
                            .offset(x: rect.minX - 1, y: rect.minY - 1)
                    }
                }
                if droid.status == .error {
                    Rectangle().fill(pal.status(.error)).frame(width: 6, height: 6)
                        .offset(x: rect.maxX + 3, y: geo.size.height / 2 - 3)
                }
            }
        }
    }

    private var fill: Color {
        switch droid.status {
        case .waiting: return pal.accent
        case .working: return pal.text2
        case .error: return pal.faint
        case .idle: return pal.lineStrong
        case .done: return .clear
        }
    }
}

/// Strip and compact: every bar packed onto as few tracks as possible.
private struct PackedTrack: View {
    @Environment(\.modePalette) private var pal
    let model: SwimModel
    @Binding var hovered: String?
    let maxBar: CGFloat
    let tickLabels: Bool

    var body: some View {
        let all = model.sorted.filter { model.bars[$0.id] != nil }
        GeometryReader { geo in
            let ticks = model.ticks(width: geo.size.width, minSpacing: tickLabels ? 48 : 64)
            let top: CGFloat = tickLabels ? 16 : 0
            let h = max(1, geo.size.height - top)
            // Bars under 2pt stop reading as bars, so the least urgent droids drop off first.
            let limited = SwimlanesLayout.packLimited(all.compactMap { model.bars[$0.id] },
                                                      maxTracks: max(1, Int(h / 3)), gap: model.window.duration * 0.01)
            let droids = limited.kept.map { all[$0] }
            let bars = limited.kept.compactMap { model.bars[all[$0].id] }
            let packed = (tracks: limited.tracks, count: limited.count)
            let n = max(packed.count, 1)
            let pitch = min(maxBar + 3, h / CGFloat(n))
            let barH = max(1.5, min(maxBar, pitch - 1))
            let used = pitch * CGFloat(n)
            ZStack(alignment: .topLeading) {
                if tickLabels { SwimAxis(model: model, ticks: ticks).frame(width: geo.size.width) }
                SwimGrid(model: model, ticks: ticks)
                    .frame(width: geo.size.width, height: h).offset(y: top)
                ForEach(Array(droids.enumerated()), id: \.element.id) { i, d in
                    SwimBarView(droid: d, bar: bars[i], window: model.window, height: barH, highlighted: hovered == d.id)
                        .frame(width: geo.size.width, height: pitch)
                        .offset(y: top + (h - used) / 2 + CGFloat(packed.tracks[i]) * pitch)
                        .allowsHitTesting(false)
                }
                if droids.count < all.count {
                    Text("+\(all.count - droids.count)").font(pal.mono(9)).foregroundStyle(pal.text2)
                        .padding(.horizontal, 3).background(pal.bg)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
                        .allowsHitTesting(false)
                }
                if all.isEmpty {
                    Text("No droids").font(pal.mono(9)).foregroundStyle(pal.text3)
                        .padding(.horizontal, 4).background(pal.bg)
                        .frame(width: geo.size.width, height: h).offset(y: top)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = hit(p, droids, bars, packed.tracks, top: top + (h - used) / 2, pitch: pitch, width: geo.size.width)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { e in
                if let id = hit(e.location, droids, bars, packed.tracks, top: top + (h - used) / 2, pitch: pitch,
                                width: geo.size.width) { model.ctx.open(id) }
            })
            .help(hovered.flatMap { id in droids.first { $0.id == id } }.map(model.help) ?? "")
        }
    }

    private func hit(_ p: CGPoint, _ droids: [ModeDroid], _ bars: [SwimBar], _ tracks: [Int], top: CGFloat,
                     pitch: CGFloat, width: CGFloat) -> String? {
        guard pitch > 0, p.y >= top else { return nil }
        let track = Int((p.y - top) / pitch)
        let t = model.window.date(atX: p.x, width: width)
        let slack = model.window.duration * Double(4 / max(width, 1))
        return droids.indices.first { i in
            tracks[i] == track && bars[i].start.addingTimeInterval(-slack) <= t && t <= bars[i].end.addingTimeInterval(slack)
        }.map { droids[$0].id }
    }
}

/// Regular, large and column: one lane per droid under workstream headers.
private struct LaneList: View {
    @Environment(\.modePalette) private var pal
    let model: SwimModel
    let rows: [SwimRow]
    @Binding var hovered: String?
    let gutter: CGFloat
    let rowHeight: CGFloat
    let headerHeight: CGFloat
    let barHeight: CGFloat
    let stacked: Bool

    var body: some View {
        GeometryReader { geo in
            let gap = gutter > 0 ? DS.space(3) : 0
            let trackW = max(20, geo.size.width - gutter - gap)
            let ticks = model.ticks(width: trackW)
            let bodyH = max(0, geo.size.height - 20)
            let shown = visible(height: bodyH)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: gap) {
                    if gutter > 0 { Color.clear.frame(width: gutter, height: 12) }
                    SwimAxis(model: model, ticks: ticks).frame(width: trackW)
                }
                ZStack(alignment: .topLeading) {
                    SwimGrid(model: model, ticks: ticks)
                        .frame(width: trackW, height: bodyH)
                        .offset(x: gutter + gap)
                    VStack(alignment: .leading, spacing: 0) {
                        if model.ctx.droids.isEmpty {
                            Text("No droids yet").font(pal.sans(11)).foregroundStyle(pal.text2)
                                .frame(height: rowHeight)
                        }
                        ForEach(shown) { row in
                            switch row {
                            case .header(let name):
                                Text(name).dsLabel(pal.text3, in: pal).lineLimit(1).truncationMode(.tail)
                                    .frame(maxWidth: gutter > 0 ? gutter : .infinity, alignment: .leading)
                                    .frame(height: headerHeight, alignment: .bottomLeading)
                                    .padding(.bottom, 2)
                            case .lane(let d):
                                lane(d, trackW: trackW, gap: gap)
                            case .more(let n):
                                Text("+\(n) more").font(pal.mono(9)).foregroundStyle(pal.text3)
                                    .frame(height: rowHeight)
                            }
                        }
                    }
                }
            }
        }
    }

    private func visible(height: CGFloat) -> [SwimRow] {
        var used: CGFloat = 0
        var out: [SwimRow] = []
        let lanes = rows.filter { if case .lane = $0 { return true } else { return false } }.count
        var shownLanes = 0
        for row in rows {
            let h: CGFloat = { if case .header = row { return headerHeight + 2 } else { return rowHeight } }()
            if used + h + rowHeight > height, row.id != rows.last?.id {
                if shownLanes < lanes { out.append(.more(lanes - shownLanes)) }
                return dropTrailingHeader(out)
            }
            used += h
            out.append(row)
            if case .lane = row { shownLanes += 1 }
        }
        return out
    }

    private func dropTrailingHeader(_ rows: [SwimRow]) -> [SwimRow] {
        var r = rows
        if r.count >= 2, case .header = r[r.count - 2], case .more = r[r.count - 1] { r.remove(at: r.count - 2) }
        return r
    }

    @ViewBuilder private func lane(_ d: ModeDroid, trackW: CGFloat, gap: CGFloat) -> some View {
        let title = HStack(spacing: 6) {
            SwimStatusMark(status: d.status)
            Text(d.title).font(pal.sans(11))
                .foregroundStyle(hovered == d.id ? pal.text : pal.text2)
                .lineLimit(1).truncationMode(.tail)
        }
        let bar = model.bars[d.id].map {
            SwimBarView(droid: d, bar: $0, window: model.window, height: barHeight, highlighted: hovered == d.id)
        }
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 2) {
                    title.frame(height: 14)
                    bar.frame(width: trackW, height: barHeight + 4)
                }
            } else {
                HStack(spacing: gap) {
                    title.frame(width: gutter, alignment: .leading)
                    bar.frame(width: trackW, height: rowHeight)
                }
            }
        }
        .frame(height: rowHeight)
        .background(hovered == d.id ? pal.hover : .clear)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = d.id } else if hovered == d.id { hovered = nil }
        }
        .onTapGesture { model.ctx.open(d.id) }
        .help(model.help(d))
    }
}

/// Status glyph that reads without colour.
private struct SwimStatusMark: View {
    @Environment(\.modePalette) private var pal
    let status: ModeStatus
    var body: some View {
        ZStack {
            switch status {
            case .working: Circle().fill(pal.status(.working)).frame(width: 6, height: 6)
            case .waiting:
                Circle().fill(pal.status(.waiting)).frame(width: 6, height: 6)
                Circle().strokeBorder(pal.status(.waiting), lineWidth: 1).frame(width: 10, height: 10)
            case .idle: Circle().strokeBorder(pal.status(.idle), lineWidth: 1).frame(width: 6, height: 6)
            case .error: Rectangle().fill(pal.status(.error)).frame(width: 6, height: 6)
            case .done:
                Image(systemName: "checkmark").font(.system(size: 7, weight: .light)).foregroundStyle(pal.status(.done))
            }
        }
        .frame(width: 10, height: 10)
    }
}

#Preview("Swimlanes · strip") { SwimlanesView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Swimlanes · column") { SwimlanesView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Swimlanes · compact") { SwimlanesView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Swimlanes · regular") { SwimlanesView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Swimlanes · large") { SwimlanesView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Swimlanes · 60 droids") { SwimlanesView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Swimlanes · empty") { SwimlanesView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
