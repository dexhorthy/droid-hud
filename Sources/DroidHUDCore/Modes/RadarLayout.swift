import Foundation

/// One droid as the radar sees it: where it lives (group) and how long it has been quiet.
public struct RadarContact: Equatable {
    public let id: String
    public let group: String?
    public let lastActivity: Date?
    public let startedAt: Date?

    public init(id: String, group: String?, lastActivity: Date?, startedAt: Date?) {
        self.id = id
        self.group = group
        self.lastActivity = lastActivity
        self.startedAt = startedAt
    }

    /// Seconds since the droid last did anything, falling back to its start time.
    /// `nil` when neither is known.
    public func age(at now: Date) -> TimeInterval? {
        guard let t = lastActivity ?? startedAt else { return nil }
        return max(0, now.timeIntervalSince(t))
    }
}

/// Auto-ranging log scale, like a scope's AUTO: the hub edge is the freshest age on screen and the
/// rim the stalest, each snapped to a round value so the rings keep stable labels between changes.
public struct RadarScale: Equatable {
    /// Ages under this share the hub edge; a just-active droid is never further in than 5s.
    public static let floor: TimeInterval = 5
    /// Round values the hub edge snaps down to. Coarse on purpose: a busy fleet's freshest droid is
    /// always seconds old, and finer steps would re-range the scope every few seconds as it ages.
    static let lowSteps: [TimeInterval] = [5, 60, 15 * 60, 3600, 6 * 3600, 86_400]
    /// Round values the rim snaps up to.
    static let highSteps: [TimeInterval] = [60, 5 * 60, 15 * 60, 30 * 60, 3600, 3 * 3600, 6 * 3600, 12 * 3600,
                                            86_400, 3 * 86_400, 7 * 86_400, 14 * 86_400, 30 * 86_400]
    /// Candidate ring distances; the scale shows the ones inside its range.
    static let ringCandidates: [TimeInterval] = [15, 60, 5 * 60, 15 * 60, 3600, 3 * 3600, 6 * 3600, 86_400,
                                                 3 * 86_400, 7 * 86_400, 14 * 86_400]
    /// Below 1 the log curve is opened up near the hub, so a busy fleet's working droids, seconds to a
    /// few minutes apart, spread over the inner third instead of sharing one ring.
    static let gamma = 0.75
    /// Fraction of the radius kept clear around the centre so fresh blips never sit on the hub.
    public static let innerFraction = 0.12
    /// Ink at the rim relative to the hub; stale contacts recede but stay visible.
    public static let rimInk = 0.5

    /// Age at the hub edge.
    public let minAge: TimeInterval
    /// Age at the rim.
    public let maxAge: TimeInterval

    public init(minAge: TimeInterval = RadarScale.floor, maxAge: TimeInterval) {
        let lo = max(minAge, 1)
        self.minAge = lo
        self.maxAge = max(maxAge, lo * 2)
    }

    /// Fitted to these ages: hub edge at the freshest (floored at `floor`), rim at the stalest.
    public init(fitting ages: [TimeInterval]) {
        let freshest = max(ages.min() ?? Self.floor, Self.floor)
        let lo = Self.lowSteps.last { $0 <= freshest } ?? Self.floor
        let stalest = ages.max() ?? 0
        let hi = Self.highSteps.first { $0 >= stalest && $0 >= lo * 4 } ?? Self.highSteps[Self.highSteps.count - 1]
        self.init(minAge: lo, maxAge: max(hi, lo * 4))
    }

    /// 0 at the centre to 1 at the rim. Unknown or out-of-range ages sit on the rim.
    public func fraction(forAge age: TimeInterval?) -> Double {
        guard let age else { return 1 }
        let a = min(max(age, minAge), maxAge)
        let t = log(a / minAge) / log(maxAge / minAge)
        return Self.innerFraction + (1 - Self.innerFraction) * pow(t, Self.gamma)
    }

