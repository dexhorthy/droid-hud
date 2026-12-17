import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One droid's activity window, as the heatmap sees it.
public struct HeatmapSpan: Equatable {
    public let id: String
    public let start: Date
    public let end: Date

    public init(id: String, start: Date, end: Date) {
        self.id = id
        self.start = start
        self.end = max(start, end)
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }

    /// Seconds of this span that fall inside `[from, to)`.
    public func overlap(from: Date, to: Date) -> TimeInterval {
        max(0, min(end, to).timeIntervalSince(max(start, from)))
    }
}

/// A grid cell index: `row` from the top, `col` from the left.
public struct HeatmapIndex: Hashable {
    public let row: Int
    public let col: Int
    public init(row: Int, col: Int) { self.row = row; self.col = col }
}

/// Square cells laid out in `rows` x `cols`, fitted into a rectangle and centred on the free axis.
public struct HeatmapGeometry: Equatable {
    public let rows: Int
    public let cols: Int
    public let cell: CGFloat
    public let gap: CGFloat
    public let origin: CGPoint

    public init(rows: Int, cols: Int, cell: CGFloat, gap: CGFloat, origin: CGPoint) {
        self.rows = rows; self.cols = cols; self.cell = cell; self.gap = gap; self.origin = origin
    }

    /// Largest square cell (capped at `maxCell`) so the grid fits in `size` at `origin`.
    /// The gap scales with the cell so tiny grids stay legible: about a sixth of a cell, never under 1pt.
    public static func fit(rows: Int, cols: Int, in size: CGSize, origin: CGPoint = .zero,
                           maxCell: CGFloat = 28, center: Bool = true) -> HeatmapGeometry {
        let r = max(rows, 1), c = max(cols, 1)
        func gapFor(_ cell: CGFloat) -> CGFloat { max(1, (cell / 6).rounded()) }
        func fits(_ cell: CGFloat) -> Bool {
            let g = gapFor(cell)
            return CGFloat(c) * cell + CGFloat(c - 1) * g <= size.width + 1e-6
                && CGFloat(r) * cell + CGFloat(r - 1) * g <= size.height + 1e-6
        }
        // Extent = n * cell + (n - 1) * cell / 6, so cell = 6 * extent / (7n - 1); then step down past gap rounding.
        let estimate = min(6 * size.width / CGFloat(7 * c - 1), 6 * size.height / CGFloat(7 * r - 1))
        var cell = min(maxCell, max(1, (estimate + 1e-9).rounded(.down)))
        while cell > 1 && !fits(cell) { cell -= 1 }
        let gap = gapFor(cell)
        let w = CGFloat(c) * cell + CGFloat(c - 1) * gap
        let h = CGFloat(r) * cell + CGFloat(r - 1) * gap
        let dx = center ? max(0, (size.width - w) / 2) : 0
        let dy = center ? max(0, (size.height - h) / 2) : 0
        return HeatmapGeometry(rows: r, cols: c, cell: cell, gap: gap,
                               origin: CGPoint(x: (origin.x + dx).rounded(), y: (origin.y + dy).rounded()))
    }

    public var pitch: CGFloat { cell + gap }
    public var width: CGFloat { CGFloat(cols) * cell + CGFloat(max(cols - 1, 0)) * gap }
    public var height: CGFloat { CGFloat(rows) * cell + CGFloat(max(rows - 1, 0)) * gap }
    public var frame: CGRect { CGRect(x: origin.x, y: origin.y, width: width, height: height) }

    public func rect(row: Int, col: Int) -> CGRect {
        CGRect(x: origin.x + CGFloat(col) * pitch, y: origin.y + CGFloat(row) * pitch, width: cell, height: cell)
    }

    /// The cell under `point`. Points in a gap snap to the nearer cell; points outside the grid return nil.
    public func index(at point: CGPoint) -> HeatmapIndex? {
        let x = point.x - origin.x, y = point.y - origin.y
        guard x >= 0, y >= 0, x < width + gap / 2, y < height + gap / 2 else { return nil }
        let col = min(cols - 1, Int((x + gap / 2) / pitch))
        let row = min(rows - 1, Int((y + gap / 2) / pitch))
        return HeatmapIndex(row: row, col: col)
    }
}

