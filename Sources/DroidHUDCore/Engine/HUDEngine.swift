import Foundation

/// Drives polling: loads snapshots on the scheduler's cadence, diffs them into events and
/// publishes updates. One engine per API profile.
public actor HUDEngine {
    public struct Update: Sendable {
        public var snapshot: HUDSnapshot
        public var events: [HUDEvent]
        public var connection: ConnectionState
        public var history: ActivityHistory
        public var lastError: APIError?
    }

    public let loader: SnapshotLoader
    public var scheduler: PollScheduler
    public var thresholds = WatchThresholds()
    let isDemo: Bool

    private var snapshot: HUDSnapshot?
    private var history = ActivityHistory()
    private var failures = 0
    /// How long `run` waits after the last failed refresh; also what the offline badge counts down.
    private var retryDelay: TimeInterval = 0
    /// Longest wait between retries before anything has loaded. With nothing on screen, backing off to
    /// minutes leaves the HUD saying "Offline" long after the network is back.
    public static let firstLoadMaxBackoff: TimeInterval = 10
    private var lastFleetFetch: Date?
    private var hudVisible = true
    private var wakeRequested = false
    private var loop: Task<Void, Never>?
    private var continuation: AsyncStream<Update>.Continuation?
    private var connection: ConnectionState = .connecting

    public init(loader: SnapshotLoader, scheduler: PollScheduler = PollScheduler(), isDemo: Bool = false) {
        self.loader = loader
        self.scheduler = scheduler
        self.isDemo = isDemo
    }

    /// The update stream. Calling this again replaces the previous subscriber.
    public func updates() -> AsyncStream<Update> {
        AsyncStream { cont in
            self.continuation = cont
        }
    }

    public func start() {
        guard loop == nil else { return }
        loop = Task { await self.run() }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
        continuation?.finish()
    }

    public func refreshNow() { wakeRequested = true }

    public func setHUDVisible(_ visible: Bool) {
        hudVisible = visible
        if visible { wakeRequested = true }
    }

    public func setScheduler(_ s: PollScheduler) { scheduler = s }

    public func setThresholds(_ t: WatchThresholds) { thresholds = t }

    public var currentSnapshot: HUDSnapshot? { snapshot }

    /// Performs one refresh immediately and returns the update (also published to the stream).
    @discardableResult
    public func tick(now: Date = Date()) async -> Update {
        let includeFleet = lastFleetFetch.map { now.timeIntervalSince($0) >= scheduler.fleetInterval } ?? true
        do {
            let next = try await loader.load(includeFleet: includeFleet, previous: snapshot, now: now)
            if includeFleet { lastFleetFetch = now }
            var events = EventDiffer.diff(from: snapshot, to: next, thresholds: thresholds)
            if failures > 0 && snapshot != nil {
                events.insert(HUDEvent(kind: .connectionRestored, date: now, title: "Back online"), at: 0)
            }
            failures = 0
            snapshot = next
            history.record(ActivitySample(snapshot: next))
            connection = isDemo ? .demo : .live
            return publish(events: events, error: nil)
        } catch {
            let apiError = (error as? APIError) ?? .transport(String(describing: error))
            failures += 1
            if var last = snapshot, last.staleSince == nil {
                last.staleSince = last.fetchedAt
                snapshot = last
            }
            var events: [HUDEvent] = []
            if failures == 1 && snapshot != nil && !apiError.isAuthProblem {
                events.append(HUDEvent(kind: .connectionLost, date: now, title: "Lost connection to Factory", detail: apiError.description))
            }
            retryDelay = failureDelay(apiError)
            switch apiError {
            case .missingAPIKey: connection = .noKey
            case .unauthorized: connection = .unauthorized(apiError.description)
            default:
                connection = failures < 2 ? .degraded(apiError.description) : .offline(apiError.description, retryAt: now.addingTimeInterval(retryDelay))
            }
            return publish(events: events, error: apiError)
        }
    }

    private func publish(events: [HUDEvent], error: APIError?) -> Update {
        let update = Update(snapshot: snapshot ?? .empty, events: events, connection: connection, history: history, lastError: error)
        continuation?.yield(update)
        return update
    }

    private func failureDelay(_ e: APIError) -> TimeInterval {
        if e.isAuthProblem { return scheduler.maxBackoff }
        let server = retryAfter(e)
        let delay = scheduler.nextDelay(anyActive: false, hudVisible: hudVisible, consecutiveFailures: failures, retryAfter: server)
        // A server's Retry-After is honoured; only our own backoff is capped.
        return snapshot == nil && server == nil ? min(delay, Self.firstLoadMaxBackoff) : delay
    }

    private func retryAfter(_ e: APIError) -> TimeInterval? {
        if case .rateLimited(let r) = e { return r }
        return nil
    }

    private func run() async {
        while !Task.isCancelled {
            let update = await tick()
            let delay: TimeInterval
            if update.lastError != nil {
                delay = retryDelay
            } else {
                let active = snapshot?.sessions.contains { $0.isActive } ?? false
                delay = scheduler.nextDelay(anyActive: active, hudVisible: hudVisible, consecutiveFailures: 0)
            }
            wakeRequested = false
            let deadline = Date().addingTimeInterval(delay)
            while Date() < deadline && !wakeRequested && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
    }
}
