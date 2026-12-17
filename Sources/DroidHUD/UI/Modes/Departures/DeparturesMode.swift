import DroidHUDCore
import SwiftUI

/// An airport split-flap departures board.
///
/// What it encodes, and nothing else:
/// - Position: a flight's section is its state, in the order GATE CALL (needs you), IN FLIGHT (working),
///   DELAYED (working but quiet for ten minutes), CANCELLED (error). Gate calls are pinned to the top of
///   every page. Parked (idle) and landed (done) droids are a count on one quiet line, never rows.
/// - Text: the destination is the droid's title, with a prefix the fleet shares stripped. The gate, when the
///   board is wide enough, is the workstream. The right-hand time is how long the droid has been in its state.
/// - Colour: orange only for gate calls; the dot is the droid's state colour; delayed flights are dimmed.
/// - Motion: a cell flips only when its text changes. The board pages every ten seconds only when the
///   flights don't fit on one page; otherwise it is still.
enum DeparturesMode {
    static let descriptor = ModeDescriptor(
        id: "departures", name: "Departures",
        blurb: "A split-flap departures board. Every droid is a flight; gate calls need you.",
        symbol: "airplane.departure", category: .game,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(DeparturesView(ctx: $0)) })
}

// MARK: - Geometry

/// Cell sizes for a board of a given width. A cell's width includes the 1pt gap to its neighbour.
struct DeparturesMetrics {
    let font: CGFloat
    let cellW: CGFloat
    let cellH: CGFloat
    let lineGap: CGFloat

    var pitch: CGFloat { cellH + lineGap }

    static func of(width: CGFloat, strip: Bool) -> DeparturesMetrics {
        if strip { return DeparturesMetrics(font: 13, cellW: 11, cellH: 22, lineGap: 0) }
        if width < 380 { return DeparturesMetrics(font: 11, cellW: 9, cellH: 17, lineGap: 3) }
        if width < 700 { return DeparturesMetrics(font: 12, cellW: 10, cellH: 19, lineGap: 4) }
        return DeparturesMetrics(font: 13, cellW: 11, cellH: 21, lineGap: 5)
    }
}

/// Where the board's lines and columns sit inside the canvas.
struct DeparturesBoardGeometry {
    let metrics: DeparturesMetrics
    let size: CGSize
    let pad: CGFloat = 10
    let dotLane: CGFloat = 12
    let top: CGFloat = 6

    var charsX: CGFloat { pad + dotLane }
    var totalChars: Int { max(10, Int((size.width - charsX - pad + 1) / metrics.cellW)) }
    /// A gate (workstream) column only when the destination still gets a full line next to it.
    var gateWidth: Int { totalChars >= 60 ? 18 : 0 }
    var destinationWidth: Int { totalChars - DeparturesBoard.ageWidth - 1 - (gateWidth > 0 ? gateWidth + 1 : 0) }
    /// Narrow boards wrap a title onto a second line rather than cut it.
    var maxLines: Int { totalChars >= 60 ? 1 : 2 }
    var gateStart: Int { destinationWidth + 1 }
    var ageStart: Int { totalChars - DeparturesBoard.ageWidth }
    var lineCapacity: Int { max(2, Int((size.height - top) / metrics.pitch)) }

