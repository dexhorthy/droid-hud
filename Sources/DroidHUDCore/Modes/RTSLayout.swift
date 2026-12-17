import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One droid as the RTS map sees it.
public struct RTSUnit: Equatable {
    public let id: String
    public let group: String?
    public let status: ModeStatus
    public let title: String
    /// When the droid started; how far its unit has walked from the base.
    public let startedAt: Date?

    public init(id: String, group: String?, status: ModeStatus, title: String = "", startedAt: Date? = nil) {
        self.id = id; self.group = group; self.status = status; self.title = title; self.startedAt = startedAt
    }

    public init(_ d: ModeDroid) {
        self.init(id: d.id, group: d.workstream, status: d.status, title: d.title, startedAt: d.startedAt ?? d.lastActivity)
    }
}

/// A workstream's territory on the map: its share of the ground, its base, and how many droids it has in each state.
public struct RTSTerritory: Equatable {
    public let name: String?
    /// 1-based control group number, the territory's rank by droid count.
    public let number: Int
    public let rect: CGRect
    public let base: CGRect
    public let total: Int
    public let working: Int
    public let waiting: Int
    public let idle: Int
    public let error: Int
    public let done: Int

    /// Where the number badge sits: the territory's top-left corner.
    public var badge: CGRect { CGRect(x: rect.minX + 4, y: rect.minY + 4, width: 16, height: 14) }
}

/// A droid drawn on the map: a working or failed droid out in the field, or one waiting at its base's gate.
public struct RTSPlacedUnit: Equatable {
    public let id: String
    public let status: ModeStatus
    /// Control group number of its territory.
    public let number: Int
    public let point: CGPoint
    /// Facing (radians, 0 = east): away from the base.
    public let heading: Double
    /// 0...1: how far out it has walked, `RTSLayout.reach` of its time working.
    public let reach: Double
}

public struct RTSMap: Equatable {
    public let size: CGSize
    public let territories: [RTSTerritory]
    public let units: [RTSPlacedUnit]

    public static let empty = RTSMap(size: .zero, territories: [], units: [])
}

/// Lays out the RTS view. Each workstream gets a territory from a squarified treemap weighted by what it draws there
/// (active droids count three times, resting ones once), with its base in the top-left corner. Working and failed droids fan out east to south of the base, further out the
/// longer they have been working (log scale, `horizon` at the far edge). Waiting droids queue on the base's right
/// edge. Idle and done droids stay in the base as counts.
public enum RTSLayout {
    /// Time working that puts a unit at the far edge of its territory.
    public static let horizon: TimeInterval = 8 * 3600
    /// Rings drawn in the largest territory to read distance as time.
    public static let rings: [(label: String, seconds: TimeInterval)] = [("15m", 900), ("1h", 3600), ("4h", 14_400)]

    /// Workstream names in control-group order: heaviest territory first (see `weight`), then by name, unassigned
    /// (nil) last.
    public static func groups(_ units: [RTSUnit]) -> [String?] {
        var counts: [String?: Double] = [:]
        for u in units { counts[u.group, default: 0] += weight(u.status) }
        return counts.keys.sorted { a, b in
            switch (a, b) {
            case (nil, _?): return false
            case (_?, nil): return true
            default:
                let ca = counts[a] ?? 0, cb = counts[b] ?? 0
                if ca != cb { return ca > cb }
                return (a ?? "").localizedCaseInsensitiveCompare(b ?? "") == .orderedAscending
            }
        }
    }

    /// What one droid adds to its territory's weight. Working, waiting and failed droids are drawn out in the field
    /// with their titles, so they count six times as much as idle and done ones, which only sit in the base.
    public static func weight(_ status: ModeStatus) -> Double {
        switch status {
        case .working, .waiting, .error: return 3
        case .idle, .done: return 0.5
        }
    }

    /// A territory's weight: its droids' weights plus a little, so a quiet workstream still has room for its base.
    public static func weight(_ group: [RTSUnit]) -> Double { group.reduce(2) { $0 + weight($1.status) } }

