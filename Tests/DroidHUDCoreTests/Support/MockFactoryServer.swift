import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

/// An in-process Factory API for tests. It routes requests by documented operation,
/// serves scrubbed live captures or a generated fleet, paginates like the real API,
/// injects faults (429, 5xx, timeouts) and can run its clock ahead of or behind ours.
///
/// Every request is checked against the OpenAPI index; `violations` collects anything
/// undocumented, so any test that drives the client through the server is also a
/// contract test.
final class MockFactoryServer: HTTPTransport, @unchecked Sendable {
    struct Reply {
        var status: Int
        var body: Data
        var headers: [String: String] = [:]

        static func json(_ object: Any, status: Int = 200) -> Reply {
            Reply(status: status, body: try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
        }
        static func encoded<T: Encodable>(_ value: T, status: Int = 200) -> Reply {
            Reply(status: status, body: try! JSONEncoder().encode(value))
        }
        static func error(_ status: Int, _ message: String, headers: [String: String] = [:]) -> Reply {
            var r = json(["detail": message, "status": status, "title": "Error"], status: status)
            r.headers = headers
            return r
        }
    }

    enum Fault: Sendable {
        case status(Int, retryAfter: String? = nil)
        case transport(String)
        case malformedBody
    }

    struct Call: Sendable {
        var operationId: String?
        var method: String
        var path: String
        var query: [String: String]
        var pathParams: [String: String]
    }

    typealias Handler = @Sendable (Call, URLRequest) -> Reply

    private let lock = NSLock()
    private var handlers: [String: Handler] = [:]
    private var faults: [(match: String?, fault: Fault)] = []
    private(set) var calls: [Call] = []
    private(set) var violations: [String] = []
    /// Server clock minus test clock, reflected in the `Date` header.
    var clockOffset: TimeInterval = 0
    /// Added to every reply's headers.
    var extraHeaders: [String: String] = [:]
    let index = OpenAPIIndex.shared

    init() {}

    /// Serves `Fixtures/live` for the operations captured there.
    static func live() -> MockFactoryServer {
        let s = MockFactoryServer()
        let routes: [String: String] = [
            "listSessions": "sessions", "listHomeWorkstreams": "workstreams_home", "listWorkstreams": "workstreams",
            "getSession": "session_detail", "listChildSessions": "children", "getMessages": "messages",
            "listSessionElicitations": "elicitations", "listAutomations": "automations", "getAutomation": "automation_detail",
            "listAutomationRuns": "automation_runs", "listAutomationRunAlerts": "automation_run_alerts",
            "getAutomationRunStats": "run_stats", "getAutomationOrgDefaultTarget": "automation_default_target",
            "listComputers": "computers", "listAvailableComputerProviders": "computer_providers",
            "listEnvironments": "environments", "listReadinessReports": "readiness_reports", "listWikiRuns": "wiki_runs",
            "getBillingTokenLimits": "billing_limits", "getWhoami": "whoami", "getHealth": "health",
        ]
        for (op, file) in routes {
            let data = try! fixtureData(file, in: "live")
            s.on(op) { _, _ in Reply(status: 200, body: data) }
        }
        let forbidden = try! fixtureData("error_403_analytics", in: "live")
        s.on("getAnalyticsTokens") { _, _ in Reply(status: 403, body: forbidden) }
        return s
    }

    /// Serves a generated fleet: paginated session list, workstream home, children,
    /// prompts for waiting droids, and empty fleet endpoints.
    static func fleet(_ fleet: FleetGenerator.Fleet) -> MockFactoryServer {
        let s = MockFactoryServer()
        s.serve(fleet)
        return s
    }

