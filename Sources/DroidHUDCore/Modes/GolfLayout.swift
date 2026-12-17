import Foundation

/// Pure layout maths for the Golf HUD view: a course seen from above where each droid is a ball.
///
/// Idle droids wait on the tee, working droids are out on the fairway (further along the more
/// progress they've made), needs-you droids raise a "?" flag where their ball lies, errors are in a
/// bunker, and finished droids are holed: they leave the course and count toward the hole total.
public enum GolfLayout {
    public struct Point: Equatable, Sendable {
        public var x: Double, y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    public struct Rect: Equatable, Sendable {
        public var x, y, w, h: Double
        public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
        public var maxX: Double { x + w }
        public var maxY: Double { y + h }
        public func intersects(_ o: Rect) -> Bool { x < o.x + o.w && o.x < x + w && y < o.y + o.h && o.y < y + h }
        public func contains(_ o: Rect) -> Bool { o.x >= x - 1e-9 && o.y >= y - 1e-9 && o.maxX <= maxX + 1e-9 && o.maxY <= maxY + 1e-9 }
        func inset(_ d: Double) -> Rect { Rect(x: x + d, y: y + d, w: max(0, w - 2 * d), h: max(0, h - 2 * d)) }
    }

    public enum Area: Equatable, Sendable { case tee, fairway, bunker }

    /// The four parts of the hole. Horizontal courses play left to right; tall ones play bottom to top.
    public struct Grounds: Equatable, Sendable {
        public let vertical: Bool
        public let tee, fairway, bunker, green: Rect

        /// The drawn green: the largest circle that fits the green's area, plus room under it for its caption.
        public var disc: Rect {
            let d = max(0, min(green.w, green.h) - 4)
            let caption = vertical || green.h >= 80 ? 14.0 : 0
            return Rect(x: green.x + (green.w - d) / 2, y: green.y + (green.h - d) / 2, w: d, h: min(d + caption, green.maxY - (green.y + (green.h - d) / 2)))
        }
    }

    public struct Ball: Equatable, Sendable {
        public let droid: ModeDroid
        public let center: Point
        public let area: Area
    }

    public struct Course: Equatable, Sendable {
        public let grounds: Grounds
        /// Balls in draw order (needs-you last so their flags sit on top).
        public let balls: [Ball]
        public let radius: Double
        /// Droids in play that didn't fit and are summarised as "+N".
        public let hidden: Int
        /// Finished droids.
        public let holed: Int

        /// Index of the ball under `p`, allowing a few points of slop.
        public func index(at p: Point, slop: Double = 4) -> Int? {
            var best: (Int, Double)?
            for (i, b) in balls.enumerated() {
                let d = hypot(b.center.x - p.x, b.center.y - p.y)
                if d <= radius + slop, d < (best?.1 ?? .infinity) { best = (i, d) }
            }
            return best?.0
        }

        /// The "?" flag beside a needs-you ball: a pole up from the ball and a pennant to its right.
        public func flag(_ i: Int) -> Rect? {
            guard balls.indices.contains(i), balls[i].droid.status == .waiting else { return nil }
            return GolfLayout.flagRect(balls[i].center, radius: radius)
        }
    }

    // MARK: Grounds

