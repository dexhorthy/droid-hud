import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Kart HUD mode: a top-down race on a flat circuit. Each droid is a kart one
/// lap long; how far round it is shows its progress. Droids that need you have spun out into the
/// pit box, finished droids park in the winners' row, errored karts sit off the track.
public enum KartLayout {
    /// Progress steps per lap; each one passed earns an item-box tick.
    public static let steps = 4

    public enum Place: Equatable, Sendable {
        /// Racing (working or idle) at `t` in 0..<1 of the lap, `lane` -1, 0 or 1 across the track.
        case track(t: Double, lane: Int)
        /// Off the track at `t`, outside the outer edge.
        case crashed(t: Double)
        /// Spun out in the pit box, slot `index`.
        case pit(index: Int)
        /// Parked after the finish, slot `index` (first finisher first).
        case finished(index: Int)
    }

    public struct Kart: Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String
        public let status: ModeStatus
        public let place: Place
        /// 0...1 of the lap, as raced (finished = 1).
        public let lap: Double
        /// Item boxes ticked: progress steps completed, 0...`steps`.
        public let ticks: Int
        /// 1-based race position.
        public let position: Int
    }

    // MARK: Race

    /// Lap fraction for a droid: its progress, or for working droids without progress the time it has
    /// run over two hours (never quite finishing), 0 for idle ones without progress.
    public static func lap(_ d: ModeDroid, now: Date) -> Double {
        if d.status == .done { return 1 }
        if let p = d.progress { return min(max(p, 0), 0.999) }
        guard d.status == .working || d.status == .waiting else { return 0 }
        let age = d.startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return min(age / 7200, 0.95)
    }

    public static func ticks(lap: Double) -> Int { min(steps, max(0, Int((lap * Double(steps)).rounded(.down)))) }

    /// Every kart placed, with positions: finishers first (earliest finish first), then by lap
    /// fraction, ties by id.
    public static func race(_ droids: [ModeDroid], now: Date, kartLength: Double = 0.03) -> [Kart] {
        let laps = Dictionary(droids.map { ($0.id, lap($0, now: now)) }, uniquingKeysWith: { a, _ in a })
        let finished = droids.filter { $0.status == .done }.sorted { a, b in
            let ta = a.lastActivity ?? .distantFuture, tb = b.lastActivity ?? .distantFuture
            return ta != tb ? ta < tb : a.id < b.id
        }
        let rest = droids.filter { $0.status != .done }.sorted { a, b in
            let la = laps[a.id] ?? 0, lb = laps[b.id] ?? 0
            return la != lb ? la > lb : a.id < b.id
        }
        var position: [String: Int] = [:]
        for (i, d) in (finished + rest).enumerated() { position[d.id] = i + 1 }

        let pit = droids.filter { $0.status == .waiting }.sorted { a, b in
            let ta = a.lastActivity ?? .distantFuture, tb = b.lastActivity ?? .distantFuture
            return ta != tb ? ta < tb : a.id < b.id
        }
        let onTrack = rest.filter { $0.status == .working || $0.status == .idle }
        let lanes = assignLanes(onTrack.map { ($0.id, laps[$0.id] ?? 0) }, kartLength: kartLength)

        var out: [Kart] = []
        for d in finished + rest {
            let l = laps[d.id] ?? 0
            let place: Place
            switch d.status {
            case .done: place = .finished(index: finished.firstIndex(of: d) ?? 0)
            case .waiting: place = .pit(index: pit.firstIndex(of: d) ?? 0)
            case .error: place = .crashed(t: l)
            case .working, .idle:
                let a = lanes[d.id] ?? (l, 0)
                place = .track(t: a.0, lane: a.1)
            }
            out.append(Kart(id: d.id, title: d.title, status: d.status, place: place, lap: l,
                            ticks: ticks(lap: l), position: position[d.id] ?? 0))
        }
        return out.sorted { $0.position < $1.position }
    }

    /// Spreads karts across three lanes so none overlap: leaders keep their spot, a kart that would hit
    /// one ahead in every lane drops back behind the nearest one in the middle lane.
    public static func assignLanes(_ karts: [(id: String, t: Double)], kartLength: Double) -> [String: (Double, Int)] {
        let order = karts.sorted { $0.t != $1.t ? $0.t > $1.t : $0.id < $1.id }
        var placed: [(t: Double, lane: Int)] = []
        var out: [String: (Double, Int)] = [:]
        for k in order {
            var t = k.t
            var chosen: Int?
            var tries = 0
            while chosen == nil {
                tries += 1
                for lane in [0, -1, 1] where placed.allSatisfy({ $0.lane != lane || abs($0.t - t) >= kartLength }) {
                    chosen = lane; break
                }
                if chosen == nil {
                    let blockers = placed.filter { $0.lane == 0 && abs($0.t - t) < kartLength }.map(\.t)
                    // The epsilon keeps rounding from leaving the kart touching the same blocker forever.
                    t = (blockers.min() ?? t) - kartLength * (1 + 1e-6)
                    if t < -1 || tries > 10_000 { chosen = 0 }
                }
            }
            placed.append((t, chosen ?? 0))
            out[k.id] = (t, chosen ?? 0)
        }
        return out
    }

    // MARK: Circuit

    /// A stadium-shaped circuit: a rounded rectangle centreline. t = 0 is the start/finish line in the
    /// middle of the bottom straight; karts run clockwise on screen (leftward along the bottom).
    public struct Circuit: Equatable, Sendable {
        public let rect: CGRect
        public let radius: Double

        public init(rect: CGRect, radius: Double) {
            self.rect = rect
            self.radius = max(0, min(radius, Double(min(rect.width, rect.height)) / 2))
        }

        var straightW: Double { Double(rect.width) - 2 * radius }
        var straightH: Double { Double(rect.height) - 2 * radius }
        public var length: Double { 2 * straightW + 2 * straightH + 2 * .pi * radius }

        /// Centreline point and heading (radians, screen coordinates) at lap fraction t (wraps).
        public func pose(_ t: Double) -> (point: CGPoint, heading: Double) {
            var s = (t - t.rounded(.down)) * length
            let minX = Double(rect.minX), maxX = Double(rect.maxX), minY = Double(rect.minY), maxY = Double(rect.maxY)
            let r = radius, sw = straightW, sh = straightH
            // Segments clockwise from the bottom middle, heading left.
            let segs: [(Double, (Double) -> (Double, Double, Double))] = [
                (sw / 2, { d in (minX + r + sw / 2 - d, maxY, .pi) }),
                (.pi * r / 2, { d in let a = .pi / 2 + d / r; return (minX + r + r * cos(a), maxY - r + r * sin(a), a + .pi / 2) }),
                (sh, { d in (minX, maxY - r - d, -.pi / 2) }),
                (.pi * r / 2, { d in let a = .pi + d / r; return (minX + r + r * cos(a), minY + r + r * sin(a), a + .pi / 2) }),
                (sw, { d in (minX + r + d, minY, 0) }),
                (.pi * r / 2, { d in let a = -.pi / 2 + d / r; return (maxX - r + r * cos(a), minY + r + r * sin(a), a + .pi / 2) }),
                (sh, { d in (maxX, minY + r + d, .pi / 2) }),
                (.pi * r / 2, { d in let a = d / r; return (maxX - r + r * cos(a), maxY - r + r * sin(a), a + .pi / 2) }),
                (sw / 2, { d in (maxX - r - d, maxY, .pi) }),
            ]
            for (len, f) in segs {
                if s <= len || len == segs.last?.0 && s <= len + 1e-9 {
                    let (x, y, h) = f(max(0, s))
                    return (CGPoint(x: x, y: y), h)
                }
                s -= len
            }
            let (x, y, h) = segs.last!.1(segs.last!.0)
            return (CGPoint(x: x, y: y), h)
        }

        /// A point `lateral` points to the left of the direction of travel (negative = right).
        public func point(_ t: Double, lateral: Double = 0) -> CGPoint {
            let p = pose(t)
            // Left of heading h on screen (y down) is h - 90 degrees.
            let a = p.heading - .pi / 2
            return CGPoint(x: Double(p.point.x) + lateral * cos(a), y: Double(p.point.y) + lateral * sin(a))
        }
    }

    /// Pit-box slots: a grid inside `box`, `pitch` apart, filled row by row; at most `capacity`.
    public static func slots(count: Int, in box: CGRect, pitch: Double) -> (points: [CGPoint], hidden: Int) {
        let cols = max(1, Int(Double(box.width) / pitch)), rows = max(1, Int(Double(box.height) / pitch))
        let n = min(count, cols * rows)
        let usedCols = min(cols, max(n, 1))
        let x0 = Double(box.midX) - Double(usedCols - 1) * pitch / 2
        let usedRows = (n + cols - 1) / cols
        let y0 = Double(box.midY) - Double(max(usedRows - 1, 0)) * pitch / 2
        let pts = (0..<n).map { i in CGPoint(x: x0 + Double(i % cols) * pitch, y: y0 + Double(i / cols) * pitch) }
        return (pts, max(0, count - n))
    }

    /// A stable spin angle for a spun-out kart (radians).
    public static func spin(_ id: String) -> Double {
        var h: UInt64 = 0xcbf29ce484222325
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Double(h % 360) * .pi / 180
    }

    public struct Standing: Equatable, Sendable {
        /// "PIT" for karts in the pit box, otherwise "P1", "P2"… counted down the list.
        public let label: String
        public let kart: Kart
    }

    /// Standings rows in display order: karts in the pit first (they need you), then the race by
    /// position, then finishers. Numbered from the top so P1 is the first numbered row.
    public static func standings(_ race: [Kart]) -> [Standing] {
        let rank: (Kart) -> Int = { k in k.status == .waiting ? 0 : (k.status == .done ? 2 : 1) }
        let ordered = race.sorted { a, b in rank(a) != rank(b) ? rank(a) < rank(b) : a.position < b.position }
        var n = 0
        return ordered.map { k in
            if k.status == .waiting { return Standing(label: "PIT", kart: k) }
            n += 1
            return Standing(label: "P\(n)", kart: k)
        }
    }

    /// Right-hand stat in the standings: "62%", "PIT ?", "OFF", "IDLE", "FIN".
    public static func statText(_ k: Kart) -> String {
        switch k.status {
        case .working: return "\(Int((k.lap * 100).rounded()))%"
        case .waiting: return "PIT ?"
        case .error: return "OFF"
        case .idle: return "IDLE"
        case .done: return "FIN"
        }
    }
}
