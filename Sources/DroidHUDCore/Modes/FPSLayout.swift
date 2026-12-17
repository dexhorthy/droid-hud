import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the FPS view: a first-person HUD where the reticle locks onto the droid that
/// needs you most, a motion tracker shows the fleet, the shield is fleet health and ammo is tokens.
public enum FPSLayout {
    /// Tokens the ammo counter treats as a full day's magazine.
    public static let dailyTokenBudget = 50_000_000
    /// Shield bar segments.
    public static let shieldSegments = 12
    /// Seconds between motion-tracker pulses. Mirrors `DS.Motion.workingArcPeriod` (the UI passes
    /// that directly): no loop in the design language may run faster than the working arc.
    public static let pulsePeriod: TimeInterval = 2.8

    // MARK: Target and objective

    /// The droid the reticle locks onto: the longest-waiting needs-you droid, else the longest-failing error.
    public static func target(_ droids: [ModeDroid]) -> ModeDroid? {
        func oldest(_ s: ModeStatus) -> ModeDroid? {
            droids.filter { $0.status == s }.min {
                let a = $0.lastActivity ?? $0.startedAt ?? .distantPast, b = $1.lastActivity ?? $1.startedAt ?? .distantPast
                return a == b ? $0.id < $1.id : a < b
            }
        }
        return oldest(.waiting) ?? oldest(.error)
    }

    /// With no target, the reticle tracks the longest-running working droid so a calm fleet still has a focus.
    public static func tracking(_ droids: [ModeDroid]) -> ModeDroid? {
        droids.filter { $0.status == .working }.min {
            let a = $0.startedAt ?? $0.lastActivity ?? .distantFuture, b = $1.startedAt ?? $1.lastActivity ?? .distantFuture
            return a == b ? $0.id < $1.id : a < b
        }
    }

    public static func objective(_ droids: [ModeDroid]) -> String {
        let waiting = droids.filter { $0.status == .waiting }.count
        let errors = droids.filter { $0.status == .error }.count
        let working = droids.filter { $0.status == .working }.count
        func n(_ k: Int) -> String { "\(k) droid\(k == 1 ? "" : "s")" }
        if waiting > 0 { return "Objective: answer \(n(waiting))" }
        if errors > 0 { return "Objective: recover \(n(errors))" }
        if working > 0 { return "Objective: hold position · \(working) running" }
        return "Objective: none · all clear"
    }

    // MARK: Shield and ammo

    /// Fleet health 0...1: each erroring droid drains its share of the droids still in play.
    public static func shield(_ droids: [ModeDroid]) -> Double {
        let inPlay = droids.filter { $0.status != .done }
        guard !inPlay.isEmpty else { return 1 }
        return 1 - Double(inPlay.filter { $0.status == .error }.count) / Double(inPlay.count)
    }

    /// Lit shield segments; any damage at all takes at least one segment.
    public static func shieldLit(_ health: Double, segments: Int = shieldSegments) -> Int {
        let h = min(1, max(0, health))
        if h >= 1 { return segments }
        return min(segments - 1, Int((h * Double(segments)).rounded(.down)))
    }

    public struct Ammo: Equatable, Sendable {
        public let used: Int
        public let budget: Int
        public var left: Int { max(0, budget - used) }
        public var fraction: Double { budget > 0 ? Double(left) / Double(budget) : 0 }
    }

    /// Tokens used today by droids that were active today.
    public static func ammo(_ droids: [ModeDroid], now: Date, calendar: Calendar = .current,
                            budget: Int = dailyTokenBudget) -> Ammo {
        let start = calendar.startOfDay(for: now)
        let used = droids.filter { ($0.lastActivity ?? $0.startedAt ?? .distantPast) >= start }.compactMap(\.tokens).reduce(0, +)
        return Ammo(used: used, budget: budget)
    }

    /// "640", "12K", "1.2M".
    public static func tokens(_ n: Int) -> String {
        let v = Double(max(0, n))
        if v >= 1_000_000 { return String(format: v >= 10_000_000 ? "%.0fM" : "%.1fM", v / 1_000_000) }
        if v >= 1_000 { return String(format: "%.0fK", v / 1_000) }
        return "\(Int(v))"
    }

