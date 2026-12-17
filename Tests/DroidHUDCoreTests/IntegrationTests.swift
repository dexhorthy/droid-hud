import XCTest
@testable import DroidHUDCore

final class DeepLinkHardeningTests: XCTestCase {
    func testNewRoutesRoundTrip() {
        let links: [DeepLink] = [.next, .needs, .reply("abc", text: "1 + 1 = 2\nthanks"), .search("a+b"), .demo(false)]
        for l in links { XCTAssertEqual(DeepLink(url: l.url), l, l.url.absoluteString) }
    }

    func testAcceptsOpaqueAndCaseInsensitiveForms() {
        XCTAssertEqual(DeepLink(url: URL(string: "droidhud:toggle")!), .toggle)
        XCTAssertEqual(DeepLink(url: URL(string: "DROIDHUD://Session/abc-123")!), .session("abc-123"))
        XCTAssertEqual(DeepLink(url: URL(string: "droidhud:session/abc")!), .session("abc"))
        XCTAssertEqual(DeepLink(url: URL(string: "droidhud://demo?on=OFF")!), .demo(false))
    }

    func testRejectsHostileOrAmbiguousLinks() {
        let bad = [
            "droidhud://user:pw@session/abc",
            "droidhud://session:8080/abc",
            "droidhud://session/abc/extra",
            "droidhud://session/..%2F..%2Fetc",
            "droidhud://session/%20abc",
            "droidhud://session/-abc",
            "droidhud://session/\(String(repeating: "a", count: 129))",
            "droidhud://open/abc%0Adef",
            "droidhud://toggle/now",
            "droidhud://reply/abc?text=a&text=b",
            "droidhud://reply/abc?text=\(String(repeating: "x", count: 4001))",
            "droidhud://filter?q=\(String(repeating: "x", count: 301))",
            "droidhud://search/extra?q=x",
            "droidhud://demo?on=maybe",
            "droidhud://theme/%E2%80%AEevil",
        ]
        for s in bad { XCTAssertNil(DeepLink(url: URL(string: s)!), s) }
    }

    func testSanitizesTextAndQueries() {
        XCTAssertEqual(DeepLink(url: URL(string: "droidhud://reply/abc?text=%E2%80%AEhi%00%07%20")!), .reply("abc", text: "hi"))
        XCTAssertEqual(DeepLink(url: URL(string: "droidhud://reply/abc?text=line1%0Aline2")!), .reply("abc", text: "line1\nline2"))
        XCTAssertEqual(DeepLink(url: URL(string: "droidhud://reply/abc?text=%20%20")!), .reply("abc", text: nil))
        XCTAssertEqual(DeepLink(url: URL(string: "droidhud://filter?q=is:running%0Ais:pr")!), .filter("is:runningis:pr"))
    }

    func testConfirmationAndThrottle() {
        XCTAssertTrue(DeepLink.reply("a", text: "hi").needsConfirmation)
        XCTAssertFalse(DeepLink.reply("a", text: nil).needsConfirmation)
        XCTAssertTrue(DeepLink.demo(true).needsConfirmation)
        XCTAssertFalse(DeepLink.session("a").needsConfirmation)

        var t = DeepLinkThrottle(burst: 3, window: 5)
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(t.admit(.reply("a", text: "x"), now: now), .confirm)
        XCTAssertEqual(t.admit(.reply("a", text: "y"), now: now), .drop, "only one prompt at a time")
        XCTAssertEqual(t.admit(.toggle, now: now), .handle)
        XCTAssertEqual(t.admit(.toggle, now: now), .drop, "burst used up")
        XCTAssertEqual(t.admit(.toggle, now: now.addingTimeInterval(6)), .handle)
        t.confirmationClosed()
        XCTAssertEqual(t.admit(.reply("a", text: "z"), now: now.addingTimeInterval(6)), .confirm)
        XCTAssertEqual(t.admit(.reply("a", text: "z"), external: false, now: now.addingTimeInterval(6)), .handle)
    }
}