    func lineY(_ i: Int) -> CGFloat { top + CGFloat(i) * metrics.pitch }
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
    /// Wall-clock moment `ctx.now` was last refreshed, so ages keep counting between data updates.
    @State private var wallAnchor = Date()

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
        .onChange(of: ctx.now) { _, _ in wallAnchor = Date() }
    }

    static func input(_ d: ModeDroid) -> DepartureInput {
        DepartureInput(id: d.id, title: d.title, status: DepartureStatus(rawValue: d.status.rawValue) ?? .idle,
                       workstream: d.workstream, startedAt: d.startedAt, lastActivity: d.lastActivity)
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
        let headerH: CGFloat = ctx.size.width < 380 ? 28 : 32
        let canvasSize = CGSize(width: ctx.size.width, height: max(0, ctx.size.height - headerH - DS.hairline))
        let metrics = DeparturesMetrics.of(width: ctx.size.width, strip: false)
        let geo = DeparturesBoardGeometry(metrics: metrics, size: canvasSize)
        let model = DeparturesBoard.model(inputs, now: DeparturesBoard.tick(ctx.now))
        let pages = DeparturesBoard.pages(model, capacity: geo.lineCapacity, destinationWidth: geo.destinationWidth,
                                          maxLines: geo.maxLines).count
        return VStack(spacing: 0) {
            DeparturesHeader(pages: pages)
                .frame(height: headerH)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            DeparturesCanvas(inputs: inputs, help: help, metrics: metrics, strip: false, dataNow: ctx.now, wallAnchor: wallAnchor,
                             reduceMotion: ctx.reduceMotion, memory: memory, revision: revision,
                             hoverID: $hoverID, open: ctx.open)
                .frame(width: canvasSize.width, height: canvasSize.height)
        }
    }

    // MARK: Strip

    private func strip(_ inputs: [DepartureInput], help: [String: String]) -> some View {
        let showPanel = ctx.size.width >= 560
        let panelW: CGFloat = 132
        let canvasW = max(0, ctx.size.width - (showPanel ? panelW + DS.hairline : 0))
        let metrics = DeparturesMetrics.of(width: canvasW, strip: true)
        let geo = DeparturesStripGeometry(metrics: metrics, size: CGSize(width: canvasW, height: ctx.size.height))
        let model = DeparturesBoard.model(inputs, now: DeparturesBoard.tick(ctx.now))
        let pages = DeparturesBoard.pageCount(items: model.rowCount, perPage: geo.layout.perPage)
        return HStack(spacing: 0) {
            if showPanel {
                DeparturesStripPanel(gateCalls: model.gateCalls, pages: pages)
                    .frame(width: panelW)
                Rectangle().fill(palette.line).frame(width: DS.hairline)
            }
            DeparturesCanvas(inputs: inputs, help: help, metrics: metrics, strip: true, dataNow: ctx.now, wallAnchor: wallAnchor,
                             reduceMotion: ctx.reduceMotion, memory: memory, revision: revision,
                             hoverID: $hoverID, open: ctx.open)
                .frame(width: canvasW, height: ctx.size.height)
        }
    }
}

// MARK: - Schedule

