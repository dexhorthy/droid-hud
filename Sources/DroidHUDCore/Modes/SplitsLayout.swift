import Foundation

/// Pure maths behind the Splits view: a speedrun splits timer where every droid is a segment
/// timed against a "personal best" (the fleet's median segment time). Foundation only, so it tests on Linux.
public enum SplitsLayout {

    // MARK: Input

    public enum Status: String, CaseIterable, Sendable {
        case working, waiting, idle, error, done
    }

    public struct Entry: Equatable, Sendable {
        public let id: String
        public let title: String
        public let status: Status
        public let startedAt: Date?
        public let lastActivity: Date?

        public init(id: String, title: String, status: Status, startedAt: Date? = nil, lastActivity: Date? = nil) {
            self.id = id
            self.title = title
            self.status = status
            self.startedAt = startedAt
            self.lastActivity = lastActivity
        }
    }

    // MARK: Segments

    public enum Phase: String, Sendable {
        /// Finished; its time is final.
        case split
        /// On the clock now.
        case running
        /// Needs you: its clock is stopped where it began waiting.
        case paused
        /// Stopped with an error.
        case reset
        /// Idle, not on the clock yet.
        case upcoming
    }

    public struct Segment: Equatable, Sendable {
        public let entry: Entry
        public let phase: Phase
        /// Seconds on this segment's clock; nil when it has not started.
        public let time: Double?
        /// time minus the personal best; negative is ahead.
        public let delta: Double?
        /// A finished segment at least `goldFactor` faster than the personal best.
        public let isGold: Bool
    }

    /// A finished segment counts as gold when it beats the personal best by this share or more.
    public static let goldFactor = 0.75

    static func phase(_ s: Status) -> Phase {
        switch s {
        case .done: return .split
        case .working: return .running
        case .waiting: return .paused
        case .error: return .reset
        case .idle: return .upcoming
        }
    }

    /// Seconds on a segment's clock. Finished, paused and reset segments stop at their last activity.
    public static func time(_ e: Entry, now: Date) -> Double? {
        guard let start = e.startedAt else { return nil }
        switch phase(e.status) {
        case .upcoming: return nil
        case .running: return max(0, now.timeIntervalSince(start))
        case .split, .paused, .reset: return max(0, (e.lastActivity ?? now).timeIntervalSince(start))
        }
    }

    /// The personal best: the median time of finished segments, or of every timed segment when
    /// nothing has finished yet. Nil when no segment has a time.
    public static func personalBest(_ entries: [Entry], now: Date) -> Double? {
        let done = entries.filter { $0.status == .done }.compactMap { time($0, now: now) }
        let pool = done.isEmpty ? entries.compactMap { time($0, now: now) } : done
        return median(pool)
    }

