#if os(macOS)
import DroidHUDCore
import SwiftUI

/// One droid: state, title, where it runs, how long, and quick actions.
struct SessionCard: View {
    @EnvironmentObject var store: HUDStore
    var session: DroidSession
    var compact = false
    var isSelected = false
    @Environment(\.hudTheme) private var theme
    @State private var hovering = false
    @State private var replying = false

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let stateColor = colors.state(session.state)
        VStack(alignment: .leading, spacing: compact ? 3 : 6) {
            headerRow(colors)
            if session.needsInput {
                if let e = session.elicitations.first {
                    ElicitationView(session: session, elicitation: e, compact: compact)
                } else {
                    Label(session.attention?.kind?.label ?? "Waiting for you", systemImage: "hand.raised.fill")
                        .font(colors.font(.caption, weight: .medium)).foregroundStyle(stateColor)
                }
            }
            if !compact {
                chips(colors)
            }
            if replying {
                ReplyField(sessionId: session.id, placeholder: "Message \(session.title)…") { replying = false }
            }
        }
        .padding(compact ? 8 : 12)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(alignment: .leading) {
            // "Waiting on you" is marked by a 2pt orange edge, not an orange outline.
            if session.needsInput {
                UnevenRoundedRectangle(topLeadingRadius: theme.cornerRadius, bottomLeadingRadius: theme.cornerRadius)
                    .fill(stateColor)
                    .frame(width: 2)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .strokeBorder(borderColor(colors), lineWidth: isSelected ? 1.5 : 1)
        )        .overlay {
            if let c = store.celebrations[session.id] {
                CardCelebration(celebration: c).id(c.id)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { store.openInFactory(session.id) }
        .onTapGesture { store.selectedSessionId = session.id }
        .contextMenu { SessionMenu(session: session, onReply: { replying = true }) }
        .animation(.snappy(duration: 0.2), value: session.state)
    }

    private func borderColor(_ colors: ThemeColors) -> Color {
        if isSelected { return colors.text.opacity(0.6) }
        return hovering ? colors.borderStrong : colors.border
    }
    private func headerRow(_ colors: ThemeColors) -> some View {
        HStack(spacing: 8) {
            PulsingDot(state: session.state)
            VStack(alignment: .leading, spacing: 1) {
                titleLine(colors)
                if !compact || store.settings.compactRowsShowRepo {
                    subtitle(colors)
                }
            }
            Spacer(minLength: 4)
            trailing(colors)
        }
        // VoiceOver reads the header as one sentence; prompts, chips and the reply field stay separate.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HUDAccessibility.sessionLabel(session, pinned: store.isPinned(session.id), muted: store.isMuted(session.id),
                                                          workstream: workstreamTitle))
        .accessibilityAddTraits(isSelected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
        .accessibilityAction { store.selectedSessionId = session.id }
        .accessibilityAction(named: "Reply") { replying = true }
        .accessibilityAction(named: "Open in Factory") { store.openInFactory(session.id) }
        .accessibilityAction(named: store.isPinned(session.id) ? "Unpin" : "Pin") { store.togglePin(session.id) }
        .accessibilityAction(named: store.isMuted(session.id) ? "Unmute" : "Mute") { store.toggleMute(session.id) }
    }

    private func titleLine(_ colors: ThemeColors) -> some View {
        HStack(spacing: 4) {
            if session.role == .orchestrator {
                Image(systemName: "square.stack.3d.up").foregroundStyle(colors.secondary).imageScale(.small)
                    .help("Workstream orchestrator")
            }
            Text(store.droidTitles.short(title: session.title,
                                         workstream: session.workstreamId.flatMap { id in store.snapshot.workstreams.first { $0.id == id }?.title }))
                .font(colors.font(size: 13, weight: .medium))
                .foregroundStyle(colors.text)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(session.title)
            if store.isPinned(session.id) {
                Image(systemName: "pin").imageScale(.small).foregroundStyle(colors.secondary)
            }
            if store.isMuted(session.id) {
                Image(systemName: "bell.slash").imageScale(.small).foregroundStyle(colors.secondary)
            }
        }
    }

    @ViewBuilder private func subtitle(_ colors: ThemeColors) -> some View {
        if let text = HUDFormat.sessionSubtitle(session) {
            Text(text)
                .font(colors.font(size: 11))
                .foregroundStyle(colors.tertiary)
                .lineLimit(1)
        }
    }

    @ViewBuilder private func trailing(_ colors: ThemeColors) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            ActivityText(session: session, short: !session.needsInput)
                .hudLabel(colors, size: 10)
                .help(session.waitingSince.map { "Waiting since \(HUDFormat.timeOfDay($0))" } ?? "")
                .foregroundStyle(session.needsInput ? colors.state(.needsInput) : colors.tertiary)
            if hovering && !compact {
                HStack(spacing: 8) {
                    iconButton("arrowshape.turn.up.left", "Reply") { replying.toggle() }
                    iconButton("arrow.up.right", "Open in Factory") { store.openInFactory(session.id) }
                    iconButton(store.isPinned(session.id) ? "pin.slash" : "pin", "Pin") { store.togglePin(session.id) }
                }
                .transition(.opacity)
            }
        }
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).fontWeight(.light) }
            .buttonStyle(.plain)
            .foregroundStyle(ThemeColors(theme: theme).secondary)
            .help(help)
    }

    /// Only chips that carry a signal: linked PRs, an offline computer, or a droid gone quiet.
    @ViewBuilder private func chips(_ colors: ThemeColors) -> some View {
        let hasChips = !session.pullRequests.isEmpty || session.computerOnline == false || isStalled
        if hasChips {
            HStack(spacing: 4) {
                ForEach(session.pullRequests.prefix(2), id: \.self) { pr in
                    Button { if let u = URL(string: pr) { NSWorkspace.shared.open(u) } } label: {
                        Chip(text: HUDFormat.pullRequestLabel(pr))
                    }
                    .buttonStyle(.plain)
                    .help(pr)
                }
                if session.computerOnline == false { Chip(text: "computer offline", tint: colors.danger) }
                if isStalled {
                    Chip(text: quietLabel, tint: colors.danger)
                        .help("No activity since \(HUDFormat.timeOfDay(session.updatedAt)). It may be stuck.")
                }
            }
        }
    }
}
extension SessionCard {
    private var isStalled: Bool {
        guard let stall = store.settings.watch.stallAfter else { return false }
        return session.isStalled(now: Date(), after: stall)
    }


