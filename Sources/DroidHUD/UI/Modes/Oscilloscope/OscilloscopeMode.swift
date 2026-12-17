import DroidHUDCore
import SwiftUI

enum OscilloscopeMode {
    static let descriptor = ModeDescriptor(
        id: "oscilloscope", name: "Oscilloscope", blurb: "Each droid is a channel; its waveform shows what it's doing.",
        symbol: "waveform.path.ecg", category: .data, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(OscilloscopeView(ctx: $0)) })
}

struct OscilloscopeView: View {
    private var palette: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var appeared = Date()
    @State private var hovered: String?

    private var droids: [ModeDroid] { OscilloscopeLayout.ordered(ctx.droids) }

    var body: some View {
        Group {
            if ctx.reduceMotion {
                content(now: ctx.now)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 15)) { tl in
                    content(now: ctx.now.addingTimeInterval(max(0, tl.date.timeIntervalSince(appeared))))
                }
            }
        }
        .fontDesign(.monospaced)
    }

    @ViewBuilder private func content(now: Date) -> some View {
        switch ctx.sizeClass {
        case .strip: strip(now: now)
        default: scope(now: now)
        }
    }

    // MARK: Stacked channels (column, compact, regular, large)

    private var labelWidth: CGFloat {
        switch ctx.sizeClass {
        case .large: return 180
        case .regular: return 112
        case .compact: return 40
        default: return 0
        }
    }

    private var minLane: Double {
        switch ctx.sizeClass {
        case .column: return 34
        case .compact: return 16
        default: return 20
        }
    }

    private func scope(now: Date) -> some View {
        VStack(spacing: 0) {
            readout
                .padding(.horizontal, DS.space(3))
                .frame(height: 24)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            GeometryReader { geo in
                let list = droids
                let lanes = OscilloscopeLayout.lanes(count: list.count, height: Double(geo.size.height), minLane: minLane)
                // A lone channel stays a readable trace instead of a full-height swing.
                let laneH = CGFloat(min(lanes.laneHeight, 64))
                let screen = CGRect(x: labelWidth, y: 0, width: max(geo.size.width - labelWidth, 0), height: geo.size.height)
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(palette.sunken).frame(width: screen.width, height: screen.height).offset(x: screen.minX)
                    Canvas { gc, _ in
                        drawGraticule(gc, in: screen)
                        for (i, d) in list.prefix(lanes.shown).enumerated() {
                            let band = laneRect(i, laneH: laneH, screen: screen)
                            drawTrace(gc, droid: d, band: band, now: now, highlighted: hovered == d.id)
                            if i > 0 {
                                var sep = Path()
                                sep.move(to: CGPoint(x: screen.minX, y: band.minY))
                                sep.addLine(to: CGPoint(x: screen.maxX, y: band.minY))
                                gc.stroke(sep, with: .color(palette.line), lineWidth: DS.Stroke.hairline)
                            }
                        }
                        gc.stroke(Path(screen), with: .color(palette.line), lineWidth: DS.hairline)
                    }
                    ForEach(Array(list.prefix(lanes.shown).enumerated()), id: \.element.id) { i, d in
                        label(i, d, laneH: laneH)
                            .frame(width: ctx.sizeClass == .column ? geo.size.width : labelWidth, height: laneH, alignment: .topLeading)
                            .offset(y: CGFloat(i) * laneH)
                            .allowsHitTesting(false)
                    }
                    if lanes.shown < list.count {
                        Text("+\(list.count - lanes.shown) more")
                            .font(palette.mono(9)).foregroundStyle(palette.faint)
                            .frame(width: geo.size.width - DS.space(2), height: laneH, alignment: .leading)
                            .padding(.leading, DS.space(2))
                            .offset(y: CGFloat(lanes.shown) * laneH)
                    }
                    if list.isEmpty {
                        Text("NO SIGNAL").dsLabel(palette.faint, in: palette)
                            .frame(width: screen.width, height: screen.height)
                            .offset(x: screen.minX)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        hovered = OscilloscopeLayout.lane(atY: Double(p.y), laneHeight: Double(laneH), shown: lanes.shown)
                            .map { list[$0].id }
                    case .ended: hovered = nil
                    }
                }
                .onTapGesture(coordinateSpace: .local) { p in
                    if let i = OscilloscopeLayout.lane(atY: Double(p.y), laneHeight: Double(laneH), shown: lanes.shown) {
                        ctx.open(list[i].id)
                    }
                }
                .help(hovered.flatMap { id in list.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? "")
            }
        }
    }

    private func laneRect(_ i: Int, laneH: CGFloat, screen: CGRect) -> CGRect {
        let top = CGFloat(i) * laneH
        if ctx.sizeClass == .column {
            // Column lanes carry their label on top, so the trace sits under it.
            return CGRect(x: screen.minX, y: top + 13, width: screen.width, height: max(laneH - 15, 4))
        }
        return CGRect(x: screen.minX, y: top + 2, width: screen.width, height: max(laneH - 4, 2))
    }

    @ViewBuilder private func label(_ i: Int, _ d: ModeDroid, laneH: CGFloat) -> some View {
        let color = d.status == .waiting ? palette.accent : (hovered == d.id ? palette.text : palette.text2)
        HStack(spacing: DS.space(1) + 2) {
            Text(OscilloscopeLayout.channel(i)).font(palette.mono(9)).foregroundStyle(traceColor(d.status))
            if ctx.sizeClass != .compact {
                Text(d.title).font(palette.mono(ctx.sizeClass == .large ? 11 : 10)).foregroundStyle(color)
                    .lineLimit(1).truncationMode(.tail)
            }
        }
        .padding(.leading, DS.space(2))
        .padding(.trailing, DS.space(1))
        .frame(height: ctx.sizeClass == .column ? 13 : laneH, alignment: .leading)
    }

    private var readout: some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let errors = ctx.droids.filter { $0.status == .error }.count
        let wide = ctx.sizeClass == .regular || ctx.sizeClass == .large
        return HStack(spacing: DS.space(3)) {
            Text("\(ctx.droids.count) CH").foregroundStyle(palette.text2)
            if waiting > 0 { Text("\(waiting) WAIT").foregroundStyle(palette.accent) }
            if errors > 0 && ctx.sizeClass != .column { Text("\(errors) ERR").foregroundStyle(palette.status(.error)) }
            Spacer(minLength: 0)
            if wide {
                Text("\(Int(OscilloscopeLayout.secondsPerDivision))s/div").foregroundStyle(palette.faint)
                Text("AUTO").foregroundStyle(palette.faint)
            }
        }
        .font(palette.mono(10)).lineLimit(1)
    }

    // MARK: Strip: one mini scope per droid

    private func strip(now: Date) -> some View {
        GeometryReader { geo in
            let cell: CGFloat = 132
            let list = droids
            let fit = max(1, Int((geo.size.width - 64) / (cell + DS.space(1))))
            let shown = Array(list.prefix(fit))
            HStack(spacing: DS.space(1)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SCOPE").dsLabel(palette.faint, size: 9, in: palette)
                    Text("\(list.count) CH").font(palette.mono(10)).foregroundStyle(palette.text2)
                    if list.count > shown.count {
                        Text("+\(list.count - shown.count)").font(palette.mono(9)).foregroundStyle(palette.faint)
                    }
                }
                .frame(width: 56, alignment: .leading)
                if list.isEmpty {
                    Text("NO SIGNAL").dsLabel(palette.faint, in: palette)
                    Spacer(minLength: 0)
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, d in
                    miniScope(i, d, now: now).frame(width: cell)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.space(2))
            .padding(.vertical, DS.space(1))
        }
    }

    private func miniScope(_ i: Int, _ d: ModeDroid, now: Date) -> some View {
        Button { ctx.open(d.id) } label: {
            ZStack(alignment: .topLeading) {
                Canvas { gc, size in
                    let r = CGRect(origin: .zero, size: size)
                    drawGraticule(gc, in: r, minor: false)
                    drawTrace(gc, droid: d, band: r.insetBy(dx: 0, dy: 12).offsetBy(dx: 0, dy: 5), now: now,
                              highlighted: hovered == d.id)
                }
                HStack(spacing: 4) {
                    Text(OscilloscopeLayout.channel(i)).foregroundStyle(traceColor(d.status))
                    Text(d.title).foregroundStyle(d.status == .waiting ? palette.accent : palette.text2)
                        .lineLimit(1).truncationMode(.tail)
                }
                .font(palette.mono(9))
                .padding(.horizontal, 4).padding(.top, 2)
            }
            .background(palette.sunken, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                .strokeBorder(hovered == d.id ? palette.lineStrong : palette.line, lineWidth: DS.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = d.id } else if hovered == d.id { hovered = nil }
        }
        .help("\(d.title) · \(d.status.label)")
    }

    // MARK: Drawing

    private func traceColor(_ s: ModeStatus) -> Color {
        s == .done || s == .idle ? palette.faint : palette.status(s)
    }

    private func drawGraticule(_ gc: GraphicsContext, in r: CGRect, minor: Bool = true) {
        guard r.width > 4, r.height > 4 else { return }
        let divs = OscilloscopeLayout.divisions
        var grid = Path()
        for i in 1..<divs {
            let x = r.minX + r.width * CGFloat(i) / CGFloat(divs)
            grid.move(to: CGPoint(x: x, y: r.minY)); grid.addLine(to: CGPoint(x: x, y: r.maxY))
        }
        gc.stroke(grid, with: .color(palette.line.opacity(minor ? 0.6 : 0.5)), lineWidth: DS.Stroke.hairline)
        if minor {
            // Centre graticule line with small ticks, like a real scope face.
            var centre = Path(), ticks = Path()
            let x0 = r.minX + r.width / 2
            centre.move(to: CGPoint(x: x0, y: r.minY)); centre.addLine(to: CGPoint(x: x0, y: r.maxY))
            for y in stride(from: r.minY, through: r.maxY, by: 8) {
                ticks.move(to: CGPoint(x: x0 - 2, y: y)); ticks.addLine(to: CGPoint(x: x0 + 2, y: y))
            }
            gc.stroke(centre, with: .color(palette.line), lineWidth: DS.Stroke.hairline)
            gc.stroke(ticks, with: .color(palette.line), lineWidth: DS.Stroke.hairline)
        }
    }

    private func drawTrace(_ gc: GraphicsContext, droid d: ModeDroid, band: CGRect, now: Date, highlighted: Bool) {
        guard band.width > 4 else { return }
        let points = max(2, Int(band.width / 2))
        let ys = OscilloscopeLayout.trace(d, now: now, points: points)
        let mid = band.midY, amp = band.height / 2
        // Baseline for this channel.
        var base = Path()
        base.move(to: CGPoint(x: band.minX, y: mid)); base.addLine(to: CGPoint(x: band.maxX, y: mid))
        gc.stroke(base, with: .color(palette.line.opacity(0.6)), lineWidth: DS.Stroke.hairline)
        var path = Path()
        for (i, y) in ys.enumerated() {
            let p = CGPoint(x: band.minX + band.width * CGFloat(i) / CGFloat(points - 1), y: mid - CGFloat(y) * amp)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        gc.stroke(path, with: .color(traceColor(d.status)),
                  style: StrokeStyle(lineWidth: highlighted ? DS.Stroke.emphasis : DS.Stroke.line, lineCap: .round, lineJoin: .round))
    }
}

#Preview("Oscilloscope · strip") { OscilloscopeView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Oscilloscope · column") { OscilloscopeView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Oscilloscope · compact") { OscilloscopeView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Oscilloscope · regular") { OscilloscopeView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Oscilloscope · large") { OscilloscopeView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Oscilloscope · 60") { OscilloscopeView(ctx: .demo(.regular, droids: ModeDroid.demo(count: 60))).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Oscilloscope · regular · light") { OscilloscopeView(ctx: .demo(.regular, palette: .light)).frame(width: 420, height: 520).background(DS.Palette.light.bg) }
