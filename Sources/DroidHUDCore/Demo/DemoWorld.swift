import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Small deterministic PRNG so demo runs and tests are reproducible.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A simulated Factory account whose droids start, finish, ask questions and request
/// permissions over time. Powers demo mode, screenshots and tests without an API key.
public final class DemoWorld: @unchecked Sendable {
    private let lock = NSLock()
    private var rng: SplitMix64
    private let clock: @Sendable () -> Date
    public private(set) var step = 0

    private var sessions: [String: Session] = [:]
    private var order: [String] = []
    private var frozen: Set<String> = []
    private var workstreams: [String: (preview: String, needs: Int)] = [:]
    private var elicitations: [String: [Elicitation]] = [:]
    private var messages: [String: [SessionMessage]] = [:]
    private var computers: [Computer] = []
    private var automations: [Automation] = []
    private var runs: [String: [AutomationRun]] = [:]
    private var nextId = 1
    /// Demo-only progress per session (0...1). The API has no progress field, so view modes get it from here in demo mode.
    private var progress: [String: Double] = [:]
    private let droidCount: Int?
    private let profile: DemoProfile

    /// - Parameter droids: when set, the world holds exactly this many standalone droids and spawns
    ///   no new ones, instead of the default fleet of droids and workstreams.
    /// - Parameter profile: `.real` and `.realWaiting` hold the `RealFleet` instead and keep it calm: about
    ///   as many droids start as finish, no new prompts appear, and none are added. `droids` wins over it.
    public init(seed: UInt64 = 42, droids: Int? = nil, profile: DemoProfile = .story,
                clock: @escaping @Sendable () -> Date = { Date() }) {
        self.rng = SplitMix64(seed: seed)
        self.clock = clock
        self.droidCount = droids
        self.profile = droids == nil ? profile : .story
        populate()
    }

    // MARK: Seed data

    static let repos = ["acme/web", "acme/api", "acme/infra", "acme/mobile", "dexhorthy/droid-hud"]
    static let models = ["claude-opus-4-5-20251101", "gpt-5.1-codex", "claude-sonnet-4-5-20250929", "gemini-3-pro"]
    static let standaloneTitles = [
        "Fix flaky checkout e2e test", "Migrate auth middleware to edge runtime", "Bump Next.js to 16 and fix types",
        "Investigate p99 latency spike on /search", "Add OpenTelemetry spans to worker", "Write onboarding docs for API v2",
        "Refactor billing webhooks into a queue", "Triage Sentry: NullPointer in SyncService", "Dark mode for settings page",
        "Port image pipeline to Rust", "Review PR #4821: rate limiter", "Reduce Docker image size",
    ]
    static let workstreamPlans: [(String, [String])] = [
        ("Payments v3 rollout", ["Payments lead engineer", "Ledger migration", "Stripe webhook hardening", "QA: payment flows"]),
        ("Droid HUD", ["Droid HUD lead engineer", "Menu bar polish", "Docs & screenshots"]),
        ("Q1 reliability push", ["SLO dashboards", "Chaos testing harness"]),
    ]
    static let questions = [
        ("Migration strategy", "Should I backfill the ledger table online or during the maintenance window?", ["Online backfill (Recommended)", "Maintenance window"]),
        ("Feature flag", "Ship the new checkout behind a flag or enable it for everyone?", ["Behind a flag (Recommended)", "Everyone"]),
        ("Naming", "Which name do you prefer for the new CLI command?", ["droidhud watch", "droidhud live"]),
    ]
    static let commands = ["pnpm prisma migrate deploy", "kubectl rollout restart deploy/api", "rm -rf node_modules && pnpm i",
                           "git push origin release/2026-12", "terraform apply -auto-approve"]

    func newId() -> String {
        defer { nextId += 1 }
        let hex = String(rng.next(), radix: 16)
        return String(format: "%08x", nextId) + "-" + String(hex.prefix(4)) + "-4" + String(hex.dropFirst(4).prefix(3)) + "-a" + String(hex.dropFirst(7).prefix(3)) + "-" + String((hex + "000000000000").dropFirst(2).prefix(12))
    }

