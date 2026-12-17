import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

final class RetryPolicyTests: XCTestCase {
    final class Sleeps: @unchecked Sendable {
        private let lock = NSLock()
        private var waits: [TimeInterval] = []
        var all: [TimeInterval] { lock.withLock { waits } }
        func record(_ t: TimeInterval) { lock.withLock { waits.append(t) } }
    }

    func client(_ server: MockFactoryServer, _ policy: RetryPolicy = .oneShot) -> (FactoryClient, Sleeps) {
        let c = server.client()
        let sleeps = Sleeps()
        c.retryPolicy = policy
        c.sleeper = { sleeps.record($0) }
        return (c, sleeps)
    }

    func testDelays() {
        let p = RetryPolicy.oneShot
        XCTAssertEqual(p.delay(for: .server(status: 503, message: ""), attempt: 0), 0.5)
        XCTAssertEqual(p.delay(for: .server(status: 502, message: ""), attempt: 1), 1)
        XCTAssertEqual(p.delay(for: .transport("reset"), attempt: 0), 0.5)
        XCTAssertEqual(p.delay(for: .rateLimited(retryAfter: 7), attempt: 0), 7)
        XCTAssertEqual(p.delay(for: .rateLimited(retryAfter: 0), attempt: 1), 1, "never faster than the backoff")
        XCTAssertNil(p.delay(for: .rateLimited(retryAfter: 120), attempt: 0), "too long to wait out in a command")
        XCTAssertEqual(p.delay(for: .rateLimited(retryAfter: nil), attempt: 0), 0.5)
        XCTAssertNil(p.delay(for: .server(status: 501, message: ""), attempt: 0))
        for e: APIError in [.unauthorized, .forbidden("x"), .notFound("x"), .decoding("x"), .missingAPIKey] {
            XCTAssertNil(p.delay(for: e, attempt: 0), "\(e)")
        }
        XCTAssertLessThanOrEqual(RetryPolicy(maxRetries: 9, maxWait: 3, baseDelay: 1).delay(for: .transport(""), attempt: 8)!, 3)
    }

    func testDefaultClientDoesNotRetry() async throws {
        let server = MockFactoryServer.live()
        server.inject([.status(503)], for: "getWhoami")
        let c = server.client()
        XCTAssertEqual(c.retryPolicy, .none)
        do { _ = try await c.whoami(); XCTFail("expected 503") } catch let e as APIError {
            XCTAssertEqual(e, .server(status: 503, message: "injected 503"))
        }
        XCTAssertEqual(server.calls(to: "getWhoami").count, 1)
    }

    func testOneShotRidesOutTransientFailures() async throws {
        let server = MockFactoryServer.live()
        server.inject([.status(429, retryAfter: "3"), .status(503)], for: "getWhoami")
        let (c, sleeps) = client(server)
        _ = try await c.whoami()
        XCTAssertEqual(server.calls(to: "getWhoami").count, 3)
        XCTAssertEqual(sleeps.all, [3, 1])
    }

    func testGivesUpAfterMaxRetries() async throws {
        let server = MockFactoryServer.live()
        server.inject([.transport("reset"), .transport("reset"), .transport("reset")], for: "getWhoami")
        let (c, sleeps) = client(server)
        do { _ = try await c.whoami(); XCTFail("expected failure") } catch let e as APIError {
            XCTAssertEqual(e, .transport("reset"))
        }
        XCTAssertEqual(server.calls(to: "getWhoami").count, 3)
        XCTAssertEqual(sleeps.all, [0.5, 1])
    }

    func testLongRetryAfterFailsFastWithTheWait() async throws {
        let server = MockFactoryServer.live()
        server.inject([.status(429, retryAfter: "600")], for: "getWhoami")
        let (c, sleeps) = client(server)
        do { _ = try await c.whoami(); XCTFail("expected 429") } catch let e as APIError {
            XCTAssertEqual(e, .rateLimited(retryAfter: 600))
        }
        XCTAssertEqual(sleeps.all, [])
    }

    func testAuthErrorsAreNotRetried() async throws {
        let server = MockFactoryServer.live()
        server.inject([.status(401), .status(403)], for: "getWhoami")
        let (c, _) = client(server)
        _ = try? await c.whoami()
        XCTAssertEqual(server.calls(to: "getWhoami").count, 1)
    }

    func testWritesRetryOnlyWithTheSameIdempotencyKey() async throws {
        final class Keys: @unchecked Sendable {
            let lock = NSLock()
            var all: [String] = []
        }
        let server = MockFactoryServer.live()
        let keys = Keys()
        server.on("postMessage") { _, req in
            let n = keys.lock.withLock { () -> Int in
                keys.all.append(req.value(forHTTPHeaderField: "Idempotency-Key") ?? "")
                return keys.all.count
            }
            return n == 1 ? .error(503, "busy") : .json(["messageId": "m-1", "status": "running"])
        }
        let (c, sleeps) = client(server)
        try await c.sendMessage(to: "s-1", text: "ship it")
        XCTAssertEqual(sleeps.all, [0.5])
        XCTAssertEqual(keys.all.count, 2)
        XCTAssertFalse(keys.all[0].isEmpty)
        XCTAssertEqual(keys.all[0], keys.all[1], "a retried write must reuse its key so Factory can deduplicate it")
    }
    func testRequestsWithoutAKeyAreNeverRepeated() async throws {
        let server = MockFactoryServer.live()
        server.inject([.status(503)], for: "interruptSession")
        let (c, sleeps) = client(server)
        _ = try? await c.interrupt("s-1")
        XCTAssertEqual(server.calls(to: "interruptSession").count, 1)
        XCTAssertEqual(sleeps.all, [])
    }
}
