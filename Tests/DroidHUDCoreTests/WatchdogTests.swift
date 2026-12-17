import XCTest
@testable import DroidHUDCore

final class WatchdogTests: XCTestCase {
    let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    // 2026-01-01 10:00:00 UTC
    let base = Date(timeIntervalSince1970: 1_767_261_600)

    func running(_ id: String, updated: Date, credits: Double? = nil, created: Date? = nil) -> DroidSession {
        var d = DroidSession(id: id, title: "Droid \(id)", status: .running, state: .running,
                             createdAt: created ?? updated, updatedAt: updated)
        d.credits = credits
        return d
    }

    func testStallFiresOnceWhenThresholdIsCrossed() {
        let lastActivity = base
        let t = WatchThresholds(stallAfter: 20 * 60)
        let s1 = HUDSnapshot(fetchedAt: base.addingTimeInterval(19 * 60), sessions: [running("a", updated: lastActivity)])
        let s2 = HUDSnapshot(fetchedAt: base.addingTimeInterval(21 * 60), sessions: [running("a", updated: lastActivity)])
        let s3 = HUDSnapshot(fetchedAt: base.addingTimeInterval(25 * 60), sessions: [running("a", updated: lastActivity)])
        let first = EventDiffer.diff(from: s1, to: s2, thresholds: t, calendar: utc)
        XCTAssertEqual(first.map(\.kind), [.droidStalled])
        XCTAssertEqual(first.first?.sessionId, "a")
        XCTAssertEqual(first.first?.detail, "No activity for 21 min")
        XCTAssertEqual(EventDiffer.diff(from: s2, to: s3, thresholds: t, calendar: utc).map(\.kind), [])
    }

    func testStallResetsAfterActivityAndIgnoresIdleDroids() {
        let t = WatchThresholds(stallAfter: 10 * 60)
        let stuck = HUDSnapshot(fetchedAt: base.addingTimeInterval(15 * 60), sessions: [running("a", updated: base)])
        // New activity at +16m, then quiet again until +27m.
        let active = HUDSnapshot(fetchedAt: base.addingTimeInterval(17 * 60), sessions: [running("a", updated: base.addingTimeInterval(16 * 60))])
        let stuckAgain = HUDSnapshot(fetchedAt: base.addingTimeInterval(27 * 60), sessions: [running("a", updated: base.addingTimeInterval(16 * 60))])
        XCTAssertEqual(EventDiffer.diff(from: stuck, to: active, thresholds: t, calendar: utc).map(\.kind), [])
        XCTAssertEqual(EventDiffer.diff(from: active, to: stuckAgain, thresholds: t, calendar: utc).map(\.kind), [.droidStalled])

        var idle = running("b", updated: base)
        idle.state = .idle; idle.status = .idle
        let a = HUDSnapshot(fetchedAt: base.addingTimeInterval(60), sessions: [idle])
        let b = HUDSnapshot(fetchedAt: base.addingTimeInterval(3600), sessions: [idle])
        XCTAssertEqual(EventDiffer.diff(from: a, to: b, thresholds: t, calendar: utc).map(\.kind), [])
        XCTAssertEqual(EventDiffer.diff(from: stuck, to: stuckAgain, thresholds: WatchThresholds(stallAfter: nil), calendar: utc)
            .filter { $0.kind == .droidStalled }.count, 0)
    }

    func testCreditBudgetFiresOnCrossingAndAgainOnANewDay() {
        let t = WatchThresholds(stallAfter: nil, dailyCreditBudget: 100)
        let morning = base.addingTimeInterval(-3600)
        let under = HUDSnapshot(fetchedAt: base, sessions: [running("a", updated: base, credits: 60, created: morning)])
        let over = HUDSnapshot(fetchedAt: base.addingTimeInterval(60), sessions: [running("a", updated: base, credits: 60, created: morning),
                                                                                  running("b", updated: base, credits: 45, created: morning)])
        let events = EventDiffer.diff(from: under, to: over, thresholds: t, calendar: utc).filter { $0.kind == .creditBudget }
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.title, "105 cr used today")
        XCTAssertEqual(EventDiffer.diff(from: over, to: over.with(fetchedAt: base.addingTimeInterval(120)), thresholds: t, calendar: utc)
            .map(\.kind), [])

