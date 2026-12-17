import SwiftUI

enum DotsMode {
    static let descriptor = ModeDescriptor(
        id: "dots", name: "Dots", blurb: "One dot per droid.", symbol: "circle.grid.3x3",
        category: .classic, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(DotsView(ctx: $0)) })
}

struct DotsView: View {
    let ctx: ModeContext
    var body: some View {
        let cols = ctx.sizeClass == .strip ? max(ctx.droids.count, 1) : 6
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.space(2)), count: cols),
                  spacing: DS.space(2)) {
            ForEach(ctx.droids) { d in
                Circle().fill(DS.status(d.status)).frame(width: 10, height: 10)
                    .help("\(d.title) · \(d.status.rawValue)")
                    .onTapGesture { ctx.open(d.id) }
            }
        }
        .padding(DS.space(3))
    }
}

#Preview("Dots · strip") { DotsView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Dots · column") { DotsView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Dots · compact") { DotsView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Dots · regular") { DotsView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Dots · large") { DotsView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
