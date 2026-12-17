import XCTest
@testable import DroidHUDCore

final class DroidTitlesTests: XCTestCase {
    func testStripsTheSharedWorkstreamPrefix() {
        let fleet = ModeDroid.realFleet()
        let titles = DroidTitles(fleet)
        func short(_ full: String) -> String? { fleet.first { $0.title == full }.map(titles.short) }
        XCTAssertEqual(short("Mac views: Radar, RTS skirmish and Fog of War"), "Radar, RTS skirmish and Fog of War")
        XCTAssertEqual(short("Payments v3: ledger backfill for EU accounts"), "ledger backfill for EU accounts")
        XCTAssertEqual(short("Search relevance: build the offline eval set"), "build the offline eval set",
                       "a lone droid loses its workstream's name too")
        XCTAssertEqual(short("Droid HUD: Mac views"), "Droid HUD: Mac views", "orchestrators share nothing, so they keep their titles")
        let macViews = fleet.filter { $0.workstream == "Droid HUD: Mac views" }.map(titles.short)
        XCTAssertEqual(Set(macViews).count, macViews.count, "every row reads differently")
        XCTAssertTrue(macViews.allSatisfy { !$0.hasPrefix("Mac views") })
        XCTAssertEqual(DroidTitles.strip("Ops: ", from: "Ops: iOS build"), "iOS build", "keeps the case it was written in")
    }

    func testOnlyCutsAtASeparator() {
        XCTAssertNil(DroidTitles.sharedPrefix(["Fix flaky login test", "Fix flaky checkout test"]), "a shared word is not a prefix")
        XCTAssertNil(DroidTitles.sharedPrefix(["Review PR #4821: rate limiter", "Review PR #4822: cache"]))
        XCTAssertEqual(DroidTitles.sharedPrefix(["Docs — guides", "Docs — redirects"]), "Docs — ")
        XCTAssertEqual(DroidTitles.sharedPrefix(["a/b: x: one", "a/b: x: two"]), "a/b: x: ", "the longest shared prefix wins")
        XCTAssertNil(DroidTitles.sharedPrefix(["Mac views: Radar"]), "one title alone shares nothing")
        XCTAssertNil(DroidTitles.sharedPrefix(["Mac views: Radar", "Mac views: "]), "never leaves a title empty")
        XCTAssertNil(DroidTitles.sharedPrefix(["Mac views: Radar", "Other: thing"]))
    }

    func testStandaloneDroidsSharingAPrefixAreStrippedToo() {
        let droids = [ModeDroid(id: "1", title: "Triage: Sentry alerts", status: .working),
                      ModeDroid(id: "2", title: "Triage: flaky tests", status: .idle)]
        let titles = DroidTitles(droids)
        XCTAssertEqual(droids.map(titles.short), ["Sentry alerts", "flaky tests"])
    }

    func testStripsALeadLabelThatOnlySomeDroidsShare() {
        let ws = "Droid HUD"
        let droids = [ModeDroid(id: "1", title: "Mac views: Radar, RTS skirmish and Fog of War", status: .working, workstream: ws),
                      ModeDroid(id: "2", title: "Mac views: Subway, Departures and the stock Ticker", status: .working, workstream: ws),
                      ModeDroid(id: "3", title: "Mac: HUD view framework", status: .idle, workstream: ws),
                      ModeDroid(id: "4", title: "Droid HUD PR reviewer", status: .idle, workstream: ws)]
        let titles = DroidTitles(droids)
        XCTAssertEqual(droids.map(titles.short), ["Radar, RTS skirmish and Fog of War", "Subway, Departures and the stock Ticker",
                                                  "Mac: HUD view framework", "Droid HUD PR reviewer"],
                       "only the label two droids share goes; a label one droid has stays")
        let other = ModeDroid(id: "5", title: "Mac views: Kitchen", status: .working, workstream: "Elsewhere")
        XCTAssertEqual(DroidTitles(droids + [other]).short(other), "Mac views: Kitchen", "sharing counts within a workstream only")
        let split = [ModeDroid(id: "a", title: "Review PR #4821: rate limiter", status: .working, workstream: ws),
                     ModeDroid(id: "b", title: "Review PR #4822: cache", status: .working, workstream: ws)]
        XCTAssertEqual(split.map(DroidTitles(split).short), split.map(\.title), "different labels are not shared")
    }