final class WidgetSnapshotTests: XCTestCase {
    // 2026-01-01 15:00:00 UTC
    let now = Date(timeIntervalSince1970: 1_767_279_600)
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    func s(_ id: String, _ state: DroidState, created: TimeInterval = -600, updated: TimeInterval = -60,
           waitingFor: TimeInterval? = nil, repo: String? = nil, credits: Double? = nil) -> DroidSession {
        var d = DroidSession(id: id, title: "Task \(id)", status: state == .running ? .running : .idle, state: state,
                             createdAt: now.addingTimeInterval(created), updatedAt: now.addingTimeInterval(updated))
        d.repo = repo
        d.credits = credits
        if let w = waitingFor { d.attention = Attention(kind: .permission, since: EpochMillis(now.addingTimeInterval(-w).timeIntervalSince1970 * 1000)) }
        return d
    }

    func fleet() -> HUDSnapshot {
        var orchestrator = s("orch", .running)
        orchestrator.role = .orchestrator
        return HUDSnapshot(fetchedAt: now.addingTimeInterval(-5), sessions: [
            s("idle-old", .idle, updated: -7200),
            s("run-new", .running, created: -60, credits: 10),
            s("wait-short", .needsInput, waitingFor: 60, repo: "web"),
            s("run-old", .running, created: -3000, updated: -2000, credits: 30),
            s("wait-long", .needsInput, waitingFor: 900),
            s("done-recent", .idle, updated: -300),
            s("archived", .archived),
            s("muted", .needsInput, waitingFor: 5000),
            orchestrator,
        ])
    }

    func testBuildsCountsAndOrdersMostUrgentFirst() {
        var h = ActivityHistory()
        for i in 0..<10 {
            h.record(ActivitySample(date: now.addingTimeInterval(Double(-600 + i * 60)), running: i, needsInput: 1, queued: 0, idle: 0, credits: Double(i * 10)))
        }
        let w = WidgetSnapshot.make(snapshot: fleet(), history: h, connection: .live, pinned: ["done-recent"], muted: ["muted"],
                                    thresholds: WatchThresholds(stallAfter: 1200, dailyCreditBudget: 100), now: now, calendar: utc)
        XCTAssertEqual(w.counts.needsYou, 3)
        XCTAssertEqual(w.counts.running, 3)
        XCTAssertEqual(w.counts.quiet, 1, "run-old has been silent for 33 minutes")
        XCTAssertEqual(w.droids.map(\.id), ["wait-long", "wait-short", "run-old", "run-new", "done-recent"])
        XCTAssertEqual(w.droids[0].attentionLabel, "Needs permission")
        XCTAssertEqual(w.droids[0].waitingSince, now.addingTimeInterval(-900))
        XCTAssertTrue(w.droids[2].stalled)
        XCTAssertEqual(w.droids[2].subtitle, "Quiet")
        XCTAssertEqual(w.droids[1].subtitle, "web · Needs permission")
        XCTAssertTrue(w.droids[4].pinned)
        XCTAssertEqual(w.creditsToday, 40, "sessions started today, as in HUDStats")
        XCTAssertEqual(w.budgetFraction, 0.4)
        XCTAssertEqual(w.sparkline.count, 24)
        XCTAssertEqual(w.sparkline.max(), 10, "running + needs you + queued")
        XCTAssertEqual(w.needsSparkline.max(), 1)
        XCTAssertEqual(w.dataAt, now.addingTimeInterval(-5))
        XCTAssertEqual(w.headline, "3 need you")
        XCTAssertEqual(w.connectionLabel, nil)
        XCTAssertEqual(w.theme, .defaultTheme)
    }

