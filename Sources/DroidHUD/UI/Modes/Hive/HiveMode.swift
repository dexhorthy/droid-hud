import DroidHUDCore
import SwiftUI

enum HiveMode {
    static let descriptor = ModeDescriptor(
        id: "hive", name: "Hive", blurb: "A honeycomb: each droid is a cell filling with work, what needs you at the centre.",
        symbol: "hexagon", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(HiveView(ctx: $0)) })
}

struct HiveView: View {
    let ctx: ModeContext
    private var pal: DS.Palette { ctx.palette }
    @State private var hovered: String?

    private var shape: HiveShape {
        switch ctx.sizeClass {
        case .strip: return .band
        case .column: return .column
        default: return .comb
        }
    }

    /// Droids in hive order: what needs you first, so it sits at the centre (or the start of a band).
    private var ranked: [ModeDroid] {
        ctx.droids.sorted {
            let a = HiveLayout.rank(status: $0.status.rawValue), b = HiveLayout.rank(status: $1.status.rawValue)
            if a != b { return a < b }
            return ($0.startedAt ?? .distantFuture, $0.id) < ($1.startedAt ?? .distantFuture, $1.id)
        }
    }

    var body: some View {
        let droids = ranked
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    caption(droids).frame(width: 200, alignment: .leading)
                    comb(droids)
                }
                .padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(1))
            case .column, .compact:
                VStack(alignment: .leading, spacing: DS.space(2)) {
                    header(droids)
                    comb(droids)
                    if ctx.sizeClass == .column { footer(droids) }
                }
                .padding(DS.space(3))
            case .regular, .large:
                VStack(alignment: .leading, spacing: DS.space(3)) {
                    header(droids)
                    comb(droids)
                    if ctx.sizeClass == .large {
                        HStack(alignment: .bottom) {
                            footer(droids)
                            Spacer(minLength: DS.space(2))
                            legend
                        }
                    } else {
                        VStack(alignment: .leading, spacing: DS.space(2)) {
                            footer(droids)
                            legend
                        }
                    }
                }
                .padding(DS.space(4))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pal.bg)
    }

    // MARK: Chrome

    private func header(_ droids: [ModeDroid]) -> some View {
        HStack(spacing: DS.space(2)) {
            Text("Hive").dsLabel(pal.text2, in: pal)
            Spacer(minLength: 0)
            if let d = hovered.flatMap({ id in droids.first { $0.id == id } }) {
                Text(d.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text)
                    .lineLimit(1).truncationMode(.tail)
                Text(d.status.label).dsLabel(ink(d.status), size: 9, in: pal).lineLimit(1).fixedSize()
            } else {
                Text("\(droids.count) / \(HiveLayout.capacity(for: droids.count)) cells")
                    .dsLabel(pal.faint, size: 9, in: pal).monospacedDigit()
            }
        }
    }

    private func caption(_ droids: [ModeDroid]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let d = hovered.flatMap({ id in droids.first { $0.id == id } }) {
                Text(d.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text).lineLimit(1)
                Text(d.status.label).dsLabel(ink(d.status), size: 9, in: pal).lineLimit(1)
            } else {
                Text("Hive").dsLabel(pal.text2, in: pal)
                footer(droids)
            }
        }
    }

    private func footer(_ droids: [ModeDroid]) -> some View {
        let waiting = droids.filter { $0.status == .waiting }.count
        let working = droids.filter { $0.status == .working }.count
        return HStack(spacing: DS.space(2)) {
            Text("\(droids.count) cells").dsLabel(pal.faint, size: 9, in: pal)
            Text("\(working) busy").dsLabel(pal.faint, size: 9, in: pal)
            if waiting > 0 { Text("\(waiting) need you").dsLabel(pal.accent, size: 9, in: pal) }
        }
        .monospacedDigit().lineLimit(1)
    }

    private var legend: some View {
        HStack(spacing: DS.space(3)) {
            ForEach([ModeStatus.waiting, .working, .error, .idle, .done], id: \.self) { s in
                HStack(spacing: 4) {
                    HexShape().stroke(ink(s), lineWidth: 1).frame(width: 8, height: 9)
                    Text(s.label).dsLabel(pal.faint, size: 9, in: pal).lineLimit(1).fixedSize()
                }
            }
        }
    }

    // MARK: Comb

    private func comb(_ droids: [ModeDroid]) -> some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size).insetBy(dx: 1, dy: 1)
            let maxR: CGFloat = ctx.sizeClass == .large ? 40 : (ctx.sizeClass == .strip ? 20 : 32)
            let grid = HiveLayout.grid(droids: droids.count, in: rect, shape: shape, maxRadius: maxR)
            let animate = !ctx.reduceMotion && droids.contains { HiveLayout.hums(isWorking: $0.status == .working, lastActivity: $0.lastActivity, now: ctx.now) }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animate)) { tl in
                Canvas { gc, _ in draw(gc, grid: grid, droids: droids, time: tl.date.timeIntervalSinceReferenceDate) }
            }
            .overlay {
                if droids.isEmpty { Text("Empty hive").dsLabel(pal.faint, size: 9, in: pal) }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    hovered = grid.hitTest(p).flatMap { $0 < droids.count ? droids[$0].id : nil }
                case .ended: hovered = nil
                }
            }
            .onTapGesture(coordinateSpace: .local) { p in
                if let i = grid.hitTest(p), i < droids.count { ctx.open(droids[i].id) }
            }
            .help(hovered.flatMap { id in droids.first { $0.id == id } }.map { "\($0.title) · \($0.status.label)" } ?? "")
        }
    }

    private func draw(_ gc: GraphicsContext, grid: HiveGrid, droids: [ModeDroid], time: TimeInterval) {
        let r = grid.radius
        guard r > 0 else { return }
        let inset = max(0.5, min(2, r * 0.08))
        var frame = Path(), empty = Path()
        for (i, c) in grid.centers.enumerated() where i >= droids.count {
            let hex = Self.hexPath(c, r - inset)
            if i < grid.capacity { empty.addPath(hex) } else { frame.addPath(hex) }
        }
        gc.stroke(frame, with: .color(pal.line.opacity(0.5)), lineWidth: 0.5)
        gc.stroke(empty, with: .color(pal.line), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

        let showLabels = r >= 26
        for (i, d) in droids.enumerated() where i < grid.centers.count {
            let c = grid.centers[i]
            let hex = Self.hexPath(c, r - inset)
            let ink = ink(d.status)
            let isHover = hovered == d.id
            // Honey: a flat fill rising from the cell floor with the droid's progress.
            let level = HiveLayout.fillLevel(progress: d.progress, startedAt: d.startedAt, now: ctx.now,
                                             isDone: d.status == .done)
            let h = 2 * (r - inset)
            let fillRect = CGRect(x: c.x - r, y: c.y + (r - inset) - h * level, width: 2 * r, height: h * level)
            var inner = gc
            inner.clip(to: hex)
            let honey: Color = d.status == .waiting ? pal.accent.opacity(0.16)
                : d.status == .error ? pal.status(.error).opacity(0.12) : pal.text.opacity(d.status == .done ? 0.05 : 0.09)
            inner.fill(Path(fillRect), with: .color(honey))
            if level < 1 {
                var meniscus = Path()
                meniscus.move(to: CGPoint(x: fillRect.minX, y: fillRect.minY))
                meniscus.addLine(to: CGPoint(x: fillRect.maxX, y: fillRect.minY))
                inner.stroke(meniscus, with: .color(ink.opacity(0.35)), lineWidth: 0.5)
            }
            if isHover { inner.fill(hex, with: .color(pal.text.opacity(0.06))) }
            gc.stroke(hex, with: .color(d.status == .working || d.status == .waiting || d.status == .error ? ink : ink.opacity(0.8)),
                      lineWidth: isHover ? 1.5 : 1)
            // Working and recently active: one short arc runs round the cell wall, once every 2.8s.
            if !ctx.reduceMotion, HiveLayout.hums(isWorking: d.status == .working, lastActivity: d.lastActivity, now: ctx.now) {
                let start = HiveLayout.humStart(id: d.id, time: time, period: DS.Motion.workingArcPeriod)
                let pts = HiveLayout.perimeterRun(start: start, length: 0.18, center: c, radius: r - inset)
                var arc = Path()
                arc.addLines(pts)
                gc.stroke(arc, with: .color(pal.status(.working)), style: StrokeStyle(lineWidth: 1.5, lineCap: .butt))
            }
            // Glyph so status reads without colour.
            let gy = showLabels ? c.y - r * 0.3 : c.y
            let g = CGRect(x: c.x - 2.5, y: gy - 2.5, width: 5, height: 5)
            switch d.status {
            case .waiting:
                gc.fill(Path(ellipseIn: g), with: .color(ink))
                gc.stroke(Path(ellipseIn: g.insetBy(dx: -2.5, dy: -2.5)), with: .color(ink), lineWidth: 1)
            case .working: gc.fill(Path(ellipseIn: g), with: .color(ink))
            case .error: gc.stroke(Path(g), with: .color(ink), lineWidth: 1)
            case .idle: gc.stroke(Path(ellipseIn: g), with: .color(ink), lineWidth: 1)
            case .done:
                var check = Path()
                check.move(to: CGPoint(x: c.x - 3, y: gy))
                check.addLine(to: CGPoint(x: c.x - 1, y: gy + 2))
                check.addLine(to: CGPoint(x: c.x + 3, y: gy - 2))
                gc.stroke(check, with: .color(ink), lineWidth: 1)
            }
            if showLabels {
                let maxChars = max(3, Int(r * 1.4 / 5.6))
                let label = Text(HiveLayout.truncate(d.title, maxChars: maxChars))
                    .font(pal.mono(9)).foregroundStyle(isHover ? pal.text : pal.text2)
                gc.draw(label, at: CGPoint(x: c.x, y: c.y + r * 0.12))
                let age = Text(HiveLayout.ageLabel(from: d.startedAt, to: ctx.now).uppercased())
                    .font(pal.mono(8)).foregroundStyle(pal.faint)
                gc.draw(age, at: CGPoint(x: c.x, y: c.y + r * 0.42))
            }
        }
    }

    static func hexPath(_ c: CGPoint, _ r: CGFloat) -> Path {
        var p = Path()
        p.addLines(HiveLayout.corners(center: c, radius: r))
        p.closeSubpath()
        return p
    }

    func ink(_ s: ModeStatus) -> Color {
        switch s {
        case .working: return pal.text2
        case .idle, .done: return pal.faint
        default: return pal.status(s)
        }
    }
}

/// A pointy-top hexagon filling its frame, for legends.
private struct HexShape: Shape {
    func path(in rect: CGRect) -> Path {
        HiveView.hexPath(CGPoint(x: rect.midX, y: rect.midY), min(rect.width / HiveLayout.sqrt3, rect.height / 2))
    }
}

#Preview("Hive · strip") { HiveView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Hive · column") { HiveView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Hive · compact") { HiveView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Hive · regular") { HiveView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Hive · large") { HiveView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