    /// 0...1 distance from the base for a droid working this long: log scale, so minutes and hours both read.
    public static func reach(_ seconds: TimeInterval) -> Double {
        let minutes = max(seconds, 0) / 60
        return min(1, log1p(minutes) / log1p(horizon / 60))
    }

    /// Squarified treemap (Bruls et al.): rects for `weights`, in order, tiling `rect` with areas in proportion.
    public static func treemap(_ weights: [Double], in rect: CGRect) -> [CGRect] {
        guard !weights.isEmpty, rect.width > 0, rect.height > 0 else { return weights.map { _ in .zero } }
        let total = weights.reduce(0) { $0 + max($1, 0) }
        guard total > 0 else { return weights.map { _ in .zero } }
        let scale = Double(rect.width * rect.height) / total
        let areas = weights.map { max($0, 0) * scale }
        var out = [CGRect](repeating: .zero, count: weights.count)
        var free = rect
        var i = 0
        while i < areas.count {
            let side = Double(min(free.width, free.height))
            var row = [i]
            var j = i + 1
            while j < areas.count, worst(row.map { areas[$0] } + [areas[j]], side) <= worst(row.map { areas[$0] }, side) {
                row.append(j); j += 1
            }
            let sum = row.reduce(0) { $0 + areas[$1] }
            if free.width >= free.height {
                // Column on the left.
                let w = j == areas.count ? free.width : CGFloat(sum / Double(free.height))
                var y = free.minY
                for (k, idx) in row.enumerated() {
                    let h = k == row.count - 1 ? free.maxY - y : CGFloat(areas[idx] / Double(max(w, 0.0001)))
                    out[idx] = CGRect(x: free.minX, y: y, width: w, height: h)
                    y += h
                }
                free = CGRect(x: free.minX + w, y: free.minY, width: max(free.width - w, 0), height: free.height)
            } else {
                // Row along the top.
                let h = j == areas.count ? free.height : CGFloat(sum / Double(free.width))
                var x = free.minX
                for (k, idx) in row.enumerated() {
                    let w = k == row.count - 1 ? free.maxX - x : CGFloat(areas[idx] / Double(max(h, 0.0001)))
                    out[idx] = CGRect(x: x, y: free.minY, width: w, height: h)
                    x += w
                }
                free = CGRect(x: free.minX, y: free.minY + h, width: free.width, height: max(free.height - h, 0))
            }
            i = j
        }
        return out
    }

    /// Worst aspect ratio of a treemap row laid along a side of length `side`.
    static func worst(_ row: [Double], _ side: Double) -> Double {
        let s = row.reduce(0, +)
        guard s > 0, side > 0, let mx = row.max(), let mn = row.min(), mn > 0 else { return .infinity }
        let s2 = s * s, w2 = side * side
        return max(w2 * mx / s2, s2 / (w2 * mn))
    }

    /// Side of a base square: grows with the workstream's droid count, capped by its territory. Big territories
    /// (over 140pt on their short side) scale it up to 1.8x so bases don't shrink to specks on a large map.
    public static func baseSide(count: Int, territory: CGRect) -> CGFloat {
        let scale = min(max(min(territory.width, territory.height) / 140, 1), 1.8)
        let want = min(max(14 + 6 * CGFloat(Double(max(count, 1)).squareRoot()), 20), 52) * scale
        let room = max(min(territory.width * 0.4, territory.height - 30, territory.width - 30), 10)
        return min(want, room)
    }

    /// Height kept clear at the top of each territory for its label: the number badge by default, or a name.
    public static let badgeHeader: CGFloat = 22

    /// Whether a territory on a named map has room for its name under `header`; one that doesn't keeps its number
    /// badge, with the name in its tooltip.
    public static func carriesName(_ t: RTSTerritory, header: CGFloat) -> Bool {
        t.rect.width >= 48 && t.rect.height >= t.base.height + header + 8 && t.base.minY >= t.rect.minY + header
    }

