import DroidHUDCore
import SwiftUI

enum DotMatrixMode {
    static let descriptor = ModeDescriptor(
        id: "dot-matrix", name: "Dot Matrix", blurb: "An LED board: paging headlines and one dot meter per droid.",
        symbol: "circle.grid.3x3.fill", category: .ambient, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(DotMatrixView(ctx: $0)) })
}

struct DotMatrixView: View {
    private var palette: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var appeared = Date()
    @State private var hovered: Int?

    private var ordered: [ModeDroid] {
        let statuses = ctx.droids.map { DotMatrixStatus($0.status) }
        return DotMatrixLayout.order(statuses: statuses, startedAt: ctx.droids.map(\.startedAt)).map { ctx.droids[$0] }
    }

    var body: some View {
        GeometryReader { geo in
            let list = ordered
            let board = DotMatrixLayout.board(size: geo.size, strip: ctx.sizeClass == .strip, count: list.count)
            Group {
                if ctx.reduceMotion {
                    canvas(board, list, now: ctx.now, animated: false)
                } else {
                    TimelineView(.animation(minimumInterval: 0.1)) { tl in
                        canvas(board, list, now: ctx.now.addingTimeInterval(max(0, tl.date.timeIntervalSince(appeared))),
                               animated: true)
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = board.meterIndex(at: p)
                case .ended: hovered = nil
                }
            }
            .onTapGesture(coordinateSpace: .local) { p in
                if let i = board.meterIndex(at: p), i < list.count { ctx.open(list[i].id) }
            }
            .help(hovered.flatMap { $0 < list.count ? list[$0] : nil }.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    // MARK: Messages

    private func counts(_ list: [ModeDroid]) -> [DotMatrixStatus: Int] {
        Dictionary(grouping: list, by: { DotMatrixStatus($0.status) }).mapValues(\.count)
    }

    /// Pages for a line: the headline, the tallies, then each droid that needs you by name.
    private func pages(_ list: [ModeDroid], maxColumns: Int, includeHeadline: Bool) -> [[DotMatrixRun]] {
        let c = counts(list)
        var out: [[DotMatrixRun]] = []
        if includeHeadline { out.append(DotMatrixText.fit(DotMatrixLayout.headline(counts: c, total: list.count), maxColumns: maxColumns)) }
        out += DotMatrixLayout.pack(DotMatrixLayout.tallySegments(counts: c), maxColumns: maxColumns)
        for d in list where d.status == .waiting || d.status == .error {
            let tone: DotMatrixTone = d.status == .waiting ? .accent : .status(.error)
            out.append(DotMatrixText.fit([DotMatrixRun(d.title, .text)], suffix: [DotMatrixRun(d.status == .waiting ? "WAIT" : "ERR", tone)],
                                         maxColumns: maxColumns))
        }
        return out.isEmpty ? [[DotMatrixRun("NO DROIDS", .dim)]] : out
    }

    private func hoverLine(_ d: ModeDroid, maxColumns: Int, now: Date) -> [DotMatrixRun] {
        let s = DotMatrixStatus(d.status)
        let tone: DotMatrixTone = d.status == .waiting ? .accent : .status(s)
        return DotMatrixText.fit([DotMatrixRun(d.title, .text)],
                                 suffix: [DotMatrixRun(s.shortLabel, tone), DotMatrixRun(" " + DotMatrixLayout.ageLabel(since: d.startedAt, now: now), .dim)],
                                 maxColumns: maxColumns)
    }

    /// What each text line shows right now, plus how many columns of it are revealed by the page wipe.
    private func lineContents(_ board: DotMatrixBoard, _ list: [ModeDroid], now: Date, animated: Bool) -> [(DotMatrixText, Int)] {
        board.lines.enumerated().map { i, slot in
            let hoveredDroid = hovered.flatMap { $0 < list.count ? list[$0] : nil }
            let isLast = i == board.lines.count - 1
            if let d = hoveredDroid, isLast {
                let t = DotMatrixText(hoverLine(d, maxColumns: slot.maxColumns, now: now))
                return (t, t.width)
            }
            // With two lines the headline stays on top and the second line pages; with one line it all pages.
            if board.lines.count > 1 && i == 0 {
                let t = DotMatrixText(DotMatrixText.fit(DotMatrixLayout.headline(counts: counts(list), total: list.count),
                                                        maxColumns: slot.maxColumns))
                return (t, t.width)
            }
            if list.isEmpty && board.lines.count > 1 { return (DotMatrixText([]), 0) }
            let p = pages(list, maxColumns: slot.maxColumns, includeHeadline: board.lines.count == 1)
            let page = animated ? DotMatrixLayout.pageIndex(now: now, pages: p.count) : 0
            let t = DotMatrixText(p[page])
            return (t, animated && p.count > 1 ? DotMatrixLayout.revealedColumns(now: now, width: t.width) : t.width)
        }
    }

    // MARK: Drawing

    private func color(_ tone: DotMatrixTone) -> Color {
        switch tone {
        case .text: return palette.text
        case .dim: return palette.text2
        case .accent: return palette.accent
        case .status(let s): return meterColor(s)
        }
    }

    private func meterColor(_ s: DotMatrixStatus) -> Color {
        switch s {
        case .waiting: return palette.accent
        case .working: return palette.status(.working)
        case .error: return palette.status(.error)
        case .done: return palette.text2
        case .idle: return palette.faint
        }
    }

    private func canvas(_ board: DotMatrixBoard, _ list: [ModeDroid], now: Date, animated: Bool) -> some View {
        let lines = lineContents(board, list, now: now, animated: animated)
        return Canvas { gc, _ in
            let p = board.pitch
            let off = p * 0.42, on = p * 0.72
            // Which board cells are lit, and in what colour.
            var lit: [Int: Color] = [:]
            func key(_ c: Int, _ r: Int) -> Int { r * 10_000 + c }
            for (i, slot) in board.lines.enumerated() {
                let (text, revealed) = lines[i]
                for x in 0..<min(min(text.width, slot.maxColumns), revealed) {
                    for y in 0..<DotMatrixFont.height where text.lit(x, y) {
                        lit[key(slot.col + x, slot.row + y)] = color(text.tones[x])
                    }
                }
            }
            for m in board.meters where m.index < list.count {
                let d = list[m.index]
                let s = DotMatrixStatus(d.status)
                let level = DotMatrixLayout.level(status: s, progress: d.progress, startedAt: d.startedAt, now: now, dots: m.height)
                let stale = DotMatrixLayout.isStale(status: s, lastActivity: d.lastActivity, now: now)
                // Only quiet working droids dim; a stale droid that needs you stays at full strength.
                let base = meterColor(s).opacity(stale && s == .working ? 0.5 : 1)
                // Working droids step one dot up their column, one trip per 2.8s; the only loop on the board.
                let scan = animated && s == .working
                    ? DotMatrixLayout.scanDot(now: now, seed: DotMatrixLayout.seed(d.id), dots: m.height) : nil
                for dy in 0..<m.height {
                    let fromBottom = m.height - 1 - dy
                    let isLit = fromBottom < level
                    for dx in 0..<m.width {
                        if isLit {
                            lit[key(m.col + dx, m.row + dy)] = scan == fromBottom ? palette.text : base
                        } else if scan == fromBottom {
                            lit[key(m.col + dx, m.row + dy)] = base.opacity(0.5)
                        }
                    }
                }
            }
            // Unlit dots in one pass, lit dots grouped by colour.
            var dark = Path()
            var groups: [Color: Path] = [:]
            for r in 0..<board.rows {
                for c in 0..<board.cols {
                    let ctr = board.center(col: c, row: r)
                    if let col = lit[key(c, r)] {
                        groups[col, default: Path()].addEllipse(in: CGRect(x: ctr.x - on / 2, y: ctr.y - on / 2, width: on, height: on))
                    } else {
                        dark.addEllipse(in: CGRect(x: ctr.x - off / 2, y: ctr.y - off / 2, width: off, height: off))
                    }
                }
            }
            gc.fill(dark, with: .color(palette.faint.opacity(0.35)))
            for (col, path) in groups { gc.fill(path, with: .color(col)) }
            // Hairline dividers between the message and the meters.
            if let dc = board.dividerCol {
                let a = board.rect(col: dc, row: 0, width: 1, height: board.rows)
                var line = Path(); line.move(to: CGPoint(x: a.midX, y: a.minY + p)); line.addLine(to: CGPoint(x: a.midX, y: a.maxY - p))
                gc.stroke(line, with: .color(palette.line), lineWidth: DS.hairline)
            }
            if let dr = board.dividerRow {
                let a = board.rect(col: 0, row: dr, width: board.cols, height: 1)
                var line = Path(); line.move(to: CGPoint(x: a.minX + p, y: a.midY)); line.addLine(to: CGPoint(x: a.maxX - p, y: a.midY))
                gc.stroke(line, with: .color(palette.line), lineWidth: DS.hairline)
            }
            if let h = hovered, let m = board.meters.first(where: { $0.index == h }) {
                let r = board.rect(col: m.col, row: m.row, width: m.width, height: m.height).insetBy(dx: -p * 0.3, dy: -p * 0.3)
                gc.stroke(Path(roundedRect: r, cornerRadius: DS.Radius.xs), with: .color(palette.text), lineWidth: DS.Stroke.line)
            }
            if board.overflow > 0 {
                let label = Text("+\(board.overflow)").font(palette.mono(9)).foregroundColor(palette.text2)
                gc.draw(label, at: CGPoint(x: board.origin.x + CGFloat(board.cols) * p - 2, y: board.origin.y + CGFloat(board.rows) * p - 2),
                        anchor: .bottomTrailing)
            }
        }
    }
}

extension DotMatrixStatus {
    init(_ s: ModeStatus) { self = DotMatrixStatus(rawValue: s.rawValue) ?? .idle }
}

#Preview("Dot Matrix · strip") { DotMatrixView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Dot Matrix · column") { DotMatrixView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Dot Matrix · compact") { DotMatrixView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Dot Matrix · regular") { DotMatrixView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Dot Matrix · large") { DotMatrixView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Dot Matrix · 60") { DotMatrixView(ctx: .demo(.strip, droids: ModeDroid.demo(count: 60))).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Dot Matrix · regular · light") { DotMatrixView(ctx: .demo(.regular, palette: .light)).frame(width: 420, height: 520).background(DS.Palette.light.bg) }
