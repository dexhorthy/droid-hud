import Foundation
import XCTest
@testable import DroidHUDCore

final class ConstellationLayoutTests: XCTestCase {
    private static let sizes: [(String, CGRect)] = [
        ("strip", CGRect(x: 110, y: 0, width: 1090, height: 72)),
        ("column", CGRect(x: 0, y: 24, width: 220, height: 676)),
        ("compact", CGRect(x: 0, y: 20, width: 240, height: 220)),
        ("regular", CGRect(x: 0, y: 24, width: 420, height: 476)),
        ("large", CGRect(x: 0, y: 28, width: 900, height: 640)),
    ]

    private func makeNodes(_ count: Int, workstreams: Int = 4, machines: Int = 3) -> [ConstellationNode] {
        (0..<count).map { (i: Int) -> ConstellationNode in
            let ws: String? = i % 7 == 6 ? nil : "ws\(i % workstreams)"
            let machine: String? = i % 5 == 4 ? nil : "m\(i % machines)"
            let radius: CGFloat = ConstellationLayout.starRadius(tokens: i * 40_000)
            return ConstellationNode(id: "d\(i)", workstream: ws, machine: machine, order: Double(i), radius: radius)
        }
    }

    private func settled(_ nodes: [ConstellationNode], in rect: CGRect) -> ConstellationSimulation {
        let sim = ConstellationSimulation()
        sim.sync(nodes: nodes)
        sim.resize(to: rect)
        sim.settle()
        return sim
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    // MARK: Links

    func testLinksChainEachGroupWithoutDuplicates() {
        let nodes = [
            ConstellationNode(id: "a", workstream: "w", machine: "m", order: 3, radius: 3),
            ConstellationNode(id: "b", workstream: "w", machine: "m", order: 1, radius: 3),
            ConstellationNode(id: "c", workstream: "w", machine: nil, order: 2, radius: 3),
            ConstellationNode(id: "d", workstream: nil, machine: "m", order: 0, radius: 3),
            ConstellationNode(id: "e", workstream: "", machine: nil, order: 0, radius: 3),
        ]
        let links = ConstellationLayout.links(for: nodes)
        let ws = links.filter { $0.kind == .workstream }
        // Chain by order: b(1) - c(2) - a(3).
        XCTAssertEqual(Set(ws), [ConstellationLink(a: 1, b: 2, kind: .workstream), ConstellationLink(a: 2, b: 0, kind: .workstream)])
        // Machine chain d(0) - b(1) - a(3); b-a is not already linked, so both stay.
        let m = links.filter { $0.kind == .machine }
        XCTAssertEqual(Set(m), [ConstellationLink(a: 3, b: 1, kind: .machine), ConstellationLink(a: 1, b: 0, kind: .machine)])
        let pairs = links.map { [$0.a, $0.b] }
        XCTAssertEqual(Set(pairs).count, pairs.count)
        XCTAssertFalse(links.contains { $0.a == 4 || $0.b == 4 })
    }

    func testMachineLinkDroppedWhenWorkstreamAlreadyLinksPair() {
        let nodes = [
            ConstellationNode(id: "a", workstream: "w", machine: "m", order: 0, radius: 3),
            ConstellationNode(id: "b", workstream: "w", machine: "m", order: 1, radius: 3),
        ]
        XCTAssertEqual(ConstellationLayout.links(for: nodes), [ConstellationLink(a: 0, b: 1, kind: .workstream)])
    }

    func testLinkCountIsLinearForLargeGroups() {
        let nodes = (0..<60).map { ConstellationNode(id: "\($0)", workstream: "w", machine: nil, order: Double($0), radius: 3) }
        XCTAssertEqual(ConstellationLayout.links(for: nodes).count, 59)
    }

    // MARK: Simulation

    func testEmptyAndSingle() {
        let sim = settled([], in: Self.sizes[3].1)
        XCTAssertTrue(sim.isSettled)
        XCTAssertTrue(sim.positions.isEmpty)
        XCTAssertNil(sim.hit(.zero))

        let one = settled(makeNodes(1), in: Self.sizes[3].1)
        XCTAssertTrue(one.isSettled)
        XCTAssertEqual(one.positions.count, 1)
        XCTAssertTrue(one.bounds.contains(one.positions[0]))
    }

    func testSettlesInsideBoundsWithoutOverlapAtEverySize() {
        for (name, rect) in Self.sizes {
            for count in [1, 12, 60] {
                let sim = settled(makeNodes(count), in: rect)
                XCTAssertTrue(sim.isSettled, "\(name) \(count) did not settle")
                for (i, p) in sim.positions.enumerated() {
                    let r = sim.nodes[i].radius
                    XCTAssertTrue(p.x.isFinite && p.y.isFinite, "\(name) \(count)")
                    XCTAssertGreaterThanOrEqual(p.x - r, rect.minX - 0.01, "\(name) \(count) #\(i)")
                    XCTAssertLessThanOrEqual(p.x + r, rect.maxX + 0.01, "\(name) \(count) #\(i)")
                    XCTAssertGreaterThanOrEqual(p.y - r, rect.minY - 0.01, "\(name) \(count) #\(i)")
                    XCTAssertLessThanOrEqual(p.y + r, rect.maxY + 0.01, "\(name) \(count) #\(i)")
                }
                // 60 stars in a 72pt strip may touch; up to 12 must keep clear of each other.
                guard count <= 12 else { continue }
                for i in sim.positions.indices {
                    for j in sim.positions.indices where j > i {
                        let minD = sim.nodes[i].radius + sim.nodes[j].radius
                        XCTAssertGreaterThanOrEqual(dist(sim.positions[i], sim.positions[j]), minD, "\(name) \(i)-\(j) overlap")
                    }
                }
            }
        }
    }

    func testStripSpreadsAlongItsLength() {
        let rect = Self.sizes[0].1
        let sim = settled(makeNodes(12), in: rect)
        let xs = sim.positions.map(\.x)
        XCTAssertGreaterThan(xs.max()! - xs.min()!, rect.width * 0.4)
        let column = settled(makeNodes(12), in: Self.sizes[1].1)
        let ys = column.positions.map(\.y)
        XCTAssertGreaterThan(ys.max()! - ys.min()!, Self.sizes[1].1.height * 0.4)
    }

    func testLinkedStarsSitCloserThanStrangers() {
        let sim = settled(makeNodes(12), in: Self.sizes[4].1)
        let linked = Set(sim.links.filter { $0.kind == .workstream }.map { [$0.a, $0.b] })
        var inside: [CGFloat] = [], outside: [CGFloat] = []
        for i in sim.positions.indices {
            for j in sim.positions.indices where j > i {
                let d = dist(sim.positions[i], sim.positions[j])
                if linked.contains([i, j]) { inside.append(d) } else if sim.nodes[i].workstream != sim.nodes[j].workstream { outside.append(d) }
            }
        }
        let mean = { (a: [CGFloat]) in a.reduce(0, +) / CGFloat(a.count) }
        XCTAssertLessThan(mean(inside), mean(outside) * 0.7)
    }

    func testDeterministic() {
        let a = settled(makeNodes(12), in: Self.sizes[3].1)
        let b = settled(makeNodes(12), in: Self.sizes[3].1)
        XCTAssertEqual(a.positions, b.positions)
    }

    func testDraggedStarStaysPinnedAndOthersFollow() {
        let sim = settled(makeNodes(12), in: Self.sizes[4].1)
        let target = CGPoint(x: 120, y: 120)
        let before = sim.positions
        sim.drag("d0", to: target)
        XCTAssertFalse(sim.isSettled)
        for _ in 0..<40 { sim.tick() }
        sim.endDrag()
        sim.settle()
        XCTAssertTrue(sim.isSettled)
        XCTAssertEqual(sim.position(of: "d0"), target)
        XCTAssertEqual(sim.pinnedIDs, ["d0"])
        XCTAssertNotEqual(sim.positions, before)

        sim.releaseAll()
        XCTAssertTrue(sim.pinnedIDs.isEmpty)
        XCTAssertFalse(sim.isSettled)
    }

    func testDragClampsToBounds() {
        let rect = Self.sizes[2].1
        let sim = settled(makeNodes(3), in: rect)
        sim.drag("d1", to: CGPoint(x: -500, y: 9999))
        let p = sim.position(of: "d1")!
        XCTAssertTrue(rect.contains(p))
    }

    func testSyncKeepsKnownStarsAndPlacesNewOnesNearTheirGroup() {
        let rect = Self.sizes[4].1
        let nodes = makeNodes(12)
        let sim = settled(nodes, in: rect)
        sim.drag("d2", to: CGPoint(x: 200, y: 200)); sim.endDrag()
        let before = Dictionary(uniqueKeysWithValues: sim.nodes.map { ($0.id, sim.position(of: $0.id)!) })
        let newcomer = ConstellationNode(id: "new", workstream: "ws1", machine: nil, order: 99, radius: 3)
        XCTAssertTrue(sim.sync(nodes: nodes + [newcomer]))
        XCTAssertFalse(sim.sync(nodes: nodes + [newcomer]))
        for (id, p) in before { XCTAssertEqual(sim.position(of: id), p, id) }
        XCTAssertEqual(sim.pinnedIDs, ["d2"])
        let mate = sim.links.first { $0.a == 12 || $0.b == 12 }!
        let j = mate.a == 12 ? mate.b : mate.a
        XCTAssertLessThan(dist(sim.positions[12], sim.positions[j]), sim.spacing)
        XCTAssertFalse(sim.isSettled)

        // Removing stars drops them and their pins cleanly.
        sim.sync(nodes: Array(nodes.prefix(2)))
        XCTAssertEqual(sim.positions.count, 2)
        XCTAssertTrue(sim.pinnedIDs.isEmpty)
        sim.settle()
        XCTAssertTrue(sim.isSettled)
    }

    func testResizeScalesTheShape() {
        let sim = settled(makeNodes(12), in: CGRect(x: 0, y: 0, width: 400, height: 400))
        let p = sim.positions[3]
        sim.resize(to: CGRect(x: 0, y: 0, width: 800, height: 400))
        XCTAssertEqual(sim.positions[3].x, p.x * 2, accuracy: 8)
        XCTAssertEqual(sim.positions[3].y, p.y, accuracy: 8)
    }

    func testHitPicksNearestStarWithinSlop() {
        let sim = settled(makeNodes(12), in: Self.sizes[4].1)
        let p = sim.position(of: "d5")!
        XCTAssertEqual(sim.hit(CGPoint(x: p.x + 1, y: p.y)), "d5")
        XCTAssertNil(sim.hit(CGPoint(x: -100, y: -100)))
    }

    func testClustersNameGroupsOfTwoOrMore() {
        let sim = settled(makeNodes(12), in: Self.sizes[4].1)
        let clusters = sim.clusters()
        XCTAssertEqual(clusters.map(\.name), ["ws0", "ws1", "ws2", "ws3"])
        for c in clusters {
            let members = sim.nodes.indices.filter { sim.nodes[$0].workstream == c.name }
            XCTAssertEqual(c.count, members.count)
            XCTAssertTrue(members.allSatisfy { sim.positions[$0].y - sim.nodes[$0].radius >= c.top.y - 0.001 })
        }
    }

    func testTickPerformanceAtSixtyStars() {
        let sim = ConstellationSimulation()
        sim.sync(nodes: makeNodes(60))
        sim.resize(to: Self.sizes[4].1)
        let start = Date()
        for _ in 0..<100 { sim.tick() }
        // 100 ticks is ~3s of animation; generous ceiling for debug builds on CI.
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)
    }

