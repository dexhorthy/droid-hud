import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Weather HUD mode: each workstream is a pressure system on a synoptic chart.
/// Droids that need you or failed pull a system's pressure down (a low, L); quiet and finished
/// droids push it up (a high, H). Droids are station marks around the system's centre.
public enum WeatherLayout {
    public static let standard = 1013
    public static let noWorkstreamName = "Unassigned"
    /// Space between two isobars, in points.
    public static let isobarSpacing = 5.0
    /// Clear zone around the centre letter, in points.
    public static let centreClear = 11.0

    public enum Condition: String, CaseIterable, Sendable {
        case storm, squalls, fair, calm, clear

        public var label: String {
            switch self {
            case .storm: return "STORM"
            case .squalls: return "SQUALLS"
            case .fair: return "FAIR"
            case .calm: return "CALM"
            case .clear: return "CLEAR"
            }
        }
    }

    public struct System: Equatable, Identifiable, Sendable {
        /// The workstream name, or `noWorkstreamName`.
        public let id: String
        public let isUnassigned: Bool
        public let name: String
        /// Most urgent first, then by id.
        public let droidIDs: [String]
        /// Hectopascals, 960...1040.
        public let pressure: Int
        public let waiting: Int
        public let errors: Int
        public let working: Int
        public let condition: Condition

        public var isLow: Bool { pressure < WeatherLayout.standard }
        public var letter: String { isLow ? "L" : "H" }
        /// Rings drawn around the stations: deeper lows and stronger highs get more, 1...5.
        public var isobars: Int { 1 + min(4, abs(pressure - WeatherLayout.standard) / 6) }
    }

    /// Pressure from status counts, clamped to 960...1040 hPa. Any droid that needs you or failed
    /// makes the system a low however many calm droids share it; otherwise calm droids build a high.
    public static func pressure(waiting: Int, errors: Int, working: Int, idle: Int, done: Int) -> Int {
        let trouble = 8 * waiting + 6 * errors
        if trouble > 0 { return max(standard - trouble, 960) }
        return min(standard + 2 * done + idle + working, 1040)
    }

    public static func condition(_ statuses: [ModeStatus]) -> Condition {
        if statuses.contains(.waiting) { return .storm }
        if statuses.contains(.error) { return .squalls }
        if statuses.contains(.working) { return .fair }
        if statuses.contains(.idle) { return .calm }
        return .clear
    }

    static func key(_ workstream: String?) -> String {
        let t = workstream?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? noWorkstreamName : t
    }

