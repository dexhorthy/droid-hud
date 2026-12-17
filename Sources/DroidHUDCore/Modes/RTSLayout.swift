import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One droid as the RTS map sees it.
public struct RTSUnit: Equatable {
    public let id: String
    public let group: String?
    public let status: ModeStatus

    public init(id: String, group: String?, status: ModeStatus) {
        self.id = id; self.group = group; self.status = status
    }
}

/// A workstream's base: the building, its resource field, the gate where units queue for you, and a rally point.
public struct RTSBase: Equatable {
    public let name: String?
    /// 1-based control group number (workstreams alphabetically, ungrouped last).
    public let group: Int
    public let cell: CGRect
    public let base: CGRect
    public let field: CGPoint
    public let fieldRadius: CGFloat
    public let gate: CGPoint
    public let rally: CGPoint
}

public struct RTSPlacedUnit: Equatable {
    public let id: String
    public let status: ModeStatus
    public let group: Int
    public let point: CGPoint
    /// Unit faces this way (radians, 0 = east) so working units point along their route.
    public let heading: Double
}

public struct RTSMap: Equatable {
    public let world: CGSize
    public let bases: [RTSBase]
    public let units: [RTSPlacedUnit]
    /// Done units that don't fit inside their base, by group number.
    public let overflow: [Int: Int]
}

public enum RTSLayout {
    /// One shuttle round trip (base → field → base), in seconds. Slow on purpose.
    public static let tripPeriod: TimeInterval = 12

    /// Workstream names in control-group order: alphabetical, ungrouped (nil) last.
    public static func groups(_ units: [RTSUnit]) -> [String?] {
        var seen = Set<String?>()
        let names = units.map(\.group).filter { seen.insert($0).inserted }
        return names.sorted { a, b in
            switch (a, b) {
            case let (x?, y?): return x.localizedCaseInsensitiveCompare(y) == .orderedAscending
            case (_?, nil): return true
            default: return false
            }
        }
    }

    /// Columns for `n` cells in a space of this aspect ratio, so cells stay roughly square.
    public static func columns(for n: Int, aspect: Double) -> Int {
        guard n > 0 else { return 1 }
        let c = Int((Double(n) * max(aspect, 0.05)).squareRoot().rounded())
        return min(max(1, c), n)
    }

    /// The world size: the view itself, grown so every base cell is at least `minCell`.
    public static func worldSize(view: CGSize, groupCount: Int, minCell: CGSize) -> CGSize {
        let n = max(groupCount, 1)
        let cols = columns(for: n, aspect: Double(view.width / max(view.height, 1)))
        let rows = (n + cols - 1) / cols
        return CGSize(width: max(view.width, minCell.width * CGFloat(cols)),
                      height: max(view.height, minCell.height * CGFloat(rows)))
    }

