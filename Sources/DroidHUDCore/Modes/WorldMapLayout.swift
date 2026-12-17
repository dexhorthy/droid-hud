import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Maths for the World Map mode: a dotted equirectangular world with one pin per machine.
/// Machines carry no coordinates, so each is placed at a plausible site picked from its name.
public enum WorldMapLayout {
    // MARK: Land

    /// Land mask, 3° cells, rows from 78°N down to 57°S, columns from 180°W east.
    /// Rasterised from Natural Earth's 1:110m land polygons (public domain).
    public static let land: [String] = [
        "...................##..#..#.######...################.............................#...........###.......................",
        "...................##...#.#####.##.......############.........................#........#############.#.....#............",
        "......####............####..#.#######.....#########.................##............##.############################.......",
        "#....############################.#.###...#######................#########..########.###################################",
        "......###########################.####.....###.......##.........###.###################################################.",
        ".....########################.....##........##................####.#############################################.#.###..",
        "........#.....###############.....###.#...................#...#.##..#######################################......#......",
        "................###############...######..................#.....#..######################################.......##......",
        ".................################.#######................#.#################################################....#.......",
        "...................###################.....................#################################################............",
        "...................###################.....................###########.#.####.############################.#............",
        "...................##################....................#.###.######....###.############################..#............",
        "...................################......................###.....###..#######.######################.##.................",
        "...................################......................###....#..#.########.#######################.#...#.............",
        "....................##############........................#####.........############################....##..............",
        ".....................############........................########..##...#############################..#................",
        ".......................#####....#.......................###############.####.########################...................",
        "........................####...........................######################...####################....................",
        ".........................##......#.....................#################.#######...#######.#######......................",
        ".........................###..#.....#..................#################..#####.....####...####.#.......................",
        "...........................####.......................###################.####......###....#####....#...................",
        "..............................##......................######################.........##......###........................",
        "...............................#...###.#...............######################........##........#........................",
        "..................................######................#####################........................#..................",
        "..................................#########..............#....##############................#.....##....................",
        "..................................#########....................############..................##.###.....................",
        ".................................############..................###########....................#..##.#...#...............",
        ".................................##############.................#########.....................#..........###............",
        ".................................###############................#########.......................##........###...........",
        "..................................##############................#########...............................................",
        "...................................############.................##########..#..........................##..#............",
        "....................................###########.................#########..##........................#####.##...........",
        ".....................................##########.................########...#........................#########...........",
        ".....................................#########...................#######..##......................############..........",
        "....................................########.....................######...........................#############.........",
        "....................................########.....................######...........................#############.........",
        "....................................#######.......................####.............................############.........",
        "....................................######........................#................................#......####..........",
        "...................................######..................................................................###........#.",
        "...................................####...............................................................................#.",
        "....................................##...............................................................................#..",
        "...................................###..............................................................................#...",
        "...................................##...................................................................................",
        "...................................##...................................................................................",
        "........................................................................................................................",
    ]
    public static let cellDegrees = 3.0
    public static let north = 78.0
    public static let south = 57.0 * -1
    public static var rows: Int { land.count }
    public static var columns: Int { land.first?.count ?? 0 }
    /// Width over height of the mapped area.
    public static var aspect: Double { 360 / (north - south) }

    private static let landBits: [[Bool]] = land.map { $0.map { $0 == "#" } }

    public static func isLand(row: Int, column: Int) -> Bool {
        guard landBits.indices.contains(row), landBits[row].indices.contains(column) else { return false }
        return landBits[row][column]
    }

