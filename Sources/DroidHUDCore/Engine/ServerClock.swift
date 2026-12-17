import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Estimates how far the server's clock is from this machine's, from the `Date` header
/// on API responses. Factory timestamps are server time; when the local clock is off,
/// running droids look stalled (clock ahead) or never stall and show "in 3m" (clock behind).
public final class ServerClock: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [TimeInterval] = []
    private let maxSamples = 9

    public init() {}

    /// Server time minus local time, the median of recent samples. Nil until a response
    /// with a `Date` header arrives.
    public var offset: TimeInterval? {
        lock.lock(); defer { lock.unlock() }
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        return sorted[sorted.count / 2]
    }

    public func record(serverDate: Date, receivedAt: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        // The header has one-second resolution and is stamped before the body is sent,
        // so half a second is added to centre the estimate.
        samples.append(serverDate.timeIntervalSince(receivedAt) + 0.5)
        if samples.count > maxSamples { samples.removeFirst(samples.count - maxSamples) }
    }

    public func record(_ response: HTTPURLResponse, receivedAt: Date = Date()) {
        if let header = response.value(forHTTPHeaderField: "Date"), let date = Self.parseHTTPDate(header) {
            record(serverDate: date, receivedAt: receivedAt)
        }
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        samples.removeAll()
    }

    /// Parses an IMF-fixdate such as `Wed, 17 Dec 2026 05:10:32 GMT` (RFC 9110).
    public static func parseHTTPDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        for format in ["EEE, dd MMM yyyy HH:mm:ss zzz", "EEEE, dd-MMM-yy HH:mm:ss zzz", "EEE MMM d HH:mm:ss yyyy"] {
            f.dateFormat = format
            if let d = f.date(from: s.trimmingCharacters(in: .whitespaces)) { return d }
        }
        return nil
    }

    /// Formats a date as an IMF-fixdate, for tests and the mock server.
    public static func httpDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return f.string(from: date)
    }
}

/// Moves server timestamps onto the local clock so everything downstream can compare
/// them with `Date()`.
public enum ClockSkew {
    /// Offsets smaller than this are left alone: they are within the header's precision
    /// plus network latency, and shifting would only add jitter.
    public static let threshold: TimeInterval = 5

    public static func correct(_ inputs: inout SnapshotBuilder.Inputs, serverOffset: TimeInterval?) {
        guard let offset = serverOffset, abs(offset) >= threshold else { return }
        let ms = EpochMillis((offset * 1000).rounded())
        func shift(_ v: EpochMillis) -> EpochMillis { v - ms }
        func shiftD(_ v: Double) -> Double { v - Double(ms) }
        func fix(_ s: inout Session) {
            s.createdAt = shift(s.createdAt)
            s.updatedAt = shift(s.updatedAt)
            s.completedAt = s.completedAt.map(shift)
            s.archivedAt = s.archivedAt.map(shift)
            if var a = s.attention { a.since = a.since.map(shift); s.attention = a }
        }
        for i in inputs.sessions.indices { fix(&inputs.sessions[i]) }
        for key in inputs.children.keys {
            guard var kids = inputs.children[key] else { continue }
            for i in kids.indices { fix(&kids[i]) }
            inputs.children[key] = kids
        }
        inputs.workstreams = inputs.workstreams.map { w in
            var w = w
            w.createdAt = shift(w.createdAt)
            w.updatedAt = shift(w.updatedAt)
            if var a = w.attention { a.since = a.since.map(shift); w.attention = a }
            if var p = w.preview { p.at = shift(p.at); w.preview = p }
            return w
        }
        for i in inputs.computers.indices {
            inputs.computers[i].lastSeenAt = inputs.computers[i].lastSeenAt.map(shiftD)
        }
        for i in inputs.automations.indices {
            inputs.automations[i].automation.nextExpectedRunAt = inputs.automations[i].automation.nextExpectedRunAt.map(shift)
            for r in inputs.automations[i].recentRuns.indices {
                inputs.automations[i].recentRuns[r].startedAt = shiftD(inputs.automations[i].recentRuns[r].startedAt)
                inputs.automations[i].recentRuns[r].completedAt = inputs.automations[i].recentRuns[r].completedAt.map(shiftD)
            }
        }
    }
}
