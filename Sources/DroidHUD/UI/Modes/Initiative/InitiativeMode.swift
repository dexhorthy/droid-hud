import DroidHUDCore
import SwiftUI

enum InitiativeMode {
    static let descriptor = ModeDescriptor(
        id: "initiative", name: "Initiative",
        blurb: "Tabletop turn tracker: droids roll initiative by urgency, HP is freshness, conditions show trouble.",
        symbol: "list.number", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(InitiativeView(ctx: $0)) })
}

private typealias IL = InitiativeLayout

struct InitiativeView: View {

    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    private var droidsById: [String: ModeDroid] {
        Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private var encounter: IL.Encounter {
        IL.encounter(ctx.droids.map {
            IL.Entry(id: $0.id, status: IL.Status(rawValue: $0.status.rawValue) ?? .idle,
                     startedAt: $0.startedAt, lastActivity: $0.lastActivity, progress: $0.progress, tokens: $0.tokens)
        }, now: ctx.now)
    }

    var body: some View {
        let enc = encounter
        let byId = droidsById
        ZStack(alignment: .topLeading) {
            palette.bg
            if enc.order.isEmpty {
                VStack(spacing: DS.space(1)) {
                    Text("No encounter").dsLabel(palette.text2, in: palette)
                    Text("Roll for initiative when a droid starts").font(palette.mono(9)).foregroundStyle(palette.faint)
                }
                .frame(width: ctx.size.width, height: ctx.size.height)
            } else {
                switch ctx.sizeClass {
                case .strip: strip(enc, byId)
                case .compact: compact(enc, byId)
                case .large: large(enc, byId)
                default: list(enc, byId, dense: ctx.sizeClass == .column).padding(DS.space(3))
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Layouts

    private func header(_ enc: IL.Encounter, short: Bool = false) -> some View {
        HStack(spacing: DS.space(2)) {
            Text("Initiative").dsLabel(palette.text, in: palette)
            if !short {
                Text("Round \(IL.formatRound(enc.round))").font(palette.mono(9)).monospacedDigit()
                    .foregroundStyle(palette.faint).lineLimit(1)
            }
            Spacer(minLength: 0)
            if enc.readied > 0 {
                Text("\(enc.readied) readied").dsLabel(palette.accent, size: 9, in: palette).lineLimit(1).fixedSize()
            }
        }
    }

    private func list(_ enc: IL.Encounter, _ byId: [String: ModeDroid], dense: Bool) -> some View {
        VStack(alignment: .leading, spacing: DS.space(2)) {
            header(enc, short: dense)
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(enc.order.enumerated()), id: \.element.id) { k, c in
                        if let d = byId[c.id] {
                            InitiativeRow(c: c, droid: d, turn: k == enc.currentTurn,
                                          onDeck: enc.onDeck?.id == c.id, dense: dense, ctx: ctx)
                        }
                    }
                }
            }
        }
    }

    private func large(_ enc: IL.Encounter, _ byId: [String: ModeDroid]) -> some View {
        HStack(alignment: .top, spacing: DS.space(4)) {
            list(enc, byId, dense: false)
            VStack(alignment: .leading, spacing: DS.space(3)) {
                if let c = enc.current, let d = byId[c.id] {
                    InitiativeStatBlock(c: c, droid: d, title: "Current turn", ctx: ctx)
                }
                if let c = enc.onDeck, let d = byId[c.id] {
                    InitiativeStatBlock(c: c, droid: d, title: "On deck", ctx: ctx)
                }
                Spacer(minLength: 0)
                InitiativeLegend()
            }
            .frame(width: 260)
        }
        .padding(DS.space(4))
    }

    private func compact(_ enc: IL.Encounter, _ byId: [String: ModeDroid]) -> some View {
        VStack(alignment: .leading, spacing: DS.space(2)) {
            header(enc, short: true)
            if let c = enc.current, let d = byId[c.id] {
                InitiativeRow(c: c, droid: d, turn: true, onDeck: false, dense: false, ctx: ctx)
            }
            VStack(spacing: 0) {
                ForEach(Array(enc.order.dropFirst().prefix(3)), id: \.id) { c in
                    if let d = byId[c.id] {
                        InitiativeRow(c: c, droid: d, turn: false, onDeck: enc.onDeck?.id == c.id, dense: true, ctx: ctx)
                    }
                }
            }
            Spacer(minLength: 0)
            if enc.order.count > 4 {
                Text("+\(enc.order.count - 4) more in the fight").font(palette.mono(8)).foregroundStyle(palette.faint)
            }
        }
        .padding(DS.space(2))
    }

    private func strip(_ enc: IL.Encounter, _ byId: [String: ModeDroid]) -> some View {
        GeometryReader { geo in
            let labelW: CGFloat = 92
            let fit = IL.stripFit(count: enc.order.count, width: geo.size.width - labelW - DS.space(2),
                                  minChip: 96, maxChip: 180, spacing: DS.space(1), overflowWidth: 40)
            HStack(spacing: DS.space(1)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Initiative").dsLabel(palette.text, size: 9, in: palette)
                    Text("Rd \(IL.formatRound(enc.round))").font(palette.mono(9)).monospacedDigit()
                        .foregroundStyle(palette.faint).lineLimit(1)
                }
                .frame(width: labelW, alignment: .leading)
                .padding(.trailing, DS.space(1))
                ForEach(Array(enc.order.prefix(fit.visible).enumerated()), id: \.element.id) { k, c in
                    if let d = byId[c.id] {
                        InitiativeChip(c: c, droid: d, turn: k == 0, ctx: ctx).frame(width: fit.chipWidth)
                    }
                }
                if fit.overflow > 0 {
                    Text("+\(fit.overflow)").font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.text2)
                        .frame(width: 40).frame(maxHeight: .infinity)
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                            .strokeBorder(palette.line, style: StrokeStyle(lineWidth: DS.hairline, dash: [2, 3])))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
    }
}

// MARK: - Pieces

/// The initiative roll in a small square, like a d20 result on a tracker.
struct InitiativeRoll: View {
    @Environment(\.modePalette) private var palette
    let value: Int
    let status: ModeStatus
    let turn: Bool
    var size: CGFloat = 24

    var body: some View {
        Text("\(value)").font(palette.mono(size * 0.45)).monospacedDigit()
            .foregroundStyle(status == .waiting ? palette.accent : (turn ? palette.text : palette.text2))
            .frame(width: size, height: size)
            .background(palette.sunken, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                .strokeBorder(status == .waiting ? palette.accent : palette.line, lineWidth: DS.hairline))
    }
}

/// HP from freshness: neutral fill, 2pt status line, hairline at half (bloodied).
struct InitiativeHP: View {
    @Environment(\.modePalette) private var palette
    let c: InitiativeLayout.Combatant
    var showNumbers = true

    var body: some View {
        HStack(spacing: DS.space(1)) {
            GeometryReader { geo in
                let w = geo.size.width
                let status = ModeStatus(rawValue: c.status.rawValue) ?? .idle
                ZStack(alignment: .leading) {
                    Rectangle().fill(palette.sunken)
                    Rectangle().fill(palette.text2.opacity(0.45)).frame(width: w * c.hpFraction)
                    Rectangle().fill(palette.status(status)).frame(width: w * c.hpFraction, height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    Rectangle().fill(palette.bg).frame(width: 1).offset(x: (w / 2).rounded())
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xs))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(palette.line, lineWidth: DS.hairline))
                .animation(DS.Motion.base, value: c.hp)
            }
            .frame(height: 6)
            if showNumbers {
                Text("\(c.hp)/\(c.maxHP)").font(palette.mono(9)).monospacedDigit()
                    .foregroundStyle(c.band == .down ? palette.status(.error) : palette.faint)
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }
}

/// Condition chips, quiet except READIED (needs you) and DOWNED (error).
struct InitiativeConditions: View {
    @Environment(\.modePalette) private var palette
    let conditions: [InitiativeLayout.Condition]
    let exhaustion: Int
    var limit = 3

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(conditions.prefix(limit)), id: \.self) { cond in
                let color: Color = cond == .readied ? palette.accent : (cond == .downed ? palette.status(.error) : palette.text2)
                Text(cond == .exhausted ? "EXH \(exhaustion)" : cond.label)
                    .font(palette.mono(7.5)).tracking(0.6).foregroundStyle(color)
                    .padding(.horizontal, 3).padding(.vertical, 1)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs)
                        .strokeBorder(cond == .readied || cond == .downed ? color : palette.line, lineWidth: DS.hairline))
                    .lineLimit(1).fixedSize()
            }
        }
    }
}

