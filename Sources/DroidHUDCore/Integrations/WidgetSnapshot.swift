import Foundation

/// What the widgets, Control Center control and Shortcuts read when the app isn't answering:
/// a small, self-contained summary the app writes to its App Group container after each refresh.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    public static let maxDroids = 12

    public enum Connection: String, Codable, Hashable, Sendable {
        case live, demo, connecting, offline, signedOut, error
    }

    public struct Counts: Codable, Hashable, Sendable {
        public var needsYou = 0
        public var running = 0
        public var queued = 0
        public var idle = 0
        public var quiet = 0
        public var activeWorkstreams = 0
        public var finishedLastHour = 0
        public init() {}
        public var active: Int { needsYou + running + queued }
    }

    public var version: Int
    /// When the app wrote this file.
    public var generatedAt: Date
    /// When the data in it was fetched from Factory.
    public var dataAt: Date
    public var connection: Connection
    public var connectionDetail: String?
    public var isDemo: Bool
    public var profileName: String?
    /// The HUD theme, so widgets match the app.
    public var themeId: String?
    public var counts: Counts
    public var creditsToday: Double
    public var dailyCreditBudget: Double?
    public var creditBurnPerHour: Double?
    /// Active droids over the last `sparklineWindow`, oldest first, one value per bucket.
    public var sparkline: [Double]
    public var needsSparkline: [Double]
    public var sparklineWindow: TimeInterval
    /// The droids worth showing, most urgent first.
    public var droids: [WidgetDroid]

    public init(version: Int = WidgetSnapshot.currentVersion, generatedAt: Date, dataAt: Date, connection: Connection,
                connectionDetail: String? = nil, isDemo: Bool = false, profileName: String? = nil, counts: Counts = Counts(),
                creditsToday: Double = 0, dailyCreditBudget: Double? = nil, creditBurnPerHour: Double? = nil,
                sparkline: [Double] = [], needsSparkline: [Double] = [], sparklineWindow: TimeInterval = 7200,
                droids: [WidgetDroid] = [], themeId: String? = nil) {
        self.version = version; self.generatedAt = generatedAt; self.dataAt = dataAt; self.connection = connection
        self.connectionDetail = connectionDetail; self.isDemo = isDemo; self.profileName = profileName; self.counts = counts
        self.creditsToday = creditsToday; self.dailyCreditBudget = dailyCreditBudget; self.creditBurnPerHour = creditBurnPerHour
        self.sparkline = sparkline; self.needsSparkline = needsSparkline; self.sparklineWindow = sparklineWindow; self.droids = droids
        self.themeId = themeId
    }

    public var theme: HUDTheme { HUDTheme.named(themeId ?? HUDTheme.midnight.id) }

    /// What a widget shows before the app has ever run.
    public static func placeholder(now: Date = Date()) -> WidgetSnapshot {
        WidgetSnapshot(generatedAt: now, dataAt: now, connection: .connecting)
    }

    /// Sample data for the widget gallery, built from the same demo shapes the app uses.
    public static func preview(now: Date = Date()) -> WidgetSnapshot {
        var c = Counts()
        c.needsYou = 2; c.running = 4; c.queued = 1; c.idle = 9; c.activeWorkstreams = 2; c.finishedLastHour = 3
        func d(_ id: String, _ title: String, _ state: DroidState, repo: String?, ago: TimeInterval, wait: TimeInterval? = nil,
               label: String? = nil) -> WidgetDroid {
            WidgetDroid(id: id, title: title, state: state, repo: repo, branch: nil, attentionLabel: label,
                        waitingSince: wait.map { now.addingTimeInterval(-$0) }, startedAt: now.addingTimeInterval(-ago),
                        updatedAt: now.addingTimeInterval(-60))
        }
        return WidgetSnapshot(generatedAt: now, dataAt: now, connection: .demo, isDemo: true, counts: c, creditsToday: 412,
                              dailyCreditBudget: 1000, creditBurnPerHour: 86,
                              sparkline: [1, 2, 2, 3, 4, 4, 5, 6, 5, 6, 7, 7, 6, 7, 7, 8, 7, 7, 6, 7, 7, 7, 6, 7],
                              needsSparkline: [0, 0, 1, 1, 0, 0, 1, 2, 1, 1, 0, 1, 1, 2, 2, 1, 1, 2, 2, 2, 1, 2, 2, 2],
                              droids: [
                                d("demo-1", "Migrate billing to Stripe v2", .needsInput, repo: "web", ago: 2400, wait: 540, label: "Needs permission"),
                                d("demo-2", "Fix flaky checkout test", .needsInput, repo: "web", ago: 1300, wait: 120, label: "Has a question"),
                                d("demo-3", "Write release notes for 2.4", .running, repo: "docs", ago: 900),
                                d("demo-4", "Port HUD to Linux tray", .running, repo: "droid-hud", ago: 3100),
                                d("demo-5", "Bump dependencies", .running, repo: "api", ago: 420),
                                d("demo-6", "Profile cold start", .queued, repo: "api", ago: 60),
                              ])
    }

    public enum Freshness: Equatable, Sendable { case fresh, stale(TimeInterval) }

    /// Data older than `staleAfter` most likely means the app quit or lost its connection.
    public static let staleAfter: TimeInterval = 10 * 60

    public func freshness(now: Date) -> Freshness {
        let age = now.timeIntervalSince(dataAt)
        return age > WidgetSnapshot.staleAfter ? .stale(age) : .fresh
    }

    /// The moments a widget timeline needs entries for: now, once a minute after that so
    /// "waiting 18m" labels keep counting, and the moment the data turns stale (so the widget
    /// says so even if the app never writes again).
    public func timelineDates(now: Date, minutes: Int = 15) -> [Date] {
        var dates = (0...max(0, minutes)).map { now.addingTimeInterval(Double($0) * 60) }
        let staleAt = dataAt.addingTimeInterval(WidgetSnapshot.staleAfter + 1)
        if staleAt > now, !dates.contains(staleAt) { dates.append(staleAt) }
        return dates.sorted()
    }

    /// The droids that need the user, longest wait first.
    public var waiting: [WidgetDroid] { droids.filter { $0.state == .needsInput } }
    public var working: [WidgetDroid] { droids.filter { $0.state == .running || $0.state == .queued } }

    public var budgetFraction: Double? {
        guard let budget = dailyCreditBudget, budget > 0 else { return nil }
        return creditsToday / budget
    }

    /// "2 need you" / "4 running" / "All quiet", for the smallest surfaces.
    public var headline: String {
        if counts.needsYou > 0 { return "\(counts.needsYou) need\(counts.needsYou == 1 ? "s" : "") you" }
        if counts.running > 0 { return "\(counts.running) running" }
        if counts.queued > 0 { return "\(counts.queued) queued" }
        return "All quiet"
    }

    public var connectionLabel: String? {
        switch connection {
        case .live: return nil
        case .demo: return "Demo"
        case .connecting: return "Connecting…"
        case .offline: return "Offline"
        case .signedOut: return "Add an API key"
        case .error: return connectionDetail ?? "Error"
        }
    }

    /// Changes in anything a widget draws. Fetch and write times are left out on purpose, so an
    /// unchanged fleet doesn't spend the widget reload budget.
    public var contentSignature: Int {
        var h = Hasher()
        h.combine(connection); h.combine(isDemo); h.combine(counts); h.combine(profileName); h.combine(themeId)
        h.combine(Int(creditsToday.rounded())); h.combine(dailyCreditBudget)
        h.combine(sparkline.map { Int($0.rounded()) }); h.combine(needsSparkline.map { Int($0.rounded()) })
        for d in droids { h.combine(d.id); h.combine(d.state); h.combine(d.title); h.combine(d.attentionLabel); h.combine(d.stalled) }
        return h.finalize()
    }
}

