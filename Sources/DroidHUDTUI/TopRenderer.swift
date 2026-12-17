import DroidHUDCore
import Foundation

/// Draws a `TopModel` into a screen buffer. Pure: the same model, size and time always give
/// the same frame, which is what the layout and rendering tests rely on.
public struct TopRenderer {
    public let model: TopModel
    public let width: Int
    public let height: Int
    public let now: Date
    let p: TUIPalette
    let mono: Bool

    public init(model: TopModel, width: Int, height: Int, now: Date = Date()) {
        self.model = model; self.width = width; self.height = height; self.now = now
        p = model.palette
        mono = model.colorMode == .none
    }

    // MARK: Styles

    func ink(_ fg: RGB, _ bg: RGB? = nil, bold: Bool = false) -> CellStyle {
        CellStyle(fg: mono ? nil : fg, bg: mono ? nil : (bg ?? p.panel), bold: bold)
    }
    var text: CellStyle { ink(p.text) }
    var dim: CellStyle { var s = ink(p.dim); s.dim = true; return s }
    var accent: CellStyle { ink(p.accent, bold: true) }
    func selected(_ s: CellStyle) -> CellStyle {
        var s = s
        if mono { s.reverse = true } else { s.bg = p.selection }
        return s
    }
    func onBackground(_ s: CellStyle) -> CellStyle { var s = s; if !mono { s.bg = p.background }; return s }

    func stateStyle(_ state: DroidState, bold: Bool = false) -> CellStyle { ink(p.color(for: state), bold: bold) }

    // MARK: Frame

    public func render() -> ScreenBuffer {
        var buf = ScreenBuffer(width: width, height: height, fill: mono ? .plain : CellStyle(fg: p.text, bg: p.background))
        let queue = model.needsQueue(now: now)
        let layout = TopLayout.compute(width: width, height: height, needsCount: queue.count,
                                       workstreamCount: model.snapshot.workstreams.count, zoomed: model.zoomed ? model.focus : nil)
        if layout.size == .tiny {
            buf.put("Droid HUD needs at least \(TopLayout.minWidth)×\(TopLayout.minHeight).", x: 0, y: 0, style: onBackground(text))
            buf.put("Now \(width)×\(height). q quits.", x: 0, y: 1, style: onBackground(dim))
            return buf
        }
        drawHeader(&buf, layout.header)
        if let r = layout.sparkStrip { drawSparkStrip(&buf, r) }
        for (pane, rect) in layout.panes {
            switch pane {
            case .needs: drawNeeds(&buf, rect, queue)
            case .droids: drawDroids(&buf, rect)
            case .workstreams: drawWorkstreams(&buf, rect)
            case .events: drawEvents(&buf, rect)
            }
        }
        if let r = layout.activity { drawActivity(&buf, r) }
        if let r = layout.credits { drawCredits(&buf, r) }
        if let r = layout.detail { drawDetail(&buf, r) }
        drawFooter(&buf, layout.footer)
        drawToast(&buf, layout)
        drawModal(&buf)
        return buf
    }

    /// Draws a pane frame, fills it, and returns the inside.
    @discardableResult
    func panel(_ buf: inout ScreenBuffer, _ r: Rect, title: String, count: Int? = nil, focused: Bool = false, right: [Span] = [],
               titleColor: RGB? = nil) -> Rect {
        guard r.width >= 4, r.height >= 2 else { return Rect(x: r.x, y: r.y, width: 0, height: 0) }
        buf.fill(r, style: ink(p.text))
        let border = ink(focused ? p.borderFocus : p.border, bold: focused)
        var t = [Span(title, ink(titleColor ?? (focused ? p.accent : p.text), bold: true))]
        if let count { t.append(Span(" \(count)", ink(p.dim))) }
        buf.box(r, border: border, title: t, right: right)
        return r.inset(dx: 2, dy: 1)
    }

    // MARK: Header

    func drawHeader(_ buf: inout ScreenBuffer, _ r: Rect) {
        let bg = mono ? nil : p.background
        func s(_ c: RGB, bold: Bool = false) -> CellStyle { CellStyle(fg: mono ? nil : c, bg: bg, bold: bold) }
        let snap = model.snapshot
        let stalled = snap.sessions.filter { $0.isStalled(now: now, after: model.stallAfter) }.count
        let credits = snap.sessions.compactMap(\.credits).reduce(0, +)
        let brand = Span(" ◢◤ DROID HUD ", CellStyle(fg: mono ? nil : p.background, bg: mono ? nil : p.accent, bold: true, reverse: mono))
        // Chips in display order with a priority (lower survives longer); whole chips drop on narrow terminals.
        var chips: [(span: Span, priority: Int)] = []
        let needs = snap.count(.needsInput)
        let pulse = Int(now.timeIntervalSinceReferenceDate * 2) % 2 == 0
        if needs > 0 { chips.append((Span("\(pulse ? "◆" : "◇") \(needs) need\(needs == 1 ? "s" : "") you  ", s(p.needs, bold: true)), 0)) }
        chips.append((Span("● \(snap.count(.running)) running  ", s(p.running)), 1))
        if stalled > 0 { chips.append((Span("◷ \(stalled) quiet  ", s(p.danger)), 2)) }
        if snap.count(.queued) > 0 { chips.append((Span("◌ \(snap.count(.queued)) queued  ", s(p.queued)), 5)) }
        chips.append((Span("○ \(snap.count(.idle)) idle  ", s(p.dim)), 6))
        if !snap.workstreams.isEmpty { chips.append((Span("▣ \(snap.workstreams.count) workstreams  ", s(p.dim)), 7)) }
        chips.append((Span("◈ \(HUDFormat.credits(credits))  ", s(p.text)), 3))
        if let burn = model.history.creditBurnPerHour(window: 600, now: now), burn > 0 {
            chips.append((Span("▲ \(HUDFormat.compact(burn))/h  ", s(p.dim)), 4))
        }

        let clock = Self.clockFormatter.string(from: now)
        var right: [Span] = []
        if model.paused { right.append(Span("❚❚ PAUSED  ", s(p.needs, bold: true))) }
        switch model.connection {
        case .demo: right.append(Span("◆ DEMO", s(p.accent, bold: true)))
        case .live: right.append(Span("● LIVE", s(p.running, bold: true)))
        case .connecting: right.append(Span("◌ connecting", s(p.dim)))
        case .degraded: right.append(Span("◐ degraded", s(p.needs, bold: true)))
        case .offline: right.append(Span("○ offline", s(p.danger, bold: true)))
        case .unauthorized, .noKey: right.append(Span("✗ key problem", s(p.danger, bold: true)))
        }
        if let u = model.lastUpdated, model.hasData { right.append(Span(" " + HUDFormat.shortAge(now.timeIntervalSince(u)), s(p.dim))) }
        right.append(Span("  " + clock + " ", s(p.text, bold: true)))
        let rw = right.width
        let room = r.width - rw - 1 - TextWidth.of(brand.text) - 2
        while chips.reduce(0, { $0 + TextWidth.of($1.span.text) }) > room, let drop = chips.indices.max(by: { chips[$0].priority < chips[$1].priority }) {
            chips.remove(at: drop)
        }
        let spans = [brand, Span("  ", s(p.text))] + chips.map(\.span)
        buf.put(spans, x: r.x, y: r.y, maxWidth: max(0, r.width - rw - 1))
        buf.put(right, x: r.maxX - rw, y: r.y)
    }

