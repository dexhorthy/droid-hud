import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

/// Scrubbed captures of the live API (`Fixtures/live`, refreshed by
/// `Tests/tools/capture_live_fixtures.py`) served through the in-process mock server.
final class LiveFixtureTests: XCTestCase {
    func testEveryCaptureDecodes() throws {
        func d<T: Decodable>(_ t: T.Type, _ name: String) throws -> T { try JSONDecoder().decode(T.self, from: fixtureData(name, in: "live")) }
        let sessions = try d(SessionList.self, "sessions")
        XCTAssertFalse(sessions.sessions.isEmpty)
        XCTAssertTrue(sessions.sessions.allSatisfy { $0.status != .unknown })
        _ = try d(SessionList.self, "sessions_page1")
        _ = try d(SessionList.self, "sessions_page2")
        _ = try d(SessionList.self, "workstreams")
        _ = try d(WorkstreamHomeList.self, "workstreams_home")
        _ = try d(Session.self, "session_detail")
        let kids = try d(ChildSessionList.self, "children")
        XCTAssertTrue(kids.sessions.allSatisfy { $0.missionKind == "agent" })
        _ = try d(MessageList.self, "messages")
        _ = try d(ElicitationList.self, "elicitations")
        let autos = try d(AutomationList.self, "automations")
        XCTAssertFalse(autos.automations.isEmpty)
        let auto = try d(Automation.self, "automation_detail")
        XCTAssertNotNil(auto.prompt)
        _ = try d(AutomationRunList.self, "automation_runs")
        _ = try d(AutomationRunAlerts.self, "automation_run_alerts")
        _ = try d(AutomationRunStats.self, "run_stats")
        _ = try d(AutomationDefaultTarget.self, "automation_default_target")
        _ = try d(ComputerList.self, "computers")
        _ = try d(ComputerProviderList.self, "computer_providers")
        let envs = try d(EnvironmentList.self, "environments")
        XCTAssertFalse(envs.environments.isEmpty)
        _ = try d(ReadinessReportList.self, "readiness_reports")
        _ = try d(WikiRunList.self, "wiki_runs")
        _ = try d(BillingLimits.self, "billing_limits")
        XCTAssertTrue(try d(Whoami.self, "whoami").isServiceAccount)
        XCTAssertTrue(try d(HealthStatus.self, "health").isOK)
    }

