import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Galaxy layout for the Star Map mode: each workstream is a star system, its droids are planets on
/// concentric orbit rings. Pure maths so it runs and tests on Linux.
public enum StarMapLayout {
    public static let unassigned = "unassigned"

    public enum LabelSide: String, Sendable { case below, right }

    public struct Planet: Equatable, Sendable {
        public let id: String
        public let ring: Int
        public let position: CGPoint
    }

    public struct System: Equatable, Sendable {
        public let name: String
        public let center: CGPoint
        public let radius: CGFloat
        /// Radii of the orbit rings that hold at least one planet.
        public let rings: [CGFloat]
        public let planets: [Planet]
        /// Droids that didn't fit on the rings.
        public let overflow: Int
        public let droidCount: Int
        public let waiting: Int
        public let labelSide: LabelSide
        public let showLabel: Bool
        /// Room the label may take before it truncates.
        public let labelWidth: CGFloat
    }

    /// Droids grouped by workstream: biggest system first, then by name; unassigned droids last.
    /// Within a system the most urgent droids come first, so they land on the inner ring.
    public static func groups(_ droids: [ModeDroid]) -> [(name: String, droids: [ModeDroid])] {
        var byName: [String: [ModeDroid]] = [:]
        for d in droids { byName[d.workstream ?? unassigned, default: []].append(d) }
        let sorted = byName.map { (name: $0.key, droids: $0.value.sorted(by: urgencyOrder)) }
        return sorted.sorted { a, b in
            if (a.name == unassigned) != (b.name == unassigned) { return b.name == unassigned }
            if a.droids.count != b.droids.count { return a.droids.count > b.droids.count }
            return a.name < b.name
        }
    }

    static func urgencyOrder(_ a: ModeDroid, _ b: ModeDroid) -> Bool {
        if a.status.urgency != b.status.urgency { return a.status.urgency < b.status.urgency }
        return a.id < b.id
    }

    /// Planet dot radius for a size class.
    public static func planetRadius(_ sizeClass: HUDSizeClass) -> CGFloat {
        switch sizeClass {
        case .strip, .compact, .column: return 2.5
        case .regular: return 3
        case .large: return 3.5
        }
    }

    /// Ring radii as fractions of the system radius, by how many rings a system needs.
    /// Fewer rings sit further out, so a small system still fills its slot.
    public static let ringFractions: [[CGFloat]] = [[0.8], [0.5, 0.9], [0.42, 0.71, 1.0]]

    static func capacity(radius: CGFloat, fraction: CGFloat, gap: CGFloat) -> Int {
        max(1, Int((2 * .pi * radius * fraction / gap).rounded(.down)))
    }

    /// Lays out every system inside `size`, keeping `inset` clear at the edges.
    public static func layout(droids: [ModeDroid], size: CGSize, sizeClass: HUDSizeClass,
                              inset: CGFloat = 12) -> [System] {
        let gs = groups(droids)
        guard !gs.isEmpty, size.width > 2 * inset, size.height > 2 * inset else { return [] }
        let rect = CGRect(x: inset, y: inset, width: size.width - 2 * inset, height: size.height - 2 * inset)
        let pr = planetRadius(sizeClass)
        let slots: [Slot]
        switch sizeClass {
        case .strip: slots = stripSlots(count: gs.count, in: rect)
        case .column: slots = columnSlots(count: gs.count, in: rect)
        case .compact: slots = gridSlots(count: gs.count, in: rect)
        default: slots = galaxySlots(count: gs.count, in: rect, maxRadius: sizeClass == .large ? 120 : 80)
        }
        return zip(gs, slots).map { g, s in
            system(name: g.name, droids: g.droids, center: s.center, radius: s.radius, planetRadius: pr,
                   side: s.side, showLabel: s.showLabel, labelWidth: s.labelWidth)
        }
    }

    static func system(name: String, droids: [ModeDroid], center: CGPoint, radius: CGFloat,
                       planetRadius pr: CGFloat, side: LabelSide, showLabel: Bool, labelWidth: CGFloat) -> System {
        let gap = pr * 2 + 4
        var planets: [Planet] = []
        var rings: [CGFloat] = []
        var rest = droids[...]
        let seed = stableHash(name)
        let fractions = ringFractions.first { set in
            set.reduce(0) { $0 + capacity(radius: radius, fraction: $1, gap: gap) } >= droids.count
        } ?? ringFractions[ringFractions.count - 1]
        for (j, f) in fractions.enumerated() where !rest.isEmpty {
            let rr = radius * f
            let capacity = capacity(radius: radius, fraction: f, gap: gap)
            let here = rest.prefix(capacity)
            rest = rest.dropFirst(here.count)
            rings.append(rr)
            let offset = Double(seed % 360) * .pi / 180 + Double(j) * 0.9
            for (i, d) in here.enumerated() {
                let a = offset + 2 * .pi * Double(i) / Double(here.count)
                planets.append(Planet(id: d.id, ring: j,
                                      position: CGPoint(x: center.x + rr * CGFloat(cos(a)),
                                                        y: center.y + rr * CGFloat(sin(a)))))
            }
        }
        return System(name: name, center: center, radius: radius, rings: rings, planets: planets,
                      overflow: rest.count, droidCount: droids.count,
                      waiting: droids.filter { $0.status == .waiting }.count, labelSide: side, showLabel: showLabel,
                      labelWidth: labelWidth)
    }