/// A rendered grid: values per cell plus where "now" falls.
public struct HeatmapGrid: Equatable {
    public let rows: Int
    public let cols: Int
    /// Row-major values, in droid-equivalents (1.0 = one droid busy for the whole cell).
    public let values: [Double]
    /// Start time of each cell (row-major).
    public let starts: [Date]
    public let binSeconds: TimeInterval
    /// The cell that contains `now`, if it is on the grid.
    public let nowIndex: HeatmapIndex?
    /// How far `now` is through its cell, 0...1.
    public let nowFraction: Double

    public func value(_ i: HeatmapIndex) -> Double { values[i.row * cols + i.col] }
    public func start(_ i: HeatmapIndex) -> Date { starts[i.row * cols + i.col] }
    public var maxValue: Double { values.max() ?? 0 }
    public var total: Double { values.reduce(0, +) }

    /// The cell with the highest value (first on ties), or nil when the grid is empty.
    public var peak: HeatmapIndex? {
        guard let m = values.indices.max(by: { values[$0] < values[$1] }), values[m] > 0 else { return nil }
        return HeatmapIndex(row: m / cols, col: m % cols)
    }
}

public enum HeatmapLayout {
    /// GitHub uses five steps: empty plus four shades.
    public static let levels = 5

    /// The activity window for a droid. Live droids run to `now`; finished ones to their last activity.
    /// Very short windows are widened to `minimum` so a blip still lights a cell.
    public static func span(id: String, startedAt: Date?, lastActivity: Date?, live: Bool, now: Date,
                            minimum: TimeInterval = 300) -> HeatmapSpan? {
        guard let start = startedAt ?? lastActivity else { return nil }
        let s = min(start, now)
        var end = live ? now : (lastActivity ?? s)
        end = min(max(end, s), now)
        if end.timeIntervalSince(s) < minimum { end = min(s.addingTimeInterval(minimum), max(now, s.addingTimeInterval(minimum))) }
        return HeatmapSpan(id: id, start: s, end: end)
    }

    /// Sum of span overlap with each consecutive bin, divided by the bin length.
    public static func bins(_ spans: [HeatmapSpan], from start: Date, binSeconds: TimeInterval, count: Int) -> [Double] {
        guard count > 0, binSeconds > 0 else { return [] }
        var out = [Double](repeating: 0, count: count)
        let t0 = start.timeIntervalSinceReferenceDate
        for s in spans {
            let a = s.start.timeIntervalSinceReferenceDate - t0
            let b = s.end.timeIntervalSinceReferenceDate - t0
            guard b > 0, a < binSeconds * Double(count) else { continue }
            let first = max(0, Int((a / binSeconds).rounded(.down)))
            let last = min(count - 1, Int(((b - 1e-9) / binSeconds).rounded(.down)))
            guard first <= last else { continue }
            for i in first...last {
                let lo = Double(i) * binSeconds, hi = lo + binSeconds
                out[i] += max(0, min(b, hi) - max(a, lo)) / binSeconds
            }
        }
        return out
    }

