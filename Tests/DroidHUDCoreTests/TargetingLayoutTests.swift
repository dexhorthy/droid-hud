import XCTest
@testable import DroidHUDCore

final class TargetingLayoutTests: XCTestCase {
    func testPriorityPutsNeedsYouFirstThenLongestWaiting() {
        let c = [TargetingCandidate(id: "w", status: .working, age: 10),
                 TargetingCandidate(id: "q1", status: .waiting, age: 30),
                 TargetingCandidate(id: "q2", status: .waiting, age: 300),
                 TargetingCandidate(id: "e", status: .error, age: 5),
                 TargetingCandidate(id: "d", status: .done, age: 1)]
        XCTAssertEqual(TargetingLayout.priority(c), ["q2", "q1", "e", "w", "d"])
    }

    func testPriorityIsStableForTies() {
        let c = [TargetingCandidate(id: "b", status: .idle, age: nil), TargetingCandidate(id: "a", status: .idle, age: nil)]
        XCTAssertEqual(TargetingLayout.priority(c), ["a", "b"])
    }

    func testLockWrapsBothWays() {
        let q = ["a", "b", "c"]
        XCTAssertEqual(TargetingLayout.lock(q, offset: 0), "a")
        XCTAssertEqual(TargetingLayout.lock(q, offset: 4), "b")
        XCTAssertEqual(TargetingLayout.lock(q, offset: -1), "c")
        XCTAssertNil(TargetingLayout.lock([], offset: 2))
    }

    func testPositionsStayInsideAndAreDistinct() {
        for n in [1, 12, 60] {
            let ids = ModeDroid.demo(count: n).map(\.id)
            for rect in [CGRect(x: 0, y: 0, width: 800, height: 500), CGRect(x: 10, y: 5, width: 600, height: 40),
                         CGRect(x: 0, y: 0, width: 200, height: 600)] {
                let p = TargetingLayout.positions(ids, in: rect)
                XCTAssertEqual(p.count, n)
                for q in p.values { XCTAssertTrue(rect.contains(q), "\(q) outside \(rect)") }
                XCTAssertEqual(Set(p.values.map { "\(Int($0.x))-\(Int($0.y))" }).count, n)
            }
        }
    }

    func testPositionsAreDeterministic() {
        let ids = ModeDroid.demo.map(\.id)
        let r = CGRect(x: 0, y: 0, width: 400, height: 300)
        XCTAssertEqual(TargetingLayout.positions(ids, in: r), TargetingLayout.positions(ids, in: r))
        XCTAssertTrue(TargetingLayout.positions([], in: r).isEmpty)
    }

    func testReticleRadiusIsClamped() {
        XCTAssertEqual(TargetingLayout.reticleRadius(for: CGSize(width: 900, height: 40)), 14)
        XCTAssertEqual(TargetingLayout.reticleRadius(for: CGSize(width: 2000, height: 2000)), 56)
    }

    func testAgeLabels() {
        XCTAssertEqual(TargetingLayout.ageLabel(nil), "—")
        XCTAssertEqual(TargetingLayout.ageLabel(2), "now")
        XCTAssertEqual(TargetingLayout.ageLabel(125), "2m")
        XCTAssertEqual(TargetingLayout.ageLabel(7200), "2h")
    }

    func testHitTest() {
        let pts = ["a": CGPoint(x: 0, y: 0), "b": CGPoint(x: 20, y: 0)]
        XCTAssertEqual(TargetingLayout.hitTest(pts, at: CGPoint(x: 18, y: 1), tolerance: 5), "b")
        XCTAssertNil(TargetingLayout.hitTest(pts, at: CGPoint(x: 10, y: 10), tolerance: 5))
    }
}
