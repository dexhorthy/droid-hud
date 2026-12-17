import Foundation

/// How the status indicator next to a droid draws "working".
public enum StatusRingStyle: String, Codable, Sendable, CaseIterable {
    /// A thin arc around the dot (default).
    case arc
    /// No ring; the dot alone (used by the high-contrast themes).
    case plain
}

public struct ThemeGroup: Hashable, Sendable, Identifiable {
    public var family: ThemeFamily
    public var themes: [HUDTheme]
    public var id: String { family.rawValue }
}

public enum ThemeFamily: String, Sendable, CaseIterable {
    case factory, palettes, accessible

    public var label: String {
        switch self {
        case .factory: return "Factory"
        case .palettes: return "Palettes"
        case .accessible: return "Accessible"
        }
    }
}

/// Per-theme styling beyond the palette. Kept out of `HUDTheme` so the palette stays a plain Codable value.
public struct ThemeStyle: Hashable, Sendable {
    public var ring: StatusRingStyle
    /// Hairline width for panels and cards, in points.
    public var borderWidth: Double
    public var uppercaseLabels: Bool
    public var family: ThemeFamily
    public var brandTitle: String
    /// Sound pack the theme suggests when the user picks "Match theme".
    public var soundPack: SoundPack

    public init(ring: StatusRingStyle, borderWidth: Double, uppercaseLabels: Bool, family: ThemeFamily,
                brandTitle: String, soundPack: SoundPack) {
        self.ring = ring; self.borderWidth = borderWidth; self.uppercaseLabels = uppercaseLabels
        self.family = family; self.brandTitle = brandTitle; self.soundPack = soundPack
    }
}

extension HUDTheme {
    public var style: ThemeStyle {
        switch id {
        case "contrast", "contrast-light":
            return ThemeStyle(ring: .plain, borderWidth: 1, uppercaseLabels: false, family: .accessible,
                              brandTitle: "Droid HUD", soundPack: .glass)
        case _ where HUDTheme.palettes.contains { $0.id == id }:
            return ThemeStyle(ring: .arc, borderWidth: 0.5, uppercaseLabels: true, family: .palettes,
                              brandTitle: "DROID HUD", soundPack: .factory)
        default:
            return ThemeStyle(ring: .arc, borderWidth: 0.5, uppercaseLabels: true, family: .factory,
                              brandTitle: "DROID HUD", soundPack: .factory)
        }
    }

    /// Themes grouped for pickers, in `all` order within each family.
    public static var byFamily: [ThemeGroup] {
        ThemeFamily.allCases.compactMap { f in
            let list = all.filter { $0.style.family == f }
            return list.isEmpty ? nil : ThemeGroup(family: f, themes: list)
        }
    }
}
