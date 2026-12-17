import DroidHUDCore
import SwiftUI

/// Radar: how long since each droid last did something, grouped by workstream.
///
/// - Position: distance from the centre is time since the droid's last activity, on a log scale that
///   auto-ranges to the fleet: the hub edge is the freshest age (5s at least) and the rim the stalest,
///   both snapped to round values, and every ring is labelled with its real age.
///   Bearing is the workstream: each workstream owns one sector, sized by its droid count, and a
///   droid keeps its bearing while it ages outward.
/// - Size: every blip is the same size; size carries nothing. Blips grow with the window.
/// - Colour: the palette's status colour, so orange appears only for droids that need you. Ink fades
///   with range so stale droids recede; needs-you blips never fade.
/// - Shape: status, readable without colour: filled dot working, dot in a ring needs you, hollow
///   circle idle, filled square error, check done.
/// - Labels: droids that need you, then droids in error, then the freshest others (3, 5 or 8 as the
///   scope grows) carry their title. A label sits within 24pt of its blip, outward, or is dropped. Each
///   sector names its workstream on its own rim, middle-truncated when short of room.
/// - Motion: a blip pings once each time its last activity moves, so a busy fleet flickers with real
///   work and a stalled droid stays still. One sweep runs when a droid appears, leaves or changes
///   status, and a range change eases over a second. Otherwise nothing moves; Reduce Motion skips all.
/// - Callout: the droid that has waited longest for you; when nothing needs you, the latest finish,
///   or failing that the most recently active droid. Hovering a blip shows that droid instead. At
///   large size it is a readout in the top-left corner and the scope fills the window.
enum RadarMode {
    static let descriptor = ModeDescriptor(
        id: "radar", name: "Radar", blurb: "Distance from the centre is time since activity; each sector is a workstream.",
        symbol: "dot.radiowaves.left.and.right", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(RadarView(ctx: $0)) })

    /// One sweep, in seconds.
    static let sweep: TimeInterval = 1.6
    /// How long a changed droid's ping ring lasts after the beam crosses it.
    static let ping: TimeInterval = 0.6
    /// How long the ping on a droid whose last activity moved lasts.
    static let activityPing: TimeInterval = 0.8
    /// How long an auto-range change takes to ease to the new scale.
    static let rangeEase: TimeInterval = 1
}

/// A sweep in progress: when it started and which droids changed.
struct RadarPass: Equatable {
    let start: Date
    let changed: Set<String>
}

/// The range easing from one auto-ranged scale to the next.
struct RadarRangeShift: Equatable {
    let from: RadarScale
    let to: RadarScale
    let start: Date

    func scale(at date: Date) -> RadarScale {
        RadarScale.blend(from, to, t: date.timeIntervalSince(start) / RadarMode.rangeEase)
    }
}

