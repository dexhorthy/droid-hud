import DroidHUDCore
import SwiftUI

enum VersusMode {
    static let descriptor = ModeDescriptor(
        id: "versus", name: "Versus",
        blurb: "Fighting-game top bar: the two most urgent droids face off over a character-select roster.",
        symbol: "figure.fencing", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(VersusView(ctx: $0)) })
}

private typealias VS = VersusLayout

struct VersusView: View {

    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    var body: some View {
        let f = VS.fighters(ctx.droids)
        let p1 = f.p1.map { ctx.droids[$0] }, p2 = f.p2.map { ctx.droids[$0] }
        let fighterIds = Set([p1?.id, p2?.id].compactMap { $0 })
        ZStack(alignment: .topLeading) {
            palette.bg
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    VersusTopBar(p1: p1, p2: p2, ctx: ctx, dense: true)
                        .frame(width: min(ctx.size.width * 0.62, 760))
                    Rectangle().fill(palette.line).frame(width: DS.hairline)
                    VersusRoster(ctx: ctx, fighters: fighterIds, minTile: 18, maxTile: 36, showMonogram: true)
                }
                .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
            case .column:
                VStack(alignment: .leading, spacing: DS.space(3)) {
                    VersusFighterBlock(droid: p1, slot: "1P", ctx: ctx)
                    versusRule(VS.timer(p1, now: ctx.now))
                    VersusFighterBlock(droid: p2, slot: "2P", ctx: ctx)
                    rosterHeader
                    VersusRoster(ctx: ctx, fighters: fighterIds, minTile: 28, maxTile: 64, showMonogram: true)
                }
                .padding(DS.space(3))
            case .compact:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    VersusTopBar(p1: p1, p2: p2, ctx: ctx, dense: true).frame(height: 40)
                    VersusRoster(ctx: ctx, fighters: fighterIds, minTile: 22, maxTile: 48, showMonogram: true)
                }
                .padding(DS.space(2))
            case .regular, .large:
                VStack(alignment: .leading, spacing: DS.space(3)) {
                    VersusTopBar(p1: p1, p2: p2, ctx: ctx, dense: false).frame(height: 56)
                    VersusStage(p1: p1, p2: p2, ctx: ctx)
                        .frame(height: ctx.sizeClass == .large ? 200 : 150)
                    rosterHeader
                    VersusRoster(ctx: ctx, fighters: fighterIds, minTile: 26,
                                 maxTile: ctx.sizeClass == .large ? 64 : 52, showMonogram: true)
                }
                .padding(DS.space(4))
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    private var rosterHeader: some View {
        HStack {
            Text("Select droid").dsLabel(palette.text2, size: 9, in: palette)
            Spacer(minLength: 0)
            Text("\(ctx.droids.count)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
        }
        .padding(.bottom, 4)
        .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: DS.Stroke.hairline) }
    }

    private func versusRule(_ timer: String) -> some View {
        HStack(spacing: DS.space(2)) {
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            Text("VS").dsLabel(palette.text, size: 10, in: palette)
            Text("\(timer) min").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.text2)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
        }
    }
}

/// 1P bar · round timer · 2P bar, mirrored like a fighting game's HUD.
struct VersusTopBar: View {
    @Environment(\.modePalette) private var palette
    let p1: ModeDroid?
    let p2: ModeDroid?
    let ctx: ModeContext
    let dense: Bool

    var body: some View {
        HStack(spacing: dense ? DS.space(2) : DS.space(3)) {
            VersusHealthSide(droid: p1, slot: "1P", mirrored: false, ctx: ctx, dense: dense)
            VStack(spacing: 0) {
                Text(VS.timer(p1, now: ctx.now))
                    .font(palette.mono(dense ? 16 : 22)).monospacedDigit().foregroundStyle(palette.text)
                if !dense || ctx.sizeClass == .strip {
                    Text("min").dsLabel(palette.faint, size: 8, in: palette)
                }
            }
            .frame(width: dense ? 32 : 44)
            VersusHealthSide(droid: p2, slot: "2P", mirrored: true, ctx: ctx, dense: dense)
        }
    }
}

/// One side of the top bar: slot tag and name over a health bar that drains toward the centre.
struct VersusHealthSide: View {
    @Environment(\.modePalette) private var palette
    let droid: ModeDroid?
    let slot: String
    let mirrored: Bool
    let ctx: ModeContext
    let dense: Bool

