import DroidHUDCore
import SwiftUI

/// A stadium scoreboard. Workstreams are teams, droids are players with jersey numbers,
/// every finished droid is a point, and the game clock runs from the first kickoff.
enum ScoreboardMode {
    static let descriptor = ModeDescriptor(
        id: "scoreboard", name: "Scoreboard",
        blurb: "Workstreams play on a stadium board; every finished droid scores a point.",
        symbol: "sportscourt", category: .game,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(ScoreboardView(ctx: $0)) })
}

extension ScoreboardStatus {
    var mode: ModeStatus { ModeStatus(rawValue: rawValue) ?? .idle }
    func color(_ palette: DS.Palette) -> Color { palette.status(mode) }
}

extension ScoreboardLine {
    var help: String { "\(title) · \(status.mode.label)" }
}

extension ScoreboardTeam {
    var help: String {
        "\(name) · \(score) done · \(onField) working · \(timeouts) need you · \(fouls) error"
    }
}

// MARK: - Root

struct ScoreboardView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    private var board: ScoreboardBoard {
        let players: [ScoreboardPlayer] = ctx.droids.map { d in
            ScoreboardPlayer(id: d.id, title: d.title, status: ScoreboardStatus(rawValue: d.status.rawValue) ?? .idle,
                             team: d.workstream, startedAt: d.startedAt, lastActivity: d.lastActivity,
                             progress: d.progress)
        }
        return ScoreboardLayout.board(players, now: ctx.now)
    }

    var body: some View {
        let b = board
        Group {
            switch ctx.sizeClass {
            case .strip: ScoreboardStrip(board: b, ctx: ctx)
            case .compact: compact(b)
            case .column: tall(b, pitch: 3, columns: 1, scorePitch: 2.5, headerHeight: 112)
            case .regular: tall(b, pitch: 4, columns: 1, scorePitch: 3, headerHeight: 84)
            case .large: tall(b, pitch: 5, columns: max(1, Int(ctx.size.width / 260)), scorePitch: 3.5,
                              headerHeight: 100)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg)
    }

    // MARK: Column, regular, large

    private func tall(_ b: ScoreboardBoard, pitch: CGFloat, columns: Int, scorePitch: CGFloat,
                      headerHeight: CGFloat) -> some View {
        let stacked = ctx.sizeClass == .column
        return VStack(spacing: 0) {
            ScoreboardHeader(board: b, ctx: ctx, pitch: pitch, stacked: stacked)
                .frame(height: headerHeight)
            hairline
            if b.isEmpty {
                ScoreboardEmpty()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    ScoreboardTeamGrid(board: b, ctx: ctx, columns: columns, scorePitch: scorePitch,
                                       showBars: !stacked)
                        .padding(DS.space(2))
                }
            }
            hairline
            ScoreboardPlayLine(plays: b.plays, ctx: ctx, fontSize: 11, showTeam: !stacked, showLabel: !stacked)
                .frame(height: 30)
                .background(palette.surface)
        }
    }

    // MARK: Compact

    private func compact(_ b: ScoreboardBoard) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.space(2)) {
                ScoreboardClockText(base: b.clock, ctx: ctx, size: 18, vertical: false)
                Spacer(minLength: 4)
                ScoreboardNeedsYou(count: b.timeouts, size: 9)
            }
            .padding(.horizontal, DS.space(3))
            .frame(height: 40)
            hairline
            if b.isEmpty {
                ScoreboardEmpty()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(b.teams) { t in
                            ScoreboardStandingRow(team: t, ctx: ctx, leader: b.leader?.id == t.id,
                                                  width: ctx.size.width)
                            hairline
                        }
                    }
                }
            }
        }
    }

    private var hairline: some View { Rectangle().fill(palette.line).frame(height: DS.hairline) }
}

// MARK: - Clock

enum ScoreboardClockMath {
    /// The board's clock advanced by the time since `anchor`, when the context is live.
    /// Previews and the gallery use a fixed demo date, so their clock holds still.
    static func clock(_ base: ScoreboardClock?, anchor: Date, at date: Date) -> ScoreboardClock? {
        guard let base else { return nil }
        let delta = date.timeIntervalSince(anchor)
        let live = delta >= 0 && delta < 3600
        return ScoreboardLayout.clock(elapsed: base.elapsed + (live ? delta : 0))
    }
}