    /// Range rings, innermost first, always ending with the rim itself.
    public var rings: [TimeInterval] {
        var kept: [TimeInterval] = []
        // Drop rings too close to the hub or a neighbour to label cleanly.
        for t in Self.ringCandidates where t < maxAge * 0.99 && fraction(forAge: t) > Self.innerFraction + 0.1 {
            if kept.last.map({ fraction(forAge: t) - fraction(forAge: $0) > 0.14 }) ?? true { kept.append(t) }
        }
        if let last = kept.last, fraction(forAge: maxAge) - fraction(forAge: last) < 0.14 { kept.removeLast() }
        return kept + [maxAge]
    }

    /// Partway from `a` to `b` (`t` in 0...1), eased in log space so a range change glides.
    public static func blend(_ a: RadarScale, _ b: RadarScale, t: Double) -> RadarScale {
        let k = min(max(t, 0), 1)
        if k <= 0 { return a }
        if k >= 1 { return b }
        let e = k * k * (3 - 2 * k)
        func mix(_ x: Double, _ y: Double) -> Double { exp(log(x) + (log(y) - log(x)) * e) }
        return RadarScale(minAge: mix(a.minAge, b.minAge), maxAge: mix(a.maxAge, b.maxAge))
    }
    /// Opacity for a blip at `range`: 1 on the hub, falling linearly to `rimInk` at the rim.
    public static func ink(range: Double) -> Double {
        let t = min(max((range - innerFraction) / (1 - innerFraction), 0), 1)
        return 1 - (1 - rimInk) * t
    }

    /// Short mono label for an age: `now`, `45s`, `12m`, `6h`, `3d`.
    public static func label(_ age: TimeInterval) -> String {
        let s = Int(age.rounded())
        if s < 5 { return "now" }
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        return "\(s / 86_400)d"
    }
}

/// A slice of the scope owned by one group (a workstream, or ungrouped droids).
public struct RadarSector: Equatable {
    public let name: String?
    /// Bearings in radians, clockwise from north. `end > start`.
    public let start: Double
    public let end: Double
    public var mid: Double { (start + end) / 2 }
}

/// Where a contact sits on the scope.
public struct RadarPlot: Equatable {
    public let id: String
    /// Radians clockwise from north, in `0..<2π`.
    public let bearing: Double
    /// 0 (centre) ... 1 (rim).
    public let range: Double
    public let age: TimeInterval?
}

public struct RadarPicture: Equatable {
    public let scale: RadarScale
    public let sectors: [RadarSector]
    public let plots: [RadarPlot]
}

/// What the callout under the scope is about.
public enum RadarCallout: Equatable {
    /// `count` droids need you; the callout shows the one that has waited longest.
    case needsYou(count: Int)
    /// Nothing needs you; the callout shows the most recent finish.
    case finished
    /// Nothing needs you and nothing finished; the callout shows the most recently active droid.
    case latest
}

/// A blip label waiting for a place: the blip it names and the label's measured size.
public struct RadarLabelRequest: Equatable {
    public let id: String
    public let anchor: CGPoint
    public let size: CGSize
    /// True when outward (away from the scope's centre) is to the right of the blip.
    public let outwardRight: Bool
    public let forced: Bool
    /// How far this label may sit from its blip, overriding `placeLabels`'s `maxDistance`; lets a
    /// needs-you or error title reach past a crowded hub with a leader rather than be dropped.
    public let reach: CGFloat?

    public init(id: String, anchor: CGPoint, size: CGSize, outwardRight: Bool, forced: Bool = false, reach: CGFloat? = nil) {
        self.id = id; self.anchor = anchor; self.size = size; self.outwardRight = outwardRight; self.forced = forced
        self.reach = reach
    }
}

public struct RadarLabelPlacement: Equatable {
    public let id: String
    public let rect: CGRect
    /// Moved far enough from its blip that a leader line should connect them.
    public let leader: Bool
}

public enum RadarLayout {
    public static let twoPi = Double.pi * 2

    /// Smallest sector, so a one-droid workstream still has room for its blip and name.
    public static let minSector = Double.pi / 6