        let nextDay = base.addingTimeInterval(24 * 3600)
        let tomorrow = HUDSnapshot(fetchedAt: nextDay, sessions: [running("c", updated: nextDay, credits: 150, created: nextDay)])
        XCTAssertEqual(EventDiffer.diff(from: over, to: tomorrow, thresholds: t, calendar: utc)
            .filter { $0.kind == .creditBudget }.count, 1)
    }

    func testStalledQueryAndDefaultNotifications() {
        let s = running("a", updated: base)
        var ctx = SessionQuery.Context()
        ctx.now = base.addingTimeInterval(30 * 60)
        XCTAssertTrue(SessionQuery("is:stalled").matches(s, context: ctx))
        ctx.now = base.addingTimeInterval(5 * 60)
        XCTAssertFalse(SessionQuery("is:stuck").matches(s, context: ctx))
        XCTAssertTrue(HUDEventKind.defaultNotifying.contains(.droidStalled))
        XCTAssertEqual(HUDSound.forEvent(.creditBudget), .alert)
    }

    func testDiagnosticsPassOnDemoAccount() async {
        let client = DemoTransport.client(world: DemoWorld(seed: 7))
        let checks = await Diagnostics.run(client: client, source: .demo)
        XCTAssertEqual(checks.map(\.name), ["API key", "Endpoint", "Health", "Identity", "Sessions", "Workstreams", "Computers", "Automations"])
        XCTAssertEqual(Diagnostics.overall(checks), .ok, checks.map { "\($0.name): \($0.detail)" }.joined(separator: "\n"))
        XCTAssertEqual(Diagnostics.overall(checks + [DiagnosticCheck("x", .warn, "")]), .warn)
    }

    func testOldSettingsWithoutThresholdsStillDecode() throws {
        let decoded = try JSONDecoder().decode(WatchThresholds.self, from: Data(#"{"stallAfter":600}"#.utf8))
        XCTAssertEqual(decoded.stallAfter, 600)
        XCTAssertNil(decoded.dailyCreditBudget)
        XCTAssertNil(decoded.remindAfter)
        XCTAssertEqual(WatchThresholds().remindAfter, 15 * 60)
    }

    func waiting(_ id: String, since: Date, updated: Date) -> DroidSession {
        var d = DroidSession(id: id, title: "Droid \(id)", status: .running, state: .needsInput, createdAt: since, updatedAt: updated)
        d.attention = Attention(kind: .permission, since: since.epochMillis)
        return d
    }

    func testReminderFiresOnceAfterWaitingAndRearmsForTheNextPrompt() {
        let t = WatchThresholds(stallAfter: nil, remindAfter: 15 * 60)
        // Activity after the prompt must not reset the wait: it is measured from attention.since.
        let s1 = HUDSnapshot(fetchedAt: base.addingTimeInterval(14 * 60), sessions: [waiting("a", since: base, updated: base.addingTimeInterval(13 * 60))])
        let s2 = HUDSnapshot(fetchedAt: base.addingTimeInterval(16 * 60), sessions: [waiting("a", since: base, updated: base.addingTimeInterval(13 * 60))])
        let s3 = HUDSnapshot(fetchedAt: base.addingTimeInterval(30 * 60), sessions: [waiting("a", since: base, updated: base.addingTimeInterval(13 * 60))])
        let first = EventDiffer.diff(from: s1, to: s2, thresholds: t, calendar: utc)
        XCTAssertEqual(first.map(\.kind), [.waitingTooLong])
        XCTAssertEqual(first.first?.detail, "Waiting 16 min · Needs permission")
        XCTAssertEqual(EventDiffer.diff(from: s2, to: s3, thresholds: t, calendar: utc).map(\.kind), [])

        // Answered, then a new prompt: the reminder arms again.
        let answered = HUDSnapshot(fetchedAt: base.addingTimeInterval(31 * 60), sessions: [running("a", updated: base.addingTimeInterval(31 * 60))])
        let again = base.addingTimeInterval(32 * 60)
        let late = HUDSnapshot(fetchedAt: again.addingTimeInterval(20 * 60), sessions: [waiting("a", since: again, updated: again)])
        XCTAssertEqual(EventDiffer.diff(from: answered, to: late, thresholds: t, calendar: utc).filter { $0.kind == .waitingTooLong }.count, 1)
        XCTAssertEqual(EventDiffer.diff(from: s1, to: s2, thresholds: WatchThresholds(stallAfter: nil, remindAfter: nil), calendar: utc).count, 0)
    }

    func testPullRequestOpenedEventAndRollup() {
        var before = running("a", updated: base)
        before.pullRequests = ["https://github.com/acme/web/pull/7"]
        var after = before
        after.pullRequests.append("https://github.com/acme/web/pull/9")
        let old = HUDSnapshot(fetchedAt: base, sessions: [before])
        let new = HUDSnapshot(fetchedAt: base.addingTimeInterval(10), sessions: [after])
        let events = EventDiffer.diff(from: old, to: new, thresholds: WatchThresholds(stallAfter: nil), calendar: utc)
        XCTAssertEqual(events.map(\.kind), [.pullRequestOpened])
        XCTAssertEqual(events.first?.detail, "PR #9")
        XCTAssertTrue(HUDEventKind.defaultNotifying.contains(.pullRequestOpened))
        XCTAssertEqual(HUDSound.forEvent(.pullRequestOpened), .success)

        var older = running("b", updated: base.addingTimeInterval(-600))
        older.pullRequests = ["https://github.com/acme/web/pull/9", "https://gitlab.com/x/y/-/merge_requests/3"]
        let links = HUDSnapshot(fetchedAt: base, sessions: [older, after]).pullRequestLinks()
        XCTAssertEqual(links.map(\.label), ["acme/web#7", "acme/web#9", "PR #3"])
        XCTAssertEqual(links.map(\.sessionId), ["a", "a", "b"])
    }
}

private extension HUDSnapshot {
    func with(fetchedAt: Date) -> HUDSnapshot { var s = self; s.fetchedAt = fetchedAt; return s }
}
