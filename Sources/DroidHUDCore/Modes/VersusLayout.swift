#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Pure maths for the Versus HUD mode: a fighting-game top bar (the two most urgent droids face off)
/// over a character-select roster of every droid.
public enum VersusLayout {
    /// The droids to put in the 1P and 2P slots: the two most urgent, stable within a status.
    /// `nil` when there aren't enough droids for that slot.
    public static func fighters(_ droids: [ModeDroid]) -> (p1: Int?, p2: Int?) {
        let order = ordered(droids)
        return (order.first, order.count > 1 ? order[1] : nil)
    }

    /// Indices in urgency order (waiting, error, working, idle, done), stable within a status.
    public static func ordered(_ droids: [ModeDroid]) -> [Int] {
        droids.indices.sorted { a, b in
            let ua = droids[a].status.urgency, ub = droids[b].status.urgency
            return ua != ub ? ua < ub : a < b
        }
    }

    /// Two-letter monogram for a roster portrait: the first letters of the first two words,
    /// or the first two letters of a single word. Uppercase, letters and digits only.
    public static func monogram(_ title: String) -> String {
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let first = words.first else { return "??" }
        if words.count >= 2, let a = first.first, let b = words[1].first {
            return String([a, b]).uppercased()
        }
        return String(first.prefix(2)).uppercased()
    }

    /// Health shown on a fighter's bar: progress if known, full when done, empty otherwise.
    public static func health(_ d: ModeDroid) -> Double {
        if d.status == .done { return 1 }
        guard let p = d.progress, p.isFinite else { return 0 }
        return min(1, max(0, p))
    }

    /// Round timer in the centre: whole minutes the 1P droid has been running, capped at 99 like an arcade clock.
    public static func timer(_ d: ModeDroid?, now: Date) -> String {
        guard let s = d?.startedAt else { return "--" }
        let m = Int(max(0, now.timeIntervalSince(s)) / 60)
        return String(format: "%02d", min(99, m))
    }

    public static func tokenLabel(_ tokens: Int?) -> String {
        guard let t = tokens, t > 0 else { return "0 TOK" }
        if t < 1000 { return "\(t) TOK" }
        if t < 1_000_000 { return String(format: "%.1fK TOK", Double(t) / 1000) }
        return String(format: "%.1fM TOK", Double(t) / 1_000_000)
    }

    public struct Grid: Equatable, Sendable {
        public var cols = 0, rows = 0
        public var tile: CGFloat = 0
        /// Droids drawn; when fewer than the roster, the last slot shows "+N".
        public var visible = 0
        public var overflow = 0
        public static let empty = Grid()
    }

    /// Square character-select tiles: the biggest tile (up to `maxTile`) that fits every droid in `size`,
    /// otherwise `minTile` tiles with the last slot turned into an overflow counter.
    public static func roster(count n: Int, in size: CGSize, gap: CGFloat, minTile: CGFloat, maxTile: CGFloat) -> Grid {
        guard n > 0, size.width >= minTile, size.height >= minTile else { return .empty }
        var best: Grid?
        for cols in 1...n {
            let rows = (n + cols - 1) / cols
            let t = min(maxTile, (size.width - gap * CGFloat(cols - 1)) / CGFloat(cols),
                        (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
            guard t >= minTile else { continue }
            if best == nil || t > best!.tile + 0.001 {
                best = Grid(cols: cols, rows: rows, tile: floor(t), visible: n, overflow: 0)
            }
        }
        if let best { return best }
        let cols = max(1, Int((size.width + gap) / (minTile + gap)))
        let rows = max(1, Int((size.height + gap) / (minTile + gap)))
        let capacity = cols * rows
        let visible = n > capacity ? capacity - 1 : n
        return Grid(cols: cols, rows: rows, tile: minTile, visible: visible, overflow: n - visible)
    }

    /// Top-left of roster slot `k`.
    public static func slot(_ k: Int, in g: Grid, gap: CGFloat) -> CGPoint {
        guard g.cols > 0 else { return .zero }
        return CGPoint(x: CGFloat(k % g.cols) * (g.tile + gap), y: CGFloat(k / g.cols) * (g.tile + gap))
    }
}
