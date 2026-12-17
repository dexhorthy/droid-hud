import XCTest
@testable import DroidHUDCore

func fixture(_ name: String) throws -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
        throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "missing fixture \(name)"])
    }
    return try Data(contentsOf: url)
}

func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
    try JSONDecoder().decode(T.self, from: fixture(name))
}

final class DecodingTests: XCTestCase {
    func testSessionsList() throws {
        let list = try decode(SessionList.self, "sessions_list")
        XCTAssertFalse(list.sessions.isEmpty)
        let s = list.sessions[0]
        XCTAssertFalse(s.sessionId.isEmpty)
        XCTAssertNotEqual(s.status, .unknown)
        XCTAssertGreaterThan(s.createdAt, 1_600_000_000_000)
        XCTAssertNotNil(list.pagination)
    }

    func testSessionDetailHasMissionTag() throws {
        let s = try decode(Session.self, "session_detail")
        XCTAssertEqual(s.missionKind, "orchestrator")
        XCTAssertNotNil(s.missionId)
        XCTAssertNotNil(s.factoryCredits)
    }

    func testChildrenIncludeUsageAndComputer() throws {
        let list = try decode(ChildSessionList.self, "children")
        let kid = try XCTUnwrap(list.sessions.first)
        XCTAssertNotNil(kid.usage)
        XCTAssertNotNil(kid.computer)
        XCTAssertEqual(kid.missionKind, "agent")
    }

    func testMessages() throws {
        let list = try decode(MessageList.self, "messages")
        XCTAssertFalse(list.messages.isEmpty)
        XCTAssertTrue(list.messages.allSatisfy { !$0.role.isEmpty })
    }

    func testWorkstreamsHome() throws {
        let list = try decode(WorkstreamHomeList.self, "workstreams_home")
        XCTAssertFalse(list.workstreams.isEmpty)
    }

    func testAutomationsAndRuns() throws {
        let autos = try decode(AutomationList.self, "automations")
        XCTAssertFalse(autos.automations.isEmpty)
        XCTAssertNotNil(autos.automations[0].schedule)
        let runs = try decode(AutomationRunList.self, "automation_runs")
        XCTAssertEqual(runs.runs.count, 3)
        XCTAssertEqual(runs.runs[1].outcome, .failure)
        XCTAssertEqual(runs.runs[0].duration, 600)
        XCTAssertNil(runs.runs[2].outcome)
        let info = AutomationInfo(automation: autos.automations[0], recentRuns: runs.runs)
        XCTAssertEqual(info.successRate, 0.5)
        XCTAssertEqual(info.lastRun?.runId, "r-3")
    }

    func testRunStatsWhoamiHealth() throws {
        let stats = try decode(AutomationRunStats.self, "run_stats")
        XCTAssertEqual(stats.windowDays, 7)
        let me = try decode(Whoami.self, "whoami")
        XCTAssertTrue(me.isServiceAccount)
        let health = try decode(HealthStatus.self, "health")
        XCTAssertTrue(health.isOK)
    }

    func testComputers() throws {
        let list = try decode(ComputerList.self, "computers")
        XCTAssertEqual(list.computers.count, 2)
        XCTAssertEqual(list.computers[0].disk?.usedFraction ?? 0, 0.8, accuracy: 0.001)
        XCTAssertFalse(list.computers[1].isHealthy)
        XCTAssertTrue(list.computers[0].isOnline(now: Date(epochMillis: 1_797_478_060_000)))
        XCTAssertFalse(list.computers[0].isOnline(now: Date(epochMillis: 1_797_479_000_000)))
    }

    func testElicitations() throws {
        let list = try decode(ElicitationList.self, "elicitations")
        XCTAssertEqual(list.elicitations.count, 3)
        guard case .permission(let p) = list.elicitations[0] else { return XCTFail("expected permission") }
        XCTAssertEqual(p.toolUses[0].summary, "$ git push origin main")
        XCTAssertEqual(p.toolUses[0].impactLevel, "medium")
        XCTAssertTrue(p.options[1].isBroadGrant)
        XCTAssertTrue(p.options[2].isCancel)
        guard case .askUser(let a) = list.elicitations[1] else { return XCTFail("expected ask-user") }
        XCTAssertEqual(a.questions[0].options, ["Midnight", "Phosphor"])
        XCTAssertEqual(list.elicitations[1].headline, "Which default theme should ship?")
        XCTAssertEqual(list.elicitations[2].kind, .unknown)
        XCTAssertEqual(list.elicitations[2].requestId, "x-1")
    }

    func testUnknownStatusIsTolerated() throws {
        let json = #"{"sessionId":"a","status":"hibernating","createdAt":1,"updatedAt":2}"#
        let s = try JSONDecoder().decode(Session.self, from: Data(json.utf8))
        XCTAssertEqual(s.status, .unknown)
    }

    func testElicitationAnswerEncoding() throws {
        let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try enc.encode(ElicitationAnswer.option("proceed_once")), as: UTF8.self), #"{"selectedOption":"proceed_once"}"#)
        XCTAssertEqual(String(decoding: try enc.encode(ElicitationAnswer.cancel), as: UTF8.self), #"{"cancelled":true}"#)
        let a = ElicitationAnswer.answers([ElicitationAnswerItem(index: 0, question: "Q", answer: "A")])
        XCTAssertEqual(String(decoding: try enc.encode(a), as: UTF8.self), #"{"answers":[{"answer":"A","index":0,"question":"Q"}]}"#)
    }
}
