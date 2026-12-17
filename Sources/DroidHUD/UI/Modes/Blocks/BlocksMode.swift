import DroidHUDCore
import SwiftUI

enum BlocksMode {
    static let descriptor = ModeDescriptor(
        id: "blocks", name: "Blocks",
        blurb: "Falling-blocks well: droids stack as blocks sized by tokens, needs-you blocks pile up in the danger zone.",
        symbol: "square.grid.3x3.fill", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(BlocksView(ctx: $0)) })
}

private typealias BL = BlocksLayout

struct BlocksView: View {
    let ctx: ModeContext

    var body: some View {
        ZStack(alignment: .topLeading) {
            DS.bg
            content
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder private var content: some View {
        let W = ctx.size.width, H = ctx.size.height
        switch ctx.sizeClass {
        case .strip:
            let pad: CGFloat = DS.space(1), statsW: CGFloat = 170
            let f = BL.fit(width: H - pad * 2, height: W - statsW - DS.space(6), cols: 3, minRows: 20)
            let well = BL.build(ctx.droids, cols: f.cols, rows: f.rows)
            HStack(spacing: DS.space(3)) {
                BlocksStripStats(ctx: ctx, well: well).frame(width: statsW - DS.space(3), alignment: .leading)
                BlocksWell(ctx: ctx, well: well, cell: f.cell, transposed: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.space(3)).padding(.vertical, pad)
        case .column:
            let pad = DS.space(3), top: CGFloat = 40, bottom: CGFloat = 22
            let f = BL.fit(for: ctx.droids, width: W - pad * 2, height: H - pad * 2 - top - bottom - DS.space(4), cols: 5...10, maxCell: 36)
            let well = BL.build(ctx.droids, cols: f.cols, rows: f.rows)
            VStack(spacing: DS.space(2)) {
                HStack(alignment: .top, spacing: DS.space(3)) {
                    BlocksStat(label: "Score", value: BL.score(ctx.droids), size: 14)
                    BlocksStat(label: "Lines", value: "\(well.lines)", size: 14)
                    Spacer(minLength: 0)
                    BlocksNext(ctx: ctx, well: well, mini: true)
                }
                .frame(height: top)
                BlocksWell(ctx: ctx, well: well, cell: f.cell, transposed: false)
                BlocksFooter(ctx: ctx, well: well).frame(height: bottom)
            }
            .padding(pad)
            .frame(width: W)
        case .compact:
            let pad = DS.space(2), sideW: CGFloat = 64
            let f = BL.fit(for: ctx.droids, width: W - pad * 2 - sideW - DS.space(2), height: H - pad * 2, cols: 5...10, maxCell: 32)
            let well = BL.build(ctx.droids, cols: f.cols, rows: f.rows)
            HStack(alignment: .top, spacing: DS.space(2)) {
                BlocksWell(ctx: ctx, well: well, cell: f.cell, transposed: false)
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    BlocksStat(label: "Lines", value: "\(well.lines)", size: 14)
                    BlocksNext(ctx: ctx, well: well, mini: true)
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
                BlocksWell(ctx: ctx, well: well, cell: f.cell, transposed: false)
                BlocksPanel(ctx: ctx, well: well, large: large)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(pad)
        }
    }
}

/// The well: sunken floor, settled stack, falling piece over its landing ghost, danger zone on top.
/// `transposed` lays it on its side for the strip (floor on the left, danger zone on the right).
struct BlocksWell: View {
    let ctx: ModeContext
    let well: BlocksLayout.Well
    let cell: CGFloat
    let transposed: Bool
    @State private var hovered: Int?

    var body: some View {
        let size = transposed
            ? CGSize(width: CGFloat(well.rows) * cell, height: CGFloat(well.cols) * cell)
            : CGSize(width: CGFloat(well.cols) * cell, height: CGFloat(well.rows) * cell)
        ZStack(alignment: .topLeading) {
            Rectangle().fill(DS.sunken)
            DSDotGrid(color: DS.textFaint, pitch: max(cell, 4))
            if well.dangerRows > 0 { dangerEdge(size) }
            if let g = well.ghost, let f = well.falling, g.y < f.y {
                let r = rect(g)
                RoundedRectangle(cornerRadius: DS.Radius.xs)
                    .strokeBorder(DS.lineStrong, style: StrokeStyle(lineWidth: DS.hairline, dash: [2, 2]))
                    .frame(width: r.width - 2, height: r.height - 2)
                    .offset(x: r.minX + 1, y: r.minY + 1)
            }
            ForEach(well.stack, id: \.droid) { piece($0, falling: false) }
            ForEach(well.danger, id: \.droid) { piece($0, falling: false) }
            if let f = well.falling {
                piece(f, falling: true)
                    .animation(ctx.reduceMotion ? nil : DS.Motion.slow, value: f.y)
            }
            if ctx.droids.isEmpty {
                Text(transposed ? "No droids" : "No droids\npress start")
                    .multilineTextAlignment(.center).dsLabel(DS.textFaint, size: 9)
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xs))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(DS.line, lineWidth: DS.hairline))
    }

    /// Screen rect of a piece; well rows count up from the floor.
    private func rect(_ p: BlocksLayout.Piece) -> CGRect {
        if transposed {
            return CGRect(x: CGFloat(p.y) * cell, y: CGFloat(well.cols - p.x - p.w) * cell,
                          width: CGFloat(p.h) * cell, height: CGFloat(p.w) * cell)
        }
        return CGRect(x: CGFloat(p.x) * cell, y: CGFloat(well.rows - p.y - p.h) * cell,
                      width: CGFloat(p.w) * cell, height: CGFloat(p.h) * cell)
    }

    private func dangerEdge(_ size: CGSize) -> some View {
        let edge = CGFloat(well.dangerRows) * cell
        return Path { p in
            if transposed {
                let x = size.width - edge
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
            } else {
                p.move(to: CGPoint(x: 0, y: edge)); p.addLine(to: CGPoint(x: size.width, y: edge))
            }
        }
        .stroke(DS.lineStrong, style: StrokeStyle(lineWidth: DS.hairline, dash: [3, 3]))
        .allowsHitTesting(false)
    }

    private func piece(_ p: BlocksLayout.Piece, falling: Bool) -> some View {
        let d = ctx.droids[p.droid]
        let r = rect(p)
        return BlocksBlock(droid: d, cellsAcross: transposed ? p.h : p.w, cellsDown: transposed ? p.w : p.h,
                           cell: cell, falling: falling, hover: hovered == p.droid)
            .frame(width: r.width, height: r.height)
            .contentShape(Rectangle())
            .onTapGesture { ctx.open(d.id) }
            .onHover { h in
                hovered = h ? p.droid : (hovered == p.droid ? nil : hovered)
                if h { ctx.focus(d.id) }
            }
            .help("\(d.title) · \(d.status.label)")
            .offset(x: r.minX, y: r.minY)
    }
}

/// One droid's block: flat cells with seams, orange when it needs you.
struct BlocksBlock: View {
    let droid: ModeDroid
    let cellsAcross: Int
    let cellsDown: Int
    let cell: CGFloat
    var falling = false
    var hover = false

    var body: some View {
        let waiting = droid.status == .waiting
        let error = droid.status == .error
        let stroke: Color = error ? DS.status(.error) : (falling || hover ? DS.lineStrong : DS.line)
        ZStack(alignment: .topTrailing) {
            Rectangle().fill(waiting ? DS.accent : (hover || falling ? DS.surface2 : DS.surface))
            Path { path in
                for i in 1..<max(cellsAcross, 1) {
                    let x = CGFloat(i) * cell - 1
                    path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: CGFloat(cellsDown) * cell))
                }
                for j in 1..<max(cellsDown, 1) {
                    let y = CGFloat(j) * cell - 1
                    path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: CGFloat(cellsAcross) * cell, y: y))
                }
            }
            .stroke(waiting ? DS.Palette.dark.onAccent.opacity(0.35) : DS.line, lineWidth: DS.hairline)
            if cell >= 20 {
                Text(BlocksLayout.initials(droid.title))
                    .font(DS.mono(max(8, min(cell * 0.4, 13))))
                    .foregroundStyle(waiting ? DS.Palette.dark.onAccent : DS.textDim)
                    .frame(width: cell - 2, height: cell - 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if cell >= 12, droid.status == .working || error {
                Group {
                    if error { Rectangle().fill(DS.status(.error)) } else { Circle().fill(DS.status(.working)) }
                }
                .frame(width: 4, height: 4)
                .padding(3)
            }
        }
        .frame(width: max(1, CGFloat(cellsAcross) * cell - 2), height: max(1, CGFloat(cellsDown) * cell - 2))
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xs))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs)
            .strokeBorder(waiting ? Color.clear : stroke, lineWidth: falling ? DS.Stroke.emphasis : DS.hairline))
        .frame(width: CGFloat(cellsAcross) * cell, height: CGFloat(cellsDown) * cell)
    }
}

