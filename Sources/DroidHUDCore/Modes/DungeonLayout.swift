import Foundation

/// Roguelike dungeon layout on a character grid: one room per workstream, corridors between them,
/// and each droid a monster glyph on a room's floor.
public enum DungeonLayout {
    public struct Cell: Hashable, Sendable {
        public let col: Int
        public let row: Int
        public init(col: Int, row: Int) { self.col = col; self.row = row }
    }

    public struct Room: Sendable {
        public let name: String
        /// Wall rectangle in cells: minCol...maxCol, minRow...maxRow.
        public let minCol: Int, minRow: Int, maxCol: Int, maxRow: Int
    }

    public struct Map: Sendable {
        public let cols: Int
        public let rows: Int
        /// `rows` strings' worth of characters, row-major. Droid cells hold floor; draw droids on top.
        public var cells: [[Character]]
        public let rooms: [Room]
        /// Where each droid stands, by its index in the input. Droids that didn't fit are missing.
        public let droids: [Int: Cell]
        /// Per room, how many droids didn't fit (shown as "+N" on the floor).
        public let overflow: [Int]
    }

    /// The glyph for a droid: NetHack-ish and readable without colour.
    public static func glyph(_ s: ModeStatus) -> Character {
        switch s {
        case .working: return "@"
        case .waiting: return "!"
        case .idle: return "z"
        case .error: return "X"
        case .done: return "$"
        }
    }

    /// Rooms by workstream in first-seen order; past `maxRooms` the rest share an "other" room.
    public static func groups(workstreams: [String?], maxRooms: Int) -> [(name: String, members: [Int])] {
        var order: [String] = []
        var members: [String: [Int]] = [:]
        for (i, w) in workstreams.enumerated() {
            let key = w ?? "commons"
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(i)
        }
        let cap = max(maxRooms, 1)
        if order.count <= cap { return order.map { ($0, members[$0]!) } }
        let kept = order.prefix(cap - 1).map { ($0, members[$0]!) }
        return kept + [("other", order.dropFirst(cap - 1).flatMap { members[$0]! }.sorted())]
    }

    /// Room grid (columns of rooms x rows of rooms) whose slots are closest to a pleasant room shape.
    static func roomGrid(count: Int, cols: Int, rows: Int, cellAspect: Double) -> (gc: Int, gr: Int) {
        let k = max(count, 1)
        var best = (gc: 1, gr: k, score: -Double.infinity)
        for gc in 1...k {
            let gr = (k + gc - 1) / gc
            let w = Double(cols) / Double(gc), h = Double(rows) / Double(gr)
            guard w >= 6, h >= 4 else { continue }
            // Score the smaller side of a slot in points, so neither dimension gets starved.
            let score = min(w * cellAspect, h) - Double(gc * gr - k) * 0.5
            if score > best.score { best = (gc, gr, score) }
        }
        return (best.gc, best.gr)
    }

    /// How many rooms a grid can hold (each needs about 8x5 cells with corridors).
    public static func maxRooms(cols: Int, rows: Int) -> Int { max((cols / 9) * (rows / 5), 1) }