struct InitiativeRow: View {

    @Environment(\.modePalette) private var palette
    let c: InitiativeLayout.Combatant
    let droid: ModeDroid
    let turn: Bool
    let onDeck: Bool
    let dense: Bool
    let ctx: ModeContext
    @State private var hover = false

    var body: some View {
        let status = droid.status
        HStack(spacing: DS.space(2)) {
            Image(systemName: "arrowtriangle.right").font(.system(size: 7, weight: .light))
                .foregroundStyle(turn ? palette.text : .clear)
                .frame(width: 8)
            InitiativeRoll(value: c.initiative, status: status, turn: turn, size: dense ? 20 : 24)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: DS.space(1)) {
                    Text(droid.title).font(dense ? palette.mono(10) : palette.sans(12, weight: .medium))
                        .foregroundStyle(status == .done || status == .error ? palette.text2 : palette.text)
                        .strikethrough(status == .error, color: palette.faint)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    if onDeck {
                        Text("On deck").dsLabel(palette.text2, size: 8, in: palette).lineLimit(1).fixedSize()
                    }
                    if !dense {
                        Text("Lv\(c.level)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                    }
                }
                if dense {
                    InitiativeHP(c: c, showNumbers: false)
                } else {
                    HStack(spacing: DS.space(2)) {
                        InitiativeConditions(conditions: c.conditions, exhaustion: c.exhaustion,
                                             limit: ctx.sizeClass == .compact ? 1 : 2)
                        InitiativeHP(c: c)
                    }
                }
            }
        }
        .padding(.horizontal, DS.space(2))
        .padding(.vertical, dense ? 5 : 7)
        .background(turn ? palette.surface : (hover ? palette.hover : .clear), in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md)
            .strokeBorder(turn ? palette.lineStrong : .clear, lineWidth: DS.Stroke.emphasis))
        .overlay(alignment: .bottom) {
            if !turn { Rectangle().fill(palette.line).frame(height: DS.Stroke.hairline).padding(.horizontal, DS.space(2)) }
        }
        .contentShape(Rectangle())
        .onTapGesture { ctx.open(droid.id) }
        .onHover { h in withAnimation(DS.Motion.fast) { hover = h }; if h { ctx.focus(droid.id) } }
        .help("\(droid.title) · \(droid.status.label) · initiative \(c.initiative)")
    }
}

