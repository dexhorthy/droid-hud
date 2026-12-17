import XCTest
@testable import DroidHUDCore

final class AppLogicTests: XCTestCase {
    // 2026-01-01 15:00:00 UTC
    let now = Date(timeIntervalSince1970: 1_767_279_600)
    let utc = TimeZone(identifier: "UTC")!

    func session(_ id: String, _ state: DroidState, title: String? = nil) -> DroidSession {
        DroidSession(id: id, title: title ?? "Task \(id)", status: state == .running ? .running : .idle, state: state,
                     createdAt: now.addingTimeInterval(-600), updatedAt: now.addingTimeInterval(-180))
    }

    func testFuzzyScorePrefersSubstringsAndRejectsNonSubsequences() {
        XCTAssertEqual(FuzzyMatch.score("dash", "open dashboard"), 1000 - 14)
        XCTAssertNil(FuzzyMatch.score("xyz", "open dashboard"))
        let wordStarts = FuzzyMatch.score("od", "open dashboard")!
        let scattered = FuzzyMatch.score("pd", "open dashboard")!
        XCTAssertGreaterThan(wordStarts, scattered)
    }

    func testFuzzyRankOrdersByScoreKeepingTiesStable() {
        let items = ["Refresh now", "Open Dashboard", "Theme: Paper", "Theme: Amber"]
        XCTAssertEqual(FuzzyMatch.rank(items, query: "  THEME ", text: { $0 }), ["Theme: Paper", "Theme: Amber"])
        XCTAssertEqual(FuzzyMatch.rank(items, query: "", limit: 2, text: { $0 }), ["Refresh now", "Open Dashboard"])
        XCTAssertEqual(FuzzyMatch.rank(items, query: "dsh", text: { $0 }), ["Open Dashboard"])
    }

    func testSessionLabels() {
        var s = session("abc", .running)
        XCTAssertNil(HUDFormat.sessionSubtitle(s))
        s.repo = "web"; s.branch = "main"; s.model = "claude-opus-4-5-20251101"; s.computerName = "box"
        XCTAssertEqual(HUDFormat.sessionSubtitle(s), "⌂ web  ⎇ main  opus 4.5  ⌘ box")
        XCTAssertEqual(HUDFormat.paletteSubtitle(s, now: now), "Running · web · opus 4.5 · 3m ago")
        XCTAssertEqual(HUDFormat.modelLabel("claude-opus-4-5", effort: "high"), "opus 4.5 · high")
        XCTAssertEqual(HUDFormat.modelLabel(nil, effort: ""), nil)
        XCTAssertEqual(HUDFormat.pullRequestLabel("https://github.com/acme/web/pull/42"), "PR #42")
    }

    func testSnoozeTitle() {
        XCTAssertEqual(HUDFormat.snoozeTitle(until: nil, now: now), "Snooze Notifications")
        XCTAssertEqual(HUDFormat.snoozeTitle(until: now.addingTimeInterval(-1), now: now), "Snooze Notifications")
        let title = HUDFormat.snoozeTitle(until: now.addingTimeInterval(3600), now: now, timeZone: utc)
        XCTAssertEqual(title, "Snoozed Until " + HUDFormat.timeOfDay(now.addingTimeInterval(3600), timeZone: utc))
    }

    func testConnectionBadgeAndMenuBarSymbol() {
        XCTAssertEqual(ConnectionState.live.badgeText(lastUpdated: now.addingTimeInterval(-30), now: now), "Live · 30s ago")
        XCTAssertEqual(ConnectionState.live.badgeText(lastUpdated: nil, now: now), "Live")
        XCTAssertEqual(ConnectionState.demo.badgeText(lastUpdated: now.addingTimeInterval(-30), now: now), "Demo · 30s ago")
        XCTAssertEqual(ConnectionState.demo.badgeText(lastUpdated: nil, now: now), "Demo mode")
        XCTAssertEqual(ConnectionState.degraded("x").badgeText(lastUpdated: now, now: now), "Degraded: x")
        XCTAssertEqual(ConnectionState.noKey.menuBarSymbol(needs: 3, running: 1), "key.slash")
        XCTAssertEqual(ConnectionState.offline("x", retryAt: now).menuBarSymbol(needs: 0, running: 0),
                       "antenna.radiowaves.left.and.right.slash")
        XCTAssertEqual(ConnectionState.live.menuBarSymbol(needs: 1, running: 1), "exclamationmark.bubble.fill")
        XCTAssertEqual(ConnectionState.live.menuBarSymbol(needs: 0, running: 1), "dot.radiowaves.left.and.right")
        XCTAssertEqual(ConnectionState.demo.menuBarSymbol(needs: 0, running: 0), "circle.hexagongrid")
    }