/// One droid as the widgets show it.
public struct WidgetDroid: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var state: DroidState
    public var repo: String?
    public var branch: String?
    public var attentionLabel: String?
    public var waitingSince: Date?
    public var startedAt: Date
    public var updatedAt: Date
    public var pinned: Bool
    public var stalled: Bool
    public var pullRequests: Int
    public var credits: Double?
    public var workstreamTitle: String?

    public init(id: String, title: String, state: DroidState, repo: String? = nil, branch: String? = nil,
                attentionLabel: String? = nil, waitingSince: Date? = nil, startedAt: Date, updatedAt: Date,
                pinned: Bool = false, stalled: Bool = false, pullRequests: Int = 0, credits: Double? = nil,
                workstreamTitle: String? = nil) {
        self.id = id; self.title = title; self.state = state; self.repo = repo; self.branch = branch
        self.attentionLabel = attentionLabel; self.waitingSince = waitingSince; self.startedAt = startedAt
        self.updatedAt = updatedAt; self.pinned = pinned; self.stalled = stalled; self.pullRequests = pullRequests
        self.credits = credits; self.workstreamTitle = workstreamTitle
    }

    public var link: URL { DeepLink.session(id).url }

    /// "waiting 18m", "running 2h", "updated 5m ago": the short form the HUD cards use. Widgets
    /// draw text, not live timers, because a clock like "18:00" reads as a time of day.
    public func timeLabel(now: Date) -> String {
        func age(_ since: Date) -> String {
            let a = HUDFormat.shortAge(now.timeIntervalSince(since))
            return now.timeIntervalSince(since) < 60 ? "<1m" : a
        }
        if let since = waitingSince { return "waiting \(age(since))" }
        switch state {
        case .running: return "running \(age(startedAt))"
        case .queued: return "queued \(age(startedAt))"
        default: return "updated \(HUDFormat.relative(updatedAt, now: now))"
        }
    }

    /// The bare duration for tight rows: "18m", "<1m"; nil for finished droids.
    public func shortTime(now: Date) -> String? {
        let since: Date
        if let w = waitingSince { since = w } else if state == .running || state == .queued { since = startedAt } else { return nil }
        let t = now.timeIntervalSince(since)
        return t < 60 ? "<1m" : HUDFormat.shortAge(t)
    }

    /// "web · Needs permission" style subtitle.
    public var subtitle: String {
        let detail: String? = {
            if state == .needsInput { return attentionLabel ?? "Needs you" }
            if stalled { return "Quiet" }
            return nil
        }()
        let parts = [repo ?? workstreamTitle, detail].compactMap { $0 }
        return parts.isEmpty ? state.label : parts.joined(separator: " · ")
    }
}