    func pick<T>(_ xs: [T]) -> T { xs[Int(rng.next() % UInt64(xs.count))] }
    func chance(_ p: Double) -> Bool { Double(rng.next() % 10_000) / 10_000 < p }

    private func populate() {
        let now = clock().epochMillis
        computers = [
            Computer(id: "c-macbook", name: "dex-macbook-pro", providerType: "byom", status: "active", providerStatus: "running",
                     lastSeenAt: Double(now), disk: DiskUsage(availBytes: 312e9, totalBytes: 994e9, band: "ok")),
            Computer(id: "c-cloud-1", name: "factory-cloud-1", providerType: "factory", status: "active", providerStatus: "running",
                     lastSeenAt: Double(now), disk: DiskUsage(availBytes: 41e9, totalBytes: 100e9, band: "ok")),
            Computer(id: "c-gpu", name: "gpu-box", providerType: "byom", status: "active", providerStatus: "paused",
                     lastSeenAt: Double(now - 3_600_000), disk: DiskUsage(availBytes: 8e9, totalBytes: 500e9, band: "low")),
        ]
        if let fixed = droidCount {
            populateFixed(fixed, now: now)
        } else if profile.isReal {
            populateReal(now: now)
        } else {
            populateStory(now: now)
        }
        populateAutomations(now: now)
    }

    /// A flat fleet of `count` standalone droids, for checking layouts at a known size. The first
    /// waits on a permission prompt and the second on a question. Only the first few are active,
    /// so the loader's capped prompt probes still reach both waiting droids in a big fleet.
    private func populateFixed(_ count: Int, now: EpochMillis) {
        for i in 0..<max(0, count) {
            let base = Self.standaloneTitles[i % Self.standaloneTitles.count]
            let title = i < Self.standaloneTitles.count ? base : "\(base) #\(i / Self.standaloneTitles.count + 1)"
            let created = now - Int64(i) * 600_000
            let status: SessionStatus = i < 8 ? [.running, .running, .idle, .pending][i % 4] : .idle
            addSession(title: title, status: status, created: created, updated: status == .idle ? created + 300_000 : now - 20_000)
        }
        if order.count > 0 { requestPermission(order[0]) }
        if order.count > 1 { askQuestion(order[1]) }
    }

    private func populateStory(now: EpochMillis) {
        for (i, title) in Self.standaloneTitles.enumerated() {
            let created = now - Int64(i) * 2_700_000 - Int64(rng.next() % 900_000)
            let status: SessionStatus = i < 4 ? .running : (i == 4 ? .pending : .idle)
            addSession(title: title, status: status, created: created, updated: status == .idle ? created + 1_800_000 : now - 20_000)
        }
        for (wi, plan) in Self.workstreamPlans.enumerated() {
            let created = now - Int64(wi + 1) * 5_400_000
            let wsId = addSession(title: plan.0, status: wi == 2 ? .idle : .running, created: created, updated: now - 30_000,
                                  tags: [SessionTag(name: "mission-v2", metadata: ["kind": .string("orchestrator")])])
            sessions[wsId]?.tags = [SessionTag(name: "mission-v2", metadata: ["kind": .string("orchestrator"), "missionId": .string(wsId)])]
            workstreams[wsId] = (preview: "Kicked off \(plan.1.count) agents for \(plan.0.lowercased()).", needs: 0)
            for (ai, agent) in plan.1.enumerated() {
                addSession(title: agent, status: (wi == 2 || ai == plan.1.count - 1) ? .idle : .running,
                           created: created + Int64(ai + 1) * 60_000, updated: now - Int64(ai) * 45_000,
                           tags: [SessionTag(name: "mission-v2", metadata: ["kind": .string("agent"), "missionId": .string(wsId)])])
            }
        }
        // One droid that went quiet mid-run, so the stuck-droid watchdog has something to show.
        if let id = order.first(where: { sessions[$0]?.title == Self.standaloneTitles[3] }) {
            sessions[id]?.updatedAt = now - 26 * 60_000
            frozen.insert(id)
        }
        // Start with one permission prompt and one question so the HUD has something to show.
        if let id = order.first(where: { sessions[$0]?.title == "Ledger migration" }) { requestPermission(id) }
        if let id = order.first(where: { sessions[$0]?.title == "Migrate auth middleware to edge runtime" }) {
            askQuestion(id)
            // Left unanswered for a while, so the waiting chip and the reminder have something to show.
            sessions[id]?.attention?.since = now - 18 * 60_000
            sessions[id]?.updatedAt = now - 18 * 60_000
        }
    }

