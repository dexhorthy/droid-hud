import DroidHUDCore
import SwiftUI

enum SolitaireMode {
    static let descriptor = ModeDescriptor(
        id: "solitaire", name: "Solitaire", blurb: "Droids as playing cards: live piles by status, finished work on the foundations.",
        symbol: "suit.spade", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SolitaireView(ctx: $0)) })
}

struct SolitaireView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var inputs: [SolitaireCardInput] {
        ctx.droids.map {
            SolitaireCardInput(id: $0.id, status: SolitaireStatus(rawValue: $0.status.rawValue) ?? .idle,
                               workstream: $0.workstream, startedAt: $0.startedAt, lastActivity: $0.lastActivity)
        }
    }

    private var byId: [String: ModeDroid] {
        Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func arrangement(_ size: CGSize) -> SolitaireArrangement {
        switch ctx.sizeClass {
        case .strip: return .strip
        case .column: return .column
        default: return SolitaireLayout.arrangement(width: size.width, height: size.height) == .strip ? .strip : .table
        }
    }

    var body: some View {
        GeometryReader { geo in
            let table = SolitaireLayout.layout(inputs, size: geo.size, arrangement: arrangement(geo.size), now: ctx.now)
            let droids = byId
            ZStack(alignment: .topLeading) {
                ForEach(SolitaireSuit.allCases, id: \.self) { suit in
                    if let slot = table.foundations[suit] { foundationSlot(suit, slot, arrangement: table.arrangement) }
                }
                ForEach(SolitairePile.allCases, id: \.self) { pile in
                    if let slot = table.tableau[pile] { pileSlot(pile, slot, table: table, droids: droids) }
                }
                ForEach(paintOrder(table), id: \.id) { card in
                    if card.visible, let d = droids[card.id] {
                        cardView(card, droid: d, axis: axis(of: card, in: table))
                            .frame(width: card.frame.width, height: card.frame.height)
                            .offset(x: card.frame.minX, y: card.frame.minY)
                    }
                }
                ForEach(SolitairePile.allCases, id: \.self) { pile in
                    if let slot = table.tableau[pile], slot.hidden > 0 {
                        // The folded cards leave a stub at the pile base; the count sits inside it.
                        Text("+\(slot.hidden)").font(DS.mono(9)).monospacedDigit().foregroundStyle(DS.textDim)
                            .padding(.horizontal, 3)
                            .offset(x: slot.frame.minX + 2,
                                    y: slot.axis == .y ? slot.frame.minY + 3 : slot.frame.maxY - 14)
                    }
                }
                if table.footer != .zero { footer(table).frame(width: table.footer.width, height: table.footer.height)
                    .offset(x: table.footer.minX, y: table.footer.minY) }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }

    private func paintOrder(_ t: SolitaireTable) -> [SolitaireCard] {
        t.cards.sorted { ($0.place.isFoundation ? 0 : 1, $0.z) < ($1.place.isFoundation ? 0 : 1, $1.z) }
    }

    private func axis(of card: SolitaireCard, in t: SolitaireTable) -> SolitaireAxis {
        if case .tableau(let p) = card.place { return t.tableau[p]?.axis ?? .y }
        return .y
    }

    // MARK: Slots and labels

    private func suitSymbol(_ s: SolitaireSuit) -> String {
        switch s {
        case .spade: return "suit.spade"
        case .heart: return "suit.heart"
        case .diamond: return "suit.diamond"
        case .club: return "suit.club"
        }
    }

    private func foundationSlot(_ suit: SolitaireSuit, _ slot: SolitaireSlot, arrangement: SolitaireArrangement) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(DS.line, lineWidth: DS.Stroke.line)
            Image(systemName: suitSymbol(suit)).font(.system(size: min(14, slot.frame.width * 0.35), weight: .light))
                .foregroundStyle(DS.textFaint)
        }
        .frame(width: slot.frame.width, height: slot.frame.height)
        .offset(x: slot.frame.minX, y: slot.frame.minY)
        .overlay(alignment: .topLeading) {
            if slot.labelFrame != .zero, slot.labelFrame.width >= 16 {
                Text(slot.count > 0 ? "\(slot.count)" : "—").font(DS.mono(9)).foregroundStyle(DS.textFaint)
                    .monospacedDigit()
                    .frame(width: slot.labelFrame.width, height: slot.labelFrame.height, alignment: .leading)
                    .offset(x: slot.labelFrame.minX, y: slot.labelFrame.minY)
            }
        }
    }

    @ViewBuilder
    private func pileSlot(_ pile: SolitairePile, _ slot: SolitaireSlot, table: SolitaireTable, droids: [String: ModeDroid]) -> some View {
        let color = pile == .waiting && slot.count > 0 ? DS.accent : (pile == .error && slot.count > 0 ? DS.status(.error) : DS.textDim)
        RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(DS.line, lineWidth: DS.Stroke.line)
            .frame(width: slot.frame.width, height: slot.frame.height)
            .offset(x: slot.frame.minX, y: slot.frame.minY)
        if table.arrangement == .strip {
            // Strip: the label sits beside the pile with the top card's title.
            let top = table.cards.last { $0.place == .tableau(pile) && $0.isTop }.flatMap { droids[$0.id] }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(pile.label) \(slot.count)").dsLabel(color, size: 9).lineLimit(1)
                if let top {
                    Text(top.title).font(DS.sans(11)).foregroundStyle(DS.text).lineLimit(2).truncationMode(.tail)
                } else {
                    Text("empty").font(DS.sans(11)).foregroundStyle(DS.textFaint)
                }
            }
            .frame(width: slot.labelFrame.width, height: slot.labelFrame.height, alignment: .leading)
            .offset(x: slot.labelFrame.minX, y: slot.labelFrame.minY)
        } else if slot.labelFrame.width >= 16 {
            let short = table.arrangement == .table && table.cardSize.width < 64
            let top = table.arrangement == .column
                ? table.cards.last { $0.place == .tableau(pile) && $0.isTop }.flatMap { droids[$0.id] } : nil
            HStack(spacing: 4) {
                Text(short ? pile.shortLabel : pile.label).dsLabel(color, size: 9)
                Text("\(slot.count)").font(DS.mono(9)).monospacedDigit().foregroundStyle(DS.textFaint)
                if let top {
                    Text(top.title).font(DS.sans(10)).foregroundStyle(DS.textDim).truncationMode(.tail)
                        .padding(.leading, 4)
                }
            }
            .lineLimit(1)
            .frame(width: slot.labelFrame.width, height: slot.labelFrame.height, alignment: .leading)
            .offset(x: slot.labelFrame.minX, y: slot.labelFrame.minY)
        }
    }

    private func footer(_ t: SolitaireTable) -> some View {
        let live = ctx.droids.count - t.finishedCount
        return HStack(spacing: DS.space(3)) {
            Text("Score \(t.finishedCount)").dsLabel(DS.textDim, size: 9)
            Text("\(live) in play").dsLabel(DS.textFaint, size: 9)
            Spacer(minLength: 0)
            if ctx.droids.isEmpty { Text("Deal some droids").dsLabel(DS.textFaint, size: 9) }
        }
        .lineLimit(1)
    }

    // MARK: Cards

    private func statusColor(_ s: ModeStatus) -> Color {
        switch s {
        case .waiting: return DS.accent
        case .working, .error: return DS.status(s)
        default: return DS.textFaint
        }
    }

    @ViewBuilder
    private func cardView(_ card: SolitaireCard, droid d: ModeDroid, axis: SolitaireAxis) -> some View {
        let w = card.frame.width
        let isHover = hovered == card.id
        let shape = RoundedRectangle(cornerRadius: DS.Radius.sm)
        Button { ctx.open(card.id) } label: {
            ZStack(alignment: .topLeading) {
                shape.fill(card.faceUp ? DS.surface : DS.sunken)
                if card.faceUp {
                    face(card, droid: d, axis: axis, width: w)
                } else {
                    // Card back: a quiet inset frame.
                    RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(DS.line, lineWidth: DS.Stroke.hairline)
                        .padding(max(2, w * 0.1))
                }
                shape.strokeBorder(isHover ? DS.text : (d.status == .waiting ? DS.accent : DS.lineStrong),
                                   lineWidth: isHover ? DS.Stroke.emphasis : DS.Stroke.line)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = card.id } else if hovered == card.id { hovered = nil }
        }
        .help("\(d.title) · \(d.status.label)")
    }

    @ViewBuilder
    private func face(_ card: SolitaireCard, droid d: ModeDroid, axis: SolitaireAxis, width w: CGFloat) -> some View {
        // Tightly fanned cards shrink their row label to fit the exposed strip instead of dropping it.
        let full = max(8, min(12, w * 0.22))
        let fs = axis == .y && !card.isTop ? max(7, min(full, card.exposed - 4)) : full
        let rank = Text(SolitaireRank.symbol(card.rank)).font(DS.mono(fs)).monospacedDigit()
            .foregroundStyle(d.status == .done ? DS.textDim : DS.text)
        let suit = Image(systemName: suitSymbol(card.suit)).font(.system(size: fs * 0.85, weight: .light))
            .foregroundStyle(DS.textDim)
        let bar = Rectangle().fill(statusColor(d.status))
        let showsTitle = w >= 56 && (card.isTop || card.exposed >= 10)
        // A rank squeezed under the next card would collide with its neighbour's; show only the bar.
        let showsRank = card.isTop || card.exposed >= (axis == .y ? fs + 3 : fs * 1.5 + 5)
        if !showsRank {
            if axis == .y {
                bar.frame(width: max(8, w * 0.3), height: 2).padding(.leading, 4).padding(.top, 1)
            } else {
                bar.frame(width: 2, height: max(8, card.frame.height * 0.3)).padding(.leading, 0.5)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
        } else if axis == .y {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    rank
                    suit
                    if showsTitle && !card.isTop {
                        Text(d.title).font(DS.sans(min(9, fs))).foregroundStyle(DS.textDim).lineLimit(1).truncationMode(.tail)
                    }
                }
                if card.isTop && w >= 56 {
                    Text(d.title).font(DS.sans(w >= 80 ? 11 : 9)).foregroundStyle(DS.text)
                        .lineLimit(4).truncationMode(.tail).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4).padding(.top, card.isTop || card.exposed >= 16 ? 4 : 2.5)
            .overlay(alignment: .topLeading) { bar.frame(width: max(8, w * 0.3), height: 2).padding(.leading, 4).padding(.top, 1) }
        } else {
            VStack(alignment: .leading, spacing: 1) {
                rank
                suit
                Spacer(minLength: 0)
            }
            .padding(.leading, 3).padding(.top, 4)
            .overlay(alignment: .leading) { bar.frame(width: 2, height: max(8, card.frame.height * 0.3)).padding(.leading, 0.5) }
        }
    }
}

#Preview("Solitaire · strip") { SolitaireView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Solitaire · column") { SolitaireView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Solitaire · compact") { SolitaireView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Solitaire · regular") { SolitaireView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Solitaire · large") { SolitaireView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Solitaire · 60") { SolitaireView(ctx: .demo(.regular, droids: ModeDroid.demo(count: 60))).frame(width: 420, height: 520).background(DS.bg) }
