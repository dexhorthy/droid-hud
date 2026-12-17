import SwiftUI
import DroidHUDCore

enum SequencerMode {
    static let descriptor = ModeDescriptor(
        id: "sequencer", name: "Sequencer",
        blurb: "Each droid is a track; its activity plays as notes under a sweeping playhead.",
        symbol: "pianokeys", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SequencerView(ctx: $0)) })
}

/// Where the header, label gutter and note grid sit for one size class.
private struct SequencerChrome {
    var header: CGRect = .zero
    var transport: CGRect = .zero
    var gutter: CGRect = .zero
    var grid: CGRect = .zero
    var axis: SequencerAxis = .horizontal
    var showTitles = false
    var showRuler = false

    init(_ sizeClass: HUDSizeClass, size: CGSize, grouped: (CGFloat) -> Bool) {
        let w = size.width, h = size.height
        switch sizeClass {
        case .strip:
            let p = DS.space(2)
            let transportW: CGFloat = min(112, w * 0.18)
            transport = CGRect(x: p, y: p, width: transportW, height: max(h - 2 * p, 0))
            let gridH = max(h - 2 * p, 0)
            let gutterW: CGFloat = grouped(gridH) ? 30 : 8
            gutter = CGRect(x: transport.maxX + DS.space(2), y: p, width: gutterW, height: gridH)
            grid = CGRect(x: gutter.maxX + DS.space(1), y: p, width: max(w - gutter.maxX - DS.space(1) - p, 0), height: gridH)
        case .column:
            let p = DS.space(2)
            axis = .vertical
            header = CGRect(x: p, y: p, width: max(w - 2 * p, 0), height: 18)
            let gridW = max(w - 2 * p, 0)
            let gutterH: CGFloat = grouped(gridW) ? 16 : 10
            gutter = CGRect(x: p, y: header.maxY + DS.space(1), width: gridW, height: gutterH)
            grid = CGRect(x: p, y: gutter.maxY + DS.space(1), width: gridW, height: max(h - gutter.maxY - DS.space(1) - p, 0))
        case .compact:
            let p = DS.space(2)
            header = CGRect(x: p, y: p, width: max(w - 2 * p, 0), height: 16)
            let gridH = max(h - header.maxY - DS.space(1) - p, 0)
            let gutterW: CGFloat = grouped(gridH) ? 30 : 8
            gutter = CGRect(x: p, y: header.maxY + DS.space(1), width: gutterW, height: gridH)
            grid = CGRect(x: gutter.maxX + DS.space(1), y: gutter.minY, width: max(w - gutter.maxX - DS.space(1) - p, 0), height: gridH)
        case .regular, .large:
            let p = DS.space(3)
            showRuler = true
            header = CGRect(x: p, y: p, width: max(w - 2 * p, 0), height: 20)
            let rulerH: CGFloat = 14
            let top = header.maxY + DS.space(2) + rulerH
            let gridH = max(h - top - p, 0)
            let isGrouped = grouped(gridH)
            showTitles = !isGrouped
            let gutterW: CGFloat = isGrouped ? 44 : (sizeClass == .large ? 168 : min(112, w * 0.3))
            gutter = CGRect(x: p, y: top, width: gutterW, height: gridH)
            grid = CGRect(x: gutter.maxX + DS.space(2), y: top, width: max(w - gutter.maxX - DS.space(2) - p, 0), height: gridH)
        }
    }

    var trackAxisLength: CGFloat { axis == .horizontal ? grid.height : grid.width }

    /// With only a few droids, tracks stop growing at `maxThickness` so one droid isn't a full-height lane.
    func cappingTracks(count: Int, maxThickness: CGFloat) -> SequencerChrome {
        guard count > 0 else { return self }
        var c = self
        let cap = CGFloat(count) * maxThickness
        if axis == .horizontal, grid.height > cap {
            c.grid.size.height = cap
            c.gutter.size.height = cap
        } else if axis == .vertical, grid.width > cap {
            c.grid.size.width = cap
            c.gutter.size.width = cap
        }
        return c
    }
    var timeAxisLength: CGFloat { axis == .horizontal ? grid.width : grid.height }
}

struct SequencerView: View {
    private var palette: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var hoverPoint: CGPoint?
    @State private var hoverID: String?