    private func populateReal(now: EpochMillis) {
        let agentTag = { (ws: String) in [SessionTag(name: "mission-v2", metadata: ["kind": .string("agent"), "missionId": .string(ws)])] }
        for (wi, ws) in RealFleet.workstreams.enumerated() {
            let created = now - Int64(wi + 1) * 3_600_000
            let wsId = addSession(title: ws.title, status: ws.working ? .running : .idle, created: created,
                                  updated: ws.working ? now - 30_000 : now - Int64(wi + 1) * 1_500_000,
                                  tags: [SessionTag(name: "mission-v2", metadata: ["kind": .string("orchestrator")])])
            sessions[wsId]?.tags = [SessionTag(name: "mission-v2", metadata: ["kind": .string("orchestrator"), "missionId": .string(wsId)])]
            workstreams[wsId] = (preview: "Kicked off \(ws.agents.count) agents.", needs: 0)
            for (ai, agent) in ws.agents.enumerated() {
                addSession(title: agent.title, status: agent.working ? .running : .idle, created: created + Int64(ai + 1) * 90_000,
                           updated: agent.working ? now - Int64(ai) * 20_000 : now - Int64(ai + 2) * 600_000, tags: agentTag(wsId))
            }
        }
        for (i, s) in RealFleet.standalone.enumerated() {
            let created = now - Int64(i + 2) * 5_400_000
            addSession(title: s.title, status: s.working ? .running : .idle, created: created, updated: s.working ? now - 20_000 : created + 1_800_000)
        }
        // A completion time is what makes a view show a droid as done rather than idle.
        for id in order where sessions[id]?.status == .idle {
            if let s = sessions[id], !RealFleet.doneTitles.contains(s.title ?? "") {
                sessions[id]?.completedAt = nil
                progress[id] = 0
            }
        }
        if profile == .realWaiting, let id = order.first(where: { sessions[$0]?.title == RealFleet.waitingTitle }) { askQuestion(id) }
        if profile == .realWaiting, let id = order.first(where: { sessions[$0]?.title == RealFleet.errorTitle }),
           let offline = computers.first(where: { $0.name == RealFleet.offlineMachine }) {
            // Views show a running droid on an offline computer as errored; frozen so it never finishes.
            sessions[id]?.computerId = offline.id
            frozen.insert(id)
        }
    }

    private func populateAutomations(now: EpochMillis) {
        automations = [
            Automation(id: "a-nightly", name: "Nightly dependency bumps", status: "active", triggerType: "schedule", schedule: "0 3 * * *",
                       runCount: 41, nextExpectedRunAt: now + 6 * 3_600_000, computerName: "factory-cloud-1"),
            Automation(id: "a-triage", name: "Sentry triage", status: "active", triggerType: "schedule", schedule: "*/30 * * * *",
                       runCount: 318, nextExpectedRunAt: now + 900_000, computerName: "factory-cloud-1"),
            Automation(id: "a-review", name: "PR review bot", status: "active", triggerType: "webhook", schedule: nil, runCount: 129),
            Automation(id: "a-digest", name: "Weekly eng digest", status: "paused", triggerType: "schedule", schedule: "0 9 * * 1", runCount: 12),
        ]
        for a in automations {
            runs[a.id] = (0..<5).map { k in
                let started = Double(now - Int64(k + 1) * 3_600_000)
                let ok = !(a.id == "a-triage" && k == 1)
                return AutomationRun(sessionId: newId(), runId: "\(a.id)-r\(k)", status: .idle, outcome: ok ? .success : .failure,
                                     startedAt: started, completedAt: started + 420_000, triggerSource: a.triggerType == "webhook" ? "webhook" : "scheduled",
                                     errorMessage: ok ? nil : "Sentry API returned 502")
            }
        }
    }

