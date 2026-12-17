import Foundation

public enum CelebrationKind: String, Codable, Sendable, CaseIterable {
    /// One droid finished its work.
    case droidFinished
    /// A droid opened a pull request.
    case pullRequest
    /// Every droid is done.
    case allClear
}

public struct Celebration: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: CelebrationKind
    public var sessionId: String?
    public var title: String

    public init(id: UUID = UUID(), kind: CelebrationKind, sessionId: String?, title: String) {
        self.id = id; self.kind = kind; self.sessionId = sessionId; self.title = title
    }
}

public enum CelebrationPolicy {
    /// Celebrations for a batch of events. At most one per session, the biggest one wins.
    public static func celebrations(for events: [HUDEvent], enabled: Bool) -> [Celebration] {
        guard enabled else { return [] }
        var bySession: [String: Celebration] = [:]
        var order: [String] = []
        for e in events {
            let kind: CelebrationKind
            switch e.kind {
            case .sessionFinished: kind = .droidFinished
            case .pullRequestOpened: kind = .pullRequest
            default: continue
            }
            guard let id = e.sessionId else { continue }
            if let existing = bySession[id], existing.kind == .pullRequest { continue }
            if bySession[id] == nil { order.append(id) }
            bySession[id] = Celebration(kind: kind, sessionId: id, title: e.title)
        }
        return order.compactMap { bySession[$0] }
    }

    /// Confetti pieces for a celebration. Reduced motion gets none: the card flashes and the check mark fades in.
    public static func particleCount(_ kind: CelebrationKind, level: MotionLevel) -> Int {
        let base: Int
        switch kind {
        case .droidFinished: base = 36
        case .pullRequest: base = 56
        case .allClear: base = 120
        }
        switch level {
        case .full: return base
        case .subtle: return base / 3
        case .off: return 0
        }
    }

    /// How long a celebration stays on screen.
    public static func duration(_ kind: CelebrationKind, level: MotionLevel) -> Double {
        let base = kind == .allClear ? 3.2 : 1.8
        return level == .off ? 1.2 : base
    }
}

public enum ConfettiShape: Int, Codable, Sendable, CaseIterable { case rect, circle, triangle, streamer }

public struct ConfettiParticle: Hashable, Sendable {
    /// Launch velocity in points per second (y grows downward, as on screen).
    public var vx: Double, vy: Double
    public var spin: Double
    public var size: Double
    public var colorIndex: Int
    public var shape: ConfettiShape
    public var delay: Double
    public var drag: Double
}

public struct ConfettiPose: Hashable, Sendable {
    public var x: Double, y: Double, rotation: Double, opacity: Double, scale: Double
}

/// A deterministic confetti burst from one origin point. The views just sample `pose(_:at:)` each frame.
public struct ConfettiBurst: Sendable {
    public let particles: [ConfettiParticle]
    public let duration: Double
    public static let gravity = 900.0

    /// `spread` is the cone half-angle in radians around straight up; `power` the launch speed.
    public init(seed: UInt64, count: Int, colors: Int, spread: Double = .pi / 2.6, power: Double = 520, duration: Double = 1.8) {
        var rng = VisualRNG(seed: seed)
        self.duration = duration
        particles = (0..<max(0, count)).map { _ in
            let angle = -Double.pi / 2 + (rng.unit() * 2 - 1) * spread
            let speed = power * (0.55 + 0.45 * rng.unit())
            return ConfettiParticle(vx: cos(angle) * speed, vy: sin(angle) * speed, spin: (rng.unit() * 2 - 1) * 720,
                                    size: 4 + rng.unit() * 5, colorIndex: Int(rng.next() % UInt64(max(1, colors))),
                                    shape: ConfettiShape(rawValue: Int(rng.next() % 4)) ?? .rect,
                                    delay: rng.unit() * 0.12, drag: 1.2 + rng.unit() * 1.4)
        }
    }

    /// Where a particle is `t` seconds after launch, relative to the origin; nil before its delay or once faded.
    public func pose(_ p: ConfettiParticle, at t: Double) -> ConfettiPose? {
        let local = t - p.delay
        guard local >= 0, local <= duration else { return nil }
        // Linear drag: v(t) = v0·e^(−kt); gravity pulls toward a terminal velocity of g/k.
        let k = p.drag
        let decay = exp(-k * local)
        let x = p.vx / k * (1 - decay)
        let terminal = Self.gravity / k
        let y = (p.vy - terminal) / k * (1 - decay) + terminal * local
        let fadeStart = duration * 0.6
        let opacity = local < fadeStart ? 1 : max(0, 1 - (local - fadeStart) / (duration - fadeStart))
        let pop = min(1, local / 0.08)
        return ConfettiPose(x: x, y: y, rotation: p.spin * local, opacity: opacity, scale: pop)
    }
}

/// Small, fast, seedable RNG so bursts and synthesized noise are reproducible.
public struct VisualRNG: Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    /// Uniform in 0..<1.
    public mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