    public static func grounds(width: Double, height: Double) -> Grounds {
        let w = max(0, width), h = max(0, height)
        if h < 80 {
            return Grounds(vertical: false,
                           tee: Rect(x: 0, y: 0, w: w * 0.1, h: h),
                           fairway: Rect(x: w * 0.11, y: 0, w: w * 0.56, h: h),
                           bunker: Rect(x: w * 0.68, y: 0, w: w * 0.14, h: h),
                           green: Rect(x: w * 0.83, y: 0, w: w * 0.17, h: h))
        }
        if h > w * 1.3 {
            let gh = min(h * 0.16, w * 0.75)
            let teeH = h * 0.12
            let midY = gh + 6, midH = max(0, h - gh - teeH - 12)
            return Grounds(vertical: true,
                           tee: Rect(x: w * 0.12, y: h - teeH, w: w * 0.62, h: teeH),
                           fairway: Rect(x: 0, y: midY, w: w * 0.72, h: midH),
                           bunker: Rect(x: w * 0.76, y: midY, w: w * 0.24, h: midH),
                           green: Rect(x: 0, y: 0, w: w, h: gh))
        }
        let gw = min(w * 0.2, h * 0.8)
        let teeW = w * 0.13
        let midX = teeW + 6, midW = max(0, w - teeW - gw - 12)
        let bunkerH = h * 0.24
        return Grounds(vertical: false,
                       tee: Rect(x: 0, y: h * 0.12, w: teeW, h: h * 0.76),
                       fairway: Rect(x: midX, y: 0, w: midW, h: h - bunkerH - 6),
                       bunker: Rect(x: midX, y: h - bunkerH, w: midW, h: bunkerH),
                       green: Rect(x: w - gw, y: 0, w: gw, h: h))
    }

    // MARK: Who is where

    public static func area(_ s: ModeStatus) -> Area? {
        switch s {
        case .idle: return .tee
        case .error: return .bunker
        case .working, .waiting: return .fairway
        case .done: return nil
        }
    }

    /// Droids in play, most urgent first (longest wait first within a status), so when space runs
    /// out it's the calm balls that get summarised.
    public static func inPlay(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.filter { $0.status != .done }.sorted { a, b in
            if a.status.urgency != b.status.urgency { return a.status.urgency < b.status.urgency }
            let ka = a.lastActivity ?? a.startedAt, kb = b.lastActivity ?? b.startedAt
            switch (ka, kb) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.id < b.id
            }
        }
    }

    public static func holed(_ droids: [ModeDroid]) -> Int { droids.filter { $0.status == .done }.count }

    /// How far down the fairway a ball is, 0...1. Uses reported progress when there is some, otherwise
    /// time out on the course (half way after about 30 minutes), otherwise a stable spot per droid.
    public static func distance(_ d: ModeDroid, now: Date) -> Double {
        if let p = d.progress, p.isFinite { return min(1, max(0, p)) }
        if let s = d.startedAt {
            let minutes = max(0, now.timeIntervalSince(s) / 60)
            return min(0.97, 1 - exp(-minutes / 43))
        }
        return 0.15 + 0.7 * unit(d.id, salt: 5)
    }

    /// How far down the fairway each ball is. Reported progress wins. Without it, balls are spread by
    /// time out on the course relative to each other (newest near the tee, oldest near the green), since
    /// real sessions often run for hours and an absolute clock would pile them all at the green.
    public static func distances(_ droids: [ModeDroid], now: Date) -> [String: Double] {
        var out: [String: Double] = [:]
        let timed = droids.filter { $0.progress == nil && $0.startedAt != nil }
        for d in droids where d.progress != nil || d.startedAt == nil { out[d.id] = distance(d, now: now) }
        if timed.count == 1, let d = timed.first {
            out[d.id] = distance(d, now: now)
        } else if timed.count > 1 {
            let ranked = timed.sorted { ($0.startedAt!, $0.id) > ($1.startedAt!, $1.id) }
            for (i, d) in ranked.enumerated() { out[d.id] = 0.08 + 0.84 * Double(i) / Double(ranked.count - 1) }
        }
        return out
    }

    /// Stable 0..<1 value for a droid id and salt (FNV-1a with a splitmix64 finish).
    public static func unit(_ id: String, salt: UInt64 = 0) -> Double {
        var h: UInt64 = 0xcbf29ce484222325 ^ salt
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        h = (h ^ (h >> 30)) &* 0xbf58476d1ce4e5b9
        h = (h ^ (h >> 27)) &* 0x94d049bb133111eb
        h ^= h >> 31
        return Double(h >> 11) / Double(1 << 53)
    }

