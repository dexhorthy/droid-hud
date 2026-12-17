import DroidHUDCore
import SwiftUI

/// Swimlanes: when things happened over the last three hours, NOW on the right edge.
///
/// What each thing means:
/// - **Row** = one droid that is running, stuck or needs you, with its full title (two lines when
///   needed). Idle and finished droids get no row; each workstream header counts its resting droids,
///   and the bottom line counts them all.
/// - **Position, vertical**: droids that need you are pinned to the top, then one block per workstream
///   (blocks with an error first, then the busiest). Within a block, stuck droids first, then the
///   longest running.
/// - **Position, horizontal** = real clock time; the axis shows local hours and NOW is the right edge.
///   A bar spans the droid's working time. A bar that began before the window starts at its left edge;
///   the time on the row says how long it has really been running.
/// - **Colour**: orange only for needs-you (from when it started waiting), the error colour for stuck,
///   everything else neutral.
/// - **Size**: bar length is time; nothing else has size.
/// - **Motion**: none. Bars move only when the data refreshes.
enum SwimlanesMode {
    static let descriptor = ModeDescriptor(
        id: "swimlanes", name: "Swimlanes",
        blurb: "When each droid worked over the last three hours, grouped by workstream, NOW on the right.",
        symbol: "chart.bar.xaxis", category: .data, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SwimlanesView(ctx: $0)) })
}

/// Bars, the time window and titles shared by every size.
struct SwimModel {
    let ctx: ModeContext
    let window: SwimWindow
    let bars: [String: SwimBar]
    let titles: [String: String]
    let sections: [SwimlanesLayout.Section]

    init(_ ctx: ModeContext) {
        self.ctx = ctx
        window = SwimlanesLayout.recent(now: ctx.now)
        var bars: [String: SwimBar] = [:]
        for d in ctx.droids {
            bars[d.id] = SwimlanesLayout.bar(id: d.id, startedAt: d.startedAt, lastActivity: d.lastActivity,
                                             live: d.status == .working || d.status == .waiting, now: ctx.now)
        }
        self.bars = bars
        titles = SwimlanesLayout.laneTitles(ctx.droids)
        sections = SwimlanesLayout.sections(ctx.droids)
    }

    var lanes: [ModeDroid] { sections.flatMap(\.droids) }

    func title(_ d: ModeDroid) -> String { titles[d.id] ?? d.title }

    func ticks(width: CGFloat, minSpacing: CGFloat = 56) -> [Date] {
        let step = SwimlanesLayout.tickStep(window, width: width, minSpacing: minSpacing)
        return SwimlanesLayout.ticks(window, step: step, utcOffset: TimeInterval(TimeZone.current.secondsFromGMT(for: ctx.now)))
    }

    /// The words on a row's right: how long it has run, how long it has waited, or "error".
    func note(_ d: ModeDroid) -> String {
        switch d.status {
        case .waiting:
            return "waiting " + SwimlanesLayout.durationLabel(ctx.now.timeIntervalSince(d.lastActivity ?? d.startedAt ?? ctx.now))
        case .error: return "error"
        default:
            guard let b = bars[d.id] else { return "" }
            return SwimlanesLayout.durationLabel(b.end.timeIntervalSince(b.start))
        }
    }

