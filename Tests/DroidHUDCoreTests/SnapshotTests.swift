import XCTest
@testable import DroidHUDCore

func makeSession(_ id: String, _ status: SessionStatus = .idle, title: String? = nil, created: Int64 = 1_000, updated: Int64 = 2_000,
                 kind: String? = nil, mission: String? = nil, attention: AttentionKind? = nil, credits: Double? = nil) -> Session {
    var tags: [SessionTag]?
    if let kind {
        var meta: [String: JSONValue] = ["kind": .string(kind)]
        if let mission { meta["missionId"] = .string(mission) }
        tags = [SessionTag(name: "mission-v2", metadata: meta)]
    }
    return Session(sessionId: id, title: title ?? "Session \(id)", status: status, createdAt: created, updatedAt: updated,
                   messageCount: 3, tags: tags, factoryCredits: credits, attention: attention.map { Attention(kind: $0, since: 1) })
}

final class SnapshotBuilderTests: XCTestCase {
    func testStatesAndSorting() {
        var inputs = SnapshotBuilder.Inputs()
        inputs.sessions = [makeSession("idle", .idle, updated: 9_000), makeSession("run", .running), makeSession("q", .pending)]
        inputs.elicitations = ["idle": [.askUser(AskUserRequest(requestId: "r", questions: [AskUserQuestion(index: 0, topic: "t", question: "Why?", options: ["a"])]))]]
        let snap = SnapshotBuilder.build(inputs)
        XCTAssertEqual(snap.sessions.map(\.id), ["idle", "run", "q"])
        XCTAssertEqual(snap.sessions[0].state, .needsInput)
        XCTAssertEqual(snap.sessions[0].attention?.kind, .askUser)
        XCTAssertEqual(snap.overallState, .needsInput)
        XCTAssertEqual(snap.count(.queued), 1)
    }

    func testWorkstreamGroupingFromTagsAndChildren() {
        var inputs = SnapshotBuilder.Inputs()
        inputs.sessions = [
            makeSession("ws", .running, title: "Mission", kind: "orchestrator", mission: "ws"),
            makeSession("a1", .running, kind: "agent", mission: "ws"),
            makeSession("solo", .idle),
        ]
        var child = makeSession("a2", .idle, updated: 5_000, attention: .permission)
        child.computer = SessionComputerRef(id: "c", name: "box", isOnline: true)
        inputs.children = ["ws": [child, makeSession("a1", .running, updated: 1_500)]]
        inputs.workstreams = [WorkstreamSummary(sessionId: "ws", title: "Mission", status: .running, needsActionCount: 0, createdAt: 1, updatedAt: 3)]
        let snap = SnapshotBuilder.build(inputs)
        let ws = try! XCTUnwrap(snap.workstreams.first)
        XCTAssertEqual(Set(ws.agentIds), ["a1", "a2"])
        XCTAssertEqual(ws.needsActionCount, 1)
        XCTAssertTrue(ws.needsInput)
        XCTAssertEqual(snap.session("ws")?.role, .orchestrator)
        let a2 = try! XCTUnwrap(snap.session("a2"))
        XCTAssertEqual(a2.state, .needsInput)
        XCTAssertEqual(a2.workstreamId, "ws")
        XCTAssertEqual(a2.computerName, "box")
        XCTAssertEqual(snap.session("a1")?.workstreamId, "ws")
        XCTAssertEqual(snap.session("solo")?.role, .standalone)
    }

    func testMergeKeepsChildAttentionOverListRecord() {
        var inputs = SnapshotBuilder.Inputs()
        inputs.sessions = [makeSession("a", .running, updated: 9_000)]
        var child = makeSession("a", .running, updated: 8_000, attention: .permission)
        child.computer = SessionComputerRef(id: "c", name: "box")
        inputs.children = ["ws": [child]]
        let snap = SnapshotBuilder.build(inputs)
        XCTAssertEqual(snap.sessions.count, 1)
        XCTAssertEqual(snap.sessions[0].state, .needsInput)
    }

    func testRepoAndPullRequestsFromArtifacts() {
        var s = makeSession("a")
        s.artifacts = [SessionArtifact(id: "1", url: "https://github.com/dexhorthy/droid-hud/pull/12"),
                       SessionArtifact(id: "2", url: "https://docs.factory.ai/x")]
        var inputs = SnapshotBuilder.Inputs(); inputs.sessions = [s]
        let d = SnapshotBuilder.build(inputs).sessions[0]
        XCTAssertEqual(d.repo, "dexhorthy/droid-hud")
        XCTAssertEqual(d.pullRequests, ["https://github.com/dexhorthy/droid-hud/pull/12"])
        XCTAssertEqual(d.artifactCount, 2)
    }