struct RadarView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?
    @State private var pass: RadarPass?
    @State private var lastStatuses: [String: String] = [:]
    /// Each droid's last-seen activity stamp, to ping it when the stamp moves.
    @State private var lastActivity: [String: String] = [:]
    @State private var pings: [String: Date] = [:]
    @State private var shownScale: RadarScale?
    @State private var shift: RadarRangeShift?

    private var contacts: [RadarContact] {
        ctx.droids.map { RadarContact(id: $0.id, group: $0.workstream, lastActivity: $0.lastActivity, startedAt: $0.startedAt) }
    }

    private var targetScale: RadarScale {
        RadarScale(fitting: contacts.compactMap { $0.age(at: ctx.now) })
    }

    private var statuses: [String: String] {
        Dictionary(ctx.droids.map { ($0.id, $0.status.rawValue) }, uniquingKeysWith: { a, _ in a })
    }

    private var activity: [String: String] {
        Dictionary(ctx.droids.map { ($0.id, $0.lastActivity.map { "\($0.timeIntervalSinceReferenceDate)" } ?? "") },
                   uniquingKeysWith: { a, _ in a })
    }

    private static func key(_ m: [String: String]) -> String {
        m.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
    }

    var body: some View {
        let target = targetScale
        let animating = pass != nil || !pings.isEmpty || shift != nil
        Group {
            // A frame clock runs only while a sweep, a ping or a range change is in flight, so a still
            // fleet costs no frames.
            if animating {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                    layout(RadarLayout.picture(contacts, now: ctx.now, scale: shift?.scale(at: tl.date) ?? target), date: tl.date)
                }
            } else {
                layout(RadarLayout.picture(contacts, now: ctx.now, scale: target), date: .distantPast)
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .top)
        .background(pal.bg)
        .task(id: Self.key(statuses)) {
            // Runs on appear and whenever a droid appears, leaves or changes status: one sweep.
            let now = statuses
            let changed = lastStatuses.isEmpty ? [] : RadarLayout.changed(from: lastStatuses, to: now)
            lastStatuses = now
            guard !ctx.reduceMotion else { return }
            pass = RadarPass(start: Date(), changed: changed)
            try? await Task.sleep(nanoseconds: UInt64((RadarMode.sweep + RadarMode.ping) * 1e9))
            if !Task.isCancelled { pass = nil }
        }
        .task(id: Self.key(activity)) {
            // Every time a droid's last activity moves, that blip pings once.
            let now = activity
            let moved = lastActivity.isEmpty ? [] : RadarLayout.changed(from: lastActivity, to: now)
            lastActivity = now
            guard !ctx.reduceMotion, !moved.isEmpty else { return }
            let start = Date()
            for id in moved { pings[id] = start }
            try? await Task.sleep(nanoseconds: UInt64(RadarMode.activityPing * 1e9))
            let cutoff = Date().addingTimeInterval(-RadarMode.activityPing)
            pings = pings.filter { $0.value > cutoff }
        }
        .task(id: "\(target.minAge)-\(target.maxAge)") {
            // An auto-range change eases over about a second instead of jumping.
            defer { shownScale = target }
            guard let from = shownScale, from != target, !ctx.reduceMotion else { return }
            shift = RadarRangeShift(from: shift?.scale(at: Date()) ?? from, to: target, start: Date())
            try? await Task.sleep(nanoseconds: UInt64(RadarMode.rangeEase * 1e9))
            if !Task.isCancelled { shift = nil }
        }
    }

    @ViewBuilder
    private func layout(_ pic: RadarPicture, date: Date) -> some View {
        switch ctx.sizeClass {
        case .strip:
            RadarStrip(ctx: ctx, picture: pic, hovered: $hovered)
        case .large:
            // The scope gets the whole window; the readout sits in a corner the round scope leaves free.
            let r = max(10, min(ctx.size.width / 2 - 10, ctx.size.height / 2 - 18))
            let readoutW = min(280, max(200, (ctx.size.width - 2 * r) / 2 - 8))
            let inset = DS.space(3)
            ZStack(alignment: .topLeading) {
                scope(pic, date: date, reserved: CGRect(x: inset, y: inset, width: readoutW, height: 104))
                RadarCalloutView(ctx: ctx, hovered: hovered, large: true)
                    .padding(DS.space(3))
                    .frame(width: readoutW, alignment: .leading)
                    .background(pal.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg).strokeBorder(pal.line, lineWidth: DS.hairline))
                    .padding(inset)
            }
        case .column, .compact, .regular:
            if ctx.size.height >= 300, ctx.size.height - 92 >= ctx.size.width * 0.6 {
                VStack(spacing: 0) {
                    scope(pic, date: date).frame(maxHeight: .infinity)
                    Rectangle().fill(pal.line).frame(height: DS.hairline)
                    RadarCalloutView(ctx: ctx, hovered: hovered, large: false)
                        .padding(.horizontal, DS.space(3))
                        .padding(.vertical, DS.space(3))
                        .frame(height: 92, alignment: .topLeading)
                }
            } else {
                // Too short to stack: the callout floats over the scope only when it matters.
                ZStack(alignment: .bottomLeading) {
                    scope(pic, date: date)
                    if hovered != nil || ctx.droids.contains(where: { $0.status == .waiting }) {
                        RadarCalloutView(ctx: ctx, hovered: hovered, large: false)
                            .padding(DS.space(2))
                            .background(pal.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
                            .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg).strokeBorder(pal.line, lineWidth: DS.hairline))
                            .padding(DS.space(2))
                    }
                }
            }
        }
    }

    private func scope(_ pic: RadarPicture, date: Date, reserved: CGRect? = nil) -> some View {
        RadarScope(ctx: ctx, picture: pic, hovered: $hovered, pass: pass, pings: pings, date: date, reserved: reserved)
    }
}
// MARK: - Glyphs

