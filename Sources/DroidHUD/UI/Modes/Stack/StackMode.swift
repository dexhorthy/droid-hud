import DroidHUDCore
import SwiftUI

enum StackMode {
    static let descriptor = ModeDescriptor(
        id: "stack", name: "Stack", blurb: "Falling blocks: each droid is a piece, the pile is your load.",
        symbol: "square.stack.3d.down.right", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(StackView(ctx: $0)) })
}

struct StackView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?
    /// Droids seen so far, so only pieces that arrive later fall in; the first board appears settled.
    @State private var known: Set<String>?
    @State private var spawns: [String: Date] = [:]
    @State private var animating = false

    private var horizontal: Bool { ctx.sizeClass == .strip }
    private var byId: [String: ModeDroid] { Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    stripLegend.frame(width: 180, alignment: .leading)
                    well(baseCols: 4)
                }
                .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(1))
            case .column:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    well(baseCols: 8)
                    counts
                }
                .padding(DS.space(3))
            case .compact:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    well(baseCols: 8)
                }
                .padding(DS.space(3))
            case .regular, .large:
                HStack(alignment: .top, spacing: DS.space(4)) {
                    well(baseCols: 10)
                        .frame(maxWidth: ctx.sizeClass == .large ? 360 : 230)
                    sidePanel
                }
                .padding(DS.space(4))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pal.bg)
        .onAppear { known = Set(ctx.droids.map(\.id)) }
        .onChange(of: ctx.droids.map(\.id)) { _, ids in
            guard let seen = known else { known = Set(ids); return }
            let fresh = ids.filter { !seen.contains($0) }
            known = seen.union(ids)
            guard !fresh.isEmpty, !ctx.reduceMotion else { return }
            let now = Date()
            for id in fresh { spawns[id] = now }
            animating = true
            Task {
                try? await Task.sleep(for: .seconds(1))
                animating = false
                spawns = spawns.filter { now.timeIntervalSince($0.value) < 1 }
            }
        }
    }

    // MARK: Chrome

    private var header: some View {
        HStack(spacing: DS.space(2)) {
            Text("Stack").dsLabel(pal.text2, in: pal)
            Spacer(minLength: 0)
            if let d = hovered.flatMap({ byId[$0] }) {
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            } else {
                Text("\(ctx.droids.count) pcs").dsLabel(pal.faint, size: 9, in: pal).monospacedDigit()
            }
        }
    }

    private var stripLegend: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let d = hovered.flatMap({ byId[$0] }) {
                Text(d.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text).lineLimit(1)
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            } else {
                Text("Stack").dsLabel(pal.text2, in: pal)
                countsLine
            }
        }
    }

    private var counts: some View { countsLine }

    private var countsLine: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let working = ctx.droids.filter { $0.status == .working }.count
        return HStack(spacing: DS.space(2)) {
            Text("\(ctx.droids.count) pcs").dsLabel(pal.faint, size: 9, in: pal)
            Text("\(working) run").dsLabel(pal.faint, size: 9, in: pal)
            if waiting > 0 { Text("\(waiting) need you").dsLabel(pal.accent, size: 9, in: pal) }
        }
        .monospacedDigit()
        .lineLimit(1)
    }

    private var sidePanel: some View {
        let sorted = ctx.droids.sorted { ($0.status.urgency, $0.id) < ($1.status.urgency, $1.id) }
        let limit = ctx.sizeClass == .large ? 14 : 9
        return VStack(alignment: .leading, spacing: DS.space(3)) {
            VStack(alignment: .leading, spacing: DS.space(1)) {
                Text("Stack").dsLabel(pal.text2, in: pal)
                countsLine
            }
            VStack(alignment: .leading, spacing: DS.space(1)) {
                Text("Next up").dsLabel(pal.faint, size: 9, in: pal)
                if sorted.isEmpty {
                    Text("Well is empty").font(pal.sans(12)).foregroundStyle(pal.text2)
                }
                ForEach(sorted.prefix(limit)) { d in
                    Button { ctx.open(d.id) } label: {
                        HStack(spacing: DS.space(2)) {
                            PieceGlyph(kind: StackLayout.kind(for: d.id), color: ink(d.status))
                                .frame(width: 18, height: 12)
                            Text(d.title).font(pal.sans(12, weight: hovered == d.id ? .medium : .regular))
                                .foregroundStyle(hovered == d.id ? pal.text : pal.text2)
                                .lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: DS.space(1))
                            Text(StackLayout.age(d.startedAt, now: ctx.now)).dsLabel(pal.faint, size: 9, in: pal)
                                .monospacedDigit()
                        }
                        .frame(height: 22)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovered = $0 ? d.id : (hovered == d.id ? nil : hovered) }
                    .help("\(d.title) · \(d.status.label)")
                }
                if sorted.count > limit {
                    Text("+\(sorted.count - limit) more").dsLabel(pal.faint, size: 9, in: pal)
                }
            }
            Spacer(minLength: 0)
            legend
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach([ModeStatus.waiting, .working, .error, .idle, .done], id: \.self) { s in
                HStack(spacing: DS.space(2)) {
                    Rectangle().strokeBorder(ink(s), lineWidth: 1).frame(width: 7, height: 7)
                    Text(s.label).dsLabel(pal.faint, size: 9, in: pal)
                }
            }
        }
    }

    // MARK: Well

    private func well(baseCols: Int) -> some View {
        GeometryReader { geo in
            let ids = StackLayout.order(ctx.droids.map { ($0.id, $0.startedAt) })
            let inset: CGFloat = 1
            let across = (horizontal ? geo.size.height : geo.size.width) - inset * 2
            let along = (horizontal ? geo.size.width : geo.size.height) - inset * 2
            let board = StackLayout.fit(ids, across: max(across, 16), along: max(along, 16),
                                        baseCols: baseCols, minCell: horizontal ? 3 : 4)
            let gsize = StackGeometry(board: board, origin: .zero, horizontal: horizontal).size
            let origin = CGPoint(x: horizontal ? inset : (geo.size.width - gsize.width) / 2,
                                 y: horizontal ? (geo.size.height - gsize.height) / 2 : geo.size.height - gsize.height - inset)
            let g = StackGeometry(board: board, origin: origin, horizontal: horizontal)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating || ctx.reduceMotion)) { tl in
                Canvas { gc, _ in draw(gc, g, now: tl.date) }
            }
            .overlay(alignment: horizontal ? .trailing : .top) {
                if ctx.droids.isEmpty {
                    Text("Empty well").dsLabel(pal.faint, size: 9, in: pal)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if board.overflow {
                    Text("Top out").dsLabel(pal.accent, size: 9, in: pal).padding(DS.space(1))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = g.pieceIndex(at: p).map { board.pieces[$0].id }
                case .ended: hovered = nil
                }
            }
            .onTapGesture(coordinateSpace: .local) { p in
                if let i = g.pieceIndex(at: p) { ctx.open(board.pieces[i].id) }
            }
            .help(hovered.flatMap { byId[$0] }.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    private func draw(_ gc: GraphicsContext, _ g: StackGeometry, now: Date) {
        let f = g.frame
        // Well: sunken floor, walls and floor as 1pt hairlines, open at the spawn end.
        gc.fill(Path(f), with: .color(pal.sunken))
        var walls = Path()
        if horizontal {
            walls.move(to: CGPoint(x: f.maxX, y: f.minY)); walls.addLine(to: CGPoint(x: f.minX, y: f.minY))
            walls.addLine(to: CGPoint(x: f.minX, y: f.maxY)); walls.addLine(to: CGPoint(x: f.maxX, y: f.maxY))
        } else {
            walls.move(to: CGPoint(x: f.minX, y: f.minY)); walls.addLine(to: CGPoint(x: f.minX, y: f.maxY))
            walls.addLine(to: CGPoint(x: f.maxX, y: f.maxY)); walls.addLine(to: CGPoint(x: f.maxX, y: f.minY))
        }
        gc.stroke(walls, with: .color(pal.line), lineWidth: 1)
        // Column guides every cell, faint.
        if g.board.cell >= 8 {
            var guides = Path()
            for c in 1..<g.board.cols {
                let r = g.rect(StackCell(c, 0))
                if horizontal { guides.move(to: CGPoint(x: f.minX, y: r.minY)); guides.addLine(to: CGPoint(x: f.maxX, y: r.minY)) }
                else { guides.move(to: CGPoint(x: r.minX, y: f.minY)); guides.addLine(to: CGPoint(x: r.minX, y: f.maxY)) }
            }
            gc.stroke(guides, with: .color(pal.line.opacity(0.4)), lineWidth: 0.5)
        }
        let byId = self.byId
        var clipped = gc
        clipped.clip(to: Path(f))
        for p in g.board.pieces {
            guard let d = byId[p.id] else { continue }
            var lift: Double = 0
            if let t = spawns[p.id], !ctx.reduceMotion {
                lift = StackLayout.dropLift(elapsed: now.timeIntervalSince(t), distance: Double(g.board.rows - p.bottom))
            }
            let ink = ink(d.status)
            let fresh = StackLayout.freshness(lastActivity: d.lastActivity, now: ctx.now)
            let isHover = hovered == p.id
            let s = g.board.cell
            let gap: CGFloat = s >= 8 ? 1 : 0.5
            let own = Set(p.cells)
            var body = Path()
            var edges = Path()
            for c in p.cells {
                let r = g.rect(c, lift: lift)
                // Board "up" is screen up, or screen right on a strip.
                let up = !own.contains(StackCell(c.col, c.row + 1)), down = !own.contains(StackCell(c.col, c.row - 1))
                let left = !own.contains(StackCell(c.col - 1, c.row)), right = !own.contains(StackCell(c.col + 1, c.row))
                let (minX, maxX, minY, maxY) = horizontal
                    ? (down, up, left, right)
                    : (left, right, up, down)
                let ir = CGRect(x: r.minX + (minX ? gap : 0), y: r.minY + (minY ? gap : 0),
                                width: r.width - (minX ? gap : 0) - (maxX ? gap : 0),
                                height: r.height - (minY ? gap : 0) - (maxY ? gap : 0))
                body.addRect(ir)
                if minX { edges.move(to: CGPoint(x: ir.minX, y: ir.minY)); edges.addLine(to: CGPoint(x: ir.minX, y: ir.maxY)) }
                if maxX { edges.move(to: CGPoint(x: ir.maxX, y: ir.minY)); edges.addLine(to: CGPoint(x: ir.maxX, y: ir.maxY)) }
                if minY { edges.move(to: CGPoint(x: ir.minX, y: ir.minY)); edges.addLine(to: CGPoint(x: ir.maxX, y: ir.minY)) }
                if maxY { edges.move(to: CGPoint(x: ir.minX, y: ir.maxY)); edges.addLine(to: CGPoint(x: ir.maxX, y: ir.maxY)) }
            }
            clipped.fill(body, with: .color(d.status == .waiting ? pal.accent.opacity(0.14) : pal.text.opacity(isHover ? 0.1 : 0.04)))
            clipped.stroke(edges, with: .color(ink.opacity(d.status == .working ? fresh : 1)),
                           style: StrokeStyle(lineWidth: isHover ? 1.5 : 1, lineCap: .square))
            // Status mark in the piece's first cell when cells are big enough to read.
            if s >= 10, let c0 = p.cells.first {
                let r = g.rect(c0, lift: lift)
                let dot = CGRect(x: r.midX - 2, y: r.midY - 2, width: 4, height: 4)
                switch d.status {
                case .done:
                    var check = Path()
                    check.move(to: CGPoint(x: r.midX - 2.5, y: r.midY))
                    check.addLine(to: CGPoint(x: r.midX - 0.5, y: r.midY + 2))
                    check.addLine(to: CGPoint(x: r.midX + 2.5, y: r.midY - 2))
                    clipped.stroke(check, with: .color(ink), lineWidth: 1)
                case .idle: clipped.stroke(Path(ellipseIn: dot), with: .color(ink), lineWidth: 1)
                case .error: clipped.fill(Path(dot), with: .color(ink))
                default: clipped.fill(Path(ellipseIn: dot), with: .color(ink))
                }
            }
        }
    }

    func ink(_ s: ModeStatus) -> Color {
        switch s {
        case .working: return pal.text2
        case .idle, .done: return pal.faint
        default: return pal.status(s)
        }
    }
}

/// A tiny outline of a piece's spawn shape, for lists and legends.
private struct PieceGlyph: View {
    let kind: StackPieceKind
    let color: Color
    var body: some View {
        Canvas { gc, size in
            let cells = kind.rotations[0]
            let w = (cells.map(\.col).max() ?? 0) + 1, h = (cells.map(\.row).max() ?? 0) + 1
            let s = min(size.width / CGFloat(max(w, 4)), size.height / CGFloat(max(h, 2)))
            var path = Path()
            for c in cells {
                path.addRect(CGRect(x: CGFloat(c.col) * s, y: size.height - CGFloat(c.row + 1) * s, width: s, height: s)
                    .insetBy(dx: 0.5, dy: 0.5))
            }
            gc.stroke(path, with: .color(color), lineWidth: 1)
        }
    }
}

#Preview("Stack · strip") { StackView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Stack · column") { StackView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Stack · compact") { StackView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Stack · regular") { StackView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Stack · large") { StackView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