    /// One system per workstream. Lows first (deepest first), then highs (weakest first);
    /// "Unassigned" sorts by pressure like any other.
    public static func systems(for droids: [ModeDroid]) -> [System] {
        var groups: [String: [ModeDroid]] = [:]
        for d in droids { groups[key(d.workstream), default: []].append(d) }
        var out: [System] = []
        for (name, ds) in groups {
            let sorted = ds.sorted { $0.status.urgency != $1.status.urgency ? $0.status.urgency < $1.status.urgency : $0.id < $1.id }
            func n(_ s: ModeStatus) -> Int { ds.filter { $0.status == s }.count }
            let p: Int = pressure(waiting: n(.waiting), errors: n(.error), working: n(.working), idle: n(.idle), done: n(.done))
            out.append(System(id: name, isUnassigned: name == noWorkstreamName, name: name, droidIDs: sorted.map(\.id),
                              pressure: p, waiting: n(.waiting), errors: n(.error), working: n(.working),
                              condition: condition(ds.map(\.status))))
        }
        return out.sorted { a, b in
            if a.pressure != b.pressure { return a.pressure < b.pressure }
            if a.droidIDs.count != b.droidIDs.count { return a.droidIDs.count > b.droidIDs.count }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// Lowest pressure on the chart, nil when empty.
    public static func lowest(_ systems: [System]) -> System? { systems.min { $0.pressure < $1.pressure } }

    // MARK: Geometry

    /// Radius the station marks of `count` droids need at `pitch`.
    public static func stationRadius(count: Int, pitch: Double) -> Double {
        guard count > 0 else { return centreClear }
        return stationOffset(index: count - 1, pitch: pitch) + pitch / 2
    }

    static func stationOffset(index k: Int, pitch: Double) -> Double {
        let step = 0.62 * pitch
        let k0 = pow(centreClear / step, 2)
        return step * (Double(k) + k0).squareRoot()
    }

    /// Station marks on a sunflower spiral that starts outside the centre letter.
    public static func stations(count: Int, center: CGPoint, pitch: Double) -> [CGPoint] {
        let golden = Double.pi * (3 - 5.0.squareRoot())
        return (0..<max(count, 0)).map { k in
            let r = stationOffset(index: k, pitch: pitch)
            let a = Double(k) * golden - .pi / 2
            return CGPoint(x: Double(center.x) + r * cos(a), y: Double(center.y) + r * sin(a))
        }
    }

    /// Outer radius of a whole system: stations, a gap, then its isobars.
    public static func outerRadius(_ s: System, pitch: Double, spacing: Double = isobarSpacing) -> Double {
        stationRadius(count: s.droidIDs.count, pitch: pitch) + 4 + Double(s.isobars) * spacing
    }

    public struct Placed: Equatable, Sendable {
        public let system: System
        public let center: CGPoint
        public let radius: Double
        public let stations: [CGPoint]
        /// Space between this system's isobars.
        public let spacing: Double
    }

    public struct Chart: Equatable, Sendable {
        public let systems: [Placed]
        public let pitch: Double
    }

    /// Lays systems out in `rect` with the largest station pitch in `pitchRange` that fits without overlap.
    /// If nothing fits at the smallest pitch, systems keep that pitch and may overlap, clamped inside `rect`.
    /// Crowded charts first tighten the isobars (down to `minSpacing`), then fall back to overlap.
    public static func chart(_ systems: [System], in rect: CGRect, pitchRange: ClosedRange<Double> = 6...16,
                             minSpacing: Double = 2.5) -> Chart {
        guard !systems.isEmpty, rect.width > 0, rect.height > 0 else { return Chart(systems: [], pitch: pitchRange.lowerBound) }
        var lo = pitchRange.lowerBound, hi = pitchRange.upperBound
        if let top = pack(systems, in: rect, pitch: hi, spacing: isobarSpacing) { return finish(systems, top, pitch: hi, spacing: isobarSpacing) }
        guard var best = pack(systems, in: rect, pitch: lo, spacing: isobarSpacing) else {
            if let tight = pack(systems, in: rect, pitch: lo, spacing: minSpacing) {
                return finish(systems, tight, pitch: lo, spacing: minSpacing)
            }
            return finish(systems, forced(systems, in: rect, pitch: lo), pitch: lo, spacing: minSpacing)
        }
        for _ in 0..<12 {
            let mid = (lo + hi) / 2
            if let c = pack(systems, in: rect, pitch: mid, spacing: isobarSpacing) { best = c; lo = mid } else { hi = mid }
        }
        return finish(systems, best, pitch: lo, spacing: isobarSpacing)
    }

    static func finish(_ systems: [System], _ centers: [CGPoint], pitch: Double, spacing: Double) -> Chart {
        Chart(systems: zip(systems, centers).map { s, c in
            Placed(system: s, center: c, radius: outerRadius(s, pitch: pitch, spacing: spacing),
                   stations: stations(count: s.droidIDs.count, center: c, pitch: pitch), spacing: spacing)
        }, pitch: pitch)
    }

    /// Greedy placement of the biggest systems first, each at the first free spot on a spiral
    /// out from the middle of `rect`. Nil when one doesn't fit.
    static func pack(_ systems: [System], in rect: CGRect, pitch: Double, spacing: Double) -> [CGPoint]? {
        let radii = systems.map { outerRadius($0, pitch: pitch, spacing: spacing) }
        let order = radii.indices.sorted { radii[$0] != radii[$1] ? radii[$0] > radii[$1] : $0 < $1 }
        let mid = CGPoint(x: rect.midX, y: rect.midY)
        let aspect = Double(rect.width / max(rect.height, 1))
        let reach = Double(max(rect.width, rect.height))
        var centers = Array(repeating: CGPoint.zero, count: systems.count)
        var placed: [Int] = []
        for i in order {
            let r = radii[i]
            guard 2 * r <= Double(rect.width), 2 * r <= Double(rect.height) else { return nil }
            var found: CGPoint?
            var t = 0.0
            while t * 2 < reach {
                let a = t * 0.35
                let p = CGPoint(x: Double(mid.x) + t * cos(a) * max(aspect, 1), y: Double(mid.y) + t * sin(a) / max(1 / aspect, 1))
                let fits = Double(p.x) - r >= Double(rect.minX) && Double(p.x) + r <= Double(rect.maxX)
                    && Double(p.y) - r >= Double(rect.minY) && Double(p.y) + r <= Double(rect.maxY)
                    && placed.allSatisfy { j in
                        hypot(Double(p.x - centers[j].x), Double(p.y - centers[j].y)) >= r + radii[j] + 6
                    }
                if fits { found = p; break }
                t += 1
            }
            guard let f = found else { return nil }
            centers[i] = f
            placed.append(i)
        }
        return centers
    }

    /// Fallback when nothing fits: a grid, each centre clamped inside `rect`.
    static func forced(_ systems: [System], in rect: CGRect, pitch: Double) -> [CGPoint] {
        let n = systems.count
        let cols = max(1, Int((Double(n) * Double(rect.width / max(rect.height, 1))).squareRoot().rounded(.up)))
        let rows = (n + cols - 1) / cols
        let cw = Double(rect.width) / Double(cols), ch = Double(rect.height) / Double(rows)
        return (0..<n).map { i in
            CGPoint(x: Double(rect.minX) + (Double(i % cols) + 0.5) * cw, y: Double(rect.minY) + (Double(i / cols) + 0.5) * ch)
        }
    }

    // MARK: Isobars

    /// Stable 0..<1 value from a string, so a system's isobars keep their shape across refreshes.
    public static func seed(_ s: String) -> Double {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Double(h % 10_000) / 10_000
    }

    /// A closed, gently irregular ring of `points` vertices, never more than 8% off `radius`.
    public static func isobar(center: CGPoint, radius: Double, seed: Double, points: Int = 48) -> [CGPoint] {
        let n = max(points, 8)
        let p1 = seed * 2 * .pi, p2 = seed * 7.3
        return (0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi
            let r = radius * (1 + 0.05 * sin(3 * a + p1) + 0.03 * sin(5 * a + p2))
            return CGPoint(x: Double(center.x) + r * cos(a), y: Double(center.y) + r * sin(a))
        }
    }

    /// Radius of the `index`-th isobar (0 innermost) of a placed system.
    public static func isobarRadius(_ s: Placed, index: Int) -> Double {
        s.radius - Double(s.system.isobars - 1 - index) * s.spacing
    }

    // MARK: Text

    /// "1004 hPa".
    public static func pressureText(_ p: Int) -> String { "\(p) hPa" }

    /// The headline forecast, e.g. "STORM OVER BILLING" or "CLEAR SKIES". A named workstream takes
    /// the headline over the unassigned bucket when both share the worst condition.
    public static func forecast(_ systems: [System]) -> String {
        let named = systems.filter { !$0.isUnassigned }
        func pick(_ hit: (System) -> Bool) -> System? { named.first(where: hit) ?? systems.first(where: hit) }
        guard let worst = pick({ $0.waiting > 0 }) ?? pick({ $0.errors > 0 }) else {
            if systems.isEmpty { return "CLEAR SKIES" }
            return systems.contains { $0.working > 0 } ? "FAIR WEATHER" : "SETTLED"
        }
        let more = systems.filter { $0.condition == worst.condition }.count - 1
        return "\(worst.condition.label) OVER \(worst.name.uppercased())" + (more > 0 ? " +\(more)" : "")
    }
}
