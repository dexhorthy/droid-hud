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

    public static func status(_ state: DroidState, level: MotionLevel) -> StatusMotion {
        guard level != .off else { return .still }
        let subtle = level == .subtle
        switch state {
        case .needsInput:
            // Urgent: faster, bigger. Subtle keeps the ripple but slows it down.
            return StatusMotion(ripple: true, spin: false, breathe: !subtle, period: subtle ? 1.6 : 0.95,
                                rippleScale: subtle ? 1.8 : 2.6)
        case .running:
            return StatusMotion(ripple: false, spin: true, breathe: false, period: subtle ? 2.8 : 1.4, rippleScale: 1)
        case .queued:
            return StatusMotion(ripple: false, spin: !subtle, breathe: true, period: 3.2, rippleScale: 1)
        case .idle, .archived:
            return .still
        }
    }

    /// A running ring's sweep at time `t`: rotation in degrees (0..<360) and the arc's start and end as
    /// fractions of the circle. The arc grows and shrinks between 12% and 70% so it reads as "working",
    /// not as a progress value.
    public static func arcSweep(at t: Double, period: Double) -> (rotation: Double, start: Double, end: Double) {
        guard period > 0 else { return (0, 0, 0.25) }
        let phase = (t / period).truncatingRemainder(dividingBy: 1)
        let p = phase < 0 ? phase + 1 : phase
        let rotation = p * 360
        let length = 0.12 + 0.58 * (0.5 - 0.5 * cos(p * 2 * .pi))
        return (rotation, 0, length)
    }

    /// Opacity for a breathing dot at time `t`, between `low` and 1.
    public static func breath(at t: Double, period: Double, low: Double = 0.55) -> Double {
        guard period > 0 else { return 1 }
        return low + (1 - low) * (0.5 + 0.5 * cos(t / period * 2 * .pi))
    }

    /// A ripple at time `t`: scale (1 to `maxScale`) and opacity (fading to 0).
    public static func ripple(at t: Double, period: Double, maxScale: Double) -> (scale: Double, opacity: Double) {
        guard period > 0 else { return (1, 0) }
        let phase = (t / period).truncatingRemainder(dividingBy: 1)
        let p = phase < 0 ? phase + 1 : phase
        let eased = 1 - pow(1 - p, 3)
        return (1 + (maxScale - 1) * eased, 0.75 * (1 - p))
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