    static func flagRect(_ c: Point, radius r: Double) -> Rect {
        let poleH = max(10, r * 2.6), pennantW = max(8, r * 1.9)
        return Rect(x: c.x, y: c.y - r - poleH, w: pennantW + 1, h: poleH)
    }

    // MARK: Placing balls

    struct Grid {
        let area: Rect, cols: Int, rows: Int
        var cw: Double { area.w / Double(max(cols, 1)) }
        var ch: Double { area.h / Double(max(rows, 1)) }
        func center(_ c: Int, _ r: Int) -> Point { Point(x: area.x + (Double(c) + 0.5) * cw, y: area.y + (Double(r) + 0.5) * ch) }
    }

    static func grid(_ area: Rect, cell: Double, topReserve: Double) -> Grid {
        let a = Rect(x: area.x, y: area.y + topReserve, w: area.w, h: max(0, area.h - topReserve))
        guard cell > 0 else { return Grid(area: a, cols: 0, rows: 0) }
        return Grid(area: a, cols: max(0, Int(a.w / cell)), rows: max(0, Int(a.h / cell)))
    }

    /// Lays out the course in a `width`×`height` box. Balls sit inside their area, never closer than two
    /// radii, and a needs-you ball keeps the space above it clear for its flag. If an area can't hold its
    /// balls the radius shrinks to `minRadius`, then the least urgent overflow becomes "+N".
    public static func course(_ droids: [ModeDroid], width: Double, height: Double, radius: Double, now: Date,
                              minRadius: Double = 3, spacing: Double = 3) -> Course {
        let g = grounds(width: width, height: height)
        let all = inPlay(droids)
        let done = holed(droids)
        guard !all.isEmpty, width > 0, height > 0 else {
            return Course(grounds: g, balls: [], radius: radius, hidden: 0, holed: done)
        }
        var r = radius
        var attempt = place(all, g, r: r, spacing: spacing, now: now)
        while attempt.hidden > 0 && r > minRadius {
            r = max(minRadius, r - 0.5)
            attempt = place(all, g, r: r, spacing: spacing, now: now)
        }
        let order = attempt.balls.indices.sorted { a, b in
            let wa = attempt.balls[a].droid.status == .waiting ? 1 : 0
            let wb = attempt.balls[b].droid.status == .waiting ? 1 : 0
            return (wa, a) < (wb, b)
        }
        return Course(grounds: g, balls: order.map { attempt.balls[$0] }, radius: r, hidden: attempt.hidden, holed: done)
    }