/// Period and game clock on the dot-matrix face, ticking once a second.
struct ScoreboardClockFace: View {
    @Environment(\.modePalette) private var palette
    let base: ScoreboardClock?
    let ctx: ModeContext
    let pitch: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: ctx.reduceMotion)) { tl in
            let c = ScoreboardClockMath.clock(base, anchor: ctx.now, at: ctx.reduceMotion ? ctx.now : tl.date)
            VStack(spacing: DS.space(1) + 2) {
                Text(c.map { "PERIOD \($0.periodLabel)" } ?? "PREGAME").dsLabel(palette.text2, size: 9, in: palette)
                    .lineLimit(1)
                ScoreboardMatrixView(text: c?.text ?? "--:--", pitch: pitch,
                                     lit: c == nil ? palette.faint : palette.text)
            }
            .help(c.map { "Game clock: \(Int($0.elapsed / 60)) min since kickoff" } ?? "No game on")
        }
    }
}

/// The clock as plain mono digits, for small boards.
struct ScoreboardClockText: View {
    @Environment(\.modePalette) private var palette
    let base: ScoreboardClock?
    let ctx: ModeContext
    let size: CGFloat
    let vertical: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: ctx.reduceMotion)) { tl in
            let c = ScoreboardClockMath.clock(base, anchor: ctx.now, at: ctx.reduceMotion ? ctx.now : tl.date)
            let period = Text(c?.periodLabel ?? "PRE").dsLabel(palette.text2, size: 9, in: palette)
            let digits = Text(c?.text ?? "--:--").font(palette.mono(size)).monospacedDigit()
                .foregroundStyle(c == nil ? palette.faint : palette.text)
            Group {
                if vertical {
                    VStack(alignment: .leading, spacing: 2) { period; digits }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: DS.space(2)) { period; digits }
                }
            }
            .lineLimit(1)
        }
    }
}

// MARK: - Dot matrix

/// Text on the board's 7-row lamp grid. Unlit lamps stay faintly visible, like a real board.
struct ScoreboardMatrixView: View {
    @Environment(\.modePalette) private var palette
    let text: String
    let pitch: CGFloat
    var lit: Color? = nil

    var body: some View {
        let m = ScoreboardLayout.matrix(text)
        Canvas { gc, _ in
            let dot = max(1, (pitch * 0.72).rounded(.down))
            var on = Path(), off = Path()
            for r in 0..<m.rows {
                for c in 0..<m.columns {
                    let rect = CGRect(x: CGFloat(c) * pitch, y: CGFloat(r) * pitch, width: dot, height: dot)
                    if m.isLit(column: c, row: r) { on.addRect(rect) } else { off.addRect(rect) }
                }
            }
            gc.fill(off, with: .color(palette.text.opacity(0.07)))
            gc.fill(on, with: .color(lit ?? palette.text))
        }
        .frame(width: CGFloat(m.columns) * pitch, height: CGFloat(m.rows) * pitch)
        .accessibilityLabel(text)
    }
}

// MARK: - Header

struct ScoreboardHeader: View {
    @Environment(\.modePalette) private var palette
    let board: ScoreboardBoard
    let ctx: ModeContext
    let pitch: CGFloat
    /// Column: the clock sits above the totals instead of between them.
    let stacked: Bool

