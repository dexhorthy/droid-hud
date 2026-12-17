import DroidHUDCore
import SwiftUI

enum PartyMode {
    static let descriptor = ModeDescriptor(
        id: "party", name: "Party",
        blurb: "Monster-collector party screen: six droids in your party, level by age, HP by progress, the rest in the box.",
        symbol: "circle.grid.2x1", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(PartyView(ctx: $0)) })
}

private typealias PL = PartyLayout

struct PartyView: View {

    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    private var ordered: [ModeDroid] {
        PL.order(ctx.droids, id: \.id, status: \.status.rawValue, startedAt: \.startedAt)
    }

    var body: some View {
        let all = ordered
        let party = Array(all.prefix(PL.partySize))
        let box = Array(all.dropFirst(PL.partySize))
        ZStack(alignment: .topLeading) {
            palette.bg
            switch ctx.sizeClass {
            case .strip: strip(party, box: box)
            case .compact: compact(party, box: box)
            default: full(party, box: box)
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Layouts

    private func full(_ party: [ModeDroid], box: [ModeDroid]) -> some View {
        let cols = ctx.sizeClass == .large ? 3 : (ctx.sizeClass == .column ? 1 : 2)
        return VStack(alignment: .leading, spacing: DS.space(3)) {
            header(count: party.count)
            if party.isEmpty {
                emptyParty.frame(maxHeight: .infinity)
            } else {
                Grid(horizontalSpacing: DS.space(2), verticalSpacing: DS.space(2)) {
                    ForEach(0..<((PL.partySize + cols - 1) / cols), id: \.self) { row in
                        GridRow {
                            ForEach(0..<cols, id: \.self) { col in
                                let k = row * cols + col
                                if k < party.count {
                                    PartyMemberCard(droid: party[k], lead: k == 0, ctx: ctx)
                                } else if k < PL.partySize {
                                    PartyEmptySlot()
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: ctx.sizeClass == .column ? 420 : .infinity, alignment: .top)
            }
            if ctx.sizeClass != .column || !box.isEmpty {
                PartyBox(droids: box, ctx: ctx, chip: ctx.sizeClass == .large ? 28 : 22)
                    .frame(height: ctx.sizeClass == .large ? 64 : 52)
            }
            PartyMessageBox(text: PL.summary(statuses: ctx.droids.map(\.status.rawValue)),
                            urgent: ctx.droids.contains { $0.status == .waiting })
        }
        .padding(ctx.sizeClass == .column ? DS.space(3) : DS.space(4))
    }

    private func compact(_ party: [ModeDroid], box: [ModeDroid]) -> some View {
        VStack(alignment: .leading, spacing: DS.space(2)) {
            header(count: party.count)
            if party.isEmpty {
                emptyParty.frame(maxHeight: .infinity)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.space(1)), count: 2),
                          spacing: DS.space(1)) {
                    ForEach(Array(party.enumerated()), id: \.element.id) { k, d in
                        PartyMiniCard(droid: d, ctx: ctx)
                    }
                }
            }
            Spacer(minLength: 0)
            if !box.isEmpty {
                Text("Box · \(box.count)").dsLabel(palette.faint, size: 8, in: palette)
            }
        }
        .padding(DS.space(2))
    }

    private func strip(_ party: [ModeDroid], box: [ModeDroid]) -> some View {
        HStack(spacing: DS.space(2)) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Party").dsLabel(palette.text, size: 9, in: palette)
                Text("\(party.count)/\(PL.partySize)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
            }
            .fixedSize()
            if party.isEmpty {
                Text("No droids in your party yet").dsLabel(palette.faint, size: 9, in: palette)
            }
            ForEach(party) { d in
                PartyStripChip(droid: d, ctx: ctx)
            }
            Spacer(minLength: 0)
            if !box.isEmpty {
                Text("Box +\(box.count)").dsLabel(palette.text2, size: 9, in: palette)
                    .padding(.horizontal, DS.space(2)).frame(maxHeight: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                        .strokeBorder(palette.line, style: StrokeStyle(lineWidth: DS.hairline, dash: [2, 3])))
                    .help(box.map(\.title).prefix(12).joined(separator: "\n"))
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
    }

    private func header(count: Int) -> some View {
        HStack(spacing: DS.space(2)) {
            Text("Party").dsLabel(palette.text, in: palette)
            Text("\(count)/\(PL.partySize)").font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.faint)
            Spacer(minLength: 0)
            Text("\(ctx.droids.count) caught").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                .lineLimit(1)
        }
    }

    private var emptyParty: some View {
        VStack(spacing: DS.space(2)) {
            PartySpriteView(seed: "empty", status: .idle).frame(width: 28, height: 28).opacity(0.5)
            Text("No droids in your party yet").dsLabel(palette.faint, size: 9, in: palette)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Pieces

/// The 7x7 creature sprite, drawn as flat squares. Asleep members close their eyes.
struct PartySpriteView: View {
    @Environment(\.modePalette) private var palette
    let seed: String
    let status: ModeStatus

    var body: some View {
        Canvas { gc, size in
            let s = PL.sprite(seed: seed)
            let cell = floor(min(size.width / CGFloat(PL.Sprite.width), size.height / CGFloat(PL.Sprite.height)))
            let ox = (size.width - cell * CGFloat(PL.Sprite.width)) / 2
            let oy = (size.height - cell * CGFloat(PL.Sprite.height)) / 2
            var body = Path()
            for y in 0..<PL.Sprite.height {
                for x in 0..<PL.Sprite.width where s.filled(x, y) {
                    body.addRect(CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell))
                }
            }
            let ink: Color = status == .done || status == .idle ? palette.faint : palette.text2
            gc.fill(body, with: .color(ink))
            if status == .waiting {
                // Closed eyes: fill the eye holes and draw a dark lid line through them.
                for (x, y) in s.eyes {
                    let r = CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell)
                    gc.fill(Path(r), with: .color(ink))
                    gc.fill(Path(CGRect(x: r.minX, y: r.midY - 0.5, width: r.width, height: 1)), with: .color(palette.bg))
                }
            } else if status == .error {
                for (x, y) in s.eyes {
                    let r = CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell)
                    gc.fill(Path(r), with: .color(palette.status(.error)))
                }
            }
        }
    }
}

/// Condition tag: SLP needs you (orange), PSN is an error, the rest are quiet.
struct PartyConditionTag: View {
    @Environment(\.modePalette) private var palette
    let status: ModeStatus
    var body: some View {
        let c = PL.condition(status: status.rawValue)
        let color: Color = status == .waiting ? palette.accent : (status == .error ? palette.status(.error) : palette.text2)
        Text(c.tag).font(palette.mono(8)).tracking(0.8)
            .foregroundStyle(status == .waiting ? palette.onAccent : color)
            .padding(.horizontal, 3).padding(.vertical, 1)
            .background(status == .waiting ? palette.accent : (status == .error ? palette.status(.error).opacity(0.12) : .clear),
                        in: RoundedRectangle(cornerRadius: DS.Radius.xs))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs)
                .strokeBorder(status == .waiting ? .clear : color.opacity(0.6), lineWidth: DS.hairline))
            .fixedSize()
            .help(c.label)
    }
}

/// HP bar: neutral fill with a 2pt status line, "HP 42/100" when there is room.
struct PartyHPBar: View {
    @Environment(\.modePalette) private var palette
    let droid: ModeDroid
    var showNumbers = true

    var body: some View {
        let hp = droid.status == .done ? 100 : PL.hp(progress: droid.progress)
        HStack(spacing: DS.space(1)) {
            Text("HP").font(palette.mono(8)).foregroundStyle(palette.faint)
            GeometryReader { geo in
                let f = geo.size.width * CGFloat(hp ?? 0) / 100
                ZStack(alignment: .leading) {
                    Rectangle().fill(palette.sunken)
                    Rectangle().fill(palette.text2.opacity(0.45)).frame(width: f)
                    Rectangle().fill(palette.status(droid.status)).frame(width: f, height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xs))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(palette.line, lineWidth: DS.hairline))
            }
            .frame(height: 6)
            if showNumbers, let hp {
                Text("\(hp)/100").font(palette.mono(8)).monospacedDigit()
                    .foregroundStyle(palette.faint).fixedSize()
            }
        }
    }
}

struct PartyMemberCard: View {

