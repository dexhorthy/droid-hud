import DroidHUDCore
import SwiftUI

enum RhythmMode {
    static let descriptor = ModeDescriptor(
        id: "rhythm", name: "Rhythm", blurb: "A note highway: each lane is a workstream, droids scroll toward the hit line.",
        symbol: "music.note.list", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(RhythmView(ctx: $0)) })
}

struct RhythmView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var p: DS.Palette { .dark }
    private var sc: HUDSizeClass { ctx.sizeClass }
    private var W: Double { Double(ctx.size.width) }
    private var H: Double { Double(ctx.size.height) }

    private var maxLanes: Int {
        switch sc {
        case .large: return 6
        case .regular: return 5
        case .compact: return 4
        case .column: return 3
        case .strip: return 3
        }
    }

    /// Room under the hit line for finished notes.
    private var doneZone: Double {
        switch sc {
        case .large: return 56
        case .regular: return 48
        case .compact: return 22
        case .column: return 84
        case .strip: return 0
        }
    }

    private var headerH: Double { sc == .compact || sc == .column ? 30 : 44 }
    private var footerH: Double {
        switch sc {
        case .large: return 18 + 28
        case .regular: return 22
        case .compact: return 14
        case .column: return 20
        case .strip: return 0
        }
    }

    private func highway(lanes: Int) -> RhythmLayout.Highway {
        let hitY = H - footerH - doneZone - 8
        let inset: Double = sc == .large ? 24 : 12
        let hitW = W - inset * 2
        let flat = sc == .column
        return RhythmLayout.Highway(topY: headerH + 4, hitY: hitY, bottomY: hitY + doneZone, centerX: W / 2,
                                    hitWidth: hitW, topWidth: flat ? hitW : hitW * (sc == .compact ? 0.55 : 0.42),
                                    lanes: max(lanes, 1), perspective: flat ? 0 : 1.6)
    }

    var body: some View {
        let lanes = RhythmLayout.lanes(for: ctx.droids, maxLanes: maxLanes, now: ctx.now)
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let combo = RhythmLayout.combo(ctx.droids)
        let score = RhythmLayout.score(ctx.droids)

        ZStack(alignment: .topLeading) {
            if sc == .strip {
                strip(lanes, byId: byId, combo: combo, score: score)
            } else {
                let hw = highway(lanes: lanes.count)
                let marks = placements(lanes, hw)
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                    Canvas { g, _ in
                        drawBeats(g, hw, time: tl.date.timeIntervalSinceReferenceDate)
                    }
                }
                .allowsHitTesting(false)
                Canvas { g, _ in drawHighway(g, hw, lanes: lanes, marks: marks, byId: byId) }
                    .allowsHitTesting(false)
                ForEach(marks, id: \.id) { m in hitTarget(m.id, at: m.point, size: m.size, byId: byId) }
                if lanes.isEmpty {
                    emptyLabel("NO NOTES · NO DROIDS", at: CGPoint(x: W / 2, y: (hw.topY + hw.hitY) / 2))
                }
                header(combo: combo, score: score)
                if sc == .large { legend }
                if let id = hovered, let d = byId[id], let m = marks.first(where: { $0.id == id }) { callout(d, at: m.point) }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Placement

    struct Mark { let id: String; let point: CGPoint; let size: CGSize; let status: ModeStatus; let perfect: Bool }

    /// Screen positions of every drawn note. Waiting notes past a lane's capacity and finished notes
    /// past the done zone are left out here and counted as "+N" by `overflow`.
    private func placements(_ lanes: [RhythmLayout.Lane], _ hw: RhythmLayout.Highway) -> [Mark] {
        var out: [Mark] = []
        for (li, lane) in lanes.enumerated() {
            let laneW = hw.width(0) / Double(hw.lanes)
            let gemW = min(laneW * 0.42, 26), gemH = max(4, min(gemW * 0.34, 8))
            let cap = RhythmLayout.waitingCapacity(laneWidth: laneW, pitch: gemW + 8)
            let shownWaiting = min(cap, lane.waiting)
            var waitingIndex = 0, doneIndex = 0
            let doneRows = max(1, Int((doneZone - 6) / 10))
            for n in lane.notes {
                switch n.status {
                case .waiting:
                    defer { waitingIndex += 1 }
                    guard waitingIndex < cap else { continue }
                    // Side by side, centred in the lane.
                    let off = (Double(waitingIndex) - Double(shownWaiting - 1) / 2) * (gemW + 8)
                    let pt = CGPoint(x: hw.laneCenterX(li, depth: 0) + off, y: hw.hitY)
                    out.append(Mark(id: n.id, point: pt, size: CGSize(width: gemW, height: gemH), status: n.status, perfect: false))
                case .done:
                    defer { doneIndex += 1 }
                    guard doneIndex < doneRows * 3 else { continue }
                    // Finished notes fill the done zone in rows of three under their lane.
                    let row = doneIndex / 3, col = doneIndex % 3 - 1
                    let pt = CGPoint(x: hw.laneCenterX(li, depth: 0) + Double(col) * min(12, laneW / 3.2),
                                     y: hw.hitY + 12 + Double(row) * 10)
                    out.append(Mark(id: n.id, point: pt, size: CGSize(width: 8, height: 8), status: .done, perfect: n.perfect))
                default:
                    let s = max(hw.scale(n.depth), 0.6)
                    out.append(Mark(id: n.id, point: hw.point(lane: li, depth: n.depth),
                                    size: CGSize(width: gemW * s, height: max(3, gemH * s)), status: n.status, perfect: false))
                }
            }
        }
        return out
    }

    // MARK: Drawing

    private func drawBeats(_ g: GraphicsContext, _ hw: RhythmLayout.Highway, time: TimeInterval) {
        var beats = Path()
        for d in RhythmLayout.beats(time: time, reduceMotion: ctx.reduceMotion) where d > 0.02 {
            let y = hw.y(d)
            beats.move(to: CGPoint(x: hw.edgeX(0, depth: d), y: y))
            beats.addLine(to: CGPoint(x: hw.edgeX(hw.lanes, depth: d), y: y))
        }
        g.stroke(beats, with: .color(p.line), lineWidth: DS.Stroke.hairline)
    }

    private func drawHighway(_ g: GraphicsContext, _ hw: RhythmLayout.Highway, lanes: [RhythmLayout.Lane], marks: [Mark],
                             byId: [String: ModeDroid]) {
        // Lane edges from the far end to the bottom of the done zone.
        var edges = Path()
        for i in 0...hw.lanes {
            edges.move(to: CGPoint(x: hw.edgeX(i, depth: 1), y: hw.y(1)))
            edges.addLine(to: CGPoint(x: hw.edgeX(i, depth: 0), y: hw.hitY))
            edges.addLine(to: CGPoint(x: hw.edgeX(i, depth: 0), y: hw.bottomY))
        }
        g.stroke(edges, with: .color(p.line), lineWidth: DS.Stroke.line)

        // Hit line and one target per lane.
        var hit = Path()
        hit.move(to: CGPoint(x: hw.edgeX(0, depth: 0), y: hw.hitY))
        hit.addLine(to: CGPoint(x: hw.edgeX(hw.lanes, depth: 0), y: hw.hitY))
        g.stroke(hit, with: .color(p.text2), lineWidth: DS.Stroke.line)
        let laneW = hw.width(0) / Double(hw.lanes)
        let gemW = CGFloat(min(laneW * 0.42, 26)), gemH = max(4, min(gemW * 0.34, 8))
        for (li, lane) in lanes.enumerated() where lane.waiting == 0 {
            let c = hw.point(lane: li, depth: 0)
            let r = CGRect(x: c.x - gemW / 2 - 2, y: c.y - gemH / 2 - 2, width: gemW + 4, height: gemH + 4)
            g.fill(Path(roundedRect: r, cornerRadius: (gemH + 4) / 2), with: .color(p.bg))
            g.stroke(Path(roundedRect: r, cornerRadius: (gemH + 4) / 2), with: .color(p.lineStrong), lineWidth: DS.Stroke.line)
        }

        for m in marks { drawNote(g, m) }

        // Per lane: "+N" for waiting notes that didn't fit on the line, "+N" for finished overflow,
        // and the lane name. Only the freshest hit on the whole highway gets PERFECT.
        let freshest = ctx.droids.filter { RhythmLayout.isPerfect($0, now: ctx.now) }
            .max { ($0.lastActivity ?? .distantPast, $1.id) < ($1.lastActivity ?? .distantPast, $0.id) }?.id
        for (li, lane) in lanes.enumerated() {
            let cx = hw.laneCenterX(li, depth: 0)
            let shown = Set(marks.map(\.id))
            let hiddenWaiting = lane.notes.filter { $0.status == .waiting && !shown.contains($0.id) }.count
            if hiddenWaiting > 0 {
                let t = g.resolve(Text("+\(hiddenWaiting)").font(DS.Typeface.micro).foregroundColor(p.accent))
                let s = t.measure(in: CGSize(width: 40, height: 12))
                g.draw(t, at: CGPoint(x: hw.edgeX(li + 1, depth: 0) - s.width / 2 - 3, y: hw.hitY - gemH - 6), anchor: .center)
            }
            let hiddenDone = lane.notes.filter { $0.status == .done && !shown.contains($0.id) }.count
            if hiddenDone > 0 && doneZone > 24 {
                let t = g.resolve(Text("+\(hiddenDone)").font(DS.Typeface.micro).foregroundColor(p.text3))
                g.draw(t, at: CGPoint(x: cx, y: hw.bottomY - 4), anchor: .center)
            }
            if hiddenWaiting == 0, let fresh = lane.notes.first(where: { $0.id == freshest }), sc != .compact,
               let m = marks.first(where: { $0.id == fresh.id }) {
                let t = g.resolve(Text("PERFECT").font(DS.Typeface.mono(8)).tracking(0.8).foregroundColor(p.text2))
                let s = t.measure(in: CGSize(width: 80, height: 12))
                if s.width < laneW - 4 {
                    g.draw(t, at: CGPoint(x: cx, y: hw.hitY - gemH / 2 - 9), anchor: .center)
                } else {
                    g.draw(t, at: CGPoint(x: m.point.x, y: m.point.y), anchor: .center)
                }
            }
            let name = lane.name.uppercased()
            let maxChars = max(3, Int((laneW - 6) / 6.2))
            let label = name.count > maxChars ? String(name.prefix(maxChars - 1)) + "…" : name
            var t = Text(label).font(DS.Typeface.micro).tracking(0.6).foregroundColor(p.text3)
            if lane.waiting > 0 && sc != .compact { t = t + Text(" \(lane.waiting)").font(DS.Typeface.micro).foregroundColor(p.accent) }
            g.draw(g.resolve(t), at: CGPoint(x: cx, y: hw.bottomY + 9), anchor: .center)
        }
    }

    private func drawNote(_ g: GraphicsContext, _ m: Mark) {
        let c = DS.status(m.status)
        let r = CGRect(x: m.point.x - m.size.width / 2, y: m.point.y - m.size.height / 2, width: m.size.width, height: m.size.height)
        let gem = Path(roundedRect: r, cornerRadius: m.size.height / 2)
        switch m.status {
        case .working:
            g.fill(gem, with: .color(c))
        case .waiting:
            g.fill(gem, with: .color(c))
            let o = r.insetBy(dx: -3, dy: -3)
            g.stroke(Path(roundedRect: o, cornerRadius: o.height / 2), with: .color(c), lineWidth: DS.Stroke.line)
        case .idle:
            g.stroke(Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: m.size.height / 2),
                     with: .color(p.text3), lineWidth: DS.Stroke.line)
        case .error:
            g.stroke(Path(r.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            let s: CGFloat = 3
            var check = Path()
            check.move(to: CGPoint(x: m.point.x - s, y: m.point.y))
            check.addLine(to: CGPoint(x: m.point.x - s * 0.25, y: m.point.y + s * 0.75))
            check.addLine(to: CGPoint(x: m.point.x + s, y: m.point.y - s * 0.8))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round))
        }
        if m.id == hovered {
            let o = r.insetBy(dx: -5, dy: -5)
            g.stroke(Path(roundedRect: o, cornerRadius: min(o.height, o.width) / 2), with: .color(p.text), lineWidth: DS.Stroke.emphasis)
        }
    }

    private func hitTarget(_ id: String, at pt: CGPoint, size: CGSize, byId: [String: ModeDroid]) -> some View {
        Color.clear
            .frame(width: max(size.width + 4, 10), height: max(size.height + 4, 10))
            .contentShape(Rectangle())
            .help(byId[id].map { "\($0.title) · \($0.status.label)" } ?? "")
            .onHover { inside in
                if inside { hovered = id; ctx.focus(id) } else if hovered == id { hovered = nil }
            }
            .onTapGesture { ctx.open(id) }
            .position(pt)
    }

    // MARK: Chrome

    private func header(combo: Int, score: Int) -> some View {
        HStack(spacing: 10) {
            Text("Rhythm").dsLabel(p.text2).lineLimit(1)
            Spacer(minLength: 4)
            if sc != .column {
                Text("COMBO ×\(combo)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).lineLimit(1).fixedSize()
            }
            Text(RhythmLayout.scoreText(score)).font(DS.Typeface.mono(sc == .compact || sc == .column ? 10 : 12, .medium))
                .tracking(1).foregroundStyle(p.text).monospacedDigit().lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.top, sc == .compact || sc == .column ? 8 : 12)
        .frame(width: ctx.size.width, alignment: .leading)
    }

    private func emptyLabel(_ s: String, at pt: CGPoint) -> some View {
        Text(s).dsLabel(p.text3)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(p.bg, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.line, lineWidth: DS.Stroke.line))
            .position(pt)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([ModeStatus.waiting, .working, .idle, .error, .done], id: \.self) { s in
                HStack(spacing: 5) {
                    Canvas { g, size in
                        drawNote(g, Mark(id: "", point: CGPoint(x: size.width / 2, y: size.height / 2),
                                         size: s == .done ? CGSize(width: 8, height: 8) : CGSize(width: 12, height: 5), status: s, perfect: false))
                    }
                    .frame(width: 20, height: 12)
                    Text(s.label).font(DS.Typeface.micro).tracking(0.7).textCase(.uppercase).foregroundStyle(p.text3).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Text("CLOSER TO THE LINE = FURTHER ALONG").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(width: ctx.size.width, height: 28, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(p.line).frame(height: DS.Stroke.line) }
        .offset(y: ctx.size.height - 28)
    }

    private func callout(_ d: ModeDroid, at pt: CGPoint) -> some View {
        let w: CGFloat = min(210, ctx.size.width - 16)
        let x = min(max(pt.x + 12, 8), ctx.size.width - w - 8)
        let y = sc == .strip ? 4 : (pt.y + 56 > ctx.size.height ? max(pt.y - 52, 0) : pt.y + 12)
        let detail = d.status == .working && d.progress != nil ? "\(Int(((d.progress ?? 0) * 100).rounded()))%" : d.status.label
        return VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(DS.Typeface.caption).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
            Text("\(detail) · \(d.workstream ?? RhythmLayout.unassignedName)")
                .dsLabel(d.status == .waiting ? p.accent : p.text3, size: 9).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(width: w, alignment: .leading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).strokeBorder(p.line, lineWidth: DS.Stroke.line))
        .offset(x: x, y: y)
        .allowsHitTesting(false)
    }

    // MARK: Strip

    /// Sideways highway: the hit line on the left, notes arrive from the right, one row per lane.
    private func strip(_ lanes: [RhythmLayout.Lane], byId: [String: ModeDroid], combo: Int, score: Int) -> some View {
        let hitX = 150.0, farX = W - 170
        let rows = max(lanes.count, 1)
        let top = 8.0, rowH = (H - 16) / Double(rows)
        var marks: [Mark] = []
        for (li, lane) in lanes.enumerated() {
            let y = top + rowH * (Double(li) + 0.5)
            let gemH = min(rowH * 0.45, 7), gemW = gemH * 2.4
            var w = 0, dn = 0
            for n in lane.notes {
                switch n.status {
                case .waiting:
                    defer { w += 1 }
                    guard w < 2 else { continue }
                    marks.append(Mark(id: n.id, point: CGPoint(x: hitX + Double(w) * (gemW + 6), y: y), size: CGSize(width: gemW, height: gemH), status: .waiting, perfect: false))
                case .done:
                    defer { dn += 1 }
                    guard dn < 3 else { continue }
                    marks.append(Mark(id: n.id, point: CGPoint(x: hitX - 14 - Double(dn) * 10, y: y), size: CGSize(width: 8, height: 8), status: .done, perfect: n.perfect))
                default:
                    marks.append(Mark(id: n.id, point: CGPoint(x: hitX + 24 + (farX - hitX - 24) * n.depth, y: y),
                                      size: CGSize(width: gemW, height: gemH), status: n.status, perfect: false))
                }
            }
        }
        return ZStack(alignment: .topLeading) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                Canvas { g, _ in
                    var beats = Path()
                    for d in RhythmLayout.beats(time: tl.date.timeIntervalSinceReferenceDate, reduceMotion: ctx.reduceMotion) where d > 0.03 {
                        let x = hitX + 24 + (farX - hitX - 24) * d
                        beats.move(to: CGPoint(x: x, y: top)); beats.addLine(to: CGPoint(x: x, y: H - top))
                    }
                    g.stroke(beats, with: .color(p.line), lineWidth: DS.Stroke.hairline)
                }
            }
            .allowsHitTesting(false)
            Canvas { g, _ in
                var rails = Path()
                for i in 0...rows {
                    let y = top + rowH * Double(i)
                    rails.move(to: CGPoint(x: hitX - 40, y: y)); rails.addLine(to: CGPoint(x: farX, y: y))
                }
                g.stroke(rails, with: .color(p.line), lineWidth: DS.Stroke.hairline)
                var hit = Path()
                hit.move(to: CGPoint(x: hitX - gemOffset, y: top)); hit.addLine(to: CGPoint(x: hitX - gemOffset, y: H - top))
                g.stroke(hit, with: .color(p.text2), lineWidth: DS.Stroke.line)
                for m in marks { drawNote(g, m) }
                for (li, lane) in lanes.enumerated() {
                    let y = top + rowH * (Double(li) + 0.5)
                    let hidden = max(0, lane.waiting - 2)
                    if hidden > 0 {
                        g.draw(g.resolve(Text("+\(hidden)").font(DS.Typeface.micro).foregroundColor(p.accent)),
                               at: CGPoint(x: hitX + 34, y: y), anchor: .leading)
                    }
                }
            }
            .allowsHitTesting(false)
            ForEach(marks, id: \.id) { m in hitTarget(m.id, at: m.point, size: m.size, byId: byId) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lanes.enumerated()), id: \.offset) { _, lane in
                    Text(lane.name.uppercased()).font(DS.Typeface.mono(lanes.count > 2 ? 8 : 9)).tracking(0.5)
                        .foregroundStyle(p.text3).lineLimit(1).frame(height: rowH)
                }
            }
            .frame(width: 62, alignment: .leading)
            .offset(x: 12, y: top)
            if lanes.isEmpty {
                Text("NO NOTES · NO DROIDS").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3)
                    .frame(width: ctx.size.width, height: ctx.size.height)
            }
            HStack(spacing: 10) {
                Text("×\(combo)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).fixedSize()
                Text(RhythmLayout.scoreText(score)).font(DS.Typeface.mono(12, .medium)).tracking(1).foregroundStyle(p.text)
                    .monospacedDigit().fixedSize()
            }
            .frame(width: 150, height: ctx.size.height, alignment: .trailing)
            .offset(x: farX + 4)
            if let id = hovered, let d = byId[id], let m = marks.first(where: { $0.id == id }) { callout(d, at: m.point) }
        }
    }

    private var gemOffset: Double { 10 }
}

#Preview("Rhythm · strip") { RhythmView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Rhythm · column") { RhythmView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Rhythm · compact") { RhythmView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Rhythm · regular") { RhythmView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Rhythm · large") { RhythmView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Rhythm · 60") { RhythmView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Rhythm · empty") { RhythmView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