    func testCapturesAreScrubbed() throws {
        let realId = try NSRegularExpression(pattern: #"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"#)
        for name in fixtureNames(in: "live") {
            let text = String(decoding: try fixtureData(name, in: "live"), as: UTF8.self)
            let range = NSRange(text.startIndex..., in: text)
            for m in realId.matches(in: text, range: range) {
                let id = String(text[Range(m.range, in: text)!])
                XCTAssertTrue(id.hasPrefix("00000000-0000-4000-8000-"), "\(name) has an unscrubbed id")
            }
            XCTAssertNil(text.range(of: #"sa_(?!fixture)[A-Za-z0-9]{6,}"#, options: .regularExpression), "\(name) has a service account id")
            XCTAssertNil(text.range(of: "/home/"), "\(name) has a local path")
            XCTAssertNil(text.range(of: #""clientIp": "\d"#, options: .regularExpression), "\(name) has an IP")
        }
    }

    func testLiveErrorsMapToHonestMessages() async {
        let server = MockFactoryServer.live()
        let c = server.client()
        do { _ = try await c.tokenAnalytics(from: Date(), to: Date()); XCTFail() } catch {
            XCTAssertEqual(error as? APIError, .forbidden("This API key has no recorded creator, so it cannot access this resource."))
        }
        let notFound = try! fixtureData("error_404_session", in: "live")
        server.on("getSession") { _, _ in .init(status: 404, body: notFound) }
        do { _ = try await c.session("00000000-0000-4000-8000-000000000000"); XCTFail() } catch {
            guard case .notFound? = error as? APIError else { return XCTFail("\(error)") }
        }
    }

    func testFullRefreshAgainstLiveCaptures() async throws {
        let server = MockFactoryServer.live()
        let snap = try await SnapshotLoader(client: server.client()).load(includeFleet: true, previous: nil,
                                                                         now: Date(timeIntervalSince1970: 1_797_484_700))
        XCTAssertFalse(snap.sessions.isEmpty)
        XCTAssertFalse(snap.workstreams.isEmpty)
        let ws = try XCTUnwrap(snap.workstreams.first)
        XCTAssertFalse(snap.agents(of: ws).isEmpty, "agents from the children endpoint join their workstream")
        XCTAssertFalse(snap.automations.isEmpty)
        XCTAssertNotNil(snap.identity)
        XCTAssertEqual(server.violations, [], server.violations.joined(separator: "\n"))
    }
}

final class PaginationEdgeTests: XCTestCase {
    func testFollowsEveryPageOfALargeFleet() async throws {
        let fleet = FleetGenerator.make(standalone: 1200, workstreams: 10, agentsPerWorkstream: 5)
        let server = MockFactoryServer.fleet(fleet)
        let all = try await server.client().allSessions(maxSessions: 5000, pageSize: 50, excludeSubagents: false)
        XCTAssertEqual(all.count, fleet.sessions.count)
        XCTAssertEqual(Set(all.map(\.sessionId)).count, all.count)
        XCTAssertEqual(server.calls(to: "listSessions").count, Int((Double(fleet.sessions.count) / 50).rounded(.up)))
        XCTAssertEqual(server.violations, [])
    }

    func testStopsAtTheCapWithoutOverFetching() async throws {
        let server = MockFactoryServer.fleet(FleetGenerator.make(standalone: 500, workstreams: 0, agentsPerWorkstream: 0))
        let all = try await server.client().allSessions(maxSessions: 120, pageSize: 50)
        XCTAssertEqual(all.count, 120)
        XCTAssertEqual(server.calls(to: "listSessions").map { $0.query["limit"] }, ["50", "50", "20"])
    }

    func testWorkstreamPagerStopsOnARepeatedCursor() async throws {
        let server = MockFactoryServer()
        let counter = Counter()
        server.on("listHomeWorkstreams") { _, _ in
            let n = counter.next()
            return .json(["workstreams": [["sessionId": "ws-\(n)", "title": "W\(n)", "status": "running",
                                           "needsActionCount": 0, "createdAt": 1, "updatedAt": 2]],
                          "pagination": ["hasMore": true, "nextCursor": "same"]])
        }
        let all = try await server.client().homeWorkstreams(maxPages: 10)
        XCTAssertEqual(all.map(\.sessionId), ["ws-1", "ws-2"])
        XCTAssertEqual(server.calls(to: "listHomeWorkstreams").map { $0.query["cursor"] }, [nil, "same"])
    }

    func testEmptyPagesThatClaimMoreDoNotLoopForever() async throws {
        let server = MockFactoryServer()
        let counter = Counter()
        server.on("listSessions") { _, _ in
            let n = counter.next()
            return .json(["sessions": [], "pagination": ["hasMore": true, "nextCursor": "c\(n)"]])
        }
        let all = try await server.client().allSessions(maxSessions: 100)
        XCTAssertEqual(all.count, 0)
        XCTAssertEqual(server.calls(to: "listSessions").count, 1)
    }

    func testHasMoreWithoutACursorEnds() async throws {
        let server = MockFactoryServer()
        server.on("listSessions") { _, _ in
            .json(["sessions": [["sessionId": "a", "status": "idle", "createdAt": 1, "updatedAt": 2]],
                   "pagination": ["hasMore": true, "nextCursor": NSNull()]])
        }
        let all = try await server.client().allSessions(maxSessions: 100)
        XCTAssertEqual(all.map(\.sessionId), ["a"])
    }

    func testSessionsThatShiftBetweenPagesAreNotDuplicated() async throws {
        // New activity moves a session from page 2 to page 1 mid-pagination, so it is listed twice.
        let server = MockFactoryServer()
        server.on("listSessions") { call, _ in
            let s = { (id: String, u: Int) in ["sessionId": id, "status": "running", "createdAt": 1, "updatedAt": u] as [String: Any] }
            if call.query["cursor"] == nil {
                return .json(["sessions": [s("a", 10), s("b", 9)], "pagination": ["hasMore": true, "nextCursor": "p2"]])
            }
            return .json(["sessions": [s("b", 11), s("c", 8)], "pagination": ["hasMore": false, "nextCursor": NSNull()]])
        }
        let snap = try await SnapshotLoader(client: server.client()).load(includeFleet: false, previous: nil)
        XCTAssertEqual(snap.sessions.map(\.id).sorted(), ["a", "b", "c"])
        XCTAssertEqual(snap.session("b")?.updatedAt, Date(epochMillis: 11), "the newer copy wins")
    }

    func testReadinessReportsPaginateWithCursorGuard() async throws {
        let server = MockFactoryServer()
        server.on("listReadinessReports") { call, _ in
            let r = ["reportId": "r-\(call.query["cursor"] ?? "0")", "createdAt": 1_797_000_000_000, "sourceSessionId": "s",
                     "report": ["level": 3]] as [String: Any]
            return .json(["reports": [r], "pagination": ["hasMore": true, "nextCursor": call.query["cursor"] == nil ? "1" : "1"]])
        }
        let all = try await server.client().allReadinessReports(max: 10)
        XCTAssertEqual(all.map(\.reportId), ["r-0", "r-1"])
        XCTAssertEqual(all.first?.level, "3")
    }
}

final class BackoffEdgeTests: XCTestCase {
    func response(_ headers: [String: String]) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://x.test")!, statusCode: 429, httpVersion: nil, headerFields: headers)!
    }

    func testRetryAfterInBothRFCForms() {
        let now = Date(timeIntervalSince1970: 1_797_480_000)
        XCTAssertEqual(FactoryClient.retryAfter(response(["Retry-After": "12"]), now: now), 12)
        XCTAssertEqual(FactoryClient.retryAfter(response(["Retry-After": " 7 "]), now: now), 7)
        XCTAssertEqual(FactoryClient.retryAfter(response(["Retry-After": "-5"]), now: now), 0)
        XCTAssertNil(FactoryClient.retryAfter(response(["Retry-After": "soon"]), now: now))
        XCTAssertNil(FactoryClient.retryAfter(response([:]), now: now))
        let date = ServerClock.httpDate(now.addingTimeInterval(90))
        XCTAssertEqual(FactoryClient.retryAfter(response(["Retry-After": date]), now: now) ?? -1, 90, accuracy: 1)
        // The server's clock runs an hour ahead; the wait is measured on its clock, not ours.
        let serverNow = now.addingTimeInterval(3600)
        let skewed = response(["Retry-After": ServerClock.httpDate(serverNow.addingTimeInterval(30)),
                               "Date": ServerClock.httpDate(serverNow)])
        XCTAssertEqual(FactoryClient.retryAfter(skewed, now: now) ?? -1, 30, accuracy: 1)
        XCTAssertEqual(FactoryClient.retryAfter(response(["Retry-After": ServerClock.httpDate(now.addingTimeInterval(-60))]), now: now), 0)
    }

    func testSchedulerBackoffIsBoundedAndHonoursRetryAfter() {
        let s = PollScheduler()
        var last = 0.0
        for failures in 1...12 {
            let lo = s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: failures, jitter: 0)
            let hi = s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: failures, jitter: 1)
            XCTAssertLessThanOrEqual(lo, hi)
            XCTAssertGreaterThanOrEqual(hi, last, "backoff never shrinks as failures grow")
            XCTAssertLessThanOrEqual(hi, s.maxBackoff * 1.2 + 1e-6)
            last = hi
        }
        XCTAssertLessThanOrEqual(s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 10_000, jitter: 1), s.maxBackoff * 1.2 + 1e-6)
        XCTAssertEqual(s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 1, retryAfter: 0), 1)
        XCTAssertEqual(s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 1, retryAfter: 42), 42)
        XCTAssertEqual(s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 1, retryAfter: 86_400), s.maxBackoff)
    }

    func testEngineDegradesGoesOfflineAndRecovers() async throws {
        let server = MockFactoryServer.fleet(FleetGenerator.make(standalone: 20, workstreams: 2, agentsPerWorkstream: 3))
        let engine = HUDEngine(loader: SnapshotLoader(client: server.client()))
        let t0 = Date()
        let first = await engine.tick(now: t0)
        XCTAssertEqual(first.connection, .live)

        server.inject([.status(503), .status(502)], for: "listSessions")
        let u1 = await engine.tick(now: t0.addingTimeInterval(5))
        guard case .degraded = u1.connection else { return XCTFail("\(u1.connection)") }
        XCTAssertEqual(u1.events.map(\.kind), [.connectionLost])
        XCTAssertFalse(u1.snapshot.sessions.isEmpty, "the last good snapshot stays on screen")
        let u2 = await engine.tick(now: t0.addingTimeInterval(15))
        guard case .offline(_, let retryAt) = u2.connection else { return XCTFail("\(u2.connection)") }
        XCTAssertGreaterThan(retryAt, t0.addingTimeInterval(15))
        XCTAssertEqual(u2.events, [], "connection lost is reported once")

        let u3 = await engine.tick(now: t0.addingTimeInterval(40))
        XCTAssertEqual(u3.connection, .live)
        XCTAssertEqual(u3.events.first?.kind, .connectionRestored)
    }

    func testRateLimitSetsTheRetryTime() async throws {
        let server = MockFactoryServer.fleet(FleetGenerator.make(standalone: 5, workstreams: 0, agentsPerWorkstream: 0))
        let engine = HUDEngine(loader: SnapshotLoader(client: server.client()))
        let t0 = Date()
        _ = await engine.tick(now: t0)
        server.inject([.status(429, retryAfter: "45"), .status(429, retryAfter: "45")], for: "listSessions")
        let u1 = await engine.tick(now: t0)
        XCTAssertEqual(u1.lastError, .rateLimited(retryAfter: 45))
        let u2 = await engine.tick(now: t0)
        guard case .offline(_, let retryAt) = u2.connection else { return XCTFail("\(u2.connection)") }
        XCTAssertEqual(retryAt.timeIntervalSince(t0), 45, accuracy: 0.5)
    }

    func testAuthFailureIsNotRetriedAsAnOutage() async throws {
        let server = MockFactoryServer.fleet(FleetGenerator.make(standalone: 5, workstreams: 0, agentsPerWorkstream: 0))
        let engine = HUDEngine(loader: SnapshotLoader(client: server.client()))
        _ = await engine.tick()
        server.inject([.status(401)], for: "listSessions")
        let u = await engine.tick()
        guard case .unauthorized = u.connection else { return XCTFail("\(u.connection)") }
        XCTAssertEqual(u.events, [], "a revoked key is not a lost connection")
    }

    func testGatewayHTMLAndTransportErrorsAreReported() async throws {
        let server = MockFactoryServer.fleet(FleetGenerator.make(standalone: 5, workstreams: 0, agentsPerWorkstream: 0))
        let c = server.client()
        server.inject([.malformedBody], for: "listSessions")
        do { _ = try await c.listSessions(); XCTFail() } catch {
            guard case .decoding? = error as? APIError else { return XCTFail("\(error)") }
        }
        server.inject([.transport("The network connection was lost.")], for: "getWhoami")
        do { _ = try await c.whoami(); XCTFail() } catch {
            XCTAssertEqual(error as? APIError, .transport("The network connection was lost."))
            XCTAssertTrue((error as! APIError).isRetryable)
        }
    }

    func testOneFailedPromptFetchDoesNotHideAWaitingDroid() async throws {
        let fleet = FleetGenerator.make(standalone: 0, workstreams: 3, agentsPerWorkstream: 6, waitingEvery: 4)
        let server = MockFactoryServer.fleet(fleet)
        let loader = SnapshotLoader(client: server.client())
        let first = try await loader.load(includeFleet: false, previous: nil)
        let waiting = first.sessions.filter { !$0.elicitations.isEmpty }
        XCTAssertFalse(waiting.isEmpty)
        server.inject(Array(repeating: .status(429, retryAfter: "5"), count: 50), for: "listSessionElicitations")
        let second = try await loader.load(includeFleet: false, previous: first)
        for s in waiting {
            XCTAssertEqual(second.session(s.id)?.elicitations, s.elicitations, "\(s.title) kept its prompt through a 429")
            XCTAssertTrue(second.session(s.id)?.needsInput ?? false)
        }
        XCTAssertEqual(EventDiffer.diff(from: first, to: second).filter { $0.kind == .inputResolved }, [])
    }
}