    func testFilterQueryRoundTripsThroughSessionQuery() {
        for state in DroidState.allCases where state != .archived {
            XCTAssertTrue(SessionQuery(state.filterQuery).matches(session("a", state)), state.rawValue)
        }
    }

    func testStatusSummaryListsWaitingDroids() {
        let snap = HUDSnapshot(fetchedAt: now, sessions: [session("a", .needsInput, title: "Fix login"), session("b", .running)])
        XCTAssertEqual(Digest.status(snap, now: now), "1 needs you · 1 running · 0 idle\nWaiting on you:\n• Fix login")
        XCTAssertEqual(Digest.status(HUDSnapshot(fetchedAt: now), now: now), "0 idle")
    }

    func testAutomationRunSummary() {
        var run = AutomationRun(sessionId: "s", runId: "r", status: .idle, outcome: .failure,
                                startedAt: now.addingTimeInterval(-300).timeIntervalSince1970 * 1000,
                                completedAt: now.addingTimeInterval(-180).timeIntervalSince1970 * 1000, errorMessage: "boom")
        XCTAssertEqual(run.summary(now: now), "failure · 5m ago · 2m 00s\nboom")
        run.outcome = nil; run.completedAt = nil; run.errorMessage = nil
        XCTAssertEqual(run.summary(now: now), "idle · 5m ago")
    }

    func testSuggestedFilename() {
        XCTAssertEqual(SnapshotExporter.suggestedFilename(.markdown, now: now), "droid-hud-2026-01-01T1500.md")
        XCTAssertEqual(SnapshotExporter.suggestedFilename(.json, now: now), "droid-hud-2026-01-01T1500.json")
    }

    func testNextNeedingSessionWrapsAround() {
        let snap = HUDSnapshot(fetchedAt: now, sessions: [session("a", .needsInput), session("b", .running), session("c", .needsInput)])
        XCTAssertEqual(snap.nextNeedingSession(after: nil, now: now)?.id, "a")
        XCTAssertEqual(snap.nextNeedingSession(after: "a", now: now)?.id, "c")
        XCTAssertEqual(snap.nextNeedingSession(after: "c", now: now)?.id, "a")
        XCTAssertEqual(snap.nextNeedingSession(after: "b", now: now)?.id, "a")
        XCTAssertNil(HUDSnapshot(fetchedAt: now).nextNeedingSession(after: nil))
    }

    func testWaitingQueuePutsTheLongestWaitFirst() {
        var recent = session("recent", .needsInput)
        recent.attention = Attention(kind: .askUser, since: now.addingTimeInterval(-60).epochMillis)
        var old = session("old", .needsInput)
        old.attention = Attention(kind: .permission, since: now.addingTimeInterval(-3600).epochMillis)
        let noStamp = session("nostamp", .needsInput) // falls back to updatedAt, 3 min ago
        let snap = HUDSnapshot(fetchedAt: now, sessions: [recent, session("busy", .running), noStamp, old])
        XCTAssertEqual(snap.waitingQueue(now: now).map(\.id), ["old", "nostamp", "recent"])
        XCTAssertEqual(snap.nextNeedingSession(after: nil, now: now)?.id, "old")
        XCTAssertEqual(snap.nextNeedingSession(after: "recent", now: now)?.id, "old")
        XCTAssertEqual(old.waited(now: now), 3600)
        XCTAssertNil(session("busy", .running).waited(now: now))
    }

    func testRepoSummariesCountStatesCreditsAndDistinctPRs() {
        func s(_ id: String, _ state: DroidState, repo: String?, credits: Double, prs: [String] = [], ago: TimeInterval) -> DroidSession {
            var d = session(id, state)
            d.repo = repo; d.credits = credits; d.pullRequests = prs; d.updatedAt = now.addingTimeInterval(-ago)
            return d
        }
        let snap = HUDSnapshot(fetchedAt: now, sessions: [
            s("1", .running, repo: "acme/web", credits: 100, prs: ["u1"], ago: 600),
            s("2", .needsInput, repo: "acme/web", credits: 50, prs: ["u1", "u2"], ago: 300),
            s("3", .idle, repo: "acme/api", credits: 10, ago: 60),
            s("4", .queued, repo: nil, credits: 999, ago: 0),
        ])
        let repos = snap.repoSummaries()
        XCTAssertEqual(repos.map(\.name), ["acme/api", "acme/web"])
        let web = repos[1]
        XCTAssertEqual([web.total, web.running, web.waiting, web.idle, web.pullRequests], [2, 1, 1, 0, 2])
        XCTAssertEqual(web.credits, 150)
        XCTAssertEqual(web.lastActive, now.addingTimeInterval(-300))
    }

