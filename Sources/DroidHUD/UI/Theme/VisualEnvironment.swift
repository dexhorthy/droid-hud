#if os(macOS)
import AppKit
import DroidHUDCore
import SwiftUI

/// Look-and-feel resolved for the current view tree from `VisualSettings` and macOS accessibility options.
struct HUDVisuals: Equatable {
    var motion: MotionLevel = .full
    /// Draw state shapes (diamond, circle, triangle, square) as well as colors.
    var shapes = false
    var backdropEffects = true
    var celebrate = true
}

private struct HUDVisualsKey: EnvironmentKey {
    static let defaultValue = HUDVisuals()
}

extension EnvironmentValues {
    var hudVisuals: HUDVisuals {
        get { self[HUDVisualsKey.self] }
        set { self[HUDVisualsKey.self] = newValue }
    }
}

/// Text size multiplier applied by `ThemeColors.font`. macOS has no system Dynamic Type, so the app scales
/// its own text styles; the store sets this whenever settings change.
enum HUDTextScale {
    // Only written on the main thread when settings change; read during view rendering.
    nonisolated(unsafe) static var current: Double = 1
}

private struct HUDVisualsModifier: ViewModifier {
    @EnvironmentObject var store: HUDStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    func body(content: Content) -> some View {
        let v = store.settings.visuals
        content.environment(\.hudVisuals, HUDVisuals(
            motion: v.effectiveMotion(systemReduceMotion: reduceMotion),
            shapes: v.wantsShapes(systemDifferentiateWithoutColor: differentiateWithoutColor, theme: store.theme),
            backdropEffects: v.backdropEffects,
            celebrate: v.celebrateFinishes
        ))
    }
}

extension View {
    /// Applies the user's motion, shape and effect preferences below this view. Needs `HUDStore` in the environment.
    @MainActor func hudVisuals() -> some View { modifier(HUDVisualsModifier()) }
}

extension HUDStore {
    /// Motion level for code outside SwiftUI (the menu bar icon).
    var effectiveMotion: MotionLevel {
        settings.visuals.effectiveMotion(systemReduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    var soundPack: SoundPack { settings.visuals.effectiveSoundPack(for: theme) }

    var isCelebrating: Bool { !celebrations.isEmpty || allClearFlash }

    /// The theme to draw with: the chosen palette, boosted when "Increase contrast" applies.
    static func resolvedTheme(_ settings: AppSettings) -> HUDTheme {
        settings.visuals.resolve(HUDTheme.named(settings.themeId),
                                 systemIncreaseContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
    }
}

extension Animation {
    /// Spring for card moves and matched-geometry transitions at a motion level.
    static func hud(_ level: MotionLevel) -> Animation {
        let p = MotionSpec.transition(level)
        return level == .off ? .easeInOut(duration: p.response) : .spring(response: p.response, dampingFraction: p.damping)
    }
}
#endif
