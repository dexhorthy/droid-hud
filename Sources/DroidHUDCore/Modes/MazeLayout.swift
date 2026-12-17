#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Pure maths for the Maze HUD mode: a dot maze with one walled section per workstream.
/// Each section is a ring corridor with rungs through it; working, idle and errored droids are dots
/// spread along the ring (and move along it as progress rises), droids that need you are power
/// pellets on the junctions, and done droids are eaten (they add to the score).
/// Coordinates are in tiles, row 0 at the top.
public enum MazeLayout {
    public struct Tile: Hashable, Sendable {
        public var col: Int, row: Int
        public init(_ col: Int, _ row: Int) { self.col = col; self.row = row }
    }

    /// A wall block in tiles.
    public struct Wall: Equatable, Sendable {
        public var col: Int, row: Int, w: Int, h: Int
        public init(col: Int, row: Int, w: Int, h: Int) { self.col = col; self.row = row; self.w = w; self.h = h }
    }

    public struct Dot: Equatable, Sendable {
        public var droid: Int
        public var tile: Tile
    }

    public struct Section: Equatable, Sendable {
        public var title: String
        /// Corridor rows bounding the section.
        public var top = 0, bottom = 0
        /// Columns of the vertical corridors, left edge and right edge included.
        public var rungs: [Int] = []
        /// The widest wall block, where the section's title goes.
        public var label: Wall?
        public var dots: [Dot] = []
        public var pellets: [Dot] = []
        /// Ring tiles behind each dot that it has eaten on its way (more for more progress).
        public var trail: [Tile] = []
        public var overflow = 0
    }

    public struct Maze: Equatable, Sendable {
        public var cols = 0, rows = 0
        public var sections: [Section] = []
        public var walls: [Wall] = []
        /// Done droids.
        public var eaten = 0
        public var overflow: Int { sections.reduce(0) { $0 + $1.overflow } + unplaced }
        /// Droids with no section (the maze was too small for any).
        public var unplaced = 0
    }

    public static let noWorkstream = "No workstream"

