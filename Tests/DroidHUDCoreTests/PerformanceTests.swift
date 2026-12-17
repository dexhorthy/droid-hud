import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

/// Wall-clock budgets for the snapshot engine on large fleets. Budgets are set for a
/// debug build on a slow CI runner, several times what a laptop needs; the timings are
/// printed so regressions show up before they fail.
final class SnapshotPerformanceTests: XCTestCase {
    static let now = Date(timeIntervalSince1970: 1_797_480_000)

    func inputs(standalone: Int, workstreams: Int, agents: Int) -> SnapshotBuilder.Inputs {
        let fleet = FleetGenerator.make(standalone: standalone, workstreams: workstreams, agentsPerWorkstream: agents, now: Self.now)
        var i = SnapshotBuilder.Inputs()
        i.sessions = fleet.sessions
        i.workstreams = fleet.workstreams
        i.children = fleet.children
        for id in fleet.waiting { i.elicitations[id] = [.permission(PermissionRequest(requestId: "r-\(id)", toolUses: [], options: []))] }
        return i
    }

    func time(_ label: String, budget: TimeInterval, _ body: () throws -> Void) rethrows {
        let start = DispatchTime.now().uptimeNanoseconds
        try body()
        let seconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
        print(String(format: "⏱ %@: %.1f ms (budget %.0f ms)", label, seconds * 1000, budget * 1000))
        XCTAssertLessThan(seconds, budget, "\(label) took \(seconds)s")
    }

    func testBuildWith2000Sessions() {
        let input = inputs(standalone: 1000, workstreams: 50, agents: 20)
        XCTAssertGreaterThan(input.sessions.count, 2000)
        var snap = HUDSnapshot.empty
        time("build 2050 sessions / 50 workstreams", budget: 1.0) { snap = SnapshotBuilder.build(input, now: Self.now) }
        XCTAssertEqual(snap.sessions.count, input.sessions.count)
        XCTAssertEqual(snap.workstreams.count, 50)
        XCTAssertTrue(snap.workstreams.allSatisfy { $0.agentIds.count == 20 })
        XCTAssertEqual(Set(snap.sessions.map(\.id)).count, snap.sessions.count)
    }

    func testBuildWith10000Sessions() {
        let input = inputs(standalone: 5000, workstreams: 250, agents: 20)
        var snap = HUDSnapshot.empty
        time("build 10250 sessions / 250 workstreams", budget: 2.0) { snap = SnapshotBuilder.build(input, now: Self.now) }
        XCTAssertEqual(snap.sessions.count, input.sessions.count)
        time("progress(of:) for 250 workstreams over 10250 sessions", budget: 3.0) {
            XCTAssertEqual(snap.workstreams.map { snap.progress(of: $0).total }.reduce(0, +), 5000)
        }
        var all: [String: WorkstreamProgress] = [:]
        time("workstreamProgress() for 250 workstreams over 10250 sessions", budget: 0.3) { all = snap.workstreamProgress() }
        XCTAssertEqual(all.count, 250)
        for ws in snap.workstreams.prefix(10) { XCTAssertEqual(all[ws.id], snap.progress(of: ws)) }
    }

    func testDiffQueryStatsAndExportOn2000Sessions() throws {
        let a = SnapshotBuilder.build(inputs(standalone: 1000, workstreams: 50, agents: 20), now: Self.now)
        var nextInputs = inputs(standalone: 1000, workstreams: 50, agents: 20)
        for i in nextInputs.sessions.indices where i % 7 == 0 {
            nextInputs.sessions[i].status = nextInputs.sessions[i].status == .running ? .idle : .running
            nextInputs.sessions[i].updatedAt += 5_000
        }
        let b = SnapshotBuilder.build(nextInputs, now: Self.now.addingTimeInterval(5))
        var events: [HUDEvent] = []
        time("diff 2050 → 2050", budget: 0.5) { events = EventDiffer.diff(from: a, to: b) }
        XCTAssertFalse(events.isEmpty)
        let query = SessionQuery("is:running repo:web -model:gpt deploy")
        time("query 2050", budget: 0.5) { _ = query.filter(b.sessions) }
        time("stats 2050", budget: 0.5) { _ = HUDStats(snapshot: b, now: Self.now) }
        time("waiting queue + PR links + repos 2050", budget: 0.5) {
            _ = b.waitingQueue(now: Self.now); _ = b.pullRequestLinks(in: b.sessions); _ = b.repoSummaries()
        }
        try time("export csv 2050", budget: 1.0) { _ = try SnapshotExporter.export(b, as: .csv) }
        try time("export json 2050", budget: 1.5) { _ = try SnapshotExporter.export(b, as: .json) }
    }

    func testDecodeA1000SessionPage() throws {
        let fleet = FleetGenerator.make(standalone: 1000, workstreams: 0, agentsPerWorkstream: 0, now: Self.now)
        let data = try JSONEncoder().encode(SessionList(sessions: fleet.sessions, pagination: Pagination(hasMore: false, nextCursor: nil)))
        try time("decode 1000-session list (\(data.count / 1024) KiB)", budget: 1.0) {
            XCTAssertEqual(try JSONDecoder().decode(SessionList.self, from: data).sessions.count, 1000)
        }
    }

    func testFullRefreshOf1500SessionsThroughTheMockServer() async throws {
        let fleet = FleetGenerator.make(standalone: 1000, workstreams: 25, agentsPerWorkstream: 20, now: Date())
        let server = MockFactoryServer.fleet(fleet)
        var opts = LoaderOptions()
        opts.maxSessions = 1525
        opts.maxWorkstreamsExpanded = 25
        let loader = SnapshotLoader(client: server.client(), options: opts)
        let start = Date()
        let snap = try await loader.load(includeFleet: true, previous: nil)
        let elapsed = Date().timeIntervalSince(start)
        print(String(format: "⏱ full refresh of %d sessions: %.0f ms, %d requests", snap.sessions.count, elapsed * 1000, server.callCount))
        XCTAssertEqual(snap.sessions.count, 1525)
        XCTAssertLessThan(elapsed, 5)
        XCTAssertLessThanOrEqual(server.calls(to: "listSessions").count, 31)
        XCTAssertLessThanOrEqual(server.calls(to: "listSessionElicitations").count, opts.maxPromptFetches, "prompt fetches stay bounded")
        XCTAssertLessThanOrEqual(server.calls(to: "listChildSessions").count, opts.maxWorkstreamsExpanded)
        XCTAssertEqual(server.violations, [])
    }
}
