import Foundation

/// Pure maths for the Oscilloscope view: each droid is a channel whose waveform shape comes from its status,
/// drawn on a scope graticule. Foundation only, so it builds and tests on Linux.
public enum OscilloscopeLayout {
    /// Horizontal divisions on the graticule (a real scope has 10).
    public static let divisions = 10
    /// Seconds for a trace to scroll one division. Slow on purpose: nothing loops faster than 2.8s.
    public static let secondsPerDivision: Double = 3

    /// A stable seed from a droid id (Swift's `hashValue` changes between runs).
    public static func seed(_ id: String) -> Int {
        id.unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0x7fff_ffff }
    }

    /// Most urgent first, then the original order.
    public static func ordered(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.enumerated()
            .sorted { ($0.element.status.urgency, $0.offset) < ($1.element.status.urgency, $1.offset) }
            .map(\.element)
    }

    /// 1 when the droid did something in the last 30 s, easing to 0 by about 15 minutes. 0 if unknown.
    public static func recency(_ last: Date?, now: Date) -> Double {
        guard let last else { return 0 }
        let age = now.timeIntervalSince(last)
        if age <= 30 { return 1 }
        return max(0, min(1, exp(-(age - 30) / 300)))
    }

    /// Cycles per division for a working droid's sine: 0.5 to 1.5.
    public static func frequency(seed: Int) -> Double { 0.5 + Double(seed % 5) * 0.25 }

    /// Height of the trace in -1...1 at `x` divisions, with the trace scrolled by `shift` divisions.
    /// working: a sine whose amplitude follows recent activity; waiting: a full square wave;
    /// error: a flat line broken by clipped spikes; idle: a tiny ripple; done: flat.
    public static func sample(_ status: ModeStatus, seed: Int, activity: Double, x: Double, shift: Double) -> Double {
        let t = x + shift + Double(seed % 97) / 13
        switch status {
        case .working:
            let a = 0.3 + 0.6 * max(0, min(1, activity))
            let f = frequency(seed: seed)
            return a * (0.85 * sin(2 * .pi * f * t) + 0.15 * sin(2 * .pi * 3.1 * f * t))
        case .waiting:
            let p = (t * 0.5).truncatingRemainder(dividingBy: 1)
            return (p < 0 ? p + 1 : p) < 0.5 ? 0.75 : -0.75
        case .error:
            var p = (t / 2.5).truncatingRemainder(dividingBy: 1)
            if p < 0 { p += 1 }
            let d = abs(p - 0.5)
            guard d < 0.06 else { return 0 }
            return min(1, (0.06 - d) / 0.03) * (p < 0.5 ? 1 : -1)
        case .idle:
            return 0.06 * sin(2 * .pi * 0.3 * t)
        case .done:
            return 0
        }
    }

    /// `points` samples evenly spread over the full graticule width, as heights in -1...1.
    public static func trace(_ d: ModeDroid, now: Date, points: Int, divisions: Int = divisions) -> [Double] {
        guard points > 1 else { return [] }
        let s = seed(d.id)
        let shift = now.timeIntervalSinceReferenceDate / secondsPerDivision
        let activity = recency(d.lastActivity, now: now)
        return (0..<points).map { i in
            let x = Double(i) / Double(points - 1) * Double(divisions)
            return sample(d.status, seed: s, activity: activity, x: x, shift: shift)
        }
    }

    /// How many channels fit in `height` when each needs at least `minLane` points; the rest are summarized.
    public static func lanes(count: Int, height: Double, minLane: Double) -> (shown: Int, laneHeight: Double) {
        guard count > 0, height > 0, minLane > 0 else { return (0, 0) }
        let fit = max(1, Int((height / minLane).rounded(.down)))
        let shown = min(count, fit)
        // Leave room for a "+N more" line when channels are cut.
        let slots = shown < count ? max(1, shown - 1) : shown
        return (slots, height / Double(shown))
    }

    /// Lane index for a vertical position, or nil outside the lanes.
    public static func lane(atY y: Double, laneHeight: Double, shown: Int) -> Int? {
        guard laneHeight > 0, y >= 0 else { return nil }
        let i = Int(y / laneHeight)
        return i < shown ? i : nil
    }

    /// Channel label, `CH01`.
    public static func channel(_ index: Int) -> String { String(format: "CH%02d", index + 1) }
}
