import DroidHUDCore
import SwiftUI

/// A transit map. Every workstream is a line, the four stations are the stages a droid passes
/// (queued, working, review, done), and each droid is a train. A droid waiting on you holds at REVIEW.
enum SubwayMode {
    static let descriptor = ModeDescriptor(
        id: "subway", name: "Subway",
        blurb: "One line per workstream; droids ride from QUEUED to DONE.",
        symbol: "tram", category: .game,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SubwayView(ctx: $0)) })

    static func stage(_ s: ModeStatus) -> SubwayStage {
        switch s {
        case .idle: return .queued
        case .working, .error: return .working
        case .waiting: return .review
        case .done: return .done
        }
    }

    /// Trains in priority order (what needs you first) so overflowing platforms keep them visible.
    static func trains(_ droids: [ModeDroid], now: Date) -> [SubwayTrainInput] {
        var indexed = Array(droids.enumerated())
        indexed.sort { a, b in
            let ua = a.element.status.urgency, ub = b.element.status.urgency
            return ua != ub ? ua < ub : a.offset < b.offset
        }
        return indexed.map { pair in
            let d = pair.element
            return SubwayTrainInput(id: d.id, line: d.workstream, stage: stage(d.status), progress: d.progress,
                                    stalled: d.status == .error,
                                    cars: SubwayLayout.cars(startedAt: d.startedAt, now: now))
        }
    }
}

struct SubwayView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    @State private var hoverID: String?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var droidsByID: [String: ModeDroid] {
        Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    var body: some View {
        Group {
            if isStrip { strip } else { board }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg)
    }

    // MARK: Strip: one line carrying every train, with a counts panel

    private var strip: some View {
        let showPanel = ctx.size.width >= 560
        let panelWidth: CGFloat = showPanel ? 150 : 0
        return HStack(spacing: 0) {
            if showPanel {
                SubwayStripPanel(droids: ctx.droids, hovered: hoverID.flatMap { droidsByID[$0] })
                    .frame(width: panelWidth)
                Rectangle().fill(palette.line).frame(width: DS.hairline)
            }
            GeometryReader { geo in
                let h = geo.size.height
                let metrics = SubwayMetrics(axis: .horizontal, alongStart: 12, alongEnd: 12,
                                            crossStart: h * 0.62, crossEnd: h * 0.38, overhang: 14,
                                            carLength: h >= 90 ? 6 : 5, maxCars: 3)
                let map = SubwayLayout.map(trains: SubwayMode.trains(ctx.droids, now: ctx.now), size: geo.size,
                                           metrics: metrics, singleLine: "ALL LINES")
                canvas(map, style: .strip)
            }
        }
    }

    // MARK: Board: the full map

    private var board: some View {
        GeometryReader { geo in
            let alerts = SubwayAlerts.items(ctx.droids)
            let boardRows = SubwayStyle.for(ctx.sizeClass, size: geo.size).boardRows(alerts: alerts.count)
            let boardHeight = boardRows > 0 ? SubwayAlerts.height(rows: boardRows) : 0
            let style = SubwayStyle.for(ctx.sizeClass, size: geo.size, reserve: boardHeight)
            let map = SubwayLayout.map(trains: SubwayMode.trains(ctx.droids, now: ctx.now), size: geo.size,
                                       metrics: style.metrics)
            ZStack(alignment: .bottom) {
                DSDotGrid(color: palette.faint, pitch: 16)
                canvas(map, style: style)
                VStack(spacing: 0) {
                    if boardRows > 0 {
                        SubwayAlerts(alerts: Array(alerts.prefix(boardRows)), total: alerts.count,
                                     lines: map.lines, open: ctx.open)
                            .frame(height: boardHeight)
                    }
                    if style.footer > 0 {
                        SubwayFooter(hovered: hoverID.flatMap { droidsByID[$0] }, map: map,
                                     compact: ctx.sizeClass == .compact || ctx.sizeClass == .column)
                            .frame(height: style.footer)
                    }
                }
            }
        }
    }

