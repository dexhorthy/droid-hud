import Foundation

/// Demo responses for the read-only endpoints behind `droidhud usage`, `readiness`, `wiki`,
/// `environments`, `computer` and `automation`, shaped like the live API.
enum DemoCoverage {
    static func respond(method: String, tail: [String], query: [String: String], now: Date,
                        computers: [Computer], automations: [Automation], runs: [String: [AutomationRun]]) -> (Int, Data)? {
        guard method == "GET" else { return nil }
        let enc = JSONEncoder()
        func ok<T: Encodable>(_ v: T) -> (Int, Data) { (200, (try? enc.encode(v)) ?? Data("{}".utf8)) }
        let ms = Double(now.epochMillis)
        let day = 86_400_000.0

        switch tail.first {
        case "computers":
            if tail.count == 2 && tail[1] == "providers" { return ok(ComputerProviderList(providers: ["e2b", "opencompute"])) }
            if tail.count == 3 && tail[1] == "name" { return computers.first { $0.name == tail[2] }.map(ok) ?? missing() }
            if tail.count == 2 { return computers.first { $0.id == tail[1] }.map(ok) ?? missing() }
        case "automations":
            if tail.count == 2 && tail[1] == "org-default-target" {
                return ok(AutomationDefaultTarget(available: true, needsSetup: false, serviceAccountName: "automations",
                                                  machineType: "dynamic", environmentName: "acme-default", serviceAccountRequired: true))
            }
            if tail.count == 2 {
                guard var a = automations.first(where: { $0.id == tail[1] }) else { return missing() }
                a.prompt = a.prompt ?? "Check the repository and report anything that needs attention."
                return ok(a)
            }
            if tail.count == 3 && tail[2] == "run-alerts" {
                guard automations.contains(where: { $0.id == tail[1] }) else { return missing() }
                let failed = (runs[tail[1]] ?? []).filter { $0.outcome == .failure }
                let alerts = failed.map {
                    AutomationRunAlert(runId: $0.id, failureReason: $0.failureReason ?? "agent_error", errorMessage: $0.errorMessage,
                                       startedAt: $0.startedAt, executionLocation: "remote", triggerSource: $0.triggerSource ?? "scheduled")
                }
                var events: [AutomationAlertEvent] = []
                if failed.count >= 2 {
                    events.append(AutomationAlertEvent(eventId: "ev-\(tail[1])", eventType: "degraded", occurredAt: ms - 3_600_000,
                                                       reason: "consecutive_failures", consecutiveFailureCount: failed.count))
                }
                return ok(AutomationRunAlerts(alerts: alerts, events: events, outages: [], pagination: Pagination(hasMore: false, nextCursor: nil)))
            }
        case "readiness-reports":
            let reports = [
                ReadinessReport(reportId: "rr-web", createdAt: ms - 2 * day, sourceSessionId: "demo-readiness-1",
                                repoUrl: "https://github.com/acme/web", report: .object(["level": .number(4)]), branch: "main"),
                ReadinessReport(reportId: "rr-api", createdAt: ms - 9 * day, sourceSessionId: "demo-readiness-2",
                                repoUrl: "https://github.com/acme/api", report: .object(["level": .number(3)]), branch: "main"),
                ReadinessReport(reportId: "rr-infra", createdAt: ms - 20 * day, sourceSessionId: "demo-readiness-3",
                                repoUrl: "https://github.com/acme/infra", report: .object(["level": .number(2)]), branch: "main"),
            ]
            if tail.count == 2 { return reports.first { $0.reportId == tail[1] }.map(ok) ?? missing() }
            let filtered = query["repoUrl"].map { url in reports.filter { $0.repoUrl == url } } ?? reports
            return ok(ReadinessReportList(reports: filtered, pagination: Pagination(hasMore: false, nextCursor: nil)))
        case "wiki":
            let tree = [WikiPageNode(pageId: "p1", title: "Overview", path: "overview", order: 0, children: [
                WikiPageNode(pageId: "p2", title: "Architecture", path: "overview/architecture", order: 0),
                WikiPageNode(pageId: "p3", title: "Data flow", path: "overview/data-flow", order: 1),
            ]), WikiPageNode(pageId: "p4", title: "API client", path: "api-client", order: 1)]
            var web = WikiRun(wikiRunId: "wiki-web", createdAt: ms - day, repoUrl: "https://github.com/acme/web",
                              commitHash: "9f2c1e7", branch: "main", pageCount: 4, pageTree: tree)
            web.videoOverview = WikiVideoOverview(status: "ready", durationSeconds: 94, playbackUrl: nil)
            let api = WikiRun(wikiRunId: "wiki-api", createdAt: ms - 6 * day, repoUrl: "https://github.com/acme/api",
                              commitHash: "41ab0d2", branch: "main", pageCount: 4, pageTree: tree)
            let all = [web, api]
            if tail.count == 1 { return ok(WikiRunList(wikiRuns: all)) }
            if tail.count >= 3 && tail[1] == "history" {
                // The demo sees a decoded path, so a repository URL arrives split on its slashes.
                let joined = tail.dropFirst(2).joined(separator: "/")
                let label = RepoURL.label(joined.removingPercentEncoding ?? joined)
                return ok(WikiRunList(wikiRuns: all.filter { $0.repoLabel == label }))
            }
            if tail.count == 2 { return all.first { $0.wikiRunId == tail[1] }.map(ok) ?? missing() }
        case "environments" where tail.count == 1:
            let build = { (status: String, reason: String?) in
                EnvironmentBuild(id: "b-\(status)", status: status, trigger: "scheduled", failureReason: reason, failureCategory: nil,
                                 createdAt: ms - 3_600_000, startedAt: ms - 3_500_000, finishedAt: status == "building" ? nil : ms - 3_000_000)
            }
            let envs = [
                FactoryEnvironment(id: "env-default", name: "acme-default", scope: "organization", status: "ready", isDefault: true,
                                   latestBuild: build("succeeded", nil), createdAt: ms - 40 * day, updatedAt: ms - day),
                FactoryEnvironment(id: "env-gpu", name: "ml-gpu", scope: "organization", status: "building",
                                   latestBuild: build("building", nil), createdAt: ms - 10 * day, updatedAt: ms - 600_000),
                FactoryEnvironment(id: "env-legacy", name: "legacy-php", scope: "user", status: "failed",
                                   latestBuild: build("failed", "composer install exited with 1"), createdAt: ms - 90 * day, updatedAt: ms - 2 * day),
            ]
            return ok(EnvironmentList(environments: envs, defaultEnvironmentId: "env-default", hiddenOrganizationEnvironmentCount: 0))
        case "analytics" where tail.count == 2 && tail[1] == "tokens":
            let days = (0..<7).map { d -> TokenAnalyticsDay in
                let date = String(ISO8601DateFormatter().string(from: now.addingTimeInterval(Double(d - 6) * 86_400)).prefix(10))
                let billable = Double(2_000_000 + (d * 7_919 % 11) * 450_000)
                return TokenAnalyticsDay(date: date, groupKey: nil, billableTokens: billable, inputTokens: billable * 3,
                                         outputTokens: billable / 4, cacheReadTokens: billable * 9, cacheWriteTokens: billable / 2, byModel: nil)
            }
            // The real API lists the newest day first.
            return ok(TokenAnalytics(data: days.reversed()))
        default: break
        }
        return nil
    }

    static func billing(now: Date) -> BillingLimits {
        let iso = ISO8601DateFormatter()
        func w(_ used: Double, _ hours: Double) -> UsageWindow {
            UsageWindow(usedPercent: used, windowEnd: iso.string(from: now.addingTimeInterval(hours * 3600)), secondsRemaining: hours * 3600)
        }
        return BillingLimits(usesTokenRateLimitsBilling: true, hasActiveSubscription: true, overagePreference: "extraUsage",
                             limits: UsageLimits(standard: UsageWindows(fiveHour: w(38, 2.5), weekly: w(61, 70), monthly: w(44, 300)),
                                                 core: UsageWindows(fiveHour: w(12, 2.5), weekly: w(20, 70), monthly: w(9, 300))))
    }

    private static func missing() -> (Int, Data) { (404, Data(#"{"message":"Not found"}"#.utf8)) }
}
