#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Pure maths for the Blocks HUD mode: a falling-blocks well. Every working or errored droid is a
/// piece (bigger pieces for heavier droids) dropped into a stack, oldest first. Droids that need you are
/// orange pieces pinned in a danger zone at the top, idle droids queue for the next-piece preview,
/// and done droids count as cleared lines. Cells count up from the floor (`y == 0` is the bottom row).
public enum BlocksLayout {
    public struct Cell: Hashable, Sendable {
        public var x: Int, y: Int
        public init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
    }

    /// Piece shapes: the seven tetrominoes, plus a domino and two trominoes for light droids.
    public enum Kind: String, CaseIterable, Sendable {
        case i, o, t, s, z, j, l, i3, v3, d2

        /// Spawn orientation, y up.
        var base: [Cell] {
            switch self {
            case .i: return [.init(0, 0), .init(1, 0), .init(2, 0), .init(3, 0)]
            case .o: return [.init(0, 0), .init(1, 0), .init(0, 1), .init(1, 1)]
            case .t: return [.init(0, 0), .init(1, 0), .init(2, 0), .init(1, 1)]
            case .s: return [.init(0, 0), .init(1, 0), .init(1, 1), .init(2, 1)]
            case .z: return [.init(1, 0), .init(2, 0), .init(0, 1), .init(1, 1)]
            case .j: return [.init(0, 0), .init(1, 0), .init(2, 0), .init(0, 1)]
            case .l: return [.init(0, 0), .init(1, 0), .init(2, 0), .init(2, 1)]
            case .i3: return [.init(0, 0), .init(1, 0), .init(2, 0)]
            case .v3: return [.init(0, 0), .init(1, 0), .init(0, 1)]
            case .d2: return [.init(0, 0), .init(1, 0)]
            }
        }

        public var cellCount: Int { base.count }

        /// Distinct orientations, each moved so its lowest-left cell box starts at 0,0. Flattest first.
        public var rotations: [[Cell]] {
            var out: [[Cell]] = []
            var cur = base
            for _ in 0..<4 {
                let n = BlocksLayout.normalized(cur)
                if !out.contains(where: { Set($0) == Set(n) }) { out.append(n) }
                cur = cur.map { Cell($0.y, -$0.x) }
            }
            return out.sorted { BlocksLayout.height($0) < BlocksLayout.height($1) }
        }
    }

    public struct Piece: Equatable, Sendable {
        public var droid: Int
        public var kind: Kind
        public var cells: [Cell]
        public var minY: Int { cells.map(\.y).min() ?? 0 }
        public var maxY: Int { cells.map(\.y).max() ?? 0 }
        public var height: Int { maxY - minY + 1 }
        public func shifted(dy: Int) -> Piece {
            Piece(droid: droid, kind: kind, cells: cells.map { Cell($0.x, $0.y + dy) })
        }
    }

    public struct Well: Equatable, Sendable {
        public var cols = 0, rows = 0
        /// Rows at the top given to droids that need you.
        public var dangerRows = 0
        public var stack: [Piece] = []
        public var danger: [Piece] = []
        /// Indices into `stack` of working pieces with nothing on top of them (these can be shown
        /// falling into place), newest droid first.
        public var surface: [Int] = []
        /// Idle droids, first one shown in the preview.
        public var next: [Int] = []
        /// Droids that didn't fit in the well.
        public var overflow = 0
        /// Done droids.
        public var lines = 0
        /// Highest row a piece may occupy, plus one.
        public var ceiling: Int { rows - dangerRows - (dangerRows > 0 ? 1 : 0) }
    }

    // MARK: Pieces

    /// Piece for every droid, sized by how heavy it is next to the others, so any fleet shows the full
    /// mix of shapes: the lightest quarter get dominoes, then trominoes, then O, T, S or Z, and the
    /// heaviest quarter I, J or L. The id picks among shapes of a size.
    public static func kinds(_ droids: [ModeDroid]) -> [Kind] {
        let r = ranks(droids)
        return droids.indices.map { kind(droids[$0], rank: r[$0]) }
    }

    /// Piece for a droid at `rank` (0 lightest, 1 heaviest) within its set.
    public static func kind(_ d: ModeDroid, rank: Double) -> Kind {
        let h = stableHash(d.id)
        if rank < 0.25 { return .d2 }
        if rank < 0.5 { return [Kind.i3, .v3][h % 2] }
        if rank < 0.75 { return [Kind.o, .t, .s, .z][h % 4] }
        return [Kind.i, .j, .l][h % 3]
    }