    private func canvas(_ map: SubwayMap, style: SubwayStyle) -> some View {
        let byID = droidsByID
        return Canvas { gc, size in
            SubwayDrawing(map: map, style: style, droids: byID, hoverID: hoverID, now: ctx.now, palette: palette).draw(in: &gc)
        }
        .overlay {
            if ctx.droids.isEmpty {
                Text("NO SERVICE · NO DROIDS").dsLabel(palette.faint, size: 9, in: palette)
                    .padding(.horizontal, DS.space(2)).background(palette.bg)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let p): hoverID = map.hitTest(p, tolerance: 7)
            case .ended: hoverID = nil
            }
        }
        .onTapGesture(coordinateSpace: .local) { p in
            if let id = map.hitTest(p, tolerance: 7) { ctx.open(id) }
        }
        .help(hoverID.flatMap { byID[$0] }.map { "\($0.title) · \($0.status.label)" } ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(map))
    }

    private func accessibilitySummary(_ map: SubwayMap) -> String {
        if ctx.droids.isEmpty { return "Subway map, no droids" }
        return map.lines.map { line in
            "Line \(line.bullet) \(line.name): \(line.trainIDs.count) droids"
        }.joined(separator: "; ")
    }
}

// MARK: - Style per size class

struct SubwayStyle {
    enum Kind { case strip, compact, column, regular, large }
    let kind: Kind
    let metrics: SubwayMetrics
    /// Height of the info/legend bar under the map (0 = none).
    let footer: CGFloat
    /// Room for line names next to the bullets.
    let nameWidth: CGFloat
    let labelSize: CGFloat

    static let strip = SubwayStyle(kind: .strip, metrics: SubwayMetrics(), footer: 0, nameWidth: 0, labelSize: 9)

    /// Rows of the service-alerts board under the map (regular and large only).
    func boardRows(alerts: Int) -> Int {
        switch kind {
        case .regular: return min(max(alerts, 1), 4)
        case .large: return min(max(alerts, 1), 5)
        default: return 0
        }
    }

    /// `reserve` is extra room under the map (the alerts board), on top of the footer.
    static func `for`(_ size: HUDSizeClass, size s: CGSize, reserve: CGFloat = 0) -> SubwayStyle {
        let base = forClass(size)
        var m = base.metrics
        m.crossEnd += reserve
        return SubwayStyle(kind: base.kind, metrics: m, footer: base.footer, nameWidth: base.nameWidth,
                           labelSize: base.labelSize)
    }

    private static func forClass(_ size: HUDSizeClass) -> SubwayStyle {
        switch size {
        case .column:
            return SubwayStyle(kind: .column,
                               metrics: SubwayMetrics(axis: .vertical, alongStart: 44, alongEnd: 48,
                                                      crossStart: 62, crossEnd: 14, minLineSpacing: 18,
                                                      maxLineSpacing: 48, overhang: 18),
                               footer: 40, nameWidth: 0, labelSize: 9)
        case .compact:
            return SubwayStyle(kind: .compact,
                               metrics: SubwayMetrics(axis: .horizontal, alongStart: 30, alongEnd: 12,
                                                      crossStart: 34, crossEnd: 44, minLineSpacing: 16,
                                                      maxLineSpacing: 34, overhang: 10, carLength: 4, maxCars: 2),
                               footer: 30, nameWidth: 0, labelSize: 8)
        case .large:
            return SubwayStyle(kind: .large,
                               metrics: SubwayMetrics(axis: .horizontal, alongStart: 170, alongEnd: 28,
                                                      crossStart: 44, crossEnd: 64, minLineSpacing: 22,
                                                      maxLineSpacing: 110, overhang: 22, carLength: 7),
                               footer: 40, nameWidth: 132, labelSize: 10)
        default:
            return SubwayStyle(kind: .regular,
                               metrics: SubwayMetrics(axis: .horizontal, alongStart: 112, alongEnd: 18,
                                                      crossStart: 40, crossEnd: 58, minLineSpacing: 20,
                                                      maxLineSpacing: 96, overhang: 16, carLength: 5),
                               footer: 40, nameWidth: 78, labelSize: 9)
        }
    }
}

// MARK: - Drawing

struct SubwayDrawing {
    let map: SubwayMap
    let style: SubwayStyle
    let droids: [String: ModeDroid]
    let hoverID: String?
    let now: Date
    let palette: DS.Palette

    private var horizontal: Bool { map.axis == .horizontal }
    private let thickness: CGFloat = 5

    func draw(in gc: inout GraphicsContext) {
        drawTracks(&gc)
        drawStations(&gc)
        drawLineLabels(&gc)
        drawTrains(&gc)
        drawOverflow(&gc)
    }

