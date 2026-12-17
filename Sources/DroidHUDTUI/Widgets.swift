import DroidHUDCore
import Foundation

/// Small drawing helpers shared by the panes.
public enum Widgets {
    static let eighths: [Character] = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
    static let partialBlocks: [Character] = [" ", "▏", "▎", "▍", "▌", "▋", "▊", "▉", "█"]

    /// A sparkline exactly `width` cells wide from the newest `width` values, scaled to the max.
    public static func sparkline(_ values: [Double], width: Int) -> String {
        guard width > 0 else { return "" }
        let tail = Array(values.suffix(width))
        let padded = [Double](repeating: 0, count: width - tail.count) + tail
        return Sparkline.render(padded)
    }

    /// A smooth horizontal bar using eighth blocks, exactly `width` cells.
    public static func bar(_ fraction: Double, width: Int) -> (filled: String, empty: String) {
        guard width > 0 else { return ("", "") }
        let f = min(max(fraction.isFinite ? fraction : 0, 0), 1)
        let units = Int((f * Double(width * 8)).rounded())
        let full = units / 8
        let rem = units % 8
        var filled = String(repeating: "█", count: full)
        if rem > 0 && full < width { filled.append(partialBlocks[rem]) }
        return (filled, String(repeating: " ", count: width - TextWidth.of(filled)))
    }

    /// A column chart `height` rows tall: rows[0] is the top row. Each column uses eighth blocks.
    public static func columns(_ values: [Double], width: Int, height: Int, maxValue: Double? = nil) -> [String] {
        guard width > 0, height > 0 else { return [] }
        let tail = Array(values.suffix(width))
        let padded = [Double](repeating: 0, count: width - tail.count) + tail
        let hi = max(maxValue ?? 0, padded.max() ?? 0)
        var rows = [String](repeating: "", count: height)
        for v in padded {
            let units = hi > 0 ? Int((v / hi * Double(height * 8)).rounded()) : 0
            for r in 0..<height {
                let fromBottom = height - 1 - r
                let level = min(8, max(0, units - fromBottom * 8))
                rows[r].append(eighths[level])
            }
        }
        return rows
    }

    /// Splits `width` cells among segments by count, giving every non-empty segment at least one cell.
    public static func segments(_ counts: [Int], width: Int) -> [Int] {
        let total = counts.reduce(0, +)
        guard total > 0, width > 0 else { return counts.map { _ in 0 } }
        var cells = counts.map { $0 > 0 ? max(1, Int((Double($0) / Double(total) * Double(width)).rounded(.down))) : 0 }
        var used = cells.reduce(0, +)
        let scale = Double(width) / Double(total)
        var i = 0
        while used < width {
            let shortfall: [Double] = counts.indices.map { Double(counts[$0]) * scale - Double(cells[$0]) }
            let idx = shortfall.indices.max { shortfall[$0] < shortfall[$1] } ?? 0
            cells[idx] += 1; used += 1; i += 1
            if i > width { break }
        }
        while used > width, let idx = cells.indices.max(by: { cells[$0] < cells[$1] }) { cells[idx] -= 1; used -= 1 }
        return cells
    }

    /// The max of a value in each of `count` equal slices of the last `window` seconds, oldest first.
    /// A slice with no sample repeats the one before it, so polling slower than the slice width
    /// doesn't punch holes in the chart. Slices before the first sample are 0.
    public static func series(_ history: ActivityHistory, count: Int, window: TimeInterval, now: Date,
                              value: (ActivitySample) -> Double) -> [Double] {
        guard count > 0, window > 0 else { return [] }
        let start = now.addingTimeInterval(-window)
        let width = window / Double(count)
        var slots = [Double?](repeating: nil, count: count)
        for s in history.samples where s.date > start && s.date <= now {
            let i = min(count - 1, Int(s.date.timeIntervalSince(start) / width))
            slots[i] = max(slots[i] ?? 0, value(s))
        }
        var last: Double?
        return slots.map { v in
            if let v { last = v }
            return last ?? 0
        }
    }

    /// Spinner frame for running droids.
    public static func spinner(_ now: Date) -> String {
        let frames = ["◐", "◓", "◑", "◒"]
        return frames[Int(now.timeIntervalSinceReferenceDate * 4) % frames.count]
    }

    /// The first index to show so that `selected` stays visible in a window of `visible` rows.
    public static func scrollOffset(selected: Int?, count: Int, visible: Int, current: Int = 0) -> Int {
        guard visible > 0, count > visible else { return 0 }
        var offset = min(max(0, current), count - visible)
        if let s = selected {
            if s < offset { offset = s }
            if s >= offset + visible { offset = s - visible + 1 }
        }
        return offset
    }
}
