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
}
