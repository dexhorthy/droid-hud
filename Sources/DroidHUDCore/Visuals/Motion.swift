import Foundation

/// How much the HUD moves. `.off` still allows crossfades, which Apple's Reduce Motion guidance permits.
public enum MotionLevel: String, Codable, CaseIterable, Sendable, Identifiable {
    case full, subtle, off
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .full: return "Full"
        case .subtle: return "Subtle"
        case .off: return "Off (crossfades only)"
        }
    }
}

/// The repeating animation a status indicator plays for one droid state.
public struct StatusMotion: Hashable, Sendable {
    /// An expanding, fading ring (needs you).
    public var ripple: Bool
    /// The ring rotates or sweeps (working).
    public var spin: Bool
    /// The dot's opacity breathes gently.
    public var breathe: Bool
    /// Seconds per cycle.
    public var period: Double
    /// How far the ripple grows, as a multiple of the dot size.
    public var rippleScale: Double

    public static let still = StatusMotion(ripple: false, spin: false, breathe: false, period: 0, rippleScale: 1)
    public var isAnimated: Bool { ripple || spin || breathe }
}

public enum MotionSpec {
    public static func effectiveLevel(_ setting: MotionLevel, systemReduceMotion: Bool, followSystem: Bool = true) -> MotionLevel {
        followSystem && systemReduceMotion ? .off : setting
    }

    /// Only a working droid loops: a 1pt arc turning once every 2.8s. "Needs you" plays one ripple when a
    /// droid enters the state (drawn by the view) and then holds a still ring; nothing pulses or breathes.
    public static func status(_ state: DroidState, level: MotionLevel) -> StatusMotion {
        guard level != .off else { return .still }
        switch state {
        case .running:
            return StatusMotion(ripple: false, spin: true, breathe: false, period: level == .subtle ? 4 : 2.8, rippleScale: 1)
        case .needsInput, .queued, .idle, .archived:
            return .still
        }
    }

    /// Spring parameters for card moves and matched-geometry transitions.
    public static func transition(_ level: MotionLevel) -> (response: Double, damping: Double) {
        switch level {
        case .full: return (0.42, 0.78)
        case .subtle: return (0.3, 0.95)
        case .off: return (0.2, 1)
        }
    }
}