    private var tracks: [SequencerTrack] {
        ctx.droids.map { d in
            SequencerTrack(id: d.id, title: d.title, status: SequencerStatus(rawValue: d.status.rawValue) ?? .idle,
                           startedAt: d.startedAt, lastActivity: d.lastActivity, progress: d.progress)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let count = ctx.droids.count
            let chrome = SequencerChrome(ctx.sizeClass, size: size) { length in
                count > 0 && length / CGFloat(count) < SequencerLayout.minTrackThickness
            }.cappingTracks(count: count, maxThickness: 36)
            let scene = SequencerLayout.scene(tracks: tracks,
                                              steps: SequencerLayout.steps(timeAxisLength: chrome.timeAxisLength),
                                              trackAxisLength: chrome.trackAxisLength, now: ctx.now)
            let geo = SequencerGeometry(grid: chrome.grid, axis: chrome.axis, steps: scene.steps, rows: scene.rows.count)
            content(chrome: chrome, scene: scene, geo: geo, size: size)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    @ViewBuilder
    private func content(chrome: SequencerChrome, scene: SequencerScene, geo: SequencerGeometry, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            labels(chrome: chrome, scene: scene, geo: geo)

            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: ctx.reduceMotion)) { tl in
                let phase: Double? = ctx.reduceMotion ? nil : SequencerLayout.phase(at: tl.date, bpm: scene.bpm, steps: scene.steps)
                ZStack(alignment: .topLeading) {
                    Canvas { gc, _ in
                        draw(gc, chrome: chrome, scene: scene, geo: geo, phase: phase)
                    }
                    transportLabel(chrome: chrome, scene: scene, phase: phase)
                }
            }

            if scene.rows.isEmpty {
                Text("NO TRACKS · SILENCE")
                    .font(palette.mono(10))
                    .foregroundStyle(palette.faint)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: chrome.grid.width, height: chrome.grid.height)
                    .offset(x: chrome.grid.minX, y: chrome.grid.minY)
            }

