import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum APIError: Error, Equatable, Sendable, CustomStringConvertible {
    case missingAPIKey
    case unauthorized
    case forbidden(String)
    case notFound(String)
    case rateLimited(retryAfter: TimeInterval?)
    case server(status: Int, message: String)
    case transport(String)
    case decoding(String)

    public var isRetryable: Bool {
        switch self {
        case .rateLimited, .transport: return true
        case .server(let status, _): return status >= 500
        default: return false
        }
    }

    /// True when retrying cannot help until the user changes the key.
    public var isAuthProblem: Bool {
        switch self {
        case .missingAPIKey, .unauthorized: return true
        default: return false
        }
    }

    public var description: String {
        switch self {
        case .missingAPIKey: return "No Factory API key configured"
        case .unauthorized: return "The API key was rejected (401)"
        case .forbidden(let m): return "Forbidden: \(m)"
        case .notFound(let m): return "Not found: \(m)"
        case .rateLimited(let r): return "Rate limited" + (r.map { ", retry in \(Int($0))s" } ?? "")
        case .server(let s, let m): return "Server error \(s): \(m)"
        case .transport(let m): return "Network: \(m)"
        case .decoding(let m): return "Unexpected response: \(m)"
        }
    }
}

/// Sends HTTP requests. Swappable so tests and demo mode never touch the network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // The completion-handler API is used because it behaves the same on Darwin and Linux.
        try await withCheckedThrowingContinuation { cont in
            let task = session.dataTask(with: request) { data, response, error in
                if let error { cont.resume(throwing: APIError.transport(error.localizedDescription)); return }
                guard let http = response as? HTTPURLResponse else {
                    cont.resume(throwing: APIError.transport("No HTTP response")); return
                }
                cont.resume(returning: (data ?? Data(), http))
            }
            task.resume()
        }
    }
}

public struct APICredentials: Sendable, Hashable {
    public var apiKey: String
    public var baseURL: URL
    public var orgId: String?

    public static let defaultBaseURL = URL(string: "https://api.factory.ai")!

    public init(apiKey: String, baseURL: URL = APICredentials.defaultBaseURL, orgId: String? = nil) {
        self.apiKey = apiKey; self.baseURL = baseURL; self.orgId = orgId
    }
}

/// How a `FactoryClient` retries a failed request on its own. The HUD's poll loop has its own
/// backoff, so the default is no retries; one-shot commands (the CLI) use `.oneShot` so a
/// single 429 or 503 doesn't fail the whole command.
public struct RetryPolicy: Sendable, Equatable {
    public var maxRetries: Int
    /// A `Retry-After` longer than this is not waited out; the error is returned instead.
    public var maxWait: TimeInterval
    /// First backoff for errors without `Retry-After`; doubles on each retry.
    public var baseDelay: TimeInterval

    public init(maxRetries: Int, maxWait: TimeInterval, baseDelay: TimeInterval) {
        self.maxRetries = maxRetries; self.maxWait = maxWait; self.baseDelay = baseDelay
    }

    public static let none = RetryPolicy(maxRetries: 0, maxWait: 0, baseDelay: 0)
    public static let oneShot = RetryPolicy(maxRetries: 2, maxWait: 10, baseDelay: 0.5)

    /// Seconds to wait before retry number `attempt + 1`, or nil when this error shouldn't be retried.
    public func delay(for error: APIError, attempt: Int) -> TimeInterval? {
        guard error.isRetryable else { return nil }
        if case .server(let status, _) = error, status == 501 || status == 505 { return nil }
        let backoff = baseDelay * pow(2, Double(attempt))
        if case .rateLimited(let after) = error, let after {
            return after <= maxWait ? max(after, backoff) : nil
        }
        return min(backoff, maxWait)
    }
}

