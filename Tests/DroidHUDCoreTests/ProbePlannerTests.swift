import XCTest
@testable import DroidHUDCore

final class ProbePlannerTests: XCTestCase {
    private let ids = (0..<30).map { "s\($0)" }

    func testSmallFleetProbesEveryone() {
        let p = ProbePlanner.plan(candidates: Array(ids.prefix(5)), cap: 20, cursor: 7)
        XCTAssertEqual(p.ids, Array(ids.prefix(5)))
    }

    func testCapIsRespectedAndNewestAlwaysIncluded() {
        var cursor = 0
        for _ in 0..<10 {
            let p = ProbePlanner.plan(candidates: ids, cap: 8, cursor: cursor)
            XCTAssertEqual(p.ids.count, 8)
            XCTAssertEqual(Set(p.ids).count, 8, "no duplicates")
            XCTAssertEqual(Array(p.ids.prefix(4)), Array(ids.prefix(4)), "half the budget stays on the newest droids")
            cursor = p.nextCursor
        }
    }

    func testRotationCoversEveryCandidate() {
        var cursor = 0
        var seen = Set<String>()
        // 26 tail droids, 4 rotating slots: 7 refreshes cover them all.
        for _ in 0..<7 {
            let p = ProbePlanner.plan(candidates: ids, cap: 8, cursor: cursor)
            seen.formUnion(p.ids)
            cursor = p.nextCursor
        }
        XCTAssertEqual(seen, Set(ids))
    }

    func testBudgetOfOneStillRotates() {
        var cursor = 0
        var seen = Set<String>()
        for _ in 0..<ids.count {
            let p = ProbePlanner.plan(candidates: ids, cap: 1, cursor: cursor)
            XCTAssertEqual(p.ids.count, 1)
            seen.formUnion(p.ids)
            cursor = p.nextCursor
        }
        XCTAssertEqual(seen, Set(ids), "a single leftover slot walks every candidate")
    }

    func testZeroCapAndEmptyCandidates() {
        XCTAssertEqual(ProbePlanner.plan(candidates: ids, cap: 0, cursor: 3).ids, [])
        XCTAssertEqual(ProbePlanner.plan(candidates: ids, cap: 0, cursor: 3).nextCursor, 3)
        XCTAssertEqual(ProbePlanner.plan(candidates: [], cap: 5, cursor: 3).ids, [])
    }

    func testCursorSurvivesAShrinkingFleet() {
        let p = ProbePlanner.plan(candidates: Array(ids.prefix(12)), cap: 8, cursor: 999)
        XCTAssertEqual(p.ids.count, 8)
        XCTAssertEqual(Set(p.ids).count, 8)
    }

    func testRotationBoxAdvances() {
        let r = ProbeRotation()
        let a = r.plan(candidates: ids, cap: 8)
        let b = r.plan(candidates: ids, cap: 8)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(Array(a.prefix(4)), Array(b.prefix(4)))
    }
}

private final class WaitingBox: @unchecked Sendable {
    private let lock = NSLock()
    private var ids = Set<String>()
    var value: Set<String> {
        get { lock.lock(); defer { lock.unlock() }; return ids }
        set { lock.lock(); ids = newValue; lock.unlock() }
    }
}

final class AttentionProbeLoaderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_480_000)

    private func probed(_ server: MockFactoryServer) -> Set<String> {
        Set(server.calls(to: "listSessionElicitations").compactMap { $0.pathParams["sessionId"] })
    }

    private func runningStandalone(_ fleet: FleetGenerator.Fleet) -> [Session] {
        fleet.sessions.filter { ($0.status == .running || $0.status == .pending) && $0.parentSessionId == nil && $0.missionKind == nil }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func testEveryRunningDroidIsProbedWithinAFewRefreshes() async throws {
        let fleet = FleetGenerator.make(standalone: 120, workstreams: 0, agentsPerWorkstream: 0, waitingEvery: 0)
        let running = runningStandalone(fleet)
        XCTAssertGreaterThan(running.count, 30, "the fleet is bigger than one refresh's probes")
        let server = MockFactoryServer.fleet(fleet)
        var opts = LoaderOptions()
        opts.maxSessions = 2000
        let loader = SnapshotLoader(client: server.client(), options: opts)
        var seen = Set<String>()
        var previous: HUDSnapshot?
        for _ in 0..<8 {
            server.resetLog()
            previous = try await loader.load(includeFleet: false, previous: previous, now: now)
            let p = probed(server)
            XCTAssertLessThanOrEqual(p.count, opts.maxActiveProbes)
            XCTAssertTrue(Set(running.prefix(opts.maxActiveProbes / 2).map(\.sessionId)).isSubset(of: p), "newest droids every refresh")
            seen.formUnion(p)
        }
        XCTAssertEqual(seen, Set(running.map(\.sessionId)))
        XCTAssertEqual(server.violations, [])
    }

    func testAWaitingDroidIsProbedEveryRefreshUntilItClears() async throws {
        let fleet = FleetGenerator.make(standalone: 120, workstreams: 0, agentsPerWorkstream: 0, waitingEvery: 0)
        let oldest = try XCTUnwrap(runningStandalone(fleet).last).sessionId
        let server = MockFactoryServer.fleet(fleet)
        let waiting = WaitingBox()
        waiting.value = [oldest]
        server.on("listSessionElicitations") { call, _ in
            let id = call.pathParams["sessionId"] ?? ""
            return .json(["elicitations": waiting.value.contains(id) ? [FleetGenerator.permissionPrompt(id)] : []])
        }
        var opts = LoaderOptions()
        opts.maxSessions = 2000
        let loader = SnapshotLoader(client: server.client(), options: opts)

        // The rotation reaches the oldest droid eventually.
        var previous: HUDSnapshot?
        for _ in 0..<10 where !(previous?.needsInput.contains { $0.id == oldest } ?? false) {
            previous = try await loader.load(includeFleet: false, previous: previous, now: now)
        }
        XCTAssertTrue(previous?.needsInput.contains { $0.id == oldest } ?? false, "rotation found the waiting droid")

        // From then on it is probed every refresh, so it never flickers off the HUD.
        for _ in 0..<6 {
            server.resetLog()
            previous = try await loader.load(includeFleet: false, previous: previous, now: now)
            XCTAssertTrue(probed(server).contains(oldest))
            XCTAssertTrue(previous?.needsInput.contains { $0.id == oldest } ?? false)
        }

        // Once answered, the next probe clears it and it stops being sticky.
        waiting.value = []
        previous = try await loader.load(includeFleet: false, previous: previous, now: now)
        XCTAssertFalse(previous?.needsInput.contains { $0.id == oldest } ?? true)
        XCTAssertEqual(server.violations, [])
    }
}
