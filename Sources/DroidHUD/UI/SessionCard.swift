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
        .padding(compact ? 8 : 10)
        .background(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .fill(colors.panel.opacity(theme.isFlat ? 1 : panelOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(borderColor(colors), lineWidth: session.needsInput || isSelected ? 1.5 : 1)
        )
        .hudGlow(stateColor, enabled: theme.glow && session.needsInput, radius: 8)
        .overlay {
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

    private var panelOpacity: Double {
        if isSelected { return 1 }
        return hovering ? 0.9 : 0.7
    }

    private func borderColor(_ colors: ThemeColors) -> Color {
        let stateColor = colors.state(session.state)
        if session.needsInput { return stateColor.opacity(0.8) }
        if isSelected { return colors.accent }
        return theme.isFlat ? colors.border : stateColor.opacity(0.18)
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
                Image(systemName: "square.stack.3d.up.fill").foregroundStyle(colors.accent).imageScale(.small)
                    .help("Workstream orchestrator")
            }
            Text(session.title)
                .font(colors.font(compact ? .callout : .body, weight: .semibold))
                .foregroundStyle(colors.text)
                .lineLimit(1)
            if store.isPinned(session.id) {
                Image(systemName: "pin.fill").imageScale(.small).foregroundStyle(colors.accent)
            }
            if store.isMuted(session.id) {
                Image(systemName: "bell.slash.fill").imageScale(.small).foregroundStyle(colors.secondary)
            }
        }
    }

    @ViewBuilder private func subtitle(_ colors: ThemeColors) -> some View {
        if let text = HUDFormat.sessionSubtitle(session) {
            Text(text)
                .font(colors.font(.caption2))
                .foregroundStyle(colors.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder private func trailing(_ colors: ThemeColors) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Group {
                if session.isActive {
                    ElapsedText(since: session.attention?.since.map(Date.init(epochMillis:)) ?? session.createdAt)
                } else {
                    RelativeText(date: session.updatedAt)
                }
            }
            .font(colors.font(.caption, weight: .medium))
            .foregroundStyle(session.isActive ? colors.state(session.state) : colors.secondary)
            if hovering && !compact {
                HStack(spacing: 6) {
                    iconButton("arrowshape.turn.up.left.fill", "Reply") { replying.toggle() }
                    iconButton("safari", "Open in Factory") { store.openInFactory(session.id) }
                    iconButton(store.isPinned(session.id) ? "pin.slash" : "pin", "Pin") { store.togglePin(session.id) }
                }
                .transition(.opacity)
            } else if let credits = session.credits, !compact {
                Text(HUDFormat.credits(credits)).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
            }
        }
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.plain)
            .foregroundStyle(ThemeColors(theme: theme).accent)
            .help(help)
    }

    @ViewBuilder private func chips(_ colors: ThemeColors) -> some View {
        let hasChips = !session.pullRequests.isEmpty || session.messageCount > 0 || session.computerOnline == false
            || isStalled || workstreamTitle != nil || waitedLabel != nil
        if hasChips {
            HStack(spacing: 4) {
                if let waited = waitedLabel {
                    Chip(text: waited, systemImage: "bell", tint: colors.state(.needsInput))
                        .help(session.waitingSince.map { "Waiting since \(HUDFormat.timeOfDay($0))" } ?? "")
                }
                ForEach(session.pullRequests.prefix(2), id: \.self) { pr in
                    Button { if let u = URL(string: pr) { NSWorkspace.shared.open(u) } } label: {
                        Chip(text: HUDFormat.pullRequestLabel(pr), systemImage: "arrow.triangle.pull", tint: colors.accent)
                    }
                    .buttonStyle(.plain)
                    .help(pr)
                }
                if session.messageCount > 0 { Chip(text: "\(session.messageCount) msgs", systemImage: "bubble.left.and.bubble.right") }
                if session.computerOnline == false { Chip(text: "computer offline", systemImage: "wifi.slash", tint: colors.danger) }
                if isStalled {
                    Chip(text: quietLabel, systemImage: "hourglass", tint: colors.danger)
                        .help("No activity since \(HUDFormat.timeOfDay(session.updatedAt)). It may be stuck.")
                }
                if let title = workstreamTitle {
                    Chip(text: title, systemImage: "square.stack.3d.up")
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

    /// "waiting 12m" once a droid has waited on the user for a minute or more.
    private var waitedLabel: String? {
        guard let waited = session.waited(now: Date()), waited >= 60 else { return nil }
        return "waiting \(HUDFormat.shortAge(waited))"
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
