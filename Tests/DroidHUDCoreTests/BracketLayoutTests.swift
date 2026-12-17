import XCTest
@testable import DroidHUDCore

final class BracketLayoutTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func fleet(_ n: Int) -> [BracketInput] {
        let statuses = BracketStatus.allCases
        return (0..<n).map { (i: Int) -> BracketInput in
            let p: Double? = i % 3 == 0 ? nil : Double(i % 10) / 10
            let started: Date = now.addingTimeInterval(-Double(i) * 300)
            return BracketInput(id: "d\(i)", status: statuses[i % statuses.count], progress: p, startedAt: started)
        }
    }

    let sizes: [(CGSize, BracketArrangement)] = [
        (.init(width: 900, height: 60), .strip), (.init(width: 220, height: 700), .ladder),
        (.init(width: 240, height: 240), .round), (.init(width: 420, height: 520), .bracket),
        (.init(width: 800, height: 600), .bracket),
    ]

    func testArrangementBySize() {
        for (size, expected) in sizes { XCTAssertEqual(BracketLayout.arrangement(size), expected, "\(size)") }
    }

    func testRoundsByProgressAndDoneIsAWinner() {
        XCTAssertEqual(BracketLayout.round(.init(id: "a", status: .working, progress: 0), now: now), 0)
        XCTAssertEqual(BracketLayout.round(.init(id: "a", status: .working, progress: 0.3), now: now), 1)
        XCTAssertEqual(BracketLayout.round(.init(id: "a", status: .working, progress: 0.6), now: now), 2)
        XCTAssertEqual(BracketLayout.round(.init(id: "a", status: .working, progress: 1), now: now), 3)
        XCTAssertNil(BracketLayout.round(.init(id: "a", status: .done, progress: 0.2), now: now))
        XCTAssertEqual(BracketLayout.round(.init(id: "a", status: .working), now: now), 0)
    }

    func testDroidsWithoutProgressAreSeededByAgeIntoABracketShape() {
        // 15 long-running droids with no progress figure: 8 / 4 / 2 / 1 from youngest to oldest.
        let field = (0..<15).map {
            BracketInput(id: "d\($0)", status: .working, startedAt: now.addingTimeInterval(-3600 * Double(3 + $0)))
        }
        let b = BracketLayout.layout(field, size: .init(width: 800, height: 600), arrangement: .bracket, now: now)
        XCTAssertEqual(b.rounds.map(\.droids), [8, 4, 2, 1])
        XCTAssertEqual(b.match(containing: "d14")?.round, 3)
        XCTAssertEqual(b.match(containing: "d0")?.round, 0)
        let idle = BracketInput(id: "i", status: .idle, startedAt: now.addingTimeInterval(-36_000))
        let one = BracketLayout.layout([idle, field[14]], size: .init(width: 800, height: 600), arrangement: .bracket, now: now)
        XCTAssertEqual(one.match(containing: "i")?.round, 0)
        XCTAssertEqual(one.match(containing: "d14")?.round, 0)
    }

    func testPairsPutNeedsYouFirstAndLeaveAByeLast() {
        let p = BracketLayout.pairs([.init(id: "a", status: .working), .init(id: "b", status: .waiting),
                                     .init(id: "c", status: .idle)])
        XCTAssertEqual(p.map { $0.map(\.id) }, [["b", "a"], ["c"]])
    }

    func testCurrentRoundPrefersAwaitingRef() {
        let r: [[BracketInput]] = [[.init(id: "a", status: .working), .init(id: "b", status: .working)],
                                   [], [.init(id: "c", status: .waiting)], []]
        XCTAssertEqual(BracketLayout.current(r), 2)
        XCTAssertEqual(BracketLayout.current([[], [.init(id: "x", status: .working)], [], []]), 1)
        XCTAssertEqual(BracketLayout.current([[], [], [], []]), 0)
    }

    func testEveryDroidIsAccountedForAndFramesStayInBounds() {
        for (size, arrangement) in sizes {
            for n in [0, 1, 12, 60] {
                let b = BracketLayout.layout(fleet(n), size: size, arrangement: arrangement, now: now)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
                for m in b.matches {
                    let inside = m.frame.minX >= bounds.minX && m.frame.maxX <= bounds.maxX
                        && m.frame.minY >= bounds.minY && m.frame.maxY <= bounds.maxY
                    XCTAssertTrue(inside, "\(arrangement) \(n) \(m.id) \(m.frame)")
                    XCTAssertTrue((1...2).contains(m.members.count))
                }
                for (a, c) in zip(b.matches, b.matches.dropFirst()) where a.round == c.round {
                    XCTAssertFalse(a.frame.intersects(c.frame), "\(arrangement) \(n) \(a.id) \(c.id)")
                }
                let inMatches = b.matches.reduce(0) { $0 + $1.members.count }
                let roundDroids = b.rounds.reduce(0) { $0 + $1.droids }
                XCTAssertEqual(roundDroids + b.winners.count, n)
                if arrangement == .bracket || arrangement == .ladder {
                    let hiddenMatches = b.rounds.reduce(0) { $0 + $1.hidden }
                    XCTAssertEqual(b.matches.count + hiddenMatches, b.rounds.reduce(0) { $0 + $1.matchCount })
                    XCTAssertEqual(b.winnerRows.count + b.winnersHidden, b.winners.count)
                } else {
                    XCTAssertTrue(b.matches.allSatisfy { $0.round == b.current })
                    XCTAssertEqual(b.matches.count + b.rounds[b.current].hidden, b.rounds[b.current].matchCount)
                }
                XCTAssertLessThanOrEqual(inMatches, n)
            }
        }
    }

    func testAwaitingRefMatches() {
        let inputs = [BracketInput(id: "w", status: .waiting, progress: 0.6), .init(id: "x", status: .working, progress: 0.6)]
        let b = BracketLayout.layout(inputs, size: .init(width: 420, height: 520), arrangement: .bracket, now: now)
        XCTAssertEqual(b.match(containing: "w")?.awaitingRef, true)
        XCTAssertEqual(b.match(containing: "w")?.round, 2)
        XCTAssertEqual(b.rounds[2].awaitingRef, 1)
        XCTAssertEqual(b.current, 2)
    }

    func testBracketLinesJoinPairsInTheGutter() {
        let inputs = (0..<4).map { BracketInput(id: "d\($0)", status: .working, progress: 0) }
        let b = BracketLayout.layout(inputs, size: .init(width: 800, height: 600), arrangement: .bracket, now: now)
        XCTAssertEqual(b.matches.count, 2)
        XCTAssertEqual(b.segments.count, 4)
        let vertical = b.segments.filter { $0.from.x == $0.to.x }
        XCTAssertEqual(vertical.count, 1)
        XCTAssertGreaterThan(vertical[0].from.x, b.matches[0].frame.maxX)
        XCTAssertLessThan(vertical[0].from.x, b.rounds[1].header.minX)
    }
}
