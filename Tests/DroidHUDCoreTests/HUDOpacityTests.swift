import XCTest
@testable import DroidHUDCore

final class HUDOpacityTests: XCTestCase {
    func testDefaultIsOpaque() {
        XCTAssertEqual(HUDOpacity.default, 1)
        XCTAssertEqual(HUDOpacity.migrate(nil), 1)
    }

    func testUntouchedLegacyDefaultBecomesOpaque() {
        XCTAssertEqual(HUDOpacity.migrate(0.92), 1)
        XCTAssertEqual(HUDOpacity.migrate(0.920_000_01), 1)
    }

    func testUserChoicesAreKept() {
        XCTAssertEqual(HUDOpacity.migrate(0.6), 0.6)
        XCTAssertEqual(HUDOpacity.migrate(0.9), 0.9)
        XCTAssertEqual(HUDOpacity.migrate(1), 1)
    }

    func testOutOfRangeValuesAreClamped() {
        XCTAssertEqual(HUDOpacity.migrate(0.1), 0.35)
        XCTAssertEqual(HUDOpacity.migrate(3), 1)
        XCTAssertEqual(HUDOpacity.migrate(.nan), 1)
    }
}
