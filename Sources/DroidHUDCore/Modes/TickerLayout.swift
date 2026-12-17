import Foundation

// Pure maths for the Ticker view: workstreams trade like stocks, priced by the tokens their droids spend.
// Nothing here knows about SwiftUI, so it builds and tests on Linux.
//
// What the ticker encodes (and nothing else):
// - A row is one workstream, under its full name. Droids outside a workstream share one row.
// - The price is the workstream's token spend per minute over the last five minutes, measured from
//   the usage the HUD has seen rise between refreshes. Nothing is estimated: a workstream the HUD has
//   not seen spend yet has no price.
// - The sparkline is that spend, minute by minute, over the last 30 minutes (only as far back as the
//   HUD has been watching).
// - Order is urgency, then price: workstreams with a droid waiting on you (HALT), then ones with an
//   error, then the rest by price. Idle workstreams sit at the bottom, greyed, with how long ago they
//   last did anything instead of a price.

// MARK: - Usage history

/// Token readings per droid, as the HUD sees them over time. A droid's usage only ever grows, so the
/// spend between two readings is their difference, spread evenly between them.
/// A reference type on purpose: views record into it while building their body, and the shared
/// instance keeps the history when the view is switched away and back.
public final class TokenHistory: @unchecked Sendable {
    public static let shared = TokenHistory()

    struct Sample: Equatable { var t: Date; var tokens: Int }

    /// Readings older than this are dropped; it covers the 30-minute sparkline and the 5-minute price.
    public static let keep: TimeInterval = 35 * 60

    private var samples: [String: [Sample]] = [:]
    private let lock = NSLock()

    public init() {}

    /// Records each droid's usage at `t`. A reading no newer than the droid's last one is ignored, so
    /// recording the same snapshot twice is harmless. Time running backwards (a different data source)
    /// or usage going down (a reset) starts that droid's history again.
    public func record(_ droids: [ModeDroid], at t: Date) {
        lock.lock(); defer { lock.unlock() }
        for d in droids {
            guard let tokens = d.tokens, tokens >= 0 else { continue }
            var list = samples[d.id] ?? []
            if let last = list.last {
                if t == last.t { continue }
                if t < last.t || tokens < last.tokens { list = [] }
            }
            list.append(Sample(t: t, tokens: tokens))
            samples[d.id] = list
        }
        let cutoff = t.addingTimeInterval(-Self.keep)
        for (id, list) in samples {
            // A droid not seen for the whole window has left; forget it.
            guard let last = list.last, last.t >= cutoff else { samples[id] = nil; continue }
            // Keep one reading from before the cutoff as the baseline for the spend just after it.
            if let i = list.lastIndex(where: { $0.t < cutoff }), i > 0 { samples[id] = Array(list[i...]) }
        }
    }

    /// Tokens `ids` spent in (from, to], or nil when no pair of readings overlaps the window.
    public func spend(_ ids: Set<String>, from: Date, to: Date) -> Double? {
        lock.lock(); defer { lock.unlock() }
        var total = 0.0
        var seen = false
        for id in ids {
            guard let list = samples[id], list.count >= 2 else { continue }
            for (a, b) in zip(list, list.dropFirst()) {
                let lo = max(from, a.t), hi = min(to, b.t)
                guard hi > lo else { continue }
                seen = true
                total += Double(b.tokens - a.tokens) * hi.timeIntervalSince(lo) / b.t.timeIntervalSince(a.t)
            }
        }
        return seen ? total : nil
    }

    /// The earliest time from which `ids` have a measured spend, or nil when none do yet.
    public func measuredSince(_ ids: Set<String>) -> Date? {
        lock.lock(); defer { lock.unlock() }
        return ids.compactMap { id -> Date? in
            guard let list = samples[id], list.count >= 2 else { return nil }
            return list.first?.t
        }.min()
    }

    public func forget() {
        lock.lock(); defer { lock.unlock() }
        samples = [:]
    }

    var droidCount: Int { lock.lock(); defer { lock.unlock() }; return samples.count }
}

// MARK: - Board

public enum TickerLayout {
    /// The price window.
    public static let priceWindow: TimeInterval = 5 * 60
    /// The sparkline: this many one-minute buckets, ending now.
    public static let sparkMinutes = 30
    /// A price needs at least this much measured time, so one early reading doesn't swing it.
    static let minMeasured: TimeInterval = 30
    public static let otherName = "No workstream"