    func testMiddleTruncationKeepsBothEnds() {
        XCTAssertEqual(DroidTitles.middleTruncate("Radar, RTS skirmish and Fog of War", maxCharacters: 15), "Radar,…of War",
                       "no space next to the ellipsis")
        XCTAssertEqual(DroidTitles.middleTruncate("Subway, Departures and the stock Ticker", maxCharacters: 20), "Subway, De…ck Ticker")
        for n in 1...40 { XCTAssertLessThanOrEqual(DroidTitles.middleTruncate("Subway, Departures and the stock Ticker", maxCharacters: n).count, n) }
        XCTAssertEqual(DroidTitles.middleTruncate("Short", maxCharacters: 15), "Short")
        XCTAssertEqual(DroidTitles.middleTruncate("Radar", maxCharacters: 2), "Ra")
        XCTAssertEqual(DroidTitles.middleTruncate("Radar", maxCharacters: 0), "")
    }

    func testDemoProfileArguments() {
        XCTAssertEqual(DemoProfile.fromArguments(["app", "--demo-profile=real"]), .real)
        XCTAssertEqual(DemoProfile.fromArguments(["app", "--demo-profile", "real-waiting"]), .realWaiting)
        XCTAssertNil(DemoProfile.fromArguments(["app", "--demo"]))
        XCTAssertNil(DemoProfile.fromArguments(["app", "--demo-profile=nope"]))
    }

    func testRealFleetHasTheRealShape() {
        let fleet = ModeDroid.realFleet()
        XCTAssertEqual(fleet.count, 26)
        XCTAssertEqual(fleet.filter { $0.status == .working }.count, 12)
        XCTAssertEqual(fleet.filter { $0.status == .idle }.count, 12)
        XCTAssertEqual(fleet.filter { $0.status == .done }.count, 2)
        XCTAssertEqual(fleet.filter { $0.status == .waiting }.count, 0)
        XCTAssertEqual(Set(fleet.compactMap(\.workstream)).count, 6)
        let waiting = ModeDroid.realFleet(waiting: true)
        XCTAssertEqual(waiting.filter { $0.status == .waiting }.count, 1)
        XCTAssertEqual(waiting.filter { $0.status == .error }.map(\.title), [RealFleet.errorTitle])
        XCTAssertEqual(waiting.filter { $0.status == .working }.count, 10)
        XCTAssertEqual(fleet.filter { $0.status == .error }.count, 0)
        XCTAssertEqual(ModeDroid.realFleet(), fleet, "identical on every run")
    }

    func testRealDemoWorldStaysCalm() async throws {
        let world = DemoWorld(seed: 7, profile: .real)
        let loader = SnapshotLoader(client: DemoTransport.client(world: world))
        var snap = try await loader.load(includeFleet: false, previous: nil)
        XCTAssertEqual(snap.sessions.count, 26)
        XCTAssertEqual(snap.workstreams.count, 6)
        XCTAssertEqual(snap.sessions.filter { $0.state == .running }.count, 12)
        XCTAssertEqual(snap.sessions.filter(\.needsInput).count, 0)
        let statuses = snap.sessions.map(ModeStatus.init(session:))
        XCTAssertEqual(statuses.filter { $0 == .idle }.count, 12, "non-working droids read as idle, like the live fleet")
        XCTAssertEqual(statuses.filter { $0 == .done }.count, 2)
        var running: [Int] = []
        for _ in 0..<150 {
            snap = try await loader.load(includeFleet: false, previous: snap)
            XCTAssertEqual(snap.sessions.count, 26, "no droids are added")
            XCTAssertEqual(snap.sessions.filter(\.needsInput).count, 0)
            running.append(snap.sessions.filter(\.isActive).count)
            XCTAssertLessThanOrEqual(snap.sessions.map(ModeStatus.init(session:)).filter { $0 == .done }.count, 2, "finishing a turn leaves a droid idle")
        }
        let mean = Double(running.reduce(0, +)) / Double(running.count)
        XCTAssertEqual(mean, 12, accuracy: 4, "about 12 stay working")
    }

    func testRealWaitingDemoWorldHasOneDroidWaiting() async throws {
        let world = DemoWorld(seed: 7, profile: .realWaiting)
        let loader = SnapshotLoader(client: DemoTransport.client(world: world))
        var snap = try await loader.load(includeFleet: false, previous: nil)
        XCTAssertEqual(snap.sessions.filter(\.needsInput).map(\.title), [RealFleet.waitingTitle])
        func errored() -> [String] { snap.sessions.filter { ModeStatus(session: $0) == .error }.map(\.title) }
        XCTAssertEqual(errored(), [RealFleet.errorTitle])
        for _ in 0..<40 { snap = try await loader.load(includeFleet: false, previous: snap) }
        XCTAssertEqual(snap.sessions.filter(\.needsInput).count, 1)
        XCTAssertEqual(errored(), [RealFleet.errorTitle], "the offline droid stays errored")
    }
}