    func serve(_ fleet: FleetGenerator.Fleet) {
        let sessions = fleet.sessions
        on("listSessions") { call, _ in
            let limit = min(Int(call.query["limit"] ?? "") ?? 50, 100)
            var filtered = sessions
            if let after = call.query["updatedAfter"].flatMap(Int64.init) { filtered = filtered.filter { $0.updatedAt > after } }
            if call.query["excludeSubagents"] == "true" {
                filtered = filtered.filter { $0.parentSessionId == nil || $0.missionKind != nil }
            }
            let start = Int(call.query["cursor"] ?? "") ?? 0
            let page = Array(filtered.dropFirst(start).prefix(limit))
            let next = start + page.count
            let more = next < filtered.count
            return .encoded(SessionList(sessions: page, pagination: Pagination(hasMore: more, nextCursor: more ? String(next) : nil)))
        }
        on("listHomeWorkstreams") { _, _ in
            .encoded(WorkstreamHomeList(workstreams: fleet.workstreams, pagination: Pagination(hasMore: false, nextCursor: nil)))
        }
        on("listChildSessions") { call, _ in
            .encoded(ChildSessionList(sessions: fleet.children[call.pathParams["sessionId"] ?? ""] ?? []))
        }
        on("listSessionElicitations") { call, _ in
            let id = call.pathParams["sessionId"] ?? ""
            return .json(["elicitations": fleet.waiting.contains(id) ? [FleetGenerator.permissionPrompt(id)] : []])
        }
        on("listComputers") { _, _ in .json(["computers": []]) }
        on("listAutomations") { _, _ in .json(["automations": []]) }
        on("getAutomationRunStats") { _, _ in .json(["windowDays": 7, "totalRuns": 0, "completedRuns": 0, "daily": []]) }
        on("getWhoami") { _, _ in .json(["userId": "sa_fixture", "orgId": "org-fixture"]) }
        on("getHealth") { _, _ in
            .json(["status": "ok", "debugVersion": 2, "timestamp": "2026-12-17T05:10:32.427Z", "deploySha": NSNull(),
                   "region": "global", "clientIp": NSNull()])
        }
    }

    func on(_ operationId: String, _ handler: @escaping Handler) {
        lock.lock(); defer { lock.unlock() }
        handlers[operationId] = handler
    }

    /// Queues faults returned, in order, before normal replies resume. `operationId` limits
    /// a fault to one operation.
    func inject(_ faults: [Fault], for operationId: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        self.faults.append(contentsOf: faults.map { (operationId, $0) })
    }

    func calls(to operationId: String) -> [Call] {
        lock.lock(); defer { lock.unlock() }
        return calls.filter { $0.operationId == operationId }
    }

    var callCount: Int { lock.lock(); defer { lock.unlock() }; return calls.count }

    func resetLog() {
        lock.lock(); defer { lock.unlock() }
        calls.removeAll()
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        let method = request.httpMethod ?? "GET"
        let matched = index.match(method: method, percentEncodedPath: comps.percentEncodedPath)
        let query = Dictionary((comps.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, b in b })
        let call = Call(operationId: matched?.0.operationId, method: method, path: comps.percentEncodedPath, query: query,
                        pathParams: matched?.1 ?? [:])

        let (fault, handler, offset, extra) = lock.withLock { () -> (Fault?, Handler?, TimeInterval, [String: String]) in
            calls.append(call)
            violations.append(contentsOf: index.violations(of: request))
            var fault: Fault?
            if let i = faults.firstIndex(where: { $0.match == nil || $0.match == call.operationId }) {
                fault = faults.remove(at: i).fault
            }
            return (fault, call.operationId.flatMap { handlers[$0] }, clockOffset, extraHeaders)
        }

        var reply: Reply
        switch fault {
        case .transport(let m)?: throw APIError.transport(m)
        case .status(let code, let retryAfter)?:
            reply = .error(code, "injected \(code)", headers: retryAfter.map { ["Retry-After": $0] } ?? [:])
        case .malformedBody?: reply = Reply(status: 200, body: Data("<html>gateway</html>".utf8))
        case nil:
            if request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") != true {
                reply = .error(401, "Missing bearer token")
            } else if let handler {
                reply = handler(call, request)
            } else {
                reply = .error(404, "Not found: \(call.operationId ?? call.path)")
            }
        }
        var headers = ["Content-Type": "application/json", "Date": ServerClock.httpDate(Date().addingTimeInterval(offset))]
        headers.merge(extra) { _, b in b }
        headers.merge(reply.headers) { _, b in b }
        return (reply.body, HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: headers)!)
    }

    func client(org: String? = nil) -> FactoryClient {
        FactoryClient(credentials: APICredentials(apiKey: "test-key-mock", baseURL: URL(string: "https://api.mock.test")!, orgId: org),
                      transport: self)
    }
}

/// Builds large, realistic fleets: standalone droids, workstreams with agents, a share of
/// running and waiting droids, credits, repos and pull requests.
enum FleetGenerator {
    struct Fleet: Sendable {
        var sessions: [Session]
        var workstreams: [WorkstreamSummary]
        var children: [String: [Session]]
        var waiting: Set<String>
    }

