import XCTest
@testable import DroidHUDCore

final class TerminalLayoutTests: XCTestCase {
    let now = ModeDroid.demoNow

    func testEmpty() {
        XCTAssertTrue(TerminalLayout.lines([], now: now, count: 10).isEmpty)
        XCTAssertTrue(TerminalLayout.lines(ModeDroid.demo, now: now, count: 0).isEmpty)
    }

    func testCountAndOrder() {
        let lines = TerminalLayout.lines(ModeDroid.demo, now: now, count: 20)
        XCTAssertEqual(lines.count, 20)
        XCTAssertEqual(lines.map(\.time), lines.map(\.time).sorted())
        XCTAssertTrue(lines.allSatisfy { $0.time <= now })
    }

    func testDeterministic() {
        XCTAssertEqual(TerminalLayout.lines(ModeDroid.demo, now: now, count: 30),
                       TerminalLayout.lines(ModeDroid.demo, now: now, count: 30))
    }

    func testSingleWorkingDroidKeepsTailing() {
        let d = ModeDroid(id: "x", title: "One", status: .working)
        let a = TerminalLayout.lines([d], now: now, count: 5)
        let b = TerminalLayout.lines([d], now: now.addingTimeInterval(30), count: 5)
        XCTAssertEqual(a.count, 5)
        XCTAssertGreaterThan(b.last!.time, a.last!.time)
    }

    func testWaitingDroidEndsWithItsStatusLine() {
        let d = ModeDroid(id: "w", title: "Waits", status: .waiting, lastActivity: now.addingTimeInterval(-5))
        let lines = TerminalLayout.lines([d], now: now, count: 4)
        XCTAssertEqual(lines.last?.status, .waiting)
        XCTAssertEqual(lines.last?.tag, "WAIT")
        XCTAssertTrue(lines.dropLast().allSatisfy { $0.status == .working })
    }

    func testWaitingDroidRepeatsReminders() {
        let d = ModeDroid(id: "w", title: "Waits", status: .waiting, lastActivity: now.addingTimeInterval(-100))
        let lines = TerminalLayout.lines([d], now: now, count: 10).filter { $0.status == .waiting }
        XCTAssertEqual(lines.count, 3) // the status line, then reminders at +45s and +90s
        XCTAssertTrue(lines.last!.message.hasPrefix("still waiting"))
    }

    func testSixtyDroids() {
        let lines = TerminalLayout.lines(ModeDroid.demo(count: 60), now: now, count: 40)
        XCTAssertEqual(lines.count, 40)
    }

    func testVisibleCount() {
        XCTAssertEqual(TerminalLayout.visibleCount(height: 100, lineHeight: 16, reserved: 20), 5)
        XCTAssertEqual(TerminalLayout.visibleCount(height: 10, lineHeight: 16, reserved: 20), 0)
    }

    func testTitleWidthGrowsWithTheRowWithinBounds() {
        XCTAssertEqual(TerminalLayout.titleWidth(rowWidth: 216, minimum: 84), 86)
        XCTAssertEqual(TerminalLayout.titleWidth(rowWidth: 150, minimum: 84), 84)
        XCTAssertEqual(TerminalLayout.titleWidth(rowWidth: 396, minimum: 120), 158)
        XCTAssertEqual(TerminalLayout.titleWidth(rowWidth: 2000, minimum: 180), 300)
    }
}
