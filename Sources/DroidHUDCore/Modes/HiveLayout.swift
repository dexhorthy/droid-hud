import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Which way the comb grows inside its rectangle.
public enum HiveShape: String, Equatable, Sendable {
    /// Rings spiralling out from the middle (compact, regular, large).
    case comb
    /// A horizontal band a few rows tall, filled left to right (strip).
    case band
    /// A vertical band a few columns wide, filled top to bottom (column).
    case column
}

/// A fitted honeycomb. Cells are pointy-top hexagons with circumradius `radius`.
///
/// `centers` is ordered by rank: the first droid goes in `centers[0]`, and so on.
/// Cells `0..<capacity` are the hive's capacity (occupied plus empty);
/// cells from `capacity` on are frame cells that only fill out the space.
public struct HiveGrid: Equatable, Sendable {
    public let radius: CGFloat
    public let centers: [CGPoint]
    public let capacity: Int

    public init(radius: CGFloat, centers: [CGPoint], capacity: Int) {
        self.radius = radius
        self.centers = centers
        self.capacity = min(capacity, centers.count)
    }

    public static let empty = HiveGrid(radius: 0, centers: [], capacity: 0)

    /// The cell containing `p`, if any. Cells tile the plane, so the nearest centre
    /// is the containing cell whenever the point is within one circumradius.
    public func hitTest(_ p: CGPoint) -> Int? {
        guard radius > 0 else { return nil }
        var best: Int?
        var bestD = CGFloat.greatestFiniteMagnitude
        for (i, c) in centers.enumerated() {
            let dx = p.x - c.x, dy = p.y - c.y
            let d = dx * dx + dy * dy
            if d < bestD { bestD = d; best = i }
        }
        guard let b = best, bestD.squareRoot() <= radius else { return nil }
        return HiveLayout.hexContains(p, center: centers[b], radius: radius) ? b : nil
    }
}

public enum HiveLayout {
    public static let sqrt3 = CGFloat(3).squareRoot()

    // MARK: Capacity

    /// Cells in a hexagon of `rings` rings around one centre cell: 1, 7, 19, 37, 61, 91…
    public static func centeredHexNumber(rings k: Int) -> Int { 3 * k * (k + 1) + 1 }

    /// Rings needed so the hive has room for every droid plus at least one empty cell.
    public static func rings(for droids: Int) -> Int {
        var k = 0
        while centeredHexNumber(rings: k) < droids + 1 { k += 1 }
        return max(k, 1)
    }

    /// Capacity of the hive for `droids`: the next full hexagon with a free cell.
    public static func capacity(for droids: Int) -> Int { centeredHexNumber(rings: rings(for: droids)) }

    // MARK: Axial coordinates