struct InitiativeChip: View {

    @Environment(\.modePalette) private var palette
    let c: InitiativeLayout.Combatant
    let droid: ModeDroid
    let turn: Bool
    let ctx: ModeContext

    var body: some View {
        HStack(spacing: DS.space(1)) {
            InitiativeRoll(value: c.initiative, status: droid.status, turn: turn, size: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(droid.title).font(palette.mono(9)).foregroundStyle(palette.text).lineLimit(1).truncationMode(.tail)
                InitiativeHP(c: c, showNumbers: false)
            }
        }
        .padding(.horizontal, 5)
        .frame(maxHeight: .infinity)
        .background(turn ? palette.surface : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md)
            .strokeBorder(turn ? palette.lineStrong : palette.line, lineWidth: turn ? DS.Stroke.emphasis : DS.hairline))
        .contentShape(Rectangle())
        .onTapGesture { ctx.open(droid.id) }
        .help("\(droid.title) · \(droid.status.label) · initiative \(c.initiative)")
    }
}

/// A tabletop stat block for the large size's side panel.
struct InitiativeStatBlock: View {
    @Environment(\.modePalette) private var palette
    let c: InitiativeLayout.Combatant
    let droid: ModeDroid
    let title: String
    let ctx: ModeContext

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space(2)) {
            Text(title).dsLabel(palette.text2, size: 9, in: palette)
            Text(droid.title).font(palette.sans(14, weight: .medium)).foregroundStyle(palette.text).lineLimit(2)
            Text([droid.workstream, droid.machine].compactMap { $0 }.joined(separator: " · ").ifEmpty("—"))
                .font(palette.mono(9)).foregroundStyle(palette.faint).lineLimit(1)
            Rectangle().fill(palette.line).frame(height: DS.Stroke.hairline)
            HStack(spacing: 0) {
                stat("Init", "\(c.initiative)")
                stat("Lv", "\(c.level)")
                stat("HP", "\(c.hp)/\(c.maxHP)")
                stat("Age", IL.shortAge(droid.startedAt, now: ctx.now))
            }
            InitiativeHP(c: c, showNumbers: false)
            InitiativeConditions(conditions: c.conditions, exhaustion: c.exhaustion, limit: 4)
        }
        .dsCard(palette, radius: DS.Radius.lg, padding: DS.space(3))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg)
            .strokeBorder(droid.status == .waiting ? palette.accent : .clear, lineWidth: DS.Stroke.emphasis))
        .contentShape(Rectangle())
        .onTapGesture { ctx.open(droid.id) }
    }

    private func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).dsLabel(palette.faint, size: 8, in: palette)
            Text(v).font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InitiativeLegend: View {

    @Environment(\.modePalette) private var palette
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Legend").dsLabel(palette.faint, size: 8, in: palette)
            row("Readied", "needs you", palette.accent)
            row("Downed", "error", palette.status(.error))
            row("HP", "freshness of activity", palette.text2)
            row("Init", "urgency + time waiting", palette.text2)
        }
    }

    private func row(_ k: String, _ v: String, _ c: Color) -> some View {
        HStack(spacing: DS.space(2)) {
            Text(k).dsLabel(c, size: 8, in: palette).frame(width: 52, alignment: .leading)
            Text(v).font(palette.mono(9)).foregroundStyle(palette.faint)
        }
    }
}

private extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

#Preview("Initiative · strip") { InitiativeView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Initiative · column") { InitiativeView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Initiative · compact") { InitiativeView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Initiative · regular") { InitiativeView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Initiative · large") { InitiativeView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Initiative · 0") { InitiativeView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