    var body: some View {
        if stacked {
            VStack(spacing: DS.space(2)) {
                ScoreboardClockFace(base: board.clock, ctx: ctx, pitch: pitch)
                HStack(spacing: DS.space(3)) {
                    ScoreboardStat(label: "PTS", value: board.totalScore, color: palette.text)
                    ScoreboardStat(label: "ON", value: board.onField, color: palette.text)
                    ScoreboardNeedsYou(count: board.timeouts, size: 9, short: true)
                }
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: DS.space(3)) {
                VStack(alignment: .leading, spacing: DS.space(1) + 2) {
                    Text("SCOREBOARD").dsLabel(palette.text2, size: 10, in: palette).lineLimit(1)
                    Text("\(board.teams.count) TEAMS · \(board.players) PLAYERS").dsLabel(palette.faint, size: 9, in: palette)
                        .monospacedDigit().lineLimit(1).truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ScoreboardClockFace(base: board.clock, ctx: ctx, pitch: pitch)
                    .fixedSize()
                VStack(alignment: .trailing, spacing: DS.space(1)) {
                    ScoreboardStat(label: "POINTS", value: board.totalScore, color: palette.text)
                    ScoreboardStat(label: "ON FIELD", value: board.onField, color: palette.text)
                    ScoreboardNeedsYou(count: board.timeouts, size: 9)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, DS.space(4))
        }
    }
}

struct ScoreboardStat: View {
    @Environment(\.modePalette) private var palette
    let label: String
    let value: Int
    let color: Color

    var body: some View {
        HStack(spacing: DS.space(1) + 2) {
            Text(label).dsLabel(palette.faint, size: 9, in: palette)
            Text("\(value)").font(palette.mono(11)).monospacedDigit().foregroundStyle(value > 0 ? color : palette.faint)
        }
        .lineLimit(1)
    }
}

/// The only orange on the board: how many droids are waiting on you.
struct ScoreboardNeedsYou: View {
    @Environment(\.modePalette) private var palette
    let count: Int
    let size: CGFloat
    var short = false

    var body: some View {
        HStack(spacing: DS.space(1) + 2) {
            Circle().fill(count > 0 ? palette.accent : palette.faint).frame(width: 6, height: 6)
            Text(short ? "YOU" : "NEEDS YOU").dsLabel(count > 0 ? palette.accent : palette.faint, size: size, in: palette)
            Text("\(count)").font(palette.mono(size + 2)).monospacedDigit()
                .foregroundStyle(count > 0 ? palette.accent : palette.faint)
        }
        .lineLimit(1)
        .help(count == 1 ? "1 droid needs you" : "\(count) droids need you")
    }
}

// MARK: - Teams

struct ScoreboardTeamGrid: View {
    let board: ScoreboardBoard
    let ctx: ModeContext
    let columns: Int
    let scorePitch: CGFloat
    let showBars: Bool

    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: DS.space(2), alignment: .top), count: columns)
        LazyVGrid(columns: cols, alignment: .leading, spacing: DS.space(2)) {
            ForEach(board.teams) { t in
                ScoreboardTeamPanel(team: t, ctx: ctx, leader: board.leader?.id == t.id,
                                    scorePitch: scorePitch, showBars: showBars)
            }
        }
    }
}

struct ScoreboardTeamPanel: View {
    @Environment(\.modePalette) private var palette
    let team: ScoreboardTeam
    let ctx: ModeContext
    let leader: Bool
    let scorePitch: CGFloat
    let showBars: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            ForEach(team.players) { line in
                ScoreboardPlayerRow(line: line, ctx: ctx, showBar: showBars)
            }
        }
        .padding(.bottom, DS.space(1))
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg).strokeBorder(palette.line, lineWidth: DS.hairline))
    }

    private var header: some View {
        HStack(spacing: DS.space(2)) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: DS.space(2)) {
                    Text(team.abbr).font(palette.mono(13)).tracking(1.3).foregroundStyle(palette.text)
                    if leader { Text("LEADS").dsLabel(palette.faint, size: 8, in: palette) }
                }
                Text(team.name).font(palette.sans(11)).foregroundStyle(palette.text2)
                    .lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: DS.space(1))
            ScoreboardMatrixView(text: ScoreboardLayout.scoreText(team.score), pitch: scorePitch)
                .help("\(team.score) done")
        }
        .padding(.horizontal, DS.space(3) - 2)
        .padding(.vertical, DS.space(2))
        .help(team.help)
    }
}

struct ScoreboardPlayerRow: View {
    @Environment(\.modePalette) private var palette
    let line: ScoreboardLine
    let ctx: ModeContext
    let showBar: Bool
    @State private var hovered = false

