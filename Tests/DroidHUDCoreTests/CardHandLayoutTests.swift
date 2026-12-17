import XCTest
@testable import DroidHUDCore

final class CardHandLayoutTests: XCTestCase {
    private let sizes: [CGSize] = HUDSizePreset.allCases.compactMap { p in p.size.map { CGSize(width: $0.width, height: $0.height) } }

    func testEveryCardInsideEverySizeFor0To60() {
        for size in sizes {
            let strip = size.height <= 140
            for count in [0, 1, 12, 60] {
                let statuses = ModeDroid.demo(count: count).map(\.status)
                let l = CardHandLayout.layout(statuses: statuses, in: size, strip: strip)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01)
                for c in l.board + l.hand { XCTAssertTrue(bounds.contains(c.rect), "\(size) \(count) \(c.rect)") }
                XCTAssertTrue(bounds.contains(l.grave))
                XCTAssertEqual(l.board.count + l.hand.count + l.graveCount, count)
            }
        }
    }

    func testZonesSplitByStatus() {
        XCTAssertEqual(CardHandLayout.zone(.working), .board)
        XCTAssertEqual(CardHandLayout.zone(.error), .board)
        XCTAssertEqual(CardHandLayout.zone(.waiting), .hand)
        XCTAssertEqual(CardHandLayout.zone(.idle), .hand)
        XCTAssertEqual(CardHandLayout.zone(.done), .graveyard)
        XCTAssertEqual(CardHandLayout.boardOrder([.working, .error, .done, .working]), [1, 0, 3])
        XCTAssertEqual(CardHandLayout.handOrder([.waiting, .idle, .waiting]), [1, 0, 2])
    }

    func testCardsThatNeedYouAreRaisedAndOnTop() {
        let l = CardHandLayout.layout(statuses: [.idle, .waiting, .idle, .waiting], in: CGSize(width: 396, height: 470))
        let raised = l.hand.filter(\.raised), flat = l.hand.filter { !$0.raised }
        XCTAssertEqual(raised.count, 2)
        XCTAssertLessThan(raised[0].rect.minY, flat[0].rect.minY)
        XCTAssertEqual(l.hand.suffix(2).map(\.raised), [true, true])
    }

    func testBoardGridNeverOverlaps() {
        let rects = CardHandLayout.grid(count: 45, in: CGRect(x: 0, y: 0, width: 396, height: 280), maxWidth: 72)
        XCTAssertEqual(rects.count, 45)
        for (i, a) in rects.enumerated() { for b in rects[(i + 1)...] { XCTAssertFalse(a.intersects(b)) } }
    }

    func testStats() {
        let now = Date(timeIntervalSince1970: 10_000)
        let s = CardHandLayout.stats(status: .working, progress: 0.5, tokens: 120_000, lastActivity: now.addingTimeInterval(-1300), now: now)
        XCTAssertEqual(s, .init(cost: 3, attack: 5, health: 4))
        XCTAssertEqual(CardHandLayout.stats(status: .error, progress: nil, tokens: nil, lastActivity: now, now: now),
                       .init(cost: nil, attack: 0, health: 0))
        // Live sessions carry no progress: attack falls back to age on a doubling scale, so droids that have run
        // for half an hour, three hours and five hours read differently.
        func attack(ageMinutes m: Double) -> Int {
            CardHandLayout.stats(status: .working, progress: nil, tokens: nil,
                                 startedAt: now.addingTimeInterval(-m * 60), lastActivity: now, now: now).attack
        }
        XCTAssertEqual([0.5, 3, 21.7, 30, 180, 300].map(attack), [1, 2, 5, 5, 8, 9])
        // Health falls on a doubling scale too: fresh, a few minutes quiet and an hour quiet differ.
        func health(quietMinutes m: Double) -> Int {
            CardHandLayout.stats(status: .working, progress: nil, tokens: nil,
                                 lastActivity: now.addingTimeInterval(-m * 60), now: now).health
        }
        XCTAssertEqual([0.5, 1.5, 3, 10, 45, 90].map(health), [9, 8, 7, 5, 3, 2])
        XCTAssertEqual(CardHandLayout.stats(status: .working, progress: nil, tokens: nil,
                                            startedAt: now.addingTimeInterval(-99_999), lastActivity: now, now: now).attack, 9)
        XCTAssertEqual(CardHandLayout.stats(status: .working, progress: 0.2, tokens: nil,
                                            startedAt: now.addingTimeInterval(-99_999), lastActivity: now, now: now).attack, 2)
        XCTAssertEqual(CardHandLayout.stats(status: .idle, progress: nil, tokens: 9_000_000, lastActivity: now.addingTimeInterval(-99_999), now: now).cost, 9)
        XCTAssertEqual(CardHandLayout.stats(status: .idle, progress: nil, tokens: nil, lastActivity: now.addingTimeInterval(-99_999), now: now).health, 1)
    }
}
