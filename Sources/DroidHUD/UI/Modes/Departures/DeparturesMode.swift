import DroidHUDCore
import SwiftUI

/// An airport split-flap departures board. Every droid is a flight: its title is the destination,
/// its machine the gate, and its state the status column. Gate calls are droids waiting on you.
enum DeparturesMode {
    static let descriptor = ModeDescriptor(
        id: "departures", name: "Departures",
        blurb: "A split-flap departures board. Every droid is a flight; gate calls need you.",
        symbol: "airplane.departure", category: .game,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(DeparturesView(ctx: $0)) })
}

// MARK: - Geometry

/// Cell sizes for one size class. A cell's width includes the 1pt gap to its neighbour.
struct DeparturesMetrics {
    let font: CGFloat
    let cellW: CGFloat
    let cellH: CGFloat
    let rowGap: CGFloat

    var pitch: CGFloat { cellH + rowGap }

    static func of(_ size: HUDSizeClass) -> DeparturesMetrics {
        switch size {
        case .strip: return DeparturesMetrics(font: 13, cellW: 11, cellH: 22, rowGap: 0)
        case .column, .compact: return DeparturesMetrics(font: 10, cellW: 9, cellH: 16, rowGap: 3)
        case .regular: return DeparturesMetrics(font: 11, cellW: 10, cellH: 18, rowGap: 4)
        case .large: return DeparturesMetrics(font: 13, cellW: 11, cellH: 21, rowGap: 5)
        }
    }
}

/// Where the board's rows and columns sit inside the canvas.
struct DeparturesBoardGeometry {
    let metrics: DeparturesMetrics
    let size: CGSize
    let pad: CGFloat = 8
    let dotLane: CGFloat = 12
    let headingsH: CGFloat = 20

    var charsX: CGFloat { pad + dotLane }
    var rowsTop: CGFloat { headingsH + 2 }
    var totalChars: Int { max(6, Int((size.width - charsX - pad + 1) / metrics.cellW)) }
    var columns: [DepartureColumnSpec] { DeparturesBoard.columns(totalChars: totalChars) }
    var rowsPerPage: Int { max(1, Int((size.height - rowsTop - 2) / metrics.pitch)) }

    func rowY(_ slot: Int) -> CGFloat { rowsTop + CGFloat(slot) * metrics.pitch }
    func cellX(_ cell: Int) -> CGFloat { charsX + CGFloat(cell) * metrics.cellW }
}

/// Where the strip's single flap row sits.
struct DeparturesStripGeometry {
    let metrics: DeparturesMetrics
    let size: CGSize
    let pad: CGFloat = 10

    var totalChars: Int { max(8, Int((size.width - pad * 2 + 1) / metrics.cellW)) }
    var layout: DepartureStripLayout { DeparturesBoard.strip(totalChars: totalChars) }
    var top: CGFloat { (size.height - metrics.cellH) / 2 - 2 }
    func cellX(_ cell: Int) -> CGFloat { pad + CGFloat(cell) * metrics.cellW }
}

// MARK: - Root view

