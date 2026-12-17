import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

final class WorkspaceOverviewTests: XCTestCase {
    func testLiveFixturesLoadEveryPartAndExplainForbiddenAnalytics() async throws {
        let server = MockFactoryServer.live()
        let overview = await WorkspaceLoader(client: server.client()).load()

        let usage = try XCTUnwrap(overview.usage.value)
        XCTAssertEqual(usage.limits.hasActiveSubscription, true)
        XCTAssertNil(usage.limits.limits, "the live service account has no rolling windows")
        XCTAssertTrue(usage.tokens.isForbidden)
        XCTAssertEqual(usage.tokensNote, "Token analytics need an org admin's personal API key; this key can't read them.")

        XCTAssertEqual(overview.readiness.value?.count, 0)
        XCTAssertEqual(overview.wikis.value?.count, 0)
        let envs = try XCTUnwrap(overview.environments.value)
        XCTAssertEqual(envs.environments.count, 4)
        XCTAssertEqual(envs.environments.first?.id, "00000000-0000-4000-8000-000000000007", "default environment first")
        XCTAssertEqual(envs.environments.dropFirst().map(\.name), ["name-12", "name-15", "name-9"])
        XCTAssertNil(envs.hiddenNote)

        for op in ["getBillingTokenLimits", "getAnalyticsTokens", "listReadinessReports", "listWikiRuns", "listEnvironments"] {
            XCTAssertEqual(server.calls(to: op).count, 1, op)
        }
        XCTAssertEqual(server.violations, [])
    }

    func testOneForbiddenEndpointDoesNotSinkTheOthers() async throws {
        let server = MockFactoryServer.live()
        server.inject([.status(403)], for: "listEnvironments")
        server.inject([.status(404)], for: "getBillingTokenLimits")
        let overview = await WorkspaceLoader(client: server.client()).load()

        XCTAssertTrue(overview.environments.isForbidden)
        XCTAssertEqual(overview.environments.errorMessage(resource: "environments"), "This key can't read environments.")
        if case .failed(.notFound) = overview.usage {} else { XCTFail("usage should fail with 404: \(overview.usage)") }
        XCTAssertNotNil(overview.usage.errorMessage(resource: "usage"))
        XCTAssertFalse(overview.usage.isForbidden)
        XCTAssertNotNil(overview.readiness.value)
        XCTAssertNotNil(overview.wikis.value)
        XCTAssertNil(overview.wikis.errorMessage(resource: "wikis"))
    }

    func testPartsAreFetchedInParallel() async {
        let server = MockFactoryServer.live()
        final class Gauge: @unchecked Sendable {
            let lock = NSLock()
            var inFlight = 0, peak = 0
            func enter() { lock.withLock { inFlight += 1; peak = max(peak, inFlight) } }
            func leave() { lock.withLock { inFlight -= 1 } }
        }
        let gauge = Gauge()
        let slow: MockFactoryServer.Handler = { _, _ in
            gauge.enter()
            Thread.sleep(forTimeInterval: 0.2)
            gauge.leave()
            return .json(["wikiRuns": [], "reports": [], "environments": []])
        }
        for op in ["listReadinessReports", "listWikiRuns", "listEnvironments"] { server.on(op, slow) }
        let overview = await WorkspaceLoader(client: server.client()).load()
        XCTAssertNotNil(overview.environments.value)
        XCTAssertGreaterThanOrEqual(gauge.lock.withLock { gauge.peak }, 2, "requests should overlap")
    }

    func testDemoModeAnswersEveryPart() async throws {
        let now = Date()
        let overview = await WorkspaceLoader(client: DemoTransport.client()).load(now: now)

        let usage = try XCTUnwrap(overview.usage.value)
        let limits = try XCTUnwrap(usage.limits.limits)
        XCTAssertEqual(limits.standard.weekly.usedPercent, 61)
        XCTAssertNotNil(usage.tokens.value)
        XCTAssertNil(usage.tokensNote)

        let reports = try XCTUnwrap(overview.readiness.value)
        XCTAssertEqual(reports.map(\.repoLabel), ["acme/web", "acme/api", "acme/infra"])
        XCTAssertEqual(reports.first?.level, "4")

        let wikis = try XCTUnwrap(overview.wikis.value)
        XCTAssertEqual(wikis.map(\.repoLabel), ["acme/web", "acme/api"])
        XCTAssertEqual(wikis.first.map(WorkspaceOverview.topPages)?.map(\.title), ["Overview", "API client"])

        let envs = try XCTUnwrap(overview.environments.value)
        XCTAssertEqual(envs.environments.map(\.name), ["acme-default", "legacy-php", "ml-gpu"])
        XCTAssertTrue(envs.isDefault(envs.environments[0]))
        let legacy = envs.environments[1]
        XCTAssertEqual(WorkspaceOverview.health(legacy), .failed)
        XCTAssertEqual(WorkspaceOverview.failureReason(legacy), "composer install exited with 1")
        XCTAssertEqual(WorkspaceOverview.health(envs.environments[2]), .building)
        XCTAssertNotNil(WorkspaceOverview.latestBuildDate(legacy))
    }