final class ClockSkewTests: XCTestCase {
    /// A droid that was active one minute ago by the server's clock.
    func fleet(serverNow: Date) -> MockFactoryServer {
        let server = MockFactoryServer()
        let ms = serverNow.epochMillis
        server.on("listSessions") { _, _ in
            .json(["sessions": [["sessionId": "run-1", "title": "Busy droid", "status": "running",
                                 "createdAt": ms - 600_000, "updatedAt": ms - 60_000]],
                   "pagination": ["hasMore": false, "nextCursor": NSNull()]])
        }
        server.on("listHomeWorkstreams") { _, _ in .json(["workstreams": [], "pagination": ["hasMore": false, "nextCursor": NSNull()]]) }
        server.on("listSessionElicitations") { _, _ in .json(["elicitations": []]) }
        return server
    }

    func testLocalClockAheadDoesNotMakeEveryDroidLookStuck() async throws {
        let now = Date()
        let server = fleet(serverNow: now.addingTimeInterval(-30 * 60))
        server.clockOffset = -30 * 60
        let snap = try await SnapshotLoader(client: server.client()).load(includeFleet: false, previous: nil, now: now)
        let d = try XCTUnwrap(snap.session("run-1"))
        XCTAssertFalse(d.isStalled(now: now, after: 20 * 60), "uncorrected it would look 31 minutes quiet")
        XCTAssertEqual(now.timeIntervalSince(d.updatedAt), 60, accuracy: 3)
    }