/// Frames at 30 fps only while flaps move or just after a page flip; otherwise one frame per page period.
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
    /// The data's clock, which ages are measured against (fixed in demos, live otherwise).
    let dataNow: Date
    let wallAnchor: Date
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

    private func model(now: Date) -> DepartureBoardModel {
        let t = dataNow.addingTimeInterval(max(0, now.timeIntervalSince(wallAnchor)))
        return DeparturesBoard.model(inputs, now: DeparturesBoard.tick(t))
    }

    private func boardPage(_ geo: DeparturesBoardGeometry, now: Date) -> [DepartureLine] {
        let pages = DeparturesBoard.pages(model(now: now), capacity: geo.lineCapacity,
                                          destinationWidth: geo.destinationWidth, maxLines: geo.maxLines)
        return pages[DeparturesBoard.page(at: now, pages: pages.count)]
    }

    private func stripPage(_ layout: DepartureStripLayout, now: Date) -> [DepartureRow?] {
        let rows = model(now: now).allRows
        let pages = DeparturesBoard.pageCount(items: rows.count, perPage: layout.perPage)
        let page = DeparturesBoard.page(at: now, pages: pages)
        return (0..<layout.perPage).map { slot in
            let i = page * layout.perPage + slot
            return i < rows.count ? rows[i] : nil
        }
    }

    private func hit(_ p: CGPoint, size: CGSize) -> String? {
        let now = Date()
        if strip {
            let geo = DeparturesStripGeometry(metrics: metrics, size: size)
            guard p.y >= geo.top - 6, p.y <= geo.top + metrics.cellH + 8 else { return nil }
            let slots = stripPage(geo.layout, now: now)
            guard let i = DeparturesBoard.segmentIndex(atX: p.x, left: geo.pad, cell: metrics.cellW,
                                                       layout: geo.layout, count: slots.count) else { return nil }
            return slots[i]?.id
        }
        let geo = DeparturesBoardGeometry(metrics: metrics, size: size)
        guard p.y >= geo.top else { return nil }
        let lines = boardPage(geo, now: now)
        let i = Int((p.y - geo.top) / metrics.pitch)
        return i < lines.count ? lines[i].rowID : nil
    }

    // MARK: Board

    private func drawBoard(in gc: inout GraphicsContext, size: CGSize, now: Date) {
        let geo = DeparturesBoardGeometry(metrics: metrics, size: size)
        let lines = boardPage(geo, now: now)
        var glyphs = FlapGlyphCache(font: palette.mono(metrics.font))

        if inputs.isEmpty {
            gc.draw(Text("No scheduled departures").font(palette.sans(13)).foregroundColor(palette.faint),
                    at: CGPoint(x: geo.pad, y: geo.lineY(0) + metrics.cellH / 2), anchor: .leading)
            memory.retain([])
            return
        }

        // Hover highlights every line of the hovered flight.
        if let hoverID {
            let idx = lines.indices.filter { lines[$0].rowID == hoverID }
            if let a = idx.first, let b = idx.last {
                let r = CGRect(x: geo.pad - 4, y: geo.lineY(a) - metrics.lineGap / 2, width: size.width - geo.pad * 2 + 8,
                               height: CGFloat(b - a + 1) * metrics.pitch)
                gc.fill(Path(roundedRect: r, cornerRadius: DS.radius), with: .color(palette.hover))
            }
        }

        // Keys carry the board's shape, so a resize redraws settled instead of flipping every cell.
        let shape = "\(geo.totalChars)x\(geo.lineCapacity)"
        var keys = Set<String>()
        for (slot, line) in lines.enumerated() {
            let y = geo.lineY(slot)
            let mid = y + metrics.cellH / 2
            switch line {
            case let .heading(section, count, _):
                let color = section == .gateCall ? palette.accent : palette.text2
                let label = Text(section.title).font(palette.mono(10)).tracking(1.4).foregroundColor(color)
                    + Text("  \(count)").font(palette.mono(10)).foregroundColor(palette.faint)
                gc.draw(label, at: CGPoint(x: geo.pad, y: mid + 2), anchor: .leading)
            case let .rest(text):
                gc.draw(Text(text).font(palette.sans(12)).foregroundColor(palette.text2),
                        at: CGPoint(x: geo.pad, y: mid), anchor: .leading)
            case let .flight(row, text, part):
                let color = Self.destinationColor(row, palette)
                if part == 0 {
                    let d: CGFloat = 6
                    gc.fill(Path(ellipseIn: CGRect(x: geo.pad + 1, y: mid - d / 2, width: d, height: d)),
                            with: .color(Self.dotColor(row, palette)))
                }
                let destKey = "\(shape).\(slot).d"
                keys.insert(destKey)
                memory.set(destKey, DeparturesBoard.fit(text, geo.destinationWidth), now: now, animate: !reduceMotion)
                drawCells(memory.glyphs(destKey, now: now), in: &gc, x: geo.cellX(0), y: y,
                          tile: palette.surface, color: color, glyphs: &glyphs)
                if part == 0 {
                    if geo.gateWidth > 0 {
                        let gateKey = "\(shape).\(slot).g"
                        keys.insert(gateKey)
                        memory.set(gateKey, DeparturesBoard.fit(row.gate, geo.gateWidth), now: now, animate: !reduceMotion)
                        drawCells(memory.glyphs(gateKey, now: now), in: &gc, x: geo.cellX(geo.gateStart), y: y,
                                  tile: palette.surface, color: palette.text2, glyphs: &glyphs)
                    }
                    let ageKey = "\(shape).\(slot).a"
                    keys.insert(ageKey)
                    memory.set(ageKey, DeparturesBoard.fitRight(row.age, DeparturesBoard.ageWidth), now: now,
                               animate: !reduceMotion)
                    drawCells(memory.glyphs(ageKey, now: now), in: &gc, x: geo.cellX(geo.ageStart), y: y,
                              tile: palette.surface, color: Self.ageColor(row, palette), glyphs: &glyphs)
                }
            }
        }
        memory.retain(keys)
    }

    // MARK: Strip

    private func drawStrip(in gc: inout GraphicsContext, size: CGSize, now: Date) {
        let geo = DeparturesStripGeometry(metrics: metrics, size: size)
        let layout = geo.layout
        let m = model(now: now)
        var glyphs = FlapGlyphCache(font: palette.mono(metrics.font))
        if m.rowCount == 0 {
            let text = inputs.isEmpty ? "No scheduled departures" : (m.restLine ?? "")
            gc.draw(Text(text).font(palette.sans(13)).foregroundColor(palette.text2),
                    at: CGPoint(x: geo.pad, y: size.height / 2), anchor: .leading)
            memory.retain([])
            return
        }
        let slots = stripPage(layout, now: now)
        var keys = Set<String>()
        for (i, row) in slots.enumerated() {
            guard let row else { continue }
            let start = layout.segmentStart(i)
            let y = geo.top
            if row.id == hoverID {
                let r = CGRect(x: geo.cellX(start) - 4, y: y - 4,
                               width: CGFloat(layout.segmentWidth) * metrics.cellW + 7, height: metrics.cellH + 8)
                gc.fill(Path(roundedRect: r, cornerRadius: DS.radius), with: .color(palette.hover))
            }
            let parts: [(String, String, Int, Color)] = [
                ("s", DeparturesBoard.fit(row.section.title, layout.statusWidth), start, Self.statusColor(row, palette)),
                ("d", DeparturesBoard.fit(row.destination, layout.destinationWidth), start + layout.destinationStart,
                 Self.destinationColor(row, palette)),
                ("a", DeparturesBoard.fitRight(row.age, DeparturesBoard.ageWidth), start + layout.ageStart,
                 Self.ageColor(row, palette)),
            ]
            for (suffix, text, cell, color) in parts {
                let key = "s\(geo.totalChars).\(i).\(suffix)"
                keys.insert(key)
                memory.set(key, text, now: now, animate: !reduceMotion)
                drawCells(memory.glyphs(key, now: now), in: &gc, x: geo.cellX(cell), y: y,
                          tile: palette.surface, color: color, glyphs: &glyphs)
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

    // MARK: Colour

    static func dotColor(_ row: DepartureRow, _ p: DS.Palette) -> Color {
        switch row.section {
        case .gateCall: return p.accent
        case .inFlight: return p.status(.working)
        case .delayed: return p.text3
        case .cancelled: return p.status(.error)
        }
    }

    static func destinationColor(_ row: DepartureRow, _ p: DS.Palette) -> Color {
        row.section == .delayed ? p.text2 : p.text
    }

    static func statusColor(_ row: DepartureRow, _ p: DS.Palette) -> Color {
        switch row.section {
        case .gateCall: return p.accent
        case .cancelled: return p.status(.error)
        case .inFlight, .delayed: return p.text2
        }
    }

    static func ageColor(_ row: DepartureRow, _ p: DS.Palette) -> Color {
        row.section == .gateCall ? p.accent : p.text2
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
    let pages: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "airplane.departure").font(.system(size: 10)).foregroundStyle(palette.text2)
            Text("DEPARTURES").dsLabel(palette.text2, in: palette).lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            DeparturesClock(pages: pages, showPage: true)
        }
        .padding(.horizontal, 10)
    }
}

