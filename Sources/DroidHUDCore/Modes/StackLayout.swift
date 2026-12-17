import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The seven falling-block shapes. Each droid gets one, chosen from a stable hash of its id.
public enum StackPieceKind: Int, CaseIterable, Sendable {
    case i, o, t, s, z, j, l

    public var letter: String { ["I", "O", "T", "S", "Z", "J", "L"][rawValue] }

    /// Cells of the spawn rotation, as (col, row) with row 0 at the bottom.
    var base: [StackCell] {
        switch self {
        case .i: return [.init(0, 0), .init(1, 0), .init(2, 0), .init(3, 0)]
        case .o: return [.init(0, 0), .init(1, 0), .init(0, 1), .init(1, 1)]
        case .t: return [.init(0, 1), .init(1, 1), .init(2, 1), .init(1, 0)]
        case .s: return [.init(0, 0), .init(1, 0), .init(1, 1), .init(2, 1)]
        case .z: return [.init(0, 1), .init(1, 1), .init(1, 0), .init(2, 0)]
        case .j: return [.init(0, 0), .init(1, 0), .init(2, 0), .init(0, 1)]
        case .l: return [.init(0, 0), .init(1, 0), .init(2, 0), .init(2, 1)]
        }
    }

    /// Distinct rotations, each normalised so its lowest-left cell bounds sit at (0, 0).
    public var rotations: [[StackCell]] {
        var out: [[StackCell]] = []
        var cur = base
        for _ in 0..<4 {
            let n = StackLayout.normalise(cur)
            if !out.contains(where: { Set($0) == Set(n) }) { out.append(n) }
            cur = cur.map { StackCell($0.row, -$0.col) }
        }
        return out
    }
}

public struct StackCell: Hashable, Sendable {
    public var col: Int
    public var row: Int
    public init(_ col: Int, _ row: Int) { self.col = col; self.row = row }
}

public struct StackPiece: Hashable, Sendable {
    public let id: String
    public let kind: StackPieceKind
    /// Board cells, row 0 at the floor.
    public let cells: [StackCell]
    /// Drop order, oldest first.
    public let index: Int
    public var bottom: Int { cells.map(\.row).min() ?? 0 }
    public var top: Int { cells.map(\.row).max() ?? 0 }
}

/// A settled board: pieces, the well size that fitted them, and how full it is.
public struct StackBoard: Sendable {
    public let cols: Int
    public let rows: Int
    /// Side of one square cell in points.
    public let cell: CGFloat
    public let pieces: [StackPiece]
    /// Highest occupied row plus one.
    public let height: Int
    /// The stack does not fit even at the densest well; draw what fits and flag a top-out.
    public let overflow: Bool
    /// Rows with every column filled.
    public let fullRows: [Int]
    private let owner: [StackCell: Int]

    init(cols: Int, rows: Int, cell: CGFloat, pieces: [StackPiece]) {
        self.cols = cols
        self.rows = rows
        self.cell = cell
        self.pieces = pieces
        var owner: [StackCell: Int] = [:]
        var counts: [Int: Int] = [:]
        var h = 0
        for (i, p) in pieces.enumerated() {
            for c in p.cells {
                owner[c] = i
                counts[c.row, default: 0] += 1
                h = max(h, c.row + 1)
            }
        }
        self.owner = owner
        self.height = h
        self.overflow = h > rows
        self.fullRows = counts.filter { $0.value >= cols }.map(\.key).sorted()
    }

    /// Fraction of the well's height the stack occupies, 0...1.
    public var load: Double { rows > 0 ? min(1, Double(height) / Double(rows)) : 0 }

    /// Index into `pieces` of the piece covering a cell.
    public func pieceIndex(at cell: StackCell) -> Int? { owner[cell] }
}

/// Maps board cells to points. Vertical wells fall down; horizontal (strip) wells fall to the left,
/// so a board's "row" runs along x and its "col" across y.
public struct StackGeometry: Sendable {
    public let board: StackBoard
    public let origin: CGPoint
    public let horizontal: Bool

