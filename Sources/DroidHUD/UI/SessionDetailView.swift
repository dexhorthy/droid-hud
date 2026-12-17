#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Full view of one session: metadata, pending prompt, transcript and reply box.
struct SessionDetailView: View {
    @EnvironmentObject var store: HUDStore
    var session: DroidSession
    @State private var messages: [SessionMessage] = []
    @State private var loading = false
    @State private var showToolCalls = false
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 0) {
            header(colors)
                .padding(16)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if session.needsInput, let e = session.elicitations.first {
                            ElicitationView(session: session, elicitation: e)
                        }
                        if loading && messages.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                        ForEach(visibleMessages) { m in
                            MessageBubble(message: m).id(m.id)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: messages.last?.id) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
            }
            Divider()
            ReplyField(sessionId: session.id, placeholder: "Message this droid…") { Task { await load() } }
                .padding(12)
        }
        .background(colors.background)
        .task(id: session.id) { await load() }
        .task(id: session.messageCount) { if !messages.isEmpty { await load() } }
    }

    private var visibleMessages: [SessionMessage] {
        messages.filter { m in
            if m.isToolResultOnly { return false }
            if !showToolCalls && m.content.allSatisfy({ $0.type == "tool_use" }) { return false }
            return !m.plainText.isEmpty
        }
    }

    private func load() async {
        loading = true
        messages = await store.messages(for: session.id, limit: 40)
        loading = false
    }

    @ViewBuilder private func header(_ colors: ThemeColors) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                PulsingDot(state: session.state, size: 11)
                Text(session.title).font(colors.font(.title2, weight: .bold)).foregroundStyle(colors.text).lineLimit(2)
                StateBadge(state: session.state)
                Spacer()
                Toggle("Tool calls", isOn: $showToolCalls).toggleStyle(.switch).controlSize(.mini)
                Button { store.togglePin(session.id) } label: { Image(systemName: store.isPinned(session.id) ? "pin.fill" : "pin") }
                    .help("Pin")
                Button { store.toggleMute(session.id) } label: { Image(systemName: store.isMuted(session.id) ? "bell.slash.fill" : "bell") }
                    .help("Mute notifications")
                Button { store.openInFactory(session.id) } label: { Label("Open", systemImage: "safari") }
                if session.state == .running {
                    Button(role: .destructive) { Task { _ = await store.interrupt(session.id) } } label: { Label("Stop", systemImage: "stop.fill") }
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    meta("Started", HUDFormat.relative(session.createdAt))
                    meta("Updated", HUDFormat.relative(session.updatedAt))
                    meta("Elapsed", HUDFormat.duration(session.elapsed()))
                    meta("Messages", "\(session.messageCount)")
                }
                GridRow {
                    meta("Repo", session.repo ?? "—")
                    meta("Branch", session.branch ?? "—")
                    meta("Model", [HUDFormat.model(session.model), session.reasoningEffort].compactMap { $0 }.joined(separator: " · ").nilIfEmpty ?? "—")
                    meta("Credits", HUDFormat.credits(session.credits))
                }
                GridRow {
                    meta("Computer", session.computerName ?? session.computerId.map { String($0.prefix(8)) } ?? "—")
                    meta("Role", session.role.rawValue.capitalized)
                    meta("Tokens", session.usage.map { HUDFormat.compact($0.totalTokens) } ?? "—")
                    meta("ID", String(session.id.prefix(13)))
                }
            }
        }
    }

    private func meta(_ label: String, _ value: String) -> some View {
        let colors = ThemeColors(theme: theme)
        return VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased()).font(.system(size: 9, weight: .semibold)).foregroundStyle(colors.secondary)
            Text(value).font(colors.font(.caption)).foregroundStyle(colors.text).lineLimit(1).textSelection(.enabled)
        }
    }
}

struct MessageBubble: View {
    var message: SessionMessage
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let isUser = message.role == "user"
        HStack(alignment: .top) {
            if isUser { Spacer(minLength: 40) }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(isUser ? "You" : "Droid").font(.system(size: 10, weight: .bold))
                    if let model = HUDFormat.model(message.modelId) { Text(model).font(.system(size: 10)) }
                    Text(HUDFormat.relative(Date(epochMillis: message.createdAt))).font(.system(size: 10))
                }
                .foregroundStyle(colors.secondary)
                Text(LocalizedStringKey(String(message.plainText.prefix(4000))))
                    .font(colors.font(.callout))
                    .foregroundStyle(colors.text)
                    .textSelection(.enabled)
                    .padding(10)
                    .background(isUser ? colors.accent.opacity(0.18) : colors.panel, in: RoundedRectangle(cornerRadius: 10))
            }
            if !isUser { Spacer(minLength: 40) }
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
#endif