    /// Droid indices grouped by workstream (alphabetical, "No workstream" last), done droids left out.
    /// More groups than `maxGroups` fold the smallest into "Other".
    public static func groups(_ droids: [ModeDroid], maxGroups: Int) -> [(title: String, members: [Int])] {
        guard maxGroups > 0 else { return [] }
        var by: [String: [Int]] = [:]
        for i in droids.indices where droids[i].status != .done {
            by[droids[i].workstream ?? noWorkstream, default: []].append(i)
        }
        var list = by.map { (title: $0.key, members: $0.value) }.sorted { a, b in
            if (a.title == noWorkstream) != (b.title == noWorkstream) { return b.title == noWorkstream }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        if list.count > maxGroups {
            let keep = Set(list.sorted { $0.members.count > $1.members.count || ($0.members.count == $1.members.count && $0.title < $1.title) }
                .prefix(maxGroups - 1).map(\.title))
            let other = list.filter { !keep.contains($0.title) }.flatMap(\.members).sorted()
            list = list.filter { keep.contains($0.title) } + [(title: "Other", members: other)]
        }
        return list
    }

    /// Tiles across and down for a maze filling `width` x `height` with `tile`-point tiles.
    public static func grid(width: CGFloat, height: CGFloat, tile: CGFloat) -> (cols: Int, rows: Int) {
        guard tile > 0, width > 0, height > 0 else { return (0, 0) }
        return (Int(width / tile), Int(height / tile))
    }

    /// Lay out every droid in a `cols` x `rows` maze with up to `maxSections` workstream sections.
    public static func build(_ droids: [ModeDroid], cols: Int, rows: Int, maxSections: Int) -> Maze {
        var maze = Maze(cols: cols, rows: rows)
        maze.eaten = droids.filter { $0.status == .done }.count
        // A section needs a corridor row, at least one wall row, a corridor row, and one divider row below it.
        let fitSections = cols >= 5 ? (rows + 1) / 4 : 0
        let groups = groups(droids, maxGroups: max(0, min(maxSections, fitSections)))
        guard !groups.isEmpty else {
            maze.unplaced = droids.count - maze.eaten
            return maze
        }
        let n = groups.count
        let bandHeight = (rows - (n - 1)) / n - 1   // rows from a section's top corridor to its bottom corridor
        for (k, g) in groups.enumerated() {
            let top = k * (bandHeight + 2)
            var s = Section(title: g.title, top: top, bottom: top + bandHeight)
            s.rungs = rungs(cols: cols, seed: stableHash(g.title))
            for (a, b) in zip(s.rungs, s.rungs.dropFirst()) where b - a > 1 && bandHeight > 1 {
                let wall = Wall(col: a + 1, row: top + 1, w: b - a - 1, h: bandHeight - 1)
                maze.walls.append(wall)
                if s.label == nil || wall.w > s.label!.w { s.label = wall }
            }
            if k < n - 1 {
                // Divider between sections, open in the middle so the maze stays connected.
                let row = s.bottom + 1, mid = cols / 2
                maze.walls.append(Wall(col: 0, row: row, w: max(0, mid - 1), h: 1))
                maze.walls.append(Wall(col: mid + 1, row: row, w: max(0, cols - mid - 1), h: 1))
            }
            place(g.members, droids: droids, in: &s, cols: cols)
            maze.sections.append(s)
        }
        maze.walls.removeAll { $0.w <= 0 || $0.h <= 0 }
        return maze
    }

    /// Rung columns: both edges, one wide block on the left for the label, then blocks 3 to 5 tiles wide.
    static func rungs(cols: Int, seed: Int) -> [Int] {
        guard cols >= 2 else { return [0] }
        var r = [0]
        var c = cols >= 12 ? max(5, Int(Double(cols) * 0.35)) : 3 + seed % 2
        let step = 4 + seed % 3
        while c < cols - 2 {
            r.append(c)
            c += step
        }
        r.append(cols - 1)
        return r
    }

    /// The ring corridor around a section, clockwise from its top-left corner.
    public static func ring(top: Int, bottom: Int, cols: Int) -> [Tile] {
        guard cols > 0, bottom > top else { return [] }
        var t: [Tile] = []
        for c in 0..<cols { t.append(Tile(c, top)) }
        for r in (top + 1)..<bottom { t.append(Tile(cols - 1, r)) }
        for c in stride(from: cols - 1, through: 0, by: -1) { t.append(Tile(c, bottom)) }
        for r in stride(from: bottom - 1, to: top, by: -1) { t.append(Tile(0, r)) }
        return t
    }

    static func place(_ members: [Int], droids: [ModeDroid], in s: inout Section, cols: Int) {
        // Pellets on the junctions where rungs meet the corridors, top row first.
        let junctions = s.rungs.map { Tile($0, s.top) } + s.rungs.map { Tile($0, s.bottom) }
        let waiting = members.filter { droids[$0].status == .waiting }
        for (k, i) in waiting.enumerated() {
            if k < junctions.count { s.pellets.append(Dot(droid: i, tile: junctions[k])) } else { s.overflow += 1 }
        }
        let taken = Set(s.pellets.map(\.tile))
        let free = ring(top: s.top, bottom: s.bottom, cols: cols).filter { !taken.contains($0) }
        let movers = members.filter { droids[$0].status != .waiting }
        guard !movers.isEmpty else { return }
        guard !free.isEmpty else { s.overflow += movers.count; return }
        let shown = min(movers.count, free.count)
        s.overflow += movers.count - shown
        // Even spacing round the ring; a dot moves forward within its own gap as its progress rises,
        // so dots never collide.
        let gap = free.count / shown
        for k in 0..<shown {
            let p = min(1, max(0, droids[movers[k]].progress ?? 0))
            let step = max(0, min(gap - 1, Int(Double(gap) * p)))
            s.dots.append(Dot(droid: movers[k], tile: free[k * gap + step]))
            s.trail.append(contentsOf: free[(k * gap)..<(k * gap + step)])
        }
    }

    /// Every corridor tile of a section: its ring plus the rungs through it.
    public static func corridors(_ s: Section, cols: Int) -> [Tile] {
        var t = ring(top: s.top, bottom: s.bottom, cols: cols)
        for c in s.rungs where c > 0 && c < cols - 1 {
            for r in (s.top + 1)..<max(s.top + 1, s.bottom) { t.append(Tile(c, r)) }
        }
        return t
    }

    /// Corridor tiles still holding food: not under a droid and not on a path a droid has eaten.
    public static func food(_ s: Section, cols: Int) -> [Tile] {
        let gone = Set(s.trail).union(s.dots.map(\.tile)).union(s.pellets.map(\.tile))
        return corridors(s, cols: cols).filter { !gone.contains($0) }
    }

    /// Deterministic across runs (Swift's `hashValue` is seeded per process).
    public static func stableHash(_ s: String) -> Int {
        var h = 0
        for u in s.unicodeScalars { h = (h &* 31 &+ Int(u.value)) & 0x7fff_ffff }
        return h
    }

    /// Lives left: three, minus one per errored droid.
    public static func lives(_ droids: [ModeDroid]) -> Int {
        max(0, 3 - droids.filter { $0.status == .error }.count)
    }

    /// Sum of known tokens as a short score, like 1.2M or 840K.
    public static func score(_ droids: [ModeDroid]) -> String {
        let t = droids.compactMap(\.tokens).reduce(0, +)
        if t < 1000 { return "\(t)" }
        if t < 1_000_000 { return "\(t / 1000)K" }
        return String(format: "%.1fM", Double(t) / 1_000_000)
    }
}
