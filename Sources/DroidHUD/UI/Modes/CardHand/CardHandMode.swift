import DroidHUDCore
import SwiftUI

enum CardHandMode {
    static let descriptor = ModeDescriptor(
        id: "card-hand", name: "Card Hand",
        blurb: "A card battler: working droids on the board, droids that need you raised in your hand.",
        symbol: "rectangle.portrait.on.rectangle.portrait", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(CardHandView(ctx: $0)) })
}

struct CardHandView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var narrow: Bool { ctx.sizeClass == .compact || ctx.sizeClass == .column }
    private var roomy: Bool { ctx.sizeClass == .regular || ctx.sizeClass == .large }
    private var padding: CGFloat {
        switch ctx.sizeClass {
        case .strip: return DS.space(1)
        case .compact, .column: return DS.space(2)
        case .regular, .large: return DS.space(3)
        }
    }
    private var handShare: CGFloat {
        switch ctx.sizeClass {
        case .column: return 0.24
        case .compact: return 0.42
        default: return 0.38
        }
    }
    private var maxCard: CGFloat { ctx.sizeClass == .large ? 84 : 72 }

    var body: some View {
        let droids = ctx.droids
        Group {
            if isStrip {
                HStack(spacing: DS.space(3)) {
                    Text("Hand").dsLabel(pal.text2, in: pal)
                    field(droids)
                    summary(droids).frame(width: 170, alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header(droids)
                    field(droids)
                    if roomy { legend }
                }
            }
        }
        .padding(.horizontal, isStrip ? DS.space(3) : padding)
        .padding(.vertical, padding)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(pal.bg)
    }

    // MARK: Chrome

    private func header(_ droids: [ModeDroid]) -> some View {
        HStack(spacing: DS.space(2)) {
            if let d = droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: DS.space(1))
                Text(d.status.label).dsLabel(d.status == .waiting ? pal.accent : pal.text2, size: 9, in: pal).lineLimit(1)
            } else {
                Text("Card hand").dsLabel(pal.text2, in: pal).lineLimit(1)
                Spacer(minLength: DS.space(1))
                summary(droids)
            }
        }
        .frame(height: 16)
    }

    private func summary(_ droids: [ModeDroid]) -> some View {
        let waiting = droids.filter { $0.status == .waiting }.count
        let board = droids.filter { CardHandLayout.zone($0.status) == .board }.count
        let hand = droids.filter { CardHandLayout.zone($0.status) == .hand }.count
        return HStack(spacing: DS.space(2)) {
            if isStrip, let d = droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(pal.mono(10)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
            } else {
                if narrow || isStrip {
                    Text("\(droids.count)").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
                } else {
                    Text("\(board) board").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
                    Text("\(hand) hand").dsLabel(pal.text2, size: 9, in: pal).monospacedDigit()
                }
                if waiting > 0 {
                    Text(narrow ? "\(waiting) play" : "\(waiting) playable").dsLabel(pal.accent, size: 9, in: pal).monospacedDigit()
                }
            }
        }
        .lineLimit(1)
    }

    private var legend: some View {
        HStack(spacing: DS.space(3)) {
            ForEach([ModeStatus.working, .waiting, .idle, .error], id: \.self) { s in
                HStack(spacing: DS.space(1)) {
                    Canvas { g, size in
                        Self.glyph(s, in: &g, at: CGPoint(x: size.width / 2, y: size.height / 2), radius: 2.5, time: 0, pal: pal)
                    }
                    .frame(width: 10, height: 10)
                    Text(s.label).dsLabel(pal.text2, size: 9, in: pal).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if ctx.sizeClass == .large {
                Text("○ cost = tokens · □ attack = progress or age · ◇ health = freshness").dsLabel(pal.faint, size: 9, in: pal).lineLimit(1)
            }
        }
    }

    // MARK: Field

    private func field(_ droids: [ModeDroid]) -> some View {
        GeometryReader { geo in
            let layout = CardHandLayout.layout(statuses: droids.map(\.status), in: geo.size, strip: isStrip,
                                               handShare: handShare, maxCard: maxCard)
            let cards = layout.board + layout.hand
            let animate = !ctx.reduceMotion && droids.contains { $0.status == .working }
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animate)) { tl in
                    Canvas { g, size in
                        draw(in: &g, size: size, layout: layout, droids: droids,
                             time: animate ? tl.date.timeIntervalSinceReferenceDate : 0)
                    }
                }
                // Later cards sit on top, matching the drawing order, so overlapped hand cards hover correctly.
                ForEach(cards, id: \.index) { c in
                    let d = droids[c.index]
                    Color.clear
                        .frame(width: c.rect.width, height: c.rect.height)
                        .contentShape(Rectangle())
                        .position(x: c.rect.midX, y: c.rect.midY)
                        .onTapGesture { ctx.open(d.id) }
                        .onHover { inside in
                            if inside { hovered = d.id; ctx.focus(d.id) } else if hovered == d.id { hovered = nil }
                        }
                        .help("\(d.title) · \(d.status.label)")
                }
                if droids.isEmpty {
                    Text("No cards in play").dsLabel(pal.text2, in: pal)
                        .frame(width: isStrip ? max(geo.size.width - layout.grave.width, 0) : geo.size.width,
                               height: isStrip ? geo.size.height : layout.boardArea.height)
                }
            }
        }
    }

    private func draw(in g: inout GraphicsContext, size: CGSize, layout: CardHandLayout.Layout,
                      droids: [ModeDroid], time: Double) {
        // Zone divider with names, between the board and the hand.
        if !isStrip {
            let y = layout.boardArea.maxY + 4
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: size.width, y: y))
            g.stroke(line, with: .color(pal.line), lineWidth: 0.5)
            if layout.board.isEmpty && !droids.isEmpty && layout.boardArea.height > 20 {
                g.draw(Text("BOARD EMPTY").font(pal.mono(9)).foregroundColor(pal.faint),
                       at: CGPoint(x: layout.boardArea.midX, y: layout.boardArea.midY))
            }
        } else if !layout.hand.isEmpty && !layout.board.isEmpty {
            let x = (layout.handArea.maxX + layout.boardArea.minX) / 2
            var line = Path()
            line.move(to: CGPoint(x: x, y: 2)); line.addLine(to: CGPoint(x: x, y: size.height - 2))
            g.stroke(line, with: .color(pal.line), lineWidth: 0.5)
        }
        // Graveyard: a face-down pile with the count of finished droids.
        let gr = layout.grave
        if layout.graveCount > 0 {
            for k in (0..<min(layout.graveCount, 3)).reversed() {
                let r = gr.offsetBy(dx: CGFloat(k) * -1.5, dy: CGFloat(k) * -1.5)
                let shape = Path(roundedRect: r, cornerRadius: min(3, r.width / 8))
                g.fill(shape, with: .color(pal.surface))
                g.stroke(shape, with: .color(pal.line), lineWidth: 1)
            }
        } else {
            g.stroke(Path(roundedRect: gr, cornerRadius: min(3, gr.width / 8)), with: .color(pal.line),
                     style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        }
        let count = Text(verbatim: "\(layout.graveCount)").font(pal.mono(gr.width >= 30 ? 12 : 9)).foregroundColor(pal.text2)
        g.draw(count, at: CGPoint(x: gr.midX, y: gr.midY))
        if gr.width >= 40 {
            g.draw(Text("GRAVE").font(pal.mono(8)).foregroundColor(pal.faint), at: CGPoint(x: gr.midX, y: gr.maxY - 7))
        }
        // Cards; the hovered card is drawn again last so its outline is never covered.
        // Overlapping cards (the hand, and the board in a strip) show only the part the next card leaves uncovered.
        for row in [layout.board, layout.hand] {
            for (k, c) in row.enumerated() {
                let next = k + 1 < row.count ? row[k + 1].rect : nil
                let visible = next.map { $0.minY == c.rect.minY || $0.minX > c.rect.minX ? min($0.minX - c.rect.minX, c.rect.width) : c.rect.width } ?? c.rect.width
                card(in: &g, c, droids[c.index], visible: visible > 0 ? visible : c.rect.width, time: time)
            }
        }
        if let c = (layout.board + layout.hand).first(where: { droids[$0.index].id == hovered }) {
            card(in: &g, c, droids[c.index], visible: c.rect.width, time: time)
        }
    }

    private func card(in g: inout GraphicsContext, _ c: CardHandLayout.Card, _ d: ModeDroid, visible: CGFloat, time: Double) {
        let r = c.rect
        let w = r.width
        let shape = Path(roundedRect: r, cornerRadius: min(3, w / 8))
        let isHovered = d.id == hovered
        g.fill(shape, with: .color(d.status == .idle ? pal.sunken : pal.surface))
        let stroke: Color = isHovered ? pal.text : d.status == .waiting ? pal.accent : d.status == .idle ? pal.line : pal.lineStrong
        g.stroke(shape, with: .color(stroke), lineWidth: isHovered ? 1.5 : 1)
        let s = CardHandLayout.stats(status: d.status, progress: d.progress, tokens: d.tokens, startedAt: d.startedAt,
                                     lastActivity: d.lastActivity, now: ctx.now)
        let numberColor = d.status == .idle ? pal.text2 : pal.text
        guard w >= 26 else {
            Self.glyph(d.status, in: &g, at: CGPoint(x: r.midX, y: r.midY), radius: max(min(w * 0.14, 3.5), 1.5), time: time, pal: pal)
            return
        }
        let inset: CGFloat = w >= 56 ? 5 : 3
        let font = pal.mono(w >= 56 ? 9 : 8)
        let badge: CGFloat = w >= 56 ? 13 : 10
        // Cost: a circle at the top left.
        let cost = CGRect(x: r.minX + inset, y: r.minY + inset, width: badge, height: badge)
        let showsCost = visible >= badge + inset
        if showsCost {
            g.stroke(Path(ellipseIn: cost), with: .color(pal.lineStrong), lineWidth: 1)
            g.draw(Text(verbatim: s.cost.map(String.init) ?? "–").font(font).foregroundColor(numberColor), at: CGPoint(x: cost.midX, y: cost.midY))
        }
        // A mostly covered card shows a spine: cost on top if it fits, status glyph under it,
        // so a crowded fan still reads card by card.
        if visible < w * 0.6 {
            if visible >= 6 {
                let r0 = min(visible * 0.22, 3)
                let x = r.minX + min(visible / 2, inset + badge / 2)
                let y = showsCost ? cost.maxY + r0 * 2 + 6 : r.minY + inset + r0 * 2
                Self.glyph(d.status, in: &g, at: CGPoint(x: x, y: y), radius: r0, time: time, pal: pal)
            }
            return
        }
        let titleColor = d.status == .waiting ? pal.accent : pal.text2
        if w >= 56 {
            Self.glyph(d.status, in: &g, at: CGPoint(x: r.midX, y: r.minY + r.height * 0.36), radius: min(w * 0.07, 4), time: time, pal: pal)
            let text = Text(d.title).font(pal.mono(8)).foregroundColor(titleColor)
            g.draw(text, in: CGRect(x: r.minX + inset, y: r.minY + r.height * 0.5, width: w - inset * 2, height: 22))
        } else if w >= 34 {
            // Narrow cards trade the centred art for the title, so a row of cards never reads as identical:
            // the glyph moves to the top right corner, opposite the cost.
            Self.glyph(d.status, in: &g, at: CGPoint(x: r.maxX - inset - 3, y: cost.midY), radius: 2.5, time: time, pal: pal)
            let top = cost.maxY + 3
            let bottom = r.maxY - inset - badge - 2
            if bottom - top >= 8 {
                let lines: CGFloat = bottom - top >= 17 ? 2 : 1
                let text = Text(d.title).font(pal.mono(7)).foregroundColor(titleColor)
                g.draw(text, in: CGRect(x: r.minX + inset, y: top, width: w - inset * 2, height: min(bottom - top, lines * 9)))
            }
        } else {
            Self.glyph(d.status, in: &g, at: CGPoint(x: r.midX, y: r.midY), radius: min(w * 0.07, 4), time: time, pal: pal)
        }
        // Attack in a square at the bottom left, health in a diamond at the bottom right.
        let atk = CGRect(x: r.minX + inset, y: r.maxY - inset - badge, width: badge, height: badge)
        g.stroke(Path(atk), with: .color(pal.lineStrong), lineWidth: 1)
        g.draw(Text(verbatim: "\(s.attack)").font(font).foregroundColor(numberColor), at: CGPoint(x: atk.midX, y: atk.midY))
        let hc = CGPoint(x: r.maxX - inset - badge / 2, y: r.maxY - inset - badge / 2)
        let half = badge / 2 + 1
        var diamond = Path()
        diamond.move(to: CGPoint(x: hc.x, y: hc.y - half)); diamond.addLine(to: CGPoint(x: hc.x + half, y: hc.y))
        diamond.addLine(to: CGPoint(x: hc.x, y: hc.y + half)); diamond.addLine(to: CGPoint(x: hc.x - half, y: hc.y))
        diamond.closeSubpath()
        g.stroke(diamond, with: .color(d.status == .error ? pal.status(.error) : pal.lineStrong), lineWidth: 1)
        g.draw(Text(verbatim: "\(s.health)").font(font).foregroundColor(d.status == .error ? pal.status(.error) : numberColor),
               at: hc)
    }

    /// Status glyphs from the design language; they read without colour.
    static func glyph(_ s: ModeStatus, in g: inout GraphicsContext, at c: CGPoint, radius r: CGFloat, time: Double, pal: DS.Palette) {
        let dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        let color = pal.status(s)
        switch s {
        case .working:
            g.fill(dot, with: .color(color))
            let start = Angle.degrees(time / DS.Motion.workingArcPeriod * 360)
            var arc = Path()
            arc.addArc(center: c, radius: r * 1.9, startAngle: start, endAngle: start + .degrees(110), clockwise: false)
            g.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: 1, lineCap: .butt))
        case .waiting:
            g.fill(dot, with: .color(color))
            let ring = r * 1.7
            g.stroke(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: 2 * ring, height: 2 * ring)),
                     with: .color(color), lineWidth: 1)
        case .idle:
            g.stroke(dot, with: .color(color), lineWidth: 1)
        case .error:
            g.fill(Path(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: c.x - r * 1.1, y: c.y))
            check.addLine(to: CGPoint(x: c.x - r * 0.3, y: c.y + r * 0.8))
            check.addLine(to: CGPoint(x: c.x + r * 1.2, y: c.y - r * 0.9))
            g.stroke(check, with: .color(color), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
        }
    }
}

#Preview("Card Hand · strip") { CardHandView(ctx: .demo(.strip)) }
#Preview("Card Hand · column") { CardHandView(ctx: .demo(.column)) }
#Preview("Card Hand · compact") { CardHandView(ctx: .demo(.compact)) }
#Preview("Card Hand · regular") { CardHandView(ctx: .demo(.regular)) }
#Preview("Card Hand · large") { CardHandView(ctx: .demo(.large)) }
#Preview("Card Hand · 60") { CardHandView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))) }
#Preview("Card Hand · empty") { CardHandView(ctx: .demo(.regular, droids: [])) }