    func testOlderFilesWithoutNewerFieldsStillDecode() throws {
        var w = WidgetSnapshot.preview(now: now)
        w.themeId = "factory-light"
        XCTAssertEqual(w.theme, .factoryLight)
        let data = try WidgetSnapshotStore.encoder.encode(w)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "themeId")
        let old = try XCTUnwrap(WidgetSnapshotStore.decode(JSONSerialization.data(withJSONObject: json)))
        XCTAssertNil(old.themeId)
        XCTAssertEqual(old.theme, .defaultTheme, "widgets match the app's default until the app writes a theme")
    }

    func testCapsDroidsAndMapsConnection() {
        let many = (0..<30).map { s("r\($0)", .running) }
        let w = WidgetSnapshot.make(snapshot: HUDSnapshot(fetchedAt: now, sessions: many), history: ActivityHistory(),
                                    connection: .unauthorized("401 bad key"), now: now)
        XCTAssertEqual(w.droids.count, WidgetSnapshot.maxDroids)
        XCTAssertEqual(w.connection, .signedOut)
        XCTAssertEqual(w.connectionDetail, "401 bad key")
        XCTAssertEqual(w.connectionLabel, "Add an API key")
        XCTAssertEqual(WidgetSnapshot.Connection(.offline("x", retryAt: now)), .offline)
        XCTAssertEqual(WidgetSnapshot.Connection(.degraded("x")), .error)
        XCTAssertEqual(WidgetSnapshot.Connection(.demo), .demo)
    }

    func testFreshnessAndTimeline() {
        let w = WidgetSnapshot(generatedAt: now, dataAt: now, connection: .live)
        XCTAssertEqual(w.freshness(now: now.addingTimeInterval(599)), .fresh)
        XCTAssertEqual(w.freshness(now: now.addingTimeInterval(700)), .stale(700))
        XCTAssertEqual(w.timelineDates(now: now, minutes: 2), [now, now.addingTimeInterval(60), now.addingTimeInterval(120), now.addingTimeInterval(601)])
        let later = now.addingTimeInterval(900)
        XCTAssertEqual(w.timelineDates(now: later, minutes: 1), [later, later.addingTimeInterval(60)])
        XCTAssertEqual(w.timelineDates(now: now).count, 17, "a minute-by-minute quarter hour plus the stale point")
    }

    func testTimeLabelsMatchTheHUDCards() {
        func droid(_ state: DroidState, wait: TimeInterval? = nil, started: TimeInterval = 600, updated: TimeInterval = 300) -> WidgetDroid {
            WidgetDroid(id: "a", title: "t", state: state, waitingSince: wait.map { now.addingTimeInterval(-$0) },
                        startedAt: now.addingTimeInterval(-started), updatedAt: now.addingTimeInterval(-updated))
        }
        XCTAssertEqual(droid(.needsInput, wait: 18 * 60).timeLabel(now: now), "waiting 18m", "not 18:00, which reads as 6 PM")
        XCTAssertEqual(droid(.needsInput, wait: 0).timeLabel(now: now), "waiting <1m", "not 00:00")
        XCTAssertEqual(droid(.needsInput, wait: 59).timeLabel(now: now), "waiting <1m")
        XCTAssertEqual(droid(.needsInput, wait: 3 * 3600 + 120).timeLabel(now: now), "waiting 3h")
        XCTAssertEqual(droid(.running, started: 125).timeLabel(now: now), "running 2m")
        XCTAssertEqual(droid(.queued, started: 30).timeLabel(now: now), "queued <1m")
        XCTAssertEqual(droid(.idle, updated: 300).timeLabel(now: now), "updated 5m ago")
        XCTAssertEqual(droid(.needsInput, wait: 18 * 60).shortTime(now: now), "18m")
        XCTAssertEqual(droid(.running, started: 2 * 86400).shortTime(now: now), "2d")
        XCTAssertEqual(droid(.running, started: 10).shortTime(now: now), "<1m")
        XCTAssertNil(droid(.idle).shortTime(now: now))
    }

    func testHeadlines() {
        var w = WidgetSnapshot(generatedAt: now, dataAt: now, connection: .live)
        XCTAssertEqual(w.headline, "All quiet")
        w.counts.queued = 2; XCTAssertEqual(w.headline, "2 queued")
        w.counts.running = 1; XCTAssertEqual(w.headline, "1 running")
        w.counts.needsYou = 1; XCTAssertEqual(w.headline, "1 needs you")
    }

    func testStoreRoundTripsAtomicallyAndRejectsBadFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("widget-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WidgetSnapshotStore(directory: dir)
        XCTAssertNil(store.read())
        let preview = WidgetSnapshot.preview(now: Date(timeIntervalSince1970: 1_767_279_600))
        try store.write(preview)
        XCTAssertEqual(store.read(), preview)
        let perms = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(perms?.intValue, 0o600)

        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.read())

        var future = preview
        future.version = WidgetSnapshot.currentVersion + 1
        try store.write(future)
        XCTAssertNil(store.read(), "a newer app's format is ignored rather than misread")

        try Data(count: WidgetSnapshotStore.maxBytes + 1).write(to: store.fileURL)
        XCTAssertNil(store.read())
        store.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    func testReloadGateSavesTheBudget() {
        var gate = WidgetReloadGate(minInterval: 60)
        var w = WidgetSnapshot.preview(now: now)
        XCTAssertTrue(gate.shouldReload(w, now: now), "first write")
        w.generatedAt = now.addingTimeInterval(5); w.dataAt = w.generatedAt
        XCTAssertFalse(gate.shouldReload(w, now: now.addingTimeInterval(5)), "only timestamps changed")
        w.creditsToday += 5
        XCTAssertFalse(gate.shouldReload(w, now: now.addingTimeInterval(10)), "change, but too soon")
        XCTAssertFalse(gate.shouldReload(w, now: now.addingTimeInterval(30)))
        XCTAssertTrue(gate.shouldReload(w, now: now.addingTimeInterval(61)), "the held-back change goes out once due")
        XCTAssertFalse(gate.shouldReload(w, now: now.addingTimeInterval(200)), "nothing pending")
        w.counts.needsYou += 1
        XCTAssertTrue(gate.shouldReload(w, now: now.addingTimeInterval(201)), "needs-you changes skip the wait")
        w.connection = .offline
        XCTAssertTrue(gate.shouldReload(w, now: now.addingTimeInterval(202)), "so do connection changes")
    }
}

