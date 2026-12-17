import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Air-traffic-control scope maths for the Air Traffic HUD mode.
///
/// Scope coordinates are unit coordinates with the airfield at the origin, x to the east and
/// y pointing *down* (screen convention), so a point at bearing `b` and range `r` sits at
/// `(sin b * r, -cos b * r)`. Bearings and headings are radians clockwise from north.
/// Everything here is a pure function of its inputs and a time value, so the view can redraw
/// any frame without keeping simulation state.
public enum AirTrafficLayout {

    public enum Status: String, CaseIterable, Sendable { case working, waiting, idle, error, done }

    public struct Flight: Equatable, Sendable {
        public var id: String
        public var title: String
        public var status: Status
        public var startedAt: Date?
        public var lastActivity: Date?
        public var progress: Double?

        public init(id: String, title: String, status: Status, startedAt: Date? = nil,
                    lastActivity: Date? = nil, progress: Double? = nil) {
            self.id = id; self.title = title; self.status = status
            self.startedAt = startedAt; self.lastActivity = lastActivity; self.progress = progress
        }
    }

    public enum Phase: String, Sendable { case enroute, approach, final, holding, emergency, parked, landed }

    public struct Track: Equatable, Sendable {
        public let id: String
        public let callsign: String
        public let status: Status
        public let phase: Phase
        /// 0 = on the field, 1 = scope edge.
        public let range: Double
        public let bearing: Double
        public let heading: Double
        public let position: CGPoint
        /// Past positions, newest first (ATC "history dots").
        public let history: [CGPoint]
        /// Hundreds of feet.
        public let flightLevel: Int
        /// Knots.
        public let groundSpeed: Int
        public let squawk: String
        /// -1 descending, 0 level, 1 climbing.
        public let vertical: Int
        /// Landed aircraft beyond the apron's capacity are counted but not drawn.
        public let onScope: Bool
        public let progress: Double
    }

    // MARK: Constants

    /// Aircraft approach from the east and land westbound on runway 27.
    public static let finalBearing: Double = .pi / 2
    public static let runwayHalfLength: Double = 0.08
    public static let apronCapacity = 8
    public static let historyCount = 5
    public static let historyInterval: Double = 3
    static let minAirborneRange = 0.12
    static let unitsPerKnotSecond = 0.00004
    static let rolloutSeconds: Double = 180

    // MARK: Identity

