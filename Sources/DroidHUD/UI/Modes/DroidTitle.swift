import DroidHUDCore
import SwiftUI

/// A droid's title as every view should show it: the prefix its workstream's droids share is dropped,
/// it is cut in the middle so both ends stay readable, and it is set in the theme's text face in mixed case.
/// Never initials, never uppercase mono. The full title is the tooltip.
///
///     DroidTitle(droid, ctx: ctx)                       // 13pt medium, primary ink
///     DroidTitle(droid, ctx: ctx, size: 15, color: ctx.palette.text2)
///
/// Views that draw text in a Canvas use `ctx.title(droid)` or `ctx.title(droid, maxCharacters:)`.
struct DroidTitle: View {
    let droid: ModeDroid
    let ctx: ModeContext
    var size: CGFloat = 13
    var weight: Font.Weight = .medium
    var color: Color?
    var lineLimit = 1

    init(_ droid: ModeDroid, ctx: ModeContext, size: CGFloat = 13, weight: Font.Weight = .medium,
         color: Color? = nil, lineLimit: Int = 1) {
        self.droid = droid; self.ctx = ctx; self.size = size; self.weight = weight
        self.color = color; self.lineLimit = lineLimit
    }

    var body: some View {
        Text(ctx.title(droid))
            .font(ctx.palette.sans(size, weight: weight))
            .textCase(nil)
            .foregroundStyle(color ?? ctx.palette.text)
            .lineLimit(lineLimit)
            .truncationMode(.middle)
            .help(droid.title)
    }
}

/// Holds a context's `DroidTitles`, built on first use. Contexts are rebuilt with every snapshot, so this never goes stale.
final class DroidTitleCache: @unchecked Sendable {
    private let lock = NSLock()
    private var titles: DroidTitles?

    func titles(for droids: [ModeDroid]) -> DroidTitles {
        lock.lock(); defer { lock.unlock() }
        if let titles { return titles }
        let built = DroidTitles(droids)
        titles = built
        return built
    }
}

extension ModeContext {
    /// Shared-prefix rules for this context's droids.
    var titles: DroidTitles { titleCache.titles(for: droids) }
    /// `droid`'s title without the prefix its workstream shares; see `DroidTitle`.
    func title(_ droid: ModeDroid) -> String { titles.short(droid) }
    /// `title(_:)` cut in the middle to at most `maxCharacters`, for text drawn in a Canvas.
    func title(_ droid: ModeDroid, maxCharacters: Int) -> String { titles.short(droid, maxCharacters: maxCharacters) }
}

#Preview("Titles · real fleet") {
    let ctx = ModeContext.demo(.regular, droids: ModeDroid.realFleet())
    return VStack(alignment: .leading, spacing: 6) {
        ForEach(ctx.droids) { DroidTitle($0, ctx: ctx) }
    }
    .padding().frame(width: 296).background(DS.bg)
}
