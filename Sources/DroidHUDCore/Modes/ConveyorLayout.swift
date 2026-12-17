import Foundation

/// Conveyor layout: a factory floor where each status is a station on one serpentine belt,
/// and each droid is a crate riding through it.
public enum ConveyorLayout {
    /// Stations in the order crates flow through them.
    public static let stations: [ModeStatus] = [.idle, .working, .waiting, .error, .done]

    public static func stationName(_ s: ModeStatus) -> String {
        switch s {
        case .idle: return "Intake"
        case .working: return "Assembly"
        case .waiting: return "Inspection"
        case .error: return "Rework"
        case .done: return "Shipped"
        }
    }

    public struct Belt: Sendable {
        public let station: ModeStatus
        /// Belt centre line, in the direction crates move.
        public let start: CGPoint
        public let end: CGPoint
        /// Top-left of the station's label.
        public let label: CGPoint
        /// Crate centres, in flow order.
        public let crates: [CGPoint]
    }

    public struct Layout: Sendable {
        public let belts: [Belt]
        public let crateSize: CGFloat
        /// Turns joining one belt to the next (start and end points).
        public let turns: [(CGPoint, CGPoint)]
    }

    public static let maxCrate: CGFloat = 20

    /// `counts[i]` crates at `stations[i]`. `strip` puts every station on one straight belt.
    public static func layout(counts: [Int], in size: CGSize, strip: Bool) -> Layout {
        precondition(counts.count == stations.count, "one count per station")
        return strip ? stripLayout(counts, size) : rowsLayout(counts, size)
    }

    private static func spread(_ n: Int, from a: CGPoint, to b: CGPoint) -> [CGPoint] {
        (0..<n).map { k in
            let f = (CGFloat(k) + 0.5) / CGFloat(n)
            return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
        }
    }

    private static func rowsLayout(_ counts: [Int], _ size: CGSize) -> Layout {
        let w = max(size.width, 1), h = max(size.height, 1)
        let rowH = h / CGFloat(stations.count)
        let inset: CGFloat = 10
        let length = max(w - 2 * inset, 1)
        let busiest = CGFloat(max(counts.max() ?? 1, 1))
        let crate = max(min(maxCrate, rowH * 0.4, length / busiest * 0.8), 3)
        var belts: [Belt] = []
        var turns: [(CGPoint, CGPoint)] = []
        for (i, station) in stations.enumerated() {
            let top = CGFloat(i) * rowH
            // The label sits just above the belt; the pair is centred in the row.
            let y = top + rowH * 0.5 + 7
            let ltr = i % 2 == 0
            let start = CGPoint(x: ltr ? inset : w - inset, y: y)
            let end = CGPoint(x: ltr ? w - inset : inset, y: y)
            belts.append(Belt(station: station, start: start, end: end,
                              label: CGPoint(x: inset, y: max(top, y - crate / 2 - 3 - 15)), crates: spread(counts[i], from: start, to: end)))
            if i > 0 { turns.append((belts[i - 1].end, start)) }
        }
        return Layout(belts: belts, crateSize: crate, turns: turns)
    }

    private static func stripLayout(_ counts: [Int], _ size: CGSize) -> Layout {
        let w = max(size.width, 1), h = max(size.height, 1)
        let y = h / 2
        let inset: CGFloat = 4
        let total = max(w - 2 * inset, 1)
        // Every station keeps at least one crate's worth of belt, so an empty one still shows.
        let weights = counts.map { CGFloat(max($0, 1)) }
        let sum = weights.reduce(0, +)
        let crate = max(min(maxCrate, h * 0.45, total / sum * 0.8), 3)
        var x = inset
        var belts: [Belt] = []
        for (i, station) in stations.enumerated() {
            let len = total * weights[i] / sum
            let start = CGPoint(x: x, y: y), end = CGPoint(x: x + len, y: y)
            belts.append(Belt(station: station, start: start, end: end, label: CGPoint(x: x, y: 0),
                              crates: spread(counts[i], from: start, to: end)))
            x += len
        }
        return Layout(belts: belts, crateSize: crate, turns: [])
    }
}