    static func place(_ all: [ModeDroid], _ g: Grounds, r: Double, spacing: Double, now: Date) -> (balls: [Ball], hidden: Int) {
        var balls: [Ball] = []
        var ballRects: [Rect] = []
        var flags: [Rect] = []
        var hidden = 0
        for area in [Area.fairway, .bunker, .tee] {
            let members = all.filter { self.area($0.status) == area }
            guard !members.isEmpty else { continue }
            let rect: Rect
            switch area {
            case .tee: rect = g.tee
            case .fairway: rect = g.fairway
            case .bunker: rect = g.bunker
            }
            let anyFlag = area == .fairway && members.contains { $0.status == .waiting }
            let flagH = anyFlag ? flagRect(Point(x: 0, y: 0), radius: r).h : 0
            // Keep a flag's height free along the top so a needs-you flag in the first row stays inside.
            let gr = grid(rect.inset(2), cell: 2 * r + spacing, topReserve: anyFlag ? min(flagH, max(0, rect.h - 2 * r - 8)) : 0)
            guard gr.cols > 0, gr.rows > 0 else { hidden += members.count; continue }
            var taken = Set<Int>()
            let along = area == .fairway ? distances(members, now: now) : [:]
            let cap = gr.cols * gr.rows
            // Flags block cells, so a full fairway may hide a few more than the plain capacity says.
            let shown = members.count <= cap ? members : Array(members.prefix(max(0, cap - 1)))
            hidden += members.count - shown.count
            for d in shown {
                let want: Point
                switch area {
                case .fairway:
                    let p = along[d.id] ?? distance(d, now: now)
                    let across = 0.08 + 0.84 * unit(d.id, salt: 2)
                    want = g.vertical ? Point(x: gr.area.x + across * gr.area.w, y: gr.area.maxY - p * gr.area.h)
                                      : Point(x: gr.area.x + p * gr.area.w, y: gr.area.y + across * gr.area.h)
                default:
                    want = Point(x: gr.area.x + unit(d.id, salt: 1) * gr.area.w, y: gr.area.y + unit(d.id, salt: 2) * gr.area.h)
                }
                let isFlag = d.status == .waiting
                let slackX = max(0, gr.cw - 2 * r - spacing) / 2, slackY = max(0, gr.ch - 2 * r - spacing) / 2
                let jx = (unit(d.id, salt: 3) * 2 - 1) * slackX * 0.7
                let jy = isFlag ? 0 : (unit(d.id, salt: 4) * 2 - 1) * slackY * 0.7
                var best: (Int, Point, Double)?
                for cell in 0..<cap where !taken.contains(cell) {
                    let base = gr.center(cell % gr.cols, cell / gr.cols)
                    let c = Point(x: base.x + jx, y: base.y + jy)
                    let dist = hypot(c.x - want.x, c.y - want.y)
                    guard dist < (best?.2 ?? .infinity) else { continue }
                    // Nothing may sit under a flag, and a flag may not cover a ball or another flag.
                    let ball = Rect(x: c.x - r, y: c.y - r, w: 2 * r, h: 2 * r)
                    if flags.contains(where: { $0.intersects(ball) }) { continue }
                    if isFlag {
                        let f = flagRect(c, radius: r)
                        if f.y < rect.y || ballRects.contains(where: { $0.intersects(f) })
                            || flags.contains(where: { $0.intersects(f) }) { continue }
                    }
                    best = (cell, c, dist)
                }
                guard let (cell, c, _) = best else { hidden += 1; continue }
                taken.insert(cell)
                ballRects.append(Rect(x: c.x - r, y: c.y - r, w: 2 * r, h: 2 * r))
                if isFlag { flags.append(flagRect(c, radius: r)) }
                balls.append(Ball(droid: d, center: c, area: area))
            }
        }
        return (balls, hidden)
    }

    // MARK: Words

    /// e.g. "2 need you · 9 in play · 1 in a bunker · 4 holed".
    public static func tally(_ droids: [ModeDroid]) -> String {
        if droids.isEmpty { return "Course is empty" }
        let flags = droids.filter { $0.status == .waiting }.count
        let bunkers = droids.filter { $0.status == .error }.count
        let done = holed(droids)
        let inPlay = droids.count - done
        var parts: [String] = []
        if flags > 0 { parts.append("\(flags) need\(flags == 1 ? "s" : "") you") }
        parts.append("\(inPlay) in play")
        if bunkers > 0 { parts.append(bunkers == 1 ? "1 in a bunker" : "\(bunkers) in bunkers") }
        parts.append("\(done) holed")
        return parts.joined(separator: " · ")
    }

