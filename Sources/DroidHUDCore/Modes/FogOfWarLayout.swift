import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Fog of War view: territory layout, unit placement and the fog field.
///
/// The map is a grid of square cells. Every droid is a unit standing in its workstream's
/// territory. Each unit sees a radius around itself (cells inside it are *visible*) and
/// remembers a wider radius (cells inside it are *explored*); everything else is *fog*.
/// Working droids are scouts: they patrol a slow figure-eight and their recent path stays
/// explored, so they push the fog back as they move.
public enum FogOfWarLayout {

    public enum Role: String, CaseIterable, Sendable {
        case scout      // working
        case beacon     // waiting on the user
        case idle
        case fallen     // error
        case done
    }

    public struct Unit: Equatable, Sendable {
        public let id: String
        public let group: String
        public let role: Role
        /// Seconds since the unit last did something.
        public let age: TimeInterval
        /// 0...1 when known.
        public let progress: Double?

        public init(id: String, group: String, role: Role, age: TimeInterval, progress: Double?) {
            self.id = id
            self.group = group
            self.role = role
            self.age = max(0, age)
            self.progress = progress.map { min(max($0, 0), 1) }
        }
    }

    public struct Territory: Equatable, Sendable {
        public let name: String
        public let rect: CGRect
    }

    public struct Placed: Equatable, Sendable {
        public let id: String
        public let role: Role
        public let point: CGPoint
        /// Direction of travel in radians (0 points right, y grows downward).
        public let heading: Double
        /// Sight radius in points (cells inside are visible).
        public let sight: CGFloat
        /// Memory radius in points (cells inside are explored).
        public let memory: CGFloat
        /// Earlier positions on a scout's patrol, newest first. Empty for other roles.
        public let trail: [CGPoint]
    }

    public enum Cell: UInt8, Sendable {
        case fog = 0, explored = 1, visible = 2
    }

    public struct Field: Equatable, Sendable {
        public let origin: CGPoint
        public let cellSize: CGFloat
        public let cols: Int
        public let rows: Int
        public var cells: [Cell]

        public func state(col: Int, row: Int) -> Cell {
            guard col >= 0, row >= 0, col < cols, row < rows else { return .fog }
            return cells[row * cols + col]
        }

        public func rect(col: Int, row: Int) -> CGRect {
            CGRect(x: origin.x + CGFloat(col) * cellSize, y: origin.y + CGFloat(row) * cellSize,
                   width: cellSize, height: cellSize)
        }

        public func state(at p: CGPoint) -> Cell {
            guard cellSize > 0 else { return .fog }
            let c = Int(((p.x - origin.x) / cellSize).rounded(.down))
            let r = Int(((p.y - origin.y) / cellSize).rounded(.down))
            return state(col: c, row: r)
        }

        /// Share of cells currently visible.
        public var visibleFraction: Double { fraction { $0 == .visible } }
        /// Share of cells explored or visible ("charted").
        public var chartedFraction: Double { fraction { $0 != .fog } }

        private func fraction(_ match: (Cell) -> Bool) -> Double {
            guard !cells.isEmpty else { return 0 }
            return Double(cells.reduce(0) { $0 + (match($1) ? 1 : 0) }) / Double(cells.count)
        }
    }

    // MARK: Sight

    /// Sight and memory radii in cells.
    ///
    /// - Scouts see furthest, and further as they make progress.
    /// - Beacons (waiting on you) hold a steady lit area.
    /// - Idle units go dark over 30 minutes; their memory fades over 6 hours.
    /// - Done units leave charted ground but see nothing.
    public static func sight(role: Role, age: TimeInterval, progress: Double?) -> (visible: Double, explored: Double) {
        let age = max(0, age)
        switch role {
        case .scout:
            let v = 3.0 + 1.5 * (progress ?? 0.3)
            return (v, v + 1.5)
        case .beacon:
            return (2.2, 3.6)
        case .fallen:
            return (1.2, 3.0)
        case .done:
            let fade = clamp01(age / 86_400)
            return (0, 3.4 - 1.4 * fade)
        case .idle:
            let lit = 2.6 * (1 - clamp01((age - 300) / 1_500))
            let memory = max(1.0, 4.2 * (1 - clamp01(age / 21_600)))
            return (lit, max(memory, lit))
        }
    }

