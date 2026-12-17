import DroidHUDCore
import SwiftUI

enum BracketMode {
    static let descriptor = ModeDescriptor(
        id: "bracket", name: "Bracket",
        blurb: "A tournament bracket: droids advance rounds as they make progress, winners on the right.",
        symbol: "trophy", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(BracketView(ctx: $0)) })
}

struct BracketView: View {
    private var palette: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var hovered: String?

    private var inputs: [BracketInput] {
        ctx.droids.map {
            BracketInput(id: $0.id, status: BracketStatus(rawValue: $0.status.rawValue) ?? .idle,
                         progress: $0.progress, startedAt: $0.startedAt)
        }
    }

    private func arrangement(_ size: CGSize) -> BracketArrangement {
        switch ctx.sizeClass {
        case .strip: return .strip
        case .compact: return .round
        case .column: return .ladder
        default: return BracketLayout.arrangement(size)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let board = BracketLayout.layout(inputs, size: geo.size, arrangement: arrangement(geo.size), now: ctx.now)
            let droids = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            ZStack(alignment: .topLeading) {
                if !board.segments.isEmpty { lines(board) }
                ForEach(board.rounds, id: \.index) { r in
                    if r.header != .zero { roundHeader(r, short: board.shortHeaders).place(r.header) }
                    if r.more != .zero { moreLabel(r.hidden, matches: board.arrangement != .strip).place(r.more) }
                }
                ForEach(board.matches, id: \.id) { m in
                    matchView(m, droids: droids, chip: board.arrangement == .strip).place(m.frame)
                }
                winners(board, droids: droids)
                if board.summary != .zero { summary(board).place(board.summary) }
                if ctx.droids.isEmpty && board.arrangement != .strip {
                    Text("No droids entered").dsLabel(palette.faint, size: 9, in: palette)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }

    // MARK: Pieces

    private func lines(_ board: BracketBoard) -> some View {
        Canvas { gc, _ in
            var p = Path()
            for s in board.segments {
                p.move(to: s.from)
                p.addLine(to: s.to)
            }
            gc.stroke(p, with: .color(palette.line), lineWidth: DS.Stroke.line)
        }
        .allowsHitTesting(false)
    }

    private func roundHeader(_ r: BracketRound, short: Bool) -> some View {
        HStack(spacing: 4) {
            Text(short ? r.shortName : r.name).dsLabel(palette.text2, size: 9, in: palette)
            Text("\(r.droids)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
            Spacer(minLength: 0)
            if r.awaitingRef > 0 { Text("Ref \(r.awaitingRef)").dsLabel(palette.accent, size: 8, in: palette) }
        }
        .lineLimit(1)
    }

    private func moreLabel(_ n: Int, matches: Bool) -> some View {
        Text(matches ? "+\(n) matches" : "+\(n)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: matches ? .leading : .center)
            .padding(.leading, matches ? 4 : 0)
    }

    private func barColor(_ s: ModeStatus) -> Color {
        switch s {
        case .waiting: return palette.accent
        case .working, .error: return palette.status(s)
        default: return palette.faint
        }
    }

    private func score(_ d: ModeDroid) -> (String, Color) {
        switch d.status {
        case .waiting: return ("REF", palette.accent)
        case .error: return ("DQ", palette.status(.error))
        default: return (d.progress.map { "\(Int(($0 * 100).rounded()))" } ?? "–", palette.faint)
        }
    }

    private func row(_ d: ModeDroid, size: CGFloat) -> some View {
        let (s, c) = score(d)
        let isHover = hovered == d.id
        return Button { ctx.open(d.id) } label: {
            HStack(spacing: 5) {
                Rectangle().fill(barColor(d.status)).frame(width: 2)
                Text(d.title).font(palette.sans(size)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(d.status == .idle ? palette.text2 : palette.text)
                Spacer(minLength: 0)
                Text(s).font(palette.mono(8)).monospacedDigit().foregroundStyle(c)
            }
            .padding(.horizontal, 4).padding(.vertical, 2)
            .background(isHover ? palette.text.opacity(0.06) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = d.id } else if hovered == d.id { hovered = nil }
        }
        .help("\(d.title) · \(d.status.label)")
    }

    private func matchView(_ m: BracketMatch, droids: [String: ModeDroid], chip: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.xs)
        let members = m.members.compactMap { droids[$0] }
        return VStack(spacing: 0) {
            ForEach(members, id: \.id) { d in row(d, size: chip ? 11 : 10).frame(maxHeight: .infinity) }
            if members.count == 1 {
                Text("bye").font(palette.mono(8)).foregroundStyle(palette.faint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, 11)
            }
        }
        .background(palette.surface, in: shape)
        .overlay(shape.strokeBorder(m.awaitingRef ? palette.accent : palette.lineStrong, lineWidth: DS.Stroke.line))
        .overlay(alignment: .center) { Rectangle().fill(palette.line).frame(height: DS.Stroke.hairline).padding(.horizontal, 4) }
        .clipShape(shape)
    }

    @ViewBuilder
    private func winners(_ board: BracketBoard, droids: [String: ModeDroid]) -> some View {
        switch board.arrangement {
        case .bracket where board.winnersInFooter:
            let names = board.winners.prefix(6).compactMap { droids[$0]?.title }.joined(separator: " · ")
            HStack(spacing: 6) {
                Text("Winners").dsLabel(palette.text2, size: 9, in: palette)
                Text("\(board.winners.count)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                Text(names).font(palette.sans(10)).foregroundStyle(palette.faint).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: DS.Stroke.hairline).offset(y: -4) }
            .place(board.winnersHeader)
        case .bracket, .ladder:
            HStack(spacing: 4) {
                Text("Winners").dsLabel(palette.text2, size: 9, in: palette)
                Text("\(board.winners.count)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                Spacer(minLength: 0)
            }
            .place(board.winnersHeader)
            ForEach(Array(board.winnerRows.enumerated()), id: \.offset) { i, frame in
                if let d = droids[board.winners[i]] {
                    Button { ctx.open(d.id) } label: {
                        HStack(spacing: 5) {
                            Text("W").font(palette.mono(8)).foregroundStyle(palette.faint)
                            Text(d.title).font(palette.sans(10)).foregroundStyle(hovered == d.id ? palette.text : palette.text2)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 4)
                        .frame(maxHeight: .infinity)
                        .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: DS.Stroke.hairline) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        if inside { hovered = d.id } else if hovered == d.id { hovered = nil }
                    }
                    .help(d.title)
                    .place(frame)
                }
            }
            if board.winnersMore != .zero {
                Text("+\(board.winnersHidden)").font(palette.mono(9)).foregroundStyle(palette.faint)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
                    .place(board.winnersMore)
            }
        case .round:
            // Footer: every round's count, the shown round highlighted, then winners.
            HStack(spacing: 8) {
                ForEach(board.rounds, id: \.index) { r in
                    HStack(spacing: 3) {
                        Text(r.shortName).dsLabel(r.index == board.current ? palette.text : palette.faint, size: 8, in: palette)
                        Text("\(r.droids)").font(palette.mono(8)).monospacedDigit()
                            .foregroundStyle(r.awaitingRef > 0 ? palette.accent : palette.faint)
                    }
                }
                Spacer(minLength: 0)
                Text("W \(board.winners.count)").dsLabel(palette.text2, size: 8, in: palette)
            }
            .lineLimit(1)
            .place(board.winnersHeader)
        case .strip:
            let latest = board.winners.first.flatMap { droids[$0] }
            VStack(alignment: .leading, spacing: 2) {
                Text("Winners \(board.winners.count)").dsLabel(palette.text2, size: 9, in: palette)
                Text(latest?.title ?? "–").font(palette.sans(10)).foregroundStyle(palette.faint)
                    .lineLimit(2).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.leading, 8)
            .overlay(alignment: .leading) { Rectangle().fill(palette.line).frame(width: DS.Stroke.line) }
            .place(board.winnersHeader)
        }
    }

    private func summary(_ board: BracketBoard) -> some View {
        let r = board.rounds[board.current]
        let strip = board.arrangement == .strip
        let stats = Text(strip ? "\(r.droids) droids · \(r.matchCount) matches" : "\(r.matchCount) matches")
            .font(palette.mono(9)).foregroundStyle(palette.faint)
        let ref = Text(strip ? "\(r.awaitingRef) awaiting ref" : "Ref \(r.awaitingRef)").dsLabel(palette.accent, size: 8, in: palette)
        return Group {
            if board.arrangement == .strip {
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.name).dsLabel(palette.text, size: 10, in: palette)
                    stats
                    if r.awaitingRef > 0 { ref }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 6) {
                    Text(r.name).dsLabel(palette.text, size: 9, in: palette).layoutPriority(1)
                    stats
                    Spacer(minLength: 0)
                    if r.awaitingRef > 0 { ref }
                }
                .lineLimit(1)
            }
        }
    }
}

private extension View {
    func place(_ frame: CGRect) -> some View {
        self.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }
}

#Preview("Bracket · strip") { BracketView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Bracket · column") { BracketView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Bracket · compact") { BracketView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Bracket · regular") { BracketView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Bracket · large") { BracketView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Bracket · 60") { BracketView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Bracket · empty") { BracketView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Bracket · regular · light") { BracketView(ctx: .demo(.regular, palette: .light)).frame(width: 420, height: 520).background(DS.Palette.light.bg) }