    private var quietLabel: String {
        "quiet \(HUDFormat.shortAge(Date().timeIntervalSince(session.updatedAt)))"
    }

    /// The parent workstream's title, shown on agent cards.
    private var workstreamTitle: String? {
        guard session.role == .agent || session.role == .subagent, let ws = session.workstreamId else { return nil }
        return store.snapshot.workstreams.first { $0.id == ws }?.title
    }
}

/// Context menu shared by cards, rows and the dashboard.
struct SessionMenu: View {
    @EnvironmentObject var store: HUDStore
    var session: DroidSession
    var onReply: (() -> Void)?

    var body: some View {
        Button("Open in Factory") { store.openInFactory(session.id) }
        if let onReply { Button("Reply…", action: onReply) }
        Button(store.isPinned(session.id) ? "Unpin" : "Pin to top") { store.togglePin(session.id) }
        Button(store.isMuted(session.id) ? "Unmute notifications" : "Mute notifications") { store.toggleMute(session.id) }
        Divider()
        Group {
            Button("Copy session ID") { store.copyToPasteboard(session.id, label: "session ID") }
            if let url = store.webURL(for: session.id) { Button("Copy link") { store.copyToPasteboard(url.absoluteString, label: "link") } }
            Button("Copy droidhud:// link") { store.copyToPasteboard(DeepLink.session(session.id).url.absoluteString, label: "deep link") }
        }
        if !session.pullRequests.isEmpty {
            Menu("Pull requests") {
                ForEach(session.pullRequests, id: \.self) { pr in
                    Button(pr) { if let u = URL(string: pr) { NSWorkspace.shared.open(u) } }
                }
            }
        }
        if let ws = session.workstreamId {
            Button("Filter to this workstream") { store.filterText = "ws:\(ws.prefix(8))" }
        }
        if let repo = session.repo { Button("Filter to \(repo)") { store.filterText = "repo:\(repo)" } }
        if session.state == .running || session.state == .queued {
            Divider()
            Button("Interrupt", role: .destructive) { Task { _ = await store.interrupt(session.id) } }
        }
    }
}
#endif
