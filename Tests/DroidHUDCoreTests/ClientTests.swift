import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

/// Records requests and replies from a handler.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    let lock = NSLock()
    var requests: [URLRequest] = []
    let handler: @Sendable (URLRequest) -> (Int, String, [String: String])

    init(handler: @escaping @Sendable (URLRequest) -> (Int, String, [String: String])) { self.handler = handler }

    func record(_ request: URLRequest) {
        lock.lock(); defer { lock.unlock() }
        requests.append(request)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        record(request)
        let (status, body, headers) = handler(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
}

func session(_ id: String, _ status: String = "idle", updated: Int64 = 2) -> String {
    #"{"sessionId":"\#(id)","status":"\#(status)","createdAt":1,"updatedAt":\#(updated)}"#
}

final class ClientTests: XCTestCase {
    func client(_ t: MockTransport, org: String? = nil) -> FactoryClient {
        FactoryClient(credentials: APICredentials(apiKey: "test-key-123", baseURL: URL(string: "https://api.example.com")!, orgId: org), transport: t)
    }

    func testRequestHasAuthHeadersAndQuery() async throws {
        let t = MockTransport { _ in (200, #"{"sessions":[],"pagination":{"hasMore":false,"nextCursor":null}}"#, [:]) }
        _ = try await client(t, org: "org1").listSessions(limit: 7, excludeSubagents: true)
        let req = try XCTUnwrap(t.requests.first)
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer test-key-123")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Factory-Org-Id"), "org1")
        XCTAssertEqual(req.url?.path, "/api/v0/sessions")
        let q = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertTrue(q.contains(URLQueryItem(name: "limit", value: "7")))
        XCTAssertTrue(q.contains(URLQueryItem(name: "excludeSubagents", value: "true")))
        XCTAssertFalse(q.contains { $0.name == "cursor" })
    }

    func testPaginationFollowsCursorAndStopsOnRepeat() async throws {
        let t = MockTransport { req in
            let cursor = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)!.queryItems?.first { $0.name == "cursor" }?.value
            switch cursor {
            case nil: return (200, #"{"sessions":[\#(session("a")),\#(session("b"))],"pagination":{"hasMore":true,"nextCursor":"c1"}}"#, [:])
            case "c1"?: return (200, #"{"sessions":[\#(session("c"))],"pagination":{"hasMore":true,"nextCursor":"c1"}}"#, [:])
            default: return (500, "", [:])
            }
        }
        let all = try await client(t).allSessions(maxSessions: 100)
        XCTAssertEqual(all.map(\.sessionId), ["a", "b", "c"])
        XCTAssertEqual(t.requests.count, 2)
    }

    func testPaginationRespectsMax() async throws {
        let t = MockTransport { _ in (200, #"{"sessions":[\#(session("a")),\#(session("b"))],"pagination":{"hasMore":true,"nextCursor":"next"}}"#, [:]) }
        let all = try await client(t).allSessions(maxSessions: 2)
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(t.requests.count, 1)
    }

    func testErrorMapping() async {
        func run(_ status: Int, _ body: String = "{}", headers: [String: String] = [:]) async -> APIError? {
            let t = MockTransport { _ in (status, body, headers) }
            do { _ = try await client(t).whoami(); return nil } catch { return error as? APIError }
        }
        let e401 = await run(401)
        XCTAssertEqual(e401, .unauthorized)
        XCTAssertTrue(e401!.isAuthProblem)
        let e429 = await run(429, headers: ["Retry-After": "12"])
        XCTAssertEqual(e429, .rateLimited(retryAfter: 12))
        XCTAssertTrue(e429!.isRetryable)
        let e403 = await run(403, #"{"message":"nope"}"#)
        XCTAssertEqual(e403, .forbidden("nope"))
        let e503 = await run(503, #"{"error":{"message":"down"}}"#)
        XCTAssertEqual(e503, .server(status: 503, message: "down"))
        XCTAssertTrue(e503!.isRetryable)
        let bad = await run(200, "not json")
        if case .decoding? = bad {} else { XCTFail("expected decoding error, got \(String(describing: bad))") }
    }

    func testMissingKeyFailsFast() async {
        let t = MockTransport { _ in (200, "{}", [:]) }
        let c = FactoryClient(credentials: APICredentials(apiKey: ""), transport: t)
        do { _ = try await c.health(); XCTFail() } catch { XCTAssertEqual(error as? APIError, .missingAPIKey) }
        XCTAssertTrue(t.requests.isEmpty)
    }

    func testPostMessageBodyAndIdempotency() async throws {
        let t = MockTransport { _ in (200, #"{"messageId":"m1","status":"running"}"#, [:]) }
        let res = try await client(t).sendMessage(to: "s1", text: "ship it")
        XCTAssertEqual(res.status, .running)
        let req = try XCTUnwrap(t.requests.first)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url?.path, "/api/v0/sessions/s1/messages")
        XCTAssertNotNil(req.value(forHTTPHeaderField: "Idempotency-Key"))
        XCTAssertEqual(String(decoding: req.httpBody ?? Data(), as: UTF8.self), #"{"text":"ship it"}"#)
    }

    func testSearch() async throws {
        let t = MockTransport { _ in (200, #"{"sessions":[{"sessionId":"s1","updatedAt":5,"hits":[{"messageId":"m","snippet":"hello"}]}]}"#, [:]) }
        let hits = try await client(t).search("hello", limit: 3)
        XCTAssertEqual(hits.first?.hits.first?.snippet, "hello")
        let body = String(decoding: t.requests[0].httpBody!, as: UTF8.self)
        XCTAssertTrue(body.contains(#""query":"hello""#))
    }
}