    func testWorktreeRepoAndUntitled() {
        var s = makeSession("abcdef123456", title: " ")
        s.sessionSettings = SessionSettings(model: "claude-opus-4-5-20251101", worktree: Worktree(branch: "main", repoRoot: "/Users/dex/src/factory"))
        var inputs = SnapshotBuilder.Inputs(); inputs.sessions = [s]
        let d = SnapshotBuilder.build(inputs).sessions[0]
        XCTAssertEqual(d.repo, "factory")
        XCTAssertEqual(d.title, "Session abcdef12")
        XCTAssertEqual(HUDFormat.model(d.model), "opus 4.5")
    }

    func testRealFixturesBuild() throws {
        var inputs = SnapshotBuilder.Inputs()
        inputs.sessions = try decode(SessionList.self, "sessions_list").sessions
        inputs.workstreams = try decode(WorkstreamHomeList.self, "workstreams_home").workstreams
        let ws = inputs.workstreams[0].sessionId
        inputs.children = [ws: try decode(ChildSessionList.self, "children").sessions]
        let snap = SnapshotBuilder.build(inputs)
        XCTAssertFalse(snap.workstreams.isEmpty)
        XCTAssertFalse(snap.workstreams[0].agentIds.isEmpty)
        XCTAssertNotNil(snap.session(ws))
    }
}

final class EventDifferTests: XCTestCase {
    func snap(_ sessions: [Session], at t: TimeInterval, elicit: [String: [Elicitation]] = [:]) -> HUDSnapshot {
        var i = SnapshotBuilder.Inputs(); i.sessions = sessions; i.elicitations = elicit
        return SnapshotBuilder.build(i, now: Date(timeIntervalSince1970: t))
    }

    func testFirstSnapshotIsBaseline() {
        XCTAssertTrue(EventDiffer.diff(from: nil, to: snap([makeSession("a", .running)], at: 100)).isEmpty)
    }

    func testTransitions() {
        let perm = Elicitation.permission(PermissionRequest(requestId: "p", toolUses: [], options: []))
        let a = snap([makeSession("run", .running), makeSession("idle", .idle), makeSession("ask", .running)], at: 100)
        let b = snap([makeSession("run", .idle), makeSession("idle", .running), makeSession("ask", .running)], at: 110, elicit: ["ask": [perm]])
        let kinds = EventDiffer.diff(from: a, to: b).reduce(into: [String: HUDEventKind]()) { $0[$1.sessionId!] = $1.kind }
        XCTAssertEqual(kinds["run"], .sessionFinished)
        XCTAssertEqual(kinds["idle"], .sessionStarted)
        XCTAssertEqual(kinds["ask"], .needsInput)
        let c = snap([makeSession("run", .idle), makeSession("idle", .running), makeSession("ask", .running)], at: 120)
        XCTAssertEqual(EventDiffer.diff(from: b, to: c).map(\.kind), [.inputResolved])
    }

    func testNewSessionOnlyWhenRecentlyCreated() {
        let a = snap([], at: 1_000)
        let old = makeSession("old", .idle, created: 10_000, updated: 900_000)
        let fresh = makeSession("new", .running, created: 995_000, updated: 999_000)
        let events = EventDiffer.diff(from: a, to: snap([old, fresh], at: 1_010))
        XCTAssertEqual(events.map(\.sessionId), ["new"])
        XCTAssertEqual(events.first?.kind, .newSession)
    }

    func testAutomationRunOutcomes() {
        let auto = Automation(id: "a", name: "Nightly", status: "active", triggerType: "schedule", schedule: "0 3 * * *")
        let r1 = AutomationRun(sessionId: "s1", runId: "r1", status: .idle, outcome: .success, startedAt: 1)
        let r2 = AutomationRun(sessionId: "s2", runId: "r2", status: .idle, outcome: .failure, startedAt: 2, errorMessage: "boom")
        let a = HUDSnapshot(fetchedAt: Date(timeIntervalSince1970: 100), automations: [AutomationInfo(automation: auto, recentRuns: [r1])])
        let b = HUDSnapshot(fetchedAt: Date(timeIntervalSince1970: 110), automations: [AutomationInfo(automation: auto, recentRuns: [r2, r1])])
        let e = EventDiffer.diff(from: a, to: b)
        XCTAssertEqual(e.map(\.kind), [.automationFailed])
        XCTAssertEqual(e.first?.detail, "boom")
    }

    func testComputerOffline() {
        let on = Computer(id: "c", name: "box", status: "active", providerStatus: "running", lastSeenAt: 99_000)
        var off = on; off.lastSeenAt = 99_000
        let a = HUDSnapshot(fetchedAt: Date(timeIntervalSince1970: 100), computers: [on])
        let b = HUDSnapshot(fetchedAt: Date(timeIntervalSince1970: 1_000), computers: [off])
        XCTAssertEqual(EventDiffer.diff(from: a, to: b).map(\.kind), [.computerOffline])
    }
}