/// Status marks that read without colour: filled dot (working), dot plus ring (needs you),
/// hollow circle (idle), filled square (error), check (done).
enum RadarGlyph {
    static func draw(_ s: ModeStatus, at p: CGPoint, size r: CGFloat, opacity: Double, in g: GraphicsContext, palette pal: DS.Palette) {
        let c = pal.status(s).opacity(opacity)
        let box = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        switch s {
        case .working:
            g.fill(Path(ellipseIn: box), with: .color(c))
        case .waiting:
            g.fill(Path(ellipseIn: box), with: .color(c))
            g.stroke(Path(ellipseIn: box.insetBy(dx: -2, dy: -2)), with: .color(c), lineWidth: DS.Stroke.line)
        case .idle:
            // Hollow still means idle; text3 keeps the ring visible on dark scopes.
            g.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(pal.text3.opacity(opacity)), lineWidth: DS.Stroke.line)
        case .error:
            g.fill(Path(box), with: .color(c))
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: box.minX, y: box.midY))
            check.addLine(to: CGPoint(x: box.minX + r * 0.8, y: box.maxY - r * 0.3))
            check.addLine(to: CGPoint(x: box.maxX, y: box.minY + r * 0.3))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Text resolved to fit `maxWidth`, cutting the tail (or the middle, so names that share a start
/// stay distinct) with an ellipsis. Nil when not even a few characters fit.
func radarFit(_ s: String, font: Font, color: Color, maxWidth: CGFloat, middle: Bool = false,
              in g: GraphicsContext) -> GraphicsContext.ResolvedText? {
    let all = Array(s)
    var keep = all.count
    var t = g.resolve(Text(s).font(font).foregroundColor(color))
    while t.measure(in: CGSize(width: 2000, height: 40)).width > maxWidth {
        keep -= 1
        guard keep >= 4 else { return nil }
        let cut: String
        if middle {
            let head = (keep + 1) / 2, tail = keep - head
            cut = String(all.prefix(head)).trimmingCharacters(in: .whitespaces) + "…"
                + String(all.suffix(tail)).trimmingCharacters(in: .whitespaces)
        } else {
            cut = String(all.prefix(keep)).trimmingCharacters(in: .whitespaces) + "…"
        }
        t = g.resolve(Text(cut).font(font).foregroundColor(color))
    }
    return t
}

// MARK: - Scope

struct RadarScope: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let picture: RadarPicture
    @Binding var hovered: String?
    let pass: RadarPass?
    /// When each droid's last activity last moved, for its ping.
    let pings: [String: Date]
    /// Frame time while something is animating.
    let date: Date
    /// Area another element covers (the large readout), kept clear of rim and blip labels.
    let reserved: CGRect?
    /// Workstream under the pointer near the rim, so a truncated rim name shows in full.
    @State private var hoveredSector: String?

    /// Type grows a step with the scope so labels keep their weight against a larger picture.
    static func typeScale(_ radius: CGFloat) -> CGFloat { radius < 170 ? 1 : radius < 240 ? 1.12 : 1.3 }

    /// Blip radius: about 7px across on the small card, about 10px on a large window.
    static func blipSize(_ radius: CGFloat, dense: Bool) -> CGFloat {
        (radius < 170 ? 3.5 : radius < 240 ? 4.2 : 5) * (dense ? 0.85 : 1)
    }

    private func geometry(_ size: CGSize) -> (center: CGPoint, radius: CGFloat) {
        // Extra vertical margin leaves room for rim labels above and below the scope.
        let r = max(10, min(size.width / 2 - 10, size.height / 2 - 18))
        return (CGPoint(x: size.width / 2, y: size.height / 2), r)
    }

    var body: some View {
        GeometryReader { geo in
            let (center, radius) = geometry(geo.size)
            let points = picture.plots.map {
                (id: $0.id, point: RadarLayout.point(bearing: $0.bearing, range: $0.range, center: center, radius: radius))
            }
            ZStack {
                Canvas { g, size in
                    draw(g, size: size, center: center, radius: radius,
                         elapsed: pass.map { date.timeIntervalSince($0.start) }, changed: pass?.changed ?? [])
                }
                if ctx.droids.isEmpty {
                    Text("No droids").font(pal.sans(11)).foregroundStyle(pal.faint).offset(y: radius * 0.4)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    hovered = RadarLayout.hitTest(points, at: p, tolerance: 10)
                    let polar = RadarLayout.polar(of: p, center: center, radius: radius)
                    hoveredSector = hovered == nil && (0.85...1.15).contains(polar.range)
                        ? picture.sectors.first { RadarLayout.normalize(polar.bearing - $0.start) < $0.end - $0.start }
                            .map { $0.name ?? "No workstream" }
                        : nil
                case .ended: hovered = nil; hoveredSector = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let id = RadarLayout.hitTest(points, at: v.location, tolerance: 10) { ctx.open(id) }
            })
            .help(hovered.flatMap { id in ctx.droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" }
                  ?? hoveredSector ?? "")
        }
    }

    private func draw(_ g: GraphicsContext, size: CGSize, center: CGPoint, radius: CGFloat,
                      elapsed: TimeInterval?, changed: Set<String>) {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
        var taken: [CGRect] = reserved.map { [$0] } ?? []
        drawFloor(g, center: center, radius: radius)
        drawSectorLabels(g, center: center, radius: radius, bounds: bounds, taken: &taken)
        drawRingLabels(g, center: center, radius: radius, taken: &taken)

        let sweep = elapsed.flatMap { RadarLayout.passBearing(elapsed: $0, duration: RadarMode.sweep) }
        if let sweep {
            var beam = Path()
            beam.move(to: center)
            beam.addLine(to: RadarLayout.point(bearing: sweep, range: 1, center: center, radius: radius))
            g.stroke(beam, with: .color(pal.text2), lineWidth: DS.Stroke.line)
        }

        let droids = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let dense = picture.plots.count > 24
        for plot in picture.plots {
            guard let d = droids[plot.id] else { continue }
            let p = RadarLayout.point(bearing: plot.bearing, range: plot.range, center: center, radius: radius)
            if let elapsed, changed.contains(plot.id),
               let ping = RadarLayout.passPing(bearing: plot.bearing, elapsed: elapsed,
                                               duration: RadarMode.sweep, pingDuration: RadarMode.ping) {
                let rr = 4 + 8 * CGFloat(ping)
                g.stroke(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2)),
                         with: .color(pal.status(d.status).opacity(0.5 * (1 - ping))), lineWidth: DS.Stroke.line)
            }
            let size = Self.blipSize(radius, dense: dense)
            var pinging = false
            if let start = pings[plot.id] {
                let t = date.timeIntervalSince(start) / RadarMode.activityPing
                if (0..<1).contains(t) {
                    pinging = true
                    let rr = size + 1 + 12 * CGFloat(t)
                    g.stroke(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2)),
                             with: .color(pal.status(d.status).opacity(0.9 * (1 - t))), lineWidth: DS.Stroke.emphasis)
                }
            }
            // A pinging blip shows at full ink, so fresh work lights up even out on the dim outer rings.
            let ink = d.status == .waiting || plot.id == hovered || pinging ? 1 : RadarScale.ink(range: plot.range)
            RadarGlyph.draw(d.status, at: p, size: size, opacity: ink, in: g, palette: pal)
            if plot.id == hovered {
                g.stroke(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)),
                         with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
            }
        }
        drawBlipLabels(g, center: center, radius: radius, bounds: bounds, droids: droids, taken: &taken)
    }

    private func drawFloor(_ g: GraphicsContext, center: CGPoint, radius: CGFloat) {
        let disc = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        g.fill(Path(ellipseIn: disc), with: .color(pal.sunken))
        let scale = picture.scale
        for (i, age) in scale.rings.enumerated() {
            let r = radius * CGFloat(scale.fraction(forAge: age))
            let isRim = i == scale.rings.count - 1
            g.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                     with: .color(pal.line), lineWidth: isRim ? DS.Stroke.line : DS.Stroke.hairline)
        }
        let hub = radius * CGFloat(RadarScale.innerFraction)
        g.stroke(Path(ellipseIn: CGRect(x: center.x - hub, y: center.y - hub, width: hub * 2, height: hub * 2)),
                 with: .color(pal.line), lineWidth: DS.Stroke.hairline)
        guard picture.sectors.count > 1 else { return }
        // Alternate sectors get a faint fill so neighbouring workstreams separate at a glance.
        for (i, s) in picture.sectors.enumerated() where i % 2 == 1 {
            var wedge = Path()
            wedge.addArc(center: center, radius: radius, startAngle: .radians(s.start - .pi / 2),
                         endAngle: .radians(s.end - .pi / 2), clockwise: false)
            wedge.addArc(center: center, radius: hub, startAngle: .radians(s.end - .pi / 2),
                         endAngle: .radians(s.start - .pi / 2), clockwise: true)
            wedge.closeSubpath()
            g.fill(wedge, with: .color(pal.hover.opacity(0.6)))
        }
        var dividers = Path()
        for s in picture.sectors {
            dividers.move(to: RadarLayout.point(bearing: s.start, range: RadarScale.innerFraction, center: center, radius: radius))
            dividers.addLine(to: RadarLayout.point(bearing: s.start, range: 1, center: center, radius: radius))
        }
        g.stroke(dividers, with: .color(pal.lineStrong), lineWidth: DS.hairline)
    }

    /// Workstream names sit on the rim inside their own sector, knocked out of the line like a
    /// contour label. A name slides along its sector's arc toward the top or bottom when the window
    /// edge squeezes it, and is middle-truncated rather than pushed inward off the rim.
    private func drawSectorLabels(_ g: GraphicsContext, center: CGPoint, radius: CGFloat, bounds: CGRect, taken: inout [CGRect]) {
        let font = pal.sans(10 * Self.typeScale(radius), weight: .medium)
        // How far a label's centre may sit from its rim point before it stops reading as the rim's.
        let rimSlack: CGFloat = 14
        for s in picture.sectors {
            let name = s.name ?? "No workstream"
            let width = s.end - s.start
            let arcW = min(max(CGFloat(width) * radius * 0.9, 64), radius * 0.85)
            guard let ideal = radarFit(name, font: font, color: pal.text2, maxWidth: arcW, middle: true, in: g) else { continue }
            let idealW = ideal.measure(in: CGSize(width: 2000, height: 40)).width
            let offsets = stride(from: 0.0, through: width * 0.4, by: 0.09).flatMap { $0 == 0 ? [0.0] : [$0, -$0] }
            var best: (t: GraphicsContext.ResolvedText, at: CGPoint, rect: CGRect, w: CGFloat)?
            for o in offsets {
                let p = RadarLayout.point(bearing: s.mid + o, range: 1, center: center, radius: radius)
                let room = min(p.x - bounds.minX, bounds.maxX - p.x) - 3 + rimSlack
                let maxW = min(arcW, 2 * room)
                guard maxW > 0,
                      let t = radarFit(name, font: font, color: pal.text2, maxWidth: maxW, middle: true, in: g) else { continue }
                let sz = t.measure(in: CGSize(width: 2000, height: 40))
                var c = p
                c.x = min(max(p.x, bounds.minX + sz.width / 2 + 3), bounds.maxX - sz.width / 2 - 3)
                c.y = min(max(p.y, bounds.minY + sz.height / 2 + 1), bounds.maxY - sz.height / 2 - 1)
                let rect = CGRect(x: c.x - sz.width / 2 - 3, y: c.y - sz.height / 2 - 1, width: sz.width + 6, height: sz.height + 2)
                guard !taken.contains(where: { $0.intersects(rect) }) else { continue }
                if sz.width > (best?.w ?? 0) + 0.5 { best = (t, c, rect, sz.width) }
                if sz.width >= idealW - 0.5 { break }
            }
            guard let best else { continue }
            taken.append(best.rect)
            g.fill(Path(roundedRect: best.rect, cornerRadius: DS.Radius.sm), with: .color(pal.bg))
            g.draw(best.t, at: best.at, anchor: .center)
        }
    }
    /// Ring ages, on the ring itself along the quietest bearing (the emptiest sector, clear of its
    /// blips) so they don't take the room busy sectors need for blip titles; then the diagonals.
    private func drawRingLabels(_ g: GraphicsContext, center: CGPoint, radius: CGFloat, taken: inout [CGRect]) {
        let scale = picture.scale
        var bearings = [0.75, 1.25, 0.25, 1.75].map { $0 * Double.pi }
        if picture.sectors.count > 1, let quiet = picture.sectors.min(by: { density($0) < density($1) }) {
            let inside = picture.plots.filter { RadarLayout.normalize($0.bearing - quiet.start) < quiet.end - quiet.start }
            let width = quiet.end - quiet.start
            let best = (1...7).map { quiet.start + width * Double($0) / 8 }.max { a, b in
                let da = inside.map { abs(RadarLayout.normalize($0.bearing - a + .pi) - .pi) }.min() ?? .pi
                let db = inside.map { abs(RadarLayout.normalize($0.bearing - b + .pi) - .pi) }.min() ?? .pi
                return da < db
            }
            if let best { bearings.insert(best, at: 0) }
        }
        for age in scale.rings {
            let r = scale.fraction(forAge: age)
            let t = g.resolve(Text(RadarScale.label(age)).font(pal.mono(9 * Self.typeScale(radius))).foregroundColor(pal.faint))
            let sz = t.measure(in: CGSize(width: 200, height: 40))
            for bearing in bearings {
                let p = RadarLayout.point(bearing: bearing, range: r, center: center, radius: radius)
                let rect = CGRect(x: p.x - sz.width / 2 - 2, y: p.y - sz.height / 2, width: sz.width + 4, height: sz.height)
                guard !taken.contains(where: { $0.intersects(rect) }) else { continue }
                taken.append(rect)
                g.fill(Path(roundedRect: rect, cornerRadius: DS.Radius.sm), with: .color(pal.sunken))
                g.draw(t, at: p, anchor: .center)
                break
            }
        }
    }

    /// Droids per radian of a sector.
    private func density(_ s: RadarSector) -> Double {
        Double(picture.plots.filter { RadarLayout.normalize($0.bearing - s.start) < s.end - s.start }.count) / (s.end - s.start)
    }

    /// Titles for the hovered droid, the droids that need you, droids in error, and the three
    /// freshest, placed in that order. A label with no free spot outward of its blip is dropped.
    private func drawBlipLabels(_ g: GraphicsContext, center: CGPoint, radius: CGFloat, bounds: CGRect,
                                droids: [String: ModeDroid], taken: inout [CGRect]) {
        let needsYou = Set(ctx.droids.filter { $0.status == .waiting }.map(\.id))
        let errors = Set(ctx.droids.filter { $0.status == .error }.map(\.id))
        // A bigger scope has room to name more of the freshest droids.
        let nearest = radius < 170 ? 3 : radius < 260 ? 5 : 8
        var ids = RadarLayout.labelled(picture.plots, needsYou: needsYou, errors: errors, nearest: nearest)
        if let hovered { ids.removeAll { $0 == hovered }; ids.insert(hovered, at: 0) }
        let plots = Dictionary(picture.plots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let maxW = min(140 * Self.typeScale(radius), radius * 0.8)
        var texts: [String: GraphicsContext.ResolvedText] = [:]
        // On small scopes the hub is crowded; urgent titles may reach further, with a leader, instead of dropping.
        let urgentReach = [.compact, .column].contains(ctx.sizeClass)
        var requests: [RadarLabelRequest] = []
        var anchors: [String: CGPoint] = [:]
        for id in ids {
            guard let d = droids[id], let plot = plots[id] else { continue }
            let title = ctx.title(d)
            let color = d.status == .waiting ? pal.accent : pal.text
            let p = RadarLayout.point(bearing: plot.bearing, range: plot.range, center: center, radius: radius)
            // Labels only grow outward, so a blip near the window edge gets a shorter title, not none.
            let room = (p.x >= center.x ? bounds.maxX - p.x : p.x - bounds.minX) - 7 - 4
            guard let t = radarFit(title, font: pal.sans(11 * Self.typeScale(radius), weight: .medium), color: color,
                                   maxWidth: min(maxW, room), in: g) else { continue }
            let sz = t.measure(in: CGSize(width: 2000, height: 40))
            texts[id] = t
            anchors[id] = p
            requests.append(RadarLabelRequest(id: id, anchor: p, size: CGSize(width: sz.width + 4, height: sz.height + 2),
                                              outwardRight: p.x >= center.x, forced: id == hovered,
                                              reach: urgentReach && (d.status == .waiting || d.status == .error) ? 40 : nil))
        }
        let obstacles = picture.plots.map { RadarLayout.point(bearing: $0.bearing, range: $0.range, center: center, radius: radius) }
        for placed in RadarLayout.placeLabels(requests, reserved: taken, obstacles: obstacles, bounds: bounds, center: center,
                                                    hubRadius: radius * CGFloat(RadarScale.innerFraction),
                                                    radialSteps: 1, maxDistance: 24) {
            guard let t = texts[placed.id], let p = anchors[placed.id] else { continue }
            let rect = placed.rect
            if placed.leader {
                let end = RadarLayout.nearestPoint(on: rect, to: p)
                var leader = Path(); leader.move(to: p); leader.addLine(to: end)
                g.stroke(leader, with: .color(pal.lineStrong), lineWidth: DS.hairline)
            }
            taken.append(rect)
            g.fill(Path(roundedRect: rect, cornerRadius: DS.Radius.sm), with: .color(pal.sunken.opacity(0.85)))
            g.draw(t, at: CGPoint(x: rect.minX + 2, y: rect.midY), anchor: .leading)
        }
    }
}

