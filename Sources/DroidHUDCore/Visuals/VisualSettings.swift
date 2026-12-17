import Foundation

public enum TextSizePreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case small, standard, large, extraLarge, huge
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .small: return "Small"
        case .standard: return "Standard"
        case .large: return "Large"
        case .extraLarge: return "Extra large"
        case .huge: return "Huge"
        }
    }
    /// Multiplier for fixed point sizes; text styles scale through Dynamic Type sizes instead.
    public var scale: Double {
        switch self {
        case .small: return 0.9
        case .standard: return 1
        case .large: return 1.12
        case .extraLarge: return 1.25
        case .huge: return 1.45
        }
    }
}

public enum ContrastPreference: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Follow macOS "Increase contrast".
    case system, increased, standard
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .system: return "Match system"
        case .increased: return "Always increase"
        case .standard: return "Theme default"
        }
    }
}

/// Look, motion and sound preferences. Decodes settings from older builds by filling in defaults.
public struct VisualSettings: Codable, Hashable, Sendable {
    /// nil means "match the theme's suggested pack".
    public var soundPack: SoundPack? = nil
    public var soundVolume = 0.7
    public var motion = MotionLevel.full
    public var followSystemReduceMotion = true
    public var textSize = TextSizePreference.standard
    public var contrast = ContrastPreference.system
    /// Draw state shapes (diamond, circle, triangle, square) as well as colors.
    public var stateShapes = false
    public var celebrateFinishes = true
    public var animateMenuBarIcon = true
    /// Backdrop effects (scanlines, grid, flicker). Off keeps the palette but drops the effects.
    public var backdropEffects = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VisualSettings()
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: k)).flatMap { $0 } ?? fallback
        }
        soundPack = (try? c.decodeIfPresent(SoundPack.self, forKey: .soundPack)) ?? nil
        soundVolume = min(1, max(0, v(.soundVolume, d.soundVolume)))
        motion = v(.motion, d.motion)
        followSystemReduceMotion = v(.followSystemReduceMotion, d.followSystemReduceMotion)
        textSize = v(.textSize, d.textSize)
        contrast = v(.contrast, d.contrast)
        stateShapes = v(.stateShapes, d.stateShapes)
        celebrateFinishes = v(.celebrateFinishes, d.celebrateFinishes)
        animateMenuBarIcon = v(.animateMenuBarIcon, d.animateMenuBarIcon)
        backdropEffects = v(.backdropEffects, d.backdropEffects)
    }

    public func effectiveMotion(systemReduceMotion: Bool) -> MotionLevel {
        MotionSpec.effectiveLevel(motion, systemReduceMotion: systemReduceMotion, followSystem: followSystemReduceMotion)
    }

    public func wantsIncreasedContrast(system: Bool) -> Bool {
        switch contrast {
        case .system: return system
        case .increased: return true
        case .standard: return false
        }
    }

    public func effectiveSoundPack(for theme: HUDTheme) -> SoundPack { soundPack ?? theme.style.soundPack }

    public func wantsShapes(systemDifferentiateWithoutColor: Bool, theme: HUDTheme) -> Bool {
        stateShapes || systemDifferentiateWithoutColor || theme.style.family == .accessible
    }

    /// The theme the app should draw with after contrast preferences.
    public func resolve(_ theme: HUDTheme, systemIncreaseContrast: Bool) -> HUDTheme {
        wantsIncreasedContrast(system: systemIncreaseContrast) ? theme.increasedContrast() : theme
    }
}