    /// `garrison` places idle droids as units in a grid inside their base (capacity permitting) instead of only
    /// counting them.
    public static func map(_ units: [RTSUnit], size: CGSize, now: Date, header: CGFloat = badgeHeader,
                           pitch: CGFloat = 12, garrison: Bool = false) -> RTSMap {
        let names = groups(units)
        guard !names.isEmpty, size.width > 0, size.height > 0 else { return RTSMap(size: size, territories: [], units: []) }
        var members: [String?: [RTSUnit]] = [:]
        for u in units { members[u.group, default: []].append(u) }
        let rects = treemap(names.map { weight(members[$0] ?? []) }, in: CGRect(origin: .zero, size: size))

        var territories: [RTSTerritory] = []
        var placed: [RTSPlacedUnit] = []
        for (i, name) in names.enumerated() {
            let rect = rects[i]
            let group = members[name] ?? []
            func n(_ s: ModeStatus) -> Int { group.filter { $0.status == s }.count }
            let side = baseSide(count: group.count, territory: rect)
            // Below the label when the territory is tall enough, beside the badge otherwise.
            let tall = rect.height >= side + header + 12
            let origin = tall ? CGPoint(x: rect.minX + 6, y: rect.minY + header) : CGPoint(x: rect.minX + 24, y: rect.minY + 6)
            let base = CGRect(origin: origin, size: CGSize(width: side, height: side))
            let t = RTSTerritory(name: name, number: i + 1, rect: rect, base: base, total: group.count,
                                 working: n(.working), waiting: n(.waiting), idle: n(.idle), error: n(.error), done: n(.done))
            territories.append(t)

            // Field units: newest first, so the fan runs from the freshest droid at the east end to the longest-working
            // one at the south, and slots stay put between refreshes.
            let field = group.filter { $0.status == .working || $0.status == .error }.sorted { a, b in
                let ta = a.startedAt ?? now, tb = b.startedAt ?? now
                return ta != tb ? ta > tb : a.id < b.id
            }
            let reaches = field.map { reach(now.timeIntervalSince($0.startedAt ?? now)) }
            let angles = fanAngles(radii: reaches.map { Double(fieldPoint(territory: t, reach: $0, angle: .pi / 2).y - base.midY) })
            for (k, u) in field.enumerated() {
                let f = reaches[k]
                let theta = angles[k]
                placed.append(RTSPlacedUnit(id: u.id, status: u.status, number: i + 1,
                                            point: fieldPoint(territory: t, reach: f, angle: theta), heading: theta, reach: f))
            }
            // Waiting units queue down the base's right side, then wrap to further columns.
            let waiting = group.filter { $0.status == .waiting }.sorted { $0.id < $1.id }
            // `pitch` is the spacing between queued units, so bigger glyphs don't overlap.
            let perColumn = max(1, Int((base.height + pitch / 6) / pitch))
            for (k, u) in waiting.enumerated() {
                let p = CGPoint(x: base.maxX + pitch * 0.75 + CGFloat(k / perColumn) * pitch,
                                y: base.minY + pitch / 2 + CGFloat(k % perColumn) * pitch)
                placed.append(RTSPlacedUnit(id: u.id, status: u.status, number: i + 1, point: p, heading: 0, reach: 0))
            }
            if garrison {
                for (k, p) in garrisonSlots(base: base, count: t.idle).enumerated() {
                    let u = group.filter { $0.status == .idle }.sorted { $0.id < $1.id }[k]
                    placed.append(RTSPlacedUnit(id: u.id, status: .idle, number: i + 1, point: p, heading: 0, reach: 0))
                }
            }
        }
        return RTSMap(size: size, territories: territories, units: placed)
    }

    /// Centres of up to `count` idle squares in a grid inside a base, 10pt apart; as many as fit.
    public static func garrisonSlots(base: CGRect, count: Int) -> [CGPoint] {
        let pitch: CGFloat = 10
        let per = max(0, Int((base.width - 4) / pitch))
        let n = min(count, per * per)
        return (0..<n).map { k in
            CGPoint(x: base.minX + 2 + pitch / 2 + CGFloat(k % per) * pitch, y: base.minY + 2 + pitch / 2 + CGFloat(k / per) * pitch)
        }
    }

