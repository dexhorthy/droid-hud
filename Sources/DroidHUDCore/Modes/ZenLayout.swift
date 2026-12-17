import Foundation

/// Pure maths for the Zen HUD mode: an evenly spaced field of thin rings, one per droid.
public enum ZenLayout {
    /// Ring diameter as a share of its cell, so most of the window stays empty.
    public static let fill = 0.42
    /// Below this a ring stops reading as a ring, so extra droids are counted as "+N" instead.
    public static let minDiameter = 5.0
    /// Seconds for a working arc to turn once.
    public static let arcPeriod = 24.0

    public struct Grid: Equatable, Sendable {
        public let count: Int
        public let columns: Int
        public let rows: Int
        /// Square cell edge; every ring sits in the middle of its cell.
        public let cell: Double
        public let diameter: Double
        public let originX: Double
        public let originY: Double
        /// Droids left out because the window is too small to give them a ring.
        public let hidden: Int

        public static let empty = Grid(count: 0, columns: 0, rows: 0, cell: 0, diameter: 0, originX: 0, originY: 0, hidden: 0)

        /// Centre of ring `i`. A short last row is centred under the others.
        public func center(_ i: Int) -> CGPoint {
            guard columns > 0, i >= 0, i < count else { return CGPoint(x: 0, y: 0) }
            let row = i / columns, col = i % columns
            let inRow = row == rows - 1 ? count - row * columns : columns
            let shift = Double(columns - inRow) * cell / 2
            return CGPoint(x: originX + shift + (Double(col) + 0.5) * cell, y: originY + (Double(row) + 0.5) * cell)
        }

        /// The ring under `p`, if it is close enough to count as a click or hover on it.
        public func index(at p: CGPoint) -> Int? {
            guard count > 0, cell > 0 else { return nil }
            let reach = max(diameter / 2 + 4, min(cell / 2, 10))
            var best: (Int, Double)?
            let row = Int(((Double(p.y) - originY) / cell).rounded(.down))
            for r in max(0, row - 1)...min(rows - 1, max(0, row + 1)) {
                for c in 0..<columns {
                    let i = r * columns + c
                    guard i < count else { break }
                    let q = center(i)
                    let d = hypot(Double(q.x - p.x), Double(q.y - p.y))
                    if d <= reach, d < (best?.1 ?? .infinity) { best = (i, d) }
                }
            }
            return best?.0
        }
    }

    /// The grid that gives `count` rings the biggest cells in `width x height`, with ring diameter capped
    /// at `maxDiameter`. When even `minDiameter` rings don't fit, the grid holds as many as fit and the rest are hidden.
    public static func grid(count: Int, width: Double, height: Double, maxDiameter: Double) -> Grid {
        guard count > 0, width > 0, height > 0 else { return .empty }
        var best = (columns: 1, cell: 0.0)
        for c in 1...count {
            let rows = (count + c - 1) / c
            let cell = min(width / Double(c), height / Double(rows))
            if cell > best.cell + 1e-9 { best = (c, cell) }
        }
        var shown = count, columns = best.columns, cell = best.cell
        if cell * fill < minDiameter {
            cell = minDiameter / fill
            columns = max(1, Int(width / cell))
            shown = min(count, columns * max(1, Int(height / cell)))
            columns = min(columns, shown)
        }
        let rows = (shown + columns - 1) / columns
        let diameter = min(cell * fill, maxDiameter)
        return Grid(count: shown, columns: columns, rows: rows, cell: cell, diameter: diameter,
                    originX: (width - Double(columns) * cell) / 2, originY: (height - Double(rows) * cell) / 2,
                    hidden: count - shown)
    }

    /// Which droids get a ring when only `capacity` fit: everyone waiting on you first, then the rest,
    /// returned in their original order so rings don't jump around.
    public static func visible(waiting: [Bool], capacity: Int) -> [Int] {
        guard capacity < waiting.count else { return Array(waiting.indices) }
        let cap = max(0, capacity)
        let urgent = waiting.indices.filter { waiting[$0] }
        let rest = waiting.indices.filter { !waiting[$0] }
        return Array((urgent.prefix(cap) + rest.prefix(max(0, cap - urgent.count))).sorted())
    }

    /// Where a working droid's arc starts, in turns (0 is twelve o'clock). Each droid has its own phase
    /// so the field never turns in lockstep; Reduce Motion holds every arc at its phase.
    public static func arcStart(id: String, now: Date, reduceMotion: Bool) -> Double {
        var h: UInt64 = 0xcbf29ce484222325
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        let phase = Double(h % 1000) / 1000
        guard !reduceMotion else { return phase }
        let t = now.timeIntervalSinceReferenceDate / arcPeriod
        return (phase + t - t.rounded(.down)).truncatingRemainder(dividingBy: 1)
    }

    /// The quiet one-line caption: "2 NEED YOU" when someone waits, "ALL CALM" otherwise.
    public static func caption(waiting: Int, total: Int) -> String {
        if total == 0 { return "NO DROIDS" }
        return waiting > 0 ? "\(waiting) NEED\(waiting == 1 ? "S" : "") YOU" : "ALL CALM"
    }

    /// "12 DROIDS", "1 DROID", plus "· +8" when some have no ring.
    public static func tally(total: Int, hidden: Int) -> String {
        let base = "\(total) DROID\(total == 1 ? "" : "S")"
        return hidden > 0 ? "\(base) · +\(hidden)" : base
    }
}