    @discardableResult
    private func addSession(title: String, status: SessionStatus, created: EpochMillis, updated: EpochMillis, tags: [SessionTag]? = nil) -> String {
        let id = newId()
        let repo = pick(Self.repos)
        let comp = pick(computers.prefix(2).map { $0 })
        var s = Session(sessionId: id, title: title, status: status, createdAt: created, updatedAt: updated,
                        messageCount: Int(rng.next() % 140) + 6, computerId: comp.id,
                        sessionSettings: SessionSettings(model: pick(Self.models), reasoningEffort: pick(["low", "medium", "high"]),
                                                         worktree: Worktree(branch: "droid/" + title.lowercased().split(separator: " ").prefix(3).joined(separator: "-"),
                                                                            repoRoot: "/Users/dex/src/" + repo.split(separator: "/").last!)),
                        tags: tags, factoryCredits: Double(rng.next() % 400_000) + 8_000)
        if status == .idle { s.completedAt = updated }
        s.usage = Self.seedUsage(rng: &rng)
        switch status {
        case .idle: progress[id] = 1
        case .running: progress[id] = Double(rng.next() % 80 + 5) / 100
        default: progress[id] = 0
        }
        if chance(0.4) {
            let n = Int(rng.next() % 9000) + 100
            s.artifacts = [SessionArtifact(id: "pr-\(n)", url: "https://github.com/\(repo)/pull/\(n)", title: "PR #\(n)", provider: "github", kind: "pull_request")]
        }
        sessions[id] = s
        order.append(id)
        messages[id] = [
            SessionMessage(id: newId(), role: "user", content: [ContentBlock(type: "text", text: "Please take care of: \(title)")], createdAt: created),
            SessionMessage(id: newId(), role: "assistant", content: [ContentBlock(type: "text", text: "On it. I'll start by reading the relevant code in \(repo).")],
                           createdAt: created + 30_000, modelId: s.sessionSettings?.model),
        ]
        return id
    }

    private func requestPermission(_ id: String) {
        let cmd = pick(Self.commands)
        let req = PermissionRequest(requestId: "perm-\(newId())", toolUses: [
            PermissionToolUse(toolUse: .init(id: "tool-\(step)", name: "Execute", input: ["command": .string(cmd)]), confirmationType: "exec",
                              details: ["type": .string("exec"), "command": .string(cmd), "fullCommand": .string(cmd),
                                        "impactLevel": .string(cmd.contains("rm") || cmd.contains("apply") ? "high" : "medium")]),
        ], options: [
            PermissionOption(label: "Allow once", value: "proceed_once"),
            PermissionOption(label: "Allow, auto-run low risk", value: "proceed_auto_run_low"),
            PermissionOption(label: "Deny", value: "cancel"),
        ], associatedSessionIds: nil)
        elicitations[id] = [.permission(req)]
        sessions[id]?.attention = Attention(kind: .permission, since: clock().epochMillis)
    }

    private func askQuestion(_ id: String) {
        let q = pick(Self.questions)
        elicitations[id] = [.askUser(AskUserRequest(requestId: "ask-\(newId())", toolCallId: nil,
                                                     questions: [AskUserQuestion(index: 0, topic: q.0, question: q.1, options: q.2)], blocking: true))]
        sessions[id]?.attention = Attention(kind: .askUser, since: clock().epochMillis)
    }

