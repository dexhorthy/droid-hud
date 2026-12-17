import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One droid's bar on the Gantt chart.
public struct SwimBar: Equatable {
    public let id: String
    public let start: Date
    public let end: Date
    /// Still running (or waiting), so the bar reaches the now-line.
    public let live: Bool

    public init(id: String, start: Date, end: Date, live: Bool) {
        self.id = id
        self.start = start
        self.end = max(start, end)
        self.live = live
    }
}

/// The visible time range of the chart.
public struct SwimWindow: Equatable {
    public let from: Date
    public let to: Date

    public init(from: Date, to: Date) {
        self.from = from
        self.to = max(to, from.addingTimeInterval(1))
    }

    public var duration: TimeInterval { to.timeIntervalSince(from) }

    /// Horizontal position of `date` in a track `width` wide, clamped to the track.
    public func x(_ date: Date, width: CGFloat) -> CGFloat {
        let f = date.timeIntervalSince(from) / duration
        return CGFloat(min(1, max(0, f))) * width
    }

    /// The date at `x` in a track `width` wide.
    public func date(atX x: CGFloat, width: CGFloat) -> Date {
        guard width > 0 else { return from }
        return from.addingTimeInterval(Double(min(max(x / width, 0), 1)) * duration)
    }
}

public enum SwimlanesLayout {
    /// A droid's bar. Live droids run to `now`, others to their last activity. Bars shorter than
    /// `minimum` are widened so they stay visible.
    public static func bar(id: String, startedAt: Date?, lastActivity: Date?, live: Bool, now: Date,
                           minimum: TimeInterval = 120) -> SwimBar? {
        guard let first = startedAt ?? lastActivity else { return nil }
        let start = min(first, now)
        var end = live ? now : min(max(lastActivity ?? start, start), now)
        if end.timeIntervalSince(start) < minimum { end = start.addingTimeInterval(minimum) }
        return SwimBar(id: id, start: start, end: end, live: live)
    }

    /// Range from the oldest bar to `now`, padded on the left by `pad` and on the right by `lead`
    /// (fractions of the span) so the now-line sits just inside the right edge. At least `minimum` long.
    public static func window(_ bars: [SwimBar], now: Date, minimum: TimeInterval = 3600,
                              pad: Double = 0.03, lead: Double = 0.06) -> SwimWindow {
        let oldest = bars.map(\.start).min() ?? now
        let span = max(now.timeIntervalSince(oldest), minimum)
        let from = now.addingTimeInterval(-span * (1 + pad))
        return SwimWindow(from: from, to: now.addingTimeInterval(span * lead))
    }

    /// Tick steps the axis picks from, shortest first.
    public static let tickSteps: [TimeInterval] = [300, 600, 900, 1800, 3600, 7200, 10_800, 21_600, 43_200, 86_400]

    /// The shortest step whose ticks are at least `minSpacing` points apart.
    public static func tickStep(_ window: SwimWindow, width: CGFloat, minSpacing: CGFloat = 64) -> TimeInterval {
        guard width > 0 else { return tickSteps.last! }
        let perPoint = window.duration / Double(width)
        return tickSteps.first { $0 / perPoint >= Double(minSpacing) } ?? tickSteps.last!
    }

    /// Tick dates inside the window on whole multiples of `step` in local wall-clock time
    /// (`utcOffset` is the zone's offset from UTC in seconds).
    public static func ticks(_ window: SwimWindow, step: TimeInterval, utcOffset: TimeInterval = 0) -> [Date] {
        guard step > 0 else { return [] }
        let local = window.from.timeIntervalSince1970 + utcOffset
        var t = (local / step).rounded(.up) * step - utcOffset
        var out: [Date] = []
        while t <= window.to.timeIntervalSince1970, out.count < 200 {
            out.append(Date(timeIntervalSince1970: t))
            t += step
        }
        return out
    }

    /// Greedy interval packing: each bar goes on the first track whose last bar ended `gap` seconds
    /// before it starts. Returns a track index per bar (same order) and the track count.
    public static func pack(_ bars: [SwimBar], gap: TimeInterval = 0) -> (tracks: [Int], count: Int) {
        let order = bars.indices.sorted {
            bars[$0].start != bars[$1].start ? bars[$0].start < bars[$1].start : bars[$0].id < bars[$1].id
        }
        var ends: [Date] = []
        var tracks = [Int](repeating: 0, count: bars.count)
        for i in order {
            if let t = ends.firstIndex(where: { $0.addingTimeInterval(gap) <= bars[i].start }) {
                tracks[i] = t
                ends[t] = bars[i].end
            } else {
                tracks[i] = ends.count
                ends.append(bars[i].end)
            }
        }
        return (tracks, ends.count)
    }

    /// Packs bars in priority order (most important first), skipping any bar that would need more
    /// than `maxTracks` tracks. Returns the kept bars' indices in priority order and their tracks.
    public static func packLimited(_ bars: [SwimBar], maxTracks: Int, gap: TimeInterval = 0)
        -> (kept: [Int], tracks: [Int], count: Int) {
        var kept: [Int] = []
        var last = (tracks: [Int](), count: 0)
        for i in bars.indices {
            let p = pack((kept + [i]).map { bars[$0] }, gap: gap)
            if p.count <= max(maxTracks, 0) {
                kept.append(i)
                last = p
            }
        }
        return (kept, last.tracks, last.count)
    }

    /// Lanes grouped by key, groups in first-seen order with the nil group last. Members keep their order.
    public static func groups<T>(_ items: [T], key: (T) -> String?) -> [(key: String?, items: [T])] {
        var order: [String?] = []
        var buckets: [String?: [T]] = [:]
        for item in items {
            let k = key(item)
            if buckets[k] == nil { order.append(k) }
            buckets[k, default: []].append(item)
        }
        let named = order.filter { $0 != nil }
        let tail: [String?] = order.contains(where: { $0 == nil }) ? [nil] : []
        return (named + tail).map { ($0, buckets[$0] ?? []) }
    }

    /// How many rows of `rowHeight` fit in `height`; when not all `total` fit, one row is kept for "+N more".
    public static func visibleRows(total: Int, height: CGFloat, rowHeight: CGFloat) -> Int {
        guard rowHeight > 0, total > 0 else { return 0 }
        let fit = max(0, Int((height / rowHeight).rounded(.down)))
        return total <= fit ? total : max(0, fit - 1)
    }

    /// "45m", "3h 10m", "2d".
    public static func durationLabel(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        if s < 3600 { return "\(max(1, s / 60))m" }
        if s < 86_400 {
            let m = (s % 3600) / 60
            return m == 0 ? "\(s / 3600)h" : "\(s / 3600)h \(m)m"
        }
        return "\(s / 86_400)d"
    }
}