    /// What the panes say before the first snapshot: the error once a refresh has failed.
    var loadingMessage: String {
        guard let err = model.lastError, !err.isEmpty else { return "Loading…" }
        return "Can't load droids: \(err)"
    }
    var loadingStyle: CellStyle { model.lastError == nil ? dim : ink(p.danger, bold: true) }

    static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func drawSparkStrip(_ buf: inout ScreenBuffer, _ r: Rect) {
        let bg = mono ? nil : p.background
        let label = " activity 10m "
        let w = max(0, r.width - TextWidth.of(label) - 24)
        let values = Widgets.series(model.history, count: w, window: 600, now: now) { Double($0.active) }
        var x = buf.put(label, x: r.x, y: r.y, style: CellStyle(fg: mono ? nil : p.dim, bg: bg))
        x = buf.put(Widgets.sparkline(values, width: w), x: x, y: r.y, style: CellStyle(fg: mono ? nil : p.running, bg: bg))
        let needs = Widgets.series(model.history, count: 12, window: 600, now: now) { Double($0.needsInput) }
        buf.put("  needs ", x: x, y: r.y, style: CellStyle(fg: mono ? nil : p.dim, bg: bg))
        buf.put(Widgets.sparkline(needs, width: 12), x: x + 8, y: r.y, style: CellStyle(fg: mono ? nil : p.needs, bg: bg))
    }

    // MARK: Needs you

    func drawNeeds(_ buf: inout ScreenBuffer, _ r: Rect, _ queue: [DroidSession]) {
        let focused = model.focus == .needs
        buf.hits.append(HitRegion(rect: r, target: .pane(.needs)))
        let inner = panel(&buf, r, title: TopPane.needs.title, count: queue.count, focused: focused,
                          right: queue.isEmpty ? [] : [Span("n next · ⏎ answer", ink(p.dim))],
                          titleColor: queue.isEmpty ? nil : p.needs)
        guard inner.height > 0 else { return }
        if queue.isEmpty {
            let hidden = model.snapshot.needsInput.count
            if model.hasData && hidden > 0 {
                buf.put("\(hidden) waiting on you outside the filter. Esc clears it.", x: inner.x, y: inner.y, style: ink(p.needs, bold: true), maxWidth: inner.width)
                return
            }
            if !model.hasData {
                buf.put(loadingMessage, x: inner.x, y: inner.y, style: loadingStyle, maxWidth: inner.width)
                return
            }
            buf.put("✓ Nobody is waiting on you.", x: inner.x, y: inner.y, style: ink(p.running, bold: true))
            return
        }
        let perItem = inner.height >= queue.count * 2 || inner.height >= 4 ? 2 : 1
        let visible = max(1, inner.height / perItem)
        let selIndex = queue.firstIndex { $0.id == model.selection[.needs] }
        let offset = Widgets.scrollOffset(selected: selIndex, count: queue.count, visible: visible)
        let pulse = Int(now.timeIntervalSinceReferenceDate * 2) % 2 == 0
        for (i, s) in queue.enumerated().dropFirst(offset).prefix(visible) {
            let y = inner.y + (i - offset) * perItem
            let isSel = focused && i == selIndex
            let rowRect = Rect(x: inner.x - 1, y: y, width: inner.width + 2, height: perItem)
            buf.hits.append(HitRegion(rect: rowRect, target: .row(.needs, s.id)))
            if isSel { buf.fill(rowRect, style: selected(text)) }
            func st(_ c: CellStyle) -> CellStyle { isSel ? selected(c) : c }
            let kind = s.attention?.kind == .askUser || s.elicitations.first?.kind == .askUser ? "QUESTION" : "PERMISSION"
            let waited = s.waited(now: now).map { $0 < 60 ? "just asked" : "waiting " + HUDFormat.shortAge($0) } ?? ""
            let sending = model.inFlight.contains(s.id) ? "sending… " : ""
            let rightText = sending + waited
            let rightWidth = TextWidth.of(rightText) + TextWidth.of(kind) + 3
            var x = buf.put((pulse || isSel) ? "◆ " : "◇ ", x: inner.x, y: y, style: st(ink(p.needs, bold: true)))
            x = buf.put(TextWidth.truncate(s.title, max(4, inner.width - 2 - rightWidth)), x: x, y: y, style: st(ink(p.text, bold: true)))
            let rx = inner.maxX - rightWidth + 1
            buf.put(kind, x: rx, y: y, style: st(ink(kind == "QUESTION" ? p.queued : p.needs, bold: true)))
            let waitedStyle = (s.waited(now: now) ?? 0) >= 15 * 60 ? ink(p.danger, bold: true) : ink(p.dim)
            buf.put("  " + rightText, x: rx + TextWidth.of(kind), y: y, style: st(waitedStyle))
            if perItem == 2 {
                let line = Self.promptLine(s)
                buf.put([Span("  ↳ ", st(ink(p.needs))), Span(line.main, st(ink(p.text))), Span(line.extra, st(ink(p.dim)))],
                        x: inner.x, y: y + 1, maxWidth: inner.width)
            }
        }
        if queue.count > visible + offset { buf.put("↓ \(queue.count - visible - offset) more", x: r.maxX - 12, y: r.maxY - 1, style: ink(p.dim)) }
    }

    /// The one-line gist of what a waiting droid wants.
    static func promptLine(_ s: DroidSession) -> (main: String, extra: String) {
        guard let e = s.elicitations.first else { return (s.attention?.kind?.label ?? "Waiting for you", "") }
        switch e {
        case .permission(let p):
            let impact = p.toolUses.first?.impactLevel.map { "  [\($0) impact]" } ?? ""
            let more = p.toolUses.count > 1 ? "  +\(p.toolUses.count - 1) more" : ""
            return (e.headline, impact + more)
        case .askUser(let a):
            let opts = a.questions.first.map { q in q.options.prefix(4).enumerated().map { "\($0.offset + 1)) \($0.element)" }.joined(separator: "  ") } ?? ""
            let more = a.questions.count > 1 ? "  (+\(a.questions.count - 1) questions)" : ""
            return (e.headline, "  " + opts + more)
        case .unknown(let t, _):
            return ("Pending \(t)", "  answer in Factory")
        }
    }

    // MARK: Droids

    struct Columns {
        var title: Int
        var state = 10
        var age = 9
        var burn = 0
        var credits = 0
        var model = 0
        var repo = 0
    }

    func columns(_ width: Int) -> Columns {
        var c = Columns(title: 0)
        var rest = width - 2 - c.state - c.age
        if rest >= 70 { c.repo = 18; rest -= c.repo }
        if rest >= 52 { c.model = 12; rest -= c.model }
        if rest >= 40 { c.credits = 8; rest -= c.credits }
        if rest >= 30 { c.burn = 9; rest -= c.burn }
        c.title = max(8, rest)
        return c
    }