final class SpotlightAndIntentTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func snapshot() -> HUDSnapshot {
        var a = DroidSession(id: "sess-aaa111", title: "Fix login redirect", status: .running, state: .needsInput,
                             createdAt: now.addingTimeInterval(-900), updatedAt: now.addingTimeInterval(-30))
        a.repo = "acme/web"; a.branch = "fix/login"; a.model = "claude-opus-4-5"
        a.attention = Attention(kind: .askUser, since: EpochMillis((now.timeIntervalSince1970 - 300) * 1000))
        a.pullRequests = ["https://github.com/acme/web/pull/42"]
        a.workstreamId = "ws1"
        let b = DroidSession(id: "sess-bbb222", title: "Bump dependencies", status: .running, state: .running,
                             createdAt: now.addingTimeInterval(-100), updatedAt: now.addingTimeInterval(-10))
        let c = DroidSession(id: "sess-ccc333", title: "Old archived thing", status: .idle, state: .archived,
                             createdAt: now.addingTimeInterval(-9000), updatedAt: now.addingTimeInterval(-9000))
        let d = DroidSession(id: "sess-ddd444", title: "Write release notes", status: .idle, state: .idle,
                             createdAt: now.addingTimeInterval(-5000), updatedAt: now.addingTimeInterval(-4000))
        let ws = DroidWorkstream(id: "ws1", title: "Login revamp", status: .running, createdAt: now, updatedAt: now, agentIds: ["sess-aaa111"])
        return HUDSnapshot(fetchedAt: now, sessions: [a, b, c, d], workstreams: [ws])
    }

    func testSpotlightRecords() {
        let records = SpotlightIndex.records(from: snapshot())
        XCTAssertEqual(records.map(\.id), ["session/sess-bbb222", "session/sess-aaa111", "session/sess-ddd444", "workstream/ws1"])
        let login = records[1]
        XCTAssertEqual(login.detail, "Has a question · acme/web (fix/login) · Workstream: Login revamp · opus 4.5 · PR #42")
        XCTAssertTrue(login.keywords.contains("acme/web#42"))
        XCTAssertTrue(login.keywords.contains("needs you"))
        XCTAssertEqual(login.link, .session("sess-aaa111"))
        XCTAssertTrue(login.isWaiting)
        XCTAssertEqual(records[3].detail, "Workstream · 0/1 done · 1 waiting")
        XCTAssertEqual(SpotlightIndex.records(from: snapshot(), includeArchived: true).count, 5)
        XCTAssertEqual(SpotlightIndex.records(from: snapshot(), limit: 1).count, 2)
    }

    func testSpotlightIdentifiersMapBackToLinks() {
        XCTAssertEqual(SpotlightIndex.link(forIdentifier: "session/abc"), .session("abc"))
        XCTAssertEqual(SpotlightIndex.link(forIdentifier: "workstream/ws1"), .filter("ws:ws1"))
        XCTAssertNil(SpotlightIndex.link(forIdentifier: "session/../x"))
        XCTAssertNil(SpotlightIndex.link(forIdentifier: "other/abc"))
        XCTAssertNil(SpotlightIndex.link(forIdentifier: "session"))
    }

    func testSpotlightPlanOnlySendsChanges() {
        var snap = snapshot()
        let first = SpotlightIndex.plan(indexed: [:], current: SpotlightIndex.records(from: snap))
        XCTAssertEqual(first.upsert.count, 4)
        XCTAssertEqual(first.delete, [])
        let same = SpotlightIndex.plan(indexed: first.indexed, current: SpotlightIndex.records(from: snap))
        XCTAssertEqual(same.upsert, [])
        XCTAssertEqual(same.delete, [])
        snap.sessions[1].title = "Bump all dependencies"
        snap.sessions.removeLast()
        let changed = SpotlightIndex.plan(indexed: first.indexed, current: SpotlightIndex.records(from: snap))
        XCTAssertEqual(changed.upsert.map(\.id), ["session/sess-bbb222"])
        XCTAssertEqual(changed.delete, ["session/sess-ddd444"])
    }

    func testDroidLookup() {
        let sessions = snapshot().sessions
        XCTAssertEqual(DroidLookup.match("sess-bbb222", in: sessions).map(\.id), ["sess-bbb222"])
        XCTAssertEqual(DroidLookup.match("sess-a", in: sessions).map(\.id), ["sess-aaa111"])
        XCTAssertEqual(DroidLookup.match("login", in: sessions).first?.id, "sess-aaa111")
        XCTAssertEqual(DroidLookup.match("zzz", in: sessions), [])
        XCTAssertEqual(DroidLookup.match("", in: sessions).map(\.id), ["sess-aaa111", "sess-bbb222", "sess-ddd444"])
        XCTAssertTrue(DroidLookup.StateFilter.needsYou.includes(sessions[0]))
        XCTAssertFalse(DroidLookup.StateFilter.any.includes(sessions[2]))
        XCTAssertTrue(DroidLookup.StateFilter.active.includes(sessions[1]))
    }

    func testFleetStatusReadsWell() {
        let status = FleetStatus(snapshot: snapshot(), now: now)
        XCTAssertEqual(status.spoken, "One droid needs you: Fix login redirect. The longest has waited 5 minutes. One is running.")
        let many = FleetStatus(needsYou: 5, running: 0, queued: 2, idle: 0, creditsToday: 0,
                               waitingTitles: ["A", "B", "C", "D", "E"], longestWait: 30)
        XCTAssertEqual(many.spoken, "5 droids need you: A, B, C and 2 more. 2 queued.")
        let none = FleetStatus(needsYou: 0, running: 0, queued: 0, idle: 3, creditsToday: 0, waitingTitles: [])
        XCTAssertEqual(none.spoken, "Nothing needs you. None are running.")
        XCTAssertEqual(FleetStatus.spokenDuration(20), "1 minute")
        XCTAssertEqual(FleetStatus.spokenDuration(3600), "1 hour")
        XCTAssertEqual(FleetStatus.spokenDuration(7800), "2 hours 10 minutes")
        let fromWidget = FleetStatus(widget: .preview(now: now), now: now)
        XCTAssertEqual(fromWidget.needsYou, 2)
        XCTAssertEqual(fromWidget.longestWait, 540)
    }

    func testReplyDraft() {
        XCTAssertEqual(ReplyDraft.validate("  ship it \n"), .success("ship it"))
        XCTAssertEqual(ReplyDraft.validate(" \n "), .failure(.empty))
        XCTAssertEqual(ReplyDraft.validate(String(repeating: "x", count: 4001)), .failure(.tooLong(4001)))
    }

    func testFocusFilterAllows() {
        let needs = HUDEvent(kind: .needsInput, date: now, sessionId: "a", title: "x")
        let done = HUDEvent(kind: .sessionFinished, date: now, sessionId: "b", title: "y")
        let failed = HUDEvent(kind: .automationFailed, date: now, title: "z")
        XCTAssertTrue(FocusFilterState.off.allows(done, repo: nil, pinned: []))
        XCTAssertFalse(FocusFilterState.off.isActive)
        let needsOnly = FocusFilterState(alerts: .needsYou)
        XCTAssertTrue(needsOnly.allows(needs, repo: nil, pinned: []))
        XCTAssertFalse(needsOnly.allows(done, repo: nil, pinned: []))
        let pinned = FocusFilterState(alerts: .pinned)
        XCTAssertTrue(pinned.allows(done, repo: nil, pinned: ["b"]))
        XCTAssertFalse(pinned.allows(needs, repo: nil, pinned: ["b"]))
        XCTAssertTrue(pinned.allows(failed, repo: nil, pinned: []))
        XCTAssertFalse(FocusFilterState(alerts: .none).allows(needs, repo: nil, pinned: []))
        let webOnly = FocusFilterState(repos: ["acme/web"])
        XCTAssertTrue(webOnly.allows(needs, repo: "ACME/web", pinned: []))
        XCTAssertFalse(webOnly.allows(needs, repo: "acme/api", pinned: []))
        XCTAssertFalse(webOnly.allows(needs, repo: nil, pinned: []))
        XCTAssertTrue(webOnly.allows(failed, repo: nil, pinned: []), "events without a droid aren't repo-scoped")
    }

    func testFocusFilterRestoresTheHUD() {
        let off = FocusFilterState.off
        let hide = FocusFilterState(hideHUD: true)
        // Focus on while the HUD is showing: hide it and remember.
        let on = off.transition(to: hide, hudVisible: true)
        XCTAssertEqual(on.hudVisible, false)
        XCTAssertTrue(on.state.hudHiddenByFocus)
        // Focus off: bring it back.
        let back = on.state.transition(to: .off, hudVisible: false)
        XCTAssertEqual(back.hudVisible, true)
        XCTAssertFalse(back.state.hudHiddenByFocus)
        // HUD already hidden by the user: Focus doesn't take credit, and doesn't reopen it later.
        let already = off.transition(to: hide, hudVisible: false)
        XCTAssertNil(already.hudVisible)
        XCTAssertNil(already.state.transition(to: .off, hudVisible: false).hudVisible)
        // The user reopened the HUD during the Focus: leave it alone when the Focus ends.
        XCTAssertNil(on.state.transition(to: .off, hudVisible: true).hudVisible)
    }
}