    // MARK: Helpers

    func testStarRadiusGrowsWithTokensAndIsBounded() {
        XCTAssertEqual(ConstellationLayout.starRadius(tokens: nil), 3)
        XCTAssertEqual(ConstellationLayout.starRadius(tokens: 0), 2.5)
        XCTAssertLessThan(ConstellationLayout.starRadius(tokens: 10_000), ConstellationLayout.starRadius(tokens: 1_000_000))
        XCTAssertLessThanOrEqual(ConstellationLayout.starRadius(tokens: Int.max), 7)
        XCTAssertEqual(ConstellationLayout.starRadius(tokens: 0, scale: 2), 5)
    }

    func testBrightnessDecaysWithIdleTime() {
        let now = Date()
        XCTAssertEqual(ConstellationLayout.brightness(lastActivity: now, now: now), 1)
        XCTAssertEqual(ConstellationLayout.brightness(lastActivity: now.addingTimeInterval(-900), now: now), 0.5, accuracy: 1e-9)
        XCTAssertEqual(ConstellationLayout.brightness(lastActivity: now.addingTimeInterval(-86400), now: now), 0.3)
        XCTAssertEqual(ConstellationLayout.brightness(lastActivity: now.addingTimeInterval(60), now: now), 1)
    }

    func testTwinkleAndRippleStayInRange() {
        for t in stride(from: 0.0, to: 10, by: 0.37) {
            let v = ConstellationLayout.twinkle(id: "x", time: t)
            XCTAssertTrue((0...1).contains(v))
            let r = ConstellationLayout.ripple(time: t)
            XCTAssertTrue(r >= 0 && r < 1)
        }
        XCTAssertNotEqual(ConstellationLayout.twinkle(id: "a", time: 1), ConstellationLayout.twinkle(id: "b", time: 1))
    }