    /// Droids active in `[from, to)`, busiest first (ties by id).
    public static func contributors(_ spans: [HeatmapSpan], from: Date, to: Date) -> [(id: String, seconds: TimeInterval)] {
        spans.compactMap { s -> (id: String, seconds: TimeInterval)? in
            let o = s.overlap(from: from, to: to)
            return o > 0 ? (s.id, o) : nil
        }
        .sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.id < $1.id }
    }

    /// Shade 0 means no activity; 1...levels-1 scale linearly against `max`, rounding up so any activity shows.
    public static func level(_ value: Double, max: Double, levels: Int = levels) -> Int {
        guard value > 0, max > 0, levels > 1 else { return 0 }
        let steps = Double(levels - 1)
        return Swift.min(levels - 1, Swift.max(1, Int((value / max * steps).rounded(.up))))
    }

    /// Days x hours punch card: `days` rows (oldest at the top, today last), 24 hour columns.
    /// Pass `transposed` for hours as rows and days as columns (tall layouts).
    public static func week(_ spans: [HeatmapSpan], now: Date, days: Int = 7, calendar: Calendar,
                            transposed: Bool = false) -> HeatmapGrid {
        let d = max(days, 1)
        let today = calendar.startOfDay(for: now)
        var values: [Double] = [], starts: [Date] = []
        var dayValues: [[Double]] = [], dayStarts: [[Date]] = []
        var nowIndex: HeatmapIndex?
        var nowFraction = 0.0
        for k in 0..<d {
            let day = calendar.date(byAdding: .day, value: k - (d - 1), to: today) ?? today
            // Hour starts via the calendar so DST days stay aligned to wall-clock hours.
            let hs: [Date] = (0..<25).map { h in
                calendar.date(byAdding: .hour, value: h, to: day) ?? day.addingTimeInterval(Double(h) * 3600)
            }
            var row: [Double] = []
            for h in 0..<24 {
                let total = spans.reduce(0) { $0 + $1.overlap(from: hs[h], to: hs[h + 1]) }
                let len = hs[h + 1].timeIntervalSince(hs[h])
                row.append(len > 0 ? total / len : 0)
                if now >= hs[h], now < hs[h + 1] {
                    nowIndex = transposed ? HeatmapIndex(row: h, col: k) : HeatmapIndex(row: k, col: h)
                    nowFraction = len > 0 ? now.timeIntervalSince(hs[h]) / len : 0
                }
            }
            dayValues.append(row)
            dayStarts.append(Array(hs[0..<24]))
        }
        if transposed {
            for h in 0..<24 { for k in 0..<d { values.append(dayValues[k][h]); starts.append(dayStarts[k][h]) } }
            return HeatmapGrid(rows: 24, cols: d, values: values, starts: starts, binSeconds: 3600,
                               nowIndex: nowIndex, nowFraction: nowFraction)
        }
        for k in 0..<d { values += dayValues[k]; starts += dayStarts[k] }
        return HeatmapGrid(rows: d, cols: 24, values: values, starts: starts, binSeconds: 3600,
                           nowIndex: nowIndex, nowFraction: nowFraction)
    }

    /// GitHub-style strip: each column is one hour, each row a sub-slice of it (e.g. 4 rows = 15 min).
    /// The rightmost column is the current hour.
    public static func strip(_ spans: [HeatmapSpan], now: Date, columns: Int, rows: Int = 4,
                             calendar: Calendar) -> HeatmapGrid {
        let c = max(columns, 1), r = max(rows, 1)
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let from = hourStart.addingTimeInterval(-Double(c - 1) * 3600)
        let bin = 3600 / Double(r)
        let flat = bins(spans, from: from, binSeconds: bin, count: c * r)  // column-major
        var values = [Double](repeating: 0, count: c * r)
        var starts = [Date](repeating: from, count: c * r)
        for col in 0..<c {
            for row in 0..<r {
                values[row * c + col] = flat[col * r + row]
                starts[row * c + col] = from.addingTimeInterval(Double(col * r + row) * bin)
            }
        }
        let offset = now.timeIntervalSince(hourStart)
        let nowRow = min(r - 1, Int(offset / bin))
        return HeatmapGrid(rows: r, cols: c, values: values, starts: starts, binSeconds: bin,
                           nowIndex: HeatmapIndex(row: nowRow, col: c - 1),
                           nowFraction: (offset - Double(nowRow) * bin) / bin)
    }

    /// One droid's lane: `count` bins ending with the one containing `now`. Values are 0...1 occupancy.
    public static func lane(_ span: HeatmapSpan?, now: Date, binSeconds: TimeInterval, count: Int) -> [Double] {
        guard let span, count > 0, binSeconds > 0 else { return [Double](repeating: 0, count: max(count, 0)) }
        let t = now.timeIntervalSinceReferenceDate
        let end = (t / binSeconds).rounded(.down) * binSeconds + binSeconds
        let from = Date(timeIntervalSinceReferenceDate: end - binSeconds * Double(count))
        return bins([span], from: from, binSeconds: binSeconds, count: count)
    }

    /// Entrance sweep: columns fade in left to right over `duration`, each taking a third of it.
    public static func reveal(col: Int, cols: Int, elapsed: TimeInterval, duration: TimeInterval = 0.7) -> Double {
        guard duration > 0, cols > 0 else { return 1 }
        let window = duration / 3
        let delay = (duration - window) * Double(col) / Double(max(cols - 1, 1))
        return min(1, max(0, (elapsed - delay) / window))
    }

    /// Slow breathing for the "now" marker, 0...1, period `period` seconds.
    public static func breathe(_ t: TimeInterval, period: TimeInterval = 2.4) -> Double {
        0.5 - 0.5 * cos(2 * .pi * t / period)
    }

    /// Columns for the strip: as many whole hours as fit in `width`, capped to a week.
    public static func stripColumns(width: CGFloat, cell: CGFloat, gap: CGFloat) -> Int {
        guard cell + gap > 0 else { return 1 }
        return min(168, max(1, Int(((width + gap) / (cell + gap)).rounded(.down))))
    }

    /// Short duration label: "45m", "3h", "2d".
    public static func ageLabel(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 3600 { return "\(max(1, Int(s / 60)))m" }
        if s < 86_400 { return "\(Int(s / 3600))h" }
        return "\(Int(s / 86_400))d"
    }

    /// Droid-hours to one decimal, "0" for none.
    public static func droidHours(_ v: Double) -> String {
        if v <= 0 { return "0" }
        return v < 10 ? String(format: "%.1f", v) : String(Int(v.rounded()))
    }
}

