import DroidHUDCore
import SwiftUI

enum DungeonMode {
    static let descriptor = ModeDescriptor(
        id: "dungeon", name: "Dungeon",
        blurb: "A roguelike ASCII map: one room per workstream, droids are the glyphs on the floor.",
        symbol: "door.left.hand.open", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(DungeonView(ctx: $0)) })
}

struct DungeonView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var narrow: Bool { ctx.sizeClass == .compact || ctx.sizeClass == .column }
    private var fontSize: CGFloat {
        switch ctx.sizeClass {
        case .large: return 12
        case .regular: return 11
        default: return 9
        }
    }
    private var padding: CGFloat {
        switch ctx.sizeClass {
        case .strip: return DS.space(1)
        case .compact, .column: return DS.space(2)
        case .regular, .large: return DS.space(3)
        }
    }

    /// Most urgent first inside each room, so the droids that need you are never the ones cut off.
    private var droids: [ModeDroid] {
        ctx.droids.enumerated().sorted { a, b in
            a.element.status.urgency != b.element.status.urgency
                ? a.element.status.urgency < b.element.status.urgency : a.offset < b.offset
        }.map(\.element)
    }

    var body: some View {
        let droids = droids
        Group {
            if isStrip {
                HStack(spacing: DS.space(3)) {
                    Text("Dlvl 1").dsLabel(DS.textDim)
                    map(droids)
                    summary(droids).frame(width: 170, alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header(droids)
                    if !narrow { messageLine(droids) }
                    map(droids)
                    if !narrow { legend }
                }
            }
        }
        .padding(.horizontal, isStrip ? DS.space(3) : padding)
        .padding(.vertical, padding)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .background(DS.bg)
    }

    // MARK: Chrome

    private func header(_ droids: [ModeDroid]) -> some View {
        HStack(spacing: DS.space(2)) {
            if let d = droids.first(where: { $0.id == hovered }) {
                Text(String(DungeonLayout.glyph(d.status))).font(DS.mono(11)).foregroundStyle(DS.status(d.status))
                Text(d.title).font(DS.sans(13, weight: .medium)).foregroundStyle(DS.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: DS.space(1))
                Text(d.status.label).dsLabel(d.status == .waiting ? DS.accent : DS.textDim, size: 9).lineLimit(1)
            } else {
                Text(narrow ? "Dungeon" : "Dungeon · Dlvl 1").dsLabel(DS.textDim).lineLimit(1)
                Spacer(minLength: DS.space(1))
                summary(droids)
            }
        }
        .frame(height: 16)
    }

    private func summary(_ droids: [ModeDroid]) -> some View {
        let waiting = droids.filter { $0.status == .waiting }.count
        let gold = droids.filter { $0.status == .done }.count
        return HStack(spacing: DS.space(2)) {
            if isStrip, let d = droids.first(where: { $0.id == hovered }) {
                Text(d.title).font(DS.mono(10)).foregroundStyle(DS.text).lineLimit(1).truncationMode(.tail)
            } else {
                if !narrow && !isStrip { Text("$\(gold)").dsLabel(DS.textDim, size: 9).monospacedDigit() }
                Text(narrow ? "\(droids.count)" : "\(droids.count) in party").dsLabel(DS.textDim, size: 9).monospacedDigit()
                if waiting > 0 {
                    Text(narrow ? "\(waiting) need" : "\(waiting) need you").dsLabel(DS.accent, size: 9).monospacedDigit()
                }
            }
        }
        .lineLimit(1)
    }

    /// The roguelike message line: the first droid that needs you calls out.
    private func messageLine(_ droids: [ModeDroid]) -> some View {
        let caller = droids.first { $0.status == .waiting }
        let error = droids.first { $0.status == .error }
        return Group {
            if let d = caller {
                Text("You hear \(d.title) calling for help.").foregroundStyle(DS.accent)
            } else if let d = error {
                Text("\(d.title) is stuck in a trap.").foregroundStyle(DS.textDim)
            } else {
                Text("All quiet on this level.").foregroundStyle(DS.textFaint)
            }
        }
        .font(DS.mono(10))
        .lineLimit(1).truncationMode(.tail)
        .frame(height: 14)
        .onTapGesture { if let d = caller ?? error { ctx.open(d.id) } }
    }

    private var legend: some View {
        HStack(spacing: DS.space(3)) {
            ForEach(ModeStatus.allCases, id: \.self) { s in
                HStack(spacing: DS.space(1)) {
                    Text(String(DungeonLayout.glyph(s))).font(DS.mono(11)).foregroundStyle(DS.status(s))
                    Text(s.label).dsLabel(DS.textDim, size: 9).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Map

    private func map(_ droids: [ModeDroid]) -> some View {
        GeometryReader { geo in
            let cw = fontSize * 0.6
            let ch = isStrip ? geo.size.height / 3 : fontSize * 1.35
            let cols = Int(geo.size.width / cw), rows = Int(geo.size.height / ch)
            let groups: [(name: String, members: [Int])] = isStrip
                ? (droids.isEmpty ? [] : [(name: "hall", members: Array(droids.indices))])
                : DungeonLayout.groups(workstreams: droids.map(\.workstream),
                                       maxRooms: DungeonLayout.maxRooms(cols: cols, rows: rows))
            let map = DungeonLayout.map(groups: groups, cols: cols, rows: rows,
                                        cellAspect: Double(cw / ch), strip: isStrip)
            // Centre the grid in the space it leaves over.
            let ox = (geo.size.width - CGFloat(map.cols) * cw) / 2
            let oy = (geo.size.height - CGFloat(map.rows) * ch) / 2
            ZStack(alignment: .topLeading) {
                Canvas { g, _ in
                    draw(in: &g, map: map, droids: droids, cw: cw, ch: ch, origin: CGPoint(x: ox, y: oy))
                }
                ForEach(Array(map.droids.keys), id: \.self) { i in
                    let d = droids[i], cell = map.droids[i]!
                    Color.clear
                        .frame(width: cw * 2, height: ch)
                        .contentShape(Rectangle())
                        .position(x: ox + (CGFloat(cell.col) + 0.5) * cw, y: oy + (CGFloat(cell.row) + 0.5) * ch)
                        .onTapGesture { ctx.open(d.id) }
                        .onHover { inside in
                            if inside { hovered = d.id; ctx.focus(d.id) } else if hovered == d.id { hovered = nil }
                        }
                        .help("\(d.title) · \(d.status.label)")
                }
                if droids.isEmpty && !isStrip {
                    Text("The dungeon is empty").dsLabel(DS.textDim)
                        .padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1))
                        .background(DS.bg)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }
        }
    }

    private func color(for ch: Character) -> Color {
        switch ch {
        case ".": return DS.line
        case "-", "|": return DS.textFaint
        case "#": return DS.textFaint
        case "+": return DS.textDim
        default: return DS.textDim // room names and "+N" counts
        }
    }

    private func draw(in g: inout GraphicsContext, map: DungeonLayout.Map, droids: [ModeDroid],
                      cw: CGFloat, ch: CGFloat, origin: CGPoint) {
        let font = DS.mono(fontSize)
        // Each distinct glyph and colour is laid out once, then stamped into every cell that uses it.
        var cache: [String: GraphicsContext.ResolvedText] = [:]
        func stamp(_ c: Character, _ color: Color, key: String, col: Int, row: Int) {
            let text: GraphicsContext.ResolvedText
            if let t = cache[key] { text = t } else {
                text = g.resolve(Text(String(c)).font(font).foregroundColor(color))
                cache[key] = text
            }
            g.draw(text, at: CGPoint(x: origin.x + (CGFloat(col) + 0.5) * cw, y: origin.y + (CGFloat(row) + 0.5) * ch),
                   anchor: .center)
        }
        var occupied = Set<DungeonLayout.Cell>(map.droids.values)
        for r in 0..<map.rows {
            for c in 0..<map.cols {
                let cell = map.cells[r][c]
                guard cell != " ", !occupied.contains(DungeonLayout.Cell(col: c, row: r)) else { continue }
                stamp(cell, color(for: cell), key: "m\(cell)", col: c, row: r)
            }
        }
        occupied.removeAll()
        for (i, cell) in map.droids {
            let d = droids[i]
            stamp(DungeonLayout.glyph(d.status), DS.status(d.status), key: "d\(d.status.rawValue)", col: cell.col, row: cell.row)
            if d.id == hovered {
                let rect = CGRect(x: origin.x + CGFloat(cell.col) * cw - 2, y: origin.y + CGFloat(cell.row) * ch,
                                  width: cw + 4, height: ch)
                g.stroke(Path(roundedRect: rect, cornerRadius: 2), with: .color(DS.text), lineWidth: 1.5)
            }
        }
    }
}

#Preview("Dungeon · strip") { DungeonView(ctx: .demo(.strip)) }
#Preview("Dungeon · column") { DungeonView(ctx: .demo(.column)) }
#Preview("Dungeon · compact") { DungeonView(ctx: .demo(.compact)) }
#Preview("Dungeon · regular") { DungeonView(ctx: .demo(.regular)) }
#Preview("Dungeon · large") { DungeonView(ctx: .demo(.large)) }
#Preview("Dungeon · 60") { DungeonView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))) }
#Preview("Dungeon · empty") { DungeonView(ctx: .demo(.regular, droids: [])) }
