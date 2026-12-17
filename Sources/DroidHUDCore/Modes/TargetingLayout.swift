import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One droid as the targeting computer sees it.
public struct TargetingCandidate: Equatable {
    public let id: String
    public let status: ModeStatus
    /// Seconds since the droid last did anything; nil when unknown.
    public let age: TimeInterval?

    public init(id: String, status: ModeStatus, age: TimeInterval?) {
        self.id = id; self.status = status; self.age = age.map { max(0, $0) }
    }
}

public enum TargetingLayout {
    /// Target queue, most urgent first: by status urgency (needs you, error, working, idle, done),
    /// then the one that has been quiet longest, then id so the order is stable.
    public static func priority(_ candidates: [TargetingCandidate]) -> [String] {
        candidates.sorted { a, b in
            if a.status.urgency != b.status.urgency { return a.status.urgency < b.status.urgency }
            let aa = a.age ?? -1, ba = b.age ?? -1
            if aa != ba { return aa > ba }
            return a.id < b.id
        }.map(\.id)
    }

    /// The locked id for a cycle offset through the queue (wraps both ways). Nil for an empty queue.
    public static func lock(_ queue: [String], offset: Int) -> String? {
        guard !queue.isEmpty else { return nil }
        let n = queue.count
        return queue[((offset % n) + n) % n]
    }

    /// Scatters targets over `rect` on a jittered grid: one cell each, ordered by a stable hash so
    /// the field doesn't look sorted, jittered inside the middle 60% of the cell so marks never touch.
    public static func positions(_ ids: [String], in rect: CGRect) -> [String: CGPoint] {
        guard !ids.isEmpty, rect.width > 0, rect.height > 0 else { return [:] }
        let n = ids.count
        let aspect = Double(rect.width / rect.height)
        let cols = min(n, max(1, Int((Double(n) * aspect).squareRoot().rounded(.up))))
        let rows = (n + cols - 1) / cols
        let cw = rect.width / CGFloat(cols), ch = rect.height / CGFloat(rows)
        let ordered = ids.sorted { (hash($0), $0) < (hash($1), $1) }
        var out: [String: CGPoint] = [:]
        for (i, id) in ordered.enumerated() {
            let h = hash(id)
            let jx = CGFloat(Double(h % 1000) / 1000 - 0.5) * 0.6
            let jy = CGFloat(Double((h / 1000) % 1000) / 1000 - 0.5) * 0.6
            let c = i % cols, r = i / cols
            out[id] = CGPoint(x: rect.minX + (CGFloat(c) + 0.5 + jx) * cw, y: rect.minY + (CGFloat(r) + 0.5 + jy) * ch)
        }
        return out
    }

    /// Reticle radius for a field: a fifth of its short side, kept between 14 and 56pt.
    public static func reticleRadius(for size: CGSize) -> CGFloat {
        min(max(min(size.width, size.height) * 0.2, 14), 56)
    }

    /// Short age label: `now`, `45s`, `12m`, `6h`, `3d`, or `—`.
    public static func ageLabel(_ age: TimeInterval?) -> String {
        guard let age else { return "—" }
        let s = Int(age.rounded())
        if s < 5 { return "now" }
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        return "\(s / 86_400)d"
    }

    /// Id of the nearest point within `tolerance`.
    public static func hitTest(_ points: [String: CGPoint], at p: CGPoint, tolerance: CGFloat) -> String? {
        var best: (String, Double)?
        for (id, q) in points {
            let d = hypot(Double(q.x - p.x), Double(q.y - p.y))
            if d <= Double(tolerance), d < (best?.1 ?? .infinity) || (d == best?.1 && id < best!.0) { best = (id, d) }
        }
        return best?.0
    }

    static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }
}
