import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths behind the Orbits HUD mode: a solar system where each droid is a planet.
/// Orbit radius encodes age (log scale), angular speed encodes recent activity, and
/// planet size encodes token usage. Waiting droids decelerate to a stop and ripple once.
public enum OrbitsLayout {
    public enum Phase: String, CaseIterable, Sendable { case working, waiting, idle, error, done }

    public struct Body: Equatable, Sendable {
        public var id: String
        public var phase: Phase
        public var startedAt: Date?
        public var lastActivity: Date?
        public var tokens: Int?

        public init(id: String, phase: Phase, startedAt: Date? = nil, lastActivity: Date? = nil, tokens: Int? = nil) {
            self.id = id
            self.phase = phase
            self.startedAt = startedAt
            self.lastActivity = lastActivity
            self.tokens = tokens
        }
    }

    // MARK: Age → orbit radius

    /// Log-scaled age axis snapped to readable ticks, so orbit radius reads as age.
    public struct AgeScale: Equatable, Sendable {
        public static let ticks: [TimeInterval] = [
            10, 60, 300, 900, 3_600, 10_800, 43_200, 86_400, 259_200, 604_800, 2_592_000,
        ]
        public let lo: TimeInterval
        public let hi: TimeInterval

        public init(lo: TimeInterval, hi: TimeInterval) {
            self.lo = max(1, lo)
            self.hi = max(self.lo * 2, hi)
        }

        /// Fits the axis to the ages present: floors the youngest and ceils the oldest to a tick,
        /// spanning at least one decade so a cluster of similar ages still spreads out.
        public init(ages: [TimeInterval]) {
            let valid = ages.filter { $0.isFinite }.map { max(1, $0) }
            guard let minAge = valid.min(), let maxAge = valid.max() else {
                self.init(lo: 60, hi: 3_600)
                return
            }
            let lo = Self.ticks.last(where: { $0 <= minAge }) ?? max(1, minAge)
            let need = max(maxAge, lo * 10)
            let hi = Self.ticks.first(where: { $0 >= need }) ?? need
            self.init(lo: lo, hi: hi)
        }

        /// 0 at the youngest end of the axis, 1 at the oldest; clamped.
        public func fraction(_ age: TimeInterval) -> Double {
            let a = max(1, age)
            let f = (log(a) - log(lo)) / (log(hi) - log(lo))
            return min(1, max(0, f))
        }

        public var visibleTicks: [TimeInterval] {
            Self.ticks.filter { $0 >= lo && $0 <= hi }
        }
    }

    public static func age(of body: Body, now: Date) -> TimeInterval? {
        guard let start = body.startedAt else { return nil }
        return max(0, now.timeIntervalSince(start))
    }

    public static func scale(for bodies: [Body], now: Date) -> AgeScale {
        AgeScale(ages: bodies.compactMap { age(of: $0, now: now) })
    }

    /// Orbit radius as a fraction of the outer orbit. Droids with no start time sit on the rim.
    public static func orbitFraction(of body: Body, scale: AgeScale, now: Date, inner: Double) -> Double {
        let inner = min(0.9, max(0, inner))
        guard let a = age(of: body, now: now) else { return 1 }
        return inner + (1 - inner) * scale.fraction(a)
    }

    // MARK: Activity → speed

    /// Time constant of the activity decay: a droid silent for this long has ~37% activity.
    public static let activityHalfLife: TimeInterval = 180

    /// 0...1, how recently the droid did something. Only working droids are active.
    public static func activity(of body: Body, now: Date) -> Double {
        guard body.phase == .working else { return 0 }
        guard let last = body.lastActivity else { return 0.5 }
        let quiet = max(0, now.timeIntervalSince(last))
        return exp(-quiet / activityHalfLife)
    }

    /// Slowest working orbit is ~52s per revolution; the busiest ~8s. Never faster than the
    /// design language's 2.8s loop limit.
    public static let workingMinSpeed = 0.12
    public static let workingMaxSpeed = 0.80

    /// Target angular speed in radians per second.
    public static func angularSpeed(of body: Body, now: Date) -> Double {
        switch body.phase {
        case .working: return workingMinSpeed + (workingMaxSpeed - workingMinSpeed) * activity(of: body, now: now)
        case .idle: return 0.03
        case .error: return 0.015
        case .done: return 0.01
        case .waiting: return 0
        }
    }

    // MARK: Tokens → size

    /// 0...1 on a log scale from 1k tokens (0) to 1M tokens (1). Unknown usage is small.
    public static func sizeFraction(tokens: Int?) -> Double {
        guard let t = tokens, t > 0 else { return 0 }
        let f = (log10(Double(t)) - 3) / 3
        return min(1, max(0, f))
    }

    /// Planet radius in points, shrinking a little when the sky is crowded.
    public static func planetRadius(tokens: Int?, minRadius: Double, maxRadius: Double, count: Int) -> Double {
        let crowd = count > 24 ? 0.8 : 1
        return (minRadius + (maxRadius - minRadius) * sizeFraction(tokens: tokens)) * crowd
    }

    // MARK: Deterministic phase

