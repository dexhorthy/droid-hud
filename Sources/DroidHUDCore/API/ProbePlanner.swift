import Foundation

/// Chooses which running droids get a pending-prompt probe on a refresh.
///
/// The plain session list doesn't report attention, so a droid only shows as waiting if
/// it is probed. Probing just the newest droids misses one that has waited a while: it
/// stops updating and sinks below the cut. Half the budget goes to the newest droids,
/// the rest walks the older ones round-robin so every candidate is probed within a few
/// refreshes.
public enum ProbePlanner {
    /// - Parameters:
    ///   - candidates: probe candidates, most recently updated first.
    ///   - cap: probes allowed this refresh.
    ///   - cursor: rotation position carried over from the last refresh.
    /// - Returns: ids to probe, newest first then the rotated tail, and the next cursor.
    public static func plan(candidates: [String], cap: Int, cursor: Int) -> (ids: [String], nextCursor: Int) {
        guard cap > 0, !candidates.isEmpty else { return ([], cursor) }
        if candidates.count <= cap { return (candidates, 0) }
        // Rounding the head down keeps at least one rotating slot, so a budget of 1 still
        // walks the whole fleet instead of re-probing the newest droid forever.
        let headCount = cap / 2
        let head = Array(candidates.prefix(headCount))
        let tail = Array(candidates.dropFirst(headCount))
        let take = min(cap - headCount, tail.count)
        let start = ((cursor % tail.count) + tail.count) % tail.count
        let rotated = (0..<take).map { tail[(start + $0) % tail.count] }
        return (head + rotated, (start + take) % tail.count)
    }
}

/// Rotation state that outlives a single refresh. The loader is a value type copied into
/// the refresh engine, so the cursor lives in a shared box.
public final class ProbeRotation: @unchecked Sendable {
    private let lock = NSLock()
    private var cursor = 0

    public init() {}

    public func plan(candidates: [String], cap: Int) -> [String] {
        lock.lock(); defer { lock.unlock() }
        let p = ProbePlanner.plan(candidates: candidates, cap: cap, cursor: cursor)
        cursor = p.nextCursor
        return p.ids
    }
}