    public static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        let m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
    }

    /// Segments in run order: finished splits by finish time, then live segments by start time
    /// (needs-you and errors included), then upcoming ones by title.
    public static func segments(_ entries: [Entry], now: Date) -> [Segment] {
        let pb = personalBest(entries, now: now)
        let segs = entries.map { e -> Segment in
            let t = time(e, now: now)
            let p = phase(e.status)
            let delta: Double? = (t != nil && pb != nil) ? t! - pb! : nil
            let gold = p == .split && t != nil && pb != nil && pb! > 0 && t! <= pb! * goldFactor
            return Segment(entry: e, phase: p, time: t, delta: delta, isGold: gold)
        }
        func group(_ p: Phase) -> Int {
            switch p {
            case .split: return 0
            case .running, .paused, .reset: return 1
            case .upcoming: return 2
            }
        }
        return segs.sorted { a, b in
            let ga = group(a.phase), gb = group(b.phase)
            if ga != gb { return ga < gb }
            let ka: Date?, kb: Date?
            switch ga {
            case 0: ka = a.entry.lastActivity; kb = b.entry.lastActivity
            case 1: ka = a.entry.startedAt; kb = b.entry.startedAt
            default: ka = nil; kb = nil
            }
            if let ka, let kb, ka != kb { return ka < kb }
            if (ka == nil) != (kb == nil) { return ka != nil }
            if a.entry.title != b.entry.title { return a.entry.title < b.entry.title }
            return a.entry.id < b.entry.id
        }
    }

    /// The segment the run is on: the first needs-you segment, else the first running one,
    /// else the last split. Nil when there are no segments.
    public static func currentIndex(_ segments: [Segment]) -> Int? {
        if let i = segments.firstIndex(where: { $0.phase == .paused }) { return i }
        if let i = segments.firstIndex(where: { $0.phase == .running }) { return i }
        if let i = segments.lastIndex(where: { $0.phase == .split }) { return i }
        return segments.isEmpty ? nil : 0
    }

    // MARK: Main timer

    public struct Timer: Equatable, Sendable {
        /// Seconds since the run started.
        public let seconds: Double
        /// Stopped because a segment needs you.
        public let paused: Bool
        /// Nothing is running or waiting; the clock shows the finished run.
        public let finished: Bool

        public init(seconds: Double, paused: Bool, finished: Bool) {
            self.seconds = seconds; self.paused = paused; self.finished = finished
        }
    }

    /// The big clock. It counts from the earliest start. While any segment needs you it stops at the
    /// moment the first of them began waiting; when nothing is live it stops at the last activity.
    public static func timer(_ entries: [Entry], now: Date) -> Timer? {
        guard let start = entries.compactMap(\.startedAt).min() else { return nil }
        let waiting = entries.filter { $0.status == .waiting }
        if !waiting.isEmpty {
            let stop = waiting.map { $0.lastActivity ?? now }.min() ?? now
            return Timer(seconds: max(0, stop.timeIntervalSince(start)), paused: true, finished: false)
        }
        if entries.contains(where: { $0.status == .working }) {
            return Timer(seconds: max(0, now.timeIntervalSince(start)), paused: false, finished: false)
        }
        let end = entries.compactMap { $0.lastActivity ?? $0.startedAt }.max() ?? now
        return Timer(seconds: max(0, end.timeIntervalSince(start)), paused: false, finished: true)
    }

    // MARK: Formatting

    /// Run clock: "0.0", "5.2", "1:05.2", "12:34.5", "1:02:03.4". Tenths are optional.
    public static func clock(_ seconds: Double, tenths: Bool = true) -> String {
        let s = max(0, seconds)
        let whole = Int(s)
        let h = whole / 3600, m = (whole % 3600) / 60, sec = whole % 60
        let tenth = min(9, Int(((s - Double(whole)) * 10).rounded(.down)))
        func two(_ v: Int) -> String { v < 10 ? "0\(v)" : "\(v)" }
        var out: String
        if h > 0 { out = "\(h):\(two(m)):\(two(sec))" } else if m > 0 { out = "\(m):\(two(sec))" } else { out = "\(sec)" }
        if tenths { out += ".\(tenth)" }
        return out
    }

    /// Segment time without tenths: "0:42", "12:34", "1:02:03"; "—" when unknown.
    public static func segmentTime(_ seconds: Double?) -> String {
        guard let seconds else { return "—" }
        let whole = Int(max(0, seconds))
        let h = whole / 3600, m = (whole % 3600) / 60, sec = whole % 60
        func two(_ v: Int) -> String { v < 10 ? "0\(v)" : "\(v)" }
        return h > 0 ? "\(h):\(two(m)):\(two(sec))" : "\(m):\(two(sec))"
    }

    /// LiveSplit-style delta: "−12.3" or "+12.3" under a minute, "−1:23" / "+1:02:03" above; "" when unknown.
    public static func deltaText(_ delta: Double?) -> String {
        guard let delta else { return "" }
        let sign = delta < 0 ? "−" : "+"
        let a = abs(delta)
        if a < 60 {
            let tenths = Int((a * 10).rounded(.down))
            return "\(sign)\(tenths / 10).\(tenths % 10)"
        }
        return sign + segmentTime(a)
    }

    // MARK: Fitting

    /// Which segments to show in `capacity` rows: the current one with up to `before` rows of
    /// history above it, filled downwards with what comes next and upwards when the list ends.
    public static func window(count: Int, current: Int?, capacity: Int, before: Int) -> Range<Int> {
        guard count > 0, capacity > 0 else { return 0..<0 }
        if count <= capacity { return 0..<count }
        let cur = min(max(current ?? 0, 0), count - 1)
        var lo = max(0, cur - max(0, min(before, capacity - 1)))
        if lo + capacity > count { lo = count - capacity }
        return lo..<(lo + capacity)
    }

    /// Counts for the footer.
    public struct Tally: Equatable, Sendable {
        public let splits: Int
        public let golds: Int
        public let live: Int
        public let waiting: Int
        public let total: Int

        public init(splits: Int, golds: Int, live: Int, waiting: Int, total: Int) {
            self.splits = splits; self.golds = golds; self.live = live; self.waiting = waiting; self.total = total
        }
    }

    public static func tally(_ segments: [Segment]) -> Tally {
        Tally(splits: segments.filter { $0.phase == .split }.count,
              golds: segments.filter(\.isGold).count,
              live: segments.filter { $0.phase == .running }.count,
              waiting: segments.filter { $0.phase == .paused }.count,
              total: segments.count)
    }

    /// Sum of the gold segments' savings against the personal best, in seconds (always >= 0).
    public static func timeSave(_ segments: [Segment]) -> Double {
        segments.filter(\.isGold).reduce(0) { $0 + max(0, -($1.delta ?? 0)) }
    }
}