    /// Stable starting angle from the id (FNV-1a), so layouts don't reshuffle between launches.
    public static func phaseOffset(for id: String) -> Double {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in id.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01b3
        }
        return Double(h % 10_000) / 10_000 * 2 * .pi
    }

    // MARK: Projection

    /// The outer orbit in view space. Circular in square-ish frames; flattened into an
    /// edge-on orrery when the frame is wide and short.
    public struct Ellipse: Equatable, Sendable {
        public var center: CGPoint
        public var rx: CGFloat
        public var ry: CGFloat

        public init(center: CGPoint, rx: CGFloat, ry: CGFloat) {
            self.center = center
            self.rx = rx
            self.ry = ry
        }

        /// Angle 0 points right; positive angles go down the screen (towards the viewer when flat).
        public func point(fraction: Double, angle: Double) -> CGPoint {
            CGPoint(x: center.x + rx * CGFloat(fraction * cos(angle)),
                    y: center.y + ry * CGFloat(fraction * sin(angle)))
        }

        public func rect(fraction: Double) -> CGRect {
            let f = CGFloat(fraction)
            return CGRect(x: center.x - rx * f, y: center.y - ry * f, width: 2 * rx * f, height: 2 * ry * f)
        }

        /// True when the orbit plane is seen nearly edge-on, so depth ordering matters.
        public var isEdgeOn: Bool { ry < rx * 0.5 }

        /// -1 (far side, behind the sun) ... 1 (near side).
        public func depth(angle: Double) -> Double { isEdgeOn ? sin(angle) : 0 }
    }

    /// Fits the outer orbit inside `rect`, leaving `inset` on every side for planets and labels.
    public static func ellipse(in rect: CGRect, inset: CGFloat, flatten: Bool) -> Ellipse {
        let w = max(0, rect.width / 2 - inset)
        let h = max(0, rect.height / 2 - inset)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if flatten { return Ellipse(center: center, rx: w, ry: h) }
        let r = min(w, h)
        return Ellipse(center: center, rx: r, ry: r)
    }

    // MARK: Hit testing

    public struct Hit: Equatable, Sendable {
        public var id: String
        public var center: CGPoint
        public var radius: CGFloat
        public init(id: String, center: CGPoint, radius: CGFloat) {
            self.id = id
            self.center = center
            self.radius = radius
        }
    }

    /// The planet under `point`, nearest first, with `slop` points of forgiveness around tiny planets.
    public static func hitTest(_ point: CGPoint, in hits: [Hit], slop: CGFloat = 6) -> String? {
        var best: (id: String, d: CGFloat)?
        for h in hits {
            let d = hypot(h.center.x - point.x, h.center.y - point.y)
            guard d <= h.radius + slop else { continue }
            if best == nil || d < best!.d { best = (h.id, d) }
        }
        return best?.id
    }

    // MARK: Labels

    public static func ageLabel(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 60 { return "\(Int(s))S" }
        if s < 3_600 { return "\(Int(s / 60))M" }
        if s < 86_400 { return "\(Int(s / 3_600))H" }
        if s < 604_800 { return "\(Int(s / 86_400))D" }
        return "\(Int(s / 604_800))W"
    }

    public static func tickLabel(_ seconds: TimeInterval) -> String { ageLabel(seconds) }

    public static func tokenLabel(_ tokens: Int) -> String {
        let t = max(0, tokens)
        if t < 1_000 { return "\(t)" }
        if t < 1_000_000 { return "\(t / 1_000)K" }
        let m = Double(t) / 1_000_000
        return m < 10 ? String(format: "%.1fM", m) : "\(Int(m))M"
    }

    // MARK: Simulation

    /// Integrates each planet's angle over time so speed changes never make a planet jump.
    /// Holds no references to UI; the view advances it once per frame.
    public final class Clock {
        public struct Planet: Equatable {
            public var angle: Double
            public var speed: Double
            public var waitingSince: TimeInterval?
        }

        public struct Target: Equatable {
            public var speed: Double
            public var waiting: Bool
            public init(speed: Double, waiting: Bool) {
                self.speed = speed
                self.waiting = waiting
            }
        }

        /// Longest step integrated at once, so waking from sleep doesn't fling planets around.
        public static let maxStep: TimeInterval = 0.25
        /// Easing rate (1/s) towards a new target speed.
        public static let ease: Double = 3
        /// Faster easing for waiting droids: ~95% stopped after `stopDuration`.
        public static let stopDuration: TimeInterval = 0.6
        /// The single "needs you" ripple, played once the planet has stopped.
        public static let rippleDuration: TimeInterval = 0.6

        public private(set) var planets: [String: Planet] = [:]
        public private(set) var time: TimeInterval?

        public init() {}

        public func advance(to t: TimeInterval, targets: [String: Target]) {
            let dt = time.map { min(Self.maxStep, max(0, t - $0)) } ?? 0
            time = t
            var next: [String: Planet] = [:]
            next.reserveCapacity(targets.count)
            for (id, target) in targets {
                let goal = target.waiting ? 0 : target.speed
                guard var p = planets[id] else {
                    next[id] = Planet(angle: phaseOffset(for: id), speed: goal,
                                      waitingSince: target.waiting ? t : nil)
                    continue
                }
                if target.waiting {
                    if p.waitingSince == nil { p.waitingSince = t }
                } else {
                    p.waitingSince = nil
                }
                let rate = target.waiting ? 3 / Self.stopDuration : Self.ease
                p.speed += (goal - p.speed) * min(1, dt * rate)
                if abs(p.speed - goal) < 0.002 { p.speed = goal }
                p.angle = (p.angle + p.speed * dt).truncatingRemainder(dividingBy: 2 * .pi)
                next[id] = p
            }
            planets = next
        }

        public func angle(of id: String) -> Double {
            planets[id]?.angle ?? phaseOffset(for: id)
        }

        /// 0...1 progress of the one ripple for a waiting planet, or nil outside it.
        public func ripple(of id: String, at t: TimeInterval) -> Double? {
            guard let since = planets[id]?.waitingSince else { return nil }
            let p = (t - since - Self.stopDuration) / Self.rippleDuration
            return (0...1).contains(p) ? p : nil
        }
    }
}