    /// Sector angles for groups of these sizes: proportional to droid count, but never under
    /// `minSector` (or an equal share, when there are too many groups for that). Sums to 2π
    /// unless every group sits at the minimum.
    public static func sectorWidths(_ counts: [Int]) -> [Double] {
        guard !counts.isEmpty else { return [] }
        let floor = min(minSector, twoPi / Double(counts.count))
        var pinned = Set<Int>()
        while true {
            let free = counts.indices.filter { !pinned.contains($0) }
            let freeAngle = twoPi - Double(pinned.count) * floor
            let freeDroids = free.reduce(0) { $0 + max(counts[$1], 0) }
            let share: (Int) -> Double = { freeDroids > 0 ? freeAngle * Double(max(counts[$0], 0)) / Double(freeDroids) : floor }
            let under = free.filter { share($0) < floor }
            if under.isEmpty { return counts.indices.map { pinned.contains($0) ? floor : share($0) } }
            pinned.formUnion(under)
        }
    }

    /// Lays out every contact. Groups get sectors weighted by how many droids they hold; inside a
    /// sector droids are spread evenly in a stable, id-hashed order, so a droid keeps its
    /// bearing while it ages outward.
    public static func picture(_ contacts: [RadarContact], now: Date, scale: RadarScale? = nil) -> RadarPicture {
        let ages = contacts.compactMap { $0.age(at: now) }
        let scale = scale ?? RadarScale(fitting: ages)
        guard !contacts.isEmpty else { return RadarPicture(scale: scale, sectors: [], plots: []) }

        var groups: [String?: [RadarContact]] = [:]
        for c in contacts { groups[c.group, default: []].append(c) }
        // Named groups alphabetically, ungrouped last.
        let order = groups.keys.sorted { a, b in
            switch (a, b) {
            case let (x?, y?): return x.localizedCaseInsensitiveCompare(y) == .orderedAscending
            case (_?, nil): return true
            default: return false
            }
        }
        let widths = sectorWidths(order.map { groups[$0]!.count })
        var cursor = 0.0
        var sectors: [RadarSector] = []
        var plots: [RadarPlot] = []
        for (name, width) in zip(order, widths) {
            let members = groups[name]!.sorted { (hash($0.id), $0.id) < (hash($1.id), $1.id) }
            let start = cursor
            sectors.append(RadarSector(name: name, start: normalize(start), end: normalize(start) + width))
            // Spaced so no droid sits on a sector boundary.
            let step = width / Double(members.count + 1)
            for (i, c) in members.enumerated() {
                let age = c.age(at: now)
                plots.append(RadarPlot(id: c.id,
                                       bearing: normalize(start + step * Double(i + 1)),
                                       range: scale.fraction(forAge: age),
                                       age: age))
            }
            cursor += width
        }
        return RadarPicture(scale: scale, sectors: sectors, plots: plots)
    }

    /// Ids that carry a title on the scope, in placement order: every droid in `needsYou`, then
    /// every droid in `errors`, then the `nearest` freshest others (smallest range first, ties by id).
    public static func labelled(_ plots: [RadarPlot], needsYou: Set<String>, errors: Set<String> = [],
                                nearest: Int) -> [String] {
        let order: (RadarPlot, RadarPlot) -> Bool = { ($0.range, $0.id) < ($1.range, $1.id) }
        let urgent = plots.filter { needsYou.contains($0.id) }.sorted(by: order)
        let failed = plots.filter { errors.contains($0.id) && !needsYou.contains($0.id) }.sorted(by: order)
        let fresh = plots.filter { !needsYou.contains($0.id) && !errors.contains($0.id) }.sorted(by: order)
        return urgent.map(\.id) + failed.map(\.id) + fresh.prefix(max(0, nearest)).map(\.id)
    }

