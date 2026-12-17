import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Sonar view: droids are contacts on a forward half-circle (bearing from the
/// workstream, range from time since activity) and traces on a bearing/time waterfall.
public enum SonarLayout {
    /// The forward arc covers relative bearings -arcHalfWidth...+arcHalfWidth degrees.
    public static let arcHalfWidth: Double = 90
    /// Contacts stay a little inside the arc edge so their glyphs aren't clipped.
    static let bearingLimit: Double = 82
    /// Seconds of history per waterfall row.
    public static let rowSeconds: TimeInterval = 30
    /// Seconds between needs-you pings.
    public static let pingPeriod: TimeInterval = 3
    /// Seconds between own-ship active pings sweeping out across the arc.
    public static let wavefrontPeriod: TimeInterval = 8

    public struct Contact: Equatable, Sendable {
        public let id: String
        /// "S01", "S02"…, numbered by start time so a contact keeps its number.
        public let designation: String
        public let status: ModeStatus
        /// Relative bearing in degrees, 0 dead ahead, negative to port.
        public let bearing: Double
        /// 0 (own ship) ... 1 (arc edge).
        public let range: Double
        /// Degrees per waterfall row the trace drifts by.
        public let drift: Double
        /// Waterfall rows since the contact appeared (nil when the start is unknown).
        public let ageRows: Int?
    }

    public struct Trace: Equatable, Sendable {
        public let id: String
        /// Relative bearing in degrees.
        public let bearing: Double
        /// 0...1 trace strength.
        public let strength: Double
        public let status: ModeStatus
    }

    // MARK: Contacts

    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }

    /// 0..<1 from a string, stable across runs.
    static func unit(_ s: String) -> Double { Double(stableHash(s) % 10_000) / 10_000 }

    /// Droids in one workstream share a sector; the id spreads them within it.
    public static func bearing(id: String, group: String?) -> Double {
        let jitter = (unit(id + "#b") - 0.5) * 24
        let base: Double
        if let group { base = (unit("g:" + group) - 0.5) * 2 * 66 } else { base = (unit(id) - 0.5) * 2 * 78 }
        return min(bearingLimit, max(-bearingLimit, base + jitter))
    }

    /// Log scale: activity in the last 10 s sits near own ship, 4 h or more quiet sits at the edge.
    public static func range(age: TimeInterval?) -> Double {
        guard let age else { return 0.9 }
        let lo = 1.0, hi = log10(14_400.0)
        let x = (log10(max(age, 10)) - lo) / (hi - lo)
        return 0.22 + 0.78 * min(1, max(0, x))
    }

    public static func contacts(_ droids: [ModeDroid], now: Date) -> [Contact] {
        let ordered = droids.sorted {
            let a = $0.startedAt ?? .distantPast, b = $1.startedAt ?? .distantPast
            return a == b ? $0.id < $1.id : a < b
        }
        let number = Dictionary(ordered.enumerated().map { ($1.id, $0 + 1) }, uniquingKeysWith: { a, _ in a })
        return droids.map { d in
            let age = (d.lastActivity ?? d.startedAt).map { max(0, now.timeIntervalSince($0)) }
            let rows = d.startedAt.map { Int(max(0, now.timeIntervalSince($0)) / rowSeconds) }
            return Contact(id: d.id, designation: String(format: "S%02d", number[d.id] ?? 0), status: d.status,
                           bearing: bearing(id: d.id, group: d.workstream), range: range(age: age),
                           drift: (unit(d.id + "#d") - 0.5) * 1.2, ageRows: rows)
        }
    }

    /// Contact log order: needs you, then errors, working, idle, done; then by designation.
    public static func log(_ contacts: [Contact]) -> [Contact] {
        contacts.sorted { $0.status.urgency == $1.status.urgency ? $0.designation < $1.designation : $0.status.urgency < $1.status.urgency }
    }

    // MARK: Geometry

    /// Unit-space point for a bearing and range, with own ship at the origin and dead ahead up (-y).
    public static func arcPoint(bearing: Double, range: Double) -> CGPoint {
        let b = bearing * .pi / 180
        return CGPoint(x: sin(b) * range, y: -cos(b) * range)
    }

    /// Relative bearing as a three-digit compass label: -10 is "350".
    public static func bearingLabel(_ deg: Double) -> String {
        let d = Int((deg.rounded()).truncatingRemainder(dividingBy: 360))
        return String(format: "%03d", (d + 360) % 360)
    }

    /// Horizontal position 0...1 of a bearing across the waterfall (port edge 0, starboard edge 1).
    public static func waterfallX(_ bearing: Double) -> Double { (bearing + arcHalfWidth) / (2 * arcHalfWidth) }

    /// Expanding-ring phase 0..<1 for a needs-you contact, offset per id so pings don't pulse in step.
    public static func pingPhase(id: String, t: Double) -> Double {
        let p = (t / pingPeriod + unit(id + "#p")).truncatingRemainder(dividingBy: 1)
        return p < 0 ? p + 1 : p
    }

    /// Own-ship active ping wavefront 0..<1.
    public static func wavefront(t: Double) -> Double {
        let p = (t / wavefrontPeriod).truncatingRemainder(dividingBy: 1)
        return p < 0 ? p + 1 : p
    }

    // MARK: Waterfall

    /// Deterministic 0..<1 noise for a pair of integers.
    public static func noise(_ a: Int, _ b: Int) -> Double {
        var h = UInt64(bitPattern: Int64(a)) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(bitPattern: Int64(b)) &* 0xC2B2_AE3D_27D4_EB4F
        h ^= h >> 29; h = h &* 0xBF58_476D_1CE4_E5B9; h ^= h >> 32
        return Double(h % 10_000) / 10_000
    }

    /// Waterfall rows, newest first. `tick` advances once per row period so the picture scrolls down.
    /// A contact has no trace in rows older than its start.
    public static func waterfall(_ contacts: [Contact], rows: Int, tick: Int) -> [[Trace]] {
        (0..<max(rows, 0)).map { k in
            contacts.compactMap { c in
                if let age = c.ageRows, k > age { return nil }
                let n = noise(Int(truncatingIfNeeded: stableHash(c.id) % 100_000), tick - k)
                let strength: Double
                switch c.status {
                case .waiting: strength = 1
                case .error: strength = 0.8
                case .working: strength = 0.45 + 0.4 * n
                case .idle: strength = 0.2 + 0.1 * n
                case .done: strength = 0.1
                }
                let b = min(arcHalfWidth - 2, max(-arcHalfWidth + 2, c.bearing - c.drift * Double(k)))
                return Trace(id: c.id, bearing: b, strength: strength, status: c.status)
            }
        }
    }

    /// Index of the nearest point within `radius` of `location`.
    public static func hitTest(_ points: [CGPoint], at location: CGPoint, radius: CGFloat) -> Int? {
        var best: Int?, bestD = Double(radius)
        for (i, p) in points.enumerated() {
            let d = Double(hypot(p.x - location.x, p.y - location.y))
            if d <= bestD { best = i; bestD = d }
        }
        return best
    }
}
