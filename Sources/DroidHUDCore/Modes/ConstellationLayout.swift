import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// Force-directed layout for the Constellation view: droids are stars, linked into constellations by
// shared workstream (solid) and shared machine (dashed). Pure Foundation so it builds and tests on Linux.

public enum ConstellationLinkKind: String, Sendable, CaseIterable {
    case workstream, machine
}

public struct ConstellationLink: Hashable, Sendable {
    public let a: Int
    public let b: Int
    public let kind: ConstellationLinkKind

    public init(a: Int, b: Int, kind: ConstellationLinkKind) {
        self.a = min(a, b)
        self.b = max(a, b)
        self.kind = kind
    }
}

public struct ConstellationNode: Hashable, Sendable {
    public let id: String
    public let workstream: String?
    public let machine: String?
    /// Sort key inside a constellation, usually the start time, so each chain reads oldest to newest.
    public let order: Double
    public let radius: CGFloat

    public init(id: String, workstream: String?, machine: String?, order: Double, radius: CGFloat) {
        self.id = id
        self.workstream = workstream
        self.machine = machine
        self.order = order
        self.radius = radius
    }
}

public struct ConstellationCluster: Equatable, Sendable {
    public let name: String
    public let centroid: CGPoint
    /// Highest point of the cluster (smallest y, star radius included); the name sits just above it.
    public let top: CGPoint
    public let count: Int
}

public enum ConstellationLabelSide: Sendable { case leading, trailing }

public enum ConstellationLayout {
    /// Links groupmates as a chain sorted by `order` (then id) instead of a clique, so 60 droids in one
    /// workstream make 59 lines, not 1770, and the shape reads like a constellation figure.
    /// Machine links that would duplicate a workstream link are dropped.
    public static func links(for nodes: [ConstellationNode]) -> [ConstellationLink] {
        var result: [ConstellationLink] = []
        var seen = Set<ConstellationLink>()
        var pairs = Set<[Int]>()
        for kind in ConstellationLinkKind.allCases {
            var groups: [String: [Int]] = [:]
            for (i, n) in nodes.enumerated() {
                let key = kind == .workstream ? n.workstream : n.machine
                guard let key, !key.isEmpty else { continue }
                groups[key, default: []].append(i)
            }
            for key in groups.keys.sorted() {
                let members = groups[key]!.sorted {
                    nodes[$0].order != nodes[$1].order ? nodes[$0].order < nodes[$1].order : nodes[$0].id < nodes[$1].id
                }
                guard members.count > 1 else { continue }
                for k in 1..<members.count {
                    let link = ConstellationLink(a: members[k - 1], b: members[k], kind: kind)
                    let pair = [link.a, link.b]
                    guard !pairs.contains(pair), !seen.contains(link) else { continue }
                    pairs.insert(pair)
                    seen.insert(link)
                    result.append(link)
                }
            }
        }
        return result
    }

    /// Star size grows with token usage on a log scale: about 3pt for a fresh droid, 7pt at millions.
    public static func starRadius(tokens: Int?, scale: CGFloat = 1) -> CGFloat {
        guard let tokens else { return 3 * scale }
        let t = Double(max(tokens, 0))
        return CGFloat(2.5 + min(4.5, 1.2 * log10(1 + t / 1000))) * scale
    }

    /// Apparent brightness from recency: 1 when active now, halving every `halfLife`, floored at 0.3.
    public static func brightness(lastActivity: Date?, now: Date, halfLife: TimeInterval = 900) -> Double {
        guard let lastActivity else { return 0.45 }
        let age = max(0, now.timeIntervalSince(lastActivity))
        return max(0.3, pow(0.5, age / halfLife))
    }

    /// Slow, per-star twinkle in 0...1; each id has its own phase and period so stars never pulse in sync.
    public static func twinkle(id: String, time: TimeInterval) -> Double {
        let h = stableHash(id)
        let period = 2.4 + Double(h % 1000) / 1000 * 1.8
        let phase = Double((h >> 10) % 1000) / 1000
        return 0.5 + 0.5 * sin(2 * .pi * (time / period + phase))
    }

