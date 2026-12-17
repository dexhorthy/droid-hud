import DroidHUDCore
import SwiftUI

enum TerminalMode {
    static let descriptor = ModeDescriptor(
        id: "terminal", name: "Terminal", blurb: "A live-tailing log of what every droid is doing.",
        symbol: "terminal", category: .data, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(TerminalModeView(ctx: $0)) })
}

struct TerminalModeView: View {
    private var palette: DS.Palette { ctx.palette }
    let ctx: ModeContext
    /// When the view appeared; the log's clock runs from `ctx.now` by the time elapsed since.
    @State private var appeared = Date()
    @State private var hovered: TerminalLine?

    private var isStrip: Bool { ctx.sizeClass == .strip }
    private var isNarrow: Bool { ctx.sizeClass == .column || ctx.sizeClass == .compact }
    private var lineHeight: CGFloat { isStrip ? 15 : 16 }
    private var fontSize: CGFloat { isNarrow ? 10 : 11 }

    var body: some View {
        Group {
            if ctx.reduceMotion {
                content(now: ctx.now)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { tl in
                    content(now: ctx.now.addingTimeInterval(max(0, tl.date.timeIntervalSince(appeared))))
                }
            }
        }
        // Keeps columns aligned if Geist Mono is missing and text falls back to the system font.
        .fontDesign(.monospaced)
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if isStrip {
            HStack(spacing: DS.space(3)) {
                header(now: now).fixedSize()
                Rectangle().fill(palette.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
                log(now: now)
            }
            .padding(.horizontal, DS.space(3))
            .padding(.vertical, DS.space(1))
        } else {
            VStack(spacing: 0) {
                HStack(spacing: DS.space(2)) { header(now: now) }
                    .padding(.horizontal, DS.space(3))
                    .frame(height: 28)
                    .background(palette.surface)
                Rectangle().fill(palette.line).frame(height: DS.hairline)
                log(now: now)
                    .padding(.horizontal, DS.space(3))
                    .padding(.vertical, DS.space(2))
            }
        }
    }

    // MARK: Header

    @ViewBuilder private func header(now: Date) -> some View {
        let waiting = ctx.droids.filter { $0.status == .waiting }.count
        let working = ctx.droids.filter { $0.status == .working }.count
        let errors = ctx.droids.filter { $0.status == .error }.count
        if isStrip {
            VStack(alignment: .leading, spacing: 2) {
                Text("$ tail -f droids.log").font(palette.mono(10)).foregroundStyle(palette.text2).lineLimit(1)
                counts(waiting: waiting, working: working, errors: errors)
            }
        } else {
            Text(isNarrow ? "$ tail -f" : "$ tail -f droids.log").font(palette.mono(10)).foregroundStyle(palette.text2).lineLimit(1)
            Spacer(minLength: DS.space(1))
            counts(waiting: waiting, working: working, errors: errors)
            if ctx.sizeClass == .large {
                Text(Self.clock.string(from: now)).font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.faint)
            }
        }
    }

    private func counts(waiting: Int, working: Int, errors: Int) -> some View {
        HStack(spacing: DS.space(2)) {
            if !isNarrow || waiting == 0 { Text("\(ctx.droids.count) droids").foregroundStyle(palette.text2) }
            if waiting > 0 { Text("\(waiting) need you").foregroundStyle(palette.accent) }
            if !isNarrow { Text("\(working) working").foregroundStyle(palette.text2) }
            if errors > 0 && !isNarrow { Text("\(errors) err").foregroundStyle(palette.status(.error)) }
        }
        .font(palette.mono(10)).monospacedDigit().lineLimit(1)
    }

    // MARK: Log

    private func log(now: Date) -> some View {
        GeometryReader { geo in
            let perEntry = ctx.sizeClass == .column ? 2 : 1
            let rows = TerminalLayout.visibleCount(height: Double(geo.size.height), lineHeight: Double(lineHeight))
            let promptRows = isStrip ? 0 : 1
            let count = max(0, (rows - promptRows) / perEntry)
            let lines = TerminalLayout.lines(ctx.droids, now: now, count: count)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                if ctx.droids.isEmpty {
                    Text("no droids running").font(palette.mono(fontSize)).foregroundStyle(palette.faint)
                        .frame(height: lineHeight)
                }
                let titleW = CGFloat(TerminalLayout.titleWidth(rowWidth: Double(geo.size.width),
                                                               minimum: Double(minTitleWidth)))
                ForEach(lines, id: \.self) { line in row(line, titleWidth: titleW) }
                if promptRows > 0 { prompt }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
            .clipped()
        }
    }

    private var prompt: some View {
        HStack(spacing: 4) {
            Text("$").font(palette.mono(fontSize)).foregroundStyle(palette.text2)
            Rectangle().fill(palette.text2).frame(width: 6, height: fontSize + 1)
        }
        .frame(height: lineHeight)
    }

    private func tagColor(_ s: ModeStatus) -> Color {
        switch s {
        case .waiting: return palette.accent
        case .error: return palette.status(.error)
        case .working: return palette.status(.working)
        default: return palette.faint
        }
    }

    @ViewBuilder private func row(_ line: TerminalLine, titleWidth: CGFloat) -> some View {
        let f = palette.mono(fontSize)
        let time = Text((isNarrow ? Self.shortClock : Self.clock).string(from: line.time))
            .font(f).monospacedDigit().foregroundStyle(palette.faint)
        let tag = Text(line.tag).font(f).foregroundStyle(tagColor(line.status))
            .frame(width: fontSize * 3.2, alignment: .leading)
        let message = Text(line.message).font(f)
            .foregroundStyle(line.status == .waiting ? palette.accent : (line.status == .working ? palette.text2 : palette.text))
        let title = Text(line.title).font(f).foregroundStyle(palette.text)
        Button { ctx.open(line.droidId) } label: {
            Group {
                if ctx.sizeClass == .column {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: DS.space(1) + 2) { time; tag; title.lineLimit(1).truncationMode(.middle) }
                            .frame(height: lineHeight)
                        message.lineLimit(1).truncationMode(.tail).padding(.leading, 36).frame(height: lineHeight)
                    }
                } else {
                    HStack(spacing: DS.space(2)) {
                        if ctx.sizeClass != .compact { time.fixedSize() }
                        tag
                        // Middle truncation keeps the distinctive end of titles that share a prefix.
                        title.lineLimit(1).truncationMode(.middle)
                            .frame(width: titleWidth, alignment: .leading)
                        message.lineLimit(1).truncationMode(.tail)
                    }
                    .frame(height: lineHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovered == line ? palette.hover : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = line } else if hovered == line { hovered = nil }
        }
        .help("\(line.title) · \(line.status.label)")
    }

    private var minTitleWidth: CGFloat {
        switch ctx.sizeClass {
        case .large: return 180
        case .regular: return 120
        case .strip: return 180
        default: return 84
        }
    }

    static let clock: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()
    static let shortClock: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "mm:ss"; return f
    }()
}

#Preview("Terminal · strip") { TerminalModeView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Terminal · column") { TerminalModeView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Terminal · compact") { TerminalModeView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Terminal · regular") { TerminalModeView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Terminal · large") { TerminalModeView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Terminal · empty") { TerminalModeView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Terminal · regular · light") { TerminalModeView(ctx: .demo(.regular, palette: .light)).frame(width: 420, height: 520).background(DS.Palette.light.bg) }