    func help(_ d: ModeDroid) -> String {
        var parts = [d.title, d.status.label]
        if let s = d.startedAt { parts.append("started \(SwimModel.clock.string(from: s))") }
        return parts.joined(separator: " · ")
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

struct SwimlanesView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    var body: some View {
        let m = SwimModel(ctx)
        Group {
            if ctx.sizeClass == .strip { strip(m) } else { list(m) }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }

    private var accessibility: String {
        if ctx.droids.isEmpty { return "Swimlanes. No droids." }
        let words = SwimlanesLayout.headline(ctx.droids).map { "\($0.count) \($0.word)" }
            + (SwimlanesLayout.footer(ctx.droids).map { [$0] } ?? [])
        return "Swimlanes, last three hours. " + words.joined(separator: ", ")
    }

    // MARK: Lane list (column, compact, regular, large)

    private func list(_ m: SwimModel) -> some View {
        let pad = ctx.sizeClass == .compact || ctx.sizeClass == .column ? DS.space(3) : DS.space(4)
        let footer = SwimlanesLayout.footer(ctx.droids)
        return VStack(alignment: .leading, spacing: DS.space(2)) {
            header
            if ctx.droids.isEmpty {
                quiet("No droids yet")
            } else if m.lanes.isEmpty {
                quiet("Nothing running")
            } else {
                LaneList(model: m, hovered: $hovered)
            }
            if let footer { footerRow(footer) }
        }
        .padding(pad)
    }

    /// Only counts that aren't zero; the working count goes first when space is tight.
    private var header: some View {
        let all = SwimlanesLayout.headline(ctx.droids)
        return ViewThatFits(in: .horizontal) {
            headerRow(all)
            headerRow(all.filter { $0.status != .working })
        }
        .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
    }

    private func headerRow(_ items: [(count: Int, word: String, status: ModeStatus)]) -> some View {
        HStack(spacing: DS.space(3)) {
            ForEach(items, id: \.word) { item in
                Text("\(item.count) \(item.word)")
                    .dsLabel(item.status == .waiting ? pal.accent : item.status == .error ? pal.error : pal.text2, in: pal)
                    .lineLimit(1).fixedSize()
            }
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(pal.sans(13)).foregroundStyle(pal.text2).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func footerRow(_ text: String) -> some View {
        let by = Dictionary(grouping: SwimlanesLayout.resting(ctx.droids), by: SwimlanesLayout.workstream)
            .map { "\($0.value.count) in \($0.key)" }.sorted()
        return Text(text).dsLabel(pal.faint, in: pal).lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 16, alignment: .leading)
            .padding(.top, DS.space(2))
            .overlay(alignment: .top) { Rectangle().fill(pal.line).frame(height: DS.Stroke.line) }
            .help(by.joined(separator: "\n"))
    }

    // MARK: Strip

    private func strip(_ m: SwimModel) -> some View {
        let side: CGFloat = 112, pad = DS.space(3)
        return HStack(spacing: pad) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SwimlanesLayout.headline(ctx.droids).prefix(2), id: \.word) { item in
                    Text("\(item.count) \(item.word)")
                        .dsLabel(item.status == .waiting ? pal.accent : item.status == .error ? pal.error : pal.text2, in: pal)
                        .lineLimit(1)
                }
                if ctx.droids.isEmpty { Text("No droids").dsLabel(pal.text3, in: pal) }
            }
            .frame(width: side, alignment: .leading)
            PackedTrack(model: m, hovered: $hovered)
                .padding(.vertical, DS.space(2))
        }
        .padding(.horizontal, pad)
        .frame(maxHeight: .infinity)
    }
}

/// Hour hairlines and the NOW line on the right edge, drawn behind the bars.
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
            let nx = size.width - 0.5
            var now = Path()
            now.move(to: CGPoint(x: nx, y: 0)); now.addLine(to: CGPoint(x: nx, y: size.height))
            c.stroke(now, with: .color(pal.text2), lineWidth: DS.Stroke.line)
        }
        .allowsHitTesting(false)
    }
}

/// Local clock times along the top, and NOW at the right edge.
private struct SwimAxis: View {
    @Environment(\.modePalette) private var pal
    let model: SwimModel
    let ticks: [Date]
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(ticks, id: \.self) { t in
                    let x = model.window.x(t, width: geo.size.width)
                    // Labels that would run into NOW or off the left edge are dropped.
                    if x > 16, geo.size.width - x > 44 {
                        Text(SwimModel.clock.string(from: t)).font(pal.mono(10)).monospacedDigit()
                            .foregroundStyle(pal.text3).fixedSize()
                            .position(x: x, y: 7)
                    }
                }
                Text("NOW").dsLabel(pal.text, in: pal).fixedSize()
                    .frame(width: geo.size.width, alignment: .trailing)
            }
        }
        .frame(height: 14)
    }
}