struct DeparturesView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    @State private var memory = SplitFlapMemory()
    @State private var hoverID: String?

    private var metrics: DeparturesMetrics { DeparturesMetrics.of(ctx.sizeClass) }

    var body: some View {
        let inputs = ctx.droids.map(Self.input)
        let help = Dictionary(ctx.droids.map { ($0.id, Self.helpText($0)) }, uniquingKeysWith: { a, _ in a })
        Group {
            if ctx.sizeClass == .strip {
                strip(inputs, help: help)
            } else {
                board(inputs, help: help)
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(palette.bg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    static func input(_ d: ModeDroid) -> DepartureInput {
        DepartureInput(id: d.id, title: d.title, status: DepartureStatus(rawValue: d.status.rawValue) ?? .idle,
                       machine: d.machine, startedAt: d.startedAt, lastActivity: d.lastActivity,
                       progress: d.progress)
    }

    static func helpText(_ d: ModeDroid) -> String {
        var parts = [d.title, d.status.label]
        if let w = d.workstream { parts.append(w) }
        if let m = d.machine { parts.append(m) }
        return parts.joined(separator: " · ")
    }

    private var accessibilitySummary: String {
        if ctx.droids.isEmpty { return "Departures board, no flights" }
        let list = ctx.droids.prefix(20).map { "\($0.title), \($0.status.label)" }.joined(separator: "; ")
        return "Departures board, \(ctx.droids.count) flights: \(list)"
    }

    private var revision: Int {
        var h = Hasher()
        for d in ctx.droids { h.combine(d.id); h.combine(d.status); h.combine(d.title) }
        h.combine(ctx.size.width); h.combine(ctx.size.height)
        return h.finalize()
    }

    // MARK: Board

    private func board(_ inputs: [DepartureInput], help: [String: String]) -> some View {
        let headerH: CGFloat = ctx.sizeClass == .column || ctx.sizeClass == .compact ? 26 : 30
        let canvasSize = CGSize(width: ctx.size.width, height: max(0, ctx.size.height - headerH - DS.hairline))
        let geo = DeparturesBoardGeometry(metrics: metrics, size: canvasSize)
        let pages = DeparturesBoard.pageCount(items: inputs.count, perPage: geo.rowsPerPage)
        let waiting = inputs.filter { $0.status == .waiting }.count
        return VStack(spacing: 0) {
            DeparturesHeader(flights: inputs.count, gateCalls: waiting, pages: pages,
                             narrow: ctx.size.width < 300)
                .frame(height: headerH)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            DeparturesCanvas(inputs: inputs, help: help, metrics: metrics, strip: false,
                             reduceMotion: ctx.reduceMotion, memory: memory, revision: revision,
                             hoverID: $hoverID, open: ctx.open)
                .frame(width: canvasSize.width, height: canvasSize.height)
        }
    }

    // MARK: Strip

    private func strip(_ inputs: [DepartureInput], help: [String: String]) -> some View {
        let showPanel = ctx.size.width >= 560
        let panelW: CGFloat = ctx.size.height >= 84 ? 150 : 132
        let canvasW = max(0, ctx.size.width - (showPanel ? panelW + DS.hairline : 0))
        let geo = DeparturesStripGeometry(metrics: metrics, size: CGSize(width: canvasW, height: ctx.size.height))
        let pages = DeparturesBoard.pageCount(items: inputs.count, perPage: geo.layout.perPage)
        let waiting = inputs.filter { $0.status == .waiting }.count
        return HStack(spacing: 0) {
            if showPanel {
                DeparturesStripPanel(flights: inputs.count, gateCalls: waiting, pages: pages,
                                     tall: ctx.size.height >= 84)
                    .frame(width: panelW)
                Rectangle().fill(palette.line).frame(width: DS.hairline)
            }
            DeparturesCanvas(inputs: inputs, help: help, metrics: metrics, strip: true,
                             reduceMotion: ctx.reduceMotion, memory: memory, revision: revision,
                             hoverID: $hoverID, open: ctx.open)
                .frame(width: canvasW, height: ctx.size.height)
        }
    }
}

// MARK: - Schedule

/// Frames at 30 fps only while flaps move or just after a page flip; otherwise one frame per page.
struct DeparturesSchedule: TimelineSchedule {
    let memory: SplitFlapMemory
    let reduceMotion: Bool
    /// Changes whenever the board's data does, so SwiftUI restarts the schedule and the flip is drawn.
    let revision: Int

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var t = start
        var first = true
        let memory = memory
        let still = reduceMotion || mode == .lowFrequency
        // The flaps for new data are only set while drawing, after this schedule has already looked
        // at busyUntil, so the first moments after a (re)start are always dense.
        let warmUntil = start.addingTimeInterval(SplitFlap.duration(from: "", to: String(repeating: "Z", count: 80)) + 0.2)
        return AnyIterator {
            if first { first = false; return t }
            if still {
                t = DeparturesBoard.tick(t).addingTimeInterval(DeparturesBoard.pagePeriod)
            } else if t < warmUntil {
                t = t.addingTimeInterval(1.0 / 30)
            } else {
                t = DeparturesBoard.nextFrame(after: t, busyUntil: memory.busyUntil)
            }
            return t
        }
    }
}

// MARK: - Canvas

/// The flap grid for both the board and the strip, drawn in one Canvas.
struct DeparturesCanvas: View {
    @Environment(\.modePalette) private var palette
    let inputs: [DepartureInput]
    let help: [String: String]
    let metrics: DeparturesMetrics
    let strip: Bool
    let reduceMotion: Bool
    let memory: SplitFlapMemory
    let revision: Int
    @Binding var hoverID: String?
    let open: (String) -> Void

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            TimelineView(DeparturesSchedule(memory: memory, reduceMotion: reduceMotion, revision: revision)) { tl in
                let frame = tl.date
                Canvas { gc, sz in
                    // A data change redraws with the last scheduled date, which can be seconds old.
                    let now = max(frame, Date())
                    if strip { drawStrip(in: &gc, size: sz, now: now) } else { drawBoard(in: &gc, size: sz, now: now) }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hoverID = hit(p, size: size)
                case .ended: hoverID = nil
                }
            }
            .onTapGesture(count: 1, coordinateSpace: .local) { p in
                if let id = hit(p, size: size) { open(id) }
            }
            .help(hoverID.flatMap { help[$0] } ?? "")
        }
    }

    // MARK: Page contents

    private func rows(now: Date) -> [DepartureRow] {
        DeparturesBoard.rows(inputs, now: DeparturesBoard.tick(now))
    }

    private func pageRows(_ rows: [DepartureRow], perPage: Int, now: Date) -> [DepartureRow?] {
        let pages = DeparturesBoard.pageCount(items: rows.count, perPage: perPage)
        let page = DeparturesBoard.page(at: now, pages: pages)
        let filled = DeparturesBoard.balancedPerPage(items: rows.count, capacity: perPage)
        return (0..<perPage).map { slot in
            let i = page * filled + slot
            return slot < filled && i < rows.count ? rows[i] : nil
        }
    }

    private func hit(_ p: CGPoint, size: CGSize) -> String? {
        let now = Date()
        let all = rows(now: now)
        if strip {
            let geo = DeparturesStripGeometry(metrics: metrics, size: size)
            let layout = geo.layout
            guard p.y >= geo.top - 6, p.y <= geo.top + metrics.cellH + 8 else { return nil }
            let slots = pageRows(all, perPage: layout.perPage, now: now)
            guard let i = DeparturesBoard.segmentIndex(atX: p.x, left: geo.pad, cell: metrics.cellW,
                                                       layout: layout, count: slots.count) else { return nil }
            return slots[i]?.id
        }
        let geo = DeparturesBoardGeometry(metrics: metrics, size: size)
        let slots = pageRows(all, perPage: geo.rowsPerPage, now: now)
        guard let i = DeparturesBoard.rowIndex(atY: p.y, top: geo.rowsTop, rowHeight: metrics.pitch,
                                               count: slots.count) else { return nil }
        return slots[i]?.id
    }

    // MARK: Board

    private func drawBoard(in gc: inout GraphicsContext, size: CGSize, now: Date) {
        let geo = DeparturesBoardGeometry(metrics: metrics, size: size)
        let columns = geo.columns
        let all = rows(now: now)
        let slots = pageRows(all, perPage: geo.rowsPerPage, now: now)
        let phase = Int((now.timeIntervalSince1970 / DeparturesBoard.pagePeriod).rounded(.down))
        var glyphs = FlapGlyphCache(font: palette.mono(metrics.font))

        for col in columns {
            let label = Self.heading(col)
            let headingFont = palette.mono(9)
            let x = geo.cellX(col.start)
            gc.draw(Text(label).font(headingFont).tracking(1.2).foregroundColor(palette.faint),
                    at: CGPoint(x: x + 1, y: geo.headingsH / 2 + 1), anchor: .leading)
        }

        if all.isEmpty {
            let y = geo.rowY(0)
            gc.draw(Text("NO SCHEDULED DEPARTURES").font(palette.mono(10)).tracking(1.4).foregroundColor(palette.faint),
                    at: CGPoint(x: geo.charsX, y: y + metrics.cellH / 2), anchor: .leading)
        }

        var keys = Set<String>()
        for (slot, row) in slots.enumerated() {
            let y = geo.rowY(slot)
            if let row, row.id == hoverID {
                let r = CGRect(x: geo.pad - 4, y: y - metrics.rowGap / 2, width: size.width - geo.pad * 2 + 8,
                               height: metrics.pitch)
                gc.fill(Path(roundedRect: r, cornerRadius: DS.radius), with: .color(palette.hover))
            }
            if let row {
                let d: CGFloat = 6
                gc.fill(Path(ellipseIn: CGRect(x: geo.pad + 1, y: y + metrics.cellH / 2 - d / 2, width: d, height: d)),
                        with: .color(palette.status(ModeStatus(rawValue: row.status.rawValue) ?? .idle)))
            }
            if all.isEmpty && slot == 0 { continue }
            for col in columns {
                let key = "b\(slot).\(col.column.rawValue)"
                keys.insert(key)
                let text = row.map { Self.text(for: col, row: $0, phase: phase) }
                    ?? String(repeating: " ", count: col.width)
                memory.set(key, text, now: now, animate: !reduceMotion)
                let color = row.map { Self.color(for: col.column, row: $0, palette) } ?? palette.text
                let tile = row == nil ? palette.sunken : palette.surface
                drawCells(memory.glyphs(key, now: now), in: &gc, x: geo.cellX(col.start), y: y,
                          tile: tile, color: color, glyphs: &glyphs)
            }
        }
        memory.retain(keys)
    }

    // MARK: Strip

    private func drawStrip(in gc: inout GraphicsContext, size: CGSize, now: Date) {
        let geo = DeparturesStripGeometry(metrics: metrics, size: size)
        let layout = geo.layout
        let all = rows(now: now)
        var glyphs = FlapGlyphCache(font: palette.mono(metrics.font))
        if all.isEmpty {
            gc.draw(Text("NO SCHEDULED DEPARTURES").font(palette.mono(10)).tracking(1.4).foregroundColor(palette.faint),
                    at: CGPoint(x: geo.pad, y: size.height / 2), anchor: .leading)
            return
        }
        let slots = pageRows(all, perPage: layout.perPage, now: now)
        let phase = Int((now.timeIntervalSince1970 / DeparturesBoard.pagePeriod).rounded(.down))
        var keys = Set<String>()
        for (i, row) in slots.enumerated() {
            let start = layout.segmentStart(i)
            let y = geo.top
            if let row, row.id == hoverID {
                let r = CGRect(x: geo.cellX(start) - 4, y: y - 4,
                               width: CGFloat(layout.segmentWidth) * metrics.cellW + 7, height: metrics.cellH + 10)
                gc.fill(Path(roundedRect: r, cornerRadius: DS.radius), with: .color(palette.hover))
            }
            if layout.showTime {
                let timeKey = "s\(i).t"
                keys.insert(timeKey)
                let time = row.map { DeparturesBoard.fit($0.time, 5) } ?? String(repeating: " ", count: 5)
                memory.set(timeKey, time, now: now, animate: !reduceMotion)
                drawCells(memory.glyphs(timeKey, now: now), in: &gc, x: geo.cellX(start), y: y,
                          tile: row == nil ? palette.sunken : palette.surface, color: palette.text2, glyphs: &glyphs)
            }
            let destKey = "s\(i).d"
            keys.insert(destKey)
            let dest = row.map { DeparturesBoard.fit($0.destination, layout.destinationWidth) }
                ?? String(repeating: " ", count: layout.destinationWidth)
            memory.set(destKey, dest, now: now, animate: !reduceMotion)
            let destColor = row.map { $0.status == .done ? palette.text2 : palette.text } ?? palette.text
            drawCells(memory.glyphs(destKey, now: now), in: &gc, x: geo.cellX(start + layout.destinationStart), y: y,
                      tile: row == nil ? palette.sunken : palette.surface, color: destColor, glyphs: &glyphs)

            let statusKey = "s\(i).s"
            keys.insert(statusKey)
            let status = row.map { DeparturesBoard.fit($0.statusText(width: layout.statusWidth, phase: phase), layout.statusWidth) }
                ?? String(repeating: " ", count: layout.statusWidth)
            memory.set(statusKey, status, now: now, animate: !reduceMotion)
            let statusX = geo.cellX(start + layout.statusStart)
            let statusColor = row.map { Self.color(for: .status, row: $0, palette) } ?? palette.text
            drawCells(memory.glyphs(statusKey, now: now), in: &gc, x: statusX, y: y,
                      tile: row == nil ? palette.sunken : palette.surface, color: statusColor, glyphs: &glyphs)
            if let row {
                let bar = CGRect(x: statusX, y: y + metrics.cellH + 2,
                                 width: CGFloat(layout.statusWidth) * metrics.cellW - 1, height: 2)
                gc.fill(Path(bar), with: .color(palette.status(ModeStatus(rawValue: row.status.rawValue) ?? .idle)))
            }
        }
        memory.retain(keys)
    }

    // MARK: Cells

    private func drawCells(_ cells: [FlapGlyph], in gc: inout GraphicsContext, x: CGFloat, y: CGFloat,
                           tile: Color, color: Color, glyphs: inout FlapGlyphCache) {
        let w = metrics.cellW - 1
        let h = metrics.cellH
        for (i, g) in cells.enumerated() {
            let rect = CGRect(x: x + CGFloat(i) * metrics.cellW, y: y, width: w, height: h)
            FlapCell.draw(g, in: &gc, rect: rect, tile: tile, color: color, palette: palette, glyphs: &glyphs)
        }
    }

    // MARK: Text and colour

    static func heading(_ col: DepartureColumnSpec) -> String {
        let long = col.column.heading
        let roomy = CGFloat(col.width) * 9 >= CGFloat(long.count) * 6.6
        if roomy { return long }
        switch col.column {
        case .time: return "TIME"
        case .flight: return "FLT"
        case .destination: return "DEST"
        case .gate: return "GATE"
        case .status: return "STAT"
        case .remark: return "INFO"
        }
    }

    static func text(for col: DepartureColumnSpec, row: DepartureRow, phase: Int) -> String {
        switch col.column {
        case .time: return DeparturesBoard.fit(row.time, col.width)
        case .flight: return DeparturesBoard.fit(row.flight, col.width)
        case .destination: return DeparturesBoard.fit(row.destination, col.width)
        case .gate: return DeparturesBoard.fit(row.gate, col.width)
        case .status: return DeparturesBoard.fit(row.statusText(width: col.width, phase: phase), col.width)
        case .remark: return DeparturesBoard.fitRight(row.remark, col.width)
        }
    }

    static func color(for column: DepartureColumn, row: DepartureRow, _ palette: DS.Palette) -> Color {
        if column == .status && row.status == .waiting { return palette.accent }
        if row.status == .done { return palette.text2 }
        switch column {
        case .time, .flight, .gate, .remark: return palette.text2
        case .destination, .status: return palette.text
        }
    }
}