    /// Ripple phase in 0..<1 for a star that needs you.
    public static func ripple(time: TimeInterval, period: TimeInterval = 2.2) -> Double {
        let p = (time / period).truncatingRemainder(dividingBy: 1)
        return p < 0 ? p + 1 : p
    }

    public static func truncate(_ s: String, max: Int) -> String {
        guard max > 0 else { return "" }
        guard s.count > max else { return s }
        if max == 1 { return "…" }
        return String(s.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Compact age: "now", "42s", "12m", "3h", "2d".
    public static func age(since date: Date?, now: Date) -> String {
        guard let date else { return "—" }
        let s = Int(max(0, now.timeIntervalSince(date)))
        if s < 5 { return "now" }
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h" }
        return "\(s / 86400)d"
    }

    /// Labels go on the side with more room so they stay inside `bounds`.
    public static func labelSide(for p: CGPoint, in bounds: CGRect) -> ConstellationLabelSide {
        p.x > bounds.midX + bounds.width * 0.2 ? .leading : .trailing
    }

    /// Faint background star dust, deterministic for a given size.
    public static func dust(count: Int, in rect: CGRect, seed: UInt64 = 7) -> [CGPoint] {
        guard count > 0, rect.width > 0, rect.height > 0 else { return [] }
        var rng = SplitMix(seed: seed)
        return (0..<count).map { _ in
            CGPoint(x: rect.minX + CGFloat(rng.unit()) * rect.width, y: rect.minY + CGFloat(rng.unit()) * rect.height)
        }
    }

    /// FNV-1a: stable across launches, unlike `hashValue`.
    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01b3
        }
        return h
    }

    struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    }
}

/// A small d3-style simulation: link springs, short-range repulsion, anisotropic gravity (wide
/// bounds spread stars sideways, tall bounds spread them down), collision and walls. Alpha cools
/// each tick, so the layout settles and the view can stop redrawing.
public final class ConstellationSimulation {
    public struct Parameters: Sendable {
        public var velocityRetention: CGFloat = 0.58
        public var alphaDecay: CGFloat = 0.035
        public var alphaMin: CGFloat = 0.012
        public var workstreamStrength: CGFloat = 0.7
        public var machineStrength: CGFloat = 0.18
        // Tuned on the Mac at every HUD preset: 0.55 pushed most stars onto the walls.
        public var charge: CGFloat = 0.15
        public var gravity: CGFloat = 0.05
        public var collidePadding: CGFloat = 4
        public init() {}
    }

    public private(set) var nodes: [ConstellationNode] = []
    public private(set) var links: [ConstellationLink] = []
    public private(set) var positions: [CGPoint] = []
    public private(set) var bounds: CGRect = .zero
    public private(set) var alpha: CGFloat = 1
    public private(set) var alphaTarget: CGFloat = 0
    public var parameters: Parameters
    // CGVector is not in swift-corelibs-foundation.
    private struct Velocity { var dx: CGFloat = 0, dy: CGFloat = 0; static let zero = Velocity() }
    private var velocities: [Velocity] = []
    private var fixed: [CGPoint?] = []
    private var degree: [Int] = []
    private var indexByID: [String: Int] = [:]

    public init(parameters: Parameters = Parameters()) {
        self.parameters = parameters
    }

    public var isSettled: Bool { alpha < parameters.alphaMin && alphaTarget == 0 }
    public var pinnedIDs: Set<String> {
        Set(nodes.indices.filter { fixed[$0] != nil }.map { nodes[$0].id })
    }

    public func index(of id: String) -> Int? { indexByID[id] }
    public func position(of id: String) -> CGPoint? { indexByID[id].map { positions[$0] } }

    /// Typical gap between stars for the current bounds and count.
    public var spacing: CGFloat {
        guard bounds.width > 0, bounds.height > 0 else { return 40 }
        let s = sqrt(bounds.width * bounds.height / CGFloat(max(nodes.count, 1)))
        return min(max(s, 16), 120)
    }