    // MARK: Territories

    /// Splits `rect` into one territory per group, sorted by name, in a grid whose cells stay
    /// close to square. A wide rect gives one row (strip), a tall rect one column. Leftover
    /// slots in the last row are absorbed by widening that row's territories.
    public static func territories(groups: [String], in rect: CGRect, gap: CGFloat) -> [Territory] {
        let names = Array(Set(groups)).sorted()
        guard !names.isEmpty, rect.width > 0, rect.height > 0 else { return [] }
        let n = names.count
        let aspect = Double(rect.width / rect.height)
        let cols = min(n, max(1, Int((Double(n) * aspect).squareRoot().rounded())))
        let rows = Int((Double(n) / Double(cols)).rounded(.up))
        let h = (rect.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        var out: [Territory] = []
        out.reserveCapacity(n)
        for r in 0..<rows {
            let start = r * cols
            let inRow = min(cols, n - start)
            let w = (rect.width - gap * CGFloat(inRow - 1)) / CGFloat(inRow)
            for c in 0..<inRow {
                let x = rect.minX + CGFloat(c) * (w + gap)
                let y = rect.minY + CGFloat(r) * (h + gap)
                out.append(Territory(name: names[start + c], rect: CGRect(x: x, y: y, width: w, height: h)))
            }
        }
        return out
    }

    // MARK: Placement

    /// Places every unit inside its territory on a golden-angle spiral (even spacing, stable
    /// order by id). Scouts patrol a slow figure-eight around that home; `time` drives it.
    public static func place(units: [Unit], territories: [Territory], time: TimeInterval, cellSize: CGFloat) -> [Placed] {
        var byGroup: [String: [Unit]] = [:]
        for u in units { byGroup[u.group, default: []].append(u) }
        var out: [Placed] = []
        out.reserveCapacity(units.count)
        for t in territories {
            guard let members = byGroup[t.name]?.sorted(by: { $0.id < $1.id }) else { continue }
            let n = members.count
            let inner = t.rect.insetBy(dx: min(cellSize, t.rect.width / 4), dy: min(cellSize, t.rect.height / 4))
            for (i, u) in members.enumerated() {
                let h = hash(u.id)
                let phase = Double(h % 6_283) / 1_000
                let home = spiralPoint(index: i, count: n, phase: phase, in: inner)
                let s = sight(role: u.role, age: u.age, progress: u.progress)
                var point = home
                var heading = phase
                var trail: [CGPoint] = []
                if u.role == .scout {
                    let amp = max(cellSize, min(inner.width, inner.height) * 0.22)
                    let period = 48 + Double(h % 31)
                    point = clamp(patrol(home: home, amp: amp, period: period, phase: phase, t: time), to: inner)
                    let ahead = clamp(patrol(home: home, amp: amp, period: period, phase: phase, t: time + 0.5), to: inner)
                    if ahead != point { heading = atan2(Double(ahead.y - point.y), Double(ahead.x - point.x)) }
                    trail = (1...trailSamples).map {
                        clamp(patrol(home: home, amp: amp, period: period, phase: phase,
                                     t: time - Double($0) * trailStep), to: inner)
                    }
                }
                out.append(Placed(id: u.id, role: u.role, point: point, heading: heading,
                                  sight: CGFloat(s.visible) * cellSize, memory: CGFloat(s.explored) * cellSize,
                                  trail: trail))
            }
        }
        return out
    }

    public static let trailSamples = 8
    public static let trailStep: TimeInterval = 4

    static func spiralPoint(index: Int, count: Int, phase: Double, in rect: CGRect) -> CGPoint {
        guard count > 1 else { return CGPoint(x: rect.midX, y: rect.midY) }
        let r = ((Double(index) + 0.5) / Double(count)).squareRoot() * 0.5
        let a = Double(index) * 2.399_963_229_728_653 + phase
        return CGPoint(x: rect.midX + CGFloat(r * cos(a)) * rect.width,
                       y: rect.midY + CGFloat(r * sin(a)) * rect.height)
    }

    static func patrol(home: CGPoint, amp: CGFloat, period: Double, phase: Double, t: TimeInterval) -> CGPoint {
        let a = (t / period) * 2 * .pi + phase
        return CGPoint(x: home.x + amp * CGFloat(sin(a)), y: home.y + amp * 0.5 * CGFloat(sin(2 * a)))
    }

    // MARK: Fog field

    /// Rasterises sight and memory into cells covering `rect`. A cell is lit when its centre
    /// lies inside any unit's sight; explored when inside any memory radius or near a scout's
    /// trail. Only cells under each unit's bounding box are visited.
    public static func field(placed: [Placed], in rect: CGRect, cellSize: CGFloat) -> Field {
        let size = max(cellSize, 1)
        let cols = max(0, Int((rect.width / size).rounded(.down)))
        let rows = max(0, Int((rect.height / size).rounded(.down)))
        // Centre the grid in the rect.
        let origin = CGPoint(x: rect.minX + (rect.width - CGFloat(cols) * size) / 2,
                             y: rect.minY + (rect.height - CGFloat(rows) * size) / 2)
        var f = Field(origin: origin, cellSize: size, cols: cols, rows: rows,
                      cells: Array(repeating: .fog, count: cols * rows))
        guard cols > 0, rows > 0 else { return f }

        func stamp(_ c: CGPoint, _ radius: CGFloat, _ value: Cell) {
            guard radius > 0 else { return }
            let r2 = radius * radius
            let c0 = max(0, Int(((c.x - radius - origin.x) / size).rounded(.down)))
            let c1 = min(cols - 1, Int(((c.x + radius - origin.x) / size).rounded(.down)))
            let r0 = max(0, Int(((c.y - radius - origin.y) / size).rounded(.down)))
            let r1 = min(rows - 1, Int(((c.y + radius - origin.y) / size).rounded(.down)))
            guard c0 <= c1, r0 <= r1 else { return }
            for row in r0...r1 {
                let cy = origin.y + (CGFloat(row) + 0.5) * size - c.y
                for col in c0...c1 {
                    let cx = origin.x + (CGFloat(col) + 0.5) * size - c.x
                    if cx * cx + cy * cy <= r2 {
                        let i = row * cols + col
                        if f.cells[i].rawValue < value.rawValue { f.cells[i] = value }
                    }
                }
            }
        }

        for p in placed {
            stamp(p.point, p.memory, .explored)
            for q in p.trail { stamp(q, p.sight * 0.8, .explored) }
        }
        for p in placed { stamp(p.point, p.sight, .visible) }
        return f
    }

    /// Edges between cells of different reveal level, for drawing the fog line.
    /// Returns segments where one side is at least `level` and the other is below it.
    public static func frontier(_ f: Field, level: Cell) -> [(CGPoint, CGPoint)] {
        var segs: [(CGPoint, CGPoint)] = []
        guard f.cols > 0, f.rows > 0 else { return segs }
        func lit(_ c: Int, _ r: Int) -> Bool {
            guard c >= 0, r >= 0, c < f.cols, r < f.rows else { return false }
            return f.cells[r * f.cols + c].rawValue >= level.rawValue
        }
        let s = f.cellSize, o = f.origin
        for r in 0...f.rows {
            for c in 0...f.cols {
                let x = o.x + CGFloat(c) * s, y = o.y + CGFloat(r) * s
                let here = lit(c, r)
                if c < f.cols, here != lit(c, r - 1) {
                    segs.append((CGPoint(x: x, y: y), CGPoint(x: x + s, y: y)))
                }
                if r < f.rows, here != lit(c - 1, r) {
                    segs.append((CGPoint(x: x, y: y), CGPoint(x: x, y: y + s)))
                }
            }
        }
        return segs
    }

    // MARK: Hit testing

    /// The id of the unit nearest `p` within `radius`, if any.
    public static func hit(_ p: CGPoint, in placed: [Placed], radius: CGFloat) -> String? {
        var best: (String, CGFloat)?
        for u in placed {
            let dx = u.point.x - p.x, dy = u.point.y - p.y
            let d = dx * dx + dy * dy
            if d <= radius * radius, d < (best?.1 ?? .infinity) { best = (u.id, d) }
        }
        return best?.0
    }

    // MARK: Helpers

    /// FNV-1a: stable across launches, unlike `Hasher`.
    public static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 }
        return h
    }

    static func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }

    static func clamp(_ p: CGPoint, to r: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, r.minX), r.maxX), y: min(max(p.y, r.minY), r.maxY))
    }
}