// MARK: - Flap cell

/// Resolved glyphs, reused across every cell drawn in one frame.
struct FlapGlyphCache {
    let font: Font
    private var cache: [String: GraphicsContext.ResolvedText] = [:]

    init(font: Font) { self.font = font }

    mutating func get(_ ch: Character, color: Color, in gc: GraphicsContext) -> GraphicsContext.ResolvedText {
        let key = "\(color.description)|\(ch)"
        if let r = cache[key] { return r }
        let r = gc.resolve(Text(String(ch)).font(font).foregroundColor(color))
        cache[key] = r
        return r
    }
}

/// One split-flap unit: a flat tile split by a hairline, with the falling half drawn squashed while it turns.
enum FlapCell {
    static func draw(_ g: FlapGlyph, in gc: inout GraphicsContext, rect: CGRect, tile: Color, color: Color,
                     palette: DS.Palette, glyphs: inout FlapGlyphCache) {
        gc.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(tile))
        let mid = rect.midY
        let top = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: mid - rect.minY)
        let bottom = CGRect(x: rect.minX, y: mid, width: rect.width, height: rect.maxY - mid)
        if !g.isMoving {
            glyph(g.current, in: gc, rect: rect, color: color, clip: nil, scaleY: 1, glyphs: &glyphs)
        } else {
            // The board behind the flap already shows the next top half and the current bottom half.
            glyph(g.next, in: gc, rect: rect, color: color, clip: top, scaleY: 1, glyphs: &glyphs)
            glyph(g.current, in: gc, rect: rect, color: color, clip: bottom, scaleY: 1, glyphs: &glyphs)
            if g.phase < 0.5 {
                let s = CGFloat(1 - g.phase * 2)
                let flap = CGRect(x: top.minX, y: mid - top.height * s, width: top.width, height: top.height * s)
                gc.fill(Path(flap), with: .color(palette.hover))
                glyph(g.current, in: gc, rect: rect, color: color, clip: flap, scaleY: s, glyphs: &glyphs)
            } else {
                let s = CGFloat(g.phase * 2 - 1)
                let flap = CGRect(x: bottom.minX, y: mid, width: bottom.width, height: bottom.height * s)
                gc.fill(Path(flap), with: .color(palette.hover))
                glyph(g.next, in: gc, rect: rect, color: color, clip: flap, scaleY: s, glyphs: &glyphs)
            }
        }
        gc.fill(Path(CGRect(x: rect.minX, y: mid - 0.5, width: rect.width, height: 1)), with: .color(palette.bg))
    }

    private static func glyph(_ ch: Character, in gc: GraphicsContext, rect: CGRect, color: Color,
                              clip: CGRect?, scaleY: CGFloat, glyphs: inout FlapGlyphCache) {
        guard ch != " ", scaleY > 0.01 else { return }
        var layer = gc
        if let clip { layer.clip(to: Path(clip)) }
        if scaleY < 1 {
            layer.translateBy(x: 0, y: rect.midY)
            layer.scaleBy(x: 1, y: scaleY)
            layer.translateBy(x: 0, y: -rect.midY)
        }
        let resolved = glyphs.get(ch, color: color, in: gc)
        layer.draw(resolved, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
    }
}