    // MARK: Distance (minutes waiting reads as metres)

    /// Whole minutes since the droid's last activity; shown as "18m" on waypoints.
    public static func minutes(_ d: ModeDroid, now: Date) -> Int {
        guard let t = d.lastActivity ?? d.startedAt else { return 0 }
        return max(0, Int(now.timeIntervalSince(t) / 60))
    }

    // MARK: Motion tracker

    public struct Blip: Equatable, Sendable {
        public let id: String
        public let status: ModeStatus
        /// Unit-disc position, forward is up (-y).
        public let position: CGPoint
    }

    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }

    static func unit(_ s: String) -> Double { Double(stableHash(s) % 10_000) / 10_000 }

    /// Bearing in radians: a workstream shares a sector, the id spreads droids within it.
    public static func bearing(_ d: ModeDroid) -> Double {
        let base = d.workstream.map { unit("ws:" + $0) } ?? unit(d.id)
        return (base + (unit(d.id + "#j") - 0.5) * 0.12) * 2 * .pi
    }

    /// Recent activity sits near the centre; an hour or more of quiet sits at the rim.
    public static func trackerRange(_ d: ModeDroid, now: Date) -> Double {
        guard let t = d.lastActivity ?? d.startedAt else { return 0.95 }
        let age = max(0, now.timeIntervalSince(t))
        return 0.18 + 0.77 * min(1, sqrt(age / 3600))
    }

    /// Done droids are off the tracker.
    public static func blips(_ droids: [ModeDroid], now: Date) -> [Blip] {
        droids.filter { $0.status != .done }.map { d in
            let a = bearing(d), r = trackerRange(d, now: now)
            return Blip(id: d.id, status: d.status, position: CGPoint(x: sin(a) * r, y: -cos(a) * r))
        }
    }

    /// Pulse ring radius 0..<1 and the blip brightness step for a blip at `range`, at time `t`.
    /// Blips light when the pulse passes them and dim in two steps until the next pass.
    public static func pulse(t: Double, period: Double = pulsePeriod) -> Double {
        let p = (t / period).truncatingRemainder(dividingBy: 1)
        return p < 0 ? p + 1 : p
    }

    public static func blipBrightness(range: Double, t: Double, period: Double = pulsePeriod) -> Double {
        let since = pulse(t: t, period: period) - range
        let s = since < 0 ? since + 1 : since
        return s < 0.33 ? 1 : (s < 0.66 ? 0.7 : 0.45)
    }

    // MARK: Waypoints

    public struct Waypoint: Equatable, Sendable {
        public let id: String
        /// 0...1 across and down the field of view.
        public let x: Double
        public let y: Double
        public let minutes: Int
        public let isTarget: Bool
    }

    /// Clear zone around the reticle (in field units) that other waypoints stay out of.
    public static let reticleZone = (dx: 0.14, dy: 0.16)

    /// Needs-you droids as waypoints: the target sits under the reticle; others start from a spot set
    /// by bearing relative to the target (nearer ones lower) and move to the nearest free spot that is
    /// inside the field, clear of the reticle, the `avoid` rects and each other. A waypoint with no
    /// free spot is left out.
    public static func waypoints(_ droids: [ModeDroid], now: Date, limit: Int = 6, avoid: [CGRect] = []) -> [Waypoint] {
        let waiting = droids.filter { $0.status == .waiting }
        guard let tgt = target(droids) else { return [] }
        let tb = bearing(tgt)
        var out: [Waypoint] = []
        if tgt.status == .waiting { out.append(Waypoint(id: tgt.id, x: 0.5, y: 0.5, minutes: minutes(tgt, now: now), isTarget: true)) }
        let others = waiting.filter { $0.id != tgt.id }.sorted {
            let a = minutes($0, now: now), b = minutes($1, now: now)
            return a == b ? $0.id < $1.id : a > b
        }
        let spots = candidateOffsets
        for d in others {
            if out.count >= max(limit, 0) { break }
            var rel = (bearing(d) - tb).truncatingRemainder(dividingBy: 2 * .pi)
            if rel > .pi { rel -= 2 * .pi } else if rel < -.pi { rel += 2 * .pi }
            let m = Double(minutes(d, now: now))
            let ix = 0.5 + rel / .pi * 0.42
            let iy = 0.66 - 0.4 * min(1, sqrt(m / 120))
            for (dx, dy) in spots {
                let x = ix + dx, y = iy + dy
                guard waypointFree(x: x, y: y, placed: out, avoid: avoid) else { continue }
                out.append(Waypoint(id: d.id, x: x, y: y, minutes: Int(m), isTarget: false))
                break
            }
        }
        return out
    }

    /// Field bounds for waypoints and the space one needs (label above, title below).
    public static let waypointBounds = CGRect(x: 0.1, y: 0.22, width: 0.8, height: 0.56)
    public static let waypointSize = (w: 0.22, h: 0.1)

    static func waypointFree(x: Double, y: Double, placed: [Waypoint], avoid: [CGRect]) -> Bool {
        guard waypointBounds.contains(CGPoint(x: x, y: y)) else { return false }
        if abs(x - 0.5) < reticleZone.dx + waypointSize.w / 2 && abs(y - 0.5) < reticleZone.dy + waypointSize.h / 2 { return false }
        let box = CGRect(x: x - waypointSize.w / 2, y: y - waypointSize.h / 2, width: waypointSize.w, height: waypointSize.h)
        if avoid.contains(where: { $0.intersects(box) }) { return false }
        return !placed.contains { abs($0.x - x) < waypointSize.w && abs($0.y - y) < waypointSize.h }
    }

    /// Offsets tried around a waypoint's ideal spot, nearest first.
    static let candidateOffsets: [(Double, Double)] = {
        var o: [(Double, Double)] = []
        for i in -6...6 { for j in -6...6 { o.append((Double(i) * 0.06, Double(j) * 0.05)) } }
        return o.sorted { hypot($0.0, $0.1) < hypot($1.0, $1.1) }
    }()
    // MARK: Kill feed

    public struct FeedItem: Equatable, Sendable {
        public let id: String
        public let mark: String
        public let text: String
        public let status: ModeStatus
        public let minutesAgo: Int
        public var age: String { FPSLayout.age(minutes: minutesAgo) }
    }

    /// "18m", "5h", "3d".
    public static func age(minutes m: Int) -> String {
        if m < 60 { return "\(max(0, m))m" }
        if m < 48 * 60 { return "\(m / 60)h" }
        return "\(m / 1440)d"
    }

    /// Finished and failed droids, newest first. Idle droids (a finished turn with no completion
    /// time, which is most real sessions) fill any rows left, however old, so the feed is rarely empty.
    public static func killFeed(_ droids: [ModeDroid], now: Date, limit: Int = 6) -> [FeedItem] {
        let primary = newestFirst(droids.filter { $0.status == .done || $0.status == .error })
        let fill = newestFirst(droids.filter { $0.status == .idle })
        return (primary + fill)
            .prefix(max(0, limit))
            .map { d in
                FeedItem(id: d.id, mark: d.status == .error ? "✕" : "✓",
                         text: d.status == .error ? "\(d.title) went down" : "\(d.title) finished",
                         status: d.status == .error ? .error : .done, minutesAgo: minutes(d, now: now))
            }
    }

    static func newestFirst(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.sorted {
            let a = $0.lastActivity ?? $0.startedAt ?? .distantPast, b = $1.lastActivity ?? $1.startedAt ?? .distantPast
            return a == b ? $0.id < $1.id : a > b
        }
    }

    /// Nearest point within `radius`.
    public static func hitTest(_ points: [CGPoint], at location: CGPoint, radius: CGFloat) -> Int? {
        var best: Int?, bestD = Double(radius)
        for (i, p) in points.enumerated() {
            let d = Double(hypot(p.x - location.x, p.y - location.y))
            if d <= bestD { best = i; bestD = d }
        }
        return best
    }
}