    public init(board: StackBoard, origin: CGPoint, horizontal: Bool) {
        self.board = board
        self.origin = origin
        self.horizontal = horizontal
    }

    public var size: CGSize {
        let across = CGFloat(board.cols) * board.cell
        let along = CGFloat(board.rows) * board.cell
        return horizontal ? CGSize(width: along, height: across) : CGSize(width: across, height: along)
    }

    public var frame: CGRect { CGRect(origin: origin, size: size) }

    /// Rect for a cell, with `lift` rows of extra height above the floor (used while a piece is falling).
    public func rect(_ c: StackCell, lift: Double = 0) -> CGRect {
        let s = board.cell
        let row = CGFloat(Double(c.row) + lift)
        if horizontal {
            return CGRect(x: origin.x + row * s, y: origin.y + CGFloat(c.col) * s, width: s, height: s)
        }
        return CGRect(x: origin.x + CGFloat(c.col) * s, y: origin.y + (CGFloat(board.rows) - row - 1) * s,
                      width: s, height: s)
    }

    public func cell(at p: CGPoint) -> StackCell? {
        guard frame.contains(p), board.cell > 0 else { return nil }
        let a = Int((p.x - origin.x) / board.cell)
        let b = Int((p.y - origin.y) / board.cell)
        return horizontal ? StackCell(b, a) : StackCell(a, board.rows - 1 - b)
    }

    /// Piece under a point, if any.
    public func pieceIndex(at p: CGPoint) -> Int? { cell(at: p).flatMap(board.pieceIndex(at:)) }
}