    /// The droid the callout should show, and why. `nil` when there are no droids.
    public static func callout(_ droids: [ModeDroid], now: Date) -> (id: String, kind: RadarCallout)? {
        func age(_ d: ModeDroid) -> TimeInterval? {
            RadarContact(id: d.id, group: nil, lastActivity: d.lastActivity, startedAt: d.startedAt).age(at: now)
        }
        let waiting = droids.filter { $0.status == .waiting }
        if !waiting.isEmpty {
            // Longest wait first; unknown ages after known ones.
            let pick = waiting.min { (-(age($0) ?? -1), $0.id) < (-(age($1) ?? -1), $1.id) }!
            return (pick.id, .needsYou(count: waiting.count))
        }
        let freshest: ([ModeDroid]) -> ModeDroid? = { ds in
            ds.min { (age($0) ?? .infinity, $0.id) < (age($1) ?? .infinity, $1.id) }
        }
        if let done = freshest(droids.filter { $0.status == .done }) { return (done.id, .finished) }
        return freshest(droids).map { ($0.id, .latest) }
    }

    /// Places blip labels so each one starts at its blip and grows outward, away from the hub:
    /// to the right of blips on the right half and to the left of blips on the left half. When
    /// that spot is taken, the label tries a row above or below, then spots further out along
    /// the blip's own bearing (with a leader). A label never crosses to the other side of the
    /// centre or over the hub, and may not leave `bounds`, overlap a `reserved` rect (rim and ring
    /// labels), another label, or any blip in `obstacles`. A label with nowhere to go is dropped,
    /// unless it is `forced` (the hovered droid), which takes its first outward candidate anyway.
    public static func placeLabels(_ requests: [RadarLabelRequest], reserved: [CGRect], obstacles: [CGPoint],
                                   bounds: CGRect, center: CGPoint, hubRadius: CGFloat,
                                   gap: CGFloat = 7, leaderAfter: CGFloat = 24,
                                   radialStep: CGFloat = 16, radialSteps: Int = 4,
                                   maxDistance: CGFloat = .infinity) -> [RadarLabelPlacement] {
        var taken = reserved
        var out: [RadarLabelPlacement] = []
        let hub = CGRect(x: center.x - hubRadius, y: center.y - hubRadius, width: hubRadius * 2, height: hubRadius * 2)
        for r in requests {
            let w = r.size.width, h = r.size.height, step = h + 3
            let dx = r.anchor.x - center.x, dy = r.anchor.y - center.y
            let len = max(hypot(dx, dy), 0.001)
            let dir = len > 0.5 ? CGPoint(x: dx / len, y: dy / len) : CGPoint(x: r.outwardRight ? 1 : -1, y: 0)
            let limit = r.reach ?? maxDistance
            let steps = r.reach.map { max(radialSteps, Int(($0 / radialStep).rounded(.up))) } ?? radialSteps
            var candidates: [CGRect] = []
            for k in 0...max(0, steps) {
                let q = CGPoint(x: r.anchor.x + dir.x * CGFloat(k) * radialStep, y: r.anchor.y + dir.y * CGFloat(k) * radialStep)
                for row in [0, -step / 2, step / 2, -step, step] {
                    let x = r.outwardRight ? q.x + gap : q.x - gap - w
                    candidates.append(CGRect(x: x, y: q.y + row - h / 2, width: w, height: h))
                }
            }
            let outward: (CGRect) -> Bool = { rect in
                let near = nearestPoint(on: rect, to: r.anchor)
                return (r.outwardRight ? rect.minX >= center.x : rect.maxX <= center.x) && !rect.intersects(hub)
                    && hypot(near.x - r.anchor.x, near.y - r.anchor.y) <= limit
            }
            let fits: (CGRect) -> Bool = { rect in
                bounds.contains(rect) && outward(rect)
                    && !taken.contains { $0.intersects(rect) }
                    && !obstacles.contains { rect.contains($0) }
            }
            let fallback = r.forced ? (candidates.first(where: outward) ?? candidates.first) : nil
            guard let pick = candidates.first(where: fits) ?? fallback else { continue }
            taken.append(pick)
            let near = nearestPoint(on: pick, to: r.anchor)
            out.append(RadarLabelPlacement(id: r.id, rect: pick,
                                           leader: hypot(near.x - r.anchor.x, near.y - r.anchor.y) > leaderAfter))
        }
        return out
    }

