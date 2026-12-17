import DroidHUDCore
import SwiftUI

enum HeatmapMode {
    static let descriptor = ModeDescriptor(
        id: "heatmap", name: "Heatmap", blurb: "Contribution-style grid of how many droids were busy over time.",
        symbol: "square.grid.3x3", category: .data, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(HeatmapView(ctx: $0)) })
}

/// Shades and spans shared by the heatmap's pieces.
struct HeatmapModel {
    let ctx: ModeContext
    let spans: [HeatmapSpan]
    let byId: [String: ModeDroid]

    init(_ ctx: ModeContext) {
        self.ctx = ctx
        spans = ctx.droids.compactMap { d in
            HeatmapLayout.span(id: d.id, startedAt: d.startedAt, lastActivity: d.lastActivity,
                               live: d.status == .working || d.status == .waiting, now: ctx.now)
        }
        byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    var busyNow: Int { ctx.droids.filter { $0.status == .working || $0.status == .waiting }.count }
    var waiting: Int { ctx.droids.filter { $0.status == .waiting }.count }

    /// Seconds back to the oldest span, with a little lead-in so the first cell isn't the left edge.
    var range: TimeInterval {
        let oldest = spans.map { ctx.now.timeIntervalSince($0.start) }.max() ?? 0
        return max(oldest * 1.15, 3600)
    }

    func grid(columns: Int, rows: Int, transposed: Bool = false) -> HeatmapGrid {
        let bin = HeatmapLayout.binSeconds(covering: range, cells: max(columns * rows, 1))
        return HeatmapLayout.timeline(spans, now: ctx.now, columns: columns, rows: rows, binSeconds: bin,
                                      transposed: transposed)
    }

    func contributors(_ grid: HeatmapGrid, _ i: HeatmapIndex) -> [ModeDroid] {
        let from = grid.start(i)
        return HeatmapLayout.contributors(spans, from: from, to: from.addingTimeInterval(grid.binSeconds))
            .compactMap { byId[$0.id] }
    }

    /// "14:05 · 3 busy · Fix flaky login test +2"
    func caption(_ grid: HeatmapGrid, _ i: HeatmapIndex) -> String {
        let who = contributors(grid, i)
        let time = Self.clock.string(from: grid.start(i))
        guard let first = who.first else { return "\(time) · idle" }
        let more = who.count > 1 ? " +\(who.count - 1)" : ""
        return "\(time) · \(who.count) busy · \(first.title)\(more)"
    }

    /// Total droid-hours on the grid.
    func droidHours(_ grid: HeatmapGrid) -> String {
        HeatmapLayout.droidHours(grid.total * grid.binSeconds / 3600)
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    /// Bin length as a short label: "1M", "5M", "1H".
    static func binLabel(_ s: TimeInterval) -> String {
        s < 3600 ? "\(Int(s / 60))M" : (s < 86_400 ? "\(Int(s / 3600))H" : "\(Int(s / 86_400))D")
    }

    /// Five solid steps from empty to busiest. Neutral only: orange is reserved for "needs you".
    static func shade(_ level: Int, _ p: DS.Palette) -> Color {
        switch level {
        case 0: return p.hover
        case 1: return p.lineStrong
        case 2: return p.faint
        case 3: return p.text2
        default: return p.text
        }
    }

    /// Columns of square cells that fit `width` when `rows` cells must fit `height`.
    static func columns(width: CGFloat, height: CGFloat, rows: Int, maxCell: CGFloat) -> Int {
        // Mirrors HeatmapGeometry.fit so the grid spans the full width.
        let cell = min(maxCell, max(1, (height / CGFloat(max(rows, 1)) * 6 / 7 + 1e-9).rounded(.down)))
        let gap = max(1, (cell / 6).rounded())
        return max(1, Int(((width + gap) / (cell + gap)).rounded(.down)))
    }
}

struct HeatmapView: View {
    private var pal: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var hovered: HeatmapIndex?

    var body: some View {
        let model = HeatmapModel(ctx)
        Group {
            switch ctx.sizeClass {
            case .strip: strip(model)
            case .column: column(model)
            case .compact: compact(model)
            case .regular, .large: full(model)
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }

    // MARK: Size classes

    private func strip(_ m: HeatmapModel) -> some View {
        let pad = DS.space(2), side: CGFloat = 104, trail: CGFloat = ctx.size.width >= 1100 ? 220 : 150
        let gridW = max(40, ctx.size.width - side - trail - pad * 4)
        let gridH = max(8, ctx.size.height - pad * 2)
        let rows = gridH >= 40 ? 4 : 2
        let cols = HeatmapModel.columns(width: gridW, height: gridH, rows: rows, maxCell: 18)
        let grid = m.grid(columns: cols, rows: rows)
        return HStack(spacing: pad) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Activity").dsLabel(pal.text3, in: pal)
                busyLine(m, size: 13)
            }
            .frame(width: side, alignment: .leading)
            HeatmapGridView(grid: grid, maxCell: 18, hovered: $hovered) { open(m, grid, $0) }
                .frame(width: gridW, height: gridH)
            VStack(alignment: .trailing, spacing: 4) {
                Text(hoverText(m, grid) ?? "\(HeatmapModel.binLabel(grid.binSeconds)) cells · \(m.droidHours(grid)) droid-h")
                    .font(pal.mono(9)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
                legend
            }
            .frame(width: trail, alignment: .trailing)
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxHeight: .infinity)
    }

    private func column(_ m: HeatmapModel) -> some View {
        let pad = DS.space(3)
        let w = ctx.size.width - pad * 2
        let gridH = max(80, (ctx.size.height - 120) * 0.62)
        let cols = 6
        let pitch = min(w / CGFloat(cols), 18)
        let rows = max(4, Int(gridH / pitch))
        let grid = m.grid(columns: cols, rows: rows, transposed: true)
        return VStack(alignment: .leading, spacing: DS.space(2)) {
            header(m, grid)
            let g = HeatmapGeometry.fit(rows: rows, cols: cols, in: CGSize(width: w, height: CGFloat(rows) * pitch), maxCell: 16)
            HeatmapGridView(grid: grid, maxCell: 16, hovered: $hovered, center: false) { open(m, grid, $0) }
                .frame(width: g.width, height: g.height)
                .frame(maxWidth: .infinity)
            axis(grid).frame(width: g.width).frame(maxWidth: .infinity)
            Rectangle().fill(pal.line).frame(height: DS.Stroke.line)
            lanes(m, grid: grid, compactRows: true)
        }
        .padding(pad)
    }

    private func compact(_ m: HeatmapModel) -> some View {
        let pad = DS.space(3)
        let w = ctx.size.width - pad * 2
        let rows = 7
        let gridH = max(40, ctx.size.height - pad * 2 - 76)
        let cols = HeatmapModel.columns(width: w, height: gridH, rows: rows, maxCell: 14)
        let grid = m.grid(columns: cols, rows: rows)
        return VStack(alignment: .leading, spacing: DS.space(2)) {
            header(m, grid)
            let g = HeatmapGeometry.fit(rows: rows, cols: cols, in: CGSize(width: w, height: gridH), maxCell: 14)
            Spacer(minLength: 0)
            HeatmapGridView(grid: grid, maxCell: 14, hovered: $hovered, center: false) { open(m, grid, $0) }
                .frame(width: g.width, height: g.height)
                .frame(maxWidth: .infinity)
            axis(grid).frame(width: g.width).frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            HStack {
                Text(hoverText(m, grid) ?? "\(m.droidHours(grid)) droid-h")
                    .font(pal.mono(9)).foregroundStyle(pal.text2).lineLimit(1)
                Spacer(minLength: 4)
                legend
            }
        }
        .padding(pad)
    }

    private func full(_ m: HeatmapModel) -> some View {
        let pad = DS.space(4)
        let w = ctx.size.width - pad * 2
        let large = ctx.sizeClass == .large
        let rows = 7
        let maxCell: CGFloat = large ? 16 : 12
        let gridH = CGFloat(rows) * (maxCell + max(1, (maxCell / 6).rounded()))
        let cols = HeatmapModel.columns(width: w, height: gridH, rows: rows, maxCell: maxCell)
        let grid = m.grid(columns: cols, rows: rows)
        return VStack(alignment: .leading, spacing: DS.space(3)) {
            HStack(alignment: .firstTextBaseline, spacing: large ? DS.space(6) : DS.space(4)) {
                stat("Busy now", "\(m.busyNow)", accent: m.waiting > 0 ? "\(m.waiting) need you" : nil)
                stat("Droid-hours", m.droidHours(grid))
                stat("Peak busy", HeatmapLayout.droidHours(grid.maxValue))
                Spacer(minLength: 0)
                if large { legend }
            }
            VStack(alignment: .leading, spacing: DS.space(1)) {
                let g = HeatmapGeometry.fit(rows: rows, cols: cols, in: CGSize(width: w, height: gridH), maxCell: maxCell)
                HeatmapGridView(grid: grid, maxCell: maxCell, hovered: $hovered, center: false) { open(m, grid, $0) }
                    .frame(width: g.width, height: g.height)
                axis(grid).frame(width: g.width)
            }
            HStack(spacing: DS.space(2)) {
                Text(hoverText(m, grid) ?? "Each cell is \(HeatmapModel.binLabel(grid.binSeconds).lowercased()) · time runs down, then right")
                    .font(pal.mono(9)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if !large { legend }
            }
            Rectangle().fill(pal.line).frame(height: DS.Stroke.line)
            lanes(m, grid: grid, compactRows: false)
        }
        .padding(pad)
    }

    // MARK: Pieces

    private func busyLine(_ m: HeatmapModel, size: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text("\(m.busyNow) busy").font(pal.mono(size)).monospacedDigit().foregroundStyle(pal.text)
            if m.waiting > 0 {
                Circle().fill(pal.accent).frame(width: 6, height: 6).help("\(m.waiting) need you")
            }
        }
    }

    private func header(_ m: HeatmapModel, _ grid: HeatmapGrid) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Activity").dsLabel(pal.text3, in: pal)
            Spacer(minLength: 4)
            busyLine(m, size: 12)
        }
    }

    private func stat(_ label: String, _ value: String, accent: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).dsLabel(pal.text3, in: pal).lineLimit(1).fixedSize()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(pal.sans(22)).monospacedDigit().foregroundStyle(pal.text)
                if let accent {
                    Text(accent).font(pal.mono(9)).foregroundStyle(pal.accent).lineLimit(1).fixedSize()
                }
            }
        }
    }

    private func axis(_ grid: HeatmapGrid) -> some View {
        HStack {
            Text(HeatmapModel.clock.string(from: grid.starts.min() ?? ctx.now))
            Spacer()
            Text("Now \(HeatmapModel.clock.string(from: ctx.now))")
        }
        .font(pal.mono(9)).foregroundStyle(pal.text3)
    }

    private var legend: some View {
        HStack(spacing: 3) {
            Text("Less").font(pal.mono(9)).foregroundStyle(pal.text3)
            ForEach(0..<HeatmapLayout.levels, id: \.self) { l in
                RoundedRectangle(cornerRadius: DS.Radius.xs).fill(HeatmapModel.shade(l, pal)).frame(width: 8, height: 8)
            }
            Text("More").font(pal.mono(9)).foregroundStyle(pal.text3)
        }
        .fixedSize()
    }

    /// One row per droid, most urgent first, showing when it was busy across the grid's time range.
    private func lanes(_ m: HeatmapModel, grid: HeatmapGrid, compactRows: Bool) -> some View {
        let sorted = ctx.droids.sorted {
            $0.status.urgency != $1.status.urgency ? $0.status.urgency < $1.status.urgency : $0.id < $1.id
        }
        let rowH: CGFloat = compactRows ? 30 : 20
        return GeometryReader { geo in
            let fit = max(0, Int((geo.size.height - 14) / rowH))
            let shown = sorted.count > fit ? Array(sorted.prefix(max(fit - 1, 0))) : sorted
            VStack(alignment: .leading, spacing: 0) {
                if sorted.isEmpty {
                    Text("No droids yet").font(pal.sans(11)).foregroundStyle(pal.text2)
                }
                ForEach(shown) { d in
                    HeatmapLane(droid: d, span: m.spans.first { $0.id == d.id }, grid: grid, now: ctx.now,
                                stacked: compactRows)
                        .frame(height: rowH)
                        .contentShape(Rectangle())
                        .onTapGesture { ctx.open(d.id) }
                }
                if shown.count < sorted.count {
                    Text("+\(sorted.count - shown.count) more").font(pal.mono(9))
                        .foregroundStyle(pal.text3).frame(height: rowH)
                }
            }
        }
    }

    private func hoverText(_ m: HeatmapModel, _ grid: HeatmapGrid) -> String? {
        guard let h = hovered, h.row < grid.rows, h.col < grid.cols else { return nil }
        return m.caption(grid, h)
    }

    private func open(_ m: HeatmapModel, _ grid: HeatmapGrid, _ i: HeatmapIndex) {
        if let d = m.contributors(grid, i).first { ctx.open(d.id) }
    }
}