public enum StackLayout {
    /// FNV-1a; Swift's `hashValue` is randomised per launch, and pieces must keep their shape.
    public static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 }
        return h
    }

    public static func kind(for id: String) -> StackPieceKind {
        StackPieceKind.allCases[Int(hash(id) % UInt64(StackPieceKind.allCases.count))]
    }

    static func normalise(_ cells: [StackCell]) -> [StackCell] {
        let c0 = cells.map(\.col).min() ?? 0
        let r0 = cells.map(\.row).min() ?? 0
        return cells.map { StackCell($0.col - c0, $0.row - r0) }
            .sorted { ($0.row, $0.col) < ($1.row, $1.col) }
    }

    /// Drop order: oldest start first so age reads bottom to top, unknown starts last, ties by id.
    public static func order(_ items: [(id: String, startedAt: Date?)]) -> [String] {
        items.sorted { a, b in
            switch (a.startedAt, b.startedAt) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.id < b.id
            }
        }.map(\.id)
    }

    /// Settles pieces one by one into a well `cols` wide, each at the spot a tidy player would pick:
    /// low, few covered holes, flat surface. Nothing clears, so the height is the load.
    public static func place(_ ids: [String], cols: Int) -> [StackPiece] {
        let cols = max(4, cols)
        var heights = [Int](repeating: 0, count: cols)
        var pieces: [StackPiece] = []
        pieces.reserveCapacity(ids.count)
        for (index, id) in ids.enumerated() {
            let kind = kind(for: id)
            let preferred = Int((hash(id) >> 8) % UInt64(cols))
            var best: (cost: Double, cells: [StackCell])?
            for shape in kind.rotations {
                let w = (shape.map(\.col).max() ?? 0) + 1
                var lowest = [Int](repeating: Int.max, count: w)
                for c in shape { lowest[c.col] = min(lowest[c.col], c.row) }
                guard w <= cols else { continue }
                for x in 0...(cols - w) {
                    var y = 0
                    for dx in 0..<w { y = max(y, heights[x + dx] - lowest[dx]) }
                    var holes = 0
                    var next = heights
                    for dx in 0..<w {
                        holes += y + lowest[dx] - heights[x + dx]
                    }
                    var top = 0
                    for c in shape {
                        next[x + c.col] = max(next[x + c.col], y + c.row + 1)
                        top = max(top, y + c.row + 1)
                    }
                    var bump = 0
                    for k in 1..<cols { bump += abs(next[k] - next[k - 1]) }
                    let cost = Double(top) + Double(y) * 0.5 + Double(holes) * 3.2 + Double(bump) * 0.34
                        + Double(abs(x - preferred)) * 0.01
                    if best == nil || cost < best!.cost {
                        best = (cost, shape.map { StackCell(x + $0.col, y + $0.row) })
                    }
                }
            }
            guard let cells = best?.cells else { continue }
            for c in cells { heights[c.col] = max(heights[c.col], c.row + 1) }
            pieces.append(StackPiece(id: id, kind: kind, cells: cells, index: index))
        }
        return pieces
    }

    /// Fits the stack into an area. `across` is the well's width (height on a strip), `along` its depth.
    /// Starts at `baseCols` and widens the well, shrinking cells, until the stack fits under the rim
    /// (`headroom` rows stay free so there is always somewhere to fall from).
    public static func fit(_ ids: [String], across: CGFloat, along: CGFloat, baseCols: Int,
                           maxCols: Int = 40, minCell: CGFloat = 3, headroom: Int = 2) -> StackBoard {
        var cols = max(4, baseCols)
        while true {
            let cell = max(minCell, floor(across / CGFloat(cols) * 2) / 2)
            let rows = max(4, Int(along / cell))
            let pieces = place(ids, cols: cols)
            let board = StackBoard(cols: cols, rows: rows, cell: cell, pieces: pieces)
            let tooSmall = across / CGFloat(cols + 1) < minCell
            if board.height + headroom <= rows || cols >= maxCols || tooSmall { return board }
            cols += max(1, cols / 5)
        }
    }

    // MARK: Motion

    /// Rows a piece still has to fall, `elapsed` seconds after it spawned `distance` rows above its rest.
    /// Gravity-like ease-in, so pieces accelerate and land crisply.
    public static func dropLift(elapsed: TimeInterval, distance: Double, duration: TimeInterval = 0.42) -> Double {
        guard duration > 0, elapsed < duration else { return 0 }
        guard elapsed > 0 else { return distance }
        let t = elapsed / duration
        return distance * (1 - t * t)
    }

    /// Delay before piece `index` of `count` starts falling in the opening drop; the whole board lands in about a second.
    public static func stagger(index: Int, count: Int, total: TimeInterval = 1.1) -> TimeInterval {
        guard count > 1 else { return 0 }
        return min(0.07, total / Double(count)) * Double(index)
    }

    /// Progress 0...1 of the line-clear wipe for a droid that finished at `finishedAt`, or nil once it is gone.
    public static func clearProgress(finishedAt: Date?, now: Date, window: TimeInterval = 8) -> Double? {
        guard let f = finishedAt else { return nil }
        let t = now.timeIntervalSince(f)
        guard t >= 0, t < window else { return nil }
        return t / window
    }

    /// Ink strength from how recently a droid did anything: 1 when fresh, easing to 0.45 after half an hour.
    public static func freshness(lastActivity: Date?, now: Date) -> Double {
        guard let a = lastActivity else { return 0.7 }
        let t = max(0, now.timeIntervalSince(a))
        if t <= 60 { return 1 }
        return max(0.45, 1 - 0.55 * min(1, (t - 60) / 1740))
    }

    /// Compact age label: "42s", "7m", "3h", "2d".
    public static func age(_ from: Date?, now: Date) -> String {
        guard let from else { return "--" }
        let t = Int(max(0, now.timeIntervalSince(from)))
        if t < 60 { return "\(t)s" }
        if t < 3600 { return "\(t / 60)m" }
        if t < 86400 { return "\(t / 3600)h" }
        return "\(t / 86400)d"
    }
}