    private func drawTracks(_ gc: inout GraphicsContext) {
        for line in map.lines {
            var p = Path()
            p.move(to: line.start)
            p.addLine(to: line.end)
            gc.stroke(p, with: .color(palette.faint), style: StrokeStyle(lineWidth: DS.Stroke.emphasis, lineCap: .butt))
            // Terminus ticks.
            for end in [line.start, line.end] {
                let tick = horizontal
                    ? CGRect(x: end.x - 0.5, y: end.y - 4, width: 1, height: 8)
                    : CGRect(x: end.x - 4, y: end.y - 0.5, width: 8, height: 1)
                gc.fill(Path(tick), with: .color(palette.faint))
            }
        }
    }

    private func drawStations(_ gc: inout GraphicsContext) {
        guard !map.lines.isEmpty else { return }
        let lo = map.crossRange.lowerBound, hi = map.crossRange.upperBound
        for st in map.stations {
            // An interchange: one hollow bar spanning every line, as on a printed transit map.
            let a = map.point(along: st.along, cross: lo), b = map.point(along: st.along, cross: hi)
            let r: CGFloat = 4
            let rect = CGRect(x: min(a.x, b.x) - r, y: min(a.y, b.y) - r,
                              width: abs(b.x - a.x) + 2 * r, height: abs(b.y - a.y) + 2 * r)
            let shape = Path(roundedRect: rect, cornerRadius: DS.Radius.md)
            gc.fill(shape, with: .color(palette.bg))
            gc.stroke(shape, with: .color(palette.text2), lineWidth: DS.Stroke.line)
            drawStationLabel(&gc, st, rect: rect)
        }
    }

    private func drawStationLabel(_ gc: inout GraphicsContext, _ st: SubwayStation, rect: CGRect) {
        let size = style.labelSize
        let text = Text(st.stage.label).font(palette.mono(size)).tracking(size * 0.1).foregroundColor(palette.faint)
        switch style.kind {
        case .strip:
            gc.draw(text, at: CGPoint(x: rect.midX, y: rect.minY - 5), anchor: .bottom)
        case .column:
            gc.draw(text, at: CGPoint(x: rect.minX - 6, y: rect.midY), anchor: .trailing)
        default:
            gc.draw(text, at: CGPoint(x: rect.midX, y: rect.minY - 6), anchor: .bottom)
        }
    }

    private func drawLineLabels(_ gc: inout GraphicsContext) {
        guard style.kind != .strip else { return }
        for line in map.lines {
            let box: CGFloat = 14
            let center: CGPoint
            switch style.kind {
            case .column: center = CGPoint(x: line.start.x, y: line.start.y - 14)
            default: center = CGPoint(x: line.start.x - 12 - box / 2 - (style.nameWidth > 0 ? style.nameWidth + 6 : 0),
                                      y: line.start.y)
            }
            let rect = CGRect(x: center.x - box / 2, y: center.y - box / 2, width: box, height: box)
            let shape = Path(roundedRect: rect, cornerRadius: DS.Radius.sm)
            gc.fill(shape, with: .color(palette.surface))
            gc.stroke(shape, with: .color(palette.text2), lineWidth: DS.Stroke.line)
            gc.draw(Text(line.bullet).font(palette.mono(9)).foregroundColor(palette.text), at: center, anchor: .center)
            if style.nameWidth > 0 {
                let size: CGFloat = style.labelSize
                let cols = Int(style.nameWidth / (size * 0.64))
                let name = SubwayView.truncate(line.name.uppercased(), maxChars: cols)
                gc.draw(Text(name).font(palette.mono(size)).foregroundColor(palette.text2),
                        at: CGPoint(x: rect.maxX + 6, y: center.y), anchor: .leading)
            }
        }
    }