/// A droid's own row of cells spanning the same time range as the main grid.
struct HeatmapLane: View {
    @Environment(\.modePalette) private var pal
    let droid: ModeDroid
    let span: HeatmapSpan?
    let grid: HeatmapGrid
    let now: Date
    let stacked: Bool

    var body: some View {
        let title = HStack(spacing: 6) {
            StatusMark(status: droid.status)
            Text(droid.title).font(pal.sans(11)).foregroundStyle(pal.text2)
                .lineLimit(1).truncationMode(.tail)
        }
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 3) { title; cells.frame(height: 5) }
            } else {
                HStack(spacing: DS.space(2)) { title.frame(width: 150, alignment: .leading); cells.frame(height: 6) }
            }
        }
        .help("\(droid.title) · \(droid.status.label)")
    }

    private var cells: some View {
        Canvas { c, size in
            let count = max(1, min(grid.cols * 2, Int(size.width / 4)))
            let total = grid.binSeconds * Double(grid.rows * grid.cols)
            let bin = total / Double(count)
            let from = grid.starts.min() ?? now
            let values = span.map { HeatmapLayout.bins([$0], from: from, binSeconds: bin, count: count) }
                ?? [Double](repeating: 0, count: count)
            let pitch = size.width / CGFloat(count)
            let ink: Color = droid.status == .waiting ? pal.accent : pal.text2
            for (k, v) in values.enumerated() {
                let r = CGRect(x: CGFloat(k) * pitch, y: 0, width: max(1, pitch - 1), height: size.height)
                c.fill(Path(r), with: .color(v > 0 ? ink.opacity(v >= 0.5 ? 1 : 0.5) : pal.hover))
            }
        }
    }
}