    func drawDroids(_ buf: inout ScreenBuffer, _ r: Rect) {
        let focused = model.focus == .droids
        let rows = model.droidRows(now: now)
        let count = rows.filter { $0.sessionId != nil }.count
        var right: [Span] = [Span("sort: \(model.sort.rawValue)", ink(p.dim))]
        if !model.filter.isEmpty { right = [Span("/ " + TextWidth.truncate(model.filter, 24), ink(p.accent, bold: true)), Span("  ", ink(p.dim))] + right }
        if !model.showIdle { right.insert(Span("idle hidden  ", ink(p.dim)), at: 0) }
        buf.hits.append(HitRegion(rect: r, target: .pane(.droids)))
        let inner = panel(&buf, r, title: TopPane.droids.title, count: count, focused: focused, right: right)
        guard inner.height > 1 else { return }
        let c = columns(inner.width)
        // Column heads
        var x = inner.x + 2
        func head(_ label: String, _ w: Int, rightAlign: Bool = false) {
            guard w > 0 else { return }
            buf.put(rightAlign ? TextWidth.fitRight(label, w - 1) : TextWidth.fit(label, w), x: x, y: inner.y, style: dim)
            x += w
        }
        head("DROID", c.title); head("STATE", c.state); head("TIME", c.age)
        head("BURN", c.burn); head("CREDITS", c.credits, rightAlign: true); head("MODEL", c.model); head("REPO", c.repo)

        let listTop = inner.y + 1
        let visible = inner.height - 1
        if rows.isEmpty {
            if model.hasData {
                buf.put(model.filter.isEmpty ? "No droids yet." : "No droids match “\(model.filter)”. Esc clears the filter.",
                        x: inner.x, y: listTop, style: dim, maxWidth: inner.width)
            } else {
                buf.put(loadingMessage, x: inner.x, y: listTop, style: loadingStyle, maxWidth: inner.width)
            }
            return
        }
        let selIndex = rows.firstIndex { $0.sessionId != nil && $0.sessionId == model.selection[.droids] }
        let offset = Widgets.scrollOffset(selected: selIndex, count: rows.count, visible: visible)
        for (i, row) in rows.enumerated().dropFirst(offset).prefix(visible) {
            let y = listTop + i - offset
            switch row {
            case .workstream(let ws):
                let prog = model.snapshot.progress(of: ws)
                var spans = [Span("▣ ", ink(p.accent, bold: true)), Span(ws.title, ink(p.accent, bold: true))]
                if prog.total > 0 { spans.append(Span("  " + prog.label, ink(p.dim))) }
                if ws.needsInput { spans.append(Span("  ◆ \(max(1, ws.needsActionCount)) waiting", ink(p.needs, bold: true))) }
                buf.put(spans, x: inner.x, y: y, maxWidth: inner.width)
            case .session(let s, let depth):
                let isSel = focused && i == selIndex
                buf.hits.append(HitRegion(rect: Rect(x: inner.x - 1, y: y, width: inner.width + 2, height: 1), target: .row(.droids, s.id)))
                if isSel { buf.fill(Rect(x: inner.x - 1, y: y, width: inner.width + 2, height: 1), style: selected(text)) }
                func st(_ c: CellStyle) -> CellStyle { isSel ? selected(c) : c }
                let stalled = s.isStalled(now: now, after: model.stallAfter)
                var col = inner.x
                if depth > 0 {
                    let next = rows.indices.contains(i + 1) ? rows[i + 1] : nil
                    let last: Bool = { if case .session(_, let d)? = next { return d == 0 } else { return true } }()
                    col = buf.put(last ? "└ " : "├ ", x: col, y: y, style: st(ink(p.border)))
                }
                let glyph: String
                if model.inFlight.contains(s.id) { glyph = "↻" }
                else if stalled { glyph = "◷" }
                else if s.state == .running { glyph = Widgets.spinner(now) }
                else { glyph = s.state.glyph }
                col = buf.put(glyph + " ", x: col, y: y, style: st(stalled ? ink(p.danger, bold: true) : stateStyle(s.state, bold: true)))
                let titleWidth = c.title - (col - inner.x) + 2
                let titleStyle: CellStyle = s.state == .idle ? ink(p.dim) : ink(p.text, bold: s.needsInput)
                col = buf.put(TextWidth.fit(s.title, max(1, titleWidth - 1)) + " ", x: col, y: y, style: st(titleStyle))
                let stateLabel = stalled ? "Quiet" : (s.state == .needsInput ? "Needs you" : s.state.label)
                col = buf.put(TextWidth.fit(stateLabel, c.state), x: col, y: y, style: st(stalled ? ink(p.danger) : stateStyle(s.state)))
                let age = s.isActive ? HUDFormat.clock(s.elapsed(now: now)) : HUDFormat.relative(s.updatedAt, now: now)
                col = buf.put(TextWidth.fit(age, c.age), x: col, y: y, style: st(ink(s.isActive ? p.text : p.dim)))
                if c.burn > 0 {
                    let trail = model.creditTrail[s.id] ?? []
                    let deltas = zip(trail.dropFirst(), trail).map { max(0, $0 - $1) }
                    let spark = deltas.isEmpty ? String(repeating: " ", count: c.burn - 1) : Widgets.sparkline(deltas, width: c.burn - 1)
                    col = buf.put(spark + " ", x: col, y: y, style: st(ink(s.state == .running ? p.running : p.idle)))
                }
                if c.credits > 0 { col = buf.put(TextWidth.fitRight(s.credits.map(HUDFormat.compact) ?? "—", c.credits - 1) + " ", x: col, y: y, style: st(ink(p.text))) }
                if c.model > 0 { col = buf.put(TextWidth.fit(HUDFormat.model(s.model) ?? "—", c.model - 1) + " ", x: col, y: y, style: st(dim)) }
                if c.repo > 0 {
                    let repo = s.repo.map { r in r.split(separator: "/").last.map(String.init) ?? r } ?? "—"
                    buf.put(TextWidth.fit(repo + (s.pullRequests.isEmpty ? "" : " ⇡PR"), c.repo), x: col, y: y, style: st(dim))
                }
            }
        }
        if rows.count > visible {
            let pct = Int((Double(offset + visible) / Double(rows.count) * 100).rounded())
            buf.put(" \(offset + 1)–\(min(rows.count, offset + visible)) of \(rows.count) · \(pct)% ", x: r.maxX - 24, y: r.maxY - 1,
                    style: ink(p.dim), maxWidth: 23)
        }
    }

    // MARK: Workstreams