    typealias Slot = (center: CGPoint, radius: CGFloat, side: LabelSide, showLabel: Bool, labelWidth: CGFloat)

    /// Systems in a row, labels to the right of each.
    static func stripSlots(count n: Int, in rect: CGRect) -> [Slot] {
        let slot = rect.width / CGFloat(n)
        let labelRoom: CGFloat = 72
        let showLabel = slot >= 2 * 12 + labelRoom
        let r = max(6, min(rect.height / 2, 26, (slot - (showLabel ? labelRoom : 8)) / 2))
        return (0..<n).map { i in
            let x0 = rect.minX + CGFloat(i) * slot
            return (CGPoint(x: x0 + r, y: rect.midY), r, .right, showLabel, max(0, slot - 2 * r - 20))
        }
    }

    /// Systems in an even grid, label below each; for small square windows where a spiral crowds.
    static func gridSlots(count n: Int, in rect: CGRect) -> [Slot] {
        let labelRoom: CGFloat = 16
        let cols = max(1, Int((Double(n) * Double(rect.width / rect.height)).squareRoot().rounded(.up)))
        let rows = Int((Double(n) / Double(cols)).rounded(.up))
        let cw = rect.width / CGFloat(cols), ch = rect.height / CGFloat(rows)
        let r = max(6, min(cw / 2 - 6, (ch - labelRoom) / 2 - 4, 80))
        return (0..<n).map { i in
            let row = i / cols, col = i % cols
            // Center a short last row.
            let inRow = row == rows - 1 ? n - row * cols : cols
            let x0 = rect.minX + (rect.width - CGFloat(inRow) * cw) / 2
            let c = CGPoint(x: x0 + (CGFloat(col) + 0.5) * cw, y: rect.minY + CGFloat(row) * ch + (ch - labelRoom) / 2)
            return (c, r, .below, true, cw - 4)
        }
    }

    /// Systems stacked top to bottom, each label below its system.
    static func columnSlots(count n: Int, in rect: CGRect) -> [Slot] {
        let labelRoom: CGFloat = 16
        let slot = rect.height / CGFloat(n)
        let r = max(6, min(rect.width / 2, (slot - labelRoom) / 2 - 4, 90))
        return (0..<n).map { i in
            let top = rect.minY + CGFloat(i) * slot
            let y = top + (slot - labelRoom) / 2
            return (CGPoint(x: rect.midX, y: y), r, .below, slot >= 2 * 6 + labelRoom, rect.width)
        }
    }

    /// Systems on a sunflower (Vogel) spiral, scaled to fill the rect, labels below.
    static func galaxySlots(count n: Int, in rect: CGRect, maxRadius: CGFloat) -> [Slot] {
        let labelRoom: CGFloat = 16
        if n == 1 {
            let r = max(6, min(rect.width / 2, (rect.height - labelRoom) / 2, maxRadius))
            return [(CGPoint(x: rect.midX, y: rect.minY + (rect.height - labelRoom) / 2), r, .below, true, rect.width)]
        }
        let golden = Double.pi * (3 - 5.0.squareRoot())
        let pts = (0..<n).map { k -> CGPoint in
            let r = (Double(k) + 0.5).squareRoot()
            let a = Double(k) * golden
            return CGPoint(x: r * cos(a), y: r * sin(a))
        }
        var minD = CGFloat.infinity
        for i in 0..<n { for j in (i + 1)..<n { minD = min(minD, hypot(pts[i].x - pts[j].x, pts[i].y - pts[j].y)) } }
        let unitR = minD * 0.45
        let minX = pts.map(\.x).min()! - unitR, maxX = pts.map(\.x).max()! + unitR
        let minY = pts.map(\.y).min()! - unitR, maxY = pts.map(\.y).max()! + unitR
        let avail = CGSize(width: rect.width, height: rect.height - labelRoom)
        let scale = min(avail.width / (maxX - minX), avail.height / (maxY - minY))
        let r = max(6, min(unitR * scale, maxRadius))
        let ox = rect.minX + (avail.width - (maxX - minX) * scale) / 2 - minX * scale
        let oy = rect.minY + (avail.height - (maxY - minY) * scale) / 2 - minY * scale
        let lw = min(rect.width, max(2 * r + 60, 160))
        return pts.map { (CGPoint(x: ox + $0.x * scale, y: oy + $0.y * scale), r, .below, true, lw) }
    }

    /// FNV-1a, stable across runs (unlike `hashValue`).
    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }
}