// MARK: - Callout

/// The answer to "what needs me", under the scope (or beside it at large size).
struct RadarCalloutView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let hovered: String?
    let large: Bool

    private var pick: (droid: ModeDroid, kind: String, hot: Bool)? {
        if let id = hovered, let d = ctx.droids.first(where: { $0.id == id }) {
            return (d, d.status.label, d.status == .waiting)
        }
        guard let c = RadarLayout.callout(ctx.droids, now: ctx.now),
              let d = ctx.droids.first(where: { $0.id == c.id }) else { return nil }
        switch c.kind {
        case .needsYou(let n): return (d, n > 1 ? "\(n) need you" : "Needs you", true)
        case .finished: return (d, "Finished", false)
        case .latest: return (d, "Latest", false)
        }
    }

    var body: some View {
        if let pick {
            let d = pick.droid
            let age = RadarContact(id: d.id, group: nil, lastActivity: d.lastActivity, startedAt: d.startedAt).age(at: ctx.now)
            Button { ctx.open(d.id) } label: {
                VStack(alignment: .leading, spacing: DS.space(1)) {
                    HStack(spacing: DS.space(2)) {
                        Text(pick.kind).dsLabel(pick.hot ? pal.accent : pal.text2, size: 10, in: pal)
                        Spacer(minLength: 0)
                        if let age {
                            Text(pick.hot ? "waiting \(RadarScale.label(age))" : (age < 5 ? "now" : "\(RadarScale.label(age)) ago"))
                                .font(pal.mono(10)).monospacedDigit().foregroundStyle(pal.text2)
                        }
                    }
                    DroidTitle(d, ctx: ctx, size: large ? 15 : 13, lineLimit: large ? 3 : 2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let ws = d.workstream {
                        Text(ws).font(pal.sans(11)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(d.title) · \(d.status.label)")
        }
    }
}

// MARK: - Strip: a horizontal range-finder

struct RadarStrip: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let picture: RadarPicture
    @Binding var hovered: String?

    var body: some View {
        HStack(spacing: DS.space(3)) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let laneCount = max(1, min(4, Int((h - 14) / 9)))
                let xs = picture.plots.map { CGFloat($0.range) * (w - 8) + 4 }
                let lanes = RadarLayout.lanes(for: xs, minGap: 9, laneCount: laneCount)
                let laneH = (h - 14) / CGFloat(laneCount)
                let points = picture.plots.indices.map {
                    (id: picture.plots[$0].id, point: CGPoint(x: xs[$0], y: laneH * (CGFloat(lanes[$0]) + 0.5)))
                }
                ZStack {
                    Canvas { g, _ in
                        var axis = Path()
                        axis.move(to: CGPoint(x: 0, y: h - 12)); axis.addLine(to: CGPoint(x: w, y: h - 12))
                        g.stroke(axis, with: .color(pal.line), lineWidth: DS.Stroke.line)
                        for age in picture.scale.rings {
                            let x = CGFloat(picture.scale.fraction(forAge: age)) * (w - 8) + 4
                            var t = Path(); t.move(to: CGPoint(x: x, y: 0)); t.addLine(to: CGPoint(x: x, y: h - 12))
                            g.stroke(t, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
                            g.draw(Text(RadarScale.label(age)).font(pal.mono(9)).foregroundColor(pal.faint),
                                   at: CGPoint(x: x, y: h - 1), anchor: .bottomTrailing)
                        }
                        let droids = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                        let ranges = Dictionary(picture.plots.map { ($0.id, $0.range) }, uniquingKeysWith: { a, _ in a })
                        for (id, p) in points {
                            guard let d = droids[id] else { continue }
                            let ink = d.status == .waiting || id == hovered ? 1 : RadarScale.ink(range: ranges[id] ?? 1)
                            RadarGlyph.draw(d.status, at: p, size: 3, opacity: ink, in: g, palette: pal)
                            if id == hovered {
                                g.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(pal.text),
                                         lineWidth: DS.Stroke.emphasis)
                            }
                        }
                    }
                    if ctx.droids.isEmpty { Text("No droids").font(pal.sans(11)).foregroundStyle(pal.faint) }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hovered = RadarLayout.hitTest(points, at: p, tolerance: 8)
                    case .ended: hovered = nil
                    }
                }
                .gesture(SpatialTapGesture().onEnded { v in
                    if let id = RadarLayout.hitTest(points, at: v.location, tolerance: 8) { ctx.open(id) }
                })
            }
            if !ctx.droids.isEmpty {
                Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
                RadarCalloutView(ctx: ctx, hovered: hovered, large: false)
                    .lineLimit(1)
                    .frame(width: 220, alignment: .leading)
            }
        }
        .padding(.horizontal, DS.space(3))
        .padding(.vertical, DS.space(1))
    }
}

#Preview("Radar · strip") { RadarView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Radar · column") { RadarView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Radar · compact") { RadarView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Radar · regular") { RadarView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Radar · large") { RadarView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Radar · 60") { RadarView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Radar · empty") { RadarView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