    // MARK: Inputs

    /// Replaces the node set. Known stars keep their place (and pin); new ones appear next to a
    /// linked neighbour if there is one. Returns true when the shape changed.
    @discardableResult
    public func sync(nodes newNodes: [ConstellationNode]) -> Bool {
        guard newNodes != nodes else { return false }
        let oldPos = Dictionary(uniqueKeysWithValues: nodes.indices.map { (nodes[$0].id, positions[$0]) })
        let oldFixed = Dictionary(uniqueKeysWithValues: nodes.indices.compactMap { i in fixed[i].map { (nodes[i].id, $0) } })
        let structural = newNodes.map(\.id) != nodes.map(\.id)
            || zip(newNodes, nodes).contains { $0.workstream != $1.workstream || $0.machine != $1.machine }

        nodes = newNodes
        links = ConstellationLayout.links(for: newNodes)
        indexByID = Dictionary(newNodes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        degree = Array(repeating: 0, count: newNodes.count)
        for l in links { degree[l.a] += 1; degree[l.b] += 1 }
        velocities = Array(repeating: .zero, count: newNodes.count)
        fixed = newNodes.map { oldFixed[$0.id] }

        let seeds = seedPositions()
        positions = newNodes.indices.map { oldPos[newNodes[$0].id] ?? .zero }
        var placed = newNodes.map { oldPos[$0.id] != nil }
        for i in newNodes.indices where !placed[i] {
            let neighbour = links.first { ($0.a == i && placed[$0.b]) || ($0.b == i && placed[$0.a]) }
            if let n = neighbour {
                let j = n.a == i ? n.b : n.a
                let angle = Double(ConstellationLayout.stableHash(newNodes[i].id) % 6283) / 1000
                positions[i] = clamp(CGPoint(x: positions[j].x + CGFloat(cos(angle)) * spacing * 0.5,
                                             y: positions[j].y + CGFloat(sin(angle)) * spacing * 0.5), i)
            } else {
                positions[i] = seeds[i]
            }
            placed[i] = true
        }
        alpha = max(alpha, structural ? 0.8 : 0.25)
        return true
    }

    /// Sets the area stars live in. The first time places every star; later, positions scale with
    /// the bounds so the shape survives a resize.
    public func resize(to rect: CGRect) {
        guard rect != bounds, rect.width > 0, rect.height > 0 else { return }
        let old = bounds
        bounds = rect
        if old.width <= 0 || old.height <= 0 {
            positions = seedPositions()
            alpha = 1
            return
        }
        func map(_ p: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + (p.x - old.minX) / old.width * rect.width,
                    y: rect.minY + (p.y - old.minY) / old.height * rect.height)
        }
        positions = positions.map(map)
        fixed = fixed.map { $0.map(map) }
        for i in positions.indices { positions[i] = clamp(positions[i], i) }
        alpha = max(alpha, 0.3)
    }

    // MARK: Dragging

    /// Holds a star at `point` and keeps the rest warm so they follow.
    public func drag(_ id: String, to point: CGPoint) {
        guard let i = indexByID[id] else { return }
        let p = clamp(point, i)
        fixed[i] = p
        positions[i] = p
        velocities[i] = .zero
        alphaTarget = 0.3
        alpha = max(alpha, 0.3)
    }

    /// Ends a drag; the star stays pinned where it was dropped.
    public func endDrag() { alphaTarget = 0 }

    public func release(_ id: String) {
        guard let i = indexByID[id], fixed[i] != nil else { return }
        fixed[i] = nil
        alpha = max(alpha, 0.3)
    }

    public func releaseAll() {
        guard fixed.contains(where: { $0 != nil }) else { return }
        fixed = fixed.map { _ in nil }
        alpha = max(alpha, 0.4)
    }

    public func reheat(_ a: CGFloat = 0.5) { alpha = max(alpha, a) }

