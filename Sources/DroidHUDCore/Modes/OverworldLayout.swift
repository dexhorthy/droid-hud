import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Overworld view: a top-down map where each workstream is a town. Working
/// droids walk between houses, droids that need you stand at the "?" signpost, idle ones sit at
/// the inn, failed ones lie on a broken tile and finished ones line up at the town gate.
public enum OverworldLayout {
    /// Seconds per walking step. Matches the working-arc period: nothing may loop faster.
    public static let stepPeriod: TimeInterval = 2.8
    /// Seconds of each step spent walking; the rest is standing at a house.
    public static let walkDuration: TimeInterval = 0.9
    /// Walkers shown per town; the rest gather as a count badge in the town square.
    public static let maxWalkers = 6
    /// Town for droids with no workstream.
    public static let wildsName = "Wilds"

    // MARK: Towns

    public struct Town: Equatable, Sendable {
        public let name: String
        public let droids: [ModeDroid]
        public var isWilds: Bool { name == OverworldLayout.wildsName }
        public func count(_ s: ModeStatus) -> Int { droids.filter { $0.status == s }.count }
    }

    /// Towns by workstream, the ones that need you first, then errors, then size, then name.
    public static func towns(_ droids: [ModeDroid]) -> [Town] {
        let groups = Dictionary(grouping: droids) { d -> String in
            let w = d.workstream?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return w.isEmpty ? wildsName : w
        }
        return groups.map { Town(name: $0.key, droids: $0.value.sorted { $0.id < $1.id }) }.sorted { a, b in
            let k1 = (a.count(.waiting), a.count(.error), a.droids.count), k2 = (b.count(.waiting), b.count(.error), b.droids.count)
            if k1 != k2 { return k1 > k2 }
            if a.isWilds != b.isWilds { return !a.isWilds }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// Town cells for a map: the column count whose cells are closest to `aspect` (width / height),
    /// showing as many towns as fit at `minCell` or larger. `shown` may be less than `count`.
    public static func grid(count: Int, in size: CGSize, gap: CGFloat = 8, minCell: CGSize = CGSize(width: 130, height: 104),
                            aspect: CGFloat = 1.35) -> (cells: [CGRect], shown: Int) {
        guard count > 0, size.width > 0, size.height > 0 else { return ([], 0) }
        for n in stride(from: count, through: 1, by: -1) {
            var best: (cols: Int, score: CGFloat, cell: CGSize)?
            for cols in 1...n {
                let rows = (n + cols - 1) / cols
                let w = (size.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
                let h = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
                guard w >= minCell.width, h >= minCell.height else { continue }
                let score = abs(log(w / h / aspect)) + CGFloat(cols * rows - n) * 0.15
                if best == nil || score < best!.score { best = (cols, score, CGSize(width: w, height: h)) }
            }
            if let b = best {
                let cells = (0..<n).map { i in
                    CGRect(x: CGFloat(i % b.cols) * (b.cell.width + gap), y: CGFloat(i / b.cols) * (b.cell.height + gap),
                           width: b.cell.width, height: b.cell.height)
                }
                return (cells, n)
            }
        }
        // Too small for even one cell at the minimum: one town fills the space.
        return ([CGRect(origin: .zero, size: size)], 1)
    }

    // MARK: Inside a town

    public enum Landmark: String, CaseIterable, Sendable { case sign, inn, house1, house2, house3, ruin, gate, square }

    /// Landmark centres in unit coordinates of a town's map area (below its name).
    public static func unit(_ l: Landmark) -> CGPoint {
        switch l {
        case .sign: return CGPoint(x: 0.13, y: 0.22)
        case .inn: return CGPoint(x: 0.84, y: 0.22)
        case .house1: return CGPoint(x: 0.42, y: 0.2)
        case .house2: return CGPoint(x: 0.24, y: 0.62)
        case .house3: return CGPoint(x: 0.64, y: 0.56)
        case .ruin: return CGPoint(x: 0.88, y: 0.66)
        case .gate: return CGPoint(x: 0.5, y: 1)
        case .square: return CGPoint(x: 0.43, y: 0.44)
        }
    }

    public static let houses: [Landmark] = [.house1, .house2, .house3]

    public static func point(_ l: Landmark, in map: CGRect) -> CGPoint {
        let u = unit(l)
        return CGPoint(x: map.minX + u.x * map.width, y: map.minY + u.y * map.height)
    }

    public struct Sprite: Equatable, Sendable {
        public let id: String
        public let status: ModeStatus
        public let position: CGPoint
        /// Facing for working droids, -1 left, 1 right.
        public let facing: Int
    }

    public struct Placement: Equatable, Sendable {
        public var sprites: [Sprite] = []
        /// Droids that did not fit at a landmark, by landmark.
        public var overflow: [Landmark: Int] = [:]
        /// Where each landmark's "+n" goes: just past the end of its first row.
        public var overflowLabel: [Landmark: CGPoint] = [:]
    }

    /// Where each of a town's droids stands at time `t`, inside `map` (the town's map area).
    /// `spacing` is the gap between sprites. With `reduceMotion` working droids stand still at a house.
    public static func place(_ town: Town, in map: CGRect, t: Double, reduceMotion: Bool, spacing: CGFloat = 9) -> Placement {
        var out = Placement()
        func group(_ s: ModeStatus) -> [ModeDroid] { town.droids.filter { $0.status == s } }
        func queue(_ ds: [ModeDroid], at l: Landmark, dx: CGFloat, dy: CGFloat, perRow: Int, rows: Int, flip: Bool = false) {
            let anchor = point(l, in: map)
            let cap = perRow * rows
            for (i, d) in ds.prefix(cap).enumerated() {
                let col = i % perRow, row = i / perRow
                let x = anchor.x + dx + CGFloat(flip ? -col : col) * spacing
                let y = anchor.y + dy + CGFloat(row) * spacing
                out.sprites.append(Sprite(id: d.id, status: d.status, position: CGPoint(x: x, y: y), facing: 1))
            }
            if ds.count > cap {
                out.overflow[l, default: 0] += ds.count - cap
                let end = CGFloat(flip ? -perRow : perRow) * spacing
                out.overflowLabel[l] = CGPoint(x: anchor.x + dx + end + (flip ? -2 : 2), y: anchor.y + dy)
            }
        }
        let rowCap = max(1, Int(map.width * 0.3 / spacing))
        queue(group(.waiting), at: .sign, dx: spacing, dy: spacing * 0.2, perRow: rowCap, rows: 2)
        queue(group(.idle), at: .inn, dx: -spacing * CGFloat(min(rowCap, max(1, group(.idle).count)) - 1) / 2,
              dy: spacing * 1.6, perRow: rowCap, rows: 2)
        queue(group(.error), at: .ruin, dx: 0, dy: -spacing * 0.2, perRow: 1, rows: 3)
        // Finished droids line up outward from the gate, right side first, then left.
        let gateCap = max(1, Int(map.width * 0.34 / spacing))
        let done = group(.done)
        queue(Array(done.prefix(gateCap)), at: .gate, dx: spacing * 1.4, dy: -spacing * 0.5, perRow: gateCap, rows: 1)
        queue(Array(done.dropFirst(gateCap)), at: .gate, dx: -spacing * 1.4, dy: -spacing * 0.5, perRow: gateCap, rows: 1, flip: true)
        let working = group(.working)
        for d in working.prefix(maxWalkers) {
            out.sprites.append(walker(d, in: map, t: t, reduceMotion: reduceMotion, spacing: spacing))
        }
        if working.count > maxWalkers {
            out.overflow[.square] = working.count - maxWalkers
            out.overflowLabel[.square] = point(.square, in: map)
        }
        return out
    }

    /// A working droid walks from one house to the next once per `stepPeriod`, taking `walkDuration`.
    static func walker(_ d: ModeDroid, in map: CGRect, t: Double, reduceMotion: Bool, spacing: CGFloat) -> Sprite {
        let h = stableHash(d.id)
        let start = Int(h % 3)
        let phase = Double((h >> 8) % 1000) / 1000 * stepPeriod
        let local = reduceMotion ? 0 : t + phase
        let step = Int((local / stepPeriod).rounded(.down))
        let into = local - Double(step) * stepPeriod
        let a = houses[((start + step) % 3 + 3) % 3], b = houses[((start + step + 1) % 3 + 3) % 3]
        let f = reduceMotion ? 0 : ease(min(1, max(0, into / walkDuration)))
        // Stand beside the door, spread so walkers at the same house rarely overlap.
        let jx = (CGFloat((h >> 20) % 7) - 3) * spacing * 0.55, jy = spacing * (0.9 + CGFloat((h >> 28) % 3) * 0.55)
        let pa = point(a, in: map), pb = point(b, in: map)
        let pos = CGPoint(x: pa.x + (pb.x - pa.x) * CGFloat(f) + jx, y: pa.y + (pb.y - pa.y) * CGFloat(f) + jy)
        return Sprite(id: d.id, status: d.status, position: pos, facing: pb.x >= pa.x ? 1 : -1)
    }

    static func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }

    /// Nearest point within `radius`.
    public static func hitTest(_ points: [CGPoint], at location: CGPoint, radius: CGFloat) -> Int? {
        var best: Int?, bestD = Double(radius)
        for (i, p) in points.enumerated() {
            let d = Double(hypot(p.x - location.x, p.y - location.y))
            if d <= bestD { best = i; bestD = d }
        }
        return best
    }

    /// "3 here · 1 ?" style summary for a town label.
    public static func summary(_ town: Town) -> String {
        var parts = ["\(town.droids.count)"]
        if town.count(.waiting) > 0 { parts.append("\(town.count(.waiting)) ?") }
        if town.count(.error) > 0 { parts.append("\(town.count(.error)) ✕") }
        return parts.joined(separator: " · ")
    }
}