    /// Mid-rank quantile of each droid that isn't done. Droids with token data rank by tokens; the rest
    /// (sessions often report none) rank by how long they've been running. Ties share a rank; a lone
    /// droid sits in the middle.
    static func ranks(_ droids: [ModeDroid]) -> [Double] {
        var out = Array(repeating: 0.5, count: droids.count)
        let live = droids.indices.filter { droids[$0].status != .done }
        func rank(_ idx: [Int], by value: (ModeDroid) -> Double) {
            let vals = idx.map { value(droids[$0]) }
            for (k, i) in idx.enumerated() {
                let below = vals.filter { $0 < vals[k] }.count, same = vals.filter { $0 == vals[k] }.count
                out[i] = (Double(below) + Double(same) / 2) / Double(idx.count)
            }
        }
        rank(live.filter { (droids[$0].tokens ?? 0) > 0 }) { Double($0.tokens ?? 0) }
        rank(live.filter { (droids[$0].tokens ?? 0) <= 0 }) { -($0.startedAt?.timeIntervalSince1970 ?? .infinity) }
        return out
    }

    static func normalized(_ cells: [Cell]) -> [Cell] {
        let mx = cells.map(\.x).min() ?? 0, my = cells.map(\.y).min() ?? 0
        return cells.map { Cell($0.x - mx, $0.y - my) }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    static func width(_ c: [Cell]) -> Int { (c.map(\.x).max() ?? -1) + 1 }
    static func height(_ c: [Cell]) -> Int { (c.map(\.y).max() ?? -1) + 1 }

    /// Deterministic across runs (Swift's `hashValue` is seeded per process).
    public static func stableHash(_ s: String) -> Int {
        var h = 0
        for u in s.unicodeScalars { h = (h &* 31 &+ Int(u.value)) & 0x7fff_ffff }
        return h
    }

    // MARK: Labels

    /// A short label per droid, unique across the list: two initials, three letters where two
    /// collide, and a number suffix if those still collide.
    public static func labels(_ droids: [ModeDroid]) -> [String] {
        let two = droids.map { initials($0.title, count: 2) }
        var counts: [String: Int] = [:]
        two.forEach { counts[$0, default: 0] += 1 }
        var out = zip(droids, two).map { d, l in counts[l]! > 1 ? initials(d.title, count: 3) : l }
        var dupes: [String: Int] = [:]
        out.forEach { dupes[$0, default: 0] += 1 }
        // Number the rest by their first two letters, skipping any label already in use.
        var used = Set(out.filter { dupes[$0]! == 1 })
        var nextNumber: [String: Int] = [:]
        for k in out.indices where dupes[out[k]]! > 1 {
            let prefix = String(out[k].prefix(2))
            var n = nextNumber[prefix, default: 1]
            while used.contains(prefix + "\(n)") { n += 1 }
            out[k] = prefix + "\(n)"
            used.insert(out[k])
            nextNumber[prefix] = n + 1
        }
        return out
    }

    /// `count` letters: first letters of the first words, topped up from the first word.
    public static func initials(_ title: String, count: Int = 2) -> String {
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let first = words.first else { return "??" }
        var s = String(words.prefix(count).compactMap(\.first))
        if s.count < count { s = String((s + first.dropFirst()).prefix(count)) }
        return s.uppercased()
    }

    // MARK: Fitting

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
    /// pieces at about a third full; the widest well when none does.
    public static func fit(for droids: [ModeDroid], width: CGFloat, height: CGFloat, cols range: ClosedRange<Int>,
                           maxCell: CGFloat, minCell: CGFloat = 6) -> (cols: Int, rows: Int, cell: CGFloat) {
        guard width > 0, height > 0 else { return (0, 0, 0) }
        let ks = kinds(droids)
        let needed = droids.indices.filter { droids[$0].status != .done && droids[$0].status != .idle }
            .reduce(0) { $0 + ks[$1].cellCount }
        var last = (cols: 0, rows: 0, cell: CGFloat(0))
        for c in range {
            let cell = max(minCell, min(maxCell, floor(width / CGFloat(c))))
            let f = (cols: max(1, min(c, Int(width / cell))), rows: max(1, Int(height / cell)), cell: cell)
            last = f
            if f.cols * f.rows >= needed * 3 { return f }
        }
        return last
    }

    // MARK: Layout

    /// Lay out every droid in a `cols` x `rows` well.
    public static func build(_ droids: [ModeDroid], cols: Int, rows: Int) -> Well {
        var well = Well(cols: cols, rows: rows)
        let ks = kinds(droids)
        well.lines = droids.filter { $0.status == .done }.count
        well.next = droids.indices.filter { droids[$0].status == .idle }
        let active = droids.indices.filter { droids[$0].status == .working || droids[$0].status == .error }
            .sorted { a, b in
                let sa = droids[a].startedAt ?? .distantPast, sb = droids[b].startedAt ?? .distantPast
                return sa != sb ? sa < sb : a < b
            }
        let waiting = droids.indices.filter { droids[$0].status == .waiting }
        guard cols > 0, rows > 2 else {
            well.overflow = active.count + waiting.count
            return well
        }

        // Danger zone: needs-you pieces stacked against the ceiling, at most a third of the well.
        let maxDanger = max(1, rows / 3)
        var dangerGrid = Grid(cols: cols, ceiling: maxDanger)
        var dangerUp: [Piece] = []
        for i in waiting {
            if let p = dangerGrid.drop(ks[i], droid: i, preferred: stableHash(droids[i].id)) {
                dangerUp.append(p)
            } else {
                well.overflow += 1
            }
        }
        well.dangerRows = dangerUp.map(\.maxY).max().map { $0 + 1 } ?? 0
        // Placed with gravity toward the ceiling: flip the rows.
        well.danger = dangerUp.map { p in
            Piece(droid: p.droid, kind: p.kind, cells: p.cells.map { Cell($0.x, rows - 1 - $0.y) })
        }

        var grid = Grid(cols: cols, ceiling: well.ceiling)
        for i in active {
            if let p = grid.drop(ks[i], droid: i, preferred: stableHash(droids[i].id)) {
                well.stack.append(p)
            } else {
                well.overflow += 1
            }
        }

        let filled = Dictionary(well.stack.enumerated().flatMap { k, p in p.cells.map { ($0, k) } }, uniquingKeysWith: { a, _ in a })
        well.surface = well.stack.indices.filter { k in
            guard droids[well.stack[k].droid].status == .working else { return false }
            return well.stack[k].cells.allSatisfy { c in
                (c.y + 1..<max(c.y + 1, well.ceiling)).allSatisfy { y in filled[Cell(c.x, y)].map { $0 == k } ?? true }
            }
        }
        .sorted { a, b in
            let sa = droids[well.stack[a].droid].startedAt ?? .distantPast
            let sb = droids[well.stack[b].droid].startedAt ?? .distantPast
            return sa != sb ? sa > sb : a > b
        }
        return well
    }

    /// Rows a piece starts above its resting place when it is shown falling: from just under the
    /// danger zone down to where it lies.
    public static func fallDistance(_ p: Piece, in well: Well) -> Int {
        max(0, well.ceiling - 1 - p.maxY)
    }

    /// Occupancy grid with gravity toward row 0.
    struct Grid {
        let cols: Int
        let ceiling: Int
        var filled = Set<Cell>()

        init(cols: Int, ceiling: Int) { self.cols = cols; self.ceiling = ceiling }

        func fits(_ cells: [Cell], dx: Int, dy: Int) -> Bool {
            cells.allSatisfy { c in
                let x = c.x + dx, y = c.y + dy
                return x >= 0 && x < cols && y >= 0 && y < ceiling && !filled.contains(Cell(x, y))
            }
        }

        /// Drop a piece in the orientation and column that rests it lowest with the fewest holes
        /// under it; ties go to the column nearest `preferred`.
        mutating func drop(_ kind: Kind, droid: Int, preferred: Int) -> Piece? {
            var best: (score: Int, cells: [Cell])?
            for (r, shape) in kind.rotations.enumerated() {
                let w = BlocksLayout.width(shape), h = BlocksLayout.height(shape)
                guard w <= cols, h <= ceiling else { continue }
                let span = cols - w + 1
                let want = preferred % span
                for x in 0..<span {
                    var y = ceiling - h
                    guard fits(shape, dx: x, dy: y) else { continue }
                    while y > 0 && fits(shape, dx: x, dy: y - 1) { y -= 1 }
                    let placed = shape.map { Cell($0.x + x, $0.y + y) }
                    let mine = Set(placed)
                    let holes = placed.filter { $0.y > 0 && !mine.contains(Cell($0.x, $0.y - 1)) && !filled.contains(Cell($0.x, $0.y - 1)) }.count
                    let score = (y + h) * 100 + holes * 150 + abs(x - want) * 2 + r
                    if best == nil || score < best!.score { best = (score, placed) }
                }
            }
            guard let cells = best?.cells else { return nil }
            cells.forEach { filled.insert($0) }
            return Piece(droid: droid, kind: kind, cells: cells)
        }
    }

    /// Sum of known tokens as a short score, like 1.2M or 840K.
    public static func score(_ droids: [ModeDroid]) -> String {
        let t = droids.compactMap(\.tokens).reduce(0, +)
        if t < 1000 { return "\(t)" }
        if t < 1_000_000 { return "\(t / 1000)K" }
        return String(format: "%.1fM", Double(t) / 1_000_000)
    }
}
