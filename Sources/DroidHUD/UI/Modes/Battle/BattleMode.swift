import DroidHUDCore
import SwiftUI

enum BattleMode {
    static let descriptor = ModeDescriptor(
        id: "battle", name: "Battle", blurb: "A turn-based battle: the party is your droids, the foes are tasks, waiting droids need a command.",
        symbol: "shield.lefthalf.filled", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(BattleView(ctx: $0)) })
}

struct BattleView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var p: DS.Palette { .dark }
    private var sc: HUDSizeClass { ctx.sizeClass }
    private var W: CGFloat { ctx.size.width }
    private var H: CGFloat { ctx.size.height }
    private var small: Bool { sc == .compact || sc == .column }
    private var headerH: CGFloat { small ? 26 : 36 }
    private var logH: CGFloat {
        switch sc {
        case .large: return 104
        case .regular: return 92
        case .column: return 86
        default: return 0
        }
    }
    private var cmdW: CGFloat { sc == .large ? 190 : 150 }
    private var rowH: CGFloat { sc == .large ? 34 : (sc == .compact ? 22 : (small ? 26 : 30)) }

    /// Where the foes stand (left), where the party stands (right or below).
    private var foeBox: CGRect {
        let top = headerH + 4
        let bottom = H - logH - (logH > 0 ? 14 : 6)
        switch sc {
        case .large: return CGRect(x: 12, y: top, width: W * 0.42, height: bottom - top)
        case .regular: return CGRect(x: 12, y: top, width: W * 0.4, height: bottom - top)
        case .column: return CGRect(x: 8, y: top, width: W - 16, height: 150)
        case .compact: return CGRect(x: 8, y: top, width: W - 16, height: 50)
        case .strip: return .zero
        }
    }

    private var partyBox: CGRect {
        let f = foeBox
        let bottom = H - logH - (logH > 0 ? 14 : 6)
        switch sc {
        case .large, .regular: return CGRect(x: f.maxX + 14, y: f.minY, width: W - f.maxX - 26, height: f.height)
        case .column, .compact: return CGRect(x: 8, y: f.maxY + 6, width: W - 16, height: bottom - f.maxY - 6)
        case .strip: return .zero
        }
    }

    private var foeGrid: (cols: Int, rows: Int) {
        switch sc {
        case .large: return (2, 3)
        case .regular: return (1, 4)
        case .column: return (2, 2)
        case .compact: return (3, 1)  // overflow is in the header's FOES count
        case .strip: return (0, 0)
        }
    }

    var body: some View {
        let party = BattleLayout.party(ctx.droids, now: ctx.now)
        let foes = BattleLayout.enemies(ctx.droids, now: ctx.now)
        let waiting = party.filter { $0.status == .waiting }

        ZStack(alignment: .topLeading) {
            if sc == .strip {
                strip(party, foes: foes, waiting: waiting)
            } else {
                header(party, foes: foes, waiting: waiting.count)
                foeField(foes).offset(x: foeBox.minX, y: foeBox.minY)
                partyList(party).frame(width: partyBox.width, height: partyBox.height, alignment: .topLeading)
                    .offset(x: partyBox.minX, y: partyBox.minY)
                if logH > 0 { bottomBoxes(waiting: waiting) }
                if ctx.droids.isEmpty {
                    emptyLabel("NO BATTLE · ALL QUIET", at: CGPoint(x: W / 2, y: foeBox.midY))
                }
            }
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
    }

    // MARK: Header

    private func header(_ party: [BattleLayout.Member], foes: [BattleLayout.Enemy], waiting: Int) -> some View {
        let alive = foes.filter { !$0.defeated }.count
        return HStack(spacing: 10) {
            Text("Battle").dsLabel(p.text2).lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            if waiting > 0 {
                Text("CMD \(waiting)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.accent).lineLimit(1).fixedSize()
            }
            if !small {
                Text("PARTY \(party.count)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).lineLimit(1).fixedSize()
            }
            Text("FOES \(alive)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.top, small ? 6 : 10)
        .frame(width: W, alignment: .leading)
    }

    // MARK: Foes

    private func foeField(_ foes: [BattleLayout.Enemy]) -> some View {
        let box = CGRect(origin: .zero, size: foeBox.size)
        let g = foeGrid
        let grid = BattleLayout.grid(count: foes.count, cols: g.cols, rows: g.rows, in: box)
        let cellW = box.width / CGFloat(max(g.cols, 1))
        let cellH = box.height / CGFloat(max(g.rows, 1))
        let maxRemaining = max(foes.map(\.remaining).max() ?? 1, 1)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(foes.indices, grid.centers)), id: \.0) { i, c in
                foe(foes[i], maxRemaining: maxRemaining, size: CGSize(width: cellW - 8, height: cellH - 6))
                    .position(c)
            }
            if grid.hidden > 0 && sc != .compact {
                Text("+\(grid.hidden) FOES").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3)
                    .position(x: box.maxX - 30, y: box.maxY - 4)
            }
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
    }

    private func foe(_ e: BattleLayout.Enemy, maxRemaining: Int, size: CGSize) -> some View {
        let labelH: CGFloat = small ? 18 : 26
        let spriteSide: CGFloat = max(min(size.width * 0.7, size.height - labelH - 4), 10)
        let scale: CGFloat = e.defeated ? 0.6 : 0.6 + 0.4 * CGFloat(e.remaining) / CGFloat(maxRemaining)
        let key = "foe:" + e.name
        let urgent = e.droidIDs.first.flatMap { id in ctx.droids.first { $0.id == id } }?.status == .waiting
        return VStack(spacing: 3) {
            Canvas { g, s in drawFoe(g, in: s, scale: scale, defeated: e.defeated, hovered: hovered == key) }
                .frame(width: spriteSide, height: spriteSide)
            Text(e.name.uppercased()).font(DS.Typeface.micro).tracking(0.6)
                .foregroundStyle(e.defeated ? p.text3 : p.text2).lineLimit(1).truncationMode(.tail)
            if !small || sc == .column {
                HStack(spacing: 4) {
                    bar(e.hp, color: e.defeated ? p.line : p.text2, width: min(size.width * 0.6, 90))
                    Text(e.defeated ? "DOWN" : "×\(e.remaining)").font(DS.Typeface.micro)
                        .foregroundStyle(urgent ? p.accent : p.text3).monospacedDigit().fixedSize()
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .help("\(e.name) · \(e.remaining) of \(e.total) left")
        .onHover { inside in if inside { hovered = key } else if hovered == key { hovered = nil } }
        .onTapGesture { if let id = e.droidIDs.first { ctx.open(id) } }
    }

    /// A flat hexagonal foe with two square eyes; defeated foes are a dashed outline.
    private func drawFoe(_ g: GraphicsContext, in s: CGSize, scale: CGFloat, defeated: Bool, hovered: Bool) {
        let r = min(s.width, s.height) / 2 * scale - 1
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        var hex = Path()
        for k in 0..<6 {
            let a = Double(k) * .pi / 3 + .pi / 6
            let pt = CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
            if k == 0 { hex.move(to: pt) } else { hex.addLine(to: pt) }
        }
        hex.closeSubpath()
        let style = StrokeStyle(lineWidth: hovered ? DS.Stroke.emphasis : DS.Stroke.line, dash: defeated ? [3, 3] : [])
        g.stroke(hex, with: .color(defeated ? p.line : (hovered ? p.text : p.lineStrong)), style: style)
        guard !defeated else { return }
        let e = max(r * 0.16, 1.5)
        for dx in [-r * 0.32, r * 0.32] {
            g.fill(Path(CGRect(x: c.x + dx - e / 2, y: c.y - r * 0.18 - e / 2, width: e, height: e)), with: .color(p.text2))
        }
        var mouth = Path()
        mouth.move(to: CGPoint(x: c.x - r * 0.3, y: c.y + r * 0.3))
        mouth.addLine(to: CGPoint(x: c.x + r * 0.3, y: c.y + r * 0.3))
        g.stroke(mouth, with: .color(p.text3), lineWidth: DS.Stroke.line)
    }

    // MARK: Party

    private func bar(_ v: Double?, color: Color, width: CGFloat, height: CGFloat = 3) -> some View {
        let frac: CGFloat = CGFloat(min(max(v ?? 0, 0), 1))
        return ZStack(alignment: .leading) {
            Rectangle().strokeBorder(p.line, style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: v == nil ? [2, 2] : []))
            Rectangle().fill(color).frame(width: width * frac)
        }
        .frame(width: width, height: height)
    }

    private func partyList(_ party: [BattleLayout.Member]) -> some View {
        let maxRows = max(1, Int((partyBox.height - 22) / rowH))
        let shown = Array(party.prefix(party.count > maxRows ? maxRows - 1 : maxRows))
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("PARTY").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3)
                Spacer()
                if sc != .compact { Text("HP · MP").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3) }
            }
            .frame(height: 16)
            Rectangle().fill(p.line).frame(height: DS.Stroke.line)
            ForEach(shown) { m in
                member(m).frame(height: rowH)
                    .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: DS.Stroke.hairline) }
            }
            if party.count > shown.count {
                Text("+\(party.count - shown.count) IN RESERVE").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3)
                    .frame(height: rowH, alignment: .leading)
            }
        }
    }

    private func member(_ m: BattleLayout.Member) -> some View {
        let barW: CGFloat = sc == .large ? 90 : (sc == .compact ? 54 : 64)
        let hpColor: Color = m.status == .error ? DS.status(.error) : (m.status == .waiting ? p.accent : p.text2)
        return HStack(spacing: 7) {
            glyph(m.status).frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 3) {
                Text(m.title).font(DS.Typeface.micro).foregroundStyle(hovered == m.id ? p.text : p.text2)
                    .lineLimit(1).truncationMode(.tail)
                if sc != .compact {
                    HStack(spacing: 4) {
                        bar(m.hp, color: hpColor, width: barW)
                        bar(m.mp, color: p.text3, width: barW * 0.6)
                        Text(BattleLayout.mpText(m.tokens)).font(DS.Typeface.micro).foregroundStyle(p.text3).monospacedDigit()
                            .lineLimit(1).fixedSize()
                    }
                }
            }
            Spacer(minLength: 2)
            if sc == .compact { bar(m.hp, color: hpColor, width: barW) }
            Text(BattleLayout.stateWord(m.status)).font(DS.Typeface.micro).tracking(0.5)
                .foregroundStyle(m.status == .waiting ? p.accent : p.text3)
                .frame(width: 34, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .help("\(m.title) · \(m.status.label)")
        .onHover { inside in if inside { hovered = m.id; ctx.focus(m.id) } else if hovered == m.id { hovered = nil } }
        .onTapGesture { ctx.open(m.id) }
    }

    @ViewBuilder
    private func glyph(_ s: ModeStatus) -> some View {
        if s == .working {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                Canvas { g, size in
                    let phase = ctx.reduceMotion ? 0.125
                        : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: DS.Motion.workingArcPeriod)
                            / DS.Motion.workingArcPeriod
                    drawGlyph(g, s, in: size, phase: phase)
                }
            }
        } else {
            Canvas { g, size in drawGlyph(g, s, in: size, phase: nil) }
        }
    }

    private func drawGlyph(_ g: GraphicsContext, _ s: ModeStatus, in size: CGSize, phase: Double?) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let r: CGFloat = 2.6
        let col = DS.status(s)
        let dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        switch s {
        case .working:
            g.fill(dot, with: .color(col))
            if let phase {
                var arc = Path()
                let a = Angle.radians(phase * 2 * .pi)
                arc.addArc(center: c, radius: r + 2.5, startAngle: a, endAngle: a + .degrees(100), clockwise: false)
                g.stroke(arc, with: .color(col), lineWidth: DS.Stroke.line)
            }
        case .waiting:
            g.fill(dot, with: .color(col))
            let rr = r * 1.7 + 1
            g.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)), with: .color(col), lineWidth: DS.Stroke.line)
        case .idle:
            g.stroke(Path(ellipseIn: CGRect(x: c.x - r + 0.5, y: c.y - r + 0.5, width: 2 * r - 1, height: 2 * r - 1)),
                     with: .color(p.text3), lineWidth: DS.Stroke.line)
        case .error:
            g.stroke(Path(CGRect(x: c.x - r + 0.5, y: c.y - r + 0.5, width: 2 * r - 1, height: 2 * r - 1)), with: .color(col), lineWidth: DS.Stroke.line)
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: c.x - r, y: c.y))
            check.addLine(to: CGPoint(x: c.x - r * 0.25, y: c.y + r * 0.75))
            check.addLine(to: CGPoint(x: c.x + r, y: c.y - r * 0.8))
            g.stroke(check, with: .color(col), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round))
        }
    }

    // MARK: Log and command window

    private func bottomBoxes(waiting: [BattleLayout.Member]) -> some View {
        let showCmd = !waiting.isEmpty && (sc == .large || sc == .regular)
        let logW = W - 24 - (showCmd ? cmdW + 8 : 0)
        let lines = max(1, Int((logH - 16) / 17))
        return HStack(alignment: .top, spacing: 8) {
            logBox(BattleLayout.log(ctx.droids, limit: lines)).frame(width: logW, height: logH)
            if showCmd, let first = waiting.first {
                commandBox(first, more: waiting.count - 1).frame(width: cmdW, height: logH)
            }
        }
        .padding(.horizontal, small ? 8 : 12)
        .offset(y: H - logH - 8)
    }

    private func logBox(_ lines: [BattleLayout.LogLine]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if lines.isEmpty {
                Text("Nothing happened.").font(DS.Typeface.micro).foregroundStyle(p.text3)
            }
            ForEach(lines, id: \.droidID) { l in
                Text(l.text).font(DS.Typeface.micro).foregroundStyle(l.urgent ? p.accent : p.text2)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { ctx.open(l.droidID) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.lineStrong, lineWidth: DS.Stroke.line))
    }

    private func commandBox(_ m: BattleLayout.Member, more: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(m.title).font(DS.Typeface.micro).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
                if more > 0 { Text("+\(more)").font(DS.Typeface.micro).foregroundStyle(p.accent).fixedSize() }
            }
            ForEach(Array(BattleLayout.commands.enumerated()), id: \.offset) { i, c in
                HStack(spacing: 4) {
                    Text(i == 0 ? "▶" : " ").font(DS.Typeface.micro).foregroundStyle(p.accent)
                    Text(c).font(DS.Typeface.micro).tracking(0.8).foregroundStyle(i == 0 ? p.accent : p.text2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.accent, lineWidth: DS.Stroke.line))
        .contentShape(Rectangle())
        .help("\(m.title) · \(m.status.label)")
        .onTapGesture { ctx.open(m.id) }
    }

    private func emptyLabel(_ s: String, at pt: CGPoint) -> some View {
        Text(s).dsLabel(p.text3)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(p.bg, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.line, lineWidth: DS.Stroke.line))
            .position(pt)
    }

    // MARK: Strip

    private func strip(_ party: [BattleLayout.Member], foes: [BattleLayout.Enemy], waiting: [BattleLayout.Member]) -> some View {
        let live = foes.filter { !$0.defeated }
        let fighters = party.filter { $0.status != .waiting }.prefix(4)
        return HStack(spacing: 12) {
            Text("Battle").dsLabel(p.text2).lineLimit(1).fixedSize()
            Text("FOES \(live.count)").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).fixedSize()
            ForEach(live.prefix(W >= 1100 ? 3 : 2)) { e in
                HStack(spacing: 4) {
                    Text(e.name.count > 12 ? String(e.name.prefix(11)).uppercased() + "…" : e.name.uppercased())
                        .font(DS.Typeface.micro).tracking(0.6).foregroundStyle(p.text2).lineLimit(1)
                    bar(e.hp, color: p.text2, width: 36)
                }
                .fixedSize()
                .onTapGesture { if let id = e.droidIDs.first { ctx.open(id) } }
            }
            Rectangle().fill(p.line).frame(width: DS.Stroke.line, height: 24)
            HStack(spacing: 8) {
                ForEach(Array(fighters)) { m in
                    HStack(spacing: 3) {
                        glyph(m.status).frame(width: 12, height: 12)
                        bar(m.hp, color: m.status == .error ? DS.status(.error) : p.text2, width: 26)
                    }
                    .contentShape(Rectangle())
                    .help("\(m.title) · \(m.status.label)")
                    .onTapGesture { ctx.open(m.id) }
                }
            }
            .fixedSize()
            Spacer(minLength: 6)
            if let first = waiting.first {
                HStack(spacing: 6) {
                    Text(first.title.count > 12 ? String(first.title.prefix(11)) + "…" : first.title)
                        .font(DS.Typeface.micro).foregroundStyle(p.text).lineLimit(1)
                    Text("▶FIGHT  ITEM  RUN").font(DS.Typeface.micro).tracking(0.6).foregroundStyle(p.accent)
                    if waiting.count > 1 { Text("+\(waiting.count - 1)").font(DS.Typeface.micro).foregroundStyle(p.accent) }
                }
                .padding(.horizontal, 6).padding(.vertical, 3)
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(p.accent, lineWidth: DS.Stroke.line))
                .fixedSize()
                .contentShape(Rectangle())
                .help("\(first.title) · \(first.status.label)")
                .onTapGesture { ctx.open(first.id) }
            } else if party.isEmpty {
                Text("ALL QUIET").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).fixedSize()
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 70)
        .frame(width: W, height: H, alignment: .leading)
        .clipped()
    }
}

#Preview("Battle · strip") { BattleView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Battle · column") { BattleView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Battle · compact") { BattleView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Battle · regular") { BattleView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Battle · large") { BattleView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Battle · 60") { BattleView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Battle · empty") { BattleView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