            if let id = hoverID, let p = hoverPoint, let track = scene.track(id: id) {
                tooltip(track).fixedSize()
                    .modifier(TooltipPlacement(point: p, bounds: size))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .local) { hover in
            switch hover {
            case .active(let p):
                hoverPoint = p
                hoverID = scene.droid(at: p, in: geo) ?? gutterDroid(at: p, chrome: chrome, scene: scene, geo: geo)
            case .ended:
                hoverPoint = nil
                hoverID = nil
            }
        }
        .onTapGesture(coordinateSpace: .local) { p in
            if let id = scene.droid(at: p, in: geo) ?? gutterDroid(at: p, chrome: chrome, scene: scene, geo: geo) {
                ctx.open(id)
            }
        }
    }

    // MARK: Drawing

    private func draw(_ gc: GraphicsContext, chrome: SequencerChrome, scene: SequencerScene, geo: SequencerGeometry,
                      phase: Double?) {
        let grid = chrome.grid
        guard grid.width > 4, grid.height > 4 else { return }
        let rowCount = max(scene.rows.count, 1)

        // Alternate track shading, the hovered track, and the hovered droid's lane.
        let hoverRow = hoverID.flatMap { scene.rowIndex(droidID: $0) }
        if geo.rowThickness >= 8 {
            for i in 0..<rowCount where i % 2 == 1 {
                gc.fill(Path(geo.rowRect(i)), with: .color(palette.surface))
            }
        }
        if let r = hoverRow, !scene.grouped {
            gc.fill(Path(geo.rowRect(r)), with: .color(palette.hover))
        }

        // Step, beat and bar lines.
        var faint = Path(), beats = Path(), bars = Path()
        for s in 0...scene.steps {
            let (a, b) = geo.playhead(Double(s))
            if s % SequencerLayout.stepsPerBar == 0 {
                bars.move(to: a); bars.addLine(to: b)
            } else if s % SequencerLayout.stepsPerBeat == 0 {
                beats.move(to: a); beats.addLine(to: b)
            } else if geo.stepLength >= 10 {
                faint.move(to: a); faint.addLine(to: b)
            }
        }
        gc.stroke(faint, with: .color(palette.line.opacity(0.5)), lineWidth: DS.hairline)
        gc.stroke(beats, with: .color(palette.line), lineWidth: DS.hairline)
        gc.stroke(bars, with: .color(palette.faint), lineWidth: DS.hairline)
        if geo.rowThickness >= 8 || scene.grouped {
            var rowsPath = Path()
            for i in 1..<max(rowCount, 2) where i < rowCount {
                let r = geo.rowRect(i)
                if chrome.axis == .horizontal {
                    rowsPath.move(to: CGPoint(x: r.minX, y: r.minY)); rowsPath.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                } else {
                    rowsPath.move(to: CGPoint(x: r.minX, y: r.minY)); rowsPath.addLine(to: CGPoint(x: r.minX, y: r.maxY))
                }
            }
            gc.stroke(rowsPath, with: .color(palette.line), lineWidth: DS.hairline)
        }

        // The step the playhead is in gets a flat wash, like a lit step button.
        if let phase {
            let s = phase.rounded(.down)
            let a = geo.timeOffset(s), len = geo.stepLength
            let wash = chrome.axis == .horizontal
                ? CGRect(x: grid.minX + a, y: grid.minY, width: len, height: grid.height)
                : CGRect(x: grid.minX, y: grid.minY + a, width: grid.width, height: len)
            gc.fill(Path(wash), with: .color(palette.text.opacity(0.04)))
        }

        // Notes.
        let radius: CGFloat = min(DS.radius, 2)
        for n in scene.notes {
            let voices = scene.rows[n.row].voices
            let rect = geo.noteRect(n, voices: voices)
            // Notes don't flash as the playhead passes (no pulsing); loudness is a fixed opacity step.
            let base = n.status == .done ? palette.faint : palette.status(n.status.modeStatus)
            let alpha = n.velocity >= 0.75 ? 1.0 : (n.velocity >= 0.4 ? 0.7 : 0.25)
            let path = Path(roundedRect: rect, cornerRadius: min(radius, min(rect.width, rect.height) / 2))
            gc.fill(path, with: .color(base.opacity(alpha)))
            if n.droidID == hoverID {
                gc.stroke(path, with: .color(palette.text), lineWidth: DS.hairline)
            }
        }

        // Status LEDs in the gutter: one per row.
        let led: CGFloat = 5
        for (i, row) in scene.rows.enumerated() {
            let r = geo.rowRect(i)
            let center: CGPoint
            if chrome.axis == .horizontal {
                center = CGPoint(x: chrome.gutter.minX + led / 2 + 1, y: r.midY)
            } else {
                center = CGPoint(x: r.midX, y: chrome.gutter.maxY - led / 2 - 2)
            }
            let thick = chrome.axis == .horizontal ? r.height : r.width
            let size = min(led, max(thick - 1, 2))
            let box = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            let color = row.status == .done ? palette.faint : palette.status(row.status.modeStatus)
            gc.fill(Path(box), with: .color(color))
        }

        // Playhead: one hairline in text colour with a small cap, parked at the start when motion is reduced.
        let (a, b) = geo.playhead(phase ?? 0)
        var line = Path()
        line.move(to: a); line.addLine(to: b)
        gc.stroke(line, with: .color(phase == nil ? palette.faint : palette.text), lineWidth: 1)
        var cap = Path()
        if chrome.axis == .horizontal {
            cap.move(to: CGPoint(x: a.x - 3, y: a.y - 4)); cap.addLine(to: CGPoint(x: a.x + 3, y: a.y - 4))
            cap.addLine(to: CGPoint(x: a.x, y: a.y)); cap.closeSubpath()
        } else {
            cap.move(to: CGPoint(x: a.x - 4, y: a.y - 3)); cap.addLine(to: CGPoint(x: a.x - 4, y: a.y + 3))
            cap.addLine(to: CGPoint(x: a.x, y: a.y)); cap.closeSubpath()
        }
        if chrome.showRuler || chrome.axis == .vertical {
            gc.fill(cap, with: .color(phase == nil ? palette.faint : palette.text))
        }

        // Hairline frame around the grid.
        gc.stroke(Path(grid), with: .color(palette.line), lineWidth: DS.hairline)
    }

    // MARK: Text

    @ViewBuilder
    private func labels(chrome: SequencerChrome, scene: SequencerScene, geo: SequencerGeometry) -> some View {
        // Bar numbers above the grid.
        if chrome.showRuler {
            let bars = scene.steps / SequencerLayout.stepsPerBar
            ForEach(0..<bars, id: \.self) { b in
                Text("\(b + 1)")
                    .font(palette.mono(9))
                    .foregroundStyle(palette.faint)
                    .fixedSize()
                    .offset(x: chrome.grid.minX + geo.timeOffset(Double(b * SequencerLayout.stepsPerBar)) + 3,
                            y: chrome.grid.minY - 13)
            }
        }
        // Track titles or lane names.
        if chrome.axis == .horizontal {
            let showLane = scene.grouped && chrome.gutter.width >= 24 && geo.rowThickness >= 9
            let showTitle = chrome.showTitles && geo.rowThickness >= 11
            if showLane || showTitle {
                ForEach(Array(scene.rows.enumerated()), id: \.element.id) { i, row in
                    let r = geo.rowRect(i)
                    rowLabel(row, grouped: scene.grouped, thickness: r.height)
                        .frame(width: max(chrome.gutter.width - 12, 0), height: r.height, alignment: .leading)
                        .offset(x: chrome.gutter.minX + 10, y: r.minY)
                }
            }
        } else if scene.grouped && geo.rowThickness >= 24 {
            ForEach(Array(scene.rows.enumerated()), id: \.element.id) { i, row in
                let r = geo.rowRect(i)
                Text(row.label)
                    .font(palette.mono(9))
                    .foregroundStyle(row.droidIDs.isEmpty ? palette.faint : palette.text2)
                    .lineLimit(1)
                    .frame(width: r.width, height: chrome.gutter.height - 8, alignment: .center)
                    .offset(x: r.minX, y: chrome.gutter.minY)
            }
        }
    }

    @ViewBuilder
    private func rowLabel(_ row: SequencerRow, grouped: Bool, thickness: CGFloat) -> some View {
        if grouped {
            HStack(spacing: 3) {
                Text(row.label).foregroundStyle(row.droidIDs.isEmpty ? palette.faint : palette.text2)
                if thickness >= 9, !row.droidIDs.isEmpty {
                    Text("\(row.droidIDs.count)").foregroundStyle(palette.faint)
                }
            }
            .font(palette.mono(9))
            .lineLimit(1)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label)
                    .font(palette.sans(min(11, thickness - 2), weight: .regular))
                    .foregroundStyle(row.status == .done ? palette.faint : palette.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if thickness >= 28, let p = row.progress {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(palette.line).frame(height: DS.hairline)
                            Rectangle().fill(palette.text2).frame(width: g.size.width * min(max(p, 0), 1), height: 1)
                        }
                    }
                    .frame(height: 1)
                }
            }
        }
    }

    @ViewBuilder
    private func transportLabel(chrome: SequencerChrome, scene: SequencerScene, phase: Double?) -> some View {
        let pos = SequencerLayout.transport(phase: phase ?? 0)
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let play = phase == nil ? "■" : "▶"
        let posText = "\(play) \(pos.bar).\(pos.beat)"
        let bpm = "\(Int(scene.bpm)) BPM"
        if ctx.sizeClass == .strip {
            VStack(alignment: .leading, spacing: 2) {
                Text("SEQ").font(palette.mono(9)).foregroundStyle(palette.faint)
                Text(posText).font(palette.mono(12)).foregroundStyle(palette.text)
                if chrome.transport.height >= 52 {
                    Text("\(bpm) · \(ctx.droids.count) TRK").font(palette.mono(9)).foregroundStyle(palette.text2)
                }
                if waiting > 0, chrome.transport.height >= 66 {
                    Text("\(waiting) CUE").font(palette.mono(9)).foregroundStyle(palette.status(.waiting))
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: chrome.transport.width, height: chrome.transport.height, alignment: .leading)
            .offset(x: chrome.transport.minX, y: chrome.transport.minY)
        } else {
            HStack(spacing: DS.space(2)) {
                Text(posText).foregroundStyle(palette.text)
                Text(bpm).foregroundStyle(palette.text2)
                if chrome.header.width >= 200 {
                    Text("\(ctx.droids.count) TRK").foregroundStyle(palette.faint)
                }
                Spacer(minLength: 0)
                if waiting > 0 {
                    Text("\(waiting) CUE").foregroundStyle(palette.status(.waiting))
                }
                if chrome.header.width >= 300 {
                    Text(scene.grouped ? "LANES" : "TRACKS").foregroundStyle(palette.faint)
                }
            }
            .font(palette.mono(chrome.header.height >= 20 ? 11 : 10))
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: chrome.header.width, height: chrome.header.height, alignment: .leading)
            .offset(x: chrome.header.minX, y: chrome.header.minY)
        }
    }

    private func tooltip(_ t: SequencerTrack) -> some View {
        var meta: [String] = [t.status.rawValue]
        if let s = t.startedAt { meta.append(SequencerLayout.ageLabel(ctx.now.timeIntervalSince(s))) }
        if let p = t.progress { meta.append("\(Int((min(max(p, 0), 1) * 100).rounded()))%") }
        return VStack(alignment: .leading, spacing: 2) {
            Text(t.title)
                .font(palette.sans(11, weight: .medium))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
            HStack(spacing: 4) {
                Rectangle()
                    .fill(t.status == .done ? palette.faint : palette.status(t.status.modeStatus))
                    .frame(width: 5, height: 5)
                Text(meta.joined(separator: " · "))
                    .font(palette.mono(9))
                    .foregroundStyle(palette.text2)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: 200, alignment: .leading)
        .padding(.horizontal, DS.space(2))
        .padding(.vertical, DS.space(1))
        .background(RoundedRectangle(cornerRadius: DS.radius).fill(palette.surface))
        .overlay(RoundedRectangle(cornerRadius: DS.radius).stroke(palette.line, lineWidth: DS.hairline))
        .allowsHitTesting(false)
    }

    private func gutterDroid(at p: CGPoint, chrome: SequencerChrome, scene: SequencerScene, geo: SequencerGeometry) -> String? {
        guard !scene.grouped, chrome.gutter.contains(p) else { return nil }
        let probe = chrome.axis == .horizontal
            ? CGPoint(x: chrome.grid.minX + 1, y: p.y)
            : CGPoint(x: p.x, y: chrome.grid.minY + 1)
        return scene.droid(at: probe, in: geo)
    }

    private var accessibilitySummary: String {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let working = ctx.droids.filter { $0.status == .working }.count
        return "Sequencer: \(ctx.droids.count) tracks, \(working) working, \(waiting) waiting"
    }
}