/// One bar: neutral while working, orange from when it started waiting, the error colour when stuck,
/// a hollow outline once done.
private struct SwimBarView: View {
    @Environment(\.modePalette) private var pal
    let droid: ModeDroid
    let bar: SwimBar
    let window: SwimWindow
    let height: CGFloat

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let x0 = window.x(bar.start, width: w)
            let x1 = max(window.x(bar.end, width: w), x0 + 2)
            let y = (geo.size.height - height) / 2
            let shape = RoundedRectangle(cornerRadius: DS.Radius.xs)
            ZStack(alignment: .topLeading) {
                if droid.status == .done {
                    shape.strokeBorder(pal.faint, lineWidth: DS.Stroke.line)
                        .frame(width: x1 - x0, height: height).offset(x: x0, y: y)
                } else {
                    shape.fill(fill).frame(width: x1 - x0, height: height).offset(x: x0, y: y)
                    if droid.status == .waiting, let since = droid.lastActivity, since > bar.start {
                        let xs = min(max(window.x(since, width: w), x0), x1 - 2)
                        shape.fill(pal.accent).frame(width: x1 - xs, height: height).offset(x: xs, y: y)
                    }
                }
            }
        }
    }

    private var fill: Color {
        switch droid.status {
        case .waiting: return droid.lastActivity == nil ? pal.accent : pal.text3
        case .working: return pal.text3
        case .error: return pal.error
        case .idle: return pal.lineStrong
        case .done: return .clear
        }
    }
}

/// Strip: every bar packed onto as few tracks as fit; the least urgent drop off first.
private struct PackedTrack: View {
    @Environment(\.modePalette) private var pal
    let model: SwimModel
    @Binding var hovered: String?

