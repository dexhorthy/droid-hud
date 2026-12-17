import Foundation

/// What sits behind the HUD's content.
public enum ThemeBackdrop: String, Codable, Sendable, CaseIterable {
    /// Frosted window material tinted with the theme background.
    case glass
    /// Opaque theme background.
    case solid
    /// Phosphor scanlines with a slow refresh bar.
    case scanlines
    /// Scanlines plus vignette, flicker and a faint RGB fringe.
    case crt
    /// A perspective grid floor that scrolls toward the viewer.
    case grid
}

/// How the status ring around a droid's dot draws its "working" motion.
public enum StatusRingStyle: String, Codable, Sendable, CaseIterable {
    /// A sweeping arc (default).
    case arc
    /// Segmented ticks, like a radar or HUD reticle.
    case ticks
    /// A small satellite dot orbiting the status dot.
    case orbit
    /// No ring; the dot alone (used by the high-contrast themes).
    case plain
}

public struct ThemeGroup: Hashable, Sendable, Identifiable {
    public var family: ThemeFamily
    public var themes: [HUDTheme]
    public var id: String { family.rawValue }
}

public enum ThemeFamily: String, Sendable, CaseIterable {
    case factory, standard, retro, accessible, light

    public var label: String {
        switch self {
        case .factory: return "Factory"
        case .standard: return "Standard"
        case .retro: return "Retro and sci-fi"
        case .accessible: return "Accessible"
        case .light: return "Light"
        }
    }
}

/// Per-theme styling beyond the palette. Kept out of `HUDTheme` so the palette stays a plain Codable value.
public struct ThemeStyle: Hashable, Sendable {
    public var backdrop: ThemeBackdrop
    public var ring: StatusRingStyle
    /// 0 (none) to 1 (full neon).
    public var glowStrength: Double
    public var borderWidth: Double
    public var uppercaseLabels: Bool
    public var family: ThemeFamily
    public var brandTitle: String
    /// Sound pack the theme suggests when the user picks "Match theme".
    public var soundPack: SoundPack

    public init(backdrop: ThemeBackdrop, ring: StatusRingStyle, glowStrength: Double, borderWidth: Double,
                uppercaseLabels: Bool, family: ThemeFamily, brandTitle: String, soundPack: SoundPack) {
        self.backdrop = backdrop; self.ring = ring; self.glowStrength = glowStrength; self.borderWidth = borderWidth
        self.uppercaseLabels = uppercaseLabels; self.family = family; self.brandTitle = brandTitle; self.soundPack = soundPack
    }
}

extension HUDTheme {
    public var style: ThemeStyle {
        switch id {
        case "glass":
            return ThemeStyle(backdrop: .glass, ring: .arc, glowStrength: 0, borderWidth: 0.5, uppercaseLabels: false,
                              family: .standard, brandTitle: "Droid HUD", soundPack: .glass)
        case "phosphor", "amber":
            return ThemeStyle(backdrop: .scanlines, ring: .ticks, glowStrength: 0.8, borderWidth: 1, uppercaseLabels: true,
                              family: .retro, brandTitle: "◢◤ DROID HUD", soundPack: .arcade)
        case "crt":
            return ThemeStyle(backdrop: .crt, ring: .ticks, glowStrength: 1, borderWidth: 1, uppercaseLabels: true,
                              family: .retro, brandTitle: "▚ DROID//HUD", soundPack: .holo)
        case "tron":
            return ThemeStyle(backdrop: .grid, ring: .orbit, glowStrength: 0.9, borderWidth: 1.5, uppercaseLabels: true,
                              family: .retro, brandTitle: "DROID ▸ GRID", soundPack: .grid)
        case "synthwave":
            return ThemeStyle(backdrop: .grid, ring: .arc, glowStrength: 0.8, borderWidth: 1, uppercaseLabels: false,
                              family: .retro, brandTitle: "Droid HUD", soundPack: .grid)
        case "contrast", "contrast-light":
            return ThemeStyle(backdrop: .solid, ring: .plain, glowStrength: 0, borderWidth: 2, uppercaseLabels: false,
                              family: .accessible, brandTitle: "Droid HUD", soundPack: .glass)
        case "paper", "daylight":
            return ThemeStyle(backdrop: id == "daylight" ? .glass : .solid, ring: .arc, glowStrength: 0, borderWidth: 1,
                              uppercaseLabels: false, family: .light, brandTitle: "Droid HUD", soundPack: .glass)
        case "factory", "factory-light":
            return ThemeStyle(backdrop: .solid, ring: .arc, glowStrength: 0, borderWidth: 1, uppercaseLabels: true,
                              family: .factory, brandTitle: "DROID HUD", soundPack: .factory)
        default:
            return ThemeStyle(backdrop: .glass, ring: .arc, glowStrength: 0, borderWidth: 1, uppercaseLabels: false,
                              family: .standard, brandTitle: "Droid HUD", soundPack: .holo)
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