    func drawWorkstreams(_ buf: inout ScreenBuffer, _ r: Rect) {
        let focused = model.focus == .workstreams
        let list = model.snapshot.workstreams
        buf.hits.append(HitRegion(rect: r, target: .pane(.workstreams)))
        let inner = panel(&buf, r, title: TopPane.workstreams.title, count: list.count, focused: focused,
                          right: list.isEmpty ? [] : [Span("⏎ filter", ink(p.dim))])
        guard inner.height > 0 else { return }
        if list.isEmpty { buf.put("No workstreams.", x: inner.x, y: inner.y, style: dim); return }
        let perItem = inner.height >= 4 ? 2 : 1
        let visible = max(1, inner.height / perItem)
        let selIndex = list.firstIndex { $0.id == model.selection[.workstreams] }
        let offset = Widgets.scrollOffset(selected: selIndex, count: list.count, visible: visible)
        for (i, ws) in list.enumerated().dropFirst(offset).prefix(visible) {
            let y = inner.y + (i - offset) * perItem
            let isSel = focused && i == selIndex
            buf.hits.append(HitRegion(rect: Rect(x: inner.x - 1, y: y, width: inner.width + 2, height: perItem), target: .row(.workstreams, ws.id)))
            if isSel { buf.fill(Rect(x: inner.x - 1, y: y, width: inner.width + 2, height: perItem), style: selected(text)) }
            func st(_ c: CellStyle) -> CellStyle { isSel ? selected(c) : c }
            let prog = model.snapshot.progress(of: ws)
            let ago = HUDFormat.shortAge(now.timeIntervalSince(ws.updatedAt))
            let badge = ws.needsInput ? "◆\(max(1, ws.needsActionCount)) " : ""
            let x = buf.put("▣ ", x: inner.x, y: y, style: st(ink(ws.needsInput ? p.needs : (ws.status == .running ? p.running : p.idle), bold: true)))
            let rightText = badge + ago
            buf.put(TextWidth.truncate(ws.title, inner.width - 3 - TextWidth.of(rightText)), x: x, y: y, style: st(ink(p.text, bold: true)))
            buf.put(TextWidth.fitRight(rightText, TextWidth.of(rightText)), x: inner.maxX - TextWidth.of(rightText), y: y,
                    style: st(ink(ws.needsInput ? p.needs : p.dim, bold: ws.needsInput)))
            if perItem == 2 {
                let label = "\(prog.finished)/\(prog.total)"
                let barWidth = max(4, inner.width - 4 - TextWidth.of(label))
                let cells = Widgets.segments([prog.finished, prog.working, prog.waiting, max(0, prog.total - prog.finished - prog.working - prog.waiting)], width: barWidth)
                var bx = inner.x + 2
                let colors = [p.done, p.running, p.needs, p.track]
                for (k, n) in cells.enumerated() where n > 0 {
                    // Without color the segments need distinct shapes: done, working, waiting, not started.
                    let monoShapes: [Character] = ["█", "▓", "▒", "░"]
                    let fill: Character = mono ? monoShapes[k] : "█"
                    bx = buf.put(String(repeating: fill, count: n), x: bx, y: y + 1, style: st(ink(colors[k])))
                }
                if prog.total == 0 { bx = buf.put(String(repeating: mono ? "░" : "█", count: barWidth), x: bx, y: y + 1, style: st(ink(p.track))) }
                buf.put(" " + label, x: bx, y: y + 1, style: st(dim))
            }
        }
    }

    // MARK: Events

    func eventColor(_ k: HUDEventKind) -> RGB {
        switch k {
        case .needsInput, .waitingTooLong: return p.needs
        case .sessionFinished, .automationSucceeded, .connectionRestored, .computerOnline, .pullRequestOpened: return p.running
        case .automationFailed, .computerOffline, .connectionLost, .droidStalled, .creditBudget: return p.danger
        default: return p.queued
        }
    }

    func drawEvents(_ buf: inout ScreenBuffer, _ r: Rect) {
        let focused = model.focus == .events
        buf.hits.append(HitRegion(rect: r, target: .pane(.events)))
        let inner = panel(&buf, r, title: TopPane.events.title, count: nil, focused: focused)
        guard inner.height > 0 else { return }
        let list = model.events
        if list.isEmpty { buf.put("Waiting for something to happen…", x: inner.x, y: inner.y, style: dim); return }
        let selIndex = list.firstIndex { $0.id.uuidString == model.selection[.events] }
        let offset = Widgets.scrollOffset(selected: focused ? selIndex : 0, count: list.count, visible: inner.height)
        for (i, e) in list.enumerated().dropFirst(offset).prefix(inner.height) {
            let y = inner.y + i - offset
            let isSel = focused && i == selIndex
            buf.hits.append(HitRegion(rect: Rect(x: inner.x - 1, y: y, width: inner.width + 2, height: 1), target: .row(.events, e.id.uuidString)))
            if isSel { buf.fill(Rect(x: inner.x - 1, y: y, width: inner.width + 2, height: 1), style: selected(text)) }
            func st(_ c: CellStyle) -> CellStyle { isSel ? selected(c) : c }
            let time = String(Self.clockFormatter.string(from: e.date).prefix(5))
            var spans = [Span(time + " ", st(dim)), Span(e.kind.label + " ", st(ink(eventColor(e.kind), bold: true))), Span(e.title, st(text))]
            if let d = e.detail { spans.append(Span(" — " + d, st(dim))) }
            buf.put(spans, x: inner.x, y: y, maxWidth: inner.width)
        }
    }

    // MARK: Activity and credits

    func drawActivity(_ buf: inout ScreenBuffer, _ r: Rect) {
        let inner = panel(&buf, r, title: "ACTIVITY", right: [Span("10 min", ink(p.dim))])
        guard inner.height >= 3, inner.width > 12 else { return }
        let chartHeight = inner.height - 2
        let labelWidth = 4
        let w = inner.width - labelWidth
        let active = Widgets.series(model.history, count: w, window: 600, now: now) { Double($0.active) }
        let needs = Widgets.series(model.history, count: w, window: 600, now: now) { Double($0.needsInput) }
        let peak = max(1, active.max() ?? 0)
        let rows = Widgets.columns(active, width: w, height: chartHeight, maxValue: peak)
        for (k, line) in rows.enumerated() {
            let y = inner.y + k
            if k == 0 { buf.put(TextWidth.fitRight("\(Int(peak))", labelWidth - 1), x: inner.x, y: y, style: dim) }
            if k == chartHeight - 1 { buf.put(TextWidth.fitRight("0", labelWidth - 1), x: inner.x, y: y, style: dim) }
            // Columns turn amber where droids were waiting on you in that slice.
            var x = inner.x + labelWidth
            for (i, ch) in line.enumerated() {
                let color = needs[i] > 0 && k >= chartHeight - Int(ceil(needs[i] / peak * Double(chartHeight))) ? p.needs : p.running
                buf.put(String(ch), x: x, y: y, style: ink(color))
                x += 1
            }
        }
        let y = inner.y + chartHeight
        let cur = model.history.samples.last
        buf.put([Span("● ", ink(p.running)), Span("\(cur?.running ?? 0) running  ", text),
                 Span("◆ ", ink(p.needs)), Span("\(cur?.needsInput ?? 0) waiting  ", text),
                 Span("◌ ", ink(p.queued)), Span("\(cur?.queued ?? 0) queued", text)], x: inner.x, y: y, maxWidth: inner.width)
        let finished = model.snapshot.sessions.filter { $0.state == .idle && ($0.completedAt ?? $0.updatedAt) > now.addingTimeInterval(-3600) }.count
        buf.put([Span("✓ ", ink(p.accent)), Span("\(finished) finished in the last hour", dim)], x: inner.x, y: y + 1, maxWidth: inner.width)
    }