    func testListNavigationClampsAtEnds() {
        let ids = ["a", "b", "c"]
        XCTAssertEqual(ListNavigation.move(in: ids, from: nil, by: 1), "a")
        XCTAssertEqual(ListNavigation.move(in: ids, from: nil, by: -1), "c")
        XCTAssertEqual(ListNavigation.move(in: ids, from: "b", by: 1), "c")
        XCTAssertEqual(ListNavigation.move(in: ids, from: "c", by: 1), "c")
        XCTAssertEqual(ListNavigation.move(in: ids, from: "a", by: -1), "a")
        XCTAssertEqual(ListNavigation.move(in: ids, from: "gone", by: 1), "a")
        XCTAssertNil(ListNavigation.move(in: [], from: "a", by: 1))
    }

    func testAskUserAnswersPreferTypedText() {
        let request = AskUserRequest(requestId: "r", questions: [
            AskUserQuestion(index: 0, topic: "t", question: "Which?", options: ["A", "B"]),
            AskUserQuestion(index: 1, topic: "t", question: "Why?", options: []),
        ])
        XCTAssertNil(request.answers(choices: [0: "A"], freeText: [1: "   "]))
        XCTAssertEqual(request.answers(choices: [0: "A"], freeText: [0: " custom ", 1: "because"]), [0: "custom", 1: "because"])
        XCTAssertEqual(request.answers(choices: [0: "B", 1: "x"], freeText: [:]), [0: "B", 1: "x"])
    }

    func testAllowOnceOption() {
        let tool = PermissionToolUse(toolUse: .init(id: "t", name: "Execute", input: nil), confirmationType: "exec", details: nil)
        func request(_ values: [String]) -> PermissionRequest {
            PermissionRequest(requestId: "r", toolUses: [tool], options: values.map { PermissionOption(label: $0, value: $0) })
        }
        XCTAssertEqual(request(["proceed_always", "proceed_once", "cancel"]).allowOnceOption?.value, "proceed_once")
        XCTAssertNil(request(["proceed_always", "proceed_edit", "cancel"]).allowOnceOption)
        XCTAssertNil(request(["proceed_auto_run_low", "cancel"]).allowOnceOption)
        XCTAssertNil(request(["proceed_auto_run_high", "cancel"]).allowOnceOption)
    }

    func testTranscriptVisibility() {
        let text = SessionMessage(id: "1", role: "assistant", content: [ContentBlock(type: "text", text: "hi")], createdAt: 0)
        let toolCall = SessionMessage(id: "2", role: "assistant", content: [ContentBlock(type: "tool_use", name: "Read")], createdAt: 0)
        let result = SessionMessage(id: "3", role: "user", content: [ContentBlock(type: "tool_result", text: "x")], createdAt: 0)
        let empty = SessionMessage(id: "4", role: "assistant", content: [ContentBlock(type: "text", text: "")], createdAt: 0)
        XCTAssertTrue(text.isShownInTranscript(showToolCalls: false))
        XCTAssertFalse(toolCall.isShownInTranscript(showToolCalls: false))
        XCTAssertTrue(toolCall.isShownInTranscript(showToolCalls: true))
        XCTAssertFalse(result.isShownInTranscript(showToolCalls: true))
        XCTAssertFalse(empty.isShownInTranscript(showToolCalls: true))
    }

    func testActivityPointsCoverWindow() {
        var history = ActivityHistory()
        history.record(ActivitySample(date: now.addingTimeInterval(-7200), running: 9, needsInput: 9, queued: 9, idle: 0, credits: 0))
        history.record(ActivitySample(date: now.addingTimeInterval(-60), running: 2, needsInput: 1, queued: 0, idle: 4, credits: 0))
        let points = history.points(window: 3600, now: now)
        XCTAssertEqual(points.map(\.series), [ActivityPoint.needsYou, ActivityPoint.running, ActivityPoint.queued])
        XCTAssertEqual(points.map(\.count), [1, 2, 0])
        XCTAssertEqual(Set(points.map(\.id)).count, 3)
    }
}