extension WidgetSnapshot.Connection {
    public init(_ state: ConnectionState) {
        switch state {
        case .live: self = .live
        case .demo: self = .demo
        case .connecting: self = .connecting
        case .offline: self = .offline
        case .noKey, .unauthorized: self = .signedOut
        case .degraded: self = .error
        }
    }
}

extension WidgetSnapshot {
    /// Builds the widget summary from the app's state.
    public static func make(snapshot: HUDSnapshot, history: ActivityHistory, connection: ConnectionState,
                            pinned: Set<String> = [], muted: Set<String> = [], thresholds: WatchThresholds = WatchThresholds(),
                            profileName: String? = nil, themeId: String? = nil, now: Date = Date(), calendar: Calendar = .current,
                            sparklineBuckets: Int = 24, sparklineWindow: TimeInterval = 7200) -> WidgetSnapshot {
        let stats = HUDStats(snapshot: snapshot, now: now, calendar: calendar)
        var counts = Counts()
        counts.needsYou = stats.needsInput; counts.running = stats.running; counts.queued = stats.queued; counts.idle = stats.idle
        counts.activeWorkstreams = stats.activeWorkstreams; counts.finishedLastHour = stats.finishedLastHour
        if let stall = thresholds.stallAfter {
            counts.quiet = snapshot.sessions.filter { $0.isStalled(now: now, after: stall) }.count
        }
        let wsTitles = Dictionary(snapshot.workstreams.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })

        func widgetDroid(_ s: DroidSession) -> WidgetDroid {
            WidgetDroid(id: s.id, title: HUDFormat.truncate(s.title.isEmpty ? "Untitled droid" : s.title, 80), state: s.state,
                        repo: s.repo, branch: s.branch, attentionLabel: s.needsInput ? (s.attention?.kind?.label ?? "Needs you") : nil,
                        waitingSince: s.waitingSince, startedAt: s.createdAt, updatedAt: s.updatedAt, pinned: pinned.contains(s.id),
                        stalled: thresholds.stallAfter.map { s.isStalled(now: now, after: $0) } ?? false,
                        pullRequests: s.pullRequests.count, credits: s.credits,
                        workstreamTitle: s.workstreamId.flatMap { wsTitles[$0] })
        }

        let visible = snapshot.sessions.filter { $0.state != .archived && !muted.contains($0.id) && $0.role != .orchestrator }
        let waiting = snapshot.waitingQueue(now: now).filter { !muted.contains($0.id) }
        let working = visible.filter { $0.state == .running || $0.state == .queued }.sorted { a, b in
            let pa = pinned.contains(a.id), pb = pinned.contains(b.id)
            if pa != pb { return pa }
            if a.state != b.state { return a.state < b.state }
            return a.createdAt < b.createdAt
        }
        let pinnedIdle = visible.filter { $0.state == .idle && pinned.contains($0.id) }.sorted { $0.updatedAt > $1.updatedAt }
        let recentDone = visible.filter { $0.state == .idle && !pinned.contains($0.id) && ($0.completedAt ?? $0.updatedAt) > now.addingTimeInterval(-3600) }
            .sorted { ($0.completedAt ?? $0.updatedAt) > ($1.completedAt ?? $1.updatedAt) }