    /// Builds the map. `strip` keeps one row of rooms, three cells tall, for a short window.
    public static func map(groups: [(name: String, members: [Int])], cols: Int, rows: Int,
                           cellAspect: Double = 0.46, strip: Bool) -> Map {
        let cols = max(cols, 6), rows = max(rows, 3)
        var cells = Array(repeating: Array(repeating: Character(" "), count: cols), count: rows)
        let k = max(groups.count, 1)
        let (gc, gr) = strip ? (k, 1) : roomGrid(count: k, cols: cols, rows: rows, cellAspect: cellAspect)
        let slotW = cols / gc, slotH = rows / gr
        var rooms: [Room] = []
        var placed: [Int: Cell] = [:]
        var overflow: [Int] = []

        /// Floor spots in a room of w x h cells (walls included): every other column, every inner row.
        func capacity(_ w: Int, _ h: Int) -> Int { max((w - 5) / 2 + 1, 0) * max(h - 2, 0) }

        func put(_ c: Int, _ r: Int, _ ch: Character) {
            if r >= 0 && r < rows && c >= 0 && c < cols { cells[r][c] = ch }
        }

        let roomGroups = groups.isEmpty ? [(name: "entrance", members: [Int]())] : groups
        for (i, g) in roomGroups.enumerated() {
            let sc = i % gc, sr = i / gc
            // Varied insets make the rooms look hand-made; corridors run through the slot's middle,
            // which every room still covers.
            let minCol: Int, maxCol: Int, minRow: Int, maxRow: Int
            if strip {
                minCol = sc * slotW + (i == 0 ? 0 : 1)
                maxCol = (sc + 1) * slotW - 2
                minRow = 0
                maxRow = min(2, rows - 1)
            } else {
                // Rooms shrink around their slot's centre (so corridors through the centre always meet
                // them), by a varied amount, but never below what their droids need.
                let jitter = (i * 7 + 3) % 3
                let fw = [0.92, 0.66, 0.8][jitter], fh = [0.72, 0.92, 0.6][jitter]
                let maxW = max(slotW - 2, 5), maxH = max(slotH - (slotH >= 8 ? 2 : 0), 3)
                var w = min(max(Int(Double(maxW) * fw), 7), maxW), h = min(max(Int(Double(maxH) * fh), 4), maxH)
                while capacity(w, h) < g.members.count && (w < maxW || h < maxH) {
                    if w < maxW { w += 2 }
                    if h < maxH && capacity(w, h) < g.members.count { h += 1 }
                    w = min(w, maxW)
                }
                minCol = sc * slotW + (slotW - w) / 2
                maxCol = minCol + w - 1
                minRow = sr * slotH + (slotH - h) / 2
                maxRow = minRow + h - 1
            }
            let room = Room(name: g.name, minCol: minCol, minRow: minRow, maxCol: maxCol, maxRow: maxRow)
            rooms.append(room)
            for c in minCol...maxCol {
                put(c, minRow, "-"); put(c, maxRow, "-")
            }
            if maxRow - minRow >= 2 {
                for r in (minRow + 1)..<maxRow {
                    put(minCol, r, "|"); put(maxCol, r, "|")
                    if maxCol - minCol >= 2 { for c in (minCol + 1)..<maxCol { put(c, r, ".") } }
                }
            }
            // Floor spots: every other column, every row, inside the walls.
            var spots: [Cell] = []
            if maxRow - minRow >= 2 && maxCol - minCol >= 2 {
                for r in (minRow + 1)..<maxRow {
                    var c = minCol + 2
                    while c <= maxCol - 2 { spots.append(Cell(col: c, row: r)); c += 2 }
                }
            }
            var extra = 0
            if g.members.count <= spots.count {
                // Scatter the droids evenly over the floor rather than packing the top row.
                let n = g.members.count
                for (m, idx) in g.members.enumerated() {
                    let k = min(Int((Double(m) + 0.5) * Double(spots.count) / Double(max(n, 1))), spots.count - 1)
                    placed[idx] = spots[k]
                }
            } else {
                // Keep the last spot (or two) for a "+N" count.
                let keep = max(spots.count - 1, 0)
                for (m, idx) in g.members.prefix(keep).enumerated() { placed[idx] = spots[m] }
                extra = g.members.count - keep
                if let s = spots.last {
                    let text = Array("+\(extra)")
                    for (j, ch) in text.enumerated() where s.col + j < maxCol { put(s.col + j, s.row, ch) }
                }
            }
            overflow.append(extra)
        }

        // Corridors: each room to its right neighbour, and down the outer columns.
        func corridorH(_ a: Room, _ b: Room) {
            let r = min(max((a.minRow + a.maxRow) / 2, max(a.minRow, b.minRow) + 1), min(a.maxRow, b.maxRow) - 1)
            guard r > a.minRow, r < a.maxRow, r > b.minRow, r < b.maxRow else { return }
            put(a.maxCol, r, "+"); put(b.minCol, r, "+")
            if b.minCol - a.maxCol > 1 { for c in (a.maxCol + 1)..<b.minCol { put(c, r, "#") } }
        }
        func corridorV(_ a: Room, _ b: Room) {
            let c = min(max((a.minCol + a.maxCol) / 2, max(a.minCol, b.minCol) + 1), min(a.maxCol, b.maxCol) - 1)
            guard c > a.minCol, c < a.maxCol, c > b.minCol, c < b.maxCol else { return }
            put(c, a.maxRow, "+"); put(c, b.minRow, "+")
            if b.minRow - a.maxRow > 1 { for r in (a.maxRow + 1)..<b.minRow { put(c, r, "#") } }
        }
        for (i, room) in rooms.enumerated() {
            let sc = i % gc
            if sc + 1 < gc && i + 1 < rooms.count { corridorH(room, rooms[i + 1]) }
            if (sc == 0 || sc == gc - 1) && i + gc < rooms.count { corridorV(room, rooms[i + gc]) }
        }

        // Room names over the top wall, after corridors so doors never overwrite them.
        if !strip || rows >= 3 {
            for room in rooms {
                let space = room.maxCol - room.minCol - 3
                guard space >= 3, !strip else { continue }
                let name = Array(String(room.name.uppercased().prefix(space)))
                for (j, ch) in name.enumerated() { put(room.minCol + 2 + j, room.minRow, ch) }
            }
        }
        return Map(cols: cols, rows: rows, cells: cells, rooms: rooms, droids: placed, overflow: overflow)
    }
}