    var body: some View {
        let waiting = droid?.status == .waiting
        VStack(alignment: mirrored ? .trailing : .leading, spacing: dense ? 3 : 5) {
            HStack(spacing: DS.space(1)) {
                if mirrored { Spacer(minLength: 0) }
                if !mirrored { tag(waiting) }
                Text(droid?.title ?? (slot == "1P" ? "Insert droid" : "Awaiting challenger"))
                    .font(dense ? palette.mono(10) : palette.sans(13, weight: .medium))
                    .foregroundStyle(droid == nil ? palette.faint : palette.text)
                    .lineLimit(1).truncationMode(.tail)
                if mirrored { tag(waiting) }
                if !mirrored { Spacer(minLength: 0) }
            }
            VersusHealthBar(value: droid.map(VS.health) ?? 0, status: droid?.status, mirrored: mirrored)
                .frame(height: dense ? 8 : 12)
            if !dense, let d = droid {
                HStack(spacing: DS.space(2)) {
                    if mirrored { Spacer(minLength: 0) }
                    Text(d.status.label).dsLabel(waiting ? palette.accent : palette.text2, size: 9, in: palette)
                    Text(VS.tokenLabel(d.tokens)).font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                    if !mirrored { Spacer(minLength: 0) }
                }
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if let d = droid { ctx.open(d.id) } }
        .help(droid.map { "\($0.title) · \($0.status.label)" } ?? "Empty slot")
    }

    private func tag(_ waiting: Bool) -> some View {
        Text(slot).font(palette.mono(9)).foregroundStyle(waiting ? palette.onAccent : palette.text2)
            .padding(.horizontal, 3).padding(.vertical, 1)
            .background(waiting ? palette.accent : Color.clear, in: RoundedRectangle(cornerRadius: DS.Radius.xs))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(waiting ? Color.clear : palette.line, lineWidth: DS.hairline))
            .fixedSize()
    }
}

/// Neutral fill for health, a 2pt status line underneath, gaps every 10%.
struct VersusHealthBar: View {
    @Environment(\.modePalette) private var palette
    let value: Double
    let status: ModeStatus?
    let mirrored: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let fill = w * value
            ZStack(alignment: mirrored ? .trailing : .leading) {
                Rectangle().fill(palette.sunken)
                Rectangle().fill(palette.text2.opacity(0.55)).frame(width: fill)
                if let status {
                    Rectangle().fill(palette.status(status)).frame(width: fill, height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                Path { p in
                    for i in 1..<10 {
                        let x = (w * CGFloat(i) / 10).rounded()
                        p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h))
                    }
                }
                .stroke(palette.bg, lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xs))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(palette.line, lineWidth: DS.hairline))
            .animation(DS.Motion.base, value: value)
        }
    }
}

/// Column layout: a fighter stacked as a block.
struct VersusFighterBlock: View {
    @Environment(\.modePalette) private var palette
    let droid: ModeDroid?
    let slot: String
    let ctx: ModeContext

    var body: some View {
        HStack(spacing: DS.space(2)) {
            VersusPortrait(droid: droid, size: 40, selected: true)
            VersusHealthSide(droid: droid, slot: slot, mirrored: false, ctx: ctx, dense: false)
        }
    }
}

/// The stage: the two fighters' portraits facing off.
struct VersusStage: View {
    @Environment(\.modePalette) private var palette
    let p1: ModeDroid?
    let p2: ModeDroid?
    let ctx: ModeContext

    var body: some View {
        GeometryReader { geo in
            let side = max(24, min(geo.size.height - 32, geo.size.width * 0.28))
            HStack(alignment: .center, spacing: 0) {
                fighter(p1, side: side, leading: true)
                Spacer(minLength: DS.space(2))
                VStack(spacing: DS.space(1)) {
                    Text("VS").font(palette.mono(side * 0.22)).foregroundStyle(palette.text)
                    Text("Round \(min(9, ctx.droids.filter { $0.status == .done }.count + 1))")
                        .dsLabel(palette.faint, size: 9, in: palette)
                }
                Spacer(minLength: DS.space(2))
                fighter(p2, side: side, leading: false)
            }
            .padding(.horizontal, DS.space(4))
            .frame(width: geo.size.width, height: geo.size.height)
            .background(DSDotGrid(color: palette.faint))
            .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: DS.hairline) }
        }
    }

    private func fighter(_ d: ModeDroid?, side: CGFloat, leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .trailing, spacing: DS.space(1)) {
            VersusPortrait(droid: d, size: side, selected: true)
                .onTapGesture { if let d { ctx.open(d.id) } }
            Text(d?.machine ?? d?.workstream ?? "—").font(palette.mono(9)).foregroundStyle(palette.faint)
                .lineLimit(1).frame(width: side, alignment: leading ? .leading : .trailing)
        }
    }
}

