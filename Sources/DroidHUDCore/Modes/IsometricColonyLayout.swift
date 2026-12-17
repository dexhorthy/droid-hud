import Foundation

/// Isometric colony layout: each droid is a building on a diamond plot, drawn back to front.
public enum IsoColonyLayout {
    public struct Plot: Sendable {
        /// Index into the droids the layout was built for.
        public let index: Int
        /// Centre of the plot's ground diamond.
        public let ground: CGPoint
        /// Building height in points.
        public let height: CGFloat
        /// Centre of the roof.
        public var roof: CGPoint { CGPoint(x: ground.x, y: ground.y - height) }
    }

    public struct Layout: Sendable {
        /// Half a diamond's width; a diamond is `2 * tile` wide and `tile` tall.
        public let tile: CGFloat
        /// Buildings, back to front (draw in this order).
        public let plots: [Plot]
        /// Centres of every floor diamond, including empty ones.
        public let floor: [CGPoint]
        public let cols: Int
        public let rows: Int
    }

    /// The tallest building, as a multiple of `tile`.
    public static let maxHeightFactor: CGFloat = 1.4
    /// Biggest tile, so one or two droids don't fill the window with a single block.
    public static let maxTile: CGFloat = 60

    /// Building height for a droid, 0...1. Buildings rise as a droid works; done ones are complete.
    public static func height(status: ModeStatus, progress: Double?) -> Double {
        switch status {
        case .working: return 0.3 + 0.55 * min(max(progress ?? 0.4, 0), 1)
        case .waiting: return 0.6
        case .error: return 0.45
        case .idle: return 0.22
        case .done: return 1
        }
    }

    /// Grid (cols x rows) that gives the biggest tiles for `count` plots in `size`.
    public static func grid(count: Int, in size: CGSize) -> (cols: Int, rows: Int, tile: CGFloat) {
        let n = max(count, 1)
        let w = max(size.width, 1), h = max(size.height, 1)
        var best = (cols: 1, rows: n, tile: CGFloat(0))
        for cols in 1...n {
            let rows = (n + cols - 1) / cols
            let s = CGFloat(cols + rows)
            let tile = min(w / s, h / (s / 2 + maxHeightFactor), maxTile)
            if tile > best.tile + 0.01 || (abs(tile - best.tile) <= 0.01 && cols >= rows && best.cols < best.rows) {
                best = (cols, rows, tile)
            }
        }
        return best
    }

    public enum Arrangement: Sendable {
        /// A diamond-shaped grid of plots, the classic colony map.
        case grid
        /// One horizontal row, which reads better in a short, wide window than a diagonal.
        case strip
        /// Staggered rows, for tall and narrow windows.
        case staggered
    }

    /// Layout for buildings of the given relative `heights` (0...1).
    public static func layout(heights: [Double], in size: CGSize, arrangement: Arrangement) -> Layout {
        switch arrangement {
        case .grid: return gridLayout(heights: heights, in: size)
        case .strip: return stripLayout(heights: heights, in: size)
        case .staggered:
            return heights.isEmpty ? gridLayout(heights: [], in: size) : staggeredLayout(heights: heights, in: size)
        }
    }

    private static func gridLayout(heights: [Double], in size: CGSize) -> Layout {
        // An empty colony still shows a small patch of ground.
        let (cols, rows, tile) = grid(count: heights.isEmpty ? 9 : heights.count, in: size)
        let s = CGFloat(cols + rows)
        let totalW = s * tile, totalH = s * tile / 2 + maxHeightFactor * tile
        let ox = (size.width - totalW) / 2 + CGFloat(rows) * tile
        let oy = (size.height - totalH) / 2 + maxHeightFactor * tile + tile / 2
        func center(_ c: Int, _ r: Int) -> CGPoint {
            CGPoint(x: ox + CGFloat(c - r) * tile, y: oy + CGFloat(c + r) * tile / 2)
        }
        var floor: [CGPoint] = []
        for r in 0..<rows { for c in 0..<cols { floor.append(center(c, r)) } }
        let plots = heights.enumerated().map { i, h in
            Plot(index: i, ground: center(i % cols, i / cols), height: clampHeight(h) * maxHeightFactor * tile)
        }
        return Layout(tile: tile, plots: sortBackToFront(plots), floor: floor.sorted { $0.y < $1.y }, cols: cols, rows: rows)
    }