    func testTruncateAndAge() {
        XCTAssertEqual(ConstellationLayout.truncate("short", max: 10), "short")
        XCTAssertEqual(ConstellationLayout.truncate("refactor the parser", max: 10), "refactor…")
        XCTAssertEqual(ConstellationLayout.truncate("abc", max: 1), "…")
        XCTAssertEqual(ConstellationLayout.truncate("abc", max: 0), "")
        let now = Date()
        XCTAssertEqual(ConstellationLayout.age(since: nil, now: now), "—")
        XCTAssertEqual(ConstellationLayout.age(since: now, now: now), "now")
        XCTAssertEqual(ConstellationLayout.age(since: now.addingTimeInterval(-42), now: now), "42s")
        XCTAssertEqual(ConstellationLayout.age(since: now.addingTimeInterval(-720), now: now), "12m")
        XCTAssertEqual(ConstellationLayout.age(since: now.addingTimeInterval(-3 * 3600), now: now), "3h")
        XCTAssertEqual(ConstellationLayout.age(since: now.addingTimeInterval(-2 * 86400), now: now), "2d")
    }

    func testLabelSideAndDust() {
        let r = CGRect(x: 0, y: 0, width: 400, height: 100)
        XCTAssertEqual(ConstellationLayout.labelSide(for: CGPoint(x: 50, y: 50), in: r), .trailing)
        XCTAssertEqual(ConstellationLayout.labelSide(for: CGPoint(x: 390, y: 50), in: r), .leading)
        let dust = ConstellationLayout.dust(count: 30, in: r)
        XCTAssertEqual(dust.count, 30)
        XCTAssertTrue(dust.allSatisfy { r.contains($0) })
        XCTAssertEqual(dust, ConstellationLayout.dust(count: 30, in: r))
        XCTAssertTrue(ConstellationLayout.dust(count: 5, in: .zero).isEmpty)
        XCTAssertEqual(ConstellationLayout.stableHash("abc"), ConstellationLayout.stableHash("abc"))
    }
}
