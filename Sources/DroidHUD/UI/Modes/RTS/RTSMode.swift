import DroidHUDCore
import SwiftUI

// RTS: a top-down map of the fleet.
//
// Position: each workstream holds one territory; working and failed droids stand in it, fanned east to south of the
//   base, further out the longer they have been working (log scale: the faint rings mark 15m, 1h and 4h; 8h is the
//   far edge). Droids waiting on you queue at the base's right edge.
// Size: a territory's area follows what it draws: working, waiting and failed droids count three times, idle and
//   done ones once, so the busy workstream gets most of the map and idle-only ones shrink to tiles. The base grows
//   with the workstream's droid count.
// Colour: units take their status colour; orange appears only on droids waiting for you. The base shows idle
//   droids as a count, and done ones as "✓ n", only when there are any.
// Motion: none of its own. Units step outward as their time working grows, on each refresh.
// Large: idle droids are small squares in their base's garrison with the count under it, and each field or waiting
//   unit carries its short title.
// Labels: in a regular or large window where every territory has room, each territory carries its workstream's full name and
//   there is no list. Otherwise territories carry a number and the control-group list (beside the map at large,
//   below it elsewhere) is the legend: number, full workstream name, non-zero counts. Click a row or a territory to
//   highlight it; click a unit to open its droid.

enum RTSMode {
    static let descriptor = ModeDescriptor(
        id: "rts", name: "RTS", blurb: "Top-down map: workstreams are territories, droids walk out as they work.",
        symbol: "square.grid.3x3.topleft.filled", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(RTSView(ctx: $0)) })
}

