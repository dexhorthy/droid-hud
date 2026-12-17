#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Pure maths for the Pets HUD mode: every droid is a line-drawn virtual pet whose look comes
/// from a hash of its id and whose mood comes from its status.
public enum PetsLayout {
    public struct Traits: Equatable, Sendable {
        /// 0 round, 1 squarish, 2 egg, 3 wide bean.
        public let body: Int
        /// 0 none, 1 pointy, 2 round, 3 antenna.
        public let ears: Int
        /// Eye spacing as a fraction of body width, 0.18...0.32.
        public let eyeGap: Double
        public let tail: Bool
        /// 2 or 4 feet.
        public let feet: Int
        /// Body width relative to the cell, 0.62...0.78.
        public let scale: Double
    }

    /// FNV-1a; stable across launches, unlike `Hasher`.
    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01b3
        }
        return h
    }

    public static func traits(id: String) -> Traits {
        let h = stableHash(id)
        func bits(_ shift: UInt64, _ mod: UInt64) -> Int { Int((h >> shift) % mod) }
        return Traits(body: bits(0, 4), ears: bits(8, 4),
                      eyeGap: 0.18 + Double(bits(16, 8)) * 0.02,
                      tail: bits(24, 2) == 1, feet: bits(32, 2) == 1 ? 4 : 2,
                      scale: 0.62 + Double(bits(40, 9)) * 0.02)
    }

    public enum Mood: String, Sendable {
        /// working: hops.
        case busy
        /// waiting: an orange "!" bubble.
        case calling
        /// idle: asleep with z's.
        case asleep
        /// error: X eyes, knocked sideways.
        case sick
        /// done: a heart.
        case happy
    }

    public static func mood(_ s: ModeStatus) -> Mood {
        switch s {
        case .working: return .busy
        case .waiting: return .calling
        case .idle: return .asleep
        case .error: return .sick
        case .done: return .happy
        }
    }

    /// Fed meter: progress if known, full when done, nil when unknown (the meter shows only its outline).
    public static func fed(_ d: ModeDroid) -> Double? {
        if d.status == .done { return 1 }
        guard let p = d.progress, p.isFinite else { return nil }
        return min(1, max(0, p))
    }

    /// Indices with urgent pets first (needs you, error, working, idle, done), stable within a status.
    public static func ordered(_ droids: [ModeDroid]) -> [Int] {
        droids.indices.sorted { a, b in
            let ua = droids[a].status.urgency, ub = droids[b].status.urgency
            return ua != ub ? ua < ub : a < b
        }
    }

    /// Hop height 0...1 for a busy pet: one soft hop per `period`, phase-shifted per id
    /// so the pen doesn't hop in step. 0 with reduced motion.
    public static func hop(_ t: TimeInterval, id: String, period: TimeInterval = 2.8, reduceMotion: Bool) -> Double {
        guard !reduceMotion, period > 0 else { return 0 }
        let phase = Double(stableHash(id) % 1000) / 1000
        var x = (t / period + phase).truncatingRemainder(dividingBy: 1)
        if x < 0 { x += 1 }
        // Airborne for the first 30% of the cycle, resting the rest.
        guard x < 0.3 else { return 0 }
        return sin(x / 0.3 * .pi)
    }

    public struct Pen: Equatable, Sendable {
        public var cols = 0, rows = 0
        public var cell = CGSize.zero
        public var visible = 0
        public var overflow = 0
        public static let empty = Pen()
    }

    /// Fits `n` pet cells with aspect `aspect` (height / width) into `size`, as large as possible up to
    /// `maxWidth`. When even `minWidth` cells don't fit, the last cell becomes a "+N" slot.
    public static func pen(count n: Int, in size: CGSize, gap: CGFloat, minWidth: CGFloat, maxWidth: CGFloat,
                           aspect: CGFloat) -> Pen {
        guard n > 0, size.width > 0, size.height > 0, minWidth > 0 else { return .empty }
        var best: Pen?
        for cols in 1...n {
            let rows = (n + cols - 1) / cols
            let wByW = (size.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
            let wByH = ((size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)) / aspect
            let w = min(maxWidth, wByW, wByH)
            guard w >= minWidth else { continue }
            if best == nil || w > best!.cell.width + 0.001 {
                best = Pen(cols: cols, rows: rows, cell: CGSize(width: floor(w), height: floor(w * aspect)),
                           visible: n, overflow: 0)
            }
        }
        if let best { return best }
        let w = minWidth, h = minWidth * aspect
        let cols = max(1, Int((size.width + gap) / (w + gap)))
        let rows = max(1, Int((size.height + gap) / (h + gap)))
        let cap = cols * rows
        let visible = n > cap ? cap - 1 : n
        return Pen(cols: cols, rows: rows, cell: CGSize(width: w, height: h), visible: visible, overflow: n - visible)
    }

    public static func origin(_ k: Int, in p: Pen, gap: CGFloat) -> CGPoint {
        guard p.cols > 0 else { return .zero }
        return CGPoint(x: CGFloat(k % p.cols) * (p.cell.width + gap), y: CGFloat(k / p.cols) * (p.cell.height + gap))
    }
}