    /// FNV-1a; stable across launches and platforms (unlike `Hasher`).
    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }

    /// A data-tag callsign from the droid title: uppercase words joined by "-", no longer than `maxLength`.
    public static func callsign(title: String, id: String, maxLength: Int = 10) -> String {
        let words = title.uppercased()
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map(String.init)
        guard let first = words.first else {
            return "N" + String(format: "%04d", Int(stableHash(id) % 10_000))
        }
        var out = String(first.prefix(maxLength))
        for w in words.dropFirst() {
            if out.count + 1 + w.count > maxLength { break }
            out += "-" + w
        }
        return out
    }

    public static func baseBearing(id: String) -> Double {
        Double(stableHash(id) % 3600) / 3600 * 2 * .pi
    }

    /// Four-digit octal transponder code. Emergencies squawk 7700; droids that need you squawk 7600
    /// (radio contact lost: the controller has to call them).
    public static func squawk(id: String, status: Status) -> String {
        switch status {
        case .error: return "7700"
        case .waiting: return "7600"
        default:
            var h = stableHash(id + "#sq")
            var digits = ""
            for i in 0..<4 {
                let d = i == 0 ? Int(h % 7) : Int(h % 8)  // never leads with 7: those codes are reserved
                digits += String(d); h /= 8
            }
            return digits
        }
    }

    // MARK: Flight parameters

    public static func estimatedProgress(_ f: Flight, now: Date) -> Double {
        if f.status == .done { return 1 }
        if let p = f.progress, p.isFinite { return min(max(p, 0), 1) }
        guard let start = f.startedAt else { return 0.3 }
        let age = max(0, now.timeIntervalSince(start))
        return 0.9 * (1 - exp(-age / 2700))
    }

    public static func range(progress: Double) -> Double {
        let p = min(max(progress, 0), 1)
        return minAirborneRange + (0.95 - minAirborneRange) * (1 - p)
    }

    public static func flightLevel(range: Double) -> Int {
        max(10, Int((range * 35).rounded()) * 10)
    }

    public static func groundSpeed(_ f: Flight, now: Date) -> Int {
        switch f.status {
        case .done, .idle: return 0
        case .waiting: return 210
        case .error: return 180
        case .working:
            let since = f.lastActivity.map { max(0, now.timeIntervalSince($0)) } ?? 600
            return Int((140 + 340 * exp(-since / 300)).rounded())
        }
    }

    // MARK: Geometry helpers

    public static func point(bearing: Double, range: Double) -> CGPoint {
        CGPoint(x: sin(bearing) * range, y: -cos(bearing) * range)
    }

    public static func normalizedAngle(_ a: Double) -> Double {
        let t = a.truncatingRemainder(dividingBy: 2 * .pi)
        return t < 0 ? t + 2 * .pi : t
    }

    /// Interpolates along the shorter arc.
    public static func lerpAngle(_ a: Double, _ b: Double, _ t: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d < -.pi { d += 2 * .pi }
        return normalizedAngle(a + d * t)
    }

    static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// How far an inbound aircraft has turned onto the final approach course (0...1).
    public static func finalBlend(range: Double) -> Double { smoothstep(0.32, 0.14, range) }

    // MARK: Tracks

    /// Tracks for every flight at time `t` (seconds; pass a constant to freeze motion).
    /// Ordered by controller priority: emergencies, then holds, then inbound by range, idle, landed.
    public static func tracks(_ flights: [Flight], now: Date, t: Double) -> [Track] {
        let landedOrder = flights.filter { $0.status == .done }
            .sorted { ($0.lastActivity ?? .distantPast) > ($1.lastActivity ?? .distantPast) }
            .map(\.id)
        var apronIndex: [String: Int] = [:]
        for (i, id) in landedOrder.enumerated() { apronIndex[id] = i }
        let all = flights.map { track($0, now: now, t: t, landedIndex: apronIndex[$0.id] ?? 0) }
        return all.sorted { a, b in
            let pa = priority(a.status), pb = priority(b.status)
            if pa != pb { return pa < pb }
            if a.range != b.range { return a.range < b.range }
            return a.id < b.id
        }
    }

    public static func priority(_ s: Status) -> Int {
        switch s { case .error: 0; case .waiting: 1; case .working: 2; case .idle: 3; case .done: 4 }
    }

    public static func track(_ f: Flight, now: Date, t: Double, landedIndex: Int = 0) -> Track {
        let h = stableHash(f.id)
        let b0 = baseBearing(id: f.id)
        let dir: Double = h & 1 == 0 ? 1 : -1
        let phaseOffset = Double((h >> 8) % 1000) / 1000 * 2 * .pi
        let progress = estimatedProgress(f, now: now)
        let r = f.status == .done ? 0 : range(progress: progress)
        let gs = groundSpeed(f, now: now)
        let fl = f.status == .done ? 0 : flightLevel(range: r)
        let callsign = callsign(title: f.title, id: f.id)
        let sq = squawk(id: f.id, status: f.status)

        func make(_ phase: Phase, bearing: Double, heading: Double, position: CGPoint, history: [CGPoint],
                  vertical: Int, onScope: Bool = true, range: Double? = nil) -> Track {
            Track(id: f.id, callsign: callsign, status: f.status, phase: phase, range: range ?? r,
                  bearing: normalizedAngle(bearing), heading: normalizedAngle(heading), position: position,
                  history: history, flightLevel: fl, groundSpeed: gs, squawk: sq, vertical: vertical,
                  onScope: onScope, progress: progress)
        }

        switch f.status {
        case .working:
            let speed = Double(gs) * unitsPerKnotSecond
            func state(_ time: Double, range rr: Double) -> (b: Double, hd: Double, p: CGPoint) {
                let w = finalBlend(range: rr)
                let orbit = b0 + dir * speed * (1 - w) * time / rr
                let b = lerpAngle(orbit, finalBearing, w)
                let hd = lerpAngle(orbit + dir * (.pi / 2 + 0.35), finalBearing + .pi, w)
                return (b, hd, point(bearing: b, range: rr))
            }
            let now0 = state(t, range: r)
            let history = (1...historyCount).map { k -> CGPoint in
                let dt = Double(k) * historyInterval
                return state(t - dt, range: min(1, r + speed * dt * 0.35)).p
            }
            let w = finalBlend(range: r)
            let phase: Phase = w > 0.5 ? .final : (r < 0.45 ? .approach : .enroute)
            let recent = f.lastActivity.map { now.timeIntervalSince($0) < 120 } ?? false
            return make(phase, bearing: now0.b, heading: now0.hd, position: now0.p, history: history,
                        vertical: recent ? -1 : 0)

        case .waiting, .error:
            // Holding racetrack (waiting) or a tight emergency orbit (error) around a fixed fix.
            let fix = point(bearing: b0, range: r)
            let along = b0 + .pi / 2
            let (a, bAxis, period): (Double, Double, Double) = f.status == .waiting ? (0.045, 0.018, 40) : (0.022, 0.022, 20)
            func pos(_ time: Double) -> (CGPoint, Double) {
                let phi = dir * 2 * .pi * time / period + phaseOffset
                let ex = cos(phi) * a, ey = sin(phi) * bAxis
                let ux = sin(along), uy = -cos(along)       // major axis
                let vx = -uy, vy = ux                       // minor axis
                let p = CGPoint(x: fix.x + ux * ex + vx * ey, y: fix.y + uy * ex + vy * ey)
                let dx = dir * (-sin(phi) * a * ux + cos(phi) * bAxis * vx)
                let dy = dir * (-sin(phi) * a * uy + cos(phi) * bAxis * vy)
                return (p, atan2(dx, -dy))
            }
            let (p, hd) = pos(t)
            let history = (1...historyCount).map { pos(t - Double($0) * historyInterval).0 }
            return make(f.status == .waiting ? .holding : .emergency, bearing: b0, heading: hd, position: p,
                        history: history, vertical: f.status == .error ? -1 : 0)

        case .idle:
            return make(.parked, bearing: b0, heading: b0 + .pi, position: point(bearing: b0, range: r),
                        history: [], vertical: 0)

        case .done:
            let since = f.lastActivity.map { max(0, now.timeIntervalSince($0)) } ?? .infinity
            if landedIndex == 0, since < rolloutSeconds {
                let x = runwayHalfLength - 2 * runwayHalfLength * since / rolloutSeconds
                return make(.landed, bearing: finalBearing, heading: finalBearing + .pi,
                            position: CGPoint(x: x, y: 0), history: [], vertical: 0)
            }
            let slot = landedIndex
            let p = CGPoint(x: -runwayHalfLength + 0.02 * Double(slot % apronCapacity), y: 0.045)
            return make(.landed, bearing: finalBearing, heading: .pi, position: p, history: [], vertical: 0,
                        onScope: slot < apronCapacity)
        }
    }

    // MARK: Data blocks

    /// Full data block lines: callsign, then altitude/vertical/speed or a status word.
    public static func dataBlock(_ t: Track) -> [String] {
        let fl = String(format: "%03d", t.flightLevel)
        let arrow = t.vertical < 0 ? "↓" : (t.vertical > 0 ? "↑" : " ")
        let second: String
        switch t.phase {
        case .landed: second = "LDG"
        case .parked: second = "\(fl)  —"
        case .holding: second = "\(fl) HOLD"
        case .emergency: second = "\(fl) \(t.squawk)"
        default: second = "\(fl)\(arrow) \(String(format: "%02d", t.groundSpeed / 10))"
        }
        return [t.callsign, second]
    }

    /// "ATIS"-style one-line traffic summary.
    public static func atis(_ tracks: [Track], now: Date) -> String {
        let air = tracks.filter { $0.status != .done }.count
        let hold = tracks.filter { $0.status == .waiting }.count
        let emer = tracks.filter { $0.status == .error }.count
        let arr = tracks.filter { $0.status == .done }.count
        var parts = ["INFO \(informationLetter(now))", "\(air) ACFT"]
        if hold > 0 { parts.append("\(hold) HOLD") }
        if emer > 0 { parts.append("\(emer) EMERG") }
        parts.append("\(arr) ARR")
        return parts.joined(separator: " · ")
    }

    public static func informationLetter(_ now: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let hour = cal.component(.hour, from: now)
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return String(letters[hour % letters.count])
    }

    public static func zulu(_ now: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.hour, .minute], from: now)
        return String(format: "%02d%02dZ", c.hour ?? 0, c.minute ?? 0)
    }

    /// Bearing in whole degrees as a three-digit string ("045").
    public static func degrees(_ radians: Double) -> String {
        var d = Int((normalizedAngle(radians) * 180 / .pi).rounded())
        if d == 0 { d = 360 }
        return String(format: "%03d", d)
    }

    // MARK: Tag placement

    /// Places a label rect next to each anchor, trying NE, SE, NW, SW at `gap`, greedily in order,
    /// choosing the slot that overlaps least with earlier labels, other anchors and the outside of `bounds`.
    public static func placeTags(anchors: [CGPoint], sizes: [CGSize], bounds: CGRect,
                                 gap: CGFloat = 6, anchorRadius: CGFloat = 4) -> [CGRect] {
        precondition(anchors.count == sizes.count)
        var placed: [CGRect] = []
        let dots = anchors.map { CGRect(x: $0.x - anchorRadius, y: $0.y - anchorRadius,
                                        width: anchorRadius * 2, height: anchorRadius * 2) }
        for (i, a) in anchors.enumerated() {
            let s = sizes[i]
            let candidates = [
                CGRect(x: a.x + gap, y: a.y - gap - s.height, width: s.width, height: s.height),
                CGRect(x: a.x + gap, y: a.y + gap, width: s.width, height: s.height),
                CGRect(x: a.x - gap - s.width, y: a.y - gap - s.height, width: s.width, height: s.height),
                CGRect(x: a.x - gap - s.width, y: a.y + gap, width: s.width, height: s.height),
            ]
            var best = candidates[0], bestScore = CGFloat.infinity
            for c in candidates {
                var score: CGFloat = 0
                for p in placed { score += area(c.intersection(p)) }
                for (j, d) in dots.enumerated() where j != i { score += area(c.intersection(d)) * 2 }
                score += (area(c) - area(c.intersection(bounds))) * 3
                if score < bestScore - 0.001 { best = c; bestScore = score }
            }
            placed.append(best)
        }
        return placed
    }

    static func area(_ r: CGRect) -> CGFloat { r.isNull || r.isEmpty ? 0 : r.width * r.height }

    /// Like `placeTags`, but anchors must arrive most important first, more slots are tried (sides and
    /// a farther ring), and a tag whose best slot still collides with an earlier tag, another anchor or an obstacle is
    /// hidden (`nil`) rather than drawn over it.
    public static func placeTagsHidingCollisions(anchors: [CGPoint], sizes: [CGSize], bounds: CGRect,
                                                 obstacles: [CGRect] = [], gap: CGFloat = 6,
                                                 anchorRadius: CGFloat = 4) -> [CGRect?] {
        precondition(anchors.count == sizes.count)
        var placed: [CGRect] = []
        var out: [CGRect?] = []
        let dots = anchors.map { CGRect(x: $0.x - anchorRadius, y: $0.y - anchorRadius,
                                        width: anchorRadius * 2, height: anchorRadius * 2) }
        for (i, a) in anchors.enumerated() {
            let s = sizes[i]
            var candidates: [CGRect] = []
            for d in [gap, gap * 2.5] {
                candidates += [
                    CGRect(x: a.x + d, y: a.y - d - s.height, width: s.width, height: s.height),
                    CGRect(x: a.x + d, y: a.y + d, width: s.width, height: s.height),
                    CGRect(x: a.x - d - s.width, y: a.y - d - s.height, width: s.width, height: s.height),
                    CGRect(x: a.x - d - s.width, y: a.y + d, width: s.width, height: s.height),
                    CGRect(x: a.x + d, y: a.y - s.height / 2, width: s.width, height: s.height),
                    CGRect(x: a.x - d - s.width, y: a.y - s.height / 2, width: s.width, height: s.height),
                ]
            }
            var best = candidates[0], bestScore = CGFloat.infinity, bestBlocked = true
            for c in candidates {
                let blocked = placed.contains { $0.intersects(c) } || obstacles.contains { $0.intersects(c) }
                    || dots.indices.contains { $0 != i && dots[$0].intersects(c) }
                var score: CGFloat = 0
                for p in placed { score += area(c.intersection(p)) * 4 }
                for o in obstacles { score += area(c.intersection(o)) * 4 }
                for (j, d) in dots.enumerated() where j != i { score += area(c.intersection(d)) * 2 }
                score += (area(c) - area(c.intersection(bounds))) * 3
                if (!blocked && bestBlocked) || (blocked == bestBlocked && score < bestScore - 0.001) {
                    best = c; bestScore = score; bestBlocked = blocked
                }
            }
            if bestBlocked { out.append(nil) } else { placed.append(best); out.append(best) }
        }
        return out
    }

    /// Index of the nearest point within `radius` of `location`.
    public static func hitTest(_ points: [CGPoint], at location: CGPoint, radius: CGFloat) -> Int? {
        var best: Int?, bestD = radius * radius
        for (i, p) in points.enumerated() {
            let d = (p.x - location.x) * (p.x - location.x) + (p.y - location.y) * (p.y - location.y)
            if d <= bestD { best = i; bestD = d }
        }
        return best
    }

    // MARK: Approach profile (side view used by the strip layout)

    public struct ProfilePoint: Equatable, Sendable {
        public let id: String
        /// 0 = far end of the approach, 1 = runway threshold.
        public let x: Double
        /// 0 = ground, 1 = top of the scale.
        public let y: Double
    }

    /// Side view: inbound traffic rides the glide slope (`y = 1 - x`), holds stack at the left fix,
    /// landed traffic sits on the runway past the threshold.
    public static func profile(_ tracks: [Track]) -> [ProfilePoint] {
        var holdIndex = 0
        var landedIndex = 0
        return tracks.map { t in
            switch t.status {
            case .waiting:
                let level = holdIndex % 4, column = holdIndex / 4
                holdIndex += 1
                return ProfilePoint(id: t.id, x: 0.03 + 0.035 * Double(column), y: 0.82 - 0.2 * Double(level))
            case .done:
                let x = 1.02 + 0.012 * Double(landedIndex % 8)
                landedIndex += 1
                return ProfilePoint(id: t.id, x: min(x, 1.1), y: 0)
            default:
                let span = range(progress: 0) - range(progress: 1)
                let x = 0.12 + 0.85 * (range(progress: 0) - t.range) / span
                let cx = min(max(x, 0.12), 0.97)
                return ProfilePoint(id: t.id, x: cx, y: 1 - cx)
            }
        }
    }
}