    func testLocalClockBehindDoesNotPutActivityInTheFuture() async throws {
        let now = Date()
        let server = fleet(serverNow: now.addingTimeInterval(45 * 60))
        server.clockOffset = 45 * 60
        let snap = try await SnapshotLoader(client: server.client()).load(includeFleet: false, previous: nil, now: now)
        let d = try XCTUnwrap(snap.session("run-1"))
        XCTAssertEqual(now.timeIntervalSince(d.updatedAt), 60, accuracy: 3)
        XCTAssertTrue(HUDFormat.relative(d.updatedAt, now: now).hasSuffix("ago"))
    }

    func testSmallOffsetsAreLeftAlone() async throws {
        let now = Date()
        let server = fleet(serverNow: now.addingTimeInterval(2))
        server.clockOffset = 2
        let snap = try await SnapshotLoader(client: server.client()).load(includeFleet: false, previous: nil, now: now)
        XCTAssertEqual(snap.session("run-1")?.updatedAt, Date(epochMillis: now.addingTimeInterval(2).epochMillis - 60_000))
    }

    func testServerClockTakesTheMedianSample() {
        let c = ServerClock()
        XCTAssertNil(c.offset)
        let t = Date()
        for delta in [100.0, 101, 99, 5000, 100] { c.record(serverDate: t.addingTimeInterval(delta), receivedAt: t) }
        XCTAssertEqual(c.offset ?? 0, 100.5, accuracy: 0.01, "one wild sample (a cached response) doesn't move it")
        XCTAssertEqual(ServerClock.parseHTTPDate("Wed, 17 Dec 2026 05:10:32 GMT"), Date(timeIntervalSince1970: 1_797_484_232))
        XCTAssertNil(ServerClock.parseHTTPDate("yesterday"))
    }