        var seen = Set<String>()
        var droids: [WidgetDroid] = []
        for s in waiting + working + pinnedIdle + recentDone where droids.count < maxDroids && seen.insert(s.id).inserted {
            droids.append(widgetDroid(s))
        }

        let detail: String? = {
            switch connection {
            case .degraded(let m), .unauthorized(let m): return HUDFormat.truncate(m, 60)
            case .offline(let m, _): return HUDFormat.truncate(m, 60)
            default: return nil
            }
        }()

        return WidgetSnapshot(generatedAt: now, dataAt: snapshot.fetchedAt == HUDSnapshot.empty.fetchedAt ? now : snapshot.fetchedAt,
                              connection: Connection(connection), connectionDetail: detail, isDemo: connection == .demo,
                              profileName: profileName, counts: counts, creditsToday: stats.creditsToday,
                              dailyCreditBudget: thresholds.dailyCreditBudget,
                              creditBurnPerHour: history.creditBurnPerHour(now: now),
                              sparkline: history.buckets(sparklineBuckets, window: sparklineWindow, now: now) { Double($0.active) },
                              needsSparkline: history.buckets(sparklineBuckets, window: sparklineWindow, now: now) { Double($0.needsInput) },
                              sparklineWindow: sparklineWindow, droids: droids, themeId: themeId)
    }
}

/// Reads and writes the widget summary as one JSON file in a shared directory (the App Group
/// container on macOS). Writes are atomic so a widget never reads half a file.
public struct WidgetSnapshotStore: Sendable {
    public static let fileName = "widget-snapshot.json"
    /// Info.plist key holding the App Group id; the bundling script fills it in.
    public static let appGroupInfoKey = "DroidHUDAppGroup"
    public static let defaultAppGroup = "group.com.dexhorthy.droidhud"
    /// Refuse to parse anything this large; the real file is a few kilobytes.
    public static let maxBytes = 512 * 1024

    /// Where the file lives inside the App Group container; the app and the widgets must agree.
    public static let containerSubpath = "Library/Application Support/DroidHUD"

    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    public static func inContainer(_ container: URL) -> WidgetSnapshotStore {
        WidgetSnapshotStore(directory: container.appendingPathComponent(containerSubpath, isDirectory: true))
    }

    public var fileURL: URL { directory.appendingPathComponent(WidgetSnapshotStore.fileName) }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    public func write(_ snapshot: WidgetSnapshot) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try WidgetSnapshotStore.encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    /// The stored summary, or nil when it is missing, unreadable, too large or from a newer
    /// version of the app than this reader understands.
    public func read() -> WidgetSnapshot? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? NSNumber, size.intValue <= WidgetSnapshotStore.maxBytes,
              let data = try? Data(contentsOf: fileURL) else { return nil }
        return WidgetSnapshotStore.decode(data)
    }

    public static func decode(_ data: Data) -> WidgetSnapshot? {
        guard data.count <= maxBytes, let s = try? decoder.decode(WidgetSnapshot.self, from: data),
              s.version <= WidgetSnapshot.currentVersion else { return nil }
        return s
    }

    public func remove() { try? FileManager.default.removeItem(at: fileURL) }
}

/// WidgetKit rations timeline reloads, so the app asks this gate before each one. It reloads
/// at once when the needs-you count or the connection changes, and otherwise at most once per
/// `minInterval`, and only when something a widget draws has changed.
public struct WidgetReloadGate: Sendable {
    public var minInterval: TimeInterval
    private var lastSignature: Int?
    private var lastUrgentKey: String?
    private var lastReload: Date?
    private var pending = false

    public init(minInterval: TimeInterval = 60) { self.minInterval = minInterval }

    public mutating func shouldReload(_ s: WidgetSnapshot, now: Date = Date()) -> Bool {
        let signature = s.contentSignature
        let urgentKey = "\(s.counts.needsYou)|\(s.connection.rawValue)"
        let changed = signature != lastSignature
        let urgent = urgentKey != lastUrgentKey
        lastSignature = signature
        lastUrgentKey = urgentKey
        if changed { pending = true }
        guard pending else { return false }
        let due = lastReload.map { now.timeIntervalSince($0) >= minInterval } ?? true
        guard urgent || due else { return false }
        pending = false
        lastReload = now
        return true
    }
}
