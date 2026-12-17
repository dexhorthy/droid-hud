import DroidHUDCore
import SwiftUI

enum ZenMode {
    static let descriptor = ModeDescriptor(
        id: "zen", name: "Zen", blurb: "A quiet field of thin rings. Orange only when a droid needs you.",
        symbol: "circle.dotted", category: .ambient, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(ZenModeView(ctx: $0)) })
}

struct ZenModeView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var waiting: Int { ctx.droids.filter { $0.status == .waiting }.count }

    private var maxDiameter: Double {
        let base: Double
        switch ctx.sizeClass {
        case .strip: base = 22
        case .column, .compact: base = 36
        case .regular: base = 48
        case .large: base = 56
        }
        return ctx.droids.count == 1 ? base * 1.5 : base
    }

    var body: some View {
        Group {
            if ctx.sizeClass == .strip { strip } else { field }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ctx.palette.bg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Zen. \(ZenLayout.tally(total: ctx.droids.count, hidden: 0)). "
                            + ZenLayout.caption(waiting: waiting, total: ctx.droids.count))
    }

    // MARK: Layouts

    private var field: some View {
        let pad = ctx.sizeClass == .compact || ctx.sizeClass == .column ? DS.space(3) : DS.space(4)
        return VStack(spacing: DS.space(2)) {
            rings
            HStack(spacing: DS.space(2)) {
                captionText
                Spacer(minLength: DS.space(2))
                tallyText
            }
            .frame(height: 16)
        }
        .padding(pad)
    }

    private var strip: some View {
        GeometryReader { geo in
            HStack(spacing: DS.space(4)) {
                if geo.size.width >= 400 {
                    VStack(alignment: .leading, spacing: DS.space(1)) {
                        captionText
                        tallyText
                    }
                    .frame(width: 132, alignment: .leading)
                }
                rings
            }
            .padding(.horizontal, DS.space(4))
            .padding(.vertical, DS.space(1))
        }
    }

    // MARK: Pieces

    private var rings: some View {
        GeometryReader { geo in
            let all = ctx.droids
            let w = Double(geo.size.width), h = Double(geo.size.height)
            let probe = ZenLayout.grid(count: all.count, width: w, height: h, maxDiameter: maxDiameter)
            let keep = ZenLayout.visible(waiting: all.map { $0.status == .waiting }, capacity: probe.count)
            let shown = keep.map { all[$0] }
            if all.isEmpty {
                Circle()
                    .stroke(ctx.palette.faint, lineWidth: DS.Stroke.hairline)
                    .frame(width: maxDiameter, height: maxDiameter)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ZenField(droids: shown, grid: probe, hovered: hovered, reduceMotion: ctx.reduceMotion, palette: ctx.palette)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p): hovered = probe.index(at: p).map { shown[$0].id }
                        case .ended: hovered = nil
                        }
                    }
                    .gesture(SpatialTapGesture().onEnded { v in
                        if let i = probe.index(at: v.location) { ctx.open(shown[i].id) }
                    })
            }
        }
    }

    /// The hovered droid's title, the only droid's title, or the quiet summary.
    @ViewBuilder private var captionText: some View {
        if let d = focusDroid {
            Text(d.title)
                .font(ctx.palette.sans(11))
                .foregroundStyle(ctx.palette.text2)
                .lineLimit(1)
                .truncationMode(.tail)
        } else {
            Text(ZenLayout.caption(waiting: waiting, total: ctx.droids.count))
                .dsLabel(waiting > 0 ? ctx.palette.accent : ctx.palette.faint, in: ctx.palette)
                .lineLimit(1)
        }
    }

    @ViewBuilder private var tallyText: some View {
        if let d = focusDroid {
            Text(Self.statusWord(d.status))
                .dsLabel(d.status == .waiting ? ctx.palette.accent : ctx.palette.text3, in: ctx.palette)
                .lineLimit(1)
        } else if !ctx.droids.isEmpty {
            let all = ctx.droids.count
            Text(ZenLayout.tally(total: all, hidden: hiddenCount))
                .dsLabel(ctx.palette.faint, in: ctx.palette)
                .lineLimit(1)
        }
    }

    private var focusDroid: ModeDroid? {
        if let id = hovered, let d = ctx.droids.first(where: { $0.id == id }) { return d }
        return ctx.droids.count == 1 ? ctx.droids[0] : nil
    }

    /// Droids with no ring at the window's current size (needs the ring area, so it is measured against `ctx.size`).
    private var hiddenCount: Int {
        let s = ctx.size
        let area = ctx.sizeClass == .strip
            ? (Double(s.width) - (s.width >= 400 ? 132 + 48 : 32), Double(s.height) - 8)
            : (Double(s.width) - 32, Double(s.height) - 32 - 24)
        return ZenLayout.grid(count: ctx.droids.count, width: area.0, height: area.1, maxDiameter: maxDiameter).hidden
    }

    static func statusWord(_ s: ModeStatus) -> String {
        switch s {
        case .waiting: return "needs you"
        case .working: return "working"
        case .idle: return "idle"
        case .error: return "error"
        case .done: return "done"
        }
    }
}

