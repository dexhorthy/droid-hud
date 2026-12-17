import XCTest
@testable import DroidHUDCore

/// Shapes seen from the live API that the demo data didn't cover.
final class LiveDataTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func day(_ date: String, _ billable: Double) -> TokenAnalyticsDay {
        TokenAnalyticsDay(date: date, groupKey: nil, billableTokens: billable, inputTokens: nil, outputTokens: nil,
                          cacheReadTokens: nil, cacheWriteTokens: nil, byModel: nil)
    }

    func testTokenAnalyticsChronologicalOrdersNewestFirstAPIResponse() {
        let t = TokenAnalytics(data: [day("2026-01-03", 30), day("2026-01-02", 20), day("2026-01-01", 10)])
        XCTAssertEqual(t.chronological.map(\.date), ["2026-01-01", "2026-01-02", "2026-01-03"])
        XCTAssertEqual(t.chronological.map { $0.billableTokens ?? 0 }, [10, 20, 30])
        XCTAssertEqual(t.totalBillable, 60)
    }

    func agent(_ id: String, _ state: DroidState, ws: String) -> DroidSession {
        var s = DroidSession(id: id, title: id, status: state == .running ? .running : .idle, state: state,
                             createdAt: now, updatedAt: now)
        s.workstreamId = ws
        return s
    }

    func testWorkstreamWithIdleOrchestratorButWorkingAgentsCountsAsActive() {
        let busy = DroidWorkstream(id: "ws-busy", title: "Busy", status: .idle, createdAt: now, updatedAt: now, agentIds: ["a1", "a2"])
        let done = DroidWorkstream(id: "ws-done", title: "Done", status: .idle, createdAt: now, updatedAt: now, agentIds: ["a3"])
        let snap = HUDSnapshot(fetchedAt: now,
                               sessions: [agent("a1", .running, ws: "ws-busy"), agent("a2", .idle, ws: "ws-busy"), agent("a3", .idle, ws: "ws-done")],
                               workstreams: [busy, done])
        XCTAssertEqual(HUDStats(snapshot: snap, now: now).activeWorkstreams, 1)
        XCTAssertEqual(busy.activityLabel(snap.progress(of: busy)), "agents working")
        XCTAssertEqual(done.activityLabel(snap.progress(of: done)), "idle")
        XCTAssertEqual(done.activityLabel(WorkstreamProgress(total: 1, waiting: 1)), "agents waiting")
        XCTAssertTrue(done.isActive(WorkstreamProgress(total: 1, waiting: 1)))
    }

    func testDemoTokenAnalyticsMatchesAPIOrder() async throws {
        let client = DemoTransport.client(world: DemoWorld(seed: 7))
        let t = try await client.tokenAnalytics(from: Date().addingTimeInterval(-7 * 86_400), to: Date())
        XCTAssertGreaterThan(t.data.first?.date ?? "", t.data.last?.date ?? "")
        XCTAssertEqual(t.chronological.map(\.date), t.data.map(\.date).reversed())
    }
}