    /// Angles for field units walking quarter-ellipses whose south radii are `radii` (sorted ascending), so each unit
    /// sits an equal step further down the map than the one before. Unit titles run horizontally, so it is the
    /// vertical gap between units that keeps titles from colliding; equal angles bunch units into one row at the
    /// fan's south end. Units closest to the base take the top rows, since they can't reach far down. A lone unit
    /// goes down the diagonal.
    public static func fanAngles(radii: [Double]) -> [Double] {
        let n = radii.count
        guard n > 1 else { return n == 1 ? [.pi / 4] : [] }
        let lo = sin(0.08), hi = sin(Double.pi / 2 - 0.08)
        let top = radii[0] * lo, bottom = radii[n - 1] * hi
        return radii.enumerated().map { k, r in
            let depth = top + (bottom - top) * Double(k) / Double(n - 1)
            return asin(min(max(r > 0 ? depth / r : lo, lo), hi))
        }
    }

    /// Ids whose activity stamp moved since the last refresh. A droid seen for the first time doesn't count, so
    /// opening the HUD doesn't pulse every unit at once.
    public static func pulsed<Stamp: Equatable>(previous: [String: Stamp], current: [String: Stamp]) -> Set<String> {
        Set(current.compactMap { id, s in previous[id].map { $0 != s ? id : nil } ?? nil })
    }

    /// Progress `0...1` of a unit's activity pulse started `elapsed` seconds ago, or nil once it has faded.
    public static func pulsePhase(elapsed: TimeInterval, duration: TimeInterval = pulseDuration) -> Double? {
        guard duration > 0, elapsed >= 0, elapsed < duration else { return nil }
        return elapsed / duration
    }

    public static let pulseDuration: TimeInterval = 0.6

    /// A point in a territory's field: on the quarter-ellipse from just outside the base (reach 0) to the
    /// territory's far edges (reach 1), at `angle`.
    public static func fieldPoint(territory t: RTSTerritory, reach f: Double, angle: Double) -> CGPoint {
        let c = CGPoint(x: t.base.midX, y: t.base.midY)
        let pad: CGFloat = 8
        let r0x = t.base.width / 2 + 14, r0y = t.base.height / 2 + 14
        let rx = max(t.rect.maxX - pad - c.x, r0x), ry = max(t.rect.maxY - pad - c.y, r0y)
        let ex = r0x + (rx - r0x) * CGFloat(f), ey = r0y + (ry - r0y) * CGFloat(f)
        let p = CGPoint(x: c.x + CGFloat(cos(angle)) * ex, y: c.y + CGFloat(sin(angle)) * ey)
        // Tiny territories can't fit the inner radius; keep the unit inside regardless.
        let inner = t.rect.insetBy(dx: min(5, t.rect.width / 2), dy: min(5, t.rect.height / 2))
        return CGPoint(x: min(max(p.x, inner.minX), inner.maxX), y: min(max(p.y, inner.minY), inner.maxY))
    }

    /// The quarter-ellipse a unit working `seconds` would walk on, as (centre, x radius, y radius).
    public static func ring(territory t: RTSTerritory, seconds: TimeInterval) -> (center: CGPoint, rx: CGFloat, ry: CGFloat) {
        let a = fieldPoint(territory: t, reach: reach(seconds), angle: 0)
        let b = fieldPoint(territory: t, reach: reach(seconds), angle: .pi / 2)
        let c = CGPoint(x: t.base.midX, y: t.base.midY)
        return (c, a.x - c.x, b.y - c.y)
    }

    /// Id of the nearest unit within `tolerance`.
    public static func hitTest(_ units: [RTSPlacedUnit], at p: CGPoint, tolerance: CGFloat) -> String? {
        var best: (String, Double)?
        for u in units {
            let d = hypot(Double(u.point.x - p.x), Double(u.point.y - p.y))
            if d <= Double(tolerance), d < (best?.1 ?? .infinity) { best = (u.id, d) }
        }
        return best?.0
    }

    /// Control group number of the territory under `p`.
    public static func territory(_ map: RTSMap, at p: CGPoint) -> Int? {
        map.territories.first { $0.rect.contains(p) }?.number
    }

    /// Short age: `42s`, `12m`, `3h`, `2d`.
    public static func age(_ seconds: TimeInterval) -> String {
        let s = max(Int(seconds), 0)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        return "\(s / 86_400)d"
    }
}