    static let directions: [(Int, Int)] = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)]

    /// Axial coordinates in spiral order: centre first, then each ring clockwise.
    public static func spiral(rings: Int) -> [(q: Int, r: Int)] {
        var out: [(q: Int, r: Int)] = [(0, 0)]
        guard rings > 0 else { return out }
        for k in 1...rings {
            var q = directions[4].0 * k, r = directions[4].1 * k
            for side in 0..<6 {
                for _ in 0..<k {
                    out.append((q, r))
                    q += directions[side].0
                    r += directions[side].1
                }
            }
        }
        return out
    }

    public static func hexDistance(q: Int, r: Int) -> Int { (abs(q) + abs(r) + abs(q + r)) / 2 }

    /// Pixel offset of an axial cell from the origin cell, pointy-top.
    public static func offset(q: Int, r: Int, radius: CGFloat) -> CGPoint {
        CGPoint(x: radius * sqrt3 * (CGFloat(q) + CGFloat(r) / 2), y: radius * 1.5 * CGFloat(r))
    }

    // MARK: Fitting

    /// Fits a hive for `droids` into `rect`.
    /// - Parameters:
    ///   - maxRadius: caps the cell size so a single droid doesn't become one giant cell.
    ///   - fillFrame: also return frame cells that tile the rest of the rectangle.
    public static func grid(droids: Int, in rect: CGRect, shape: HiveShape,
                            maxRadius: CGFloat = 36, fillFrame: Bool = true) -> HiveGrid {
        guard rect.width > 4, rect.height > 4 else { return .empty }
        switch shape {
        case .comb: return comb(droids: droids, in: rect, maxRadius: maxRadius, fillFrame: fillFrame)
        case .band: return band(droids: droids, in: rect, horizontal: true, maxRadius: maxRadius, fillFrame: fillFrame)
        case .column: return band(droids: droids, in: rect, horizontal: false, maxRadius: maxRadius, fillFrame: fillFrame)
        }
    }

    static func comb(droids: Int, in rect: CGRect, maxRadius: CGFloat, fillFrame: Bool) -> HiveGrid {
        let k = rings(for: droids)
        let cap = centeredHexNumber(rings: k)
        // A k-ring hexagon is sqrt3*(2k+1) radii wide and (3k+2) radii tall.
        let r = min(maxRadius, rect.width / (sqrt3 * CGFloat(2 * k + 1)), rect.height / CGFloat(3 * k + 2))
        guard r > 0.5 else { return .empty }
        let mid = CGPoint(x: rect.midX, y: rect.midY)
        var centers = spiral(rings: k).map { c -> CGPoint in
            let o = offset(q: c.q, r: c.r, radius: r)
            return CGPoint(x: mid.x + o.x, y: mid.y + o.y)
        }
        if fillFrame {
            let halfW = sqrt3 / 2 * r
            let qSpan = Int((rect.width / (sqrt3 * r)).rounded(.up)) + 2
            let rSpan = Int((rect.height / (1.5 * r)).rounded(.up)) + 2
            var frame: [(d: Int, a: Double, p: CGPoint)] = []
            for rr in -rSpan...rSpan {
                for q in (-qSpan - rSpan)...(qSpan + rSpan) {
                    let d = hexDistance(q: q, r: rr)
                    guard d > k else { continue }
                    let o = offset(q: q, r: rr, radius: r)
                    let p = CGPoint(x: mid.x + o.x, y: mid.y + o.y)
                    guard p.x - halfW >= rect.minX - 0.01, p.x + halfW <= rect.maxX + 0.01,
                          p.y - r >= rect.minY - 0.01, p.y + r <= rect.maxY + 0.01 else { continue }
                    frame.append((d, atan2(Double(o.y), Double(o.x)), p))
                }
            }
            frame.sort { $0.d != $1.d ? $0.d < $1.d : $0.a < $1.a }
            centers += frame.map(\.p)
        }
        return HiveGrid(radius: r, centers: centers, capacity: cap)
    }

    /// Picks how many rows (or columns) a band needs to give the largest cells.
    /// Returns (lanes, radius).
    public static func bestLanes(cells: Int, along: CGFloat, across: CGFloat, horizontal: Bool,
                                 maxLanes: Int = 4, maxRadius: CGFloat) -> (lanes: Int, radius: CGFloat) {
        var best = (lanes: 1, radius: CGFloat(0))
        for lanes in 1...max(1, maxLanes) {
            let perLane = Int((Double(cells) / Double(lanes)).rounded(.up))
            let stagger: CGFloat = lanes > 1 ? 0.5 : 0
            let r: CGFloat
            if horizontal {
                // Rows of pointy-top hexes: rows stack by 1.5r, columns step sqrt3*r.
                let rAcross = across / (1.5 * CGFloat(lanes - 1) + 2)
                let rAlong = along / (sqrt3 * (CGFloat(perLane) + stagger))
                r = min(rAcross, rAlong, maxRadius)
            } else {
                let rAcross = across / (sqrt3 * (CGFloat(lanes) + stagger))
                let rAlong = along / (1.5 * CGFloat(perLane - 1) + 2)
                r = min(rAcross, rAlong, maxRadius)
            }
            if r > best.radius + 0.01 { best = (lanes, r) }
        }
        return best
    }

    static func band(droids: Int, in rect: CGRect, horizontal: Bool,
                     maxRadius: CGFloat, fillFrame: Bool) -> HiveGrid {
        let cap = capacity(for: droids)
        let along = horizontal ? rect.width : rect.height
        let across = horizontal ? rect.height : rect.width
        let (lanes, r) = bestLanes(cells: cap, along: along, across: across,
                                   horizontal: horizontal, maxRadius: maxRadius)
        guard r > 0.5 else { return .empty }
        let w = sqrt3 * r
        let stagger: CGFloat = lanes > 1 ? 0.5 : 0
        let perLaneNeeded = Int((Double(cap) / Double(lanes)).rounded(.up))
        let perLaneFit: Int
        if horizontal {
            perLaneFit = max(perLaneNeeded, Int((along / w - stagger + 0.001).rounded(.down)))
        } else {
            perLaneFit = max(perLaneNeeded, Int(((along - 2 * r) / (1.5 * r) + 1.001).rounded(.down)))
        }
        let slots = fillFrame ? perLaneFit : perLaneNeeded
        // Centre the block of cells in the rect.
        let blockW: CGFloat, blockH: CGFloat
        if horizontal {
            blockW = w * (CGFloat(slots) + stagger)
            blockH = r * (1.5 * CGFloat(lanes - 1) + 2)
        } else {
            blockW = w * (CGFloat(lanes) + stagger)
            blockH = r * (1.5 * CGFloat(slots - 1) + 2)
        }
        let ox = rect.minX + (rect.width - blockW) / 2
        let oy = rect.minY + (rect.height - blockH) / 2
        var centers: [CGPoint] = []
        centers.reserveCapacity(slots * lanes)
        for s in 0..<slots {
            for l in 0..<lanes {
                // Horizontal: lane = row, slot = column (filled column by column).
                // Vertical: lane = column, slot = row (filled row by row).
                let row = horizontal ? l : s
                let col = horizontal ? s : l
                let shift: CGFloat = (row % 2 == 1) ? w / 2 : 0
                centers.append(CGPoint(x: ox + w / 2 + CGFloat(col) * w + shift,
                                       y: oy + r + CGFloat(row) * 1.5 * r))
            }
        }
        return HiveGrid(radius: r, centers: centers, capacity: cap)
    }

    // MARK: Hexagon geometry

    /// Corners of a pointy-top hexagon, clockwise from the top vertex (screen coordinates, y down).
    public static func corners(center c: CGPoint, radius r: CGFloat) -> [CGPoint] {
        (0..<6).map { i in
            let a = (-90.0 + 60.0 * Double(i)) * Double.pi / 180
            return CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
        }
    }

    public static func hexContains(_ p: CGPoint, center c: CGPoint, radius r: CGFloat) -> Bool {
        let dx = abs(p.x - c.x), dy = abs(p.y - c.y)
        let inner = sqrt3 / 2 * r
        guard dx <= inner + 0.0001, dy <= r + 0.0001 else { return false }
        // Upper slanted edge: from (0, r) to (inner, r/2).
        return dy <= r - dx / sqrt3 + 0.0001
    }

    /// The point a `fraction` of the way around the perimeter, starting at the top vertex.
    public static func perimeterPoint(_ fraction: Double, center: CGPoint, radius: CGFloat) -> CGPoint {
        let f = fraction - fraction.rounded(.down)
        let pts = corners(center: center, radius: radius)
        let pos = f * 6
        let i = min(Int(pos), 5)
        let t = CGFloat(pos - Double(i))
        let a = pts[i], b = pts[(i + 1) % 6]
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    /// A polyline along the perimeter from `start` covering `length` (both as fractions of the
    /// perimeter), with every corner it passes included so the stroke hugs the hexagon.
    public static func perimeterRun(start: Double, length: Double, center: CGPoint, radius: CGFloat) -> [CGPoint] {
        let len = max(0, min(1, length))
        let s = (start - start.rounded(.down)) * 6
        let e = s + len * 6
        var pts = [perimeterPoint(s / 6, center: center, radius: radius)]
        var k = s.rounded(.down) + 1
        while k < e {
            pts.append(perimeterPoint(k / 6, center: center, radius: radius))
            k += 1
        }
        pts.append(perimeterPoint(e / 6, center: center, radius: radius))
        return pts
    }

    // MARK: Droid semantics

    /// How full a droid's cell is, 0...1. Real progress wins; otherwise age fills the cell
    /// asymptotically (half full at `halfLife`), so it never looks finished until it is done.
    public static func fillLevel(progress: Double?, startedAt: Date?, now: Date, isDone: Bool,
                                 halfLife: TimeInterval = 45 * 60) -> Double {
        if isDone { return 1 }
        if let p = progress, p.isFinite { return min(1, max(0.04, p)) }
        guard let s = startedAt else { return 0.08 }
        let t = max(0, now.timeIntervalSince(s))
        return min(0.92, max(0.04, t / (t + halfLife)))
    }

    /// A working droid hums only while it has shown recent activity.
    public static func hums(isWorking: Bool, lastActivity: Date?, now: Date,
                            staleAfter: TimeInterval = 10 * 60) -> Bool {
        guard isWorking else { return false }
        guard let last = lastActivity else { return true }
        return now.timeIntervalSince(last) < staleAfter
    }

    /// Sort rank by status raw value: what needs you sits at the centre of the hive.
    public static func rank(status: String) -> Int {
        switch status {
        case "waiting": return 0
        case "error": return 1
        case "working": return 2
        case "idle": return 3
        case "done": return 4
        default: return 5
        }
    }

    /// A stable 0..<1 phase per id (FNV-1a), so hum arcs don't all march in step.
    /// `hashValue` is seeded per process and would reshuffle on every launch.
    public static func phase(for id: String) -> Double {
        var h: UInt64 = 0xcbf29ce484222325
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Double(h % 10_000) / 10_000
    }

    /// Current position of a hum arc: one lap of the cell every `period` seconds.
    public static func humStart(id: String, time: TimeInterval, period: TimeInterval = 2.8) -> Double {
        let raw = time / period + phase(for: id)
        return raw - raw.rounded(.down)
    }

    public static func ageLabel(from start: Date?, to now: Date) -> String {
        guard let s = start else { return "—" }
        let t = max(0, now.timeIntervalSince(s))
        if t < 60 { return "<1m" }
        if t < 3600 { return "\(Int(t / 60))m" }
        if t < 86_400 { return "\(Int(t / 3600))h" }
        return "\(Int(t / 86_400))d"
    }

    public static func truncate(_ s: String, maxChars: Int) -> String {
        guard maxChars > 0 else { return "" }
        guard s.count > maxChars else { return s }
        if maxChars == 1 { return "…" }
        return String(s.prefix(maxChars - 1)) + "…"
    }
}