struct BlocksStat: View {
    let label: String
    let value: String
    var size: CGFloat = 18

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).dsLabel(DS.textFaint, size: 9)
            Text(value).font(DS.mono(size)).monospacedDigit().foregroundStyle(DS.text).lineLimit(1)
        }
    }
}

/// Next-piece preview: the first idle droid's block, plus how many more are queued.
struct BlocksNext: View {
    let ctx: ModeContext
    let well: BlocksLayout.Well
    var mini = false

    var body: some View {
        let cell: CGFloat = mini ? 8 : 22
        VStack(alignment: .leading, spacing: mini ? 2 : DS.space(1)) {
            Text("Next").dsLabel(DS.textFaint, size: 9)
            if let i = well.next.first {
                let d = ctx.droids[i]
                let s = BlocksLayout.shape(d)
                HStack(spacing: DS.space(1)) {
                    BlocksBlock(droid: d, cellsAcross: s.w, cellsDown: s.h, cell: cell)
                    if well.next.count > 1 {
                        Text("+\(well.next.count - 1)").font(DS.mono(9)).monospacedDigit().foregroundStyle(DS.textDim)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { ctx.open(d.id) }
                .help("\(d.title) · queued")
                if !mini {
                    Text(d.title).font(DS.mono(10)).foregroundStyle(DS.textDim).lineLimit(1).truncationMode(.tail)
                }
            } else {
                Text("—").font(DS.mono(mini ? 10 : 14)).foregroundStyle(DS.textFaint)
            }
        }
    }
}

/// Needs-you count and droids that didn't fit, for the small layouts.
struct BlocksFooter: View {
    let ctx: ModeContext
    let well: BlocksLayout.Well
    var stacked = false

    var body: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: DS.space(2)))
        layout {
            if waiting > 0 {
                if stacked {
                    Text("Need you").dsLabel(DS.accent, size: 8)
                    Text("\(waiting)").font(DS.mono(14)).monospacedDigit().foregroundStyle(DS.accent)
                } else {
                    Text("\(waiting) need you").dsLabel(DS.accent, size: 9)
                }
            }
            if !stacked { Spacer(minLength: 0) }
            if well.overflow > 0 {
                Text("+\(well.overflow) off well").font(DS.mono(9)).monospacedDigit().foregroundStyle(DS.textDim)
            }
        }
        .lineLimit(1)
    }
}

