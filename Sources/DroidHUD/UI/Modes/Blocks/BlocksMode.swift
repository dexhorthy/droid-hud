import DroidHUDCore
import SwiftUI

enum BlocksMode {
    static let descriptor = ModeDescriptor(
        id: "blocks", name: "Blocks",
        blurb: "Falling-blocks well: droids drop in as pieces sized by token use (or run time) against the rest of the fleet, finished droids clear lines, needs-you pieces pile up in the danger zone.",
        symbol: "square.grid.3x3.fill", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(BlocksView(ctx: $0)) })
}

private typealias BL = BlocksLayout

struct BlocksView: View {

    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    var body: some View {
        ZStack(alignment: .topLeading) {
            palette.bg
            content
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder private var content: some View {
        let W = ctx.size.width, H = ctx.size.height
        let labels = BL.labels(ctx.droids)
        switch ctx.sizeClass {
        case .strip:
            let pad: CGFloat = DS.space(1), statsW: CGFloat = 170
            let f = BL.fit(width: H - pad * 2, height: W - statsW - DS.space(6), cols: 3, minRows: 20)
            let well = BL.build(ctx.droids, cols: f.cols, rows: f.rows)
            HStack(spacing: DS.space(3)) {
                BlocksStripStats(ctx: ctx, well: well).frame(width: statsW - DS.space(3), alignment: .leading)
                BlocksWell(ctx: ctx, well: well, labels: labels, cell: f.cell, transposed: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.space(3)).padding(.vertical, pad)
        case .column:
            let pad = DS.space(3), top: CGFloat = 44, bottom: CGFloat = 22
            let f = BL.fit(for: ctx.droids, width: W - pad * 2, height: H - pad * 2 - top - bottom - DS.space(4),
                           cols: 5...10, maxCell: 36)
            let well = BL.build(ctx.droids, cols: f.cols, rows: f.rows)
            VStack(spacing: DS.space(2)) {
                HStack(alignment: .top, spacing: DS.space(3)) {
                    BlocksStat(label: "Score", value: BL.score(ctx.droids), size: 14)
                    BlocksStat(label: "Lines", value: "\(well.lines)", size: 14)
                    Spacer(minLength: 0)
                    BlocksNext(ctx: ctx, well: well, labels: labels, mini: true)
                }
                .frame(height: top)
                BlocksWell(ctx: ctx, well: well, labels: labels, cell: f.cell, transposed: false)
                BlocksFooter(ctx: ctx, well: well).frame(height: bottom)
            }
            .padding(pad)
            .frame(width: W)
        case .compact:
            let pad = DS.space(2), sideW: CGFloat = 64
            let f = BL.fit(for: ctx.droids, width: W - pad * 2 - sideW - DS.space(2), height: H - pad * 2,
                           cols: 5...10, maxCell: 32)
            let well = BL.build(ctx.droids, cols: f.cols, rows: f.rows)
            HStack(alignment: .top, spacing: DS.space(2)) {
                BlocksWell(ctx: ctx, well: well, labels: labels, cell: f.cell, transposed: false)
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    BlocksStat(label: "Lines", value: "\(well.lines)", size: 14)
                    BlocksNext(ctx: ctx, well: well, labels: labels, mini: true)
                    Spacer(minLength: 0)
                    BlocksFooter(ctx: ctx, well: well, stacked: true)
                }
                .frame(width: sideW, alignment: .leading)
            }
            .padding(pad)
        case .regular, .large:
            let large = ctx.sizeClass == .large
            let pad = DS.space(4), sideW: CGFloat = large ? 260 : 120
            let f = BL.fit(for: ctx.droids, width: W - pad * 2 - sideW - DS.space(4), height: H - pad * 2,
                           cols: 6...12, maxCell: large ? 44 : 40)
            let well = BL.build(ctx.droids, cols: f.cols, rows: f.rows)
            HStack(alignment: .top, spacing: DS.space(4)) {
                BlocksWell(ctx: ctx, well: well, labels: labels, cell: f.cell, transposed: false)
                BlocksPanel(ctx: ctx, well: well, labels: labels, large: large)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(pad)
        }
    }
}

/// The falling-piece cycle shared by the well and the next-piece preview. Every 2.8s (the working
/// indicator's period) one exposed working piece drops in from under the danger zone and locks.
enum BlocksClock {
    static let period = DS.Motion.workingArcPeriod
    static let lockFlash = 0.25

    static func cycle(_ t: Date) -> Int { Int(t.timeIntervalSinceReferenceDate / period) }
    static func phase(_ t: Date) -> Double { t.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) }
    /// Seconds a piece takes to fall `rows` rows: quick, like soft drop, capped well inside the period.
    static func fallTime(_ rows: Int) -> Double { min(1.5, 0.06 * Double(rows) + 0.2) }

    /// Index into `well.surface` of the piece falling during `cycle`.
    static func current(_ well: BlocksLayout.Well, cycle: Int) -> Int? {
        well.surface.isEmpty ? nil : well.surface[cycle % well.surface.count]
    }
}

/// How a piece is painted.
struct BlocksPaint {
    var fill: Color
    var stroke: Color
    var strokeWidth: CGFloat = DS.hairline
    var seam: Color
    var text: Color
    var dashed = false
    var mark: Color?
    var markSquare = false

    static func of(_ d: ModeDroid, hover: Bool, in palette: DS.Palette) -> BlocksPaint {
        let seam = palette.line.opacity(0.6), text = palette.text2
        switch d.status {
        case .waiting:
            return BlocksPaint(fill: palette.accent, stroke: .clear, seam: palette.onAccent.opacity(0.35),
                               text: palette.onAccent)
        case .error:
            return BlocksPaint(fill: hover ? palette.hover : palette.surface, stroke: palette.status(.error),
                               seam: seam, text: text, mark: palette.status(.error), markSquare: true)
        default:
            return BlocksPaint(fill: hover ? palette.hover : palette.surface, stroke: hover ? palette.faint : palette.lineStrong,
                               seam: seam, text: text, mark: d.status == .working ? palette.status(.working) : nil)
        }
    }

    static func ghost(in palette: DS.Palette) -> BlocksPaint {
        BlocksPaint(fill: .clear, stroke: palette.lineStrong, seam: .clear, text: .clear, dashed: true)
    }
}

/// Draws pieces cell by cell into a Canvas: cells of one piece join up with a faint seam between
/// them, and only the piece's outer edges get a stroke.
enum BlocksPainter {
    static func draw(_ g: GraphicsContext, cells: [BlocksLayout.Cell], rect: (BlocksLayout.Cell) -> CGRect,
                     paint: BlocksPaint, label: String?, cell: CGFloat, transposed: Bool, palette: DS.Palette) {
        let set = Set(cells)
        func has(_ dx: Int, _ dy: Int, _ c: BlocksLayout.Cell) -> Bool { set.contains(.init(c.x + dx, c.y + dy)) }
        // Screen directions: in a transposed well, cell +y is screen right and +x is screen up.
        func neighbors(_ c: BlocksLayout.Cell) -> (l: Bool, r: Bool, t: Bool, b: Bool) {
            transposed ? (has(0, -1, c), has(0, 1, c), has(1, 0, c), has(-1, 0, c))
                       : (has(-1, 0, c), has(1, 0, c), has(0, 1, c), has(0, -1, c))
        }
        for c in cells {
            let r = rect(c), n = neighbors(c)
            let box = CGRect(x: r.minX + (n.l ? 0 : 1), y: r.minY + (n.t ? 0 : 1),
                             width: r.width - (n.l ? 0 : 1) - (n.r ? 0 : 1), height: r.height - (n.t ? 0 : 1) - (n.b ? 0 : 1))
            g.fill(Path(box), with: .color(paint.fill))
            var edges = Path()
            var seams = Path()
            let tl = CGPoint(x: box.minX, y: box.minY), tr = CGPoint(x: box.maxX, y: box.minY)
            let bl = CGPoint(x: box.minX, y: box.maxY), br = CGPoint(x: box.maxX, y: box.maxY)
            for (open, a, b) in [(n.l, tl, bl), (n.r, tr, br), (n.t, tl, tr), (n.b, bl, br)] {
                if open { seams.move(to: a); seams.addLine(to: b) } else { edges.move(to: a); edges.addLine(to: b) }
            }
            g.stroke(seams, with: .color(paint.seam), lineWidth: DS.Stroke.hairline)
            g.stroke(edges, with: .color(paint.stroke),
                     style: StrokeStyle(lineWidth: paint.strokeWidth, dash: paint.dashed ? [2, 2] : []))
        }
        // Label in the top-left cell on screen, status mark in the last cell (or its corner if it has one cell).
        let ordered = cells.map { (c: $0, r: rect($0)) }.sorted { ($0.r.minY, $0.r.minX) < ($1.r.minY, $1.r.minX) }
        guard let first = ordered.first else { return }
        if let label, cell >= 14 {
            let size = max(7, min(cell * 0.42, 13, (cell - 3) / (CGFloat(label.count) * 0.62)))
            g.draw(Text(label).font(palette.mono(size)).foregroundColor(paint.text),
                   at: CGPoint(x: first.r.midX, y: first.r.midY), anchor: .center)
        }
        if let mark = paint.mark, cell >= 10 {
            let s: CGFloat = 4
            let target = ordered.count > 1 ? ordered.last!.r : first.r
            let p = ordered.count > 1 ? CGPoint(x: target.midX - s / 2, y: target.midY - s / 2)
                                      : CGPoint(x: target.maxX - s - 3, y: target.minY + 3)
            let box = CGRect(origin: p, size: CGSize(width: s, height: s))
            g.fill(paint.markSquare ? Path(box) : Path(ellipseIn: box), with: .color(mark))
        }
    }
}

/// The well: sunken floor, settled stack, the current piece falling into place, danger zone on top,
/// and a flat flash across the rows a droid filled when it finishes.
/// `transposed` lays it on its side for the strip (floor on the left, danger zone on the right).
struct BlocksWell: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    let well: BlocksLayout.Well
    let labels: [String]
    let cell: CGFloat
    let transposed: Bool
    @State private var hovered: Int?
    @State private var flash: (rows: [Int], start: Date)?

    private static let flashTime = 0.45

    var body: some View {
        let size = transposed
            ? CGSize(width: CGFloat(well.rows) * cell, height: CGFloat(well.cols) * cell)
            : CGSize(width: CGFloat(well.cols) * cell, height: CGFloat(well.rows) * cell)
        let paused = ctx.reduceMotion || (well.surface.isEmpty && flash == nil)
        ZStack(alignment: .topLeading) {
            Rectangle().fill(palette.sunken)
            DSDotGrid(color: palette.faint, pitch: max(cell, 4))
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: paused)) { tl in
                Canvas { g, _ in draw(g, at: ctx.reduceMotion ? nil : tl.date) }
            }
            .allowsHitTesting(false)
            hitLayer
            if ctx.droids.isEmpty {
                Text(transposed ? "No droids" : "No droids\npress start")
                    .multilineTextAlignment(.center).dsLabel(palette.faint, size: 9, in: palette)
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xs))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(palette.line, lineWidth: DS.hairline))
        .onChange(of: ctx.droids) { old, new in clearLines(old: old, new: new) }
    }

    private func rect(_ c: BlocksLayout.Cell) -> CGRect {
        transposed
            ? CGRect(x: CGFloat(c.y) * cell, y: CGFloat(well.cols - 1 - c.x) * cell, width: cell, height: cell)
            : CGRect(x: CGFloat(c.x) * cell, y: CGFloat(well.rows - 1 - c.y) * cell, width: cell, height: cell)
    }

    private func draw(_ g: GraphicsContext, at date: Date?) {
        // The falling piece this cycle and how far above its resting place it is right now.
        var falling: Int?, lift = 0, locking = false
        if let date, let k = BlocksClock.current(well, cycle: BlocksClock.cycle(date)) {
            let dist = BL.fallDistance(well.stack[k], in: well)
            let phase = BlocksClock.phase(date), t = BlocksClock.fallTime(dist)
            if phase < t {
                falling = k
                lift = dist - min(dist, Int(phase / t * Double(dist + 1)))
            } else if phase < t + BlocksClock.lockFlash {
                falling = k
                locking = true
            }
        }
        if well.dangerRows > 0 {
            let edge = CGFloat(well.dangerRows) * cell + cell / 2
            var p = Path()
            if transposed {
                let x = CGFloat(well.rows) * cell - edge
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: CGFloat(well.cols) * cell))
            } else {
                p.move(to: CGPoint(x: 0, y: edge)); p.addLine(to: CGPoint(x: CGFloat(well.cols) * cell, y: edge))
            }
            g.stroke(p, with: .color(palette.lineStrong), style: StrokeStyle(lineWidth: DS.hairline, dash: [3, 3]))
        }
        for (k, piece) in well.stack.enumerated() {
            let d = ctx.droids[piece.droid]
            var paint = BlocksPaint.of(d, hover: hovered == piece.droid, in: palette)
            if k == falling {
                if lift > 0 {
                    BlocksPainter.draw(g, cells: piece.cells, rect: rect, paint: .ghost(in: palette), label: nil, cell: cell, transposed: transposed, palette: palette)
                    paint.stroke = palette.lineStrong
                    BlocksPainter.draw(g, cells: piece.shifted(dy: lift).cells, rect: rect, paint: paint,
                                       label: labels[piece.droid], cell: cell, transposed: transposed, palette: palette)
                    continue
                }
                if locking {
                    paint.fill = palette.hover
                    paint.stroke = palette.text
                    paint.strokeWidth = DS.Stroke.emphasis
                }
            }
            BlocksPainter.draw(g, cells: piece.cells, rect: rect, paint: paint, label: labels[piece.droid],
                               cell: cell, transposed: transposed, palette: palette)
        }
        for piece in well.danger {
            BlocksPainter.draw(g, cells: piece.cells, rect: rect, paint: .of(ctx.droids[piece.droid], hover: false, in: palette),
                               label: labels[piece.droid], cell: cell, transposed: transposed, palette: palette)
        }
        if let flash, let date {
            let e = date.timeIntervalSince(flash.start)
            if e >= 0 && e < Self.flashTime {
                let a = 0.55 * (1 - e / Self.flashTime)
                for row in flash.rows where row < well.rows {
                    let r = transposed
                        ? CGRect(x: CGFloat(row) * cell, y: 0, width: cell, height: CGFloat(well.cols) * cell)
                        : CGRect(x: 0, y: CGFloat(well.rows - 1 - row) * cell, width: CGFloat(well.cols) * cell, height: cell)
                    g.fill(Path(r), with: .color(palette.text.opacity(a)))
                }
            }
        }
    }

    /// Flash the rows of pieces whose droids just finished.
    private func clearLines(old: [ModeDroid], new: [ModeDroid]) {
        guard !ctx.reduceMotion else { return }
        let doneNow = Set(new.filter { $0.status == .done }.map(\.id))
        let before = BL.build(old, cols: well.cols, rows: well.rows)
        let rows = Set(before.stack.filter { doneNow.contains(old[$0.droid].id) }.flatMap { $0.cells.map(\.y) })
        guard !rows.isEmpty else { return }
        let start = Date()
        flash = (rows.sorted(), start)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flashTime + 0.05) {
            if flash?.start == start { flash = nil }
        }
    }

    /// Invisible cells over every piece for click, hover and tooltip.
    private var hitLayer: some View {
        ForEach(well.stack + well.danger, id: \.droid) { piece in
            let d = ctx.droids[piece.droid]
            ForEach(piece.cells, id: \.self) { c in
                let r = rect(c)
                Color.clear
                    .frame(width: r.width, height: r.height)
                    .contentShape(Rectangle())
                    .onTapGesture { ctx.open(d.id) }
                    .onHover { h in
                        hovered = h ? piece.droid : (hovered == piece.droid ? nil : hovered)
                        if h { ctx.focus(d.id) }
                    }
                    .help("\(d.title) · \(d.status.label)")
                    .offset(x: r.minX, y: r.minY)
            }
        }
    }
}

