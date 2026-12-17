import DroidHUDCore
import SwiftUI

enum ChessMode {
    static let descriptor = ModeDescriptor(
        id: "chess", name: "Chess",
        blurb: "Droids are pieces on a board: kings in check need you, done droids are captured.",
        symbol: "checkerboard.rectangle", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(ChessView(ctx: $0)) })
}

struct ChessView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var narrow: Bool { ctx.sizeClass == .compact || ctx.sizeClass == .column }
    private var padding: CGFloat {
        switch ctx.sizeClass {
        case .strip: return DS.space(1)
        case .compact, .column: return DS.space(2)
        case .regular, .large: return DS.space(3)
        }
    }

    private var active: [ModeDroid] { ctx.droids.filter { $0.status != .done } }
    private var captured: [ModeDroid] { ctx.droids.filter { $0.status == .done } }
    /// Most recent first, the game's move list.
    private var moves: [ModeDroid] {
        ctx.droids.sorted { ($0.lastActivity ?? .distantPast) > ($1.lastActivity ?? .distantPast) }
    }

    var body: some View {
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    Text("Chess").dsLabel(pal.text2, in: pal)
                    stripRank
                    summary.frame(width: 170, alignment: .trailing)
                }
            case .large:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    HStack(alignment: .top, spacing: DS.space(4)) {
                        board
                        VStack(alignment: .leading, spacing: DS.space(3)) {
                            panelTitle("Moves")
                            moveList(limit: 14)
                            Spacer(minLength: 0)
                            panelTitle("Captured · \(captured.count)")
                            capturedTray
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            case .regular:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    board.frame(maxHeight: max(ctx.size.height - 150, 120))
                    capturedTray
                    moveList(limit: 3)
                }
            case .column:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    board.frame(maxHeight: ctx.size.width)
                    panelTitle("Moves")
                    moveList(limit: 40)
                    Spacer(minLength: 0)
                    capturedTray
                }
            case .compact:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header
                    board
                }
            }
        }
        .padding(.horizontal, isStrip ? DS.space(3) : padding)
        .padding(.vertical, padding)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }

    // MARK: Chrome

    private var header: some View {
        HStack(spacing: DS.space(2)) {
            if let d = ctx.droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: DS.space(1))
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            } else {
                Text("Chess").dsLabel(pal.text2, in: pal)
                Spacer(minLength: DS.space(1))
                summary
            }
        }
        .frame(height: 16)
    }

    private var summary: some View {
        let checks = ctx.droids.filter { $0.status == .waiting }.count
        return HStack(spacing: DS.space(2)) {
            if isStrip, let d = ctx.droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.mono(10)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
            } else {
                if !narrow && !isStrip { Text("Move \(ctx.droids.count)").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit() }
                Text(narrow ? "\(active.count)" : "\(active.count) on board").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
                if checks > 0 { Text(checks == 1 ? "Check" : "Check ×\(checks)").dsLabel(pal.accent, size: 9, in: pal) }
            }
        }
        .lineLimit(1)
    }

    private func panelTitle(_ s: String) -> some View { Text(s).dsLabel(pal.text2, size: 9, in: pal).lineLimit(1) }

    private func moveList(limit: Int) -> some View {
        let placed = ChessLayout.place(ids: active.map(\.id))
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(moves.prefix(limit).enumerated()), id: \.element.id) { n, d in
                HStack(spacing: DS.space(2)) {
                    Text("\(moves.count - n).").font(pal.mono(9)).foregroundStyle(pal.faint)
                        .frame(width: 22, alignment: .trailing)
                    Text(notation(d, placed: placed)).font(pal.mono(10))
                        .foregroundStyle(d.status == .waiting ? pal.accent : pal.text2)
                        .frame(width: 34, alignment: .leading)
                    Text(d.title).font(pal.sans(11)).foregroundStyle(d.id == hovered ? pal.text : pal.text2)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    if ctx.sizeClass == .large, let t = d.lastActivity {
                        Text(Self.ago(ctx.now.timeIntervalSince(t))).font(pal.mono(9)).foregroundStyle(pal.faint)
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { ctx.open(d.id) }
                .onHover { inside in if inside { hovered = d.id } else if hovered == d.id { hovered = nil } }
                .help("\(d.title) · \(d.status.label)")
            }
            if moves.isEmpty { Text("No moves yet").font(pal.mono(10)).foregroundStyle(pal.faint) }
        }
    }

    private func notation(_ d: ModeDroid, placed: [String: Int]) -> String {
        guard let piece = ChessLayout.piece(d.status), let sq = placed[d.id] else { return "x" }
        return piece.letter + ChessLayout.squareName(sq) + (d.status == .waiting ? "+" : "")
    }

    static func ago(_ s: TimeInterval) -> String {
        let s = max(s, 0)
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        return "\(Int(s / 3600))h"
    }

    private var capturedTray: some View {
        let shown = captured.prefix(ctx.sizeClass == .large ? 24 : 12)
        return HStack(spacing: 2) {
            ForEach(Array(shown)) { d in
                Text("♙").font(.system(size: 13)).foregroundStyle(pal.status(.done))
                    .onTapGesture { ctx.open(d.id) }
                    .onHover { inside in if inside { hovered = d.id } else if hovered == d.id { hovered = nil } }
                    .help("\(d.title) · \(d.status.label)")
            }
            if captured.count > shown.count {
                Text("+\(captured.count - shown.count)").font(pal.mono(9)).foregroundStyle(pal.faint)
            }
            if captured.isEmpty { Text("None captured").font(pal.mono(9)).foregroundStyle(pal.faint) }
        }
        .lineLimit(1)
    }

    // MARK: Board

    private var board: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let sq = side / 8
            let placed = ChessLayout.place(ids: active.map(\.id))
            let pieces = active.compactMap { d in placed[d.id].map { (d, $0) } }
            let lastMove = active.max { ($0.lastActivity ?? .distantPast) < ($1.lastActivity ?? .distantPast) }?.id
            ZStack(alignment: .topLeading) {
                Canvas { g, _ in
                    drawBoard(in: &g, files: 8, ranks: 8, sq: sq, pieces: pieces, lastMove: lastMove,
                              coordinates: sq >= 22)
                }
                ForEach(pieces, id: \.0.id) { d, i in
                    hit(d, side: sq).position(x: (CGFloat(i % 8) + 0.5) * sq, y: (CGFloat(i / 8) + 0.5) * sq)
                }
                if ctx.droids.isEmpty {
                    Text("Empty board").dsLabel(pal.text2, in: pal)
                        .padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1))
                        .background(pal.bg)
                        .position(x: side / 2, y: side / 2)
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: ctx.sizeClass == .large ? .topLeading : .top)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: .infinity, alignment: ctx.sizeClass == .large ? .leading : .center)
    }

    /// One rank of squares, as many as the strip holds; pieces in move order.
    private var stripRank: some View {
        GeometryReader { geo in
            let files = ChessLayout.stripFiles(count: active.count, width: geo.size.width, height: geo.size.height)
            let sq = min(geo.size.height, geo.size.width / CGFloat(files))
            let ordered = active.sorted { $0.status.urgency < $1.status.urgency }.prefix(files)
            let pieces = ordered.enumerated().map { ($0.element, $0.offset) }
            let y0 = (geo.size.height - sq) / 2
            ZStack(alignment: .topLeading) {
                Canvas { g, _ in
                    g.translateBy(x: 0, y: y0)
                    drawBoard(in: &g, files: files, ranks: 1, sq: sq, pieces: pieces, lastMove: nil, coordinates: false)
                }
                ForEach(pieces, id: \.0.id) { d, i in
                    hit(d, side: sq).position(x: (CGFloat(i) + 0.5) * sq, y: y0 + sq / 2)
                }
            }
        }
    }

    private func hit(_ d: ModeDroid, side: CGFloat) -> some View {
        Color.clear
            .frame(width: side, height: side)
            .contentShape(Rectangle())
            .onTapGesture { ctx.open(d.id) }
            .onHover { inside in
                if inside { hovered = d.id; ctx.focus(d.id) } else if hovered == d.id { hovered = nil }
            }
            .help("\(d.title) · \(d.status.label)")
    }

    private func drawBoard(in g: inout GraphicsContext, files: Int, ranks: Int, sq: CGFloat,
                           pieces: [(ModeDroid, Int)], lastMove: String?, coordinates: Bool) {
        var dark = Path()
        for r in 0..<ranks {
            for f in 0..<files where (r + f) % 2 == 1 {
                dark.addRect(CGRect(x: CGFloat(f) * sq, y: CGFloat(r) * sq, width: sq, height: sq))
            }
        }
        let boardRect = CGRect(x: 0, y: 0, width: CGFloat(files) * sq, height: CGFloat(ranks) * sq)
        g.fill(Path(boardRect), with: .color(pal.surface))
        g.fill(dark, with: .color(pal.sunken))
        if coordinates {
            let font = pal.mono(max(min(sq * 0.18, 9), 7))
            for f in 0..<files {
                let t = Text(String(Array("abcdefgh")[f])).font(font).foregroundColor(pal.faint)
                g.draw(t, at: CGPoint(x: CGFloat(f + 1) * sq - 3, y: boardRect.maxY - 2), anchor: .bottomTrailing)
            }
            for r in 0..<ranks {
                let t = Text("\(ranks - r)").font(font).foregroundColor(pal.faint)
                g.draw(t, at: CGPoint(x: 3, y: CGFloat(r) * sq + 2), anchor: .topLeading)
            }
        }
        for (d, i) in pieces {
            let rect = CGRect(x: CGFloat(i % files) * sq, y: CGFloat(i / files) * sq, width: sq, height: sq)
            if d.id == lastMove { g.fill(Path(rect), with: .color(pal.lineStrong.opacity(0.5))) }
            guard let piece = ChessLayout.piece(d.status) else { continue }
            if d.status == .waiting {
                // In check: a 1pt orange frame around the king's square.
                g.stroke(Path(rect.insetBy(dx: 1, dy: 1)), with: .color(pal.accent), lineWidth: 1)
            }
            let color = d.status == .idle ? pal.text2 : pal.status(d.status)
            let glyph = Text(piece.glyph).font(.system(size: sq * 0.66, weight: .light)).foregroundColor(color)
            g.draw(glyph, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            if d.id == hovered {
                g.stroke(Path(rect.insetBy(dx: 0.75, dy: 0.75)), with: .color(pal.text), lineWidth: 1.5)
            }
        }
        g.stroke(Path(boardRect), with: .color(pal.line), lineWidth: 1)
    }
}

#Preview("Chess · strip") { ChessView(ctx: .demo(.strip)) }
#Preview("Chess · column") { ChessView(ctx: .demo(.column)) }
#Preview("Chess · compact") { ChessView(ctx: .demo(.compact)) }
#Preview("Chess · regular") { ChessView(ctx: .demo(.regular)) }
#Preview("Chess · large") { ChessView(ctx: .demo(.large)) }
#Preview("Chess · 60") { ChessView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))) }
#Preview("Chess · empty") { ChessView(ctx: .demo(.regular, droids: [])) }