// MARK: - Header and panel

struct DeparturesHeader: View {
    @Environment(\.modePalette) private var palette
    let flights: Int
    let gateCalls: Int
    let pages: Int
    let narrow: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "airplane.departure").font(.system(size: 10)).foregroundStyle(palette.text2)
            Text("DEPARTURES").dsLabel(palette.text2, in: palette).lineLimit(1).truncationMode(.tail)
            if gateCalls > 0 {
                Text(narrow ? "\(gateCalls) CALL" : "\(gateCalls) GATE CALL\(gateCalls == 1 ? "" : "S")")
                    .dsLabel(palette.accent, size: 9, in: palette).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 4)
            DeparturesClock(pages: pages, showPage: true)
        }
        .padding(.horizontal, 8)
    }
}

/// The station clock and page counter. Both change only on page boundaries.
struct DeparturesClock: View {
    @Environment(\.modePalette) private var palette
    let pages: Int
    let showPage: Bool

    var body: some View {
        TimelineView(.periodic(from: DeparturesBoard.tick(Date()), by: DeparturesBoard.pagePeriod)) { tl in
            HStack(spacing: 8) {
                if showPage && pages > 1 {
                    let page = DeparturesBoard.page(at: tl.date.addingTimeInterval(0.01), pages: pages)
                    Text("\(page + 1)/\(pages)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                        .lineLimit(1)
                }
                Text(DeparturesBoard.clock(tl.date)).font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text)
                    .lineLimit(1)
            }
        }
    }
}