    private static func stripLayout(heights: [Double], in size: CGSize) -> Layout {
        let n = max(heights.count, 1)
        let w: CGFloat = max(size.width, 1), h: CGFloat = max(size.height, 1)
        let tile: CGFloat = min(h / (1 + maxHeightFactor), w / (2 * CGFloat(n)), maxTile)
        let step: CGFloat = 2 * tile
        let slots = max(Int(w / step), n)
        let y: CGFloat = (h - (1 + maxHeightFactor) * tile) / 2 + maxHeightFactor * tile + tile / 2
        let x0: CGFloat = (w - CGFloat(slots) * step) / 2 + tile
        let floor = (0..<slots).map { (i: Int) -> CGPoint in CGPoint(x: x0 + CGFloat(i) * step, y: y) }
        let first = (slots - heights.count) / 2
        let plots = heights.enumerated().map { i, value -> Plot in
            let height: CGFloat = clampHeight(value) * maxHeightFactor * tile
            return Plot(index: i, ground: floor[first + i], height: height)
        }
        return Layout(tile: tile, plots: plots, floor: floor, cols: slots, rows: 1)
    }

    /// A staggered isometric map: rows of plots half a tile apart, every other row shifted right.
    /// Packs a tall, narrow window far better than a diamond grid does.
    private static func staggeredLayout(heights: [Double], in size: CGSize) -> Layout {
        let n = max(heights.count, 1)
        // Shorter towers, so a row in front never hides the row behind it.
        let heightFactor: CGFloat = 0.9
        let w: CGFloat = max(size.width, 1), h: CGFloat = max(size.height, 1)
        var best = (perRow: 1, tile: CGFloat(0))
        for k in 1...n {
            let rows = (n + k - 1) / k
            let tileW = w / CGFloat(2 * k + (rows > 1 ? 1 : 0))
            let tileH = h / (CGFloat(rows + 1) / 2 + heightFactor)
            let tile = min(tileW, tileH, maxTile)
            if tile > best.tile + 0.01 { best = (k, tile) }
        }
        let k = best.perRow, tile = best.tile
        let rows = (n + k - 1) / k
        let usedW = CGFloat(2 * k + (rows > 1 ? 1 : 0)) * tile
        let usedH = (CGFloat(rows + 1) / 2 + heightFactor) * tile
        let x0: CGFloat = (w - usedW) / 2 + tile
        let y0: CGFloat = (h - usedH) / 2 + heightFactor * tile + tile / 2
        func center(_ c: Int, _ r: Int) -> CGPoint {
            CGPoint(x: x0 + CGFloat(c) * 2 * tile + (r % 2 == 1 ? tile : 0), y: y0 + CGFloat(r) * tile / 2)
        }
        var floor: [CGPoint] = []
        for r in 0..<rows { for c in 0..<k { floor.append(center(c, r)) } }
        let plots = heights.enumerated().map { i, value -> Plot in
            let height: CGFloat = clampHeight(value) * heightFactor * tile
            return Plot(index: i, ground: center(i % k, i / k), height: height)
        }
        return Layout(tile: tile, plots: plots, floor: floor, cols: k, rows: rows)
    }
    private static func clampHeight(_ h: Double) -> CGFloat { CGFloat(min(max(h, 0.08), 1)) }

    private static func sortBackToFront(_ plots: [Plot]) -> [Plot] {
        plots.sorted { $0.ground.y != $1.ground.y ? $0.ground.y < $1.ground.y : $0.ground.x < $1.ground.x }
    }
}
