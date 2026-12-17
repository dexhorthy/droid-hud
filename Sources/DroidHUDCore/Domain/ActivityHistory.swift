import Foundation

public struct ActivitySample: Codable, Hashable, Sendable {
    public var date: Date
    public var running: Int
    public var needsInput: Int
    public var queued: Int
    public var idle: Int
    public var credits: Double
    public init(date: Date, running: Int, needsInput: Int, queued: Int, idle: Int, credits: Double) {
        self.date = date; self.running = running; self.needsInput = needsInput; self.queued = queued; self.idle = idle; self.credits = credits
    }
    public init(snapshot: HUDSnapshot) {
        self.init(date: snapshot.fetchedAt, running: snapshot.count(.running), needsInput: snapshot.count(.needsInput),
                  queued: snapshot.count(.queued), idle: snapshot.count(.idle),
                  credits: snapshot.sessions.compactMap(\.credits).reduce(0, +))
    }
    public var active: Int { running + needsInput + queued }
}

/// A bounded history of fleet activity for sparklines and the activity chart.
public struct ActivityHistory: Codable, Hashable, Sendable {
    public private(set) var samples: [ActivitySample] = []
    public var capacity: Int

    public init(capacity: Int = 720) { self.capacity = capacity }

    public mutating func record(_ s: ActivitySample) {
        samples.append(s)
        if samples.count > capacity { samples.removeFirst(samples.count - capacity) }
    }

    /// Max of a value over equal time buckets covering `window`, oldest first.
    public func buckets(_ count: Int, window: TimeInterval, now: Date = Date(), value: (ActivitySample) -> Double) -> [Double] {
        guard count > 0 else { return [] }
        let width = window / Double(count)
        let start = now.addingTimeInterval(-window)
        var out = [Double](repeating: 0, count: count)
        for s in samples where s.date > start && s.date <= now {
            let i = min(count - 1, Int(s.date.timeIntervalSince(start) / width))
            out[i] = max(out[i], value(s))
        }
        return out
    }

    /// Credits spent per hour, estimated from the change in total credits over `window`.
    public func creditBurnPerHour(window: TimeInterval = 3600, now: Date = Date()) -> Double? {
        let recent = samples.filter { $0.date >= now.addingTimeInterval(-window) }
        guard let first = recent.first, let last = recent.last, last.date > first.date else { return nil }
        let delta = max(0, last.credits - first.credits)
        return delta / last.date.timeIntervalSince(first.date) * 3600
    }
}

public enum Sparkline {
    static let ticks: [Character] = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]

    public static func render(_ values: [Double]) -> String {
        guard let hi = values.max(), hi > 0 else { return String(repeating: "▁", count: values.count) }
        return String(values.map { v in ticks[min(ticks.count - 1, Int((v / hi) * Double(ticks.count - 1) + 0.5))] })
    }

    /// Values scaled to 0...1 for drawing.
    /// A fixed-width progress bar such as "██████░░░░".
    public static func bar(_ fraction: Double, width: Int) -> String {
        let filled = Int((min(max(fraction, 0), 1) * Double(width)).rounded())
        return String(repeating: "█", count: filled) + String(repeating: "░", count: width - filled)
    }

    public static func normalized(_ values: [Double]) -> [Double] {
        guard let hi = values.max(), hi > 0 else { return values.map { _ in 0 } }
        return values.map { $0 / hi }
    }
}