    public enum RowState: Int, Comparable, Sendable {
        case halt, error, trading, idle
        public static func < (a: RowState, b: RowState) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Row: Identifiable, Equatable, Sendable {
        /// The workstream's name, or `otherName`.
        public var id: String
        public var state: RowState
        public var droidIDs: [String]
        public var working: Int
        public var waiting: Int
        public var errors: Int
        /// Tokens per minute over the price window; nil until measured.
        public var price: Double?
        /// Tokens per minute in each of the last `sparkMinutes` minutes, oldest first; nil before measuring began.
        public var spark: [Double?]
        /// How long the longest-waiting droid has waited, for HALT rows.
        public var waitedSince: Date?
        /// The latest activity of any droid in the row.
        public var lastActivity: Date?
        public var isOther: Bool { id == TickerLayout.otherName }
    }

    /// The workstream a droid trades under. An orchestrator droid carries no workstream but is named after
    /// one, so it joins that workstream's row instead of the catch-all.
    public static func group(_ d: ModeDroid, names: Set<String>) -> String {
        if let w = d.workstream?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty { return w }
        return names.contains(d.title) ? d.title : otherName
    }

    public static func rows(_ droids: [ModeDroid], history: TokenHistory, now: Date) -> [Row] {
        let names = Set(droids.compactMap { $0.workstream?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        var groups: [String: [ModeDroid]] = [:]
        for d in droids { groups[group(d, names: names), default: []].append(d) }
        let rows = groups.map { name, members -> Row in
            let ids = Set(members.map(\.id))
            let waiting = members.filter { $0.status == .waiting }
            let errors = members.filter { $0.status == .error }.count
            let working = members.filter { $0.status == .working }.count
            let state: RowState = !waiting.isEmpty ? .halt : errors > 0 ? .error : working > 0 ? .trading : .idle
            return Row(id: name, state: state, droidIDs: members.map(\.id).sorted(), working: working,
                       waiting: waiting.count, errors: errors,
                       price: state == .idle ? nil : price(ids, history: history, now: now),
                       spark: state == .idle ? [] : spark(ids, history: history, now: now),
                       waitedSince: waiting.compactMap { $0.lastActivity ?? $0.startedAt }.min(),
                       lastActivity: members.compactMap { $0.lastActivity ?? $0.startedAt }.max())
        }
        return rows.sorted { a, b in
            if a.state != b.state { return a.state < b.state }
            if a.isOther != b.isOther { return !a.isOther }
            if a.state == .idle {
                let ta = a.lastActivity ?? .distantPast, tb = b.lastActivity ?? .distantPast
                return ta != tb ? ta > tb : a.id < b.id
            }
            let pa = a.price ?? -1, pb = b.price ?? -1
            return pa != pb ? pa > pb : a.id < b.id
        }
    }

    /// Tokens per minute over the last `priceWindow`, or over as much of it as has been measured.
    public static func price(_ ids: Set<String>, history: TokenHistory, now: Date) -> Double? {
        guard let since = history.measuredSince(ids) else { return nil }
        let from = max(now.addingTimeInterval(-priceWindow), since)
        let span = now.timeIntervalSince(from)
        guard span >= minMeasured, let spent = history.spend(ids, from: from, to: now) else { return nil }
        return spent / (span / 60)
    }

    /// Spend per minute for each of the last `sparkMinutes` minutes; nil for minutes before measuring began.
    public static func spark(_ ids: Set<String>, history: TokenHistory, now: Date) -> [Double?] {
        guard let since = history.measuredSince(ids) else { return [] }
        return (0..<sparkMinutes).map { k in
            let end = now.addingTimeInterval(-Double(sparkMinutes - 1 - k) * 60)
            let start = end.addingTimeInterval(-60)
            guard end > since else { return nil }
            let from = max(start, since)
            return (history.spend(ids, from: from, to: end) ?? 0) / (end.timeIntervalSince(from) / 60)
        }
    }

    // MARK: Formatting

    /// "820", "12.4K", "312K", "1.20M".
    public static func price(_ value: Double) -> String {
        let t = max(0, value)
        if t < 1_000 { return String(Int(t.rounded())) }
        if t < 100_000 { return String(format: "%.1fK", t / 1_000) }
        if t < 1_000_000 { return String(format: "%.0fK", t / 1_000) }
        if t < 100_000_000 { return String(format: "%.2fM", t / 1_000_000) }
        return String(format: "%.0fM", t / 1_000_000)
    }

    /// "now", "45s", "12m", "3h", "2d".
    public static func age(since start: Date?, now: Date) -> String {
        guard let start else { return "" }
        let s = max(0, now.timeIntervalSince(start))
        if s < 5 { return "now" }
        if s < 60 { return "\(Int(s))s" }
        if s < 3_600 { return "\(Int(s / 60))m" }
        if s < 86_400 { return "\(Int(s / 3_600))h" }
        return "\(Int(s / 86_400))d"
    }

    /// The line under a trading row's name: "HALT 4m", "1 error", "3 working".
    public static func detail(_ r: Row, now: Date) -> String {
        switch r.state {
        case .halt:
            let waited = age(since: r.waitedSince, now: now)
            let who = r.waiting > 1 ? "\(r.waiting) waiting" : "waiting"
            return waited.isEmpty ? "HALT · \(who)" : "HALT · \(who) \(waited)"
        case .error: return r.errors == 1 ? "1 error" : "\(r.errors) errors"
        case .trading: return r.working == 1 ? "1 working" : "\(r.working) working"
        case .idle: return age(since: r.lastActivity, now: now)
        }
    }

    // MARK: Tape (strip only)

    /// A looping tape of items with gaps between them. When the items fit the viewport the tape
    /// stands still and is left-aligned; otherwise it scrolls and wraps seamlessly.
    public struct Tape: Equatable, Sendable {
        public let widths: [Double]
        public let gap: Double

        public init(widths: [Double], gap: Double) {
            self.widths = widths
            self.gap = gap
        }

        public var cycle: Double { widths.reduce(0) { $0 + $1 + gap } }
        public var naturalWidth: Double { widths.isEmpty ? 0 : cycle - gap }
        public func scrolls(in viewport: Double) -> Bool { naturalWidth > viewport }

        public var starts: [Double] {
            var x = 0.0
            return widths.map { w in defer { x += w + gap }; return x }
        }

        /// Items visible in `viewport` when the tape has moved `offset` points to the left.
        public func placements(offset: Double, viewport: Double) -> [Placement] {
            guard !widths.isEmpty, viewport > 0 else { return [] }
            let starts = self.starts
            guard scrolls(in: viewport) else {
                return widths.indices.map { Placement(index: $0, x: starts[$0], width: widths[$0]) }
            }
            let c = cycle
            let o = offset.truncatingRemainder(dividingBy: c)
            let shift = o < 0 ? o + c : o
            var out: [Placement] = []
            var lap = 0.0
            while lap - shift < viewport {
                for i in widths.indices {
                    let x = lap + starts[i] - shift
                    if x + widths[i] > 0 && x < viewport { out.append(Placement(index: i, x: x, width: widths[i])) }
                }
                lap += c
            }
            return out
        }

        public func hit(x: Double, offset: Double, viewport: Double) -> Int? {
            placements(offset: offset, viewport: viewport).first { x >= $0.x && x < $0.x + $0.width }?.index
        }
    }

    public struct Placement: Equatable, Sendable {
        public let index: Int
        public let x: Double
        public let width: Double
    }

    /// Tape position that advances at `speed` points per second and freezes while paused
    /// (on hover) without jumping when it resumes.
    public struct Clock: Equatable, Sendable {
        public var anchorOffset: Double
        public var anchorDate: Date
        public var paused: Bool
        public let speed: Double

        public init(speed: Double, start: Date) {
            self.speed = speed
            anchorOffset = 0
            anchorDate = start
            paused = false
        }

        public func offset(at date: Date) -> Double {
            paused ? anchorOffset : anchorOffset + max(0, date.timeIntervalSince(anchorDate)) * speed
        }

        public mutating func pause(at date: Date) {
            guard !paused else { return }
            anchorOffset = offset(at: date)
            anchorDate = date
            paused = true
        }

        public mutating func resume(at date: Date) {
            guard paused else { return }
            anchorDate = date
            paused = false
        }
    }
}