extension HeatmapLayout {
    /// Bin lengths the adaptive timeline picks from, shortest first.
    public static let binLadder: [TimeInterval] = [60, 120, 300, 600, 900, 1800, 3600, 7200, 14_400, 21_600, 43_200, 86_400]

    /// The shortest bin on `ladder` for which `cells` bins cover `range` seconds (the longest if none does).
    public static func binSeconds(covering range: TimeInterval, cells: Int,
                                  ladder: [TimeInterval] = binLadder) -> TimeInterval {
        guard cells > 0 else { return ladder.last ?? 3600 }
        return ladder.first { $0 * Double(cells) >= range } ?? ladder.last ?? 3600
    }

    /// Contribution-style grid of `columns` x `rows` bins whose last bin contains `now`.
    /// Time runs down each column, then on to the next column (GitHub's layout).
    /// With `transposed`, time runs along each row, then down to the next row (tall layouts).
    public static func timeline(_ spans: [HeatmapSpan], now: Date, columns: Int, rows: Int,
                                binSeconds: TimeInterval, transposed: Bool = false) -> HeatmapGrid {
        let c = max(columns, 1), r = max(rows, 1), n = c * r
        let bin = binSeconds > 0 ? binSeconds : 60
        let t = now.timeIntervalSinceReferenceDate
        // A "now" exactly on a boundary belongs to the bin it closes, so the last cell isn't empty.
        let lastStart = (max(t - 1e-6, 0) / bin).rounded(.down) * bin
        let from = Date(timeIntervalSinceReferenceDate: lastStart - bin * Double(n - 1))
        let flat = bins(spans, from: from, binSeconds: bin, count: n)
        var values = [Double](repeating: 0, count: n)
        var starts = [Date](repeating: from, count: n)
        func place(_ k: Int) -> HeatmapIndex {
            transposed ? HeatmapIndex(row: k / c, col: k % c) : HeatmapIndex(row: k % r, col: k / r)
        }
        for k in 0..<n {
            let i = place(k)
            values[i.row * c + i.col] = flat[k]
            starts[i.row * c + i.col] = from.addingTimeInterval(Double(k) * bin)
        }
        return HeatmapGrid(rows: r, cols: c, values: values, starts: starts, binSeconds: bin,
                           nowIndex: place(n - 1), nowFraction: (t - lastStart) / bin)
    }
}
