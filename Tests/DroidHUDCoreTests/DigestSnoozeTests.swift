import XCTest
@testable import DroidHUDCore

final class DigestSnoozeTests: XCTestCase {
    let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    // 2026-01-01 15:00:00 UTC
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func session(_ id: String, _ state: DroidState, created: TimeInterval, updated: TimeInterval) -> DroidSession {
        let status: SessionStatus = state == .running ? .running : .idle
        return DroidSession(id: id, title: "Task \(id)", status: status, state: state,
                            createdAt: now.addingTimeInterval(created), updatedAt: now.addingTimeInterval(updated))
    }

    func testDigestGroupsWhatHappened() {
        var done = session("done", .idle, created: -5 * 3600, updated: -3600)
        done.repo = "web"; done.pullRequests = ["https://github.com/acme/web/pull/7"]
        let old = session("old", .idle, created: -40 * 3600, updated: -30 * 3600)
        let busy = session("busy", .running, created: -1800, updated: -60)
        var ask = session("ask", .needsInput, created: -7200, updated: -300)
        ask.attention = Attention(kind: .askUser, since: nil)
        let snap = HUDSnapshot(fetchedAt: now, sessions: [done, old, busy, ask])
        let text = Digest.build(snap, since: utc.startOfDay(for: now), now: now, calendar: utc)
        XCTAssertTrue(text.hasPrefix("Droid digest since 00:00\n"), text)
        XCTAssertTrue(text.contains("3 started · 1 finished · 1 still working · 1 waiting on you"), text)
        XCTAssertTrue(text.contains("Finished\n- Task done (web · 1 PR)"), text)
        XCTAssertTrue(text.contains("Still working\n- Task busy"), text)
        XCTAssertTrue(text.contains("Waiting on you\n- Task ask"), text)
        XCTAssertTrue(text.contains("- https://github.com/acme/web/pull/7"), text)
        XCTAssertFalse(text.contains("Task old"), text)
    }

    func testSpendRankings() {
        var a = session("a", .idle, created: -100, updated: -50); a.credits = 10; a.repo = "web"
        var b = session("b", .running, created: -100, updated: -50); b.credits = 300; b.repo = "api"
        var c = session("c", .idle, created: -100, updated: -50); c.credits = 50; c.repo = "web"
        let d = session("d", .idle, created: -100, updated: -50)
        let stats = HUDStats(snapshot: HUDSnapshot(fetchedAt: now, sessions: [a, b, c, d]), now: now, calendar: utc)
        XCTAssertEqual(stats.topSpenders.map(\.id), ["b", "c", "a"])
        XCTAssertEqual(stats.creditsByRepo.map(\.name), ["api", "web"])
        XCTAssertEqual(stats.creditsByRepo.map(\.credits), [300, 60])
    }

    func testQuietDigest() {
        let text = Digest.build(HUDSnapshot(fetchedAt: now, sessions: []), since: now.addingTimeInterval(-3600), now: now, calendar: utc)
        XCTAssertTrue(text.contains("Nothing happened"), text)
    }

    func testSnoozeSilencesEverythingUntilItEnds() {
        var settings = NotificationSettings()
        settings.snoozedUntil = SnoozeOption.oneHour.until(from: now)
        let urgent = HUDEvent(kind: .needsInput, date: now, sessionId: "a", title: "x")
        XCTAssertFalse(NotificationPolicy.decide(urgent, settings: settings, muted: [], pinned: [], now: now, calendar: utc).show)
        XCTAssertTrue(NotificationPolicy.decide(urgent, settings: settings, muted: [], pinned: [],
                                                now: now.addingTimeInterval(3601), calendar: utc).show)
    }

    func testSnoozeUntilTomorrowMorning() {
        let until = SnoozeOption.tomorrowMorning.until(from: now, calendar: utc)
        XCTAssertEqual(until, Date(timeIntervalSince1970: 1_767_344_400) /* 2026-01-02 09:00 UTC */)
    }

    func testNotificationSettingsWithoutSnoozeDecode() throws {
        let data = try JSONEncoder().encode(NotificationSettings())
        XCTAssertNil(try JSONDecoder().decode(NotificationSettings.self, from: data).snoozedUntil)
    }
}
