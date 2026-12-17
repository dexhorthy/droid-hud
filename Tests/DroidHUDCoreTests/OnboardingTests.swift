import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import DroidHUDCore

final class OnboardingTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    // MARK: Flow

    func testFlowWalksEveryStepWhenKeyAndConnectionAreGood() {
        var flow = OnboardingFlow()
        XCTAssertTrue(flow.isFirst)
        XCTAssertEqual(flow.primaryLabel, "Get started")
        XCTAssertTrue(flow.advance())
        XCTAssertEqual(flow.step, .apiKey)
        XCTAssertFalse(flow.advance(), "no key yet")
        flow.keyChanged(hasKey: true)
        XCTAssertTrue(flow.advance())
        XCTAssertEqual(flow.step, .connection)
        XCTAssertFalse(flow.advance(), "untested")
        flow.verdict = ConnectionVerdict.from(okChecks())
        XCTAssertEqual(flow.primaryLabel, "Continue")
        XCTAssertTrue(flow.advance())
        XCTAssertEqual(flow.step, .theme)
        XCTAssertTrue(flow.advance())
        XCTAssertTrue(flow.isLast)
        XCTAssertEqual(flow.primaryLabel, "Finish")
        XCTAssertFalse(flow.advance(), "last step")
        XCTAssertTrue(flow.back())
        XCTAssertEqual(flow.step, .theme)
    }

    func testRejectedKeyBlocksTheConnectionStepButOfflineDoesNot() {
        var flow = OnboardingFlow(step: .connection, hasKey: true)
        flow.verdict = ConnectionVerdict.from(failing(.unauthorized))
        XCTAssertFalse(flow.canAdvance)
        flow.verdict = ConnectionVerdict.from(failing(.transport("The Internet connection appears to be offline.")))
        XCTAssertTrue(flow.canAdvance)
        XCTAssertEqual(flow.primaryLabel, "Continue anyway")
    }

    func testChangingTheKeyClearsTheOldVerdict() {
        var flow = OnboardingFlow(step: .connection, hasKey: true, verdict: ConnectionVerdict.from(okChecks()))
        flow.keyChanged(hasKey: true)
        XCTAssertNil(flow.verdict)
        XCTAssertFalse(flow.canAdvance)
    }

    func testGoToNeverSkipsAnUnsatisfiedStep() {
        var flow = OnboardingFlow()
        flow.go(to: .placement)
        XCTAssertEqual(flow.step, .apiKey)
        flow.keyChanged(hasKey: true)
        flow.go(to: .theme)
        XCTAssertEqual(flow.step, .connection)
        flow.verdict = ConnectionVerdict.from(okChecks())
        flow.go(to: .placement)
        XCTAssertEqual(flow.step, .placement)
        flow.go(to: .welcome)
        XCTAssertEqual(flow.step, .welcome)
    }

    func testStepNamesAndLabels() {
        XCTAssertEqual(OnboardingStep(name: "key"), .apiKey)
        XCTAssertEqual(OnboardingStep(name: "Doctor"), .connection)
        XCTAssertEqual(OnboardingStep(name: "position"), .placement)
        XCTAssertNil(OnboardingStep(name: "nope"))
        XCTAssertEqual(OnboardingStep.apiKey.progressLabel, "Step 2 of 5")
        XCTAssertEqual(OnboardingStep.allCases.map(\.shortName), ["Welcome", "API key", "Connection", "Theme", "Position"])
    }

    // MARK: Policy

    func testOnboardingShowsOnceOnFirstLaunchAndForUpgradersWithoutAKey() {
        XCTAssertTrue(OnboardingPolicy.shouldShow(completed: false, isFirstLaunch: true, hasKey: true, demoMode: false))
        XCTAssertTrue(OnboardingPolicy.shouldShow(completed: false, isFirstLaunch: true, hasKey: false, demoMode: true))
        XCTAssertFalse(OnboardingPolicy.shouldShow(completed: true, isFirstLaunch: true, hasKey: false, demoMode: false))
        XCTAssertFalse(OnboardingPolicy.shouldShow(completed: true, isFirstLaunch: false, hasKey: false, demoMode: false))
        XCTAssertTrue(OnboardingPolicy.shouldShow(completed: false, isFirstLaunch: false, hasKey: false, demoMode: false))
        XCTAssertFalse(OnboardingPolicy.shouldShow(completed: false, isFirstLaunch: false, hasKey: true, demoMode: false))
        XCTAssertFalse(OnboardingPolicy.shouldShow(completed: false, isFirstLaunch: false, hasKey: false, demoMode: true))
    }

    func testARejectedKeyIsNotSavedButAnUncheckedOneIs() {
        XCTAssertFalse(OnboardingPolicy.shouldSave(after: .from(failing(.unauthorized))))
        XCTAssertFalse(OnboardingPolicy.shouldSave(after: .from([])))
        XCTAssertTrue(OnboardingPolicy.shouldSave(after: .from(failing(.transport("offline")))))
        XCTAssertTrue(OnboardingPolicy.shouldSave(after: .from(failing(.server(status: 503, message: "")))))
        XCTAssertTrue(OnboardingPolicy.shouldSave(after: .from(okChecks())))
    }

    // MARK: Verdict

    func testVerdictForEachKindOfFailure() {
        let ok = ConnectionVerdict.from(okChecks())
        XCTAssertEqual(ok.status, .ok)
        XCTAssertNil(ok.problem)
        XCTAssertEqual(ok.detail, "All 6 checks passed.")
        XCTAssertEqual(ok.passed, 6)

        let rejected = ConnectionVerdict.from(failing(.unauthorized))
        XCTAssertEqual(rejected.problem, .rejectedKey)
        XCTAssertEqual(rejected.action, .createKey)
        XCTAssertEqual(rejected.actionLabel, "Create a key in Factory")
        XCTAssertTrue(rejected.headline.contains("401"))

        let offline = ConnectionVerdict.from(failing(.transport("offline")))
        XCTAssertEqual(offline.problem, .offline)
        XCTAssertEqual(offline.action, .retry)

        let limited = ConnectionVerdict.from(failing(.rateLimited(retryAfter: 30)))
        XCTAssertEqual(limited.problem, .rateLimited)
        XCTAssertEqual(limited.status, .warn)
        XCTAssertTrue(limited.detail.contains("in about 30s"), limited.detail)
        XCTAssertTrue(ConnectionVerdict.from(failing(.rateLimited(retryAfter: nil))).detail.contains("in a minute"))

        let server = ConnectionVerdict.from(failing(.server(status: 502, message: "bad gateway")))
        XCTAssertEqual(server.problem, .serverTrouble)
        XCTAssertTrue(server.headline.contains("502"))

        var checks = okChecks()
        checks[4] = DiagnosticCheck("Computers", .fail, "Forbidden", error: .forbidden("no"))
        checks[5] = DiagnosticCheck("Automations", .fail, "Forbidden", error: .forbidden("no"))
        let partial = ConnectionVerdict.from(checks)
        XCTAssertEqual(partial.problem, .limitedAccess)
        XCTAssertEqual(partial.detail, "This key can't read computers and automations. Those parts of the HUD stay empty.")
        XCTAssertTrue(partial.allowsContinue)

        var slow = okChecks()
        slow[2].status = .warn
        XCTAssertEqual(ConnectionVerdict.from(slow).problem, .slow)

        XCTAssertEqual(ConnectionVerdict.from([]).problem, .missingKey)
    }

    func testARejectedKeyOutranksOtherFailures() {
        var checks = failing(.transport("offline"))
        checks.append(DiagnosticCheck("Identity", .fail, "401", error: .unauthorized))
        XCTAssertEqual(ConnectionVerdict.from(checks).problem, .rejectedKey)
    }

    func testDiagnosticsCarryTheirErrors() async {
        let world = DemoWorld(seed: 1)
        let checks = await Diagnostics.run(client: DemoTransport.client(world: world), source: .demo)
        XCTAssertFalse(checks.isEmpty)
        XCTAssertTrue(checks.allSatisfy { $0.error == nil })
        XCTAssertEqual(ConnectionVerdict.from(checks).status, .ok)
    }

    func testDiagnosticsAgainstARejectingServerYieldARejectedKeyVerdict() async {
        let client = FactoryClient(credentials: APICredentials(apiKey: "test-key-onboarding", baseURL: URL(string: "https://example.invalid")!),
                                   transport: StatusTransport(status: 401))
        let checks = await Diagnostics.run(client: client, source: .keychain)
        let verdict = ConnectionVerdict.from(checks)
        XCTAssertEqual(verdict.problem, .rejectedKey)
        XCTAssertFalse(verdict.allowsContinue)
    }

    // MARK: Hotkeys

    func testHotkeyDisplayAndPresets() {
        XCTAssertEqual(HUDHotkey.default.display, "⌥⌘D")
        XCTAssertEqual(HUDHotkey(.space, [.control, .option]).display, "⌃⌥Space")
        XCTAssertEqual(HUDHotkey(.h, [.command, .shift, .option, .control]).display, "⌃⌥⇧⌘H")
        XCTAssertEqual(HUDHotkey.presets.first, .default)
        XCTAssertEqual(Set(HUDHotkey.presets.map(\.id)).count, HUDHotkey.presets.count)
        for preset in HUDHotkey.presets {
            XCTAssertFalse(HUDHotkey.otherAppShortcuts.contains(preset.display), preset.display)
            XCTAssertFalse(preset.modifiers.isEmpty)
        }
    }

    func testHotkeyRoundTripsThroughJSON() throws {
        let hk = HUDHotkey(.period, [.option, .command])
        let data = try JSONEncoder().encode(hk)
        XCTAssertEqual(try JSONDecoder().decode(HUDHotkey.self, from: data), hk)
    }

    // MARK: Helpers

    private func okChecks() -> [DiagnosticCheck] {
        ["API key", "Health", "Identity", "Sessions", "Computers", "Automations"].map { DiagnosticCheck($0, .ok, "fine") }
    }

    private func failing(_ error: APIError) -> [DiagnosticCheck] {
        [DiagnosticCheck("API key", .ok, "fk-ab…wxyz from Keychain"),
         DiagnosticCheck("Health", .fail, error.description, error: error),
         DiagnosticCheck("Identity", .fail, error.description, error: error)]
    }
}

