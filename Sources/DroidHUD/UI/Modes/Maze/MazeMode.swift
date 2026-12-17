import DroidHUDCore
import SwiftUI

enum MazeMode {
    static let descriptor = ModeDescriptor(
        id: "maze", name: "Maze",
        blurb: "Dot maze: working droids move through one walled section per workstream; needs-you droids are power pellets.",
        symbol: "circle.grid.3x3", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(MazeView(ctx: $0)) })
}

private typealias MZ = MazeLayout

struct MazeView: View {

    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    var body: some View {
        ZStack(alignment: .topLeading) {
            palette.bg
            content
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder private var content: some View {
        let W = ctx.size.width, H = ctx.size.height
        switch ctx.sizeClass {
        case .strip:
            let pad = DS.space(1), hudW: CGFloat = 180, tile: CGFloat = 10
            let g = MZ.grid(width: W - hudW - DS.space(6), height: H - pad * 2, tile: tile)
            let maze = MZ.build(ctx.droids, cols: g.cols, rows: g.rows, maxSections: 1)
            HStack(spacing: DS.space(3)) {
                MazeHUD(ctx: ctx, maze: maze, dense: true).frame(width: hudW - DS.space(3), alignment: .leading)
                MazeBoard(ctx: ctx, maze: maze, tile: tile, labels: false)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.space(3)).padding(.vertical, pad)
        default:
            let (pad, tile, sections, hudH): (CGFloat, CGFloat, Int, CGFloat) = {
                switch ctx.sizeClass {
                case .column: return (DS.space(3), 12, 4, 44)
                case .compact: return (DS.space(2), 10, 2, 30)
                case .large: return (DS.space(4), 18, 5, 40)
                default: return (DS.space(4), 14, 4, 40)
                }
            }()
            let g = MZ.grid(width: W - pad * 2, height: H - pad * 2 - hudH - DS.space(2), tile: tile)
            let maze = MZ.build(ctx.droids, cols: g.cols, rows: g.rows, maxSections: sections)
            VStack(alignment: .leading, spacing: DS.space(2)) {
                MazeHUD(ctx: ctx, maze: maze, dense: ctx.sizeClass == .compact, stacked: ctx.sizeClass == .column)
                    .frame(height: hudH, alignment: .top)
                MazeBoard(ctx: ctx, maze: maze, tile: tile, labels: true)
                    .frame(maxWidth: .infinity)
            }
            .padding(pad)
        }
    }
}

/// Score, lives, eaten and needs-you count, arcade style.
struct MazeHUD: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    let maze: MazeLayout.Maze
    var dense = false
    var stacked = false

    var body: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let size: CGFloat = dense ? 12 : 16
        let row1 = HStack(alignment: .top, spacing: DS.space(dense ? 3 : 5)) {
            stat("Score", ctx.droids.contains { $0.tokens != nil } ? MZ.score(ctx.droids) : "—", size)
            VStack(alignment: .leading, spacing: 2) {
                Text("Lives").dsLabel(palette.faint, size: 9, in: palette)
                MazeLives(lives: MZ.lives(ctx.droids), size: dense ? 7 : 9).frame(height: size + 2)
            }
            if !dense || ctx.sizeClass == .strip { stat("Eaten", "\(maze.eaten)", size) }
        }
        let row2 = HStack(spacing: DS.space(2)) {
            if waiting > 0 { Text("\(waiting) need you").dsLabel(palette.accent, size: 9, in: palette) }
            if maze.overflow > 0 {
                Text("+\(maze.overflow) off maze").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.text2)
            }
        }
        .lineLimit(1)
        if stacked || ctx.sizeClass == .strip {
            VStack(alignment: .leading, spacing: DS.space(1)) {
                row1
                row2
            }
        } else {
            HStack(alignment: .top) {
                row1
                Spacer(minLength: DS.space(2))
                row2.padding(.top, 2)
            }
        }
    }

    private func stat(_ label: String, _ value: String, _ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).dsLabel(palette.faint, size: 9, in: palette)
            Text(value).font(palette.mono(size)).monospacedDigit().foregroundStyle(palette.text).lineLimit(1)
        }
    }
}

/// Three pips; each errored droid costs one.
struct MazeLives: View {
    @Environment(\.modePalette) private var palette
    let lives: Int
    let size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.6) {
            ForEach(0..<3, id: \.self) { i in
                if i < lives {
                    Circle().fill(palette.text).frame(width: size, height: size)
                } else {
                    Circle().strokeBorder(palette.line, lineWidth: DS.hairline).frame(width: size, height: size)
                }
            }
        }
        .help("\(lives) of 3 lives left; each errored droid costs one")
    }
}