    private func drawTrains(_ gc: inout GraphicsContext) {
        for t in map.trains {
            guard let d = droids[t.id] else { continue }
            let opacity = SubwayLayout.freshness(lastActivity: d.lastActivity, now: now)
            let color = d.status == .waiting ? palette.accent : palette.status(d.status)
            let car = (t.length - CGFloat(t.cars - 1) * 1.5) / CGFloat(max(t.cars, 1))
            var body = CGRect.zero
            for k in 0..<t.cars {
                let offset = -t.length / 2 + CGFloat(k) * (car + 1.5)
                let r = horizontal
                    ? CGRect(x: t.center.x + offset, y: t.center.y - thickness / 2, width: car, height: thickness)
                    : CGRect(x: t.center.x - thickness / 2, y: t.center.y + offset, width: thickness, height: car)
                gc.fill(Path(roundedRect: r, cornerRadius: 1), with: .color(color.opacity(opacity)))
                body = k == 0 ? r : body.union(r)
            }
            if t.stalled {
                // Signal fault: a small outlined square beside the train.
                let s: CGFloat = 5
                let at = horizontal ? CGPoint(x: body.midX, y: body.minY - 5) : CGPoint(x: body.maxX + 5, y: body.midY)
                gc.stroke(Path(CGRect(x: at.x - s / 2, y: at.y - s / 2, width: s, height: s)),
                          with: .color(palette.status(.error)), lineWidth: DS.Stroke.line)
            }
            if d.status == .waiting {
                gc.stroke(Path(roundedRect: body.insetBy(dx: -2.5, dy: -2.5), cornerRadius: DS.Radius.xs),
                          with: .color(palette.accent), lineWidth: DS.Stroke.line)
            }
            if t.id == hoverID {
                gc.stroke(Path(roundedRect: body.insetBy(dx: -4, dy: -4), cornerRadius: DS.Radius.sm),
                          with: .color(palette.text), lineWidth: DS.Stroke.emphasis)
            }
        }
    }

    private func drawOverflow(_ gc: inout GraphicsContext) {
        for o in map.overflow {
            let text = gc.resolve(Text("+\(o.count)").font(palette.mono(9)).monospacedDigit().foregroundColor(palette.text2))
            let sz = text.measure(in: CGSize(width: 60, height: 20))
            let box = CGRect(x: o.center.x - sz.width / 2 - 2, y: o.center.y - sz.height / 2,
                             width: sz.width + 4, height: sz.height)
            gc.fill(Path(roundedRect: box, cornerRadius: DS.Radius.xs), with: .color(palette.bg))
            gc.draw(text, at: o.center, anchor: .center)
        }
    }
}

// MARK: - Chrome

/// The strip's left panel: line count and status counts, or the hovered train.
struct SubwayStripPanel: View {
    @Environment(\.modePalette) private var palette
    let droids: [ModeDroid]
    let hovered: ModeDroid?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let d = hovered {
                Text(d.workstream?.uppercased() ?? SubwayLayout.unassignedName).dsLabel(palette.text2, size: 9, in: palette)
                    .lineLimit(1).truncationMode(.tail)
                Text(d.title).font(palette.sans(12, weight: .medium)).foregroundStyle(palette.text)
                    .lineLimit(1).truncationMode(.tail)
                Text(d.status.label).dsLabel(d.status == .waiting ? palette.accent : palette.faint, size: 9, in: palette).lineLimit(1)
            } else {
                Text("METRO · \(lineCount) LINES").dsLabel(palette.text2, size: 9, in: palette).lineLimit(1)
                SubwayCounts(droids: droids)
            }
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(palette.surface)
    }

    private var lineCount: Int { Set(droids.map { $0.workstream ?? "" }).count }
}

struct SubwayCounts: View {
    @Environment(\.modePalette) private var palette
    let droids: [ModeDroid]

    var body: some View {
        HStack(spacing: DS.space(2)) {
            ForEach([ModeStatus.waiting, .working, .error, .done], id: \.self) { s in
                let n = droids.filter { $0.status == s }.count
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1).fill(s == .waiting ? palette.accent : palette.status(s))
                        .frame(width: 8, height: 4)
                    Text("\(n)").font(palette.mono(10)).monospacedDigit()
                        .foregroundStyle(n == 0 ? palette.faint : (s == .waiting ? palette.accent : palette.text))
                }
                .help("\(n) \(s.label.lowercased())")
            }
        }
        .lineLimit(1)
    }
}

/// A station's service-alerts board: droids holding at REVIEW (need you) and signal faults (errors).
struct SubwayAlerts: View {
    @Environment(\.modePalette) private var palette
    let alerts: [ModeDroid]
    let total: Int
    let lines: [SubwayLine]
    let open: (String) -> Void

    static let rowHeight: CGFloat = 24
    static func height(rows: Int) -> CGFloat { 26 + CGFloat(rows) * rowHeight }

    static func items(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.filter { $0.status == .waiting || $0.status == .error }
            .sorted { $0.status.urgency < $1.status.urgency }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            HStack {
                Text("SERVICE ALERTS").dsLabel(palette.text2, size: 9, in: palette)
                Spacer(minLength: 0)
                if total > alerts.count { Text("+\(total - alerts.count) MORE").dsLabel(palette.faint, size: 8, in: palette) }
            }
            .frame(height: 26)
            if alerts.isEmpty {
                Text("GOOD SERVICE ON ALL LINES").dsLabel(palette.faint, size: 9, in: palette)
                    .frame(height: Self.rowHeight)
            }
            ForEach(alerts) { d in
                Button { open(d.id) } label: { row(d) }
                    .buttonStyle(.plain)
                    .help("\(d.title) · \(d.status.label)")
            }
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(palette.bg)
    }

