import XCTest
@testable import DroidHUDCore

final class ModeShortlistTests: XCTestCase {
    func testSplitKeepsEveryViewAndOrdersTheFeaturedOnes() {
        let ids = ["air-traffic", "cards", "list", "radar", "zen", "overworld", "strip", "dots"]
        let s = ModeShortlist.split(ids)
        XCTAssertEqual(s.featured, ["overworld", "radar", "cards", "list", "strip"])
        XCTAssertEqual(s.more, ["air-traffic", "zen", "dots"])
        XCTAssertEqual(Set(s.featured + s.more), Set(ids), "nothing is dropped")
    }

    func testTheListsAreDistinct() {
        XCTAssertEqual(ModeShortlist.shortlist.count, 9, "one per ⌘1–⌘9")
        XCTAssertEqual(ModeShortlist.utilities.count, 6)
        XCTAssertEqual(Set(ModeShortlist.featured).count, 15)
    }
}
