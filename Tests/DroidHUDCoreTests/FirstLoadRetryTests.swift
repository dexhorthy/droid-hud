import XCTest
@testable import DroidHUDCore

/// A HUD launched while the network is down must keep retrying often and recover on its own, not back
/// off to minutes of "Offline" with nothing on screen.
final class FirstLoadRetryTests: XCTestCase {
    func server() -> MockFactoryServer {
        MockFactoryServer.fleet(FleetGenerator.make(standalone: 3, workstreams: 0, agentsPerWorkstream: 0))
    }

    func retryWait(_ u: HUDEngine.Update, _ now: Date) -> TimeInterval? {
        if case .offline(_, let at) = u.connection { return at.timeIntervalSince(now) }
        return nil
    }

    func testFailedFirstLoadKeepsRetryingQuicklyAndRecovers() async throws {
        let server = server()
        server.inject(Array(repeating: .transport("The Internet connection appears to be offline."), count: 8), for: "listSessions")
        let engine = HUDEngine(loader: SnapshotLoader(client: server.client()))
        var now = Date(timeIntervalSince1970: 1_797_480_000)
        for attempt in 1...8 {
            let u = await engine.tick(now: now)
            XCTAssertNotNil(u.lastError)
            if attempt >= 2 {
                let wait = try XCTUnwrap(retryWait(u, now), "attempt \(attempt) shows when it retries")
                XCTAssertLessThanOrEqual(wait, HUDEngine.firstLoadMaxBackoff, "attempt \(attempt) retries within the cap")
                now = now.addingTimeInterval(wait)
            } else {
                now = now.addingTimeInterval(HUDEngine.firstLoadMaxBackoff)
            }
        }
        let back = await engine.tick(now: now)
        XCTAssertEqual(back.connection, .live)
        XCTAssertEqual(back.snapshot.sessions.count, 3)
    }

    func testBackoffStillGrowsOnceSomethingIsOnScreen() async throws {
        let server = server()
        let engine = HUDEngine(loader: SnapshotLoader(client: server.client()))
        let now = Date(timeIntervalSince1970: 1_797_480_000)
        _ = await engine.tick(now: now)
        server.inject(Array(repeating: .transport("offline"), count: 4), for: "listSessions")
        var last: HUDEngine.Update?
        for _ in 1...4 { last = await engine.tick(now: now) }
        let wait = try XCTUnwrap(retryWait(try XCTUnwrap(last), now))
        XCTAssertGreaterThan(wait, HUDEngine.firstLoadMaxBackoff, "the stale roster stays up while the backoff grows")
    }

    func testRetryAfterIsHonouredBeforeTheFirstLoad() async throws {
        let server = server()
        server.inject([.status(429, retryAfter: "45"), .status(429, retryAfter: "45")], for: "listSessions")
        let engine = HUDEngine(loader: SnapshotLoader(client: server.client()))
        let now = Date(timeIntervalSince1970: 1_797_480_000)
        _ = await engine.tick(now: now)
        let u = await engine.tick(now: now)
        XCTAssertEqual(try XCTUnwrap(retryWait(u, now)), 45, accuracy: 0.001)
    }
}
