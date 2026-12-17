import Foundation

/// Whole-window opacity of the floating HUD. Every theme is flat and paints an opaque background,
/// so the HUD is opaque unless the user turns it down in Settings.
public enum HUDOpacity {
    public static let `default` = 1.0
    /// The default before themes went flat. Settings still holding exactly this value never had the
    /// slider moved, so they move to the new default.
    public static let legacyDefault = 0.92
    public static let range: ClosedRange<Double> = 0.35...1.0

    /// The opacity to use for a stored value: nil (never saved) and the untouched old default become
    /// opaque; anything the user picked is kept, clamped to the slider's range.
    public static func migrate(_ stored: Double?) -> Double {
        guard let stored, stored.isFinite else { return `default` }
        if abs(stored - legacyDefault) < 0.000_1 { return `default` }
        return min(max(stored, range.lowerBound), range.upperBound)
    }
}