struct BlocksStripStats: View {
    let ctx: ModeContext
    let well: BlocksLayout.Well

    var body: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        HStack(spacing: DS.space(3)) {
            BlocksStat(label: "Lines", value: "\(well.lines)", size: 14)
            BlocksStat(label: "Score", value: BL.score(ctx.droids), size: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(waiting > 0 ? "\(waiting) need you" : "Clear").dsLabel(waiting > 0 ? DS.accent : DS.textFaint, size: 9)
                if well.overflow > 0 {
                    Text("+\(well.overflow) off").font(DS.mono(9)).monospacedDigit().foregroundStyle(DS.textDim)
                }
            }
        }
        .lineLimit(1)
    }
}

/// Side panel for regular and large: score, lines, level, next piece, and who needs you.
struct BlocksPanel: View {
    let ctx: ModeContext
    let well: BlocksLayout.Well
    let large: Bool

    var body: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }
        let errors = ctx.droids.filter { $0.status == .error }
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
            rule
            BlocksNext(ctx: ctx, well: well)
            rule
            list("Needs you", waiting, color: DS.accent, limit: large ? 10 : 5)
            if !errors.isEmpty { list("Error", errors, color: DS.status(.error), limit: large ? 6 : 2) }
            Spacer(minLength: 0)
            if well.overflow > 0 {
                Text("+\(well.overflow) off well").font(DS.mono(9)).monospacedDigit().foregroundStyle(DS.textDim)
            }
        }
    }

    private var rule: some View { Rectangle().fill(DS.line).frame(height: DS.hairline) }

    private func list(_ title: String, _ ds: [ModeDroid], color: Color, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: DS.space(1)) {
            HStack {
                Text(title).dsLabel(ds.isEmpty ? DS.textFaint : color, size: 9)
                Spacer(minLength: 0)
                Text("\(ds.count)").font(DS.mono(9)).monospacedDigit().foregroundStyle(DS.textFaint)
            }
            ForEach(ds.prefix(limit)) { d in
                HStack(spacing: DS.space(1)) {
                    Rectangle().fill(color).frame(width: 6, height: 6)
                    Text(d.title).font(DS.mono(10)).foregroundStyle(DS.text).lineLimit(1).truncationMode(.tail)
                }
                .contentShape(Rectangle())
                .onTapGesture { ctx.open(d.id) }
                .help("\(d.title) · \(d.status.label)")
            }
            if ds.count > limit {
                Text("+\(ds.count - limit) more").font(DS.mono(9)).foregroundStyle(DS.textFaint)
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