struct DeparturesStripPanel: View {
    @Environment(\.modePalette) private var palette
    let flights: Int
    let gateCalls: Int
    let pages: Int
    let tall: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: tall ? 4 : 2) {
            HStack(spacing: 6) {
                Image(systemName: "airplane.departure").font(.system(size: 9)).foregroundStyle(palette.text2)
                Text("DEPARTURES").dsLabel(palette.text2, size: 9, in: palette).lineLimit(1)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    DeparturesClock(pages: pages, showPage: true)
                    countLabel
                }
                HStack(spacing: 8) {
                    DeparturesClock(pages: pages, showPage: false)
                    countLabel
                }
                VStack(alignment: .leading, spacing: 2) {
                    DeparturesClock(pages: pages, showPage: false)
                    countLabel
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(palette.surface)
    }

    @ViewBuilder private var countLabel: some View {
        if gateCalls > 0 {
            Text("\(gateCalls) CALL").dsLabel(palette.accent, size: 9, in: palette).monospacedDigit().lineLimit(1).fixedSize()
        } else {
            Text("\(flights) FLT").dsLabel(palette.faint, size: 9, in: palette).monospacedDigit().lineLimit(1).fixedSize()
        }
    }
}

// MARK: - Previews

private func departuresPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return DeparturesView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { departuresPreview(.strip) }
#Preview("Column") { departuresPreview(.column, count: 60) }
#Preview("Compact") { departuresPreview(.compact) }
#Preview("Regular") { departuresPreview(.regular) }
#Preview("Large") { departuresPreview(.large, count: 60) }
#Preview("Empty") { departuresPreview(.regular, count: 0) }
