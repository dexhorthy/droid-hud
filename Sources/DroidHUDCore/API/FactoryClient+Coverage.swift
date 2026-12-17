import Foundation

// Read-only coverage of documented endpoints beyond the core HUD loop. Every method
// here is a GET listed in Factory's OpenAPI spec; RequestContractTests checks each one.
extension FactoryClient {
    // MARK: Computers

    public func computer(_ id: String) async throws -> Computer {
        try await get("api/v0/computers/\(Self.segment(id))")
    }

    public func computer(named name: String) async throws -> Computer {
        try await get("api/v0/computers/name/\(Self.segment(name))")
    }

    public func computerProviders() async throws -> [String] {
        let list: ComputerProviderList = try await get("api/v0/computers/providers")
        return list.providers
    }

    // MARK: Automations

    public func automation(_ id: String) async throws -> Automation {
        try await get("api/v0/automations/\(Self.segment(id))")
    }

    public func automationRunAlerts(_ id: String, limit: Int = 20, cursor: String? = nil) async throws -> AutomationRunAlerts {
        try await get("api/v0/automations/\(Self.segment(id))/run-alerts", query: ["limit": String(limit), "cursor": cursor])
    }

    public func automationDefaultTarget() async throws -> AutomationDefaultTarget {
        try await get("api/v0/automations/org-default-target")
    }

    // MARK: Readiness reports

    public func readinessReports(limit: Int = 20, cursor: String? = nil, repoUrl: String? = nil,
                                 createdAfter: Date? = nil) async throws -> ReadinessReportList {
        try await get("api/v0/readiness-reports", query: [
            "limit": String(limit), "cursor": cursor, "repoUrl": repoUrl,
            "createdAfter": createdAfter.map { String($0.epochMillis) },
        ])
    }

    /// Follows pagination up to `max` reports, stopping if the server repeats a cursor.
    public func allReadinessReports(max: Int = 100, repoUrl: String? = nil) async throws -> [ReadinessReport] {
        var out: [ReadinessReport] = []
        var cursor: String?
        var seen = Set<String>()
        repeat {
            let page = try await readinessReports(limit: min(50, max - out.count), cursor: cursor, repoUrl: repoUrl)
            out.append(contentsOf: page.reports)
            cursor = (page.pagination?.hasMore ?? false) ? page.pagination?.nextCursor : nil
            if let c = cursor, !seen.insert(c).inserted { break }
            if page.reports.isEmpty { break }
        } while cursor != nil && out.count < max
        return Array(out.prefix(max))
    }

    public func readinessReport(_ id: String) async throws -> ReadinessReport {
        try await get("api/v0/readiness-reports/\(Self.segment(id))")
    }

    // MARK: Wiki

    public func wikiRuns() async throws -> [WikiRun] {
        let list: WikiRunList = try await get("api/v0/wiki")
        return list.wikiRuns
    }

    public func wikiRun(_ id: String) async throws -> WikiRun {
        try await get("api/v0/wiki/\(Self.segment(id))")
    }

    /// Wiki runs for one repository. The repository URL is a single path segment, so its
    /// slashes are percent-encoded.
    public func wikiHistory(repoUrl: String) async throws -> [WikiRun] {
        let list: WikiRunList = try await get("api/v0/wiki/history/\(Self.segment(repoUrl))")
        return list.wikiRuns
    }

    // MARK: Environments and usage

    public func environments() async throws -> EnvironmentList {
        try await get("api/v0/environments")
    }

    /// Daily token usage between two calendar days (inclusive), `YYYY-MM-DD` in UTC.
    public func tokenAnalytics(from start: Date, to end: Date, groupBy: String? = nil) async throws -> TokenAnalytics {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return try await get("api/v1/analytics/tokens", query: [
            "startDate": f.string(from: start), "endDate": f.string(from: end), "group_by": groupBy,
        ])
    }
}