    @Environment(\.modePalette) private var palette
    let droid: ModeDroid
    let lead: Bool
    let ctx: ModeContext
    @State private var hover = false

    var body: some View {
        let lv = PL.level(startedAt: droid.startedAt, now: ctx.now)
        let exp = PL.experience(startedAt: droid.startedAt, now: ctx.now)
        HStack(alignment: .top, spacing: DS.space(2)) {
            PartySpriteView(seed: droid.id, status: droid.status)
                .frame(width: 28, height: 28)
                .padding(4)
                .background(palette.sunken, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: DS.space(1)) {
                    Text(droid.title).font(palette.sans(12, weight: .medium)).foregroundStyle(palette.text)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    PartyConditionTag(status: droid.status)
                }
                HStack(spacing: DS.space(2)) {
                    Text("Lv\(lv)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.text2)
                    if droid.tokens != nil {
                        Text(PL.tokenLabel(droid.tokens) + " tok").font(palette.mono(9)).monospacedDigit()
                            .foregroundStyle(palette.faint)
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                PartyHPBar(droid: droid)
                GeometryReader { geo in
                    Rectangle().fill(palette.lineStrong).frame(width: geo.size.width * exp, height: 1)
                }
                .frame(height: 1)
                .help("EXP to Lv\(lv + 1)")
            }
        }
        .padding(DS.space(2))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hover ? palette.hover : palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg)
            .strokeBorder(droid.status == .waiting ? palette.accent : (lead || hover ? palette.lineStrong : palette.line),
                          lineWidth: droid.status == .waiting || lead ? DS.Stroke.emphasis : DS.hairline))
        .contentShape(Rectangle())
        .onTapGesture { ctx.open(droid.id) }
        .onHover { h in withAnimation(DS.Motion.fast) { hover = h }; if h { ctx.focus(droid.id) } }
        .help("\(droid.title) · \(droid.status.label)")
    }
}

struct PartyEmptySlot: View {