    func drawCredits(_ buf: inout ScreenBuffer, _ r: Rect) {
        let stats = HUDStats(snapshot: model.snapshot, now: now)
        let burn = model.history.creditBurnPerHour(window: 600, now: now)
        let inner = panel(&buf, r, title: "CREDITS", right: [Span(HUDFormat.credits(stats.totalCredits), ink(p.text, bold: true))])
        guard inner.height > 0 else { return }
        // Spend per 20-second slice of the last ten minutes.
        let totals = Widgets.series(model.history, count: 30, window: 600, now: now) { $0.credits }
        var deltas: [Double] = []
        var last: Double?
        for t in totals where t > 0 {
            if let l = last { deltas.append(max(0, t - l)) }
            last = t
        }
        var spans = [Span("today ", dim), Span(HUDFormat.credits(stats.creditsToday), ink(p.text, bold: true))]
        if let burn { spans += [Span("  burn ", dim), Span(HUDFormat.compact(burn) + "/h ", ink(p.needs, bold: true))] }
        let x = buf.put(spans, x: inner.x, y: inner.y, maxWidth: inner.width)
        let sw = inner.maxX - x - 1
        if sw > 4 { buf.put(Widgets.sparkline(deltas, width: sw), x: x + 1, y: inner.y, style: ink(p.needs)) }
        let top = stats.topSpenders.prefix(max(0, inner.height - 1))
        let hi = top.first?.credits ?? 1
        let nameWidth = min(22, max(8, inner.width / 2 - 2))
        let valueWidth = 6
        let barWidth = max(2, inner.width - nameWidth - valueWidth - 2)
        for (i, s) in top.enumerated() {
            let y = inner.y + 1 + i
            let isSel = model.selection[model.focus] == s.id
            var xx = buf.put(TextWidth.fit(s.title, nameWidth) + " ", x: inner.x, y: y, style: isSel ? ink(p.accent, bold: true) : text)
            let b = Widgets.bar((s.credits ?? 0) / max(1, hi), width: barWidth)
            xx = buf.put(b.filled, x: xx, y: y, style: ink(p.color(for: s.state)))
            xx = buf.put(b.empty + " ", x: xx, y: y, style: text)
            buf.put(TextWidth.fitRight(HUDFormat.compact(s.credits ?? 0), valueWidth), x: xx, y: y, style: dim)
        }
    }

    // MARK: Detail strip

    func drawDetail(_ buf: inout ScreenBuffer, _ r: Rect) {
        guard let s = model.selectedSession(now: now) else {
            let inner = panel(&buf, r, title: "SELECTED")
            if inner.height > 0 { buf.put("Select a droid with j/k. Tab switches panes.", x: inner.x, y: inner.y, style: dim) }
            return
        }
        let stalled = s.isStalled(now: now, after: model.stallAfter)
        let stateText = stalled ? "Quiet since \(HUDFormat.relative(s.updatedAt, now: now))" : s.state.label
        let inner = panel(&buf, r, title: TextWidth.truncate(s.title, max(10, r.width - 40)), focused: false,
                          right: [Span(stateText, stalled ? ink(p.danger, bold: true) : stateStyle(s.state, bold: true))],
                          titleColor: p.color(for: s.state))
        guard inner.height > 0 else { return }
        var meta: [Span] = []
        func add(_ k: String, _ v: String?) {
            guard let v, !v.isEmpty else { return }
            if !meta.isEmpty { meta.append(Span("  ·  ", dim)) }
            meta.append(Span(k, dim)); meta.append(Span(v, text))
        }
        add(s.isActive ? "running " : "ran ", HUDFormat.duration(s.elapsed(now: now)))
        add("", HUDFormat.modelLabel(s.model, effort: s.reasoningEffort))
        add("⌂ ", s.repo.map { $0 + (s.branch.map { " @ \($0)" } ?? "") })
        add("⌘ ", s.computerName)
        add("◈ ", s.credits.map(HUDFormat.credits))
        add("✉ ", "\(s.messageCount)")
        buf.put(meta, x: inner.x, y: inner.y, maxWidth: inner.width)
        var y = inner.y + 1
        if s.needsInput, inner.height > 1 {
            let line = Self.promptLine(s)
            buf.put([Span("◆ ", ink(p.needs, bold: true)), Span(line.main, ink(p.text, bold: true)), Span(line.extra, dim)], x: inner.x, y: y, maxWidth: inner.width)
            y += 1
        } else if !s.pullRequests.isEmpty, inner.height > 1 {
            buf.put([Span("⇡ ", ink(p.running)), Span(s.pullRequests.joined(separator: "  "), text)], x: inner.x, y: y, maxWidth: inner.width)
            y += 1
        }
        if y < inner.maxY {
            let ws = s.workstreamId.flatMap { id in model.snapshot.workstreams.first { $0.id == id }?.title }
            var spans = [Span(String(s.id.prefix(8)), dim)]
            if let ws { spans += [Span("  ▣ ", ink(p.accent)), Span(ws, dim)] }
            if let link = FactoryLinks.session(s.id) { spans += [Span("  ↗ ", dim), Span(link.absoluteString, dim)] }
            buf.put(spans, x: inner.x, y: y, maxWidth: inner.width)
            y += 1
        }
        if y < inner.maxY {
            var hints: [(String, String)] = []
            if s.needsInput {
                if case .permission? = s.elicitations.first { hints.append(("a", "allow once")) }
                hints += [("⏎", "answer"), ("d", "deny")]
            }
            hints.append(("r", "reply"))
            if s.isActive { hints.append(("i", "interrupt")) }
            hints += [("v", "details"), ("o", "open in Factory")]
            buf.put(keyHints(hints, bg: nil), x: inner.x, y: y, maxWidth: inner.width)
        }
    }

    func keyHints(_ hints: [(String, String)], bg: RGB?) -> [Span] {
        var spans: [Span] = []
        for (k, label) in hints {
            var keyStyle = ink(p.accent, bg, bold: true)
            var labelStyle = ink(p.dim, bg)
            if mono { keyStyle.bold = true; labelStyle.dim = false }
            spans += [Span(k, keyStyle), Span(" " + label + "   ", labelStyle)]
        }
        return spans
    }

    // MARK: Footer, toast and modals

