import Foundation

/// Tower defense layout: droids are towers along lanes (one per workstream); a path runs through each
/// lane to a base at its end.
public enum TowerDefenseLayout {
    public struct Group: Equatable, Sendable {
        public let name: String
        /// Indices into the droid list, in the order they were given.
        public let members: [Int]

        public init(name: String, members: [Int]) { self.name = name; self.members = members }
    }

    public struct Lane: Sendable {
        public let name: String
        /// Path start and end (the base sits at `end`).
        public let start: CGPoint
        public let end: CGPoint
        /// The band this lane owns.
        public let band: CGRect
    }

    public struct Tower: Sendable {
        public let index: Int
        public let lane: Int
        public let center: CGPoint
    }

    public struct Layout: Sendable {
        public let lanes: [Lane]
        public let towers: [Tower]
        /// Side of a tower's square base.
        public let towerSize: CGFloat
        public let vertical: Bool
    }

    public static let unassigned = "unassigned"
    /// Space kept at the end of each lane for the base.
    public static let baseSpace: CGFloat = 20

    /// Lanes by workstream, in first-seen order. Past `maxLanes`, the rest share a final "other" lane.
    public static func groups(workstreams: [String?], maxLanes: Int) -> [Group] {
        var order: [String] = []
        var members: [String: [Int]] = [:]
        for (i, w) in workstreams.enumerated() {
            let key = w ?? unassigned
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(i)
        }
        let cap = max(maxLanes, 1)
        if order.count <= cap { return order.map { Group(name: $0, members: members[$0]!) } }
        let kept = order.prefix(cap - 1).map { Group(name: $0, members: members[$0]!) }
        let rest = order.dropFirst(cap - 1).flatMap { members[$0]! }.sorted()
        return kept + [Group(name: "other", members: rest)]
    }

    /// How many lanes fit: each needs about 44pt across.
    public static func maxLanes(across extent: CGFloat) -> Int { max(Int(extent / 44), 1) }

    public static func layout(groups: [Group], in size: CGSize, vertical: Bool) -> Layout {
        let w = max(size.width, 1), h = max(size.height, 1)
        // Work in "along x across" space, then swap for vertical lanes.
        let along = vertical ? h : w, across = vertical ? w : h
        let laneCount = max(groups.count, 1)
        let band = across / CGFloat(laneCount)
        let startA: CGFloat = 4, endA: CGFloat = along - baseSpace
        let usable = max(endA - startA - 8, 1)
        let maxCount = max(groups.map(\.members.count).max() ?? 1, 1)
        let spacing = usable / CGFloat(maxCount)
        // Labels sit in the top of a horizontal band, so the path runs a little below centre.
        let pathFrac: CGFloat = vertical || laneCount == 1 ? 0.5 : 0.58
        let offset = min(band * (laneCount == 1 ? 0.24 : 0.2), vertical ? 40 : 22)
        let towerSize = min(max(min(spacing * 1.5, offset * 1.2, 18), 4), max(band * 0.3, 4))

        func point(_ a: CGFloat, _ c: CGFloat) -> CGPoint { vertical ? CGPoint(x: c, y: a) : CGPoint(x: a, y: c) }
        func bandRect(_ c0: CGFloat) -> CGRect {
            vertical ? CGRect(origin: CGPoint(x: c0, y: 0), size: CGSize(width: band, height: h))
                : CGRect(origin: CGPoint(x: 0, y: c0), size: CGSize(width: w, height: band))
        }

        var lanes: [Lane] = []
        var towers: [Tower] = []
        for (li, g) in groups.enumerated() {
            let c0 = CGFloat(li) * band
            let pathC = c0 + band * pathFrac
            lanes.append(Lane(name: g.name, start: point(0, pathC), end: point(endA, pathC), band: bandRect(c0)))
            let n = g.members.count
            // Spread a lane's towers over the whole path, not just the spacing the busiest lane needs.
            let step = usable / CGFloat(max(n, 1))
            for (k, index) in g.members.enumerated() {
                let a = startA + 4 + (CGFloat(k) + 0.5) * step
                let side: CGFloat = k % 2 == 0 ? -1 : 1
                towers.append(Tower(index: index, lane: li, center: point(a, pathC + side * offset)))
            }
        }
        return Layout(lanes: lanes, towers: towers, towerSize: towerSize, vertical: vertical)
    }

    public struct Creep: Equatable, Sendable {
        /// Distance walked along the lane's path, 0...length.
        public let along: CGFloat
        /// Index (into the towers passed in) of the working tower firing at it, if one is.
        public let shooter: Int?
    }

    /// Creeps on one lane at `time`. One spawns every `spawnEvery` seconds and walks the path in
    /// `period` seconds. Working towers pick most of them off: a creep dies when it reaches the first
    /// working tower that targets it, and that tower fires while the creep is within `range` before it.
    /// Pure function of time, so a static render shows a believable frame.
    public static func creeps(length: CGFloat, towers: [(along: CGFloat, working: Bool)], range: CGFloat,
                              time: Double, lane: Int, period: Double = 24, spawnEvery: Double = 4) -> [Creep] {
        guard length > 0, period > 0, spawnEvery > 0 else { return [] }
        let order = towers.indices.filter { towers[$0].working }.sorted { towers[$0].along < towers[$1].along }
        let first = Int(((time - period) / spawnEvery).rounded(.down))
        let last = Int((time / spawnEvery).rounded(.down))
        var result: [Creep] = []
        for k in first...last {
            let age = time - Double(k) * spawnEvery
            let along = CGFloat(age / period) * length
            guard along >= 0, along <= length else { continue }
            let killer = order.first { targets(creep: k, tower: $0, lane: lane) }
            if let j = killer {
                let t = towers[j].along
                if along > t { continue }
                result.append(Creep(along: along, shooter: along >= t - range ? j : nil))
            } else {
                result.append(Creep(along: along, shooter: nil))
            }
        }
        return result
    }

    /// Two of every three creeps are targeted by a given tower; deterministic, so frames agree.
    static func targets(creep k: Int, tower j: Int, lane: Int) -> Bool {
        let h = (k &* 31 &+ j &* 17 &+ lane &* 7) % 3
        return h != 0
    }
}