/// Status glyph that reads without colour: filled dot, ring for "needs you", square for error, check for done.
private struct StatusMark: View {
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

/// The contribution grid itself. Hover shows a cell's time and droids; click opens its busiest droid.
struct HeatmapGridView: View {
    @Environment(\.modePalette) private var pal
    let grid: HeatmapGrid
    let maxCell: CGFloat
    @Binding var hovered: HeatmapIndex?
    var center = true
    let onTap: (HeatmapIndex) -> Void

    init(grid: HeatmapGrid, maxCell: CGFloat, hovered: Binding<HeatmapIndex?>, center: Bool = true,
         onTap: @escaping (HeatmapIndex) -> Void) {
        self.grid = grid; self.maxCell = maxCell; _hovered = hovered; self.center = center; self.onTap = onTap
    }

    var body: some View {
        GeometryReader { geo in
            let g = HeatmapGeometry.fit(rows: grid.rows, cols: grid.cols, in: geo.size, maxCell: maxCell, center: center)
            let peak = grid.maxValue
            Canvas { c, _ in
                let radius = min(DS.Radius.xs, g.cell / 4)
                for row in 0..<grid.rows {
                    for col in 0..<grid.cols {
                        let i = HeatmapIndex(row: row, col: col)
                        let level = HeatmapLayout.level(grid.value(i), max: peak)
                        c.fill(Path(roundedRect: g.rect(row: row, col: col), cornerRadius: radius),
                               with: .color(HeatmapModel.shade(level, pal)))
                    }
                }
                if let n = grid.nowIndex {
                    let r = g.rect(row: n.row, col: n.col).insetBy(dx: -1.5, dy: -1.5)
                    c.stroke(Path(roundedRect: r, cornerRadius: radius + 1), with: .color(pal.text), lineWidth: DS.Stroke.line)
                }
                if let h = hovered, h.row < grid.rows, h.col < grid.cols {
                    let r = g.rect(row: h.row, col: h.col).insetBy(dx: -1.5, dy: -1.5)
                    c.stroke(Path(roundedRect: r, cornerRadius: radius + 1), with: .color(pal.text2),
                             lineWidth: DS.Stroke.emphasis)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = g.index(at: p)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { e in if let i = g.index(at: e.location) { onTap(i) } })
        }
    }
}

#Preview("Heatmap · strip") { HeatmapView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Heatmap · column") { HeatmapView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Heatmap · compact") { HeatmapView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Heatmap · regular") { HeatmapView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Heatmap · large") { HeatmapView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Heatmap · 60 droids") { HeatmapView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Heatmap · empty") { HeatmapView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