    func testLatestReportPerRepoNewestFirst() {
        let reports = [
            ReadinessReport(reportId: "old-web", createdAt: 1_000, sourceSessionId: "s1", repoUrl: "https://github.com/acme/web"),
            ReadinessReport(reportId: "api", createdAt: 2_000, sourceSessionId: "s2", repoUrl: "https://github.com/acme/api"),
            ReadinessReport(reportId: "new-web", createdAt: 3_000, sourceSessionId: "s3", repoUrl: "git@github.com:acme/web.git"),
            ReadinessReport(reportId: "loose-1", createdAt: 500, sourceSessionId: "s4"),
            ReadinessReport(reportId: "loose-2", createdAt: 600, sourceSessionId: "s5"),
        ]
        XCTAssertEqual(WorkspaceOverview.latestPerRepo(reports).map(\.reportId), ["new-web", "api", "loose-2", "loose-1"])
        XCTAssertEqual(WorkspaceOverview.latestPerRepo([]).count, 0)
    }

    func testWikisSortNewestFirst() {
        let runs = [
            WikiRun(wikiRunId: "a", createdAt: 1, repoUrl: "https://github.com/acme/a", commitHash: "1", branch: "main", pageCount: 1),
            WikiRun(wikiRunId: "b", createdAt: 3, repoUrl: "https://github.com/acme/b", commitHash: "2", branch: "main", pageCount: 2),
            WikiRun(wikiRunId: "c", createdAt: 2, repoUrl: "https://github.com/acme/c", commitHash: "3", branch: "main", pageCount: 3),
        ]
        XCTAssertEqual(WorkspaceOverview.sortedWikis(runs).map(\.wikiRunId), ["b", "c", "a"])
    }

    func testMeterBandsAndResetText() {
        XCTAssertEqual(UsageMeter.band(0.69), .normal)
        XCTAssertEqual(UsageMeter.band(0.7), .warning)
        XCTAssertEqual(UsageMeter.band(0.899), .warning)
        XCTAssertEqual(UsageMeter.band(0.9), .critical)
        XCTAssertEqual(UsageMeter.fraction(UsageWindow(usedPercent: 120)), 1)
        XCTAssertEqual(UsageMeter.fraction(UsageWindow(usedPercent: -5)), 0)
        XCTAssertEqual(UsageMeter.band(UsageWindow(usedPercent: 95)), .critical)
        XCTAssertEqual(UsageMeter.percentText(UsageWindow(usedPercent: 61.4)), "61%")

        let now = Date(timeIntervalSince1970: 1_797_480_000)
        XCTAssertEqual(UsageMeter.resetsIn(UsageWindow(usedPercent: 10, secondsRemaining: 9_000), now: now), "resets in 2h 30m")
        XCTAssertEqual(UsageMeter.resetsIn(UsageWindow(usedPercent: 10, secondsRemaining: 9_000), now: now,
                                           fetchedAt: now.addingTimeInterval(-1_800)), "resets in 2h 00m")
        let end = ISO8601DateFormatter().string(from: now.addingTimeInterval(3 * 86_400 + 3_600))
        XCTAssertEqual(UsageMeter.resetsIn(UsageWindow(usedPercent: 10, windowEnd: end), now: now), "resets in 3d 1h")
        XCTAssertEqual(UsageMeter.resetsIn(UsageWindow(usedPercent: 10, windowEnd: "2026-12-17T05:10:32.427Z"),
                                           now: Date(timeIntervalSince1970: 1_797_480_000 + 10 * 86_400)), "resetting now")
        XCTAssertNil(UsageMeter.resetsIn(UsageWindow(usedPercent: 0, secondsRemaining: 60, unlimited: true), now: now))
        XCTAssertEqual(UsageMeter.percentText(UsageWindow(usedPercent: 0, unlimited: true)), "unlimited")
        XCTAssertNil(UsageMeter.resetsIn(UsageWindow(usedPercent: 10), now: now))
    }

    func testHiddenEnvironmentNote() {
        let one = WorkspaceEnvironments(EnvironmentList(environments: [], defaultEnvironmentId: nil, hiddenOrganizationEnvironmentCount: 1))
        XCTAssertEqual(one.hiddenNote, "1 more organization environment is hidden from this key.")
        let three = WorkspaceEnvironments(EnvironmentList(environments: [], defaultEnvironmentId: nil, hiddenOrganizationEnvironmentCount: 3))
        XCTAssertEqual(three.hiddenNote, "3 more organization environments are hidden from this key.")
    }
}