/// A piece on its own, for the next-piece preview.
struct BlocksPieceView: View {
    @Environment(\.modePalette) private var palette
    let droid: ModeDroid
    let kind: BlocksLayout.Kind
    let label: String
    let cell: CGFloat

    var body: some View {
        let cells = kind.rotations[0]
        let w = CGFloat((cells.map(\.x).max() ?? 0) + 1), h = CGFloat((cells.map(\.y).max() ?? 0) + 1)
        Canvas { g, _ in
            BlocksPainter.draw(g, cells: cells,
                               rect: { CGRect(x: CGFloat($0.x) * cell, y: (h - 1 - CGFloat($0.y)) * cell, width: cell, height: cell) },
                               paint: .of(droid, hover: false, in: palette), label: label, cell: cell, transposed: false, palette: palette)
        }
        .frame(width: w * cell, height: h * cell)
    }
}

struct BlocksStat: View {

    @Environment(\.modePalette) private var palette
    let label: String
    let value: String
    var size: CGFloat = 18

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).dsLabel(palette.faint, size: 9, in: palette)
            Text(value).font(palette.mono(size)).monospacedDigit().foregroundStyle(palette.text).lineLimit(1)
        }
    }
}

/// Next-piece preview: the first queued (idle) droid, otherwise the working piece due to fall next.
/// Hidden when there is neither.
struct BlocksNext: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    let well: BlocksLayout.Well
    let labels: [String]
    var mini = false

    var body: some View {
        if !well.next.isEmpty {
            preview(well.next[0], queued: well.next.count)
        } else if !well.surface.isEmpty {
            TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: BlocksClock.period)) { tl in
                let cycle = ctx.reduceMotion ? 0 : BlocksClock.cycle(tl.date) + 1
                let k = BlocksClock.current(well, cycle: cycle) ?? well.surface[0]
                preview(well.stack[k].droid, queued: 0)
            }
        }
    }

    private func preview(_ i: Int, queued: Int) -> some View {
        let d = ctx.droids[i]
        return VStack(alignment: .leading, spacing: mini ? 2 : DS.space(1)) {
            Text("Next").dsLabel(palette.faint, size: 9, in: palette)
            HStack(alignment: .center, spacing: DS.space(1)) {
                BlocksPieceView(droid: d, kind: BL.kinds(ctx.droids)[i], label: labels[i], cell: mini ? 9 : 18)
                if queued > 1 {
                    Text("+\(queued - 1)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.text2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { ctx.open(d.id) }
            .help("\(d.title) · \(queued > 0 ? "queued" : d.status.label)")
            if !mini {
                Text(d.title).font(palette.mono(10)).foregroundStyle(palette.text2).lineLimit(1).truncationMode(.tail)
            }
        }
    }
}

/// Needs-you count and droids that didn't fit, for the small layouts.
struct BlocksFooter: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    let well: BlocksLayout.Well
    var stacked = false

    var body: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: DS.space(2)))
        layout {
            if waiting > 0 {
                if stacked {
                    Text("Need you").dsLabel(palette.accent, size: 8, in: palette)
                    Text("\(waiting)").font(palette.mono(14)).monospacedDigit().foregroundStyle(palette.accent)
                } else {
                    Text("\(waiting) need you").dsLabel(palette.accent, size: 9, in: palette)
                }
            }
            if !stacked { Spacer(minLength: 0) }
            if well.overflow > 0 {
                Text("+\(well.overflow) off well").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.text2)
            }
        }
        .lineLimit(1)
    }
}