final class EmptyStateTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func testNothingShowsWhenThereIsContent() {
        XCTAssertNil(EmptyState.resolve(.droids, connection: .unauthorized("x"), hasContent: true))
    }

    func testEachConnectionProblemHasOneAction() {
        let cases: [(ConnectionState, APIError?, EmptyState.Kind, EmptyState.Action)] = [
            (.noKey, nil, .noKey, .setUp),
            (.unauthorized("The API key was rejected (401)"), .unauthorized, .rejectedKey, .replaceKey),
            (.offline("Network: offline", retryAt: now.addingTimeInterval(90)), .transport("offline"), .offline, .retryNow),
            (.degraded("Rate limited, retry in 30s"), .rateLimited(retryAfter: 30), .rateLimited, .pollLessOften),
            (.offline("Server error 503: down", retryAt: now.addingTimeInterval(60)), .server(status: 503, message: "down"), .serverTrouble, .retryNow),
        ]
        for surface in HUDSurface.allCases {
            for (connection, error, kind, action) in cases {
                let state = EmptyState.resolve(surface, connection: connection, lastError: error, hasContent: false, now: now)
                XCTAssertEqual(state?.kind, kind, "\(surface) \(connection)")
                XCTAssertEqual(state?.action, action, "\(surface) \(connection)")
                XCTAssertNotNil(state?.actionLabel)
            }
        }
    }

    func testRetryTimeIsSpelledOut() {
        let offline = EmptyState.resolve(.droids, connection: .offline("Network: offline", retryAt: now.addingTimeInterval(120)),
                                         lastError: .transport("offline"), hasContent: false, now: now)
        XCTAssertEqual(offline?.message, "Check your internet connection or VPN. Droid HUD tries again in 2m on its own.")
        let due = EmptyState.resolve(.droids, connection: .offline("Network: offline", retryAt: now),
                                     lastError: .transport("offline"), hasContent: false, now: now)
        XCTAssertTrue(due!.message.hasSuffix("Droid HUD is trying again now."))
        let degraded = EmptyState.resolve(.droids, connection: .degraded("Network: offline"), hasContent: false, now: now)
        XCTAssertTrue(degraded!.message.hasSuffix("Droid HUD keeps trying on its own."))
    }

    func testErrorIsInferredFromTheMessageWhenMissing() {
        XCTAssertEqual(EmptyState.resolve(.droids, connection: .degraded("Rate limited, retry in 7s"), hasContent: false)?.kind, .rateLimited)
        let server = EmptyState.resolve(.droids, connection: .degraded("Server error 502: bad gateway"), hasContent: false)
        XCTAssertEqual(server?.kind, .serverTrouble)
        XCTAssertEqual(server?.title, "Factory is having trouble (502)")
        XCTAssertEqual(EmptyState.resolve(.droids, connection: .degraded("Network: timed out"), hasContent: false)?.kind, .offline)
        XCTAssertEqual(EmptyState.resolve(.droids, connection: .degraded("Forbidden: nope"), hasContent: false)?.action, .replaceKey)
    }

    func testConnectingAndLiveEmptyCopy() {
        let connecting = EmptyState.resolve(.droids, connection: .connecting, hasContent: false)
        XCTAssertEqual(connecting?.kind, .connecting)
        XCTAssertNil(connecting?.action)

        let droids = EmptyState.resolve(.droids, connection: .live, hasContent: false)
        XCTAssertEqual(droids?.title, "No droids yet")
        XCTAssertEqual(droids?.action, .openFactory)
        XCTAssertEqual(EmptyState.resolve(.needsYou, connection: .live, hasContent: false)?.kind, .allCaughtUp)
        XCTAssertNil(EmptyState.resolve(.needsYou, connection: .live, hasContent: false)?.action)
        for surface in HUDSurface.allCases {
            let s = EmptyState.resolve(surface, connection: .live, hasContent: false)!
            XCTAssertFalse(s.title.isEmpty)
            XCTAssertFalse(s.message.isEmpty)
            XCTAssertEqual(s.tone, .neutral)
        }
    }

    func testFilterOnlyAppliesToDroidLists() {
        let filtered = EmptyState.resolve(.droids, connection: .demo, hasContent: false, filter: " repo:web ")
        XCTAssertEqual(filtered?.kind, .noMatches)
        XCTAssertEqual(filtered?.title, "Nothing matches “repo:web”")
        XCTAssertEqual(filtered?.action, .clearFilter)
        XCTAssertEqual(EmptyState.resolve(.workstreams, connection: .demo, hasContent: false, filter: "repo:web")?.kind, .empty)
        // A broken key matters more than a filter that matches nothing.
        XCTAssertEqual(EmptyState.resolve(.droids, connection: .unauthorized("x"), hasContent: false, filter: "x")?.kind, .rejectedKey)
    }

    func testPollLessOftenDoublesIntervalsWithinSettingsRanges() {
        let slower = PollScheduler().slowedDown()
        XCTAssertEqual(slower.activeInterval, 10)
        XCTAssertEqual(slower.idleInterval, 40)
        XCTAssertEqual(slower.backgroundInterval, 120)
        XCTAssertEqual(slower.fleetInterval, 120)
        var s = PollScheduler()
        for _ in 0..<10 { s = s.slowedDown() }
        XCTAssertEqual([s.activeInterval, s.idleInterval, s.backgroundInterval, s.fleetInterval], [60, 300, 600, 600])
    }

    func testNoticeOnlyForProblemsAndSaysDataIsStale() {
        XCTAssertNil(EmptyState.notice(connection: .live))
        XCTAssertNil(EmptyState.notice(connection: .demo))
        XCTAssertNil(EmptyState.notice(connection: .connecting))
        let offline = EmptyState.notice(connection: .offline("Network: x", retryAt: now.addingTimeInterval(30)), lastError: .transport("x"), now: now)
        XCTAssertTrue(offline!.message.hasPrefix("Showing what Droid HUD saw last."))
        XCTAssertEqual(EmptyState.notice(connection: .unauthorized("x"))?.kind, .rejectedKey)
        XCTAssertFalse(EmptyState.notice(connection: .unauthorized("x"))!.message.hasPrefix("Showing"))
    }
}

/// Answers every request with one HTTP status and an empty JSON body.
private struct StatusTransport: HTTPTransport {
    let status: Int
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
