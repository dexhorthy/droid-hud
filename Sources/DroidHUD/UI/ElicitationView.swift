#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Answer a droid's permission prompt or question without leaving the HUD.
struct ElicitationView: View {
    @EnvironmentObject var store: HUDStore
    var session: DroidSession
    var elicitation: Elicitation
    var compact = false
    @Environment(\.hudTheme) private var theme
    @State private var busy = false
    @State private var pendingBroad: PermissionOption?
    @State private var freeText: [Int: String] = [:]
    @State private var choices: [Int: String] = [:]

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 6) {
            switch elicitation {
            case .permission(let p): permission(p, colors)
            case .askUser(let a): question(a, colors)
            case .unknown(let type, _):
                Label("Waiting on a \(type) prompt — open in Factory to respond", systemImage: "questionmark.circle")
                    .font(colors.font(.caption)).foregroundStyle(colors.secondary)
            }
        }
        .padding(8)
        .background(colors.state(.needsInput).opacity(theme.isFlat ? 0.06 : 0.08), in: RoundedRectangle(cornerRadius: max(2, theme.cornerRadius - 4)))
        .disabled(busy)
        .opacity(busy ? 0.6 : 1)
        .confirmationDialog("Grant broader access?", isPresented: Binding(get: { pendingBroad != nil }, set: { if !$0 { pendingBroad = nil } }),
                            presenting: pendingBroad) { option in
            Button(option.label) { send(option) }
            Button("Cancel", role: .cancel) {}
        } message: { option in
            Text("“\(option.label)” lets \(session.title) do this again without asking.")
        }
    }

    @ViewBuilder private func permission(_ p: PermissionRequest, _ colors: ThemeColors) -> some View {
        ForEach(Array(p.toolUses.prefix(compact ? 1 : 3).enumerated()), id: \.offset) { _, t in
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: icon(for: t.confirmationType)).foregroundStyle(colors.state(.needsInput))
                Text(t.summary)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(colors.text)
                    .lineLimit(compact ? 1 : 3)
                    .textSelection(.enabled)
                if let impact = t.impactLevel {
                    Chip(text: impact, tint: impact == "high" ? colors.danger : colors.state(.needsInput))
                }
            }
        }
        HStack(spacing: 6) {
            ForEach(p.answerableOptions, id: \.value) { option in
                Button(option.label) {
                    if option.isBroadGrant && store.settings.confirmBroadGrants { pendingBroad = option } else { send(option) }
                }
                .buttonStyle(HUDButtonStyle(colors: colors, kind: buttonKind(option), fillHex: fillHex(option)))
                .help(option.value)
            }
            if p.hasOptionsOnlyInFactory {
                Button("More in Factory…") { store.openInFactory(session.id) }
                    .buttonStyle(.link)
                    .controlSize(.small)
                    .help("Some choices for this prompt can only be made in Factory")
            }
        }
        .lineLimit(1)
    }

    @ViewBuilder private func question(_ a: AskUserRequest, _ colors: ThemeColors) -> some View {
        ForEach(a.questions, id: \.index) { q in
            VStack(alignment: .leading, spacing: 4) {
                Text(q.question).font(colors.font(.caption, weight: .semibold)).foregroundStyle(colors.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let ctx = q.context, !compact {
                    Text(ctx).font(colors.font(.caption2)).foregroundStyle(colors.secondary).lineLimit(3)
                }
                FlowRow(spacing: 4) {
                    ForEach(Array(q.options.enumerated()), id: \.offset) { i, opt in
                        let selected = choices[q.index] == opt
                        Button { choices[q.index] = opt; if a.questions.count == 1 { submit(a) } } label: {
                            Text(opt).lineLimit(1)
                        }
                        .buttonStyle(HUDButtonStyle(colors: colors, kind: selected ? .primary : .secondary))
                        .help(q.optionDescriptions?[safe: i] ?? opt)
                    }
                }
                TextField("Or type an answer…", text: Binding(get: { freeText[q.index] ?? "" }, set: { freeText[q.index] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit { submit(a) }
            }
        }
        HStack {
            Button("Send answer") { submit(a) }
                .buttonStyle(HUDButtonStyle(colors: colors))
                .disabled(a.answers(choices: choices, freeText: freeText) == nil)
            Button("Dismiss") {
                busy = true
                Task { _ = await store.dismiss(session.id, request: a); busy = false }
            }
            .buttonStyle(HUDButtonStyle(colors: colors, kind: .secondary))
        }
    }

    /// Allow is the filled button; broad grants and Deny are outlined on flat themes.
    private func buttonKind(_ option: PermissionOption) -> HUDButtonStyle.Kind {
        if option.isBroadGrant { return .secondary }
        if option.isCancel { return theme.isFlat ? .secondary : .primary }
        return .primary
    }

    private func fillHex(_ option: PermissionOption) -> String {
        if option.isCancel { return theme.danger }
        return theme.isFlat ? theme.accent : theme.running
    }

    private func submit(_ a: AskUserRequest) {
        guard let answers = a.answers(choices: choices, freeText: freeText) else { return }
        busy = true
        Task { _ = await store.answer(session.id, request: a, answers: answers); busy = false }
    }

    private func send(_ option: PermissionOption) {
        guard case .permission(let p) = elicitation else { return }
        busy = true
        Task { _ = await store.approve(session.id, request: p, option: option); busy = false }
    }

    private func icon(for type: String?) -> String {
        switch type {
        case "exec": return "terminal"
        case "edit", "apply_patch": return "pencil"
        case "create": return "doc.badge.plus"
        case "mcp_tool": return "puzzlepiece.extension"
        default: return "lock.shield"
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Wraps children onto multiple lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}
#endif
