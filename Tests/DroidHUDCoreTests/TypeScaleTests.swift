import XCTest
@testable import DroidHUDCore

final class TypeScaleTests: XCTestCase {
    func testFourStepsNothingUnderTen() {
        XCTAssertEqual(TypeStep.allCases.map(\.size), [10, 13, 15, 28])
        XCTAssertTrue(TypeStep.allCases.allSatisfy { $0.size >= 10 })
        XCTAssertEqual(TypeStep.allCases.filter(\.isMono), [.label], "mono is for labels only")
        XCTAssertEqual(TypeStep.allCases.filter(\.isUppercase), [.label])
        XCTAssertEqual(TypeStep.label.tracking, 1.4, accuracy: 1e-9)
    }

    func testAttentionIsEmptyOnACalmFleet() {
        XCTAssertEqual(ModeAttention.waiting(ModeDroid.realFleet()), [])
        XCTAssertEqual(ModeAttention.waiting([]), [])
    }

    func testAttentionListsWaitingDroidsLongestWaitFirst() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let droids = [
            ModeDroid(id: "a", title: "A", status: .waiting, lastActivity: now.addingTimeInterval(-60)),
            ModeDroid(id: "b", title: "B", status: .working, lastActivity: now.addingTimeInterval(-900)),
            ModeDroid(id: "c", title: "C", status: .waiting, lastActivity: now.addingTimeInterval(-600)),
            ModeDroid(id: "d", title: "D", status: .waiting),
        ]
        XCTAssertEqual(ModeAttention.waiting(droids).map(\.id), ["c", "a", "d"])
        XCTAssertEqual(ModeAttention.waiting(ModeDroid.realFleet(waiting: true)).map(\.title), [RealFleet.waitingTitle])
    }
}