    func drawFooter(_ buf: inout ScreenBuffer, _ r: Rect) {
        let bg = mono ? nil : p.background.mix(p.panel, 0.6)
        buf.fill(r, style: CellStyle(fg: mono ? nil : p.text, bg: bg))
        switch model.mode {
        case .filter(let q):
            var x = buf.put(" / ", x: r.x, y: r.y, style: CellStyle(fg: mono ? nil : p.accent, bg: bg, bold: true))
            x = buf.put(q, x: x, y: r.y, style: CellStyle(fg: mono ? nil : p.text, bg: bg))
            buf.put("▏", x: x, y: r.y, style: CellStyle(fg: mono ? nil : p.accent, bg: bg))
            let hint = "is:running  repo:web  ws:payments  model:opus  -is:idle   ⏎ apply  Esc clear"
            buf.put(hint, x: r.maxX - TextWidth.of(hint) - 1, y: r.y, style: CellStyle(fg: mono ? nil : p.dim, bg: bg))
        case .reply(let id, let t):
            let title = model.snapshot.session(id)?.title ?? id
            var x = buf.put(" reply → " + TextWidth.truncate(title, 30) + " › ", x: r.x, y: r.y, style: CellStyle(fg: mono ? nil : p.accent, bg: bg, bold: true))
            let room = r.maxX - x - 22
            let shown = TextWidth.of(t) > room ? "…" + String(t.suffix(max(1, room - 1))) : t
            x = buf.put(shown, x: x, y: r.y, style: CellStyle(fg: mono ? nil : p.text, bg: bg))
            buf.put("▏", x: x, y: r.y, style: CellStyle(fg: mono ? nil : p.accent, bg: bg))
            buf.put("⏎ review  Esc cancel ", x: r.maxX - 21, y: r.y, style: CellStyle(fg: mono ? nil : p.dim, bg: bg))
        default:
            // Least important first to go when the terminal is narrow; help and quit always stay.
            var hints: [(String, String)] = [("j/k", "move"), ("tab", "pane"), ("⏎", "open"), ("a", "allow"), ("d", "deny"), ("r", "reply"),
                                             ("i", "stop"), ("n", "next"), ("/", "filter"), ("f", "find"), ("s", "sort"), ("t", "theme"), ("z", "zoom"),
                                             ("?", "help"), ("q", "quit")]
            let dropOrder = ["zoom", "find", "sort", "pane", "stop", "theme", "next", "deny", "move", "reply", "allow"]
            var drop = dropOrder.makeIterator()
            while keyHints(hints, bg: bg).width > r.width - 18, let label = drop.next() { hints.removeAll { $0.1 == label } }
            buf.put([Span(" ", CellStyle(bg: bg))] + keyHints(hints, bg: bg), x: r.x, y: r.y, maxWidth: r.width - 18)
            let theme = TextWidth.truncate(p.name, 16)
            buf.put(theme + " ", x: r.maxX - TextWidth.of(theme) - 1, y: r.y, style: CellStyle(fg: mono ? nil : p.dim, bg: bg))
        }
    }

    func drawToast(_ buf: inout ScreenBuffer, _ layout: TopLayout) {
        guard let t = model.toast, t.expires > now else { return }
        let color: RGB
        switch t.kind {
        case .info: color = p.accent
        case .success: color = p.running
        case .warning: color = p.needs
        case .error: color = p.danger
        }
        let maxWidth = min(width - 4, 72)
        let lines = TextWidth.wrap(t.text, maxWidth - 4, maxLines: 3)
        let w = min(maxWidth, (lines.map(TextWidth.of).max() ?? 0) + 4)
        let h = lines.count + 2
        let r = Rect(x: width - w - 2, y: layout.footer.y - h, width: w, height: h)
        buf.fill(r, style: ink(p.text))
        buf.box(r, border: ink(color, bold: true))
        for (i, l) in lines.enumerated() { buf.put(l, x: r.x + 2, y: r.y + 1 + i, style: ink(p.text, bold: true)) }
    }

    func modalRect(width w: Int, height h: Int) -> Rect {
        let mw = min(w, width - 4)
        let mh = min(h, height - 2)
        return Rect(x: (width - mw) / 2, y: max(1, (height - mh) / 2), width: mw, height: mh)
    }

    func modalFrame(_ buf: inout ScreenBuffer, _ r: Rect, title: String, color: RGB) -> Rect {
        // Drop shadow darkens what is under it without erasing it (the footer often sits there).
        if !mono {
            let shadow = p.background.mix(RGB(0, 0, 0), 0.5)
            buf.shade(Rect(x: r.x + 2, y: r.maxY, width: r.width, height: 1), bg: shadow)
            buf.shade(Rect(x: r.maxX, y: r.y + 1, width: 2, height: r.height), bg: shadow)
        }
        buf.fill(r, style: ink(p.text))
        buf.box(r, border: ink(color, bold: true), title: [Span(title, ink(color, bold: true))])
        return r.inset(dx: 3, dy: 2)
    }

    func drawModal(_ buf: inout ScreenBuffer) {
        switch model.mode {
        case .confirm(let c): drawConfirm(&buf, c)
        case .prompt(let pr): drawPrompt(&buf, pr)
        case .detail(let id): drawSessionDetail(&buf, id)
        case .help: drawHelp(&buf)
        case .themes(let i): drawThemes(&buf, i)
        case .search(let s): drawSearch(&buf, s)
        default: break
        }
    }

    func drawConfirm(_ buf: inout ScreenBuffer, _ c: ConfirmState) {
        let w = min(84, width - 4)
        let detail = c.detail.flatMap { TextWidth.wrap($0, w - 8, maxLines: 3) }
        let r = modalRect(width: w, height: 10 + detail.count)
        let color = c.strong ? p.danger : p.needs
        let inner = modalFrame(&buf, r, title: c.strong ? "CONFIRM · BROAD GRANT" : "CONFIRM", color: color)
        var y = inner.y
        for l in TextWidth.wrap(c.title, inner.width, maxLines: 2) { buf.put(l, x: inner.x, y: y, style: ink(p.text, bold: true)); y += 1 }
        y += 1
        for l in detail { buf.put(l, x: inner.x + 2, y: y, style: ink(c.strong ? p.needs : p.text)); y += 1 }
        y += 1
        buf.put(c.write.action.endpoint, x: inner.x, y: y, style: dim, maxWidth: inner.width)
        let buttons: [Span] = c.strong
            ? [Span(" Y ", CellStyle(fg: mono ? nil : p.background, bg: mono ? nil : p.danger, bold: true, reverse: mono)),
               Span(" yes, I'm sure   ", ink(p.danger, bold: true)),
               Span(" n ", CellStyle(fg: mono ? nil : p.background, bg: mono ? nil : p.dim, bold: true, reverse: mono)), Span(" cancel", dim)]
            : [Span(" y ", CellStyle(fg: mono ? nil : p.background, bg: mono ? nil : p.running, bold: true, reverse: mono)),
               Span(" yes   ", ink(p.running, bold: true)),
               Span(" n ", CellStyle(fg: mono ? nil : p.background, bg: mono ? nil : p.dim, bold: true, reverse: mono)), Span(" cancel", dim)]
        buf.put(buttons, x: inner.x, y: r.maxY - 2)
    }