    @Environment(\.modePalette) private var palette
    var body: some View {
        RoundedRectangle(cornerRadius: DS.Radius.lg)
            .strokeBorder(palette.line, style: StrokeStyle(lineWidth: DS.hairline, dash: [2, 3]))
            .overlay(Text("Empty").dsLabel(palette.faint, size: 8, in: palette))
            .frame(maxWidth: .infinity, minHeight: 60)
    }
}

struct PartyMiniCard: View {

    @Environment(\.modePalette) private var palette
    let droid: ModeDroid
    let ctx: ModeContext

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                PartySpriteView(seed: droid.id, status: droid.status).frame(width: 14, height: 14)
                Text(droid.title).font(palette.mono(9)).foregroundStyle(palette.text).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            HStack(spacing: 4) {
                Text("Lv\(PL.level(startedAt: droid.startedAt, now: ctx.now))").font(palette.mono(8)).monospacedDigit()
                    .foregroundStyle(palette.faint)
                Spacer(minLength: 0)
                PartyConditionTag(status: droid.status)
            }
            PartyHPBar(droid: droid, showNumbers: false)
        }
        .padding(5)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md)
            .strokeBorder(droid.status == .waiting ? palette.accent : palette.line, lineWidth: DS.hairline))
        .contentShape(Rectangle())
        .onTapGesture { ctx.open(droid.id) }
        .help("\(droid.title) · \(droid.status.label)")
    }
}