    private func row(_ d: ModeDroid) -> some View {
        let waiting = d.status == .waiting
        return HStack(spacing: DS.space(2)) {
            Text(bullet(d)).font(palette.mono(9)).foregroundStyle(palette.text)
                .frame(width: 14, height: 14)
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(palette.text2, lineWidth: DS.Stroke.line))
            Text(d.title).font(palette.sans(12)).foregroundStyle(palette.text).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: DS.space(1))
            Text(waiting ? "HOLDING · NEEDS YOU" : "SIGNAL FAULT")
                .dsLabel(waiting ? palette.accent : palette.status(.error), size: 8, in: palette).lineLimit(1)
        }
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
    }

    private func bullet(_ d: ModeDroid) -> String {
        let key = (d.workstream ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return lines.first { $0.key == key }?.bullet ?? lines.first { $0.key == SubwayLayout.otherLineKey }?.bullet ?? "·"
    }
}

/// Under the map: the hovered train's ticket, or a legend.
struct SubwayFooter: View {
    @Environment(\.modePalette) private var palette
    let hovered: ModeDroid?
    let map: SubwayMap
    let compact: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            Group {
                if let d = hovered {
                    HStack(spacing: DS.space(2)) {
                        RoundedRectangle(cornerRadius: 1).fill(d.status == .waiting ? palette.accent : palette.status(d.status))
                            .frame(width: 10, height: 5)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.title).font(palette.sans(compact ? 11 : 12, weight: .medium)).foregroundStyle(palette.text)
                                .lineLimit(1).truncationMode(.tail)
                            Text(ticket(d)).dsLabel(d.status == .waiting ? palette.accent : palette.faint, size: 8, in: palette)
                                .lineLimit(1).truncationMode(.tail)
                        }
                        Spacer(minLength: 0)
                    }
                } else if compact {
                    HStack { SubwayCounts(droids: []).hidden(); Spacer() }
                        .overlay(alignment: .leading) { legendCompact }
                } else {
                    legend
                }
            }
            .padding(.horizontal, DS.space(3))
            .frame(maxHeight: .infinity)
        }
        .background(palette.bg)
    }

    private func ticket(_ d: ModeDroid) -> String {
        var parts = [d.status.label, d.workstream ?? SubwayLayout.unassignedName]
        if let m = d.machine { parts.append(m) }
        parts.append(SubwayLayout.ageLabel(since: d.startedAt, now: ModeDroid.demoNow > Date() ? ModeDroid.demoNow : Date()))
        return parts.joined(separator: " · ")
    }

    private var legendItems: [(String, Color)] {
        [("RUNNING", palette.status(.working)), ("NEEDS YOU", palette.accent), ("FAULT", palette.status(.error)),
         ("ARRIVED", palette.status(.done))]
    }

    private var legend: some View {
        HStack(spacing: DS.space(3)) {
            ForEach(legendItems, id: \.0) { item in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1).fill(item.1).frame(width: 10, height: 5)
                    Text(item.0).dsLabel(palette.faint, size: 8, in: palette).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Text("\(map.lines.count) LINES").dsLabel(palette.faint, size: 8, in: palette).lineLimit(1)
        }
    }

    private var legendCompact: some View {
        HStack(spacing: DS.space(2)) {
            ForEach(legendItems.prefix(2), id: \.0) { item in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1).fill(item.1).frame(width: 8, height: 4)
                    Text(item.0).dsLabel(palette.faint, size: 8, in: palette).lineLimit(1)
                }
            }
        }
    }
}

extension SubwayView {
    static func truncate(_ s: String, maxChars: Int) -> String {
        guard maxChars > 0 else { return "" }
        guard s.count > maxChars else { return s }
        if maxChars == 1 { return "…" }
        return String(s.prefix(maxChars - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

// MARK: - Previews

private func subwayPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return SubwayView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { subwayPreview(.strip) }
#Preview("Column") { subwayPreview(.column) }
#Preview("Compact") { subwayPreview(.compact) }
#Preview("Regular") { subwayPreview(.regular) }
#Preview("Large · 60") { subwayPreview(.large, count: 60) }