    func drawPrompt(_ buf: inout ScreenBuffer, _ pr: PromptState) {
        guard let s = model.snapshot.session(pr.sessionId) else { return }
        let w = min(90, width - 4)
        var lines: [[Span]] = []
        let textWidth = w - 8
        var footer: [(String, String)] = []
        switch pr.elicitation {
        case .permission(let req):
            lines.append([Span("wants to:", dim)])
            for t in req.toolUses {
                for (i, l) in TextWidth.wrap(t.summary, textWidth - 2, maxLines: 4).enumerated() {
                    lines.append([Span(i == 0 ? "▸ " : "  ", ink(p.needs, bold: true)), Span(l, ink(p.text, bold: true))])
                }
                if let impact = t.impactLevel {
                    lines.append([Span("  impact: ", dim), Span(impact, ink(impact == "high" ? p.danger : p.needs, bold: true))])
                }
            }
            lines.append([])
            for (i, o) in req.answerableOptions.enumerated() {
                let color = o.isCancel ? p.danger : (o.isBroadGrant ? p.needs : p.running)
                var row = [Span(" \(i + 1) ", CellStyle(fg: mono ? nil : p.background, bg: mono ? nil : color, bold: true, reverse: mono)),
                           Span(" " + o.label, ink(p.text, bold: true))]
                if o.isBroadGrant { row.append(Span("  ⚠ asks for a capital Y", dim)) }
                lines.append(row)
            }
            if req.hasOptionsOnlyInFactory {
                lines.append([Span(" o ", CellStyle(fg: mono ? nil : p.background, bg: mono ? nil : p.dim, bold: true, reverse: mono)),
                              Span(" More in Factory…", dim)])
            }
            footer = [("1-\(req.answerableOptions.count)", "choose"), ("a", "allow once"), ("d", "deny"), ("o", "open in Factory"), ("Esc", "close")]
        case .askUser(let req):
            let q = req.questions[min(pr.question, req.questions.count - 1)]
            lines.append([Span("Question \(pr.question + 1) of \(req.questions.count)", dim), Span(q.topic.isEmpty ? "" : "  ·  " + q.topic, ink(p.accent, bold: true))])
            for l in TextWidth.wrap(q.question, textWidth, maxLines: 4) { lines.append([Span(l, ink(p.text, bold: true))]) }
            lines.append([])
            for (i, o) in q.options.enumerated() {
                let mark = q.multiSelect == true ? (pr.picked.contains(i) ? "[x] " : "[ ] ") : ""
                var row = [Span(" \(i + 1) ", CellStyle(fg: mono ? nil : p.background, bg: mono ? nil : p.queued, bold: true, reverse: mono)),
                           Span(" " + mark + o, ink(p.text, bold: true))]
                if let d = q.optionDescriptions?[safe: i], !d.isEmpty { row.append(Span("  " + d, dim)) }
                lines.append(row)
            }
            if let typing = pr.typing {
                lines.append([])
                lines.append([Span("› ", ink(p.accent, bold: true)), Span(typing, text), Span("▏", ink(p.accent))])
                footer = [("⏎", "use this answer"), ("Esc", "back")]
            } else {
                footer = [("1-\(q.options.count)", q.multiSelect == true ? "toggle" : "pick"), ("t", "type an answer"), ("d", "dismiss"), ("o", "open in Factory"), ("Esc", "close")]
                if q.multiSelect == true { footer.insert(("⏎", "done"), at: 1) }
            }
        case .unknown(let t, _):
            lines.append([Span("This droid is waiting on a \(t) prompt that only Factory can answer.", text)])
            footer = [("o", "open in Factory"), ("Esc", "close")]
        }
        let r = modalRect(width: w, height: lines.count + 6)
        let inner = modalFrame(&buf, r, title: "◆ " + TextWidth.truncate(s.title, w - 12), color: p.needs)
        for (i, l) in lines.enumerated() where inner.y + i < r.maxY - 2 { buf.put(l, x: inner.x, y: inner.y + i, maxWidth: inner.width) }
        buf.put(keyHints(footer, bg: nil), x: inner.x, y: r.maxY - 2, maxWidth: inner.width)
    }

    func drawSearch(_ buf: inout ScreenBuffer, _ s: SearchState) {
        let w = min(100, width - 4)
        let results = s.results ?? []
        let r = modalRect(width: w, height: 7 + max(1, results.count * 2))
        let inner = modalFrame(&buf, r, title: "SEARCH MESSAGES", color: p.accent)
        var x = buf.put("› ", x: inner.x, y: inner.y, style: ink(p.accent, bold: true))
        x = buf.put(TextWidth.truncate(s.query, inner.width - 4), x: x, y: inner.y, style: ink(p.text, bold: true))
        if s.editing { buf.put("▏", x: x, y: inner.y, style: ink(p.accent)) }
        let endpoint = " POST /api/v0/sessions/search "
        if r.width > TextWidth.of(endpoint) + 24 { buf.put(endpoint, x: r.maxX - TextWidth.of(endpoint) - 2, y: r.y, style: dim) }
        let listTop = inner.y + 2
        let rowsRoom = r.maxY - 3 - listTop
        if s.loading {
            buf.put("Searching…", x: inner.x, y: listTop, style: dim)
        } else if let err = s.error {
            buf.put("Search failed: \(err)", x: inner.x, y: listTop, style: ink(p.danger, bold: true), maxWidth: inner.width)
        } else if s.results != nil && results.isEmpty {
            buf.put("No messages match “\(s.query)”.", x: inner.x, y: listTop, style: dim, maxWidth: inner.width)
        } else if s.results == nil {
            buf.put("Type words to find in any session's messages, then press ⏎.", x: inner.x, y: listTop, style: dim, maxWidth: inner.width)
        } else {
            let visible = max(1, rowsRoom / 2)
            let offset = Widgets.scrollOffset(selected: s.index, count: results.count, visible: visible)
            for (i, hit) in results.enumerated().dropFirst(offset).prefix(visible) {
                let y = listTop + (i - offset) * 2
                let isSel = i == s.index && !s.editing
                if isSel { buf.fill(Rect(x: inner.x - 1, y: y, width: inner.width + 2, height: 2), style: selected(text)) }
                func st(_ c: CellStyle) -> CellStyle { isSel ? selected(c) : c }
                let session = model.snapshot.session(hit.sessionId)
                let age = HUDFormat.relative(Date(epochMillis: hit.updatedAt), now: now)
                let title = session?.title ?? String(hit.sessionId.prefix(8)) + "  (not in the current list)"
                let glyph = session.map { $0.state.glyph + " " } ?? "· "
                var cx = buf.put(glyph, x: inner.x, y: y, style: st(session.map { stateStyle($0.state, bold: true) } ?? dim))
                cx = buf.put(TextWidth.truncate(title, inner.width - 4 - TextWidth.of(age)), x: cx, y: y, style: st(ink(p.text, bold: true)))
                buf.put(age, x: inner.maxX - TextWidth.of(age), y: y, style: st(dim))
                let snippet = hit.hits.first.map { HUDFormat.cleanSnippet($0.snippet) } ?? ""
                let more = hit.hits.count > 1 ? "  +\(hit.hits.count - 1)" : ""
                buf.put([Span("  " + snippet, st(dim)), Span(more, st(ink(p.accent)))], x: inner.x, y: y + 1, maxWidth: inner.width)
            }
        }
        let hints: [(String, String)] = s.editing
            ? [("⏎", "search"), ("Esc", "close")]
            : [("j/k", "move"), ("⏎", "details"), ("o", "open in Factory"), ("f", "new search"), ("Esc", "close")]
        buf.put(keyHints(hints, bg: nil), x: inner.x, y: r.maxY - 2, maxWidth: inner.width)
    }