    func testJitterInTheFutureReadsAsNow() {
        let now = Date()
        XCTAssertEqual(HUDFormat.relative(now.addingTimeInterval(2), now: now), "just now")
        XCTAssertEqual(HUDFormat.relative(now.addingTimeInterval(600), now: now), "in 10m")
    }

    func testWaitingTimeNeverGoesNegative() {
        var d = DroidSession(id: "x", title: "x", status: .running, state: .needsInput, role: .standalone,
                             createdAt: Date(), updatedAt: Date())
        d.attention = Attention(kind: .permission, since: Date().addingTimeInterval(300).epochMillis)
        XCTAssertEqual(d.waited(now: Date()), 0)
    }
}

final class HugeFleetLoaderTests: XCTestCase {
    func testPromptProbesAreStableAndOldestWaitFirst() async throws {
        let fleet = FleetGenerator.make(standalone: 300, workstreams: 20, agentsPerWorkstream: 10, waitingEvery: 3)
        let server = MockFactoryServer.fleet(fleet)
        var opts = LoaderOptions()
        opts.maxSessions = 2000
        opts.maxWorkstreamsExpanded = 20
        let loader = SnapshotLoader(client: server.client(), options: opts)
        let now = Date(timeIntervalSince1970: 1_797_480_000)
        _ = try await loader.load(includeFleet: false, previous: nil, now: now)
        let first = Set(server.calls(to: "listSessionElicitations").compactMap { $0.pathParams["sessionId"] })
        server.resetLog()
        _ = try await loader.load(includeFleet: false, previous: nil, now: now)
        let second = Set(server.calls(to: "listSessionElicitations").compactMap { $0.pathParams["sessionId"] })
        XCTAssertEqual(first.count, opts.maxPromptFetches)
        XCTAssertEqual(second.count, opts.maxPromptFetches)

        let flagged = fleet.children.values.flatMap { $0 }.filter { $0.attention != nil }
            .sorted { ($0.attention?.since ?? 0, $0.sessionId) < ($1.attention?.since ?? 0, $1.sessionId) }
        let expected = Set(flagged.prefix(opts.maxPromptFetches).map(\.sessionId))
        XCTAssertFalse(expected.isEmpty)
        XCTAssertTrue(expected.isSubset(of: first), "droids flagged as waiting, longest wait first, use the budget before probes")
        XCTAssertTrue(expected.isSubset(of: second), "the same flagged droids are fetched on every refresh; only leftover probe slots rotate")
        XCTAssertEqual(server.violations, [])
    }