struct RTSView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var selected: Int?
    @State private var hoveredGroup: Int?

    private var units: [RTSUnit] { ctx.droids.map(RTSUnit.init) }

    var body: some View {
        let names = RTSLayout.groups(units)
        let named = namesFitOnMap
        Group {
            if ctx.droids.isEmpty {
                Text("No droids").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch ctx.sizeClass {
                case .strip:
                    roster(names, horizontal: true).padding(.horizontal, DS.space(3))
                case .regular, .large where named:
                    VStack(spacing: 0) {
                        callout
                        RTSField(ctx: ctx, units: units, named: true, detailed: ctx.sizeClass == .large,
                                 selected: $selected, hoveredGroup: hoveredGroup)
                    }
                case .large:
                    HStack(spacing: 0) {
                        map
                        divider(vertical: true)
                        VStack(spacing: 0) {
                            callout
                            roster(names, horizontal: false)
                            Spacer(minLength: 0)
                        }
                        .frame(width: min(280, ctx.size.width * 0.34))
                    }
                case .column, .compact:
                    VStack(spacing: 0) {
                        callout
                        map
                        divider(vertical: false)
                        roster(names, horizontal: false)
                            .frame(maxHeight: ctx.size.height * (ctx.sizeClass == .column ? 0.5 : 0.48))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private var map: some View {
        RTSField(ctx: ctx, units: units, named: false, detailed: ctx.sizeClass == .large,
                 selected: $selected, hoveredGroup: hoveredGroup)
    }

    /// Whether every territory of a full-window large map is big enough to carry its name, so the side list can go
    /// and the map gets the whole window. Regular windows always name territories on the map.
    private var namesFitOnMap: Bool {
        guard ctx.sizeClass == .large else { return false }
        let callout: CGFloat = ctx.droids.contains { $0.status == .waiting } ? 24 : 0
        let m = RTSLayout.map(units, size: CGSize(width: ctx.size.width, height: ctx.size.height - callout),
                              now: ctx.now, header: RTSField.nameHeader(.large))
        // Names drop to 13pt over two lines and cut in the middle, so a narrow idle tile still holds one.
        return m.territories.allSatisfy { $0.rect.width >= 96 && $0.rect.height >= 90 }
    }

    private func divider(vertical: Bool) -> some View {
        Rectangle().fill(pal.line).frame(width: vertical ? DS.hairline : nil, height: vertical ? nil : DS.hairline)
    }

    /// Shown only while some droid is waiting on you.
    @ViewBuilder
    private var callout: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        if waiting > 0 {
            HStack(spacing: DS.space(2)) {
                Circle().strokeBorder(pal.accent, lineWidth: DS.Stroke.emphasis).frame(width: 9, height: 9)
                Text("\(waiting) need\(waiting == 1 ? "s" : "") you").dsLabel(pal.accent, in: pal)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.space(2)).frame(height: 24)
            .overlay(alignment: .bottom) { divider(vertical: false) }
        }
    }

    private func roster(_ names: [String?], horizontal: Bool) -> some View {
        RTSRoster(ctx: ctx, units: units, names: names, horizontal: horizontal,
                  width: ctx.sizeClass == .large ? min(280, ctx.size.width * 0.34) : ctx.size.width,
                  selected: $selected, hovered: $hoveredGroup)
    }
}

// MARK: - Glyphs

enum RTSGlyph {
    /// Working: a chevron facing away from its base. Waiting: an orange ring around a dot. Error: a filled square.
    static func draw(_ s: ModeStatus, at p: CGPoint, heading: Double, scale k: CGFloat = 1, pal: DS.Palette,
                     color: Color? = nil, in g: GraphicsContext) {
        let c = color ?? pal.status(s)
        func box(_ r: CGFloat) -> CGRect { CGRect(x: p.x - r * k, y: p.y - r * k, width: 2 * r * k, height: 2 * r * k) }
        switch s {
        case .working:
            let r: CGFloat = 4.5 * k
            func pt(_ a: Double, _ k: CGFloat) -> CGPoint {
                CGPoint(x: p.x + CGFloat(cos(heading + a)) * r * k, y: p.y + CGFloat(sin(heading + a)) * r * k)
            }
            var chev = Path()
            chev.move(to: pt(0, 1)); chev.addLine(to: pt(2.5, 1)); chev.addLine(to: pt(.pi, 0.35)); chev.addLine(to: pt(-2.5, 1))
            chev.closeSubpath()
            g.fill(chev, with: .color(c))
        case .waiting:
            g.fill(Path(ellipseIn: box(2)), with: .color(pal.accent))
            g.stroke(Path(ellipseIn: box(4.5)), with: .color(pal.accent),
                     lineWidth: DS.Stroke.emphasis)
        case .error:
            g.fill(Path(box(3)), with: .color(c))
        case .idle:
            g.stroke(Path(box(3.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            var tick = Path()
            tick.move(to: CGPoint(x: p.x - 3.5, y: p.y)); tick.addLine(to: CGPoint(x: p.x - 1, y: p.y + 3))
            tick.addLine(to: CGPoint(x: p.x + 3.5, y: p.y - 3))
            g.stroke(tick, with: .color(c), lineWidth: DS.Stroke.line)
        }
    }
}

// MARK: - Map

struct RTSField: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    let units: [RTSUnit]
    /// Territories carry their workstream's name instead of a number badge.
    let named: Bool
    /// Large map: idle droids are squares in their base's garrison, and units carry their titles.
    var detailed = false
    @Binding var selected: Int?
    let hoveredGroup: Int?
    @State private var hoveredUnit: String?
    @State private var hoveredTerritory: Int?
    /// Each droid's last activity stamp, and when its unit last pulsed for a change in it.
    @State private var stamps: [String: Date] = [:]
    @State private var pulses: [String: Date] = [:]

    /// What makes a unit pulse: its droid's last activity moving. Swap this for a per-tool-call counter once the
    /// event feed exists; `RTSLayout.pulsed` takes any equatable stamp.
    static func activityStamp(_ d: ModeDroid) -> Date? { d.lastActivity }

    private var currentStamps: [String: Date] {
        Dictionary(ctx.droids.compactMap { d in Self.activityStamp(d).map { (d.id, $0) } }, uniquingKeysWith: { a, _ in a })
    }

    /// Units title themselves at large, and at regular where they have room.
    private var labelled: Bool { detailed || ctx.sizeClass == .regular }

    var body: some View {
        GeometryReader { geo in
            let m = RTSLayout.map(units, size: geo.size, now: ctx.now,
                                  header: named ? Self.nameHeader(ctx.sizeClass) : RTSLayout.badgeHeader,
                                  pitch: 12 * glyphScale, garrison: detailed)
            let shown = shownUnits(m)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: pulses.isEmpty)) { tl in
                Canvas { g, _ in draw(m, at: tl.date, in: g) }
            }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        hoveredUnit = RTSLayout.hitTest(shown, at: p, tolerance: 8 * glyphScale)
                        hoveredTerritory = RTSLayout.territory(m, at: p)
                    case .ended:
                        hoveredUnit = nil; hoveredTerritory = nil
                    }
                }
                .onTapGesture { p in
                    if let id = RTSLayout.hitTest(shown, at: p, tolerance: 8 * glyphScale) {
                        ctx.open(id)
                    } else if let n = RTSLayout.territory(m, at: p) {
                        selected = selected == n ? nil : n
                    }
                }
                .help(help(m))
        }
        .clipped()
        .onAppear { stamps = currentStamps }
        .onChange(of: currentStamps) { _, now in
            let moved = RTSLayout.pulsed(previous: stamps, current: now)
            stamps = now
            guard !ctx.reduceMotion, !moved.isEmpty else { return }
            let start = Date()
            for id in moved { pulses[id] = start }
            DispatchQueue.main.asyncAfter(deadline: .now() + RTSLayout.pulseDuration + 0.05) {
                pulses = pulses.filter { Date().timeIntervalSince($0.value) < RTSLayout.pulseDuration }
            }
        }
    }

    /// Room at the top of a named territory: two lines of 15pt title at large, two of 13pt elsewhere.
    static func nameHeader(_ size: HUDSizeClass) -> CGFloat { size == .large ? 50 : 44 }

    /// Units read larger where the map has room.
    private var glyphScale: CGFloat {
        switch ctx.sizeClass {
        case .large: return 1.7
        case .regular: return 1.4
        default: return 1
        }
    }

    /// Where a territory's label goes: its number badge, or its name across the top.
    private func labelRect(_ t: RTSTerritory) -> CGRect {
        named && RTSLayout.carriesName(t, header: Self.nameHeader(ctx.sizeClass)) ? CGRect(x: t.rect.minX + 8, y: t.rect.minY + 6, width: t.rect.width - 16,
                       height: Self.nameHeader(ctx.sizeClass) - 10) : t.badge
    }

    private func help(_ m: RTSMap) -> String {
        if let id = hoveredUnit, let d = ctx.droids.first(where: { $0.id == id }) {
            let age = d.startedAt.map { " · " + RTSLayout.age(ctx.now.timeIntervalSince($0)) } ?? ""
            return "\(ctx.title(d)) · \(d.status.label)\(age)"
        }
        if let n = hoveredTerritory, let t = m.territories.first(where: { $0.number == n }) {
            return "\(n) · \(t.name ?? "Unassigned") · \(t.total) droid\(t.total == 1 ? "" : "s")"
        }
        return ""
    }

    private func draw(_ m: RTSMap, at date: Date, in g: GraphicsContext) {
        let focus = selected ?? hoveredGroup
        let largest = m.territories.max { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
        var ringLabels: [CGRect] = []
        for t in m.territories {
            if t.number == focus { g.fill(Path(t.rect), with: .color(pal.hover)) }
            if t.number == largest?.number, t.working + t.error > 0 { ringLabels = drawRings(t, in: g) }
        }
        // Territory borders: hairlines between neighbours, plus the focused one in the strong line colour.
        var borders = Path()
        for t in m.territories {
            if t.rect.minX > 0.5 { borders.move(to: CGPoint(x: t.rect.minX, y: t.rect.minY)); borders.addLine(to: CGPoint(x: t.rect.minX, y: t.rect.maxY)) }
            if t.rect.minY > 0.5 { borders.move(to: CGPoint(x: t.rect.minX, y: t.rect.minY)); borders.addLine(to: CGPoint(x: t.rect.maxX, y: t.rect.minY)) }
        }
        g.stroke(borders, with: .color(pal.line), lineWidth: DS.Stroke.line)
        if let t = m.territories.first(where: { $0.number == focus }) {
            g.stroke(Path(t.rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
        }
        for t in m.territories { drawBase(t, in: g) }
        for u in shownUnits(m) {
            // Garrisoned idle squares stay small so a grid of them fits inside the base.
            let k = u.status == .idle ? 1 : glyphScale
            RTSGlyph.draw(u.status, at: u.point, heading: u.heading, scale: k, pal: pal, in: g)
            if u.status != .waiting, let start = pulses[u.id],
               let p = RTSLayout.pulsePhase(elapsed: date.timeIntervalSince(start)) {
                // Activity blink: the unit flashes to full ink and settles back to its colour, once. Not a ring, so it
                // never reads as the needs-you ripple.
                RTSGlyph.draw(u.status, at: u.point, heading: u.heading, scale: k, pal: pal,
                              color: pal.text.opacity(1 - p), in: g)
            }
            if u.id == hoveredUnit {
                let r = 7 * k
                g.stroke(Path(ellipseIn: CGRect(x: u.point.x - r, y: u.point.y - r, width: r * 2, height: r * 2)),
                         with: .color(pal.text), lineWidth: DS.Stroke.line)
            }
        }
        if labelled { drawUnitLabels(m, avoiding: ringLabels, in: g) }
    }

    /// Each field and waiting unit's short title beside it, in 13pt secondary ink, cut at the tail to fit its
    /// territory. Tried on the roomier side first, then the other; a label that would overlap a unit, a base, a territory label
    /// or another unit label is left out (the tooltip still has it).
    private func drawUnitLabels(_ m: RTSMap, avoiding ringLabels: [CGRect], in g: GraphicsContext) {
        let droids = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let r = 6 * glyphScale
        let glyphs = m.units.filter { $0.status != .idle }
            .map { (id: $0.id, box: CGRect(x: $0.point.x - r, y: $0.point.y - r, width: r * 2, height: r * 2)) }
        var blocked: [CGRect] = m.territories.flatMap { t in
            [labelRect(t).insetBy(dx: -2, dy: -2), t.base.insetBy(dx: -2, dy: -2),
             CGRect(x: t.base.minX, y: t.base.maxY + 2, width: 90, height: 16)]
        } + ringLabels.map { $0.insetBy(dx: -2, dy: -1) }
        let font = pal.sans(13)
        for u in m.units where u.status != .idle {
            // Outside large, only units with at least 20pt to their nearest neighbour carry a title.
            if !detailed, glyphs.contains(where: { $0.id != u.id && hypot($0.box.midX - u.point.x, $0.box.midY - u.point.y) < 20 }) {
                continue
            }
            guard let d = droids[u.id], let t = m.territories.first(where: { $0.number == u.number }) else { continue }
            let area = t.rect.insetBy(dx: 4, dy: 2)
            let title = ctx.title(d)
            let rightRoom = area.maxX - (u.point.x + r + 3), leftRoom = (u.point.x - r - 3) - area.minX
            // Beside the unit on the roomier side, then the other; failing both, just above or below it.
            let sides: [Bool] = rightRoom >= min(leftRoom, 200) ? [true, false] : [false, true]
            var spots: [(Bool, CGFloat)] = sides.map { ($0, 0) }
            for s in sides { spots += [(s, -1), (s, 1)] }
            for (right, dy) in spots {
                let x0 = dy == 0 ? (right ? u.point.x + r + 3 : u.point.x - r - 3) : (right ? u.point.x - r : u.point.x + r)
                let room = min(right ? area.maxX - x0 : x0 - area.minX, 200)
                guard room >= 40, let fit = tailFit(title, width: room, font: font, in: g) else { continue }
                let y = u.point.y + dy * (r + 1 + fit.size.height / 2)
                let box = CGRect(x: right ? x0 : x0 - fit.size.width, y: y - fit.size.height / 2,
                                 width: fit.size.width, height: fit.size.height)
                guard area.contains(box), !blocked.contains(where: { $0.intersects(box) }),
                      !glyphs.contains(where: { $0.id != u.id && $0.box.intersects(box) }) else { continue }
                g.draw(fit.text, at: CGPoint(x: box.minX, y: box.midY), anchor: .leading)
                blocked.append(box.insetBy(dx: -2, dy: -1))
                break
            }
        }
    }

    /// `s` set in `font`, cut at the tail with "…" until it is at most `width` wide; nil if not even a few
    /// characters fit.
    private func tailFit(_ s: String, width: CGFloat, font: Font, in g: GraphicsContext)
        -> (text: GraphicsContext.ResolvedText, size: CGSize)? {
        func resolve(_ str: String) -> (GraphicsContext.ResolvedText, CGSize) {
            let t = g.resolve(Text(str).font(font).foregroundColor(pal.text2))
            return (t, t.measure(in: CGSize(width: CGFloat.infinity, height: 40)))
        }
        let full = resolve(s)
        if full.1.width <= width { return full }
        var lo = 3, hi = s.count - 1, best: (GraphicsContext.ResolvedText, CGSize)?
        while lo <= hi {
            let mid = (lo + hi) / 2
            let cut = resolve(s.prefix(mid).trimmingCharacters(in: .whitespaces) + "…")
            if cut.1.width <= width { best = cut; lo = mid + 1 } else { hi = mid - 1 }
        }
        return best
    }

    /// A territory's workstream name: title size at large, dropping to body size if it needs more than two lines;
    /// body size elsewhere. A name that still doesn't fit is cut in the middle (the tooltip has it in full). Returns
    /// false, drawing nothing, when not even a cut name fits.
    private func drawName(_ t: RTSTerritory, in g: GraphicsContext) -> Bool {
        let box = labelRect(t)
        let color = t.name == nil ? pal.text2 : pal.text
        let name = t.name ?? "Unassigned"
        func resolve(_ s: String, _ size: CGFloat) -> GraphicsContext.ResolvedText {
            g.resolve(Text(s).font(pal.sans(size, weight: .medium)).foregroundColor(color))
        }
        func fits(_ r: GraphicsContext.ResolvedText) -> Bool {
            r.measure(in: CGSize(width: box.width, height: .infinity)).height <= box.height
        }
        if ctx.sizeClass == .large, case let big = resolve(name, 15), fits(big) { g.draw(big, in: box); return true }
        let text = resolve(name, 13)
        if fits(text) { g.draw(text, in: box); return true }
        var lo = 2, hi = name.count - 1, best: GraphicsContext.ResolvedText?
        while lo <= hi {
            let keep = (lo + hi) / 2
            let cut = resolve(String(name.prefix(keep - keep / 2)).trimmingCharacters(in: .whitespaces) + "…"
                              + String(name.suffix(keep / 2)).trimmingCharacters(in: .whitespaces), 13)
            if fits(cut) { best = cut; lo = keep + 1 } else { hi = keep - 1 }
        }
        guard let best else { return false }
        g.draw(best, in: box)
        return true
    }

    /// Faint 15m / 1h / 4h rings around the biggest base, so distance reads as time. Each label goes at the first
    /// of its ring's top end, bottom end or middle that doesn't collide with a label already placed. Returns the
    /// ring labels' boxes so unit titles can keep clear of them.
    @discardableResult
    private func drawRings(_ t: RTSTerritory, in g: GraphicsContext) -> [CGRect] {
        guard t.rect.width >= 150, t.rect.height >= 130 else { return [] }
        var placed: [CGRect] = [labelRect(t).insetBy(dx: -2, dy: -2), t.base.insetBy(dx: -2, dy: -2)]
        for r in RTSLayout.rings {
            let ring = RTSLayout.ring(territory: t, seconds: r.seconds)
            func at(_ a: Double) -> CGPoint {
                CGPoint(x: ring.center.x + CGFloat(cos(a)) * ring.rx, y: ring.center.y + CGFloat(sin(a)) * ring.ry)
            }
            var arc = Path()
            let steps = 24
            for i in 0...steps {
                let p = at(Double.pi / 2 * Double(i) / Double(steps))
                if i == 0 { arc.move(to: p) } else { arc.addLine(to: p) }
            }
            g.stroke(arc, with: .color(pal.line), style: StrokeStyle(lineWidth: DS.Stroke.line, dash: [2, 3]))

            let label = g.resolve(Text(r.label).font(pal.mono(10)).foregroundColor(pal.faint))
            let sz = label.measure(in: CGSize(width: 60, height: 20))
            let top = at(0), bottom = at(.pi / 2), mid = at(.pi / 4)
            let spots: [(CGPoint, UnitPoint)] = [
                (CGPoint(x: top.x, y: top.y - 3), .bottom),
                (CGPoint(x: bottom.x - 4, y: bottom.y), .trailing),
                (CGPoint(x: mid.x + 4, y: mid.y - 3), .bottomLeading),
            ]
            for (p, anchor) in spots {
                let box = CGRect(x: p.x - sz.width * anchor.x, y: p.y - sz.height * anchor.y, width: sz.width, height: sz.height)
                guard t.rect.insetBy(dx: 2, dy: 2).contains(box), !placed.contains(where: { $0.intersects(box.insetBy(dx: -3, dy: -1)) })
                else { continue }
                g.draw(label, at: p, anchor: anchor)
                placed.append(box)
                break
            }
        }
        return Array(placed.dropFirst(2))
    }

    /// The idle count grows with its base, on the HUD's type scale: label, body, title, numeral.
    private func idleSize(_ side: CGFloat) -> CGFloat {
        side >= 72 ? 28 : side >= 44 ? 15 : side >= 30 ? 13 : 10
    }

    /// The units drawn and hit-tested: a base too short for the count line under it shows the number inside
    /// instead of its garrison squares.
    private func shownUnits(_ m: RTSMap) -> [RTSPlacedUnit] {
        guard detailed else { return m.units }
        let crowded = Set(m.territories.filter { !countFitsUnderBase($0) }.map(\.number))
        return m.units.filter { $0.status != .idle || !crowded.contains($0.number) }
    }

    private func countFitsUnderBase(_ t: RTSTerritory) -> Bool { t.rect.maxY - t.base.maxY >= 16 }

    private func drawBase(_ t: RTSTerritory, in g: GraphicsContext) {
        // Number badge: the key into the list, and the label of last resort on a named map.
        if !named || !RTSLayout.carriesName(t, header: Self.nameHeader(ctx.sizeClass)) || !drawName(t, in: g) {
            let badge = Path(roundedRect: t.badge, cornerRadius: DS.Radius.xs)
            g.stroke(badge, with: .color(pal.lineStrong), lineWidth: DS.Stroke.line)
            g.draw(Text("\(t.number)").font(pal.mono(10)).foregroundColor(pal.text),
                   at: CGPoint(x: t.badge.midX, y: t.badge.midY), anchor: .center)
        }

        // A base with nobody garrisoned is drawn quieter, so it reads as "none idle" rather than missing data.
        let base = Path(roundedRect: t.base, cornerRadius: DS.Radius.sm)
        g.fill(base, with: .color(t.idle > 0 ? pal.surface : pal.surface.opacity(0.4)))
        g.stroke(base, with: .color(t.idle > 0 ? pal.lineStrong : pal.line), lineWidth: DS.Stroke.line)
        if detailed, t.idle == 0 {
            // Empty garrison: its slots in faint outline, so the base reads as "nobody home", not a blank box.
            var slots = Path()
            for p in RTSLayout.garrisonSlots(base: t.base, count: .max) {
                slots.addRect(CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
            }
            g.stroke(slots, with: .color(pal.line), lineWidth: DS.Stroke.line)
        }
        if detailed {
            // The garrison's squares are drawn with the units; its count goes under the base.
            var parts: [String] = []
            if t.idle > 0 { parts.append("\(t.idle) idle") }
            if t.done > 0 { parts.append("✓ \(t.done)") }
            if !parts.isEmpty, countFitsUnderBase(t) {
                g.draw(Text(parts.joined(separator: "  ")).font(pal.mono(10)).foregroundColor(pal.text2),
                       at: CGPoint(x: t.base.minX, y: t.base.maxY + 4), anchor: .topLeading)
                return
            }
            // No room for the line under a small tile's base: fall back to the count inside it.
        }
        if t.idle > 0 {
            g.draw(Text("\(t.idle)").font(pal.mono(idleSize(t.base.width))).monospacedDigit().foregroundColor(pal.text2),
                   at: CGPoint(x: t.base.midX, y: t.base.midY), anchor: .center)
        }
        if t.done > 0, t.rect.maxY - t.base.maxY >= 16 {
            g.draw(Text("✓ \(t.done)").font(pal.mono(10)).foregroundColor(pal.faint),
                   at: CGPoint(x: t.base.minX, y: t.base.maxY + 3), anchor: .topLeading)
        }
    }
}

// MARK: - Control groups (the legend)

struct RTSRoster: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    let units: [RTSUnit]
    let names: [String?]
    let horizontal: Bool
    /// The list's width, which decides whether counts fit beside the names.
    let width: CGFloat
    @Binding var selected: Int?
    @Binding var hovered: Int?

    var body: some View {
        if horizontal {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.space(1)) {
                    ForEach(Array(names.enumerated()), id: \.offset) { i, name in row(i + 1, name) }
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            // The whole list at its natural height when it fits; scrolling only when it doesn't.
            ViewThatFits(in: .vertical) {
                list
                ScrollView(showsIndicators: false) { list }
            }
        }
    }

    /// Counts move under the name when, beside them, the name would have under 110pt, where a long word could
    /// break mid-word. Estimated from Geist Mono 10's advance (about 6pt) so the decision is made before layout.
    private func stacked(_ counts: [(ModeStatus, Int)]) -> Bool {
        guard !horizontal else { return false }
        let countsWidth = counts.reduce(CGFloat(0)) { $0 + 10 + 3 + CGFloat(String($1.1).count) * 6.2 + DS.space(2) }
        let nameWidth = width - 16 - DS.space(2) * 4 - countsWidth
        return nameWidth < 110
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(names.enumerated()), id: \.offset) { i, name in row(i + 1, name) }
        }
        .padding(.vertical, DS.space(1))
    }

    private func row(_ number: Int, _ name: String?) -> some View {
        let members = units.filter { $0.group == name }
        func n(_ s: ModeStatus) -> Int { members.filter { $0.status == s }.count }
        let counts = [ModeStatus.waiting, .error, .working, .idle, .done].map { ($0, n($0)) }.filter { $0.1 > 0 }
        let isOn = selected == number
        let stacked = stacked(counts)
        let title = Text(name ?? "Unassigned").font(pal.sans(13)).foregroundStyle(name == nil ? pal.text2 : pal.text)
        return Button { selected = isOn ? nil : number } label: {
            HStack(alignment: .top, spacing: DS.space(2)) {
                Text("\(number)").font(pal.mono(10)).foregroundStyle(pal.text)
                    .frame(width: 16, height: 14)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(pal.lineStrong, lineWidth: DS.Stroke.line))
                    .padding(.top, 2)
                if stacked {
                    VStack(alignment: .leading, spacing: 2) {
                        title.lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        countList(counts)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .top, spacing: DS.space(2)) {
                        title.lineLimit(horizontal ? 1 : 2).fixedSize(horizontal: horizontal, vertical: true)
                            .frame(maxWidth: horizontal ? nil : .infinity, alignment: .leading)
                        countList(counts).padding(.top, 3)
                    }
                }
            }
            .padding(.horizontal, DS.space(2)).padding(.vertical, 3)
            .background(isOn || hovered == number ? pal.hover : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? number : (hovered == number ? nil : hovered) }
        .help("\(name ?? "Unassigned") · \(members.count) droid\(members.count == 1 ? "" : "s")")
    }

    /// Non-zero counts only, each behind its map glyph.
    private func countList(_ counts: [(ModeStatus, Int)]) -> some View {
        HStack(spacing: DS.space(2)) {
            ForEach(counts, id: \.0) { s, k in
                HStack(spacing: 3) {
                    Canvas { g, sz in RTSGlyph.draw(s, at: CGPoint(x: sz.width / 2, y: sz.height / 2), heading: 0, pal: pal, in: g) }
                        .frame(width: 10, height: 10)
                    Text("\(k)").font(pal.mono(10)).monospacedDigit()
                        .foregroundStyle(s == .waiting ? pal.accent : pal.text2)
                }
                .help("\(k) \(s.label.lowercased())")
            }
        }
        .fixedSize()
    }
}

#Preview("RTS · strip") { RTSView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("RTS · column") { RTSView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("RTS · compact") { RTSView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("RTS · regular") { RTSView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("RTS · large") { RTSView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("RTS · 60") { RTSView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("RTS · empty") { RTSView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
