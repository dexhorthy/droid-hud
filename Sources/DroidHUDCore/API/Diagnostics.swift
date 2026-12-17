import Foundation

/// One line of a connection health check, shared by `droidhud doctor` and the app's settings.
public struct DiagnosticCheck: Hashable, Sendable, Identifiable {
    public enum Status: String, Sendable { case ok, warn, fail }
    public var name: String
    public var status: Status
    public var detail: String
    /// The API error behind a failed check, so callers can tell a rejected key from an outage.
    public var error: APIError?
    public var id: String { name }

    public init(_ name: String, _ status: Status, _ detail: String, error: APIError? = nil) {
        self.name = name; self.status = status; self.detail = detail; self.error = error
    }
}

public enum Diagnostics {
    /// Runs read-only checks against the API. Each check is independent, so one failure
    /// doesn't hide the others.
    public static func run(client: FactoryClient, source: CredentialSource?, slowThreshold: TimeInterval = 2) async -> [DiagnosticCheck] {
        var checks: [DiagnosticCheck] = []
        if let source {
            let masked = CredentialResolver.mask(client.credentials.apiKey)
            checks.append(DiagnosticCheck("API key", .ok, "\(masked) from \(source.label)"))
        }
        checks.append(DiagnosticCheck("Endpoint", .ok, client.credentials.baseURL.absoluteString))

        func timed<T>(_ name: String, _ body: () async throws -> T, describe: (T) -> (DiagnosticCheck.Status, String)) async {
            let start = Date()
            do {
                let value = try await body()
                let ms = Date().timeIntervalSince(start)
                var (status, detail) = describe(value)
                if status == .ok && ms > slowThreshold { status = .warn; detail += " (slow)" }
                checks.append(DiagnosticCheck(name, status, "\(detail) · \(Int(ms * 1000)) ms"))
            } catch {
                let e = (error as? APIError) ?? .transport(String(describing: error))
                checks.append(DiagnosticCheck(name, .fail, e.description, error: e))
            }
        }

        await timed("Health", { try await client.health() }) { h in
            (h.isOK ? .ok : .fail, h.status + (h.region.map { " · \($0)" } ?? ""))
        }
        await timed("Identity", { try await client.whoami() }) { m in
            (.ok, m.userId + (m.isServiceAccount ? " (service account)" : "") + (m.orgId.map { " · org \($0)" } ?? ""))
        }
        await timed("Sessions", { try await client.listSessions(limit: 1) }) { page in
            (.ok, page.sessions.isEmpty ? "readable, none yet" : "readable")
        }
        await timed("Workstreams", { try await client.homeWorkstreams(limit: 50, maxPages: 1) }) { list in
            (.ok, "\(list.count) visible")
        }
        await timed("Computers", { try await client.computers() }) { list in
            (.ok, "\(list.count) visible")
        }
        await timed("Automations", { try await client.automations() }) { list in
            (.ok, "\(list.count) visible")
        }
        return checks
    }

    public static func overall(_ checks: [DiagnosticCheck]) -> DiagnosticCheck.Status {
        if checks.contains(where: { $0.status == .fail }) { return .fail }
        if checks.contains(where: { $0.status == .warn }) { return .warn }
        return .ok
    }
}
