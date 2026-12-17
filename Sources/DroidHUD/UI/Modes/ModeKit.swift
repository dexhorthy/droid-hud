import DroidHUDCore
import SwiftUI

// The value types live in DroidHUDCore so pure layout code (and its tests) can use them on Linux.
// These aliases let a mode file use them with only `import SwiftUI`.
typealias HUDSizeClass = DroidHUDCore.HUDSizeClass
typealias HUDSizePreset = DroidHUDCore.HUDSizePreset
typealias ModeStatus = DroidHUDCore.ModeStatus
typealias ModeCategory = DroidHUDCore.ModeCategory
typealias ModeDroid = DroidHUDCore.ModeDroid

/// Everything a view mode gets to draw with.
struct ModeContext {
    let droids: [ModeDroid]
    /// The window's size class, or the nearest one the mode supports.
    let sizeClass: HUDSizeClass
    /// The space the mode has to fill.
    let size: CGSize
    let now: Date
    let reduceMotion: Bool
    /// Open a droid by id.
    let open: (String) -> Void
    /// Select or highlight a droid by id.
    let focus: (String) -> Void
    /// Colours and type for the HUD theme. Paint with these (`ctx.palette.bg`, `.status(_:)`, `.mono(_:)`)
    /// rather than the fixed `DS.bg` / `DS.text` constants so the mode follows the theme; subviews without
    /// the context read `@Environment(\.modePalette)`.
    var palette: DS.Palette = .dark
    /// Backs `title(_:)`; not part of the memberwise initializer.
    let titleCache = DroidTitleCache()

    /// Demo context at a size class's preset size, for previews and the gallery.
    static func demo(_ size: HUDSizeClass, palette: DS.Palette = .dark) -> ModeContext {
        demo(size, droids: ModeDroid.demo, palette: palette)
    }

    static func demo(_ size: HUDSizeClass, droids: [ModeDroid], palette: DS.Palette = .dark) -> ModeContext {
        ModeContext(droids: droids, sizeClass: size, size: size.presetSize, now: ModeDroid.demoNow,
                    reduceMotion: false, open: { _ in }, focus: { _ in }, palette: palette)
    }
}

/// One HUD view. Register it with a line in `ModeRegistry.all`.
struct ModeDescriptor: Identifiable {
    /// Slug, kebab-case.
    let id: String
    let name: String
    /// One line.
    let blurb: String
    /// SF Symbol.
    let symbol: String
    let category: ModeCategory
    /// Supported size classes; the HUD falls back to the nearest one.
    let sizes: Set<HUDSizeClass>
    let make: (ModeContext) -> AnyView
}

extension HUDSizeClass {
    /// The preset window size for this class.
    var presetSize: CGSize {
        let preset = HUDSizePreset(rawValue: rawValue) ?? .regular
        let s = preset.size ?? (420, 520)
        return CGSize(width: s.width, height: s.height)
    }

    init(size: CGSize) { self.init(width: Double(size.width), height: Double(size.height)) }
}

extension ModeRegistry {
    static let defaultId = "cards"

    /// Registered modes, first registration wins if two share an id.
    static var modes: [ModeDescriptor] {
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }

    static var ids: [String] { modes.map(\.id) }

    /// The shortlist and utility views, in switcher order; see `ModeShortlist`.
    static var featured: [ModeDescriptor] {
        let byId = Dictionary(modes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ModeShortlist.split(ids).featured.compactMap { byId[$0] }
    }
    /// Every other view, listed under "More views".
    static var more: [ModeDescriptor] {
        let featured = Set(ModeShortlist.featured)
        return modes.filter { !featured.contains($0.id) }
    }
    /// What ⌘[ / ⌘] step through and ⌘1–⌘9 pick from.
    static var switcherIds: [String] { featured.map(\.id) }

    /// The mode with this id, or the default (then the first) when it isn't registered.
    static func mode(_ id: String?) -> ModeDescriptor {
        let list = modes
        let resolved = ModeSelection.resolve(id, ids: list.map(\.id), fallback: defaultId)
        return list.first { $0.id == resolved } ?? list[0]
    }
}
