import XCTest
@testable import DroidHUDCore

final class DemoUsageTests: XCTestCase {
    func testDemoSessionsCarryUsageThatGrowsOnlyWhileWorking() async throws {
        let world = DemoWorld(seed: 11)
        let client = DemoTransport.client(world: world)
        let first = try await client.listSessions(limit: 100).sessions
        XCTAssertFalse(first.isEmpty)
        for s in first {
            let u = try XCTUnwrap(s.usage, "\(s.title ?? s.id) has no usage")
            XCTAssertGreaterThan(u.inputTokens, 0)
            XCTAssertGreaterThan(u.outputTokens, 0)
        }

        // End to end: the loaded snapshot hands view modes a token count for every droid.
        let snap = try await SnapshotLoader(client: client).load(includeFleet: false, previous: nil)
        let droids = ModeDroid.from(snap.sessions, in: snap)
        XCTAssertFalse(droids.isEmpty)
        XCTAssertTrue(droids.allSatisfy { $0.tokens != nil }, droids.filter { $0.tokens == nil }.map(\.title).joined(separator: ", "))

        let second = try await client.listSessions(limit: 100).sessions
        let before = Dictionary(uniqueKeysWithValues: first.map { ($0.id, $0) })
        var grew = 0
        for s in second {
            guard let old = before[s.id], let a = old.usage, let b = s.usage else { continue }
            if old.status == .running && s.status == .running && old.updatedAt != s.updatedAt {
                XCTAssertGreaterThan(b.inputTokens, a.inputTokens, s.title ?? s.id)
                XCTAssertGreaterThan(b.outputTokens, a.outputTokens, s.title ?? s.id)
                grew += 1
            } else if old.status == .idle && s.status == .idle {
                XCTAssertEqual(a, b, "idle \(s.title ?? s.id) should not grow")
            }
        }
        XCTAssertGreaterThan(grew, 0)
    }

    func testDemoProgressRisesWhileWorkingAndIsFullWhenDone() async throws {
        let world = DemoWorld(seed: 5)
        let client = DemoTransport.client(world: world)
        let sessions = try await client.listSessions(limit: 100).sessions
        let p0 = world.progressBySession()
        for s in sessions {
            let p = try XCTUnwrap(p0[s.id], "\(s.title ?? s.id) has no progress")
            XCTAssertTrue((0...1).contains(p))
            if s.status == .idle && s.completedAt != nil { XCTAssertEqual(p, 1) }
            if s.status == .running { XCTAssertLessThan(p, 1) }
        }
        world.advance()
        let p1 = world.progressBySession()
        let after = try await client.listSessions(limit: 100).sessions
        let wasRunning = Set(sessions.filter { $0.status == .running && $0.attention == nil }.map(\.id))
        var rose = 0
        for s in after where wasRunning.contains(s.id) && s.status == .running {
            XCTAssertGreaterThanOrEqual(p1[s.id]!, p0[s.id]!)
            if p1[s.id]! > p0[s.id]! { rose += 1 }
        }
        XCTAssertGreaterThan(rose, 0)

        let droid = ModeDroid(id: "a", title: "A", status: .working, tokens: 5).with(progress: 0.4)
        XCTAssertEqual(droid.progress, 0.4)
        XCTAssertEqual(droid.tokens, 5)
    }
}