/// The station clock and, when the board pages, the page counter. Both change only on page boundaries.
struct DeparturesClock: View {
    @Environment(\.modePalette) private var palette
    let pages: Int
    let showPage: Bool

    var body: some View {
        TimelineView(.periodic(from: DeparturesBoard.tick(Date()), by: DeparturesBoard.pagePeriod)) { tl in
            HStack(spacing: 8) {
                if showPage && pages > 1 {
                    let page = DeparturesBoard.page(at: tl.date.addingTimeInterval(0.01), pages: pages)
                    Text("\(page + 1)/\(pages)").font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.faint)
                        .lineLimit(1)
                }
                Text(DeparturesBoard.clock(tl.date)).font(palette.mono(12)).monospacedDigit().foregroundStyle(palette.text)
                    .lineLimit(1)
            }
        }
    }
}

struct DeparturesStripPanel: View {
    @Environment(\.modePalette) private var palette
    let gateCalls: Int
    let pages: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "airplane.departure").font(.system(size: 10)).foregroundStyle(palette.text2)
                Text("DEPARTURES").dsLabel(palette.text2, in: palette).lineLimit(1)
            }
            HStack(spacing: 8) {
                DeparturesClock(pages: pages, showPage: false)
                if gateCalls > 0 {
                    Text("\(gateCalls) CALL\(gateCalls == 1 ? "" : "S")").dsLabel(palette.accent, in: palette)
                        .monospacedDigit().lineLimit(1).fixedSize()
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(palette.surface)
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