    /// The point of `rect` closest to `p` (where a leader from `p` should end).
    public static func nearestPoint(on rect: CGRect, to p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, rect.minX), rect.maxX), y: min(max(p.y, rect.minY), rect.maxY))
    }
    /// Ids that are new in `new` or whose value changed since `old`.
    public static func changed(from old: [String: String], to new: [String: String]) -> Set<String> {
        Set(new.compactMap { old[$0.key] == $0.value ? nil : $0.key })
    }

    /// Beam bearing `elapsed` seconds into one sweep of `duration`, or nil before or after it.
    public static func passBearing(elapsed: TimeInterval, duration: TimeInterval) -> Double? {
        guard duration > 0, elapsed >= 0, elapsed < duration else { return nil }
        return elapsed / duration * twoPi
    }

    /// Progress (`0..<1`) of the ping a blip at `bearing` gives once the sweep crosses it,
    /// or nil before the beam reaches it and after the ping is spent.
    public static func passPing(bearing: Double, elapsed: TimeInterval, duration: TimeInterval,
                                pingDuration: TimeInterval) -> Double? {
        guard duration > 0, pingDuration > 0 else { return nil }
        let since = elapsed - normalize(bearing) / twoPi * duration
        guard since >= 0, since < pingDuration else { return nil }
        return since / pingDuration
    }

    /// Screen point for a bearing (clockwise from north) and range fraction.
    public static func point(bearing: Double, range: Double, center: CGPoint, radius: CGFloat) -> CGPoint {
        CGPoint(x: center.x + CGFloat(sin(bearing) * range) * radius,
                y: center.y - CGFloat(cos(bearing) * range) * radius)
    }

    /// Inverse of `point`: bearing and range fraction for a screen point.
    public static func polar(of p: CGPoint, center: CGPoint, radius: CGFloat) -> (bearing: Double, range: Double) {
        let dx = Double(p.x - center.x), dy = Double(center.y - p.y)
        return (normalize(atan2(dx, dy)), radius > 0 ? hypot(dx, dy) / Double(radius) : 0)
    }

    /// Id of the nearest point within `tolerance`, if any.
    public static func hitTest(_ points: [(id: String, point: CGPoint)], at location: CGPoint, tolerance: CGFloat) -> String? {
        var best: (String, CGFloat)?
        for (id, p) in points {
            let d = CGFloat(hypot(Double(p.x - location.x), Double(p.y - location.y)))
            if d <= tolerance, d < (best?.1 ?? .infinity) { best = (id, d) }
        }
        return best?.0
    }

    /// Greedy lane packing for the strip range-finder. `xs` are positions along the strip;
    /// returns a lane index per input (same order) so blips in a lane are at least `minGap`
    /// apart. When every lane is full, the lane with the most room is reused.
    public static func lanes(for xs: [CGFloat], minGap: CGFloat, laneCount: Int) -> [Int] {
        let count = max(1, laneCount)
        var lastX = [CGFloat](repeating: -.infinity, count: count)
        var out = [Int](repeating: 0, count: xs.count)
        // Prefer the middle lane so a sparse strip reads as one line through the centre.
        let preference = (0..<count).sorted { abs(Double($0) - Double(count - 1) / 2) < abs(Double($1) - Double(count - 1) / 2) }
        for i in xs.indices.sorted(by: { (xs[$0], $0) < (xs[$1], $1) }) {
            let x = xs[i]
            let lane = preference.first { x - lastX[$0] >= minGap }
                ?? (0..<count).min { lastX[$0] < lastX[$1] }!
            out[i] = lane
            lastX[lane] = x
        }
        return out
    }

    /// Angle in `0..<2π`.
    public static func normalize(_ a: Double) -> Double {
        let r = a.truncatingRemainder(dividingBy: twoPi)
        return r < 0 ? r + twoPi : r
    }

    /// FNV-1a: stable across launches, unlike `Hasher`.
    static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }
}
