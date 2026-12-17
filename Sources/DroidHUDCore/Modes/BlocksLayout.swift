#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Pure maths for the Blocks HUD mode: a falling-blocks well. Working and errored droids are blocks
/// settled in a stack (bigger blocks for more tokens), the newest working droid is the falling piece,
/// droids that need you sit in a danger zone at the top, idle droids queue in the next-piece preview,
/// and done droids count as cleared lines.
public enum BlocksLayout {
    /// A block in well cells. `y` counts rows up from the floor.
    public struct Piece: Equatable, Sendable {
        public var droid: Int
        public var x: Int, y: Int, w: Int, h: Int
        public init(droid: Int, x: Int, y: Int, w: Int, h: Int) {
            self.droid = droid; self.x = x; self.y = y; self.w = w; self.h = h
        }
        public var cells: Int { w * h }
    }

    public struct Well: Equatable, Sendable {
        public var cols = 0, rows = 0
        /// Rows at the top given to droids that need you.
        public var dangerRows = 0
        public var stack: [Piece] = []
        public var danger: [Piece] = []
        public var falling: Piece?
        /// Where the falling piece will land.
        public var ghost: Piece?
        /// Idle droids, first one shown in the preview.
        public var next: [Int] = []
        /// Droids that didn't fit in the well.
        public var overflow = 0
        /// Done droids.
        public var lines = 0
    }

    /// Cells a droid's block covers, 1...4, by token use.
    public static func cells(_ tokens: Int?) -> Int {
        guard let t = tokens, t > 0 else { return 1 }
        if t < 60_000 { return 1 }
        if t < 150_000 { return 2 }
        if t < 280_000 { return 3 }
        return 4
    }

    /// Block shape for a droid: bars for 1-3 cells; four cells are a long bar or a square, picked by id.
    public static func shape(_ d: ModeDroid) -> (w: Int, h: Int) {
        let n = cells(d.tokens)
        if n < 4 { return (n, 1) }
        return stableHash(d.id) % 2 == 0 ? (2, 2) : (4, 1)
    }

    /// Deterministic across runs (Swift's `hashValue` is seeded per process).
    public static func stableHash(_ s: String) -> Int {
        var h = 0
        for u in s.unicodeScalars { h = (h &* 31 &+ Int(u.value)) & 0x7fff_ffff }
        return h
    }

    /// Cell size and grid for a well that fills at most `width` x `height`: `cols` across and
    /// at least `minRows` tall when the height allows, never smaller than `minCell`.
    public static func fit(width: CGFloat, height: CGFloat, cols: Int, minRows: Int, minCell: CGFloat = 6)
        -> (cols: Int, rows: Int, cell: CGFloat) {
        guard cols > 0, width > 0, height > 0 else { return (0, 0, 0) }
        let cell = max(minCell, floor(min(width / CGFloat(cols), height / CGFloat(max(minRows, 1)))))
        let fitCols = max(1, min(cols, Int(width / cell)))
        return (fitCols, max(1, Int(height / cell)), cell)
    }

