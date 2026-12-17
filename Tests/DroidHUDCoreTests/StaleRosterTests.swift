import XCTest
@testable import DroidHUDCore

/// A rate-limited or failed fetch must not shrink the roster: the HUD would read "all done" while
/// droids are still working.
final class StaleRosterTests: XCTestCase {
    /// FleetGenerator's clock, so every workstream counts as recently active and gets its children fetched.
    static let now = Date(timeIntervalSince1970: 1_797_480_000)

    /// Like the live API: workstream agents come only from the children endpoint, not the session list.
    func fleet() -> FleetGenerator.Fleet {
        var f = FleetGenerator.make(standalone: 4, workstreams: 6, agentsPerWorkstream: 3)
        f.sessions.removeAll { $0.missionKind == "agent" }
        return f
    }

    func testRateLimitedWorkstreamListKeepsTheRosterAndMarksItStale() async throws {
        let server = MockFactoryServer.fleet(fleet())
        let loader = SnapshotLoader(client: server.client())
        let t0 = Self.now
        let first = try await loader.load(includeFleet: false, previous: nil, now: t0)
        XCTAssertGreaterThanOrEqual(first.sessions.count, 4 + 6 + 15, "most workstreams are expanded")
        XCTAssertNil(first.staleSince)

        server.inject([.status(429, retryAfter: "30")], for: "listHomeWorkstreams")
        let second = try await loader.load(includeFleet: false, previous: first, now: t0.addingTimeInterval(5))
        XCTAssertEqual(Set(second.sessions.map(\.id)), Set(first.sessions.map(\.id)), "no droid drops out")
        XCTAssertEqual(Set(second.workstreams.map(\.id)), Set(first.workstreams.map(\.id)))
        let before = first.agentsByWorkstream()
        for ws in second.workstreams { XCTAssertEqual(second.agents(of: ws).count, before[ws.id]?.count, ws.title) }
        XCTAssertEqual(second.sessions.filter(\.isActive).count, first.sessions.filter(\.isActive).count)
        XCTAssertEqual(second.staleSince, t0, "stale since the last refresh that loaded everything")
        XCTAssertEqual(EventDiffer.diff(from: first, to: second).filter { $0.kind == .sessionFinished }, [])

        server.inject([.status(429, retryAfter: "30")], for: "listHomeWorkstreams")
        let third = try await loader.load(includeFleet: false, previous: second, now: t0.addingTimeInterval(10))
        XCTAssertEqual(third.sessions.count, first.sessions.count)
        XCTAssertEqual(third.staleSince, t0, "the age keeps counting from the last complete refresh")

        let fourth = try await loader.load(includeFleet: false, previous: third, now: t0.addingTimeInterval(15))
        XCTAssertEqual(fourth.sessions.count, first.sessions.count)
        XCTAssertNil(fourth.staleSince, "a complete refresh is current again")
    }

    func testFailedChildrenFetchKeepsThatWorkstreamsAgents() async throws {
        let server = MockFactoryServer.fleet(fleet())
        let loader = SnapshotLoader(client: server.client())
        let t0 = Self.now
        let first = try await loader.load(includeFleet: false, previous: nil, now: t0)
        server.inject([.status(429, retryAfter: "30")], for: "listChildSessions")
        let second = try await loader.load(includeFleet: false, previous: first, now: t0.addingTimeInterval(5))
        XCTAssertEqual(Set(second.sessions.map(\.id)), Set(first.sessions.map(\.id)))
        let before = first.agentsByWorkstream()
        for ws in second.workstreams { XCTAssertEqual(second.agents(of: ws).count, before[ws.id]?.count, ws.title) }
        XCTAssertEqual(second.staleSince, t0)
    }

    func testWorkstreamListFailingWithNothingToKeepIsNotStale() async throws {
        let server = MockFactoryServer.fleet(FleetGenerator.make(standalone: 5, workstreams: 0, agentsPerWorkstream: 0))
        let loader = SnapshotLoader(client: server.client())
        let first = try await loader.load(includeFleet: false, previous: nil)
        server.inject([.status(403)], for: "listHomeWorkstreams")
        let second = try await loader.load(includeFleet: false, previous: first)
        XCTAssertEqual(second.sessions.count, 5)
        XCTAssertNil(second.staleSince, "an org without workstreams loses nothing when that list fails")
    }

    func testEngineMarksTheLastSnapshotStaleUntilARefreshSucceeds() async throws {
        let server = MockFactoryServer.fleet(fleet())
        let engine = HUDEngine(loader: SnapshotLoader(client: server.client()))
        let t0 = Self.now
        let first = await engine.tick(now: t0)
        XCTAssertNil(first.snapshot.staleSince)

        server.inject([.status(429, retryAfter: "5"), .status(429, retryAfter: "5")], for: "listSessions")
        let u1 = await engine.tick(now: t0.addingTimeInterval(5))
        XCTAssertEqual(u1.snapshot.sessions.count, first.snapshot.sessions.count)
        XCTAssertEqual(u1.snapshot.staleSince, first.snapshot.fetchedAt)
        let u2 = await engine.tick(now: t0.addingTimeInterval(10))
        XCTAssertEqual(u2.snapshot.staleSince, first.snapshot.fetchedAt)

        let u3 = await engine.tick(now: t0.addingTimeInterval(20))
        XCTAssertEqual(u3.connection, .live)
        XCTAssertNil(u3.snapshot.staleSince)
    }

    func testBadgeShowsStalenessQuietly() {
        let now = Date()
        let stale = now.addingTimeInterval(-180)
        XCTAssertEqual(ConnectionState.live.badgeText(lastUpdated: now, staleSince: stale, now: now), "Stale · 3m ago")
        XCTAssertEqual(ConnectionState.offline("rate limited", retryAt: now).badgeText(lastUpdated: nil, staleSince: stale, now: now),
                       "Stale · 3m ago")
        XCTAssertEqual(ConnectionState.live.badgeText(lastUpdated: now, staleSince: nil, now: now), "Live · just now")
        XCTAssertEqual(ConnectionState.noKey.badgeText(lastUpdated: nil, staleSince: stale, now: now), ConnectionState.noKey.label)
    }

    func testStaleSinceSurvivesCoding() throws {
        var snap = HUDSnapshot(fetchedAt: Date(timeIntervalSince1970: 100))
        snap.staleSince = Date(timeIntervalSince1970: 40)
        let back = try JSONDecoder().decode(HUDSnapshot.self, from: JSONEncoder().encode(snap))
        XCTAssertEqual(back.staleSince, snap.staleSince)
        let old = try JSONDecoder().decode(HUDSnapshot.self, from: Data(#"{"fetchedAt":0,"sessions":[],"workstreams":[],"computers":[],"automations":[]}"#.utf8))
        XCTAssertNil(old.staleSince)
    }
}
