import SwiftUI

enum ListMode {
    static let descriptor = ModeDescriptor(
        id: "list", name: "List", blurb: "One line per droid, the classic compact HUD.", symbol: "list.bullet",
        category: .classic, sizes: [.column, .compact, .regular, .large],
        make: { AnyView(ListModeView(ctx: $0)) })
}

struct ListModeView: View {
    let ctx: ModeContext
    @Environment(\.hudStore) private var store
    @Namespace private var rows

    var body: some View {
        if let store {
            ScrollView { CompactHUDList(namespace: rows) }
                .environmentObject(store)
        } else {
            ModeDroidList(ctx: ctx)
        }
    }
}

#Preview("List · column") { ListModeView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("List · compact") { ListModeView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("List · regular") { ListModeView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("List · large") { ListModeView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
