import Foundation

/// How many items of a one-line row fit, for strip-shaped views that show "+N" for the rest.
public enum StripLayout {
    /// The number of leading items to show so that they, plus an overflow badge when some are hidden, fit in `available`.
    /// - Parameters:
    ///   - widths: each item's width, in display order.
    ///   - spacing: the gap between neighbours (also before the badge).
    ///   - overflowWidth: the badge's width.
    public static func fitCount(widths: [Double], available: Double, spacing: Double, overflowWidth: Double) -> Int {
        guard !widths.isEmpty else { return 0 }
        let all = widths.reduce(0, +) + spacing * Double(widths.count - 1)
        if all <= available { return widths.count }
        var used = overflowWidth
        var count = 0
        for w in widths {
            let next = used + w + spacing
            if next > available { break }
            used = next
            count += 1
        }
        return count
    }
}
