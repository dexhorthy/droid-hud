import Foundation

/// Pure layout maths for the Fishing HUD view: a pond seen from above where each droid is a bobber.
///
/// Working bobbers drift, needs-you bobbers are a bite (pulled under, orange), idle bobbers sit still,
/// errors are a snagged line, and finished droids are fish in the creel.
public enum FishingLayout {
    public struct Point: Equatable, Sendable {
        public var x: Double, y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    public struct Pond: Equatable, Sendable {
        /// Droids on the water, in draw order (bites last so they sit on top).
        public let droids: [ModeDroid]
        /// Bobber centres, same order as `droids`.
        public let centers: [Point]
        /// Bobber radius every centre was spaced for.
        public let radius: Double
        /// Droids that didn't fit and are summarised as "+N".
        public let hidden: Int

        /// Index of the bobber under `p`, allowing a few points of slop.
        public func index(at p: Point, slop: Double = 4) -> Int? {
            let reach = radius + slop
            var best: (Int, Double)?
            for (i, c) in centers.enumerated() {
                let d = hypot(c.x - p.x, c.y - p.y)
                if d <= reach, d < (best?.1 ?? .infinity) { best = (i, d) }
            }
            return best?.0
        }
    }

    // MARK: Who is where

    /// Bobbers on the water: everyone not done. Bites first (longest wait), then snags, then
    /// working, then idle, so when space runs out the calm water is what gets summarised.
    public static func water(_ droids: [ModeDroid]) -> [ModeDroid] {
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

    /// Fish in the creel (done droids).
    public static func creel(_ droids: [ModeDroid]) -> Int { droids.filter { $0.status == .done }.count }

    // MARK: Placing bobbers

    /// Stable 0..<1 value for a droid id and salt (FNV-1a), so the pond looks the same every run.
    public static func unit(_ id: String, salt: UInt64 = 0) -> Double {
        var h: UInt64 = 0xcbf29ce484222325 ^ salt
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        // FNV alone leaves the high bits nearly equal for ids that differ in the last character
        // ("demo-01", "demo-02"), so finish with a splitmix64 avalanche.
        h = (h ^ (h >> 30)) &* 0xbf58476d1ce4e5b9
        h = (h ^ (h >> 27)) &* 0x94d049bb133111eb
        h ^= h >> 31
        return Double(h >> 11) / Double(1 << 53)
    }

    /// Scatters bobbers over a `width`×`height` pond on a jittered grid: no two closer than two radii
    /// plus `spacing`, all inside the pond. When the pond can't hold everyone the radius shrinks to
    /// `minRadius`, then the least urgent bobbers become "+N" (one cell is kept for the marker).
    public static func pond(_ droids: [ModeDroid], width: Double, height: Double, radius: Double,
                            minRadius: Double = 3, spacing: Double = 4) -> Pond {
        let all = water(droids)
        guard !all.isEmpty, width > 0, height > 0 else { return Pond(droids: [], centers: [], radius: radius, hidden: all.count) }
        var r = radius
        var grid = cells(all.count, width: width, height: height, cell: 2 * r + spacing)
        while grid.cols * grid.rows < all.count && r > minRadius {
            r = max(minRadius, r - 0.5)
            grid = cells(all.count, width: width, height: height, cell: 2 * r + spacing)
        }
        let capacity = grid.cols * grid.rows
        let shownCount = all.count <= capacity ? all.count : max(0, capacity - 1)
        let shown = Array(all.prefix(shownCount))
        guard grid.cols > 0, grid.rows > 0 else { return Pond(droids: [], centers: [], radius: r, hidden: all.count) }
        let cw = width / Double(grid.cols), ch = height / Double(grid.rows)
        // Cells are handed out in a scrambled but fixed order so bites don't all sit in the top row.
        let order = (0..<capacity).sorted { unit("cell\($0)", salt: 7) < unit("cell\($1)", salt: 7) }
        let slackX = max(0, cw - 2 * r - spacing) / 2, slackY = max(0, ch - 2 * r - spacing) / 2
        let centers = shown.enumerated().map { i, d -> Point in
            let cell = order[i]
            let cx = (Double(cell % grid.cols) + 0.5) * cw, cy = (Double(cell / grid.cols) + 0.5) * ch
            return Point(x: cx + (unit(d.id, salt: 1) * 2 - 1) * slackX * 0.8,
                         y: cy + (unit(d.id, salt: 2) * 2 - 1) * slackY * 0.8)
        }
        // Bites draw last so they sit on top.
        let drawOrder = shown.indices.sorted { a, b in
            (shown[a].status == .waiting ? 1 : 0, a) < (shown[b].status == .waiting ? 1 : 0, b)
        }
        return Pond(droids: drawOrder.map { shown[$0] }, centers: drawOrder.map { centers[$0] }, radius: r,
                    hidden: all.count - shownCount)
    }

    /// Columns and rows of square-ish cells at least `cell` wide that cover the pond for `n` bobbers.
    static func cells(_ n: Int, width: Double, height: Double, cell: Double) -> (cols: Int, rows: Int) {
        let maxCols = max(0, Int((width / cell).rounded(.down)))
        let maxRows = max(0, Int((height / cell).rounded(.down)))
        guard maxCols > 0, maxRows > 0 else { return (0, 0) }
        if n >= maxCols * maxRows { return (maxCols, maxRows) }
        // Spread out: as few cells as fit n, keeping the pond's aspect.
        var cols = max(1, min(maxCols, Int((Double(n) * width / height).squareRoot().rounded(.up))))
        var rows = max(1, min(maxRows, Int((Double(n) / Double(cols)).rounded(.up))))
        while cols * rows < n {
            if cols < maxCols { cols += 1 } else { rows += 1 }
            rows = min(rows, maxRows)
        }
        return (cols, rows)
    }

    // MARK: Motion

    /// Offset of a drifting bobber at time `t`: a slow loop up to `amplitude` points, out of phase per droid.
    public static func drift(_ id: String, t: Double, amplitude: Double, period: Double = 9) -> Point {
        guard amplitude > 0, period > 0 else { return Point(x: 0, y: 0) }
        let phase = unit(id, salt: 3) * 2 * .pi
        let a = 2 * .pi * t / period + phase
        return Point(x: amplitude * cos(a), y: amplitude * 0.6 * sin(2 * a))
    }

    /// Phase (0...1) of the single ripple a bite plays when a droid starts needing you, `elapsed`
    /// seconds after it started; nil once it's over, so the bite then holds still.
    public static func entryRipple(elapsed: Double, duration: Double = 0.6) -> Double? {
        guard duration > 0, elapsed >= 0, elapsed < duration else { return nil }
        return elapsed / duration
    }

    /// 0..<1 phase of a ripple ring that repeats every `period` seconds.
    public static func ripple(_ id: String, t: Double, period: Double) -> Double {
        guard period > 0 else { return 0 }
        let v = (t / period + unit(id, salt: 4)).truncatingRemainder(dividingBy: 1)
        return v < 0 ? v + 1 : v
    }

    // MARK: Creel

    /// Fish glyphs that fit in `width`, keeping room for a "+N".
    public static func fish(_ count: Int, width: Double, glyph: Double, gap: Double) -> (shown: Int, hidden: Int) {
        guard glyph > 0, width >= glyph else { return (0, count) }
        let cap = Int(((width + gap) / (glyph + gap)).rounded(.down))
        if count <= cap { return (count, 0) }
        let shown = max(0, cap - 1)
        return (shown, count - shown)
    }

    /// e.g. "2 bites · 9 lines out · 4 in the creel".
    public static func tally(_ droids: [ModeDroid]) -> String {
        if droids.isEmpty { return "Nothing biting" }
        let bites = droids.filter { $0.status == .waiting }.count
        let caught = creel(droids)
        let out = droids.count - caught
        var parts: [String] = []
        if bites > 0 { parts.append(bites == 1 ? "1 bite" : "\(bites) bites") }
        parts.append(out == 1 ? "1 line out" : "\(out) lines out")
        parts.append("\(caught) in the creel")
        return parts.joined(separator: " · ")
    }

    // MARK: Labels

    public struct Rect: Equatable, Sendable {
        public var x, y, w, h: Double
        public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
        func intersects(_ o: Rect) -> Bool { x < o.x + o.w && o.x < x + w && y < o.y + o.h && o.y < y + h }
    }

    /// A title cut to `max` characters with an ellipsis.
    public static func shortTitle(_ title: String, max: Int) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard max > 1, t.count > max else { return t }
        return String(t.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Places a label beside each bobber that asks for one (`sizes[i]` non-nil): right, left, below,
    /// then the lower diagonals (above is kept free for a bite's "!"), never over another label or
    /// bobber and never outside the pond. Bites are placed first
    /// so they always win the space; a label with nowhere to go is dropped (the tooltip still has it).
    public static func labels(_ pond: Pond, sizes: [(w: Double, h: Double)?], width: Double, height: Double,
                              gap: Double = 3) -> [Rect?] {
        let r = pond.radius
        let bobbers = pond.centers.map { Rect(x: $0.x - r, y: $0.y - r, w: 2 * r, h: 2 * r) }
        var placed: [Rect] = []
        var out = [Rect?](repeating: nil, count: pond.centers.count)
        let order = pond.centers.indices.sorted { a, b in
            let ba = pond.droids[a].status == .waiting, bb = pond.droids[b].status == .waiting
            return ba != bb ? ba : a < b
        }
        for i in order {
            guard i < sizes.count, let s = sizes[i] else { continue }
            let c = pond.centers[i]
            let y = c.y - s.h / 2
            let candidates = [Rect(x: c.x + r + gap, y: y, w: s.w, h: s.h),
                              Rect(x: c.x - r - gap - s.w, y: y, w: s.w, h: s.h),
                              Rect(x: c.x - s.w / 2, y: c.y + r + gap, w: s.w, h: s.h),
                              Rect(x: c.x + r, y: c.y + r, w: s.w, h: s.h),
                              Rect(x: c.x - r - s.w, y: c.y + r, w: s.w, h: s.h)]
            for cand in candidates {
                guard cand.x >= 0, cand.y >= 0, cand.x + cand.w <= width, cand.y + cand.h <= height else { continue }
                if placed.contains(where: cand.intersects) { continue }
                if bobbers.enumerated().contains(where: { $0.offset != i && cand.intersects($0.element) }) { continue }
                out[i] = cand
                placed.append(cand)
                break
            }
        }
        return out
    }
}