    var body: some View {
        let all = model.lanes.filter { model.bars[$0.id] != nil }
        GeometryReader { geo in
            let ticks = model.ticks(width: geo.size.width, minSpacing: 64)
            let h = max(1, geo.size.height)
            let limited = SwimlanesLayout.packLimited(all.compactMap { model.bars[$0.id] },
                                                      maxTracks: max(1, Int(h / 4)), gap: model.window.duration * 0.01)
            let droids = limited.kept.map { all[$0] }
            let bars = limited.kept.compactMap { model.bars[all[$0].id] }
            let n = max(limited.count, 1)
            let pitch = min(8, h / CGFloat(n))
            let barH = max(2, pitch - 2)
            let top = (h - pitch * CGFloat(n)) / 2
            ZStack(alignment: .topLeading) {
                SwimGrid(model: model, ticks: ticks).frame(width: geo.size.width, height: h)
                ForEach(Array(droids.enumerated()), id: \.element.id) { i, d in
                    SwimBarView(droid: d, bar: bars[i], window: model.window, height: barH)
                        .frame(width: geo.size.width, height: pitch)
                        .offset(y: top + CGFloat(limited.tracks[i]) * pitch)
                        .help(model.help(d))
                        .onTapGesture { model.ctx.open(d.id) }
                }
                if droids.count < all.count {
                    Text("+\(all.count - droids.count) more").dsLabel(pal.text2, in: pal)
                        .padding(.horizontal, 3).background(pal.bg)
                        .frame(width: geo.size.width, height: h, alignment: .bottomLeading)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}

/// One lane per droid under section headers, with the hour axis on top.
private struct LaneList: View {
    @Environment(\.modePalette) private var pal
    let model: SwimModel
    @Binding var hovered: String?

    static let headerHeight: CGFloat = 24
    static let moreHeight: CGFloat = 20
    static let lineHeight: CGFloat = 17
    static let barHeight: CGFloat = 6

    private func laneHeight(_ lines: Int) -> CGFloat { CGFloat(lines) * Self.lineHeight + Self.barHeight + 10 }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let ticks = model.ticks(width: width, minSpacing: max(56, width / 7))
            let bodyH = max(0, geo.size.height - 18)
            // Room for the note on the right ("2h 40m", "waiting 12m").
            let titleW = Double(width) - 92
            let lines = Dictionary(uniqueKeysWithValues: model.lanes.map {
                ($0.id, SwimlanesLayout.titleLines(model.title($0), width: titleW))
            })
            let rows = SwimlanesLayout.rows(model.sections, height: Double(bodyH), header: Double(Self.headerHeight),
                                            more: Double(Self.moreHeight)) { Double(laneHeight(lines[$0.id] ?? 1)) }
            let byId = Dictionary(uniqueKeysWithValues: model.lanes.map { ($0.id, $0) })
            VStack(alignment: .leading, spacing: 4) {
                SwimAxis(model: model, ticks: ticks).frame(width: width)
                ZStack(alignment: .topLeading) {
                    SwimGrid(model: model, ticks: ticks).frame(width: width, height: bodyH)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            switch row {
                            case .header(let i): header(model.sections[i], width: width)
                            case .lane(let id):
                                if let d = byId[id] { lane(d, lines: lines[id] ?? 1, width: width) }
                            case .more(let n):
                                Text("+\(n) more").dsLabel(pal.text2, in: pal)
                                    .frame(height: Self.moreHeight, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
    }

    private func header(_ s: SwimlanesLayout.Section, width: CGFloat) -> some View {
        let ask = s.kind == .needsYou
        return HStack(spacing: DS.space(1)) {
            Text(s.name).dsLabel(ask ? pal.accent : pal.text2, in: pal).lineLimit(1).truncationMode(.tail)
            Text("\(s.droids.count)").dsLabel(ask ? pal.accent : pal.faint, in: pal)
            Spacer(minLength: DS.space(2))
            if s.resting > 0 { Text("\(s.resting) resting").dsLabel(pal.faint, in: pal).lineLimit(1).fixedSize() }
        }
        .padding(.bottom, 3)
        .frame(width: width, height: Self.headerHeight, alignment: .bottomLeading)
        .background(pal.bg)
    }

    private func lane(_ d: ModeDroid, lines: Int, width: CGFloat) -> some View {
        let noteInk = d.status == .waiting ? pal.accent : d.status == .error ? pal.error : pal.text2
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: DS.space(2)) {
                Text(model.title(d)).font(pal.sans(13)).foregroundStyle(pal.text)
                    .lineLimit(lines).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if d.status == .error {
                        Text(model.note(d)).dsLabel(noteInk, in: pal)
                    } else {
                        Text(model.note(d)).font(pal.mono(10)).monospacedDigit().foregroundStyle(noteInk)
                    }
                }
                .lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 4)
            if let bar = model.bars[d.id] {
                SwimBarView(droid: d, bar: bar, window: model.window, height: Self.barHeight)
                    .frame(width: width, height: Self.barHeight)
            }
        }
        .padding(.top, 4)
        .frame(width: width, height: laneHeight(lines), alignment: .topLeading)
        .background(hovered == d.id ? pal.hover : .clear)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = d.id } else if hovered == d.id { hovered = nil }
        }
        .onTapGesture { model.ctx.open(d.id) }
        .help(model.help(d))
    }
}

private func swimPreview(_ size: HUDSizeClass, count: Int = 12, palette: DS.Palette = .dark) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count), palette: palette)
    return SwimlanesView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
        .environment(\.modePalette, palette)
}

#Preview("Swimlanes · strip") { swimPreview(.strip) }
#Preview("Swimlanes · column") { swimPreview(.column) }
#Preview("Swimlanes · compact") { swimPreview(.compact) }
#Preview("Swimlanes · regular") { swimPreview(.regular) }
#Preview("Swimlanes · large") { swimPreview(.large) }
#Preview("Swimlanes · large · 60") { swimPreview(.large, count: 60) }
#Preview("Swimlanes · regular · empty") { swimPreview(.regular, count: 0) }
#Preview("Swimlanes · regular · light") { swimPreview(.regular, palette: .light) }