    public static func shortTitle(_ title: String, max: Int) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard max > 1, t.count > max else { return t }
        return String(t.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Mini scorecard glyphs that fit in `width`, keeping room for a "+N".
    public static func cups(_ count: Int, width: Double, glyph: Double, gap: Double) -> (shown: Int, hidden: Int) {
        guard glyph > 0, width >= glyph else { return (0, count) }
        let cap = Int(((width + gap) / (glyph + gap)).rounded(.down))
        if count <= cap { return (count, 0) }
        let shown = max(0, cap - 1)
        return (shown, count - shown)
    }

    // MARK: Labels

    /// Places a label beside each ball that asks for one (`sizes[i]` non-nil): right (past a flag),
    /// left, below, then the lower diagonals. Never over another label, ball or flag, and never outside
    /// `bounds`. Needs-you balls are placed first; a label with nowhere to go is dropped (the tooltip
    /// still has it).
    public static func labels(_ course: Course, sizes: [(w: Double, h: Double)?], bounds: Rect, avoid: [Rect] = [],
                              gap: Double = 3) -> [Rect?] {
        let r = course.radius
        var obstacles = course.balls.map { Rect(x: $0.center.x - r, y: $0.center.y - r, w: 2 * r, h: 2 * r) }
        obstacles += course.balls.indices.compactMap { course.flag($0) }
        obstacles += avoid
        var placed: [Rect] = []
        var out = [Rect?](repeating: nil, count: course.balls.count)
        let order = course.balls.indices.sorted { a, b in
            let wa = course.balls[a].droid.status == .waiting, wb = course.balls[b].droid.status == .waiting
            return wa != wb ? wa : a < b
        }
        for i in order {
            guard i < sizes.count, let s = sizes[i] else { continue }
            let c = course.balls[i].center
            let rightX = c.x + r + gap
            let candidates = [Rect(x: rightX, y: c.y - s.h / 2, w: s.w, h: s.h),
                              Rect(x: c.x - r - gap - s.w, y: c.y - s.h / 2, w: s.w, h: s.h),
                              Rect(x: c.x - s.w / 2, y: c.y + r + gap, w: s.w, h: s.h),
                              Rect(x: c.x + r, y: c.y + r, w: s.w, h: s.h),
                              Rect(x: c.x - r - s.w, y: c.y + r, w: s.w, h: s.h),
                              Rect(x: c.x - r - gap - s.w, y: c.y - r - s.h, w: s.w, h: s.h),
                              Rect(x: c.x + max(8, r * 1.9) + 1 + gap, y: c.y - r - max(10, r * 2.6), w: s.w, h: s.h),
                              Rect(x: c.x - s.w / 2, y: c.y - r - max(10, r * 2.6) - gap - s.h, w: s.w, h: s.h),
                              Rect(x: rightX, y: c.y + r * 0.5, w: s.w, h: s.h),
                              Rect(x: c.x - r - gap - s.w, y: c.y + r * 0.5, w: s.w, h: s.h),
                              Rect(x: c.x - s.w / 2, y: c.y + r + gap + s.h, w: s.w, h: s.h)]
            let own = Rect(x: c.x - r, y: c.y - r, w: 2 * r, h: 2 * r)
            let ownFlag = course.flag(i)
            var all = candidates
            if course.balls[i].droid.status == .waiting {
                // A needs-you title matters most: if the spots beside the ball are taken, look a little
                // further out, nearest first, before giving up on it.
                var more: [Rect] = []
                for dy in stride(from: -3.0, through: 3.0, by: 1) {
                    for k in 0...6 {
                        let y = c.y - s.h / 2 + dy * (s.h + 2)
                        let dx = Double(k) * 6
                        more.append(Rect(x: rightX + dx, y: y, w: s.w, h: s.h))
                        more.append(Rect(x: c.x - r - gap - s.w - dx, y: y, w: s.w, h: s.h))
                    }
                }
                func far(_ q: Rect) -> Double { hypot(q.x + q.w / 2 - c.x, q.y + q.h / 2 - c.y) }
                all += more.sorted { far($0) < far($1) }
            }
            for cand in all {
                guard bounds.contains(cand) else { continue }
                if placed.contains(where: cand.intersects) { continue }
                if obstacles.contains(where: { $0 != own && $0 != ownFlag && cand.intersects($0) }) { continue }
                if let f = ownFlag, cand.intersects(f) { continue }
                out[i] = cand
                placed.append(cand)
                break
            }
        }
        return out
    }

    /// Phase (0...1) of the single ripple a flag plays when a droid starts needing you; nil once over.
    public static func entryRipple(elapsed: Double, duration: Double = 0.6) -> Double? {
        guard duration > 0, elapsed >= 0, elapsed < duration else { return nil }
        return elapsed / duration
    }
}