    func testEmptyAccount() async throws {
        let server = MockFactoryServer.fleet(FleetGenerator.make(standalone: 0, workstreams: 0, agentsPerWorkstream: 0))
        let snap = try await SnapshotLoader(client: server.client()).load(includeFleet: true, previous: nil)
        XCTAssertTrue(snap.sessions.isEmpty)
        XCTAssertEqual(snap.overallState, .idle)
        XCTAssertEqual(HUDStats(snapshot: snap).total, 0)
        XCTAssertNoThrow(try SnapshotExporter.export(snap, as: .csv))
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> Int { lock.withLock { n += 1; return n } }
}

final class FleetFetchFailureTests: XCTestCase {
    func server() -> MockFactoryServer {
        let server = MockFactoryServer.live()
        server.on("listAutomationRuns") { _, _ in
            .json(["runs": [
                ["sessionId": "run-s-1", "runId": "r-1", "status": "completed", "outcome": "failure",
                 "errorMessage": "tests failed", "startedAt": 1_797_470_000_000, "completedAt": 1_797_470_060_000],
                ["sessionId": "run-s-2", "runId": "r-2", "status": "completed", "outcome": "success",
                 "startedAt": 1_797_460_000_000, "completedAt": 1_797_460_060_000],
            ], "pagination": ["hasMore": false, "nextCursor": NSNull()]])
        }
        return server
    }

