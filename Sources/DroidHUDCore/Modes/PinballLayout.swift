import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Pinball HUD mode: a top-down playfield where pop bumpers are workstreams,
/// lit while any of their droids is working. Droids that need you are balls resting in the
/// flipper lane; every other droid is a mark on a ring around its bumper.
public enum PinballLayout {
    public static let unassignedName = "Unassigned"
    public static let otherName = "Other"

    public struct Bumper: Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        /// Droids drawn around the bumper (everything except waiting), most urgent first.
        public let droidIDs: [String]
        /// Droids waiting on you from this workstream; their balls sit in the flipper lane.
        public let waitingIDs: [String]
        public let working: Int
        public let done: Int
        public var isLit: Bool { working > 0 }
        public var total: Int { droidIDs.count + waitingIDs.count }
    }

    static func key(_ ws: String?) -> String {
        let t = ws?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? unassignedName : t
    }

    /// One bumper per workstream, busiest first, "Unassigned" last. Past `maxBumpers`, the
    /// smallest fold into an "Other" bumper.
    public static func bumpers(for droids: [ModeDroid], maxBumpers: Int) -> [Bumper] {
        guard !droids.isEmpty, maxBumpers > 0 else { return [] }
        var groups: [String: [ModeDroid]] = [:]
        for d in droids { groups[key(d.workstream), default: []].append(d) }
        var names = groups.keys.sorted { a, b in
            if (a == unassignedName) != (b == unassignedName) { return b == unassignedName }
            let ca = groups[a]?.count ?? 0, cb = groups[b]?.count ?? 0
            if ca != cb { return ca > cb }
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
        if names.count > maxBumpers {
            let keep = Array(names.prefix(maxBumpers - 1))
            groups[otherName] = names.dropFirst(maxBumpers - 1).flatMap { groups[$0] ?? [] }
            names = keep + [otherName]
        }
        return names.map { n in
            let ds = (groups[n] ?? []).sorted {
                $0.status.urgency != $1.status.urgency ? $0.status.urgency < $1.status.urgency : $0.id < $1.id
            }
            return Bumper(id: n, name: n, droidIDs: ds.filter { $0.status != .waiting }.map(\.id),
                          waitingIDs: ds.filter { $0.status == .waiting }.map(\.id),
                          working: ds.filter { $0.status == .working }.count,
                          done: ds.filter { $0.status == .done }.count)
        }
    }

    /// Every waiting droid in lane order: oldest wait first (it has been in the lane longest).
    public static func laneBalls(_ droids: [ModeDroid]) -> [String] {
        droids.filter { $0.status == .waiting }
            .sorted { ($0.lastActivity ?? .distantFuture, $0.id) < ($1.lastActivity ?? .distantFuture, $1.id) }
            .map(\.id)
    }

    // MARK: Score

    /// Lit bumpers multiply the base score, at least x1.
    public static func multiplier(_ bumpers: [Bumper]) -> Int { max(1, bumpers.filter(\.isLit).count) }

    /// 1000 per finished droid and 100 per working one, times the multiplier.
    public static func score(_ droids: [ModeDroid], bumpers: [Bumper]) -> Int {
        let base = droids.reduce(0) { acc, d in
            acc + (d.status == .done ? 1000 : (d.status == .working ? 100 : 0))
        }
        return base * multiplier(bumpers)
    }

    /// Seven-digit reel, clamped.
    public static func reelDigits(_ n: Int) -> [Int] {
        let v = max(0, min(n, 9_999_999))
        return (0..<7).reversed().map { (v / Int(pow(10, Double($0)))) % 10 }
    }

    // MARK: Playfield

    /// Rows of bumpers, top to bottom, in the classic pop-bumper cluster shapes.
    public static func rows(for n: Int) -> [Int] {
        switch n {
        case ...0: return []
        case 1: return [1]
        case 2: return [2]
        case 3: return [2, 1]
        case 4: return [1, 2, 1]
        case 5: return [2, 1, 2]
        case 6: return [3, 2, 1]
        default:
            var left = n, out: [Int] = []
            while left > 0 { let k = min(3, left); out.append(k); left -= k }
            return out
        }
    }

    public struct PlacedBumper: Equatable, Sendable {
        public let center: CGPoint
        public let radius: Double
    }

    /// Bumper centres and radii inside `area`. Bigger workstreams get bigger bumpers (70...100% of
    /// the cell's base size, capped at `maxRadius`), and rows with fewer bumpers are centred.
    public static func place(_ bumpers: [Bumper], in area: CGRect, maxRadius: Double = 30) -> [PlacedBumper] {
        let shape = rows(for: bumpers.count)
        guard !shape.isEmpty, area.width > 0, area.height > 0 else { return [] }
        let cols = shape.max() ?? 1
        let cellW = Double(area.width) / Double(cols), cellH = Double(area.height) / Double(shape.count)
        let base = min(min(cellW, cellH) * 0.26, maxRadius)
        let most = Double(bumpers.map(\.total).max() ?? 1)
        var out: [PlacedBumper] = []
        var i = 0
        for (r, k) in shape.enumerated() {
            let rowW = cellW * Double(k)
            let x0 = Double(area.midX) - rowW / 2
            for c in 0..<k where i < bumpers.count {
                let share = (Double(bumpers[i].total) / max(most, 1)).squareRoot()
                out.append(PlacedBumper(center: CGPoint(x: x0 + cellW * (Double(c) + 0.5), y: Double(area.minY) + cellH * (Double(r) + 0.5)),
                                        radius: base * (0.7 + 0.3 * share)))
                i += 1
            }
        }
        return out
    }

    /// Marks around a bumper on rings starting `gap` outside it, `pitch` apart along each ring.
    public static func ring(count: Int, center: CGPoint, radius: Double, pitch: Double, gap: Double = 7) -> [CGPoint] {
        var out: [CGPoint] = []
        var ringR = radius + gap
        while out.count < count {
            let cap = max(6, Int(2 * .pi * ringR / pitch))
            let n = min(cap, count - out.count)
            for k in 0..<n {
                // Spread evenly from 12 o'clock, clockwise, so the most urgent sits at the top.
                let a = -Double.pi / 2 + 2 * .pi * Double(k) / Double(n)
                out.append(CGPoint(x: Double(center.x) + ringR * cos(a), y: Double(center.y) + ringR * sin(a)))
            }
            ringR += pitch
        }
        return out
    }

    /// Outer radius of a bumper with its rings of marks.
    public static func extent(count: Int, radius: Double, pitch: Double, gap: Double = 7) -> Double {
        guard count > 0 else { return radius }
        var left = count, ringR = radius + gap
        while true {
            let cap = max(6, Int(2 * .pi * ringR / pitch))
            left -= cap
            if left <= 0 { return ringR + pitch / 2 }
            ringR += pitch
        }
    }

    /// Ball centres resting in the flipper lane, centred on `center`, at most `capacity`.
    public static func lane(count: Int, center: CGPoint, width: Double, pitch: Double) -> (points: [CGPoint], hidden: Int) {
        let cap = max(1, Int(width / max(pitch, 1)))
        let n = min(count, cap)
        let pts = (0..<n).map { i in
            CGPoint(x: Double(center.x) + (Double(i) - Double(n - 1) / 2) * pitch, y: Double(center.y))
        }
        return (pts, max(0, count - n))
    }
}