struct PartyStripChip: View {

    @Environment(\.modePalette) private var palette
    let droid: ModeDroid
    let ctx: ModeContext

    var body: some View {
        HStack(spacing: DS.space(1)) {
            PartySpriteView(seed: droid.id, status: droid.status).frame(width: 21, height: 21)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(droid.title).font(palette.mono(9)).foregroundStyle(palette.text).lineLimit(1).truncationMode(.tail)
                    PartyConditionTag(status: droid.status)
                }
                PartyHPBar(droid: droid, showNumbers: false)
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: 150, maxHeight: .infinity)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md)
            .strokeBorder(droid.status == .waiting ? palette.accent : palette.line, lineWidth: DS.hairline))
        .contentShape(Rectangle())
        .onTapGesture { ctx.open(droid.id) }
        .help("\(droid.title) · \(droid.status.label)")
    }
}

/// Everyone past the first six, as small sprites in a box; overflow collapses into "+N".
struct PartyBox: View {
    @Environment(\.modePalette) private var palette
    let droids: [ModeDroid]
    let ctx: ModeContext
    let chip: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space(1)) {
            HStack {
                Text("Box").dsLabel(palette.text2, size: 9, in: palette)
                Spacer()
                Text("\(droids.count)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
            }
            GeometryReader { geo in
                let gap: CGFloat = 4
                let cols = max(1, Int((geo.size.width + gap) / (chip + gap)))
                let rows = max(1, Int((geo.size.height + gap) / (chip + gap)))
                let split = PL.split(count: droids.count, slots: cols * rows)
                let shown = split.boxed > 0 ? split.shown - 1 : split.shown
                ZStack(alignment: .topLeading) {
                    ForEach(Array(droids.prefix(max(0, shown)).enumerated()), id: \.element.id) { k, d in
                        PartySpriteView(seed: d.id, status: d.status)
                            .padding(3)
                            .frame(width: chip, height: chip)
                            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                                .strokeBorder(d.status == .waiting ? palette.accent : palette.line, lineWidth: DS.hairline))
                            .contentShape(Rectangle())
                            .onTapGesture { ctx.open(d.id) }
                            .help("\(d.title) · \(d.status.label)")
                            .offset(x: CGFloat(k % cols) * (chip + gap), y: CGFloat(k / cols) * (chip + gap))
                    }
                    if split.boxed > 0 {
                        let k = shown
                        Text("+\(droids.count - shown)").font(palette.mono(8)).monospacedDigit().foregroundStyle(palette.text2)
                            .frame(width: chip, height: chip)
                            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                                .strokeBorder(palette.line, style: StrokeStyle(lineWidth: DS.hairline, dash: [2, 3])))
                            .offset(x: CGFloat(k % cols) * (chip + gap), y: CGFloat(k / cols) * (chip + gap))
                    }
                    if droids.isEmpty {
                        Text("Empty").font(palette.mono(9)).foregroundStyle(palette.faint)
                    }
                }
            }
        }
        .padding(DS.space(2))
        .background(palette.sunken, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg).strokeBorder(palette.line, lineWidth: DS.hairline))
    }
}

/// The dialogue box at the bottom of a party screen.
struct PartyMessageBox: View {
    @Environment(\.modePalette) private var palette
    let text: String
    let urgent: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.space(2)) {
            Text(text).font(palette.mono(10)).foregroundStyle(palette.text).lineLimit(2)
            Spacer(minLength: 0)
            Image(systemName: "arrowtriangle.down").font(.system(size: 7, weight: .light))
                .foregroundStyle(urgent ? palette.accent : palette.faint)
        }
        .dsCard(palette, radius: DS.Radius.lg, padding: DS.space(3))
    }
}

#Preview("Party · strip") { PartyView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Party · column") { PartyView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Party · compact") { PartyView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Party · regular") { PartyView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Party · large") { PartyView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Party · 0") { PartyView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