/// The ring field, drawn in one Canvas so 60 droids cost one layer.
private struct ZenField: View {
    let droids: [ModeDroid]
    let grid: ZenLayout.Grid
    let hovered: String?
    let reduceMotion: Bool
    let palette: DS.Palette

    var body: some View {
        let animate = !reduceMotion && droids.contains { $0.status == .working }
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animate)) { tl in
            Canvas { gc, _ in
                for (i, d) in droids.enumerated() where i < grid.count {
                    Self.draw(d, at: grid.center(i), diameter: grid.diameter, hovered: d.id == hovered,
                              now: tl.date, reduceMotion: reduceMotion, palette: palette, in: &gc)
                }
            }
        }
        .help(droids.first { $0.id == hovered }.map { "\($0.title) · \(ZenModeView.statusWord($0.status))" } ?? "")
    }

    static func draw(_ d: ModeDroid, at c: CGPoint, diameter: Double, hovered: Bool, now: Date,
                     reduceMotion: Bool, palette p: DS.Palette, in gc: inout GraphicsContext) {
        let r = CGFloat(diameter / 2)
        let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        switch d.status {
        case .waiting:
            gc.stroke(circle, with: .color(p.accent), lineWidth: DS.Stroke.line)
            let dot = max(1.5, r * 0.22)
            gc.fill(Path(ellipseIn: CGRect(x: c.x - dot, y: c.y - dot, width: 2 * dot, height: 2 * dot)),
                    with: .color(p.accent))
        case .working:
            gc.stroke(circle, with: .color(p.line), lineWidth: DS.Stroke.hairline)
            let start = ZenLayout.arcStart(id: d.id, now: now, reduceMotion: reduceMotion)
            let length = min(max(d.progress ?? 0.25, 0.04), 1)
            var arc = Path()
            arc.addArc(center: c, radius: r, startAngle: .degrees(-90 + start * 360),
                       endAngle: .degrees(-90 + (start + length) * 360), clockwise: false)
            gc.stroke(arc, with: .color(p.text2), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .butt))
        case .error:
            gc.stroke(circle, with: .color(p.error), lineWidth: DS.Stroke.line)
        case .done:
            gc.stroke(circle, with: .color(p.text3), lineWidth: DS.Stroke.hairline)
        case .idle:
            gc.stroke(circle, with: .color(p.faint), style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: [2, 3]))
        }
        if hovered {
            let h = r + 3
            gc.stroke(Path(ellipseIn: CGRect(x: c.x - h, y: c.y - h, width: 2 * h, height: 2 * h)),
                      with: .color(p.lineStrong), lineWidth: DS.Stroke.line)
        }
    }
}

private func zenPreview(_ size: HUDSizeClass, count: Int = 12, palette: DS.Palette = .dark) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count), palette: palette)
    return ZenModeView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Zen · strip") { zenPreview(.strip) }
#Preview("Zen · column") { zenPreview(.column) }
#Preview("Zen · compact") { zenPreview(.compact) }
#Preview("Zen · regular") { zenPreview(.regular) }
#Preview("Zen · large") { zenPreview(.large) }
#Preview("Zen · large · 60") { zenPreview(.large, count: 60) }
#Preview("Zen · regular · 1") { zenPreview(.regular, count: 1) }
#Preview("Zen · regular · empty") { zenPreview(.regular, count: 0) }
#Preview("Zen · regular · light") { zenPreview(.regular, palette: .light) }
