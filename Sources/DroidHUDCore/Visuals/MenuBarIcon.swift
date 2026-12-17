import Foundation

/// What the menu bar icon is showing. Each state has its own glyph and motion.
public enum MenuBarIconState: Hashable, Sendable {
    case idle
    case working(Int)
    case needsYou(Int)
    case offline
    case signedOut
    case snoozed
    /// A short sparkle after a droid finishes or everything clears.
    case celebrating

    public var isAnimated: Bool {
        switch self {
        case .working, .needsYou, .celebrating: return true
        case .idle, .offline, .signedOut, .snoozed: return false
        }
    }

    public var accessibilityLabel: String {
        switch self {
        case .idle: return "Droid HUD. All droids idle."
        case .working(let n): return "Droid HUD. \(HUDAccessibility.counterLabel(n, state: .running))."
        case .needsYou(let n): return "Droid HUD. \(HUDAccessibility.counterLabel(n, state: .needsInput))."
        case .offline: return "Droid HUD. Offline."
        case .signedOut: return "Droid HUD. No API key."
        case .snoozed: return "Droid HUD. Notifications snoozed."
        case .celebrating: return "Droid HUD. A droid just finished."
        }
    }
}

/// One rendered frame of the menu bar icon, as numbers the AppKit renderer draws.
public struct MenuBarFrame: Hashable, Sendable {
    /// Angle of the orbiting satellite dot in degrees, nil when there is none.
    public var orbitAngle: Double?
    /// Radius of the halo around the head, 0 for none, as a fraction of the icon size.
    public var halo: Double
    public var haloOpacity: Double
    /// Opacity of the whole glyph.
    public var alpha: Double
    /// Visor brightness, 0 to 1 (the "eye" scanning left to right).
    public var visorOffset: Double
    /// Sparkle rays for the celebrate state, 0 to 1 extension.
    public var sparkle: Double
    /// Draw in the theme's needs-you color instead of as a template image.
    public var tinted: Bool
    public var dashedOutline: Bool
    public var showsZ: Bool
}

public enum MenuBarIcon {
    public static let framesPerSecond = 15.0
    public static let celebrationDuration = 1.6

    public static func state(connection: ConnectionState, needs: Int, running: Int, snoozed: Bool, celebrating: Bool) -> MenuBarIconState {
        switch connection {
        case .noKey, .unauthorized: return .signedOut
        case .offline: return .offline
        default: break
        }
        if needs > 0 { return .needsYou(needs) }
        if celebrating { return .celebrating }
        if snoozed { return .snoozed }
        return running > 0 ? .working(running) : .idle
    }

    /// The frame at `time` seconds. With motion off, animated states hold a still pose that still
    /// differs from idle (a tinted halo for needs-you, a parked satellite for working).
    public static func frame(_ state: MenuBarIconState, time t: Double, motion: MotionLevel) -> MenuBarFrame {
        var f = MenuBarFrame(orbitAngle: nil, halo: 0, haloOpacity: 0, alpha: 1, visorOffset: 0.5, sparkle: 0,
                             tinted: false, dashedOutline: false, showsZ: false)
        let still = motion == .off
        let speed = motion == .subtle ? 0.5 : 1
        switch state {
        case .idle:
            break
        case .working:
            f.orbitAngle = still ? 45 : (t * 300 * speed).truncatingRemainder(dividingBy: 360)
            f.visorOffset = still ? 0.5 : 0.5 + 0.5 * sin(t * 2.4 * speed)
        case .needsYou:
            f.tinted = true
            if still {
                f.halo = 0.42; f.haloOpacity = 0.5
            } else {
                let r = MotionSpec.ripple(at: t, period: motion == .subtle ? 1.6 : 1.0, maxScale: 1.9)
                f.halo = 0.25 * r.scale
                f.haloOpacity = r.opacity
            }
        case .offline:
            f.alpha = 0.45
            f.dashedOutline = true
        case .signedOut:
            f.alpha = 0.45
        case .snoozed:
            f.alpha = 0.7
            f.showsZ = true
        case .celebrating:
            let p = min(1, max(0, t / celebrationDuration))
            f.sparkle = still ? 0.6 : sin(p * .pi)
            f.visorOffset = 0.5
        }
        return f
    }
}
