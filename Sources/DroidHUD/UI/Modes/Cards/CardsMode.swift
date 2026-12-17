import SwiftUI

enum CardsMode {
    static let descriptor = ModeDescriptor(
        id: "cards", name: "Cards", blurb: "A card per droid with replies and actions, the classic HUD.",
        symbol: "rectangle.grid.1x2", category: .classic, sizes: [.column, .regular, .large],
        make: { AnyView(CardsModeView(ctx: $0)) })
}

struct CardsModeView: View {
    let ctx: ModeContext
    @Environment(\.hudStore) private var store
    @Namespace private var cards

    var body: some View {
        if let store {
            ExpandedHUDList(namespace: cards)
                .environmentObject(store)
        } else {
            ScrollView {
                LazyVStack(spacing: DS.space(2)) {
                    ForEach(ctx.droids) { d in
                        ModeDroidRow(droid: d, ctx: ctx)
                            .background(DS.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
                            .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg).strokeBorder(DS.line, lineWidth: DS.hairline))
                    }
                }
                .padding(DS.space(2))
            }
        }
    }
}

#Preview("Cards · column") { CardsModeView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Cards · regular") { CardsModeView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Cards · large") { CardsModeView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