    var body: some View {
        HStack(spacing: DS.space(2)) {
            Text(line.jerseyText).font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.faint)
                .frame(width: 15, alignment: .leading)
            Circle().fill(line.status.color(palette)).frame(width: 6, height: 6)
            Text(line.title).font(palette.sans(12)).foregroundStyle(line.status == .done ? palette.text2 : palette.text)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: DS.space(1))
            Text(line.statText).font(palette.mono(10)).monospacedDigit()
                .foregroundStyle(line.status == .waiting ? palette.accent : palette.text2)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, DS.space(3) - 2)
        .frame(height: 24)
        .background(hovered ? palette.hover : Color.clear)
        .overlay(alignment: .bottomLeading) { bar }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { ctx.open(line.id) }
        .help(line.help)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var bar: some View {
        if showBar, line.status == .working, let p = line.progress, p > 0 {
            GeometryReader { g in
                let inset: CGFloat = 10 + 15 + 8
                Rectangle().fill(line.status.color(palette))
                    .frame(width: max(0, (g.size.width - inset - 10) * CGFloat(p)), height: 2)
                    .offset(x: inset, y: g.size.height - 2)
            }
            .allowsHitTesting(false)
        }
    }
}

/// Compact standings: code, players as lamps, score.
struct ScoreboardStandingRow: View {
    @Environment(\.modePalette) private var palette
    let team: ScoreboardTeam
    let ctx: ModeContext
    let leader: Bool
    let width: CGFloat

    var body: some View {
        let lampRoom = max(0, width - 24 - 44 - 40 - 16)
        let capacity = max(1, Int(lampRoom / 12))
        let shown = Array(team.players.prefix(team.players.count > capacity ? capacity - 1 : capacity))
        let hidden = team.players.count - shown.count
        HStack(spacing: DS.space(2)) {
            Text(team.abbr).font(palette.mono(12)).tracking(1.2).foregroundStyle(palette.text)
                .frame(width: 44, alignment: .leading)
                .help(team.help)
            HStack(spacing: 0) {
                ForEach(shown) { l in
                    Circle().fill(l.status.color(palette)).frame(width: 7, height: 7)
                        .frame(width: 12, height: 22)
                        .contentShape(Rectangle())
                        .onTapGesture { ctx.open(l.id) }
                        .help(l.help)
                }
                if hidden > 0 {
                    Text("+\(hidden)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                        .lineLimit(1).fixedSize().padding(.leading, 2)
                }
            }
            Spacer(minLength: 0)
            Text("\(team.score)").font(palette.mono(16)).monospacedDigit()
                .foregroundStyle(team.score > 0 ? palette.text : palette.faint)
                .frame(width: 40, alignment: .trailing)
                .help(team.help)
        }
        .padding(.horizontal, DS.space(3))
        .frame(height: 34)
        .background(leader ? palette.surface : Color.clear)
    }
}

// MARK: - Play-by-play

/// The newest plays, one at a time, changing every few seconds. Holds the newest under Reduce Motion.
struct ScoreboardPlayLine: View {
    @Environment(\.modePalette) private var palette
    let plays: [ScoreboardPlay]
    let ctx: ModeContext
    let fontSize: CGFloat
    var showTeam = true
    var showLabel = true
    @State private var hovered = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: ctx.reduceMotion || plays.count < 2)) { tl in
            let idx = ScoreboardLayout.tickerIndex(now: ctx.reduceMotion ? ctx.now : tl.date, count: plays.count,
                                                   reduceMotion: ctx.reduceMotion)
            content(idx.map { plays[$0] })
        }
    }

    @ViewBuilder private func content(_ play: ScoreboardPlay?) -> some View {
        HStack(spacing: DS.space(2)) {
            if showLabel { Text("PLAY").dsLabel(palette.faint, size: fontSize - 2, in: palette).fixedSize() }
            if let play {
                Text("#\(ScoreboardLayout.jerseyText(play.jersey))" + (showTeam ? " \(play.teamAbbr)" : ""))
                    .font(palette.mono(fontSize - 1)).monospacedDigit().foregroundStyle(palette.text2).fixedSize()
                Circle().fill(play.status.color(palette)).frame(width: 6, height: 6)
                Text(play.call).dsLabel(play.status == .waiting ? palette.accent : palette.text, size: fontSize - 1, in: palette)
                    .lineLimit(1).fixedSize()
                Text(play.title).font(palette.sans(fontSize + 1)).foregroundStyle(palette.text2)
                    .lineLimit(1).truncationMode(.tail)
                    .underline(hovered, color: palette.faint)
                Spacer(minLength: 0)
            } else {
                Text("NO PLAYS YET").dsLabel(palette.faint, size: fontSize - 2, in: palette).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovered = $0 && play != nil }
        .onTapGesture { if let play { ctx.open(play.id) } }
        .help(play.map { "\($0.title) · \($0.status.mode.label)" } ?? "")
    }
}