    // MARK: Simulation

    /// Starting token usage for a demo droid: a few hundred thousand input tokens, mostly cached.
    static func seedUsage(rng: inout SplitMix64) -> TokenUsage {
        let input = Double(rng.next() % 400_000) + 20_000
        return TokenUsage(inputTokens: input, outputTokens: (input / 9).rounded(),
                          cacheCreationTokens: (input / 6).rounded(), cacheReadTokens: (input * 2.5).rounded())
    }

    /// One tick of work for a running droid: every counter goes up.
    static func grow(_ u: TokenUsage, rng: inout SplitMix64) -> TokenUsage {
        var u = u
        let input = Double(rng.next() % 18_000) + 2_000
        u.inputTokens += input
        u.outputTokens += (input / 9).rounded() + Double(rng.next() % 400) + 1
        u.cacheCreationTokens += (input / 6).rounded()
        u.cacheReadTokens += (input * 2.5).rounded()
        return u
    }
    /// Demo progress (0...1) for every session: 1 once finished, rising each tick while running.
    public func progressBySession() -> [String: Double] {
        lock.lock(); defer { lock.unlock() }
        return progress
    }

    /// Moves the world forward one tick.
    public func advance() {
        lock.lock(); defer { lock.unlock() }
        advanceLocked()
    }

    private func advanceLocked() {
        step += 1
        let now = clock().epochMillis
        // The real profiles keep about 12 of 26 working (finish and restart rates balance there), and no
        // new droid starts waiting on you: `.real` stays at none, `.realWaiting` at its one.
        let calm = profile.isReal
        for id in order {
            guard var s = sessions[id], s.archivedAt == nil, !frozen.contains(id) else { continue }
            let isOrchestrator = s.missionKind == "orchestrator"
            if s.attention != nil { continue }
            switch s.status {
            case .running:
                s.updatedAt = now
                s.messageCount = (s.messageCount ?? 0) + Int(rng.next() % 3)
                s.factoryCredits = (s.factoryCredits ?? 0) + Double(rng.next() % 4_000)
                s.usage = Self.grow(s.usage ?? TokenUsage(), rng: &rng)
                // Never reaches 1 while running; finishing sets it to 1.
                progress[id] = min(0.97, (progress[id] ?? 0) + Double(rng.next() % 40 + 10) / 1000)
                if !isOrchestrator && chance(calm ? 0.02 : 0.08) {
                    // Real profiles finish a turn into idle, not done, so done counts stay at the fleet's two.
                    s.status = .idle; s.completedAt = calm ? nil : now
                    progress[id] = calm ? 0 : 1
                    if s.artifacts == nil, let root = s.sessionSettings?.worktree?.repoRoot,
                       let repo = Self.repos.first(where: { root.hasSuffix("/" + ($0.split(separator: "/").last.map(String.init) ?? "")) }) {
                        let n = Int(rng.next() % 9000) + 100
                        s.artifacts = [SessionArtifact(id: "pr-\(n)", url: "https://github.com/\(repo)/pull/\(n)", title: "PR #\(n)",
                                                       provider: "github", kind: "pull_request")]
                    }
                } else if !isOrchestrator && !calm && chance(0.03) {
                    sessions[id] = s
                    if chance(0.5) { requestPermission(id) } else { askQuestion(id) }
                    continue
                }
            case .pending:
                if chance(0.5) { s.status = .running; s.updatedAt = now }
            case .idle, .unknown:
                if chance(isOrchestrator ? (calm ? 0 : 0.01) : (calm ? 0.02 : 0.025)) {
                    s.status = .pending; s.updatedAt = now; s.completedAt = nil
                    progress[id] = 0
                }
            }
            sessions[id] = s
        }
        if droidCount == nil, !calm, step % 25 == 0 {
            addSession(title: pick(Self.standaloneTitles) + " (follow-up)", status: .running, created: now, updated: now)
        }
        if step % 15 == 0, let a = automations.filter(\.isActive).randomElement(using: &rng) {
            let ok = chance(0.85)
            runs[a.id, default: []].insert(AutomationRun(sessionId: newId(), runId: "\(a.id)-s\(step)", status: .idle,
                                                         outcome: ok ? .success : .failure, startedAt: Double(now - 300_000),
                                                         completedAt: Double(now), triggerSource: "scheduled",
                                                         errorMessage: ok ? nil : "Run exceeded its 30 minute budget"), at: 0)
            runs[a.id] = Array(runs[a.id]!.prefix(10))
        }
        for i in computers.indices where computers[i].providerStatus == "running" { computers[i].lastSeenAt = Double(now) }
    }