/// Puts the tooltip beside the cursor and keeps it inside the view.
private struct TooltipPlacement: ViewModifier {
    let point: CGPoint
    let bounds: CGSize
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        let x = min(max(point.x + 12, 4), max(bounds.width - size.width - 4, 4))
        let below = point.y + 14
        let y = below + size.height > bounds.height - 4 ? max(point.y - size.height - 10, 4) : below
        content
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { size = g.size }
                    .onChange(of: g.size) { _, s in size = s }
            })
            .offset(x: x, y: y)
    }
}

private extension SequencerStatus {
    var modeStatus: ModeStatus { ModeStatus(rawValue: rawValue) ?? .idle }
}

#Preview("Strip") {
    let c = ModeContext.demo(.strip)
    return SequencerView(ctx: c).frame(width: c.size.width, height: c.size.height).background(DS.bg)
}

#Preview("Column") {
    let c = ModeContext.demo(.column)
    return SequencerView(ctx: c).frame(width: c.size.width, height: c.size.height).background(DS.bg)
}

#Preview("Compact") {
    let c = ModeContext.demo(.compact)
    return SequencerView(ctx: c).frame(width: c.size.width, height: c.size.height).background(DS.bg)
}

#Preview("Regular") {
    let c = ModeContext.demo(.regular)
    return SequencerView(ctx: c).frame(width: c.size.width, height: c.size.height).background(DS.bg)
}

#Preview("Large") {
    let c = ModeContext.demo(.large)
    return SequencerView(ctx: c).frame(width: c.size.width, height: c.size.height).background(DS.bg)
}

#Preview("Regular · light") {
    let c = ModeContext.demo(.regular, palette: .light)
    return SequencerView(ctx: c).frame(width: c.size.width, height: c.size.height).background(c.palette.bg)
}