    // MARK: Stepping

    public func tick() {
        let n = nodes.count
        guard n > 0, bounds.width > 0 else { alpha = 0; return }
        alpha += (alphaTarget - alpha) * parameters.alphaDecay
        let s = spacing

        // Link springs.
        for (k, l) in links.enumerated() {
            let (i, j) = (l.a, l.b)
            var dx = positions[j].x + velocities[j].dx - positions[i].x - velocities[i].dx
            var dy = positions[j].y + velocities[j].dy - positions[i].y - velocities[i].dy
            if dx == 0 && dy == 0 { (dx, dy) = jitter(k) }
            let len = (dx * dx + dy * dy).squareRoot()
            let rest = (l.kind == .workstream ? 0.6 : 1.1) * s + nodes[i].radius + nodes[j].radius
            let strength = (l.kind == .workstream ? parameters.workstreamStrength : parameters.machineStrength)
                / CGFloat(min(degree[i], degree[j]))
            let f = (len - rest) / len * alpha * strength
            dx *= f; dy *= f
            let bias = CGFloat(degree[i]) / CGFloat(degree[i] + degree[j])
            velocities[j].dx -= dx * bias; velocities[j].dy -= dy * bias
            velocities[i].dx += dx * (1 - bias); velocities[i].dy += dy * (1 - bias)
        }

        // Short-range repulsion: only neighbours within a few spacings push, which keeps it cheap
        // and stops distant clusters from flinging each other to the walls.
        let strength = -(parameters.charge * s) * (parameters.charge * s)
        let maxD2 = (3 * s) * (3 * s)
        let minD2 = (s * 0.1) * (s * 0.1)
        for i in 0..<n {
            for j in (i + 1)..<n {
                var dx = positions[j].x - positions[i].x
                var dy = positions[j].y - positions[i].y
                var d2 = dx * dx + dy * dy
                if d2 > maxD2 { continue }
                if d2 == 0 { (dx, dy) = jitter(i * n + j); d2 = dx * dx + dy * dy }
                d2 = max(d2, minD2)
                let w = strength * alpha / d2
                velocities[i].dx += dx * w; velocities[i].dy += dy * w
                velocities[j].dx -= dx * w; velocities[j].dy -= dy * w
            }
        }

        // Gravity toward the centre, weaker along the long axis.
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let gx = parameters.gravity * min(1, bounds.height / bounds.width)
        let gy = parameters.gravity * min(1, bounds.width / bounds.height)
        for i in 0..<n {
            velocities[i].dx += (c.x - positions[i].x) * gx * alpha
            velocities[i].dy += (c.y - positions[i].y) * gy * alpha
        }

        for i in 0..<n {
            if let f = fixed[i] {
                positions[i] = f
                velocities[i] = .zero
                continue
            }
            velocities[i].dx *= parameters.velocityRetention
            velocities[i].dy *= parameters.velocityRetention
            positions[i].x += velocities[i].dx
            positions[i].y += velocities[i].dy
        }

        collide()
        for i in 0..<n where fixed[i] == nil { positions[i] = clamp(positions[i], i) }
    }

    /// Runs until settled (or `maxTicks`), for reduced motion and tests.
    public func settle(maxTicks: Int = 600) {
        var t = 0
        while !isSettled && t < maxTicks { tick(); t += 1 }
    }

    // MARK: Queries