    /// One refresh that can't fetch runs must not make the next one announce every old run again.
    func testFailedRunFetchDoesNotReplayOldRuns() async throws {
        let server = server()
        let loader = SnapshotLoader(client: server.client())
        let first = try await loader.load(includeFleet: true, previous: nil)
        XCTAssertEqual(first.automations.first?.recentRuns.count, 2)
        server.inject([.status(503)], for: "listAutomationRuns")
        let second = try await loader.load(includeFleet: true, previous: first)
        XCTAssertEqual(second.automations.first?.recentRuns.map(\.id), ["r-1", "r-2"], "kept through the 503")
        let third = try await loader.load(includeFleet: true, previous: second)
        let kinds: Set<HUDEventKind> = [.automationFailed, .automationSucceeded]
        XCTAssertEqual(EventDiffer.diff(from: first, to: second).filter { kinds.contains($0.kind) }, [])
        XCTAssertEqual(EventDiffer.diff(from: second, to: third).filter { kinds.contains($0.kind) }, [])
    }

    func testFailedAutomationListKeepsTheLastOne() async throws {
        let server = server()
        let loader = SnapshotLoader(client: server.client())
        let first = try await loader.load(includeFleet: true, previous: nil)
        XCTAssertFalse(first.automations.isEmpty)
        server.inject([.status(500)], for: "listAutomations")
        let second = try await loader.load(includeFleet: true, previous: first)
        XCTAssertEqual(second.automations.map(\.id), first.automations.map(\.id))
        XCTAssertEqual(second.automations.first?.recentRuns.count, 2)
    }

    /// A workstream agent waiting on you must not drop out on a failed fetch and then
    /// notify a second time when it comes back.
    func testFailedWorkstreamFetchesDoNotRenotify() async throws {
        let fleet = FleetGenerator.make(standalone: 0, workstreams: 3, agentsPerWorkstream: 6, waitingEvery: 4)
        for op in ["listChildSessions", "listHomeWorkstreams"] {
            let server = MockFactoryServer.fleet(fleet)
            let loader = SnapshotLoader(client: server.client())
            let first = try await loader.load(includeFleet: false, previous: nil)
            let waiting = first.sessions.filter(\.needsInput).map(\.id)
            XCTAssertFalse(waiting.isEmpty)
            server.inject(Array(repeating: .status(503), count: 20), for: op)
            let second = try await loader.load(includeFleet: false, previous: first)
            server.inject([], for: op)
            let third = try await loader.load(includeFleet: false, previous: second)
            XCTAssertEqual(Set(second.sessions.filter(\.needsInput).map(\.id)), Set(waiting), "\(op) failed, agents kept")
            XCTAssertEqual(Set(second.workstreams.map(\.id)), Set(first.workstreams.map(\.id)), op)
            XCTAssertEqual(Set(second.sessions.map(\.id)), Set(first.sessions.map(\.id)), op)
            let noisy: Set<HUDEventKind> = [.needsInput, .inputResolved, .newSession, .newWorkstream]
            XCTAssertEqual(EventDiffer.diff(from: first, to: second).filter { noisy.contains($0.kind) }, [], op)
            XCTAssertEqual(EventDiffer.diff(from: second, to: third).filter { noisy.contains($0.kind) }, [], op)
        }
    }
}