    public static func map(_ units: [RTSUnit], world: CGSize, at time: TimeInterval?) -> RTSMap {
        let names = groups(units)
        let n = max(names.count, 1)
        let cols = columns(for: n, aspect: Double(world.width / max(world.height, 1)))
        let rows = (n + cols - 1) / cols
        let cw = world.width / CGFloat(cols), ch = world.height / CGFloat(rows)
        var bases: [RTSBase] = []
        for (i, name) in names.enumerated() {
            let cell = CGRect(x: CGFloat(i % cols) * cw, y: CGFloat(i / cols) * ch, width: cw, height: ch)
            let side = min(max(min(cw, ch) * 0.2, 18), 40)
            let bc = CGPoint(x: cell.minX + cw * 0.32, y: cell.midY + ch * 0.06)
            let base = CGRect(x: bc.x - side / 2, y: bc.y - side / 2, width: side, height: side)
            let field = CGPoint(x: cell.minX + cw * 0.76, y: cell.midY - ch * 0.14)
            bases.append(RTSBase(name: name, group: i + 1, cell: cell, base: base, field: field,
                                 fieldRadius: min(cw, ch) * 0.1,
                                 gate: CGPoint(x: base.midX, y: base.maxY + 9),
                                 rally: CGPoint(x: base.minX - 12, y: base.minY + 3)))
        }
        let index = Dictionary(names.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
        var placed: [RTSPlacedUnit] = []
        var overflow: [Int: Int] = [:]
        for (gi, name) in names.enumerated() {
            let b = bases[gi]
            let members = units.filter { index[$0.group] == gi }.sorted { $0.id < $1.id }
            var slot: [ModeStatus: Int] = [:]
            for u in members {
                let k = slot[u.status, default: 0]
                slot[u.status] = k + 1
                switch u.status {
                case .working:
                    let p = shuttle(u.id, base: b, lane: k, time: time)
                    placed.append(RTSPlacedUnit(id: u.id, status: u.status, group: b.group, point: p.point, heading: p.heading))
                case .waiting:
                    // Queue left to right under the gate.
                    let queued = min(members.filter { $0.status == .waiting }.count - (k / 5) * 5, 5)
                    let x = b.gate.x + (CGFloat(k % 5) - CGFloat(queued - 1) / 2) * 10
                    let y = b.gate.y + CGFloat(k / 5) * 10
                    placed.append(RTSPlacedUnit(id: u.id, status: u.status, group: b.group, point: CGPoint(x: x, y: y), heading: -.pi / 2))
                case .idle:
                    // Rally formation: columns of 3, growing away from the base.
                    let p = CGPoint(x: b.rally.x - CGFloat(k / 3) * 9, y: b.rally.y + CGFloat(k % 3) * 9)
                    placed.append(RTSPlacedUnit(id: u.id, status: u.status, group: b.group, point: p, heading: 0))
                case .error:
                    // Stranded beyond the field, fanned out on an arc.
                    let a = -0.9 + Double(k) * 0.55
                    let r = b.fieldRadius + 16 + CGFloat(k / 5) * 8
                    let p = CGPoint(x: b.field.x + CGFloat(cos(a)) * r, y: b.field.y + CGFloat(sin(a)) * r)
                    placed.append(RTSPlacedUnit(id: u.id, status: u.status, group: b.group, point: p, heading: a))
                case .done:
                    let per = max(1, Int((b.base.width - 6) / 7))
                    if k < per * per {
                        let p = CGPoint(x: b.base.minX + 3 + 3.5 + CGFloat(k % per) * 7,
                                        y: b.base.minY + 3 + 3.5 + CGFloat(k / per) * 7)
                        placed.append(RTSPlacedUnit(id: u.id, status: u.status, group: b.group, point: p, heading: 0))
                    } else {
                        overflow[b.group, default: 0] += 1
                    }
                }
            }
            _ = name
        }
        return RTSMap(world: world, bases: bases, units: placed, overflow: overflow)
    }

    /// Where a working unit is on its base ↔ field route. With no `time` (Reduce Motion) it holds a fixed, spread-out spot.
    public static func shuttle(_ id: String, base b: RTSBase, lane: Int, time: TimeInterval?) -> (point: CGPoint, heading: Double) {
        let offset = Double(hash(id) % 1000) / 1000
        let phase = time.map { ($0 / tripPeriod + offset).truncatingRemainder(dividingBy: 1) } ?? offset
        let outbound = phase < 0.5
        let t = outbound ? phase * 2 : 2 - phase * 2
        let start = CGPoint(x: b.base.maxX + 4, y: b.base.midY)
        let end = CGPoint(x: b.field.x - b.fieldRadius, y: b.field.y)
        let dx = end.x - start.x, dy = end.y - start.y
        let len = max(hypot(Double(dx), Double(dy)), 1)
        // Lanes sit side by side across the route so units don't stack.
        let lateral = CGFloat((lane % 4) - 1) * 6 - 3
        let nx = CGFloat(-Double(dy) / len), ny = CGFloat(Double(dx) / len)
        let p = CGPoint(x: start.x + dx * CGFloat(t) + nx * lateral, y: start.y + dy * CGFloat(t) + ny * lateral)
        let heading = atan2(Double(dy), Double(dx)) + (outbound ? 0 : .pi)
        return (p, heading)
    }

    /// Ids of units inside a selection rectangle (any drag direction).
    public static func select(_ units: [RTSPlacedUnit], in rect: CGRect) -> [String] {
        let r = rect.standardized
        return units.filter { r.contains($0.point) }.map(\.id)
    }

    /// Id of the nearest unit within `tolerance`.
    public static func hitTest(_ units: [RTSPlacedUnit], at p: CGPoint, tolerance: CGFloat) -> String? {
        var best: (String, Double)?
        for u in units {
            let d = hypot(Double(u.point.x - p.x), Double(u.point.y - p.y))
            if d <= Double(tolerance), d < (best?.1 ?? .infinity) { best = (u.id, d) }
        }
        return best?.0
    }

    /// Camera origin that centres on `focus`, clamped so the viewport stays inside the world.
    public static func camera(centeredOn focus: CGPoint, viewport: CGSize, world: CGSize) -> CGPoint {
        CGPoint(x: min(max(focus.x - viewport.width / 2, 0), max(world.width - viewport.width, 0)),
                y: min(max(focus.y - viewport.height / 2, 0), max(world.height - viewport.height, 0)))
    }

    /// Compact token count: `950`, `12.4K`, `1.2M`.
    public static func tokens(_ n: Int) -> String {
        if n < 1000 { return "\(n)" }
        if n < 1_000_000 { return String(format: n < 100_000 ? "%.1fK" : "%.0fK", Double(n) / 1000) }
        return String(format: "%.1fM", Double(n) / 1_000_000)
    }

    static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }
}