/// The maze: outlined wall blocks, section labels in the widest block, droids on the corridors.
struct MazeBoard: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    let maze: MazeLayout.Maze
    let tile: CGFloat
    let labels: Bool
    @State private var hovered: Int?

    var body: some View {
        let size = CGSize(width: CGFloat(maze.cols) * tile, height: CGFloat(maze.rows) * tile)
        ZStack(alignment: .topLeading) {
            Canvas { g, _ in
                let inset = tile * 0.3
                for w in maze.walls {
                    let r = CGRect(x: CGFloat(w.col) * tile, y: CGFloat(w.row) * tile,
                                   width: CGFloat(w.w) * tile, height: CGFloat(w.h) * tile).insetBy(dx: inset, dy: inset)
                    guard r.width > 0, r.height > 0 else { continue }
                    g.stroke(Path(roundedRect: r, cornerRadius: min(DS.Radius.sm, r.height / 2)),
                             with: .color(palette.lineStrong), lineWidth: DS.hairline)
                }
                let f = max(1.5, (tile * 0.12).rounded())
                var food = Path()
                for s in maze.sections {
                    for t in MZ.food(s, cols: maze.cols) {
                        food.addRect(CGRect(x: (CGFloat(t.col) + 0.5) * tile - f / 2, y: (CGFloat(t.row) + 0.5) * tile - f / 2,
                                            width: f, height: f))
                    }
                }
                g.fill(food, with: .color(palette.faint.opacity(0.7)))
            }
            .allowsHitTesting(false)
            if labels {
                ForEach(Array(maze.sections.enumerated()), id: \.offset) { _, s in sectionLabel(s) }
            }
            ForEach(maze.sections.flatMap(\.dots), id: \.droid) { dot($0, pellet: false) }
            ForEach(maze.sections.flatMap(\.pellets), id: \.droid) { dot($0, pellet: true) }
            if ctx.droids.isEmpty {
                Text("No droids · insert coin").dsLabel(palette.faint, size: 9, in: palette)
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(palette.line, lineWidth: DS.hairline)
            .padding(-tile * 0.2))
    }

    @ViewBuilder private func sectionLabel(_ s: MazeLayout.Section) -> some View {
        if let w = s.label {
            let r = CGRect(x: CGFloat(w.col) * tile, y: CGFloat(w.row) * tile,
                           width: CGFloat(w.w) * tile, height: CGFloat(w.h) * tile).insetBy(dx: tile * 0.3, dy: tile * 0.3)
            if r.width >= 36, r.height >= 11 {
                let count = s.dots.count + s.pellets.count + s.overflow
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title).dsLabel(palette.text2, size: 8, in: palette).lineLimit(1).truncationMode(.tail)
                    if r.height >= 24 {
                        Text("\(count) droid\(count == 1 ? "" : "s")").font(palette.mono(8)).foregroundStyle(palette.faint)
                    }
                }
                .padding(.horizontal, 4)
                .frame(width: r.width, height: r.height, alignment: .leading)
                .offset(x: r.minX, y: r.minY)
                .allowsHitTesting(false)
            }
        }
    }

    private func dot(_ d: MazeLayout.Dot, pellet: Bool) -> some View {
        let droid = ctx.droids[d.droid]
        let hover = hovered == d.droid
        return MazeDot(status: droid.status, pellet: pellet, tile: tile, hover: hover)
            .frame(width: tile, height: tile)
            .contentShape(Rectangle())
            .onTapGesture { ctx.open(droid.id) }
            .onHover { h in
                hovered = h ? d.droid : (hovered == d.droid ? nil : hovered)
                if h { ctx.focus(droid.id) }
            }
            .help("\(droid.title) · \(droid.status.label)")
            .offset(x: CGFloat(d.tile.col) * tile, y: CGFloat(d.tile.row) * tile)
            .animation(ctx.reduceMotion ? nil : DS.Motion.slow, value: d.tile)
    }
}

/// Glyphs that read without colour: working is a solid dot, idle a ring, error a square,
/// and a droid that needs you is a big orange pellet.
struct MazeDot: View {
    @Environment(\.modePalette) private var palette
    let status: ModeStatus
    let pellet: Bool
    let tile: CGFloat
    var hover = false

    var body: some View {
        let s = max(3, (tile * 0.3).rounded())
        ZStack {
            if pellet {
                Circle().fill(palette.accent).frame(width: tile * 0.64, height: tile * 0.64)
            } else {
                switch status {
                case .error: Rectangle().fill(palette.status(.error)).frame(width: s + 1, height: s + 1)
                case .idle: Circle().strokeBorder(palette.faint, lineWidth: 1).frame(width: s + 1, height: s + 1)
                default: Circle().fill(palette.text).frame(width: s, height: s)
                }
            }
            if hover {
                Circle().strokeBorder(palette.lineStrong, lineWidth: DS.hairline).frame(width: tile, height: tile)
            }
        }
    }
}

#Preview("Maze · strip") { MazeView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Maze · column") { MazeView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Maze · compact") { MazeView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Maze · regular") { MazeView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Maze · large") { MazeView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Maze · 60") { MazeView(ctx: .demo(.regular, droids: ModeDroid.demo(count: 60))).frame(width: 420, height: 520) }