    func drawSessionDetail(_ buf: inout ScreenBuffer, _ id: String) {
        guard let s = model.snapshot.session(id) else { return }
        let w = min(100, width - 4)
        let shownMessages = model.messages[id].map { $0.filter { $0.isShownInTranscript(showToolCalls: false) }.count } ?? 1
        let infoRows = 8 + min(2, s.pullRequests.count)
        let r = modalRect(width: w, height: min(height - 2, 26, infoRows + 2 + max(1, shownMessages) + 5))
        let inner = modalFrame(&buf, r, title: TextWidth.truncate(s.title, w - 10), color: p.color(for: s.state))
        var y = inner.y
        func kv(_ k: String, _ v: String?, _ style: CellStyle? = nil) {
            guard let v, y < r.maxY - 3 else { return }
            buf.put(TextWidth.fit(k, 10), x: inner.x, y: y, style: dim)
            buf.put(v, x: inner.x + 10, y: y, style: style ?? text, maxWidth: inner.width - 10)
            y += 1
        }
        kv("state", s.state.label + (s.isStalled(now: now, after: model.stallAfter) ? " · quiet since \(HUDFormat.relative(s.updatedAt, now: now))" : ""), stateStyle(s.state, bold: true))
        kv("id", s.id)
        kv("time", (s.isActive ? "running " : "ran ") + HUDFormat.duration(s.elapsed(now: now)) + " · started " + HUDFormat.relative(s.createdAt, now: now))
        kv("model", HUDFormat.modelLabel(s.model, effort: s.reasoningEffort))
        kv("repo", s.repo.map { $0 + (s.branch.map { " @ \($0)" } ?? "") })
        kv("computer", s.computerName.map { $0 + (s.computerOnline == false ? " (offline)" : "") })
        kv("credits", s.credits.map(HUDFormat.credits).map { $0 + " · \(s.messageCount) messages" })
        for pr in s.pullRequests.prefix(2) { kv("PR", pr, ink(p.running)) }
        kv("open", FactoryLinks.session(s.id)?.absoluteString, dim)
        y += 1
        if y < r.maxY - 3 { buf.put("RECENT MESSAGES", x: inner.x, y: y, style: ink(p.accent, bold: true)); y += 1 }
        if let msgs = model.messages[id] {
            let shown = msgs.filter { $0.isShownInTranscript(showToolCalls: false) }
            let room = r.maxY - 3 - y
            for m in shown.suffix(max(0, room)) where y < r.maxY - 3 {
                let who = m.role == "user" ? "you  " : "droid"
                buf.put([Span(who + " ", ink(m.role == "user" ? p.queued : p.accent, bold: true)),
                         Span(TextWidth.fit(HUDFormat.relative(Date(epochMillis: m.createdAt), now: now), 9), dim),
                         Span(m.plainText, text)], x: inner.x, y: y, maxWidth: inner.width)
                y += 1
            }
            if shown.isEmpty, y < r.maxY - 3 { buf.put("No messages.", x: inner.x, y: y, style: dim) }
        } else if y < r.maxY - 3 {
            buf.put("Loading…", x: inner.x, y: y, style: dim)
        }
        var hints: [(String, String)] = [("r", "reply")]
        if s.isActive { hints.append(("i", "interrupt")) }
        if s.needsInput { hints.append(("a", "allow")) }
        hints += [("o", "open in Factory"), ("Esc", "close")]
        buf.put(keyHints(hints, bg: nil), x: inner.x, y: r.maxY - 2, maxWidth: inner.width)
    }

    static let helpSections: [(String, [(String, String)])] = [
        ("Move", [("j k ↑ ↓", "select"), ("g G", "first / last"), ("PgUp PgDn", "page"), ("Tab ⇧Tab h l", "switch pane"),
                  ("1 2 3 4", "needs / droids / workstreams / events"), ("n", "next droid waiting on you"), ("z", "zoom pane"),
                  ("click wheel", "select · click again to open · scroll")]),
        ("Act", [("⏎", "answer prompt · details · filter to workstream"), ("a", "allow once (asks first)"), ("d", "deny or dismiss (asks first)"),
                 ("r", "reply to the droid (asks first)"), ("i", "interrupt (asks first)"), ("v", "details and recent messages"), ("o", "open in Factory"),
                 ("f", "search every session's messages")]),
        ("View", [("/", "filter: is:running repo:web ws:… -is:idle"), ("s", "sort"), ("w", "group by workstream"), (".", "show or hide idle"),
                  ("t T", "theme picker / next theme"), ("p", "pause updates"), ("R", "refresh now"), ("q", "quit")]),
    ]

    func drawHelp(_ buf: inout ScreenBuffer) {
        let rowsNeeded = Self.helpSections.reduce(0) { $0 + $1.1.count + 2 } + 4
        let r = modalRect(width: 76, height: rowsNeeded)
        let inner = modalFrame(&buf, r, title: "KEYS", color: p.accent)
        var y = inner.y
        for (section, keys) in Self.helpSections {
            guard y < r.maxY - 2 else { break }
            buf.put(section.uppercased(), x: inner.x, y: y, style: ink(p.accent, bold: true)); y += 1
            for (k, v) in keys where y < r.maxY - 2 {
                buf.put(TextWidth.fit(k, 16), x: inner.x + 2, y: y, style: ink(p.text, bold: true))
                buf.put(v, x: inner.x + 18, y: y, style: dim, maxWidth: inner.width - 18)
                y += 1
            }
            y += 1
        }
        buf.put("Writes ask first and use documented API endpoints. Any key closes.", x: inner.x, y: r.maxY - 2, style: dim, maxWidth: inner.width)
    }

    func drawThemes(_ buf: inout ScreenBuffer, _ index: Int) {
        let all = TUIPalette.all
        let r = modalRect(width: 56, height: all.count + 6)
        let inner = modalFrame(&buf, r, title: "THEME", color: p.accent)
        for (i, t) in all.enumerated() {
            let y = inner.y + i
            let isSel = i == index
            let style = isSel ? ink(p.accent, bold: true) : text
            buf.put((isSel ? "▸ " : "  ") + "\(i + 1) " + TextWidth.fit(t.name, 24), x: inner.x, y: y, style: style)
            var x = inner.x + 30
            for c in [t.background, t.accent, t.running, t.queued, t.needs, t.danger] {
                x = buf.put("██", x: x, y: y, style: CellStyle(fg: mono ? nil : c, bg: mono ? nil : p.panel))
            }
        }
        buf.put(keyHints([("j/k", "preview"), ("⏎", "keep")], bg: nil), x: inner.x, y: r.maxY - 2, maxWidth: inner.width)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