    /// The star under `point`, nearest first, within its radius plus `slop`.
    public func hit(_ point: CGPoint, slop: CGFloat = 6) -> String? {
        var best: (Int, CGFloat)?
        for i in positions.indices {
            let d = hypot(positions[i].x - point.x, positions[i].y - point.y)
            if d <= nodes[i].radius + slop, d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        return best.map { nodes[$0.0].id }
    }

    /// Named workstream groups of two or more stars.
    public func clusters() -> [ConstellationCluster] {
        var groups: [String: [Int]] = [:]
        for (i, n) in nodes.enumerated() {
            if let w = n.workstream, !w.isEmpty { groups[w, default: []].append(i) }
        }
        return groups.keys.sorted().compactMap { name in
            let m = groups[name]!
            guard m.count > 1 else { return nil }
            let cx = m.reduce(0) { $0 + positions[$1].x } / CGFloat(m.count)
            let cy = m.reduce(0) { $0 + positions[$1].y } / CGFloat(m.count)
            let topIndex = m.min { positions[$0].y - nodes[$0].radius < positions[$1].y - nodes[$1].radius }!
            let top = CGPoint(x: cx, y: positions[topIndex].y - nodes[topIndex].radius)
            return ConstellationCluster(name: name, centroid: CGPoint(x: cx, y: cy), top: top, count: m.count)
        }
    }

    // MARK: Private

    private func collide() {
        let n = nodes.count
        let pad = parameters.collidePadding
        for _ in 0..<2 {
            for i in 0..<n {
                for j in (i + 1)..<n {
                    let minD = nodes[i].radius + nodes[j].radius + pad
                    var dx = positions[j].x - positions[i].x
                    var dy = positions[j].y - positions[i].y
                    var d2 = dx * dx + dy * dy
                    if d2 >= minD * minD { continue }
                    if d2 == 0 { (dx, dy) = jitter(i * n + j); d2 = dx * dx + dy * dy }
                    let d = d2.squareRoot()
                    let push = (minD - d) / d
                    let (fi, fj) = (fixed[i] != nil, fixed[j] != nil)
                    if fi && fj { continue }
                    let wi: CGFloat = fi ? 0 : (fj ? 1 : 0.5)
                    let wj: CGFloat = fj ? 0 : (fi ? 1 : 0.5)
                    positions[i].x -= dx * push * wi; positions[i].y -= dy * push * wi
                    positions[j].x += dx * push * wj; positions[j].y += dy * push * wj
                }
            }
        }
    }

    private func clamp(_ p: CGPoint, _ i: Int) -> CGPoint {
        let r = nodes.indices.contains(i) ? nodes[i].radius : 0
        let inset = min(r + 2, bounds.width / 2, bounds.height / 2)
        return CGPoint(x: min(max(p.x, bounds.minX + inset), bounds.maxX - inset),
                       y: min(max(p.y, bounds.minY + inset), bounds.maxY - inset))
    }

    private func jitter(_ k: Int) -> (CGFloat, CGFloat) {
        var rng = ConstellationLayout.SplitMix(seed: UInt64(truncatingIfNeeded: k) &+ 1)
        return (CGFloat(rng.unit() - 0.5) * 1e-3 + 1e-4, CGFloat(rng.unit() - 0.5) * 1e-3)
    }

    /// Each workstream gets a stable sector of an ellipse fitted to the bounds; members start in a
    /// small sunflower around it, so groups begin together and the sim only has to tidy up.
    private func seedPositions() -> [CGPoint] {
        guard bounds.width > 0, bounds.height > 0 else { return nodes.map { _ in .zero } }
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        var groupIndex: [String: Int] = [:]
        var seen: [String: Int] = [:]
        return nodes.indices.map { i in
            let key = nodes[i].workstream ?? nodes[i].machine ?? nodes[i].id
            let h = ConstellationLayout.stableHash(key)
            let theta = Double(h % 6283) / 1000
            let k = seen[key, default: 0]
            seen[key] = k + 1
            groupIndex[key] = groupIndex[key] ?? groupIndex.count
            let anchor = CGPoint(x: c.x + CGFloat(cos(theta)) * bounds.width * 0.3,
                                 y: c.y + CGFloat(sin(theta)) * bounds.height * 0.3)
            let golden = 2.399963
            let r = spacing * 0.45 * CGFloat(Double(k).squareRoot())
            let p = CGPoint(x: anchor.x + r * CGFloat(cos(Double(k) * golden + theta)),
                            y: anchor.y + r * CGFloat(sin(Double(k) * golden + theta)))
            return clamp(p, i)
        }
    }
}