    static func make(standalone: Int, workstreams: Int, agentsPerWorkstream: Int, waitingEvery: Int = 17,
                     now: Date = Date(timeIntervalSince1970: 1_797_480_000)) -> Fleet {
        var rng = SplitMix64(seed: 42)
        let nowMs = now.epochMillis
        var sessions: [Session] = []
        var wsRows: [WorkstreamSummary] = []
        var children: [String: [Session]] = [:]
        var waiting = Set<String>()
        let repos = ["web", "api", "infra", "mobile", "docs", "ml", "billing", "search"]
        let models = ["claude-opus-5-5", "gpt-5.2", "gemini-3-pro", "claude-sonnet-5"]
        var n = 0
        func id(_ i: Int) -> String { String(format: "%08x-0000-4000-8000-%012x", i, i) }
        func make(_ kind: String?, mission: String?, parent: String?) -> Session {
            n += 1
            let sid = id(n)
            let statusRoll = Int(rng.next() % 10)
            let status: SessionStatus = statusRoll < 3 ? .running : (statusRoll == 3 ? .pending : .idle)
            let age = EpochMillis(rng.next() % (6 * 24 * 3600 * 1000))
            let created = nowMs - age - 60_000
            let updated = min(nowMs, created + EpochMillis(rng.next() % UInt64(max(1, age))))
            let repo = repos[Int(rng.next() % UInt64(repos.count))]
            var s = Session(sessionId: sid, title: "Droid \(n) on \(repo)", status: status, createdAt: created, updatedAt: updated,
                            messageCount: Int(rng.next() % 400), parentSessionId: parent,
                            sessionSettings: SessionSettings(model: models[Int(rng.next() % UInt64(models.count))], reasoningEffort: "high",
                                                             worktree: Worktree(branch: "droid/\(n)", repoRoot: "/src/\(repo)")),
                            factoryCredits: Double(rng.next() % 2_000_000))
            if let kind, let mission {
                s.tags = [SessionTag(name: "mission-v2", metadata: ["kind": .string(kind), "missionId": .string(mission)])]
            }
            if n % 5 == 0 {
                s.artifacts = [SessionArtifact(id: "a\(n)", url: "https://github.com/acme/\(repo)/pull/\(n)", kind: "pull_request")]
            }
            if waitingEvery > 0 && n % waitingEvery == 0 && status != .idle {
                waiting.insert(sid)
                if kind != nil { s.attention = Attention(kind: .permission, since: updated) }
            }
            return s
        }
        for _ in 0..<workstreams {
            let orch = make("orchestrator", mission: nil, parent: nil)
            var o = orch
            o.tags = [SessionTag(name: "mission-v2", metadata: ["kind": .string("orchestrator"), "missionId": .string(orch.sessionId)])]
            sessions.append(o)
            var kids: [Session] = []
            for _ in 0..<agentsPerWorkstream {
                let k = make("agent", mission: orch.sessionId, parent: orch.sessionId)
                kids.append(k)
                var listed = k
                listed.attention = nil  // only the children endpoint reports attention
                sessions.append(listed)
            }
            children[orch.sessionId] = kids
            let needing = kids.filter { $0.attention != nil }.count
            wsRows.append(WorkstreamSummary(sessionId: orch.sessionId, title: "Workstream \(wsRows.count + 1)", status: o.status,
                                            needsActionCount: needing, createdAt: o.createdAt, updatedAt: max(o.updatedAt, kids.map(\.updatedAt).max() ?? 0)))
        }
        for _ in 0..<standalone { sessions.append(make(nil, mission: nil, parent: nil)) }
        sessions.sort { $0.updatedAt > $1.updatedAt }
        return Fleet(sessions: sessions, workstreams: wsRows, children: children, waiting: waiting)
    }

    static func permissionPrompt(_ sessionId: String) -> [String: Any] {
        ["type": "permission", "requestId": "req-\(sessionId.prefix(8))",
         "toolUses": [["toolUse": ["id": "t1", "name": "Execute", "input": ["command": "git push"], "type": "tool_use"],
                       "confirmationType": "exec", "details": ["type": "exec", "fullCommand": "git push", "command": "git push",
                                                               "impactLevel": "medium"]]],
         "options": [["label": "Allow once", "value": "proceed_once"], ["label": "Deny", "value": "cancel"]]]
    }
}