    /// Fewest columns in `cols` (so the biggest cells, up to `maxCell`) whose well holds the droids'
    /// blocks at about a third full; the widest well when none does.
    public static func fit(for droids: [ModeDroid], width: CGFloat, height: CGFloat, cols range: ClosedRange<Int>,
                           maxCell: CGFloat, minCell: CGFloat = 6) -> (cols: Int, rows: Int, cell: CGFloat) {
        guard width > 0, height > 0 else { return (0, 0, 0) }
        let needed = droids.filter { $0.status != .done && $0.status != .idle }.reduce(0) { $0 + cells($1.tokens) }
        var last = (cols: 0, rows: 0, cell: CGFloat(0))
        for c in range {
            let cell = max(minCell, min(maxCell, floor(width / CGFloat(c))))
            let f = (cols: max(1, min(c, Int(width / cell))), rows: max(1, Int(height / cell)), cell: cell)
            last = f
            if f.cols * f.rows >= needed * 3 { return f }
        }
        return last
    }
    /// Lay out every droid in a `cols` x `rows` well.
    public static func build(_ droids: [ModeDroid], cols: Int, rows: Int) -> Well {
        var well = Well(cols: cols, rows: rows)
        well.lines = droids.filter { $0.status == .done }.count
        well.next = droids.indices.filter { droids[$0].status == .idle }
        guard cols > 0, rows > 0 else {
            well.overflow = droids.indices.filter { droids[$0].status != .done && droids[$0].status != .idle }.count
            return well
        }

        // Danger zone: needs-you droids packed into rows from the top, at most a third of the well.
        let waiting = droids.indices.filter { droids[$0].status == .waiting }
        let maxDanger = max(1, rows / 3)
        var rowUsed = 0, dangerRow = 0
        for i in waiting {
            let w = min(cols, shape(droids[i]).w * shape(droids[i]).h)
            if rowUsed + w > cols { dangerRow += 1; rowUsed = 0 }
            if dangerRow >= maxDanger { well.overflow += 1; continue }
            well.danger.append(Piece(droid: i, x: rowUsed, y: rows - 1 - dangerRow, w: w, h: 1))
            rowUsed += w
        }
        well.dangerRows = well.danger.isEmpty ? 0 : dangerRow + 1

        // Oldest droids land first, so they sit at the bottom.
        let active = droids.indices.filter { droids[$0].status == .working || droids[$0].status == .error }
            .sorted { a, b in
                let sa = droids[a].startedAt ?? .distantPast, sb = droids[b].startedAt ?? .distantPast
                return sa != sb ? sa < sb : a < b
            }
        let fallingIndex = active.last(where: { droids[$0].status == .working })
        let fallingShape = fallingIndex.map { shape(droids[$0]) }
        let fallingShapeW = fallingShape.map { min(cols, $0.w) }
        // Keep room above the stack for the falling piece to hang in.
        let ceiling = rows - well.dangerRows - (fallingShape.map { $0.h + 1 } ?? 0)

        var sky = [Int](repeating: 0, count: cols)
        for i in active where i != fallingIndex {
            let s = shape(droids[i])
            let w = min(cols, s.w)
            guard let x = dropColumn(width: w, sky: sky, preferred: stableHash(droids[i].id)) else { well.overflow += 1; continue }
            let base = sky[x..<(x + w)].max() ?? 0
            if base + s.h > ceiling { well.overflow += 1; continue }
            well.stack.append(Piece(droid: i, x: x, y: base, w: w, h: s.h))
            for c in x..<(x + w) { sky[c] = base + s.h }
        }

        if let f = fallingIndex, let s = fallingShape, let w = fallingShapeW,
           let x = dropColumn(width: w, sky: sky, preferred: stableHash(droids[f].id)) {
            let land = sky[x..<(x + w)].max() ?? 0
            let top = rows - well.dangerRows - s.h
            if top >= land {
                let p = min(1, max(0, droids[f].progress ?? 0))
                let y = land + Int((Double(top - land) * (1 - p)).rounded())
                well.ghost = Piece(droid: f, x: x, y: land, w: w, h: s.h)
                well.falling = Piece(droid: f, x: x, y: y, w: w, h: s.h)
            } else {
                well.overflow += 1
            }
        }
        return well
    }

    /// Column where a `width`-wide block lands lowest; ties go to the one nearest `preferred`.
    static func dropColumn(width: Int, sky: [Int], preferred: Int) -> Int? {
        guard width <= sky.count else { return nil }
        let span = sky.count - width + 1
        let want = preferred % span
        var best: (x: Int, base: Int, dist: Int)?
        for x in 0..<span {
            let base = sky[x..<(x + width)].max() ?? 0
            let dist = abs(x - want)
            if best == nil || base < best!.base || (base == best!.base && dist < best!.dist) {
                best = (x, base, dist)
            }
        }
        return best?.x
    }

    /// Two letters for a block: first letters of the first two words, or the first two letters.
    public static func initials(_ title: String) -> String {
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let first = words.first else { return "??" }
        if words.count >= 2, let a = first.first, let b = words[1].first { return String([a, b]).uppercased() }
        return String(first.prefix(2)).uppercased()
    }

    /// Sum of known tokens as a short score, like 1.2M or 840K.
    public static func score(_ droids: [ModeDroid]) -> String {
        let t = droids.compactMap(\.tokens).reduce(0, +)
        if t < 1000 { return "\(t)" }
        if t < 1_000_000 { return "\(t / 1000)K" }
        return String(format: "%.1fM", Double(t) / 1_000_000)
    }
}
