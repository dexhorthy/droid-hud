import Foundation

/// Decides how long to wait before the next refresh: fast while droids work, slower when
/// everything is idle, and exponential backoff with jitter after failures.
public struct PollScheduler: Codable, Hashable, Sendable {
    public var activeInterval: TimeInterval = 5
    public var idleInterval: TimeInterval = 20
    public var backgroundInterval: TimeInterval = 60
    public var maxBackoff: TimeInterval = 300
    /// Fleet data (computers, automations, run stats) refreshes on this slower cadence.
    public var fleetInterval: TimeInterval = 60

    public init() {}

    public func nextDelay(anyActive: Bool, hudVisible: Bool, consecutiveFailures: Int, retryAfter: TimeInterval? = nil,
                          jitter: Double = Double.random(in: 0...1)) -> TimeInterval {
        if consecutiveFailures > 0 {
            if let retryAfter { return min(max(retryAfter, 1), maxBackoff) }
            let base = min(activeInterval * pow(2, Double(consecutiveFailures)), maxBackoff)
            return base * (0.8 + 0.4 * jitter)
        }
        if anyActive { return activeInterval }
        return hudVisible ? idleInterval : backgroundInterval
    }
}

public enum ConnectionState: Hashable, Sendable {
    case connecting
    case live
    case degraded(String)
    case offline(String, retryAt: Date)
    case unauthorized(String)
    case noKey
    case demo

    public var isHealthy: Bool {
        switch self {
        case .live, .demo: return true
        default: return false
        }
    }

    public var label: String {
        switch self {
        case .connecting: return "Connecting…"
        case .live: return "Live"
        case .degraded(let m): return "Degraded: \(m)"
        case .offline(let m, _): return "Offline: \(m)"
        case .unauthorized(let m): return m
        case .noKey: return "No API key"
        case .demo: return "Demo mode"
        }
    }
}