struct BlocksStripStats: View {

    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    let well: BlocksLayout.Well

    var body: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        HStack(spacing: DS.space(3)) {
            BlocksStat(label: "Lines", value: "\(well.lines)", size: 14)
            BlocksStat(label: "Score", value: BL.score(ctx.droids), size: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(waiting > 0 ? "\(waiting) need you" : "Clear").dsLabel(waiting > 0 ? palette.accent : palette.faint, size: 9, in: palette)
                if well.overflow > 0 {
                    Text("+\(well.overflow) off").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.text2)
                }
            }
        }
        .lineLimit(1)
    }
}

/// Side panel for regular and large: score, lines, level, next piece, and who needs you.
struct BlocksPanel: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    let well: BlocksLayout.Well
    let labels: [String]
    let large: Bool

    var body: some View {
        let waiting = ctx.droids.indices.filter { ctx.droids[$0].status == .waiting }
        let errors = ctx.droids.indices.filter { ctx.droids[$0].status == .error }
        VStack(alignment: .leading, spacing: DS.space(3)) {
            if large {
                HStack(alignment: .top, spacing: DS.space(5)) {
                    BlocksStat(label: "Score", value: BL.score(ctx.droids))
                    BlocksStat(label: "Lines", value: "\(well.lines)")
                    BlocksStat(label: "Level", value: "\(1 + well.lines / 10)")
                }
            } else {
                BlocksStat(label: "Score", value: BL.score(ctx.droids))
                BlocksStat(label: "Lines", value: "\(well.lines)")
            }
            if !well.next.isEmpty || !well.surface.isEmpty {
                rule
                BlocksNext(ctx: ctx, well: well, labels: labels)
            }
            rule
            list("Needs you", waiting, color: palette.accent, limit: large ? 10 : 5)
            if !errors.isEmpty { list("Error", errors, color: palette.status(.error), limit: large ? 6 : 2) }
            Spacer(minLength: 0)
            if well.overflow > 0 {
                Text("+\(well.overflow) off well").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.text2)
            }
        }
    }

    private var rule: some View { Rectangle().fill(palette.line).frame(height: DS.hairline) }

    private func list(_ title: String, _ idx: [Int], color: Color, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: DS.space(1)) {
            HStack {
                Text(title).dsLabel(idx.isEmpty ? palette.faint : color, size: 9, in: palette)
                Spacer(minLength: 0)
                Text("\(idx.count)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
            }
            ForEach(idx.prefix(limit), id: \.self) { i in
                let d = ctx.droids[i]
                HStack(spacing: DS.space(1)) {
                    Text(labels[i]).font(palette.mono(9)).foregroundStyle(color).frame(width: 24, alignment: .leading)
                    Text(d.title).font(palette.mono(10)).foregroundStyle(palette.text).lineLimit(1).truncationMode(.tail)
                }
                .contentShape(Rectangle())
                .onTapGesture { ctx.open(d.id) }
                .help("\(d.title) · \(d.status.label)")
            }
            if idx.count > limit {
                Text("+\(idx.count - limit) more").font(palette.mono(9)).foregroundStyle(palette.faint)
            }
        }
    }
}

#Preview("Blocks · strip") { BlocksView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Blocks · column") { BlocksView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Blocks · compact") { BlocksView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Blocks · regular") { BlocksView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Blocks · large") { BlocksView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Blocks · 60") { BlocksView(ctx: .demo(.regular, droids: ModeDroid.demo(count: 60))).frame(width: 420, height: 520) }
