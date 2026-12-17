import XCTest
@testable import DroidHUDCore

final class DemoAndEngineTests: XCTestCase {
    func testDemoWorldThroughRealClientAndLoader() async throws {
        let world = DemoWorld(seed: 7)
        let client = DemoTransport.client(world: world)
        let loader = SnapshotLoader(client: client)
        let snap = try await loader.load(includeFleet: true, previous: nil)
        XCTAssertGreaterThan(snap.sessions.count, 15)
        XCTAssertEqual(snap.workstreams.count, 3)
        XCTAssertTrue(snap.workstreams.allSatisfy { !$0.agentIds.isEmpty })
        XCTAssertGreaterThanOrEqual(snap.needsInput.count, 2)
        XCTAssertTrue(snap.needsInput.allSatisfy { !$0.elicitations.isEmpty })
        XCTAssertEqual(snap.computers.count, 3)
        XCTAssertEqual(snap.automations.count, 4)
        XCTAssertTrue(snap.automations.allSatisfy { !$0.recentRuns.isEmpty })
        XCTAssertNotNil(snap.runStats)
        XCTAssertEqual(snap.identity?.userId, "demo-user")

        // Answer the permission prompt and reply to the question; both droids get back to work.
        let permSession = try XCTUnwrap(snap.needsInput.first { $0.attention?.kind == .permission })
        guard case .permission(let p)? = permSession.elicitations.first else { return XCTFail() }
        try await client.answer(session: permSession.id, requestId: p.requestId, with: .option("proceed_once"))
        let askSession = try XCTUnwrap(snap.needsInput.first { $0.attention?.kind == .askUser })
        try await client.sendMessage(to: askSession.id, text: "Online backfill")

        let next = try await loader.load(includeFleet: false, previous: snap)
        XCTAssertFalse(next.session(permSession.id)!.needsInput)
        XCTAssertFalse(next.session(askSession.id)!.needsInput)
        XCTAssertEqual(next.automations.count, 4, "fleet data carries over")
        let events = EventDiffer.diff(from: snap, to: next)
        XCTAssertTrue(events.contains { $0.kind == .inputResolved && $0.sessionId == permSession.id })

        let msgs = try await client.messages(of: askSession.id, limit: 5)
        XCTAssertEqual(msgs.messages.first?.role, "assistant")
        XCTAssertTrue(msgs.messages.contains { $0.plainText == "Online backfill" })

        let results = try await client.search("ledger")
        XCTAssertFalse(results.isEmpty)
        let metrics = try await client.computerMetrics("c-macbook")
        XCTAssertEqual(metrics.count, 30)
    }

    func testDemoWorldEvolves() async throws {
        let world = DemoWorld(seed: 3)
        let loader = SnapshotLoader(client: DemoTransport.client(world: world))
        var prev = try await loader.load(includeFleet: true, previous: nil)
        var kinds = Set<HUDEventKind>()
        for _ in 0..<80 {
            let next = try await loader.load(includeFleet: true, previous: prev)
            EventDiffer.diff(from: prev, to: next).forEach { kinds.insert($0.kind) }
            prev = next
        }
        XCTAssertTrue(kinds.contains(.sessionFinished), "\(kinds)")
        XCTAssertTrue(kinds.contains(.sessionStarted), "\(kinds)")
        XCTAssertTrue(kinds.contains(.needsInput), "\(kinds)")
    }

    func testEngineTickAndErrorStates() async throws {
        let engine = HUDEngine(loader: SnapshotLoader(client: DemoTransport.client()), isDemo: true)
        let first = await engine.tick()
        XCTAssertEqual(first.connection, .demo)
        XCTAssertTrue(first.events.isEmpty)
        XCTAssertEqual(first.history.samples.count, 1)

        let failing = MockTransport { _ in (500, #"{"message":"boom"}"#, [:]) }
        let bad = HUDEngine(loader: SnapshotLoader(client: FactoryClient(credentials: APICredentials(apiKey: "k"), transport: failing)))
        let u1 = await bad.tick()
        if case .degraded = u1.connection {} else { XCTFail("\(u1.connection)") }
        let u2 = await bad.tick()
        if case .offline = u2.connection {} else { XCTFail("\(u2.connection)") }

        let unauthorized = MockTransport { _ in (401, "{}", [:]) }
        let denied = HUDEngine(loader: SnapshotLoader(client: FactoryClient(credentials: APICredentials(apiKey: "k"), transport: unauthorized)))
        let u3 = await denied.tick()
        if case .unauthorized = u3.connection {} else { XCTFail("\(u3.connection)") }
    }

    func testEngineStreamPublishes() async throws {
        let engine = HUDEngine(loader: SnapshotLoader(client: DemoTransport.client()), isDemo: true)
        let stream = await engine.updates()
        await engine.start()
        var it = stream.makeAsyncIterator()
        let update = await it.next()
        XCTAssertNotNil(update)
        XCTAssertFalse(update!.snapshot.sessions.isEmpty)
        await engine.stop()
    }

    func testStats() async throws {
        let snap = try await SnapshotLoader(client: DemoTransport.client()).load(includeFleet: true, previous: nil)
        let stats = HUDStats(snapshot: snap)
        XCTAssertEqual(stats.total, snap.sessions.count)
        XCTAssertEqual(stats.running + stats.queued + stats.needsInput + stats.idle + snap.count(.archived), stats.total)
        XCTAssertGreaterThan(stats.totalCredits, 0)
        XCTAssertFalse(stats.topModels.isEmpty)
        XCTAssertEqual(stats.computersTotal, 3)
        XCTAssertEqual(stats.computersOnline, 2)
        XCTAssertNotNil(stats.automationSuccessRate)
        XCTAssertTrue(stats.summaryLine.contains("idle"))
    }
}