    // MARK: Request handling

    /// Mirrors the documented rules for answering an elicitation, so demo mode fails where the
    /// real API would.
    static func validate(answerBody body: Data?, for elicitation: Elicitation) -> String? {
        guard let body, let obj = try? JSONDecoder().decode([String: JSONValue].self, from: body) else { return "body must be JSON" }
        switch elicitation {
        case .permission(let p):
            guard let value = obj["selectedOption"]?.stringValue else { return "selectedOption is required" }
            guard p.options.contains(where: { $0.value == value }), PermissionOption(label: "", value: value).isAcceptedByAPI else {
                return "selectedOption must be one of the listed options"
            }
        case .askUser(let a):
            if obj["cancelled"] == .bool(true) { return nil }
            guard case .array(let answers)? = obj["answers"] else { return "answers or cancelled is required" }
            let indexes = answers.compactMap { item -> Int? in if case .number(let n)? = item["index"] { return Int(n) } else { return nil } }.sorted()
            guard indexes == a.questions.map(\.index).sorted() else { return "exactly one answer per question is required" }
        case .unknown:
            return "unsupported elicitation"
        }
        return nil
    }

    func handle(method: String, path: String, query: [String: String], body: Data?) -> (Int, Data) {
        lock.lock(); defer { lock.unlock() }
        let enc = JSONEncoder()
        func ok<T: Encodable>(_ v: T) -> (Int, Data) { (200, (try? enc.encode(v)) ?? Data("{}".utf8)) }
        func notFound() -> (Int, Data) { (404, Data(#"{"message":"Not found"}"#.utf8)) }
        let parts = path.split(separator: "/").map(String.init)
        // parts: ["api", "v0", ...]
        let tail = Array(parts.dropFirst(2))
        let now = clock().epochMillis

        // "api/health" has no version segment, so it never reaches `tail`.
        if method == "GET" && parts == ["api", "health"] {
            return ok(HealthStatus(status: "ok", timestamp: ISO8601DateFormatter().string(from: clock()), region: "demo", deploySha: "demo"))
        }
        switch (method, tail.first ?? "", tail.count) {
        case ("GET", "health", _): return ok(HealthStatus(status: "ok", timestamp: ISO8601DateFormatter().string(from: clock()), region: "demo", deploySha: "demo"))
        case ("GET", "whoami", _): return ok(Whoami(userId: "demo-user", orgId: "demo-org"))
        default: break
        }

        if tail.first == "sessions" {
            if tail.count == 1 && method == "GET" {
                advanceLocked()
                let limit = Int(query["limit"] ?? "50") ?? 50
                let offset = Int(query["cursor"] ?? "0") ?? 0
                let all = order.compactMap { sessions[$0] }.sorted { $0.updatedAt > $1.updatedAt }
                    .map { s -> Session in var c = s; c.attention = nil; return c }
                let page = Array(all.dropFirst(offset).prefix(limit))
                let more = offset + page.count < all.count
                return ok(SessionList(sessions: page, pagination: Pagination(hasMore: more, nextCursor: more ? String(offset + page.count) : nil)))
            }
            if tail.count == 2 && tail[1] == "search" && method == "POST" {
                let req = body.flatMap { try? JSONDecoder().decode(SearchRequest.self, from: $0) }
                let q = (req?.query ?? "").lowercased()
                let results: [SearchSessionResult] = order.compactMap { id in
                    guard let s = sessions[id] else { return nil }
                    let hits = (messages[id] ?? []).filter { $0.plainText.lowercased().contains(q) }
                        .map { SearchHit(messageId: $0.id, snippet: HUDFormat.truncate($0.plainText, 120)) }
                    let titleHit = (s.title ?? "").lowercased().contains(q)
                    guard !q.isEmpty, titleHit || !hits.isEmpty else { return nil }
                    return SearchSessionResult(sessionId: id, updatedAt: s.updatedAt,
                                               hits: hits.isEmpty ? [SearchHit(messageId: "", snippet: s.title ?? "")] : hits)
                }
                return ok(SearchResponse(sessions: Array(results.prefix(req?.limit ?? 20))))
            }
            if tail.count == 3 && tail[1] == "workstreams" && tail[2] == "home" {
                let list = workstreams.keys.compactMap { id -> WorkstreamSummary? in
                    guard let s = sessions[id] else { return nil }
                    let agentsNeeding = order.filter { sessions[$0]?.missionId == id && $0 != id && sessions[$0]?.attention != nil }.count
                    return WorkstreamSummary(sessionId: id, title: s.title, status: s.status, attention: s.attention,
                                             needsActionCount: agentsNeeding, preview: WorkstreamPreview(text: workstreams[id]!.preview, at: s.updatedAt),
                                             createdAt: s.createdAt, updatedAt: s.updatedAt)
                }.sorted { $0.updatedAt > $1.updatedAt }
                return ok(WorkstreamHomeList(workstreams: list, pagination: Pagination(hasMore: false, nextCursor: nil)))
            }
            guard tail.count >= 2, var s = sessions[tail[1]] else { return notFound() }
            let id = tail[1]
            if tail.count == 2 { var c = s; c.attention = nil; return ok(c) }
            switch (method, tail[2]) {
            case ("GET", "children"):
                let kids = order.filter { $0 != id && sessions[$0]?.missionId == id }.compactMap { kid -> Session? in
                    guard var k = sessions[kid] else { return nil }
                    var usage = k.usage ?? TokenUsage()
                    usage.factoryCredits = k.factoryCredits
                    k.usage = usage
                    let comp = computers.first { $0.id == k.computerId }
                    k.computer = comp.map { SessionComputerRef(id: $0.id, name: $0.name, status: $0.status, providerStatus: $0.providerStatus, isOnline: $0.isOnline(now: clock())) }
                    return k
                }
                return ok(ChildSessionList(sessions: kids))
            case ("GET", "elicitations"):
                return ok(ElicitationList(elicitations: elicitations[id] ?? []))
            case ("POST", "elicitations"):
                guard tail.count == 4, let pending = elicitations[id], let target = pending.first(where: { $0.requestId == tail[3] }) else { return notFound() }
                if let problem = Self.validate(answerBody: body, for: target) {
                    return (400, Data(#"{"message":"\#(problem)"}"#.utf8))
                }
                elicitations[id] = nil
                s.attention = nil; s.status = .running; s.updatedAt = now
                sessions[id] = s
                let selected = body.flatMap { try? JSONDecoder().decode([String: JSONValue].self, from: $0) }?["selectedOption"]?.stringValue
                return ok(ElicitationAnswerResponse(requestId: tail[3], selectedOption: selected))
            case ("GET", "messages"):
                let limit = Int(query["limit"] ?? "20") ?? 20
                let msgs = Array((messages[id] ?? []).suffix(limit).reversed())
                return ok(MessageList(messages: msgs, pagination: Pagination(hasMore: false, nextCursor: nil)))
            case ("POST", "messages"):
                let text = body.flatMap { try? JSONDecoder().decode(PostMessageRequest.self, from: $0) }?.text ?? ""
                let mid = newId()
                messages[id, default: []].append(SessionMessage(id: mid, role: "user", content: [ContentBlock(type: "text", text: text)], createdAt: now))
                messages[id, default: []].append(SessionMessage(id: newId(), role: "assistant",
                                                                content: [ContentBlock(type: "text", text: "Got it — picking that up now.")],
                                                                createdAt: now + 1, modelId: s.sessionSettings?.model))
                if case .askUser? = elicitations[id]?.first { elicitations[id] = nil; s.attention = nil }
                s.status = .running; s.completedAt = nil; s.updatedAt = now; s.messageCount = (s.messageCount ?? 0) + 2
                frozen.remove(id)
                sessions[id] = s
                return ok(PostMessageResponse(messageId: mid, status: .running))
            case ("POST", "interrupt"):
                s.status = .idle; s.completedAt = now; s.updatedAt = now
                frozen.remove(id)
                sessions[id] = s
                return ok(InterruptResponse(status: .idle))
            default: return notFound()
            }
        }
        if tail.first == "computers" {
            if tail.count == 1 { return ok(ComputerList(computers: computers)) }
            if tail.count == 3 && tail[2] == "metrics" {
                let samples = (0..<30).map { k -> ComputerMetricSample in
                    let wave = 35 + 30 * sin(Double(step + k) / 4)
                    return ComputerMetricSample(timestamp: ISO8601DateFormatter().string(from: clock().addingTimeInterval(Double(k - 30) * 60)),
                                                cpuUsedPct: max(2, wave + Double(rng.next() % 10)), cpuCount: 8, memUsed: 9e9 + Double(k) * 5e7,
                                                memTotal: 16e9, diskUsed: 680e9, diskTotal: 994e9)
                }
                return ok(samples)
            }
        }
        if tail.first == "automations" {
            if tail.count == 1 { return ok(AutomationList(automations: automations)) }
            if tail.count == 2 && tail[1] == "run-stats" {
                let days = (0..<7).map { d -> RunStatsDay in
                    let date = clock().addingTimeInterval(Double(d - 6) * 86_400)
                    let total = 40 + Int(rng.next() % 30)
                    let failed = Int(rng.next() % 4)
                    return RunStatsDay(date: String(ISO8601DateFormatter().string(from: date).prefix(10)), total: total, completed: total, failed: failed)
                }
                let total = days.map(\.total).reduce(0, +)
                return ok(AutomationRunStats(windowDays: 7, totalRuns: total, completedRuns: total, daily: days))
            }
            if tail.count == 3 && tail[2] == "runs" {
                return ok(AutomationRunList(runs: runs[tail[1]] ?? [], pagination: Pagination(hasMore: false, nextCursor: nil)))
            }
        }
        if path.hasSuffix("billing/limits") { return ok(DemoCoverage.billing(now: clock())) }
        if let reply = DemoCoverage.respond(method: method, tail: tail, query: query, now: clock(),
                                            computers: computers, automations: automations, runs: runs) { return reply }
        return notFound()
    }
}

/// Serves `DemoWorld` over the `HTTPTransport` interface, so demo mode exercises the
/// real client, decoding and snapshot code.
public struct DemoTransport: HTTPTransport {
    public let world: DemoWorld
    public init(world: DemoWorld = DemoWorld()) { self.world = world }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw APIError.transport("bad url") }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var query: [String: String] = [:]
        for item in comps?.queryItems ?? [] { query[item.name] = item.value }
        let (status, data) = world.handle(method: request.httpMethod ?? "GET", path: url.path, query: query, body: request.httpBody)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        return (data, response)
    }

    public static func client(world: DemoWorld = DemoWorld()) -> FactoryClient {
        FactoryClient(credentials: APICredentials(apiKey: "demo", baseURL: URL(string: "https://demo.invalid")!),
                      transport: DemoTransport(world: world))
    }
}