/// A character-select portrait: monogram in a square, status mark in the corner.
struct VersusPortrait: View {
    @Environment(\.modePalette) private var palette
    let droid: ModeDroid?
    let size: CGFloat
    var selected = false
    var showMonogram = true
    var hover = false

    var body: some View {
        let status = droid?.status
        let waiting = status == .waiting
        let radius = size > 40 ? DS.Radius.lg : DS.Radius.sm
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: radius).fill(hover ? palette.hover : palette.surface)
            if showMonogram {
                Text(droid.map { VS.monogram($0.title) } ?? "?")
                    .font(palette.mono(max(8, size * 0.34)))
                    .foregroundStyle(droid == nil || status == .done || status == .idle ? palette.faint : palette.text)
                    .frame(width: size, height: size)
            }
            if let status {
                if size >= 30 {
                    VersusStatusMark(status: status).frame(width: size * 0.14, height: size * 0.14)
                        .padding(size * 0.08)
                } else {
                    // Too small for a corner glyph next to the monogram: a 2pt status bar along the bottom instead.
                    Rectangle().fill(status == .waiting ? palette.accent : palette.status(status))
                        .frame(width: size - 6, height: 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 3)
                }
            }
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: radius)
            .strokeBorder(waiting ? palette.accent : (selected || hover ? palette.lineStrong : palette.line),
                          lineWidth: waiting || selected ? DS.Stroke.emphasis : DS.hairline))
    }
}

/// Status glyph that reads without colour: dot, ring, square, check.
struct VersusStatusMark: View {
    @Environment(\.modePalette) private var palette
    let status: ModeStatus
    var body: some View {
        switch status {
        case .working: Circle().fill(palette.status(.working))
        case .waiting: Circle().fill(palette.accent)
        case .idle: Circle().strokeBorder(palette.status(.idle), lineWidth: 1)
        case .error: Rectangle().fill(palette.status(.error))
        case .done: Image(systemName: "checkmark").resizable().scaledToFit().fontWeight(.light).foregroundStyle(palette.status(.done))
        }
    }
}

/// Every droid as a character-select tile, most urgent first, fighters tagged 1P and 2P.
struct VersusRoster: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    let fighters: Set<String>
    let minTile: CGFloat
    let maxTile: CGFloat
    let showMonogram: Bool
    @State private var hovered: String?

    var body: some View {
        GeometryReader { geo in
            let order = VS.ordered(ctx.droids)
            let gap: CGFloat = DS.space(1)
            let g = VS.roster(count: order.count, in: geo.size, gap: gap, minTile: minTile, maxTile: maxTile)
            ZStack(alignment: .topLeading) {
                ForEach(Array(order.prefix(g.visible).enumerated()), id: \.element) { k, i in
                    let d = ctx.droids[i]
                    let p = VS.slot(k, in: g, gap: gap)
                    VersusPortrait(droid: d, size: g.tile, selected: fighters.contains(d.id),
                                   showMonogram: showMonogram && g.tile >= 18, hover: hovered == d.id)
                        .overlay(alignment: .bottomLeading) {
                            if fighters.contains(d.id), g.tile >= 28 {
                                Text(k == 0 ? "1P" : "2P").font(palette.mono(8)).foregroundStyle(palette.text2).padding(3)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { ctx.open(d.id) }
                        .onHover { h in
                            withAnimation(DS.Motion.fast) { hovered = h ? d.id : (hovered == d.id ? nil : hovered) }
                            if h { ctx.focus(d.id) }
                        }
                        .help("\(d.title) · \(d.status.label)")
                        .offset(x: p.x, y: p.y)
                }
                if g.overflow > 0 {
                    let p = VS.slot(g.visible, in: g, gap: gap)
                    Text("+\(g.overflow)").font(palette.mono(max(8, g.tile * 0.28))).monospacedDigit()
                        .foregroundStyle(palette.text2)
                        .frame(width: g.tile, height: g.tile)
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                            .strokeBorder(palette.line, style: StrokeStyle(lineWidth: DS.hairline, dash: [2, 3])))
                        .help("\(g.overflow) more droids")
                        .offset(x: p.x, y: p.y)
                }
                if ctx.droids.isEmpty {
                    Text("No droids · insert coin").dsLabel(palette.faint, size: 9, in: palette)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
    }
}

#Preview("Versus · strip") { VersusView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Versus · column") { VersusView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Versus · compact") { VersusView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Versus · regular") { VersusView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Versus · large") { VersusView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Versus · 1") { VersusView(ctx: .demo(.regular, droids: ModeDroid.demo(count: 1))).frame(width: 420, height: 520) }