/// Typed client for the Factory public API (`/api/v0`).
public final class FactoryClient: @unchecked Sendable {
    public let credentials: APICredentials
    let transport: HTTPTransport
    public var userAgent = "DroidHUD/1.0"
    /// Tracks the server's clock from response `Date` headers.
    public let serverClock = ServerClock()
    /// Set before the client is shared; see `RetryPolicy`.
    public var retryPolicy: RetryPolicy = .none
    var sleeper: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }

    public init(credentials: APICredentials, transport: HTTPTransport = URLSessionTransport()) {
        self.credentials = credentials
        self.transport = transport
    }

    static let decoder = JSONDecoder()
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    // MARK: Request plumbing

    func makeRequest(_ method: String, _ path: String, query: [String: String?] = [:], body: Data? = nil,
                     headers: [String: String] = [:]) throws -> URLRequest {
        guard !credentials.apiKey.isEmpty else { throw APIError.missingAPIKey }
        // Built from the percent-encoded path so a segment escaped with `segment(_:)` is sent as is.
        var comps = URLComponents(url: credentials.baseURL, resolvingAgainstBaseURL: false)!
        var basePath = comps.percentEncodedPath
        if basePath.hasSuffix("/") { basePath.removeLast() }
        comps.percentEncodedPath = basePath + "/" + (path.addingPercentEncoding(withAllowedCharacters: Self.pathAllowed) ?? path)
        let items = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }.sorted { $0.name < $1.name }
        if !items.isEmpty { comps.queryItems = items }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("Bearer \(credentials.apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let org = credentials.orgId, !org.isEmpty { req.setValue(org, forHTTPHeaderField: "X-Factory-Org-Id") }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return req
    }

    static let pathAllowed = CharacterSet.urlPathAllowed.union(CharacterSet(charactersIn: "%"))

    /// Escapes an identifier for use as one path segment, so an id can never add segments,
    /// a query or a fragment.
    public static func segment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? value
    }

    func perform<T: Decodable>(_ req: URLRequest, as: T.Type = T.self) async throws -> T {
        let data = try await performWithRetry(req)
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding("\(req.url?.path ?? ""): \(error)")
        }
    }

    private func performWithRetry(_ req: URLRequest) async throws -> Data {
        // Only requests that are safe to repeat: GETs, and POSTs carrying an Idempotency-Key.
        let repeatable = req.httpMethod == "GET" || req.value(forHTTPHeaderField: "Idempotency-Key") != nil
        var attempt = 0
        while true {
            do {
                let (data, response) = try await transport.send(req)
                serverClock.record(response)
                try Self.check(response, data: data, path: req.url?.path ?? "")
                return data
            } catch let error as APIError {
                guard repeatable, attempt < retryPolicy.maxRetries,
                      let wait = retryPolicy.delay(for: error, attempt: attempt) else { throw error }
                attempt += 1
                try await sleeper(wait)
            }
        }
    }

    static func check(_ response: HTTPURLResponse, data: Data, path: String) throws {
        let status = response.statusCode
        guard !(200..<300).contains(status) else { return }
        let message = Self.errorMessage(from: data)
        switch status {
        case 401: throw APIError.unauthorized
        case 403: throw APIError.forbidden(message.isEmpty ? path : message)
        case 404: throw APIError.notFound(path)
        case 429:
            throw APIError.rateLimited(retryAfter: retryAfter(response))
        default: throw APIError.server(status: status, message: message)
        }
    }

    /// `Retry-After` in seconds, from either form RFC 9110 allows: a number of seconds or an
    /// HTTP date. A date is measured against the response's own `Date` header when present,
    /// so a skewed local clock doesn't stretch or skip the wait.
    static func retryAfter(_ response: HTTPURLResponse, now: Date = Date()) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces),
              !raw.isEmpty else { return nil }
        if let seconds = TimeInterval(raw) { return seconds.isFinite ? max(0, seconds) : nil }
        guard let date = ServerClock.parseHTTPDate(raw) else { return nil }
        let reference = response.value(forHTTPHeaderField: "Date").flatMap(ServerClock.parseHTTPDate) ?? now
        return max(0, date.timeIntervalSince(reference))
    }

    static func errorMessage(from data: Data) -> String {
        if let obj = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
            for key in ["message", "error", "detail"] {
                if let s = obj[key]?.stringValue { return s }
                if let s = obj[key]?["message"]?.stringValue { return s }
            }
        }
        return String(decoding: data.prefix(200), as: UTF8.self)
    }

    public func get<T: Decodable>(_ path: String, query: [String: String?] = [:], as: T.Type = T.self) async throws -> T {
        try await perform(try makeRequest("GET", path, query: query))
    }

    public func post<B: Encodable, T: Decodable>(_ path: String, body: B, idempotent: Bool = false, as: T.Type = T.self) async throws -> T {
        let data = try Self.encoder.encode(body)
        var headers: [String: String] = [:]
        if idempotent { headers["Idempotency-Key"] = UUID().uuidString }
        return try await perform(try makeRequest("POST", path, body: data, headers: headers))
    }

    // MARK: Sessions

    public func listSessions(limit: Int = 50, cursor: String? = nil, excludeSubagents: Bool = true,
                             computerId: String? = nil, updatedAfter: Date? = nil) async throws -> SessionList {
        try await get("api/v0/sessions", query: [
            "limit": String(limit),
            "cursor": cursor,
            "excludeSubagents": excludeSubagents ? "true" : "false",
            "computerId": computerId,
            "updatedAfter": updatedAfter.map { String($0.epochMillis) },
        ])
    }

    /// Follows pagination until `maxSessions` sessions are collected or the list ends.
    public func allSessions(maxSessions: Int = 200, pageSize: Int = 50, excludeSubagents: Bool = true,
                            updatedAfter: Date? = nil) async throws -> [Session] {
        var out: [Session] = []
        var cursor: String?
        var seenCursors = Set<String>()
        repeat {
            let page = try await listSessions(limit: min(pageSize, maxSessions - out.count), cursor: cursor,
                                              excludeSubagents: excludeSubagents, updatedAfter: updatedAfter)
            out.append(contentsOf: page.sessions)
            cursor = (page.pagination?.hasMore ?? false) ? page.pagination?.nextCursor : nil
            if let c = cursor, !seenCursors.insert(c).inserted { break }
            // An empty page that still claims more would otherwise loop forever.
            if page.sessions.isEmpty { break }
        } while cursor != nil && out.count < maxSessions
        return out
    }

    public func session(_ id: String) async throws -> Session {
        try await get("api/v0/sessions/\(Self.segment(id))")
    }

    public func children(of id: String, includeArchived: Bool = false) async throws -> [Session] {
        let list: ChildSessionList = try await get("api/v0/sessions/\(Self.segment(id))/children", query: [
            "includeAttention": "true", "includeUsage": "true", "includePresence": "true",
            "includeArchived": includeArchived ? "true" : nil,
        ])
        return list.sessions
    }

    public func messages(of id: String, limit: Int = 20, cursor: String? = nil, role: String? = nil) async throws -> MessageList {
        try await get("api/v0/sessions/\(Self.segment(id))/messages", query: ["limit": String(limit), "cursor": cursor, "role": role])
    }

    @discardableResult
    public func sendMessage(to id: String, text: String) async throws -> PostMessageResponse {
        try await post("api/v0/sessions/\(Self.segment(id))/messages", body: PostMessageRequest(text: text), idempotent: true)
    }

    @discardableResult
    public func interrupt(_ id: String) async throws -> InterruptResponse {
        // The spec defines no request body for interrupt.
        try await perform(try makeRequest("POST", "api/v0/sessions/\(Self.segment(id))/interrupt"))
    }

    public func elicitations(of id: String) async throws -> [Elicitation] {
        let list: ElicitationList = try await get("api/v0/sessions/\(Self.segment(id))/elicitations")
        return list.elicitations
    }

    @discardableResult
    public func answer(session id: String, requestId: String, with answer: ElicitationAnswer) async throws -> ElicitationAnswerResponse {
        try await post("api/v0/sessions/\(Self.segment(id))/elicitations/\(Self.segment(requestId))", body: answer, idempotent: true)
    }

    public func search(_ query: String, limit: Int = 20, updatedAfter: Date? = nil) async throws -> [SearchSessionResult] {
        let res: SearchResponse = try await post("api/v0/sessions/search",
                                                 body: SearchRequest(query: query, limit: limit, updatedAfter: updatedAfter?.epochMillis))
        return res.sessions
    }

    // MARK: Workstreams

    public func homeWorkstreams(limit: Int = 50, maxPages: Int = 4) async throws -> [WorkstreamSummary] {
        var out: [WorkstreamSummary] = []
        var cursor: String?
        var seenCursors = Set<String>()
        var pages = 0
        repeat {
            let page: WorkstreamHomeList = try await get("api/v0/sessions/workstreams/home",
                                                         query: ["limit": String(limit), "cursor": cursor])
            out.append(contentsOf: page.workstreams)
            cursor = (page.pagination?.hasMore ?? false) ? page.pagination?.nextCursor : nil
            if let c = cursor, !seenCursors.insert(c).inserted { break }
            if page.workstreams.isEmpty { break }
            pages += 1
        } while cursor != nil && pages < maxPages
        return out
    }

    public func workstreamSessions(limit: Int = 50) async throws -> [Session] {
        let list: SessionList = try await get("api/v0/sessions/workstreams", query: ["limit": String(limit)])
        return list.sessions
    }

    // MARK: Fleet

    public func computers() async throws -> [Computer] {
        let list: ComputerList = try await get("api/v0/computers")
        return list.computers
    }

    public func computerMetrics(_ id: String, since: Date? = nil) async throws -> [ComputerMetricSample] {
        // The spec documents `start` as an ISO 8601 date-time.
        try await get("api/v0/computers/\(Self.segment(id))/metrics", query: ["start": since.map { Self.iso8601($0) }])
    }

    public func automations() async throws -> [Automation] {
        let list: AutomationList = try await get("api/v0/automations")
        return list.automations
    }

    public func automationRuns(_ id: String, limit: Int = 10) async throws -> [AutomationRun] {
        let list: AutomationRunList = try await get("api/v0/automations/\(Self.segment(id))/runs", query: ["limit": String(limit)])
        return list.runs
    }

    public func automationRunStats(windowDays: Int = 7) async throws -> AutomationRunStats {
        try await get("api/v0/automations/run-stats", query: ["windowDays": String(windowDays)])
    }

    static func iso8601(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    // MARK: Account

    public func whoami() async throws -> Whoami { try await get("api/cli/whoami") }
    public func health() async throws -> HealthStatus { try await get("api/health") }
    public func billingLimits() async throws -> BillingLimits { try await get("api/billing/limits") }
}
