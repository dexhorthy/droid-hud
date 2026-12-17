import XCTest
@testable import DroidHUDCore

final class StableSortTests: XCTestCase {
    func droid(_ id: String, _ state: DroidState, created: TimeInterval, updated: TimeInterval) -> DroidSession {
        DroidSession(id: id, title: id, status: .running, state: state,
                     createdAt: Date(timeIntervalSince1970: created), updatedAt: Date(timeIntervalSince1970: updated))
    }

    func testRefreshThatOnlyBumpsLastUpdatedKeepsRunningOrder() {
        let before = [droid("a", .running, created: 100, updated: 500),
                      droid("b", .running, created: 300, updated: 400),
                      droid("c", .running, created: 200, updated: 300),
                      droid("d", .idle, created: 50, updated: 60)]
        let order = SessionSort.attention.sort(before).map(\.id)
        XCTAssertEqual(order, ["b", "c", "a", "d"], "running droids newest-started first, idle after")

        // Next refresh: every running droid did more work, in a different order than before.
        var after = before
        after[0].updatedAt = Date(timeIntervalSince1970: 900)
        after[1].updatedAt = Date(timeIntervalSince1970: 700)
        after[2].updatedAt = Date(timeIntervalSince1970: 950)
        XCTAssertEqual(SessionSort.attention.sort(after.shuffled()).map(\.id), order)
    }

    func testSameStartTimeFallsBackToId() {
        let s = [droid("z", .running, created: 100, updated: 1), droid("m", .running, created: 100, updated: 2)]
        XCTAssertEqual(SessionSort.attention.sort(s).map(\.id), ["m", "z"])
        XCTAssertEqual(SessionSort.attention.sort(s.reversed()).map(\.id), ["m", "z"])
    }

    func testStateChangeStillMovesACard() {
        var s = [droid("a", .running, created: 300, updated: 10), droid("b", .running, created: 100, updated: 10)]
        XCTAssertEqual(SessionSort.attention.sort(s).map(\.id), ["a", "b"])
        s[1].state = .needsInput
        XCTAssertEqual(SessionSort.attention.sort(s).map(\.id), ["b", "a"])
    }
}
