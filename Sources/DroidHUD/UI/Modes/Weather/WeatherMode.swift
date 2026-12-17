import DroidHUDCore
import SwiftUI

enum WeatherMode {
    static let descriptor = ModeDescriptor(
        id: "weather", name: "Weather", blurb: "A weather chart: each workstream is a pressure system, lows need you.",
        symbol: "cloud.sun", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(WeatherView(ctx: $0)) })
}

struct WeatherView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var p: DS.Palette { .dark }
    private var sc: HUDSizeClass { ctx.sizeClass }
    private func markR(_ pitch: Double) -> CGFloat { CGFloat(min(max(pitch * 0.2, 2.5), 3.5)) }
    private var listMarkR: CGFloat { 2.5 }
    private var systems: [WeatherLayout.System] { WeatherLayout.systems(for: ctx.droids) }

    /// Where the chart goes; the rest of the window holds the header, the forecast list or the legend.
    private var chartArea: CGRect {
        let w = ctx.size.width, h = ctx.size.height
        switch sc {
        case .strip: return .zero
        case .column: return CGRect(x: 8, y: 32, width: w - 16, height: min(w - 16, h * 0.4))
        case .compact: return CGRect(x: 8, y: 28, width: w - 16, height: h - 28 - 8)
        case .regular:
            let rows = CGFloat(min(systems.count, 4))
            return CGRect(x: 12, y: 40, width: w - 24, height: max(h * 0.4, h - 40 - rows * 42 - 20))
        case .large: return CGRect(x: 16, y: 44, width: w - 32, height: h - 44 - 28 - 12)
        }
    }

    var body: some View {
        let systems = self.systems
        let chart = WeatherLayout.chart(systems, in: chartArea.insetBy(dx: 2, dy: 2),
                                        pitchRange: sc == .large ? 8...24 : (sc == .compact || sc == .column ? 5...20 : 6...20))
        let markR = markR(chart.pitch)
        let byId = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        ZStack(alignment: .topLeading) {
            if sc != .strip {
                Canvas { g, _ in drawChart(g, chart, byId: byId, markR: markR) }
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ctx.reduceMotion)) { tl in
                    Canvas { g, _ in
                        let phase = ctx.reduceMotion ? 0.125
                            : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: DS.Motion.workingArcPeriod)
                                / DS.Motion.workingArcPeriod
                        for s in chart.systems {
                            for (id, pt) in zip(s.system.droidIDs, s.stations) where byId[id]?.status == .working {
                                WeatherGlyph.workingArc(g, at: pt, r: markR, phase: phase)
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
                ForEach(chart.systems, id: \.system.id) { s in
                    ForEach(Array(zip(s.system.droidIDs, s.stations)), id: \.0) { id, pt in
                        hitTarget(id: id, at: pt, byId: byId, markR: markR)
                    }
                }
                if ctx.droids.isEmpty {
                    emptyLabel("CLEAR SKIES · NO DROIDS", at: CGPoint(x: chartArea.midX, y: chartArea.midY))
                }
                header(systems)
            }
            switch sc {
            case .strip: stripRow(systems, byId: byId)
            case .column, .regular:
                if !systems.isEmpty { forecastList(systems, byId: byId, top: chartArea.maxY + 8) }
            case .large: legend
            case .compact: EmptyView()
            }
            if let id = hovered, let d = byId[id] { callout(d, chart: chart, markR: markR) }
        }
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Chart

    private func drawChart(_ g: GraphicsContext, _ chart: WeatherLayout.Chart, byId: [String: ModeDroid], markR: CGFloat) {
        // Faint lat/lon graticule so the chart reads as a map.
        if sc == .large || sc == .regular {
            let a = chartArea
            var grid = Path()
            let step: CGFloat = sc == .large ? 64 : 52
            var x = a.minX + step / 2
            while x < a.maxX { grid.move(to: CGPoint(x: x, y: a.minY)); grid.addLine(to: CGPoint(x: x, y: a.maxY)); x += step }
            var y = a.minY + step / 2
            while y < a.maxY { grid.move(to: CGPoint(x: a.minX, y: y)); grid.addLine(to: CGPoint(x: a.maxX, y: y)); y += step }
            g.stroke(grid, with: .color(p.line.opacity(0.5)), style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: [1, 3]))
        }
        var placedLabels: [CGRect] = []
        let showNames = sc != .compact
        for s in chart.systems {
            let seed = WeatherLayout.seed(s.system.id)
            for i in 0..<s.system.isobars {
                let r = WeatherLayout.isobarRadius(s, index: i)
                let pts = WeatherLayout.isobar(center: s.center, radius: r, seed: seed + Double(i) * 0.013)
                var path = Path()
                path.addLines(pts); path.closeSubpath()
                // Inner rings a step stronger than outer ones; lows a step stronger than highs.
                let strong = (s.system.isLow ? 1 : 0) + (i == 0 ? 1 : 0)
                let color = strong >= 2 ? p.text3 : (strong == 1 ? p.lineStrong : p.line)
                g.stroke(path, with: .color(color), lineWidth: i == 0 ? DS.Stroke.line : DS.Stroke.hairline)
            }
            let letterColor = s.system.waiting > 0 ? p.accent : (s.system.isLow ? p.text : p.text2)
            let size: CGFloat = sc == .large ? 15 : 13
            let letter = g.resolve(Text(s.system.letter).font(DS.Typeface.mono(size, .medium)).foregroundColor(letterColor))
            let ls = letter.measure(in: CGSize(width: 40, height: 40))
            g.draw(letter, in: CGRect(x: s.center.x - ls.width / 2, y: s.center.y - ls.height / 2, width: ls.width, height: ls.height))

            for (id, pt) in zip(s.system.droidIDs, s.stations) {
                guard let d = byId[id] else { continue }
                WeatherGlyph.draw(g, d.status, at: pt, r: markR)
                if id == hovered {
                    let rr = markR + 5
                    g.stroke(Path(ellipseIn: CGRect(x: pt.x - rr, y: pt.y - rr, width: 2 * rr, height: 2 * rr)),
                             with: .color(p.text), lineWidth: DS.Stroke.emphasis)
                }
            }

            guard showNames else { continue }
            var t = Text(s.system.name.uppercased()).font(DS.Typeface.micro).tracking(0.7).foregroundColor(p.text2)
            t = t + Text(" " + String(s.system.pressure)).font(DS.Typeface.micro).foregroundColor(p.text3)
            let label = g.resolve(t)
            let lsz = label.measure(in: CGSize(width: 200, height: 12))
            let bounds = chartArea.insetBy(dx: -8, dy: -4).intersection(CGRect(origin: .zero, size: ctx.size).insetBy(dx: 2, dy: 2))
            // Below the system, then above, then to the right; skip when all three collide.
            let r = CGFloat(s.radius)
            let spots = [CGPoint(x: s.center.x - lsz.width / 2, y: s.center.y + r + 2),
                         CGPoint(x: s.center.x - lsz.width / 2, y: s.center.y - r - 2 - lsz.height),
                         CGPoint(x: s.center.x + r * 0.75, y: s.center.y + r * 0.75)]
            let rects = spots.map { CGRect(origin: $0, size: lsz) }
            guard let spot = rects.first(where: { rect in
                bounds.contains(rect) && rect.minY > 26
                    && !placedLabels.contains { $0.intersects(rect.insetBy(dx: -4, dy: -1)) }
                    && !chart.systems.contains { o in
                        // Nearest point of the label to the other system's centre, inside its outer isobar.
                        let nx = min(max(o.center.x, rect.minX), rect.maxX), ny = min(max(o.center.y, rect.minY), rect.maxY)
                        return o.system.id != s.system.id && hypot(o.center.x - nx, o.center.y - ny) < CGFloat(o.radius) + 2 }
            }) else { continue }
            placedLabels.append(spot)
            g.fill(Path(spot.insetBy(dx: -2, dy: 0)), with: .color(p.bg))
            g.draw(label, in: spot)
        }
    }

    private func hitTarget(id: String, at pt: CGPoint, byId: [String: ModeDroid], markR: CGFloat) -> some View {
        Color.clear
            .frame(width: markR * 2 + 4, height: markR * 2 + 4)
            .contentShape(Circle())
            .help(byId[id].map { "\($0.title) · \($0.status.label)" } ?? "")
            .onHover { inside in
                if inside { hovered = id; ctx.focus(id) } else if hovered == id { hovered = nil }
            }
            .onTapGesture { ctx.open(id) }
            .position(pt)
    }

    // MARK: Chrome

    private func emptyLabel(_ s: String, at pt: CGPoint) -> some View {
        Text(s).dsLabel(p.text3)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(p.bg, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(p.line, lineWidth: DS.Stroke.line))
            .position(pt)
    }

    private func header(_ systems: [WeatherLayout.System]) -> some View {
        let forecast = WeatherLayout.forecast(systems)
        let stormy = systems.contains { $0.waiting > 0 }
        return HStack(spacing: 8) {
            Text("Weather").dsLabel(p.text2).lineLimit(1)
            Spacer(minLength: 4)
            if sc != .column && !systems.isEmpty {
                Text(forecast)
                    .font(DS.Typeface.micro).tracking(0.7).foregroundStyle(stormy ? p.accent : p.text3)
                    .lineLimit(1).truncationMode(.tail)
            }
            if sc == .large || sc == .regular, let low = WeatherLayout.lowest(systems) {
                Text("MIN \(WeatherLayout.pressureText(low.pressure).uppercased())")
                    .font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).monospacedDigit().lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, sc == .regular || sc == .large ? 12 : 8)
        .frame(width: ctx.size.width, alignment: .leading)
    }

    private func letterBox(_ s: WeatherLayout.System) -> some View {
        Text(s.letter)
            .font(DS.Typeface.mono(10, .medium))
            .foregroundStyle(s.waiting > 0 ? p.accent : (s.isLow ? p.text : p.text2))
            .frame(width: 14, height: 14)
            .overlay(Circle().strokeBorder(s.isLow ? p.text3 : p.line, lineWidth: DS.Stroke.line))
    }

    private func droidDots(_ ids: [String], byId: [String: ModeDroid], max n: Int) -> some View {
        HStack(spacing: 3) {
            ForEach(ids.prefix(n), id: \.self) { id in
                if let d = byId[id] {
                    Canvas { g, size in WeatherGlyph.draw(g, d.status, at: CGPoint(x: size.width / 2, y: size.height / 2), r: 3) }
                        .frame(width: 12, height: 12)
                        .contentShape(Rectangle())
                        .help("\(d.title) · \(d.status.label)")
                        .onHover { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
                        .onTapGesture { ctx.open(id) }
                }
            }
            if ids.count > n {
                Text("+\(ids.count - n)").font(DS.Typeface.micro).foregroundStyle(p.text3).monospacedDigit()
            }
        }
    }

    private func forecastList(_ systems: [WeatherLayout.System], byId: [String: ModeDroid], top: CGFloat) -> some View {
        let narrow = sc == .column
        let rowH: CGFloat = 42
        let room = max(0, ctx.size.height - top - 8)
        let fit = max(1, Int(room / rowH))
        let shown = systems.count > fit ? Array(systems.prefix(fit - 1)) : systems
        let hidden = systems.count - shown.count
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(p.line).frame(height: DS.Stroke.line)
            ForEach(shown) { s in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        letterBox(s)
                        Text(s.name.uppercased()).font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text2).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(s.condition.label).font(DS.Typeface.micro).tracking(0.7)
                            .foregroundStyle(s.waiting > 0 ? p.accent : p.text3).lineLimit(1)
                        if !narrow {
                            Text(WeatherLayout.pressureText(s.pressure)).font(DS.Typeface.micro).foregroundStyle(p.text3)
                                .monospacedDigit().lineLimit(1)
                        }
                    }
                    droidDots(s.droidIDs, byId: byId, max: narrow ? 10 : 22).padding(.leading, 20)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .frame(height: rowH)
                .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: DS.Stroke.hairline) }
            }
            if hidden > 0 {
                Text("+\(hidden) MORE \(hidden == 1 ? "SYSTEM" : "SYSTEMS")").font(DS.Typeface.micro).tracking(0.7)
                    .foregroundStyle(p.text3).padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .frame(width: ctx.size.width, alignment: .leading)
        .offset(y: top)
    }

    /// Rough chip width in the strip: letter, name in 9pt mono, pressure, up to 6 marks.
    private func stripChipWidth(_ s: WeatherLayout.System) -> CGFloat {
        20 + CGFloat(min(s.name.count, 18)) * 6.2 + 34 + CGFloat(min(s.droidIDs.count, 6)) * 15 + (s.droidIDs.count > 6 ? 22 : 0) + 16
    }

    private func stripRow(_ systems: [WeatherLayout.System], byId: [String: ModeDroid]) -> some View {
        // Chips that fit whole; the rest collapse into "+N" (room kept for the window controls on the right).
        var room = ctx.size.width - 24 - 70 - 90 - 40
        var shown: [WeatherLayout.System] = []
        for s in systems {
            let w = stripChipWidth(s)
            if w > room { break }
            room -= w; shown.append(s)
        }
        let hidden = systems.count - shown.count
        return HStack(spacing: 16) {
            Text("Weather").dsLabel(p.text2).lineLimit(1).fixedSize()
            if systems.isEmpty {
                Text("CLEAR SKIES · NO DROIDS").font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text3).fixedSize()
            }
            ForEach(shown) { s in
                HStack(spacing: 6) {
                    letterBox(s)
                    Text(s.name.count > 18 ? String(s.name.prefix(17)).uppercased() + "…" : s.name.uppercased())
                        .font(DS.Typeface.micro).tracking(0.7).foregroundStyle(p.text2).lineLimit(1)
                    Text(String(s.pressure)).font(DS.Typeface.micro).foregroundStyle(p.text3).monospacedDigit()
                    droidDots(s.droidIDs, byId: byId, max: 6)
                }
                .fixedSize()
            }
            if hidden > 0 {
                Text("+\(hidden)").font(DS.Typeface.micro).foregroundStyle(p.text3).monospacedDigit().fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .frame(width: ctx.size.width, height: ctx.size.height, alignment: .leading)
        .clipped()
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([ModeStatus.waiting, .working, .idle, .error, .done], id: \.self) { s in
                HStack(spacing: 5) {
                    Canvas { g, size in WeatherGlyph.draw(g, s, at: CGPoint(x: size.width / 2, y: size.height / 2), r: 3) }
                        .frame(width: 12, height: 12)
                    Text(s.label).font(DS.Typeface.micro).tracking(0.7).textCase(.uppercase).foregroundStyle(p.text3).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Text("L LOW · NEEDS ATTENTION   H HIGH · CALM").font(DS.Typeface.micro).tracking(0.7)
                .foregroundStyle(p.text3).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(width: ctx.size.width, height: 28, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(p.line).frame(height: DS.Stroke.line) }
        .offset(y: ctx.size.height - 28)
    }

    private func callout(_ d: ModeDroid, chart: WeatherLayout.Chart, markR: CGFloat) -> some View {
        let pt = chart.systems.lazy.compactMap { s in s.system.droidIDs.firstIndex(of: d.id).map { s.stations[$0] } }.first
            ?? CGPoint(x: ctx.size.width / 2, y: ctx.size.height / 2)
        let w: CGFloat = min(210, ctx.size.width - 16)
        let x = min(max(pt.x + 12, 8), ctx.size.width - w - 8)
        let y = sc == .strip ? 4 : (pt.y + 56 > ctx.size.height ? max(pt.y - 52, 0) : pt.y + 12)
        return VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(DS.Typeface.caption).foregroundStyle(p.text).lineLimit(1).truncationMode(.tail)
            Text("\(d.status.label) · \(d.workstream ?? WeatherLayout.noWorkstreamName)")
                .dsLabel(d.status == .waiting ? p.accent : p.text3, size: 9).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(width: w, alignment: .leading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).strokeBorder(p.line, lineWidth: DS.Stroke.line))
        .offset(x: x, y: y)
        .allowsHitTesting(false)
    }
}

/// Station marks that read without colour (design language: dot, ring, hollow, square, check).
enum WeatherGlyph {
    static func draw(_ g: GraphicsContext, _ s: ModeStatus, at p: CGPoint, r: CGFloat) {
        let c = DS.status(s)
        let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        switch s {
        case .working:
            g.fill(dot, with: .color(c))
        case .waiting:
            g.fill(dot, with: .color(c))
            let rr = r * 1.7 + 1
            g.stroke(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: 2 * rr, height: 2 * rr)),
                     with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .butt))
        case .idle:
            g.stroke(Path(ellipseIn: CGRect(x: p.x - r + 0.5, y: p.y - r + 0.5, width: 2 * r - 1, height: 2 * r - 1)),
                     with: .color(DS.Palette.dark.text3), lineWidth: DS.Stroke.line)
        case .error:
            g.stroke(Path(CGRect(x: p.x - r + 0.5, y: p.y - r + 0.5, width: 2 * r - 1, height: 2 * r - 1)),
                     with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: p.x - r, y: p.y))
            check.addLine(to: CGPoint(x: p.x - r * 0.25, y: p.y + r * 0.75))
            check.addLine(to: CGPoint(x: p.x + r, y: p.y - r * 0.8))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round))
        }
    }

    static func workingArc(_ g: GraphicsContext, at p: CGPoint, r: CGFloat, phase: Double) {
        var arc = Path()
        let a = Angle.radians(phase * 2 * .pi)
        arc.addArc(center: p, radius: r + 2.5, startAngle: a, endAngle: a + .degrees(100), clockwise: false)
        g.stroke(arc, with: .color(DS.status(.working)), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .butt))
    }
}

#Preview("Weather · strip") { WeatherView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Weather · column") { WeatherView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Weather · compact") { WeatherView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Weather · regular") { WeatherView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Weather · large") { WeatherView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Weather · 60") { WeatherView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Weather · empty") { WeatherView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