    /// The biggest rect with the map's aspect that fits in `rect`, centred.
    public static func mapRect(fitting rect: CGRect) -> CGRect {
        let a = CGFloat(aspect)
        var w = rect.width, h = w / a
        if h > rect.height { h = rect.height; w = h * a }
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    public static func project(lat: Double, lon: Double, in map: CGRect) -> CGPoint {
        let x = (lon + 180) / 360
        let y = (north - min(max(lat, south), north)) / (north - south)
        return CGPoint(x: map.minX + CGFloat(x) * map.width, y: map.minY + CGFloat(y) * map.height)
    }

    /// Centres of land cells to dot, keeping every `stride`-th cell so dots stay at least `minPitch` apart.
    public static func landDots(in map: CGRect, minPitch: CGFloat = 5) -> [CGPoint] {
        guard columns > 0, map.width > 0 else { return [] }
        let pitch = map.width / CGFloat(columns)
        let stride = max(1, Int((minPitch / max(pitch, 0.01)).rounded(.up)))
        var dots: [CGPoint] = []
        for r in Swift.stride(from: 0, to: rows, by: stride) {
            for c in Swift.stride(from: 0, to: columns, by: stride) where isLand(row: r, column: c) {
                dots.append(CGPoint(x: map.minX + (CGFloat(c) + 0.5) * pitch,
                                    y: map.minY + (CGFloat(r) + 0.5) * pitch))
            }
        }
        return dots
    }

    // MARK: Sites

    public struct Site: Equatable, Sendable {
        public let code: String
        public let lat: Double
        public let lon: Double
        public init(code: String, lat: Double, lon: Double) { self.code = code; self.lat = lat; self.lon = lon }
    }

    public static let home = Site(code: "HOME", lat: 37.8, lon: -122.4)
    public static let cloudSites: [Site] = [
        Site(code: "US-EAST", lat: 38.9, lon: -77.4), Site(code: "US-WEST", lat: 45.6, lon: -121.2),
        Site(code: "EU-WEST", lat: 53.3, lon: -6.3), Site(code: "EU-CENTRAL", lat: 50.1, lon: 8.7),
        Site(code: "AP-NORTHEAST", lat: 35.7, lon: 139.7), Site(code: "AP-SOUTHEAST", lat: 1.35, lon: 103.8),
        Site(code: "AP-SOUTH", lat: 19.1, lon: 72.9), Site(code: "SA-EAST", lat: -23.5, lon: -46.6),
        Site(code: "AU-EAST", lat: -33.9, lon: 151.2), Site(code: "CA-CENTRAL", lat: 45.5, lon: -73.6),
    ]

    /// Local-looking machines go home; anything else lands on a cloud region chosen by name, stable across runs.
    public static func site(for machine: String) -> Site {
        let m = machine.lowercased()
        let local = ["mac", "laptop", "local", "studio", "mbp", "desktop", "home", "workstation"]
        if local.contains(where: m.contains) { return home }
        return cloudSites[Int(stableHash(m) % UInt64(cloudSites.count))]
    }

    // MARK: Pins

    public struct Pin: Equatable, Sendable {
        public let machine: String
        public let site: Site
        public let anchor: CGPoint
        public let droidIDs: [String]
        public let waiting: Int
        /// Droid marks in a small sunflower around the anchor.
        public let marks: [CGPoint]
    }

    /// One pin per machine, biggest first. Droids with no machine are left out (the view lists them apart).
    /// Pins that share a site are fanned out so they don't sit on top of each other.
    public static func pins(for droids: [ModeDroid], in map: CGRect, markPitch: CGFloat) -> [Pin] {
        var groups: [String: [ModeDroid]] = [:]
        for d in droids { if let m = d.machine, !m.isEmpty { groups[m, default: []].append(d) } }
        let ordered = groups.sorted { a, b in a.value.count != b.value.count ? a.value.count > b.value.count : a.key < b.key }
        let sites = ordered.map { site(for: $0.key) }
        var anchors = sites.map { project(lat: $0.lat, lon: $0.lon, in: map) }
        let extents = ordered.map { clusterExtent(count: $0.value.count, markPitch: markPitch) }
        separate(&anchors, extents: extents, gap: markPitch * 1.5, within: map)
        return ordered.indices.map { k in
            let (machine, ds) = ordered[k]
            let anchor = anchors[k]
            let sorted = ds.sorted { $0.status.urgency != $1.status.urgency ? $0.status.urgency < $1.status.urgency : $0.id < $1.id }
            let marks = sorted.indices.map { i -> CGPoint in
                let a = Double(i + 1) * 2.399963
                let r = markPitch * 0.8 * CGFloat(Double(i + 1).squareRoot())
                return CGPoint(x: anchor.x + r * CGFloat(cos(a)), y: anchor.y + r * CGFloat(sin(a)))
            }
            return Pin(machine: machine, site: sites[k], anchor: anchor, droidIDs: sorted.map(\.id),
                       waiting: ds.filter { $0.status == .waiting }.count, marks: marks)
        }
    }

    /// Radius of a pin's droid sunflower.
    public static func clusterExtent(count: Int, markPitch: CGFloat) -> CGFloat {
        markPitch * 0.8 * CGFloat(Double(max(count, 1)).squareRoot()) + markPitch / 2
    }

    /// Pushes overlapping clusters apart (nearby sites, or several machines on one site), staying on the map.
    static func separate(_ anchors: inout [CGPoint], extents: [CGFloat], gap: CGFloat, within map: CGRect) {
        let n = anchors.count
        guard n > 1 else { return }
        for _ in 0..<60 {
            var moved = false
            for i in 0..<n {
                for j in (i + 1)..<n {
                    var dx = anchors[j].x - anchors[i].x, dy = anchors[j].y - anchors[i].y
                    var d = hypot(dx, dy)
                    let need = extents[i] + extents[j] + gap
                    guard d < need else { continue }
                    if d < 0.01 {
                        let a = Double(j) * 2.399963
                        dx = CGFloat(cos(a)); dy = CGFloat(sin(a)); d = 1
                    }
                    let push = (need - d) / 2 + 0.5
                    anchors[i].x -= dx / d * push; anchors[i].y -= dy / d * push
                    anchors[j].x += dx / d * push; anchors[j].y += dy / d * push
                    moved = true
                }
            }
            for i in 0..<n {
                let e = min(extents[i], map.width / 2, map.height / 2)
                anchors[i].x = min(max(anchors[i].x, map.minX + e), map.maxX - e)
                anchors[i].y = min(max(anchors[i].y, map.minY + e), map.maxY - e)
            }
            if !moved { break }
        }
    }

    /// FNV-1a, stable across runs (unlike `hashValue`).
    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }
}