// MARK: - Strip: broadcast score bug

struct ScoreboardStrip: View {
    @Environment(\.modePalette) private var palette
    let board: ScoreboardBoard
    let ctx: ModeContext

    var body: some View {
        let plan = ScoreboardLayout.stripPlan(width: Double(ctx.size.width), teams: board.teams.count)
        let tall = ctx.size.height >= 90
        HStack(spacing: 0) {
            ScoreboardClockText(base: board.clock, ctx: ctx, size: tall ? 22 : 17, vertical: true)
                .padding(.horizontal, DS.space(3))
                .frame(width: CGFloat(ScoreboardLayout.stripClockWidth), alignment: .leading)
            vline
            ForEach(Array(board.teams.prefix(plan.teamCells))) { t in
                ScoreboardBugCell(team: t, leader: board.leader?.id == t.id, tall: tall)
                    .frame(width: CGFloat(ScoreboardLayout.stripTeamWidth))
                vline
            }
            if plan.hiddenTeams > 0 {
                Text("+\(plan.hiddenTeams)").font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text2)
                    .lineLimit(1)
                    .frame(width: CGFloat(ScoreboardLayout.stripMoreWidth))
                    .help(board.teams.dropFirst(plan.teamCells).map { "\($0.abbr) \($0.score)" }
                        .joined(separator: " · "))
                vline
            }
            if board.isEmpty {
                Text("PREGAME · NO PLAYERS").dsLabel(palette.faint, size: 10, in: palette).lineLimit(1)
                    .padding(.horizontal, DS.space(3))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if plan.showTicker {
                ScoreboardPlayLine(plays: board.plays, ctx: ctx, fontSize: tall ? 12 : 11,
                                   showLabel: ctx.size.width >= 1000)
                    .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            vline
            ScoreboardNeedsYou(count: board.timeouts, size: tall ? 10 : 9)
                .frame(width: CGFloat(ScoreboardLayout.stripTallyWidth))
        }
        .background(palette.bg)
    }

    private var vline: some View {
        Rectangle().fill(palette.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
    }
}

struct ScoreboardBugCell: View {
    @Environment(\.modePalette) private var palette
    let team: ScoreboardTeam
    let leader: Bool
    let tall: Bool

    var body: some View {
        HStack(spacing: DS.space(2)) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(team.abbr).font(palette.mono(tall ? 13 : 11)).tracking(1.1).foregroundStyle(palette.text)
                        .lineLimit(1).fixedSize()
                    if team.timeouts > 0 {
                        Circle().fill(palette.accent).frame(width: 5, height: 5)
                    }
                }
                Text(team.onField > 0 ? "\(team.onField) ON" : "\(team.players.count) PL")
                    .dsLabel(palette.faint, size: 8, in: palette).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("\(team.score)").font(palette.mono(tall ? 28 : 22)).monospacedDigit()
                .foregroundStyle(team.score > 0 ? palette.text : palette.faint)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, DS.space(2) + 2)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if leader { Rectangle().fill(palette.text).frame(height: 2).padding(.horizontal, DS.space(2) + 2) }
        }
        .contentShape(Rectangle())
        .help(team.help)
    }
}

struct ScoreboardEmpty: View {
    @Environment(\.modePalette) private var palette
    var body: some View {
        VStack(spacing: DS.space(2)) {
            ScoreboardMatrixView(text: " 0-- 0", pitch: 3, lit: palette.faint)
            Text("PREGAME · NO PLAYERS").dsLabel(palette.faint, size: 10, in: palette)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Previews

private func scoreboardPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return ScoreboardView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { scoreboardPreview(.strip) }
#Preview("Column") { scoreboardPreview(.column) }
#Preview("Compact") { scoreboardPreview(.compact) }
#Preview("Regular") { scoreboardPreview(.regular) }
#Preview("Large") { scoreboardPreview(.large) }
#Preview("Large · 60") { scoreboardPreview(.large, count: 60) }
#Preview("Regular · empty") { scoreboardPreview(.regular, count: 0) }
