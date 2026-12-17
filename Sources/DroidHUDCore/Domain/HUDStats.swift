import Foundation

/// Headline numbers for the dashboard and CLI.
public struct HUDStats: Hashable, Sendable {
    public var total: Int
    public var running: Int
    public var queued: Int
    public var needsInput: Int
    public var idle: Int
    public var workstreams: Int
    public var activeWorkstreams: Int
    public var finishedLastHour: Int
    public var activeToday: Int
    public var totalCredits: Double
    public var creditsToday: Double
    public var totalMessages: Int
    public var topModels: [(name: String, count: Int)]
    public var topRepos: [(name: String, count: Int)]
    public var computersOnline: Int
    public var computersTotal: Int
    public var automationsActive: Int
    public var automationSuccessRate: Double?
    public var longestRunning: DroidSession?
    public var openPullRequests: Int
    /// The five sessions that have used the most credits.
    public var topSpenders: [DroidSession]
    public var creditsByRepo: [(name: String, credits: Double)]

    public static func == (a: HUDStats, b: HUDStats) -> Bool {
        a.total == b.total && a.running == b.running && a.needsInput == b.needsInput && a.totalCredits == b.totalCredits
            && a.topModels.map(\.name) == b.topModels.map(\.name)
    }
    public func hash(into h: inout Hasher) { h.combine(total); h.combine(running); h.combine(needsInput) }

    public init(snapshot: HUDSnapshot, now: Date = Date(), calendar: Calendar = .current) {
        let s = snapshot.sessions
        total = s.count
        running = snapshot.count(.running)
        queued = snapshot.count(.queued)
        needsInput = snapshot.count(.needsInput)
        idle = snapshot.count(.idle)
        workstreams = snapshot.workstreams.count
        let progress = snapshot.workstreamProgress()
        activeWorkstreams = snapshot.workstreams.filter { $0.isActive(progress[$0.id] ?? WorkstreamProgress()) }.count
        finishedLastHour = s.filter { $0.state == .idle && ($0.completedAt ?? $0.updatedAt) > now.addingTimeInterval(-3600) }.count
        let startOfDay = calendar.startOfDay(for: now)
        let today = s.filter { $0.updatedAt >= startOfDay }
        activeToday = today.count
        totalCredits = s.compactMap(\.credits).reduce(0, +)
        creditsToday = today.filter { $0.createdAt >= startOfDay }.compactMap(\.credits).reduce(0, +)
        totalMessages = s.map(\.messageCount).reduce(0, +)
        topModels = HUDStats.top(s.compactMap { HUDFormat.model($0.model) })
        topRepos = HUDStats.top(s.compactMap(\.repo))
        computersTotal = snapshot.computers.count
        computersOnline = snapshot.computers.filter { $0.isOnline(now: now) }.count
        automationsActive = snapshot.automations.filter { $0.automation.isActive }.count
        if let stats = snapshot.runStats, stats.totalRuns > 0 {
            let failed = stats.daily.compactMap(\.failed).reduce(0, +)
            automationSuccessRate = Double(max(0, stats.completedRuns - failed)) / Double(stats.totalRuns)
        } else {
            let rates = snapshot.automations.compactMap(\.successRate)
            automationSuccessRate = rates.isEmpty ? nil : rates.reduce(0, +) / Double(rates.count)
        }
        longestRunning = s.filter { $0.state == .running }.max { $0.elapsed(now: now) < $1.elapsed(now: now) }
        openPullRequests = Set(s.flatMap(\.pullRequests)).count
        topSpenders = Array(s.filter { ($0.credits ?? 0) > 0 }.sorted { ($0.credits ?? 0) > ($1.credits ?? 0) }.prefix(5))
        var byRepo: [String: Double] = [:]
        for session in s { if let repo = session.repo, let c = session.credits { byRepo[repo, default: 0] += c } }
        creditsByRepo = byRepo.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(5).map { ($0.key, $0.value) }
    }

    static func top(_ names: [String], limit: Int = 5) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for n in names { counts[n, default: 0] += 1 }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit).map { ($0.key, $0.value) }
    }

    /// One-line summary such as "3 running · 1 needs you · 12 idle".
    public var summaryLine: String {
        var parts: [String] = []
        if needsInput > 0 { parts.append("\(needsInput) need\(needsInput == 1 ? "s" : "") you") }
        if running > 0 { parts.append("\(running) running") }
        if queued > 0 { parts.append("\(queued) queued") }
        parts.append("\(idle) idle")
        return parts.joined(separator: " · ")
    }
}
