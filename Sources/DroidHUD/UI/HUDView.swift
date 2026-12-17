#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Content of the floating HUD panel.
struct HUDRootView: View {
    @EnvironmentObject var store: HUDStore
    var onClose: () -> Void
    @FocusState private var focused: Bool
    @State private var showFilter = false

    var body: some View {
        let theme = store.theme
        let colors = ThemeColors(theme: theme)
        GeometryReader { geo in
            let sizeClass = HUDSizeClass(size: geo.size)
            ZStack(alignment: .bottom) {
                layout(sizeClass, mode: store.currentMode, colors: colors)
                if let toast = store.toast, sizeClass != .strip { ToastView(toast: toast).padding(.bottom, 8) }
                if store.allClearFlash, sizeClass == .regular || sizeClass == .large {
                    AllClearConfetti()
                    AllClearBanner().transition(.scale.combined(with: .opacity))
                }
                AttractCaption(attract: store.attract)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onAppear { store.attract.sizeClass = sizeClass }
            .onChange(of: sizeClass) { _, c in store.attract.sizeClass = c }
        }
        .background { ModeShortcuts() }
        .background { HUDBackdrop(theme: theme) }
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 4))
        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius + 4)
            .stroke(theme.isFlat ? colors.border : colors.accent.opacity(theme.glow ? 0.6 : 0.18), lineWidth: theme.style.borderWidth))
        .animation(.hud(store.effectiveMotion), value: store.settings.hudModeId)
        .hudTheme(theme)
        .hudVisuals()
        .preferredColorScheme(theme.prefersDark ? .dark : .light)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: ["j", "k", "o", "p", "m", "f", "c", "a", "/"], phases: .down) { press in
            handleKey(press.characters)
        }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.escape) {
            if showFilter { showFilter = false; store.filterText = ""; return .handled }
            if store.selectedSessionId != nil { store.selectedSessionId = nil; return .handled }
            return .ignored
        }
        .animation(.easeInOut(duration: 0.2), value: store.toast)
        .animation(.spring(duration: 0.4), value: store.allClearFlash)
        // Any hover or key press holds attract mode on the current view.
        .onContinuousHover { phase in store.attract.hover(phase != .ended) }
        .onKeyPress(phases: .down) { _ in store.attract.interact(); return .ignored }
    }

    /// Chrome around the selected mode. Big windows keep the full header; small ones get a one-line
    /// bar; a strip gives the mode the whole height and keeps only the switcher and close buttons.
    @ViewBuilder
    private func layout(_ sizeClass: HUDSizeClass, mode: ModeDescriptor, colors: ThemeColors) -> some View {
        switch sizeClass {
        case .regular, .large:
            VStack(spacing: 0) {
                HUDHeader(onClose: onClose, showFilter: $showFilter)
                if !store.hudSessions.isEmpty {
                    ConnectionNoticeBar().padding(.horizontal, 10).padding(.bottom, 6)
                }
                filterField
                ModeHost(mode: mode, windowClass: sizeClass)
            }
        case .column, .compact:
            VStack(spacing: 0) {
                SlimHUDBar(onClose: onClose)
                filterField
                ModeHost(mode: mode, windowClass: sizeClass)
            }
        case .strip:
            HStack(spacing: 0) {
                ModeHost(mode: mode, windowClass: sizeClass)
                HStack(spacing: 8) {
                    ModeSwitcherMenu(tint: colors.secondary)
                    closeButton(colors)
                }
                .padding(.horizontal, 10)
            }
        }
    }

    @ViewBuilder private var filterField: some View {
        if showFilter {
            TextField("Filter: is:running repo:web …", text: $store.filterText)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .padding(.horizontal, 10).padding(.bottom, 6)
        }
    }

    private func closeButton(_ colors: ThemeColors) -> some View {
        Button(action: onClose) { Image(systemName: "xmark") }
            .buttonStyle(.plain)
            .foregroundStyle(colors.secondary)
            .help("Hide HUD (\(store.settings.hudHotkey.display))")
    }

    private func handleKey(_ chars: String) -> KeyPress.Result {
        let selected = store.selectedSessionId
        switch chars {
        case "j": move(1)
        case "k": move(-1)
        case "o": if let id = selected { store.openInFactory(id) }
        case "p": if let id = selected { store.togglePin(id) }
        case "m": if let id = selected { store.toggleMute(id) }
        case "a": if let id = selected { Task { await store.allowOnce(id) } }
        case "c": store.stepMode(by: 1)
        case "f", "/": showFilter = true
        default: return .ignored
        }
        return .handled
    }

    private func move(_ delta: Int) {
        let ids = store.hudSessions.map(\.id)
        if let next = ListNavigation.move(in: ids, from: store.selectedSessionId, by: delta) {
            store.selectedSessionId = next
        }
    }
}

/// One-line header for column and compact windows: brand, connection, view switcher, close.
struct SlimHUDBar: View {
    @EnvironmentObject var store: HUDStore
    var onClose: () -> Void
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let needs = store.stats.needsInput
        HStack(spacing: 8) {
            // A narrow column can't fit everything: drop the source label, then the brand; never cut the count.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { brand(colors); sourceLabel(colors); needsLabel(needs, colors) }
                HStack(spacing: 8) { brand(colors); needsLabel(needs, colors) }
                if needs > 0 { needsLabel(needs, colors) } else { brand(colors) }
                Color.clear.frame(width: 0, height: 0)
            }
            Spacer(minLength: 4)
            ModeSwitcherMenu(tint: colors.secondary)
            Button(action: onClose) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .foregroundStyle(colors.secondary)
                .help("Hide HUD (\(store.settings.hudHotkey.display))")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func brand(_ colors: ThemeColors) -> some View {
        Text(theme.style.brandTitle)
            .font(colors.font(size: 10, weight: .medium, mono: true))
            .tracking(1.2)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(colors.accent)
            .accessibilityAddTraits(.isHeader)
    }

    /// "LIVE" with a running-green dot on real data, "DEMO" in grey in demo mode, nothing otherwise
    /// (the connection problems have their own badge in the wider header).
    @ViewBuilder private func sourceLabel(_ colors: ThemeColors) -> some View {
        switch store.connection {
        case .live:
            HStack(spacing: 4) {
                Circle().fill(colors.state(.running)).frame(width: 5, height: 5)
                Text("Live").hudLabel(colors, size: 9).foregroundStyle(colors.secondary)
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
        case .demo:
            Text("Demo").hudLabel(colors, size: 9).foregroundStyle(colors.secondary).fixedSize()
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func needsLabel(_ needs: Int, _ colors: ThemeColors) -> some View {
        if needs > 0 {
            Text("\(needs) need you").hudLabel(colors, size: 9).foregroundStyle(colors.state(.needsInput))
                .lineLimit(1)
                .fixedSize()
        }
    }
}

struct HUDHeader: View {
    @EnvironmentObject var store: HUDStore
    var onClose: () -> Void
    @Binding var showFilter: Bool
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let stats = store.stats
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(theme.style.brandTitle)
                    .font(theme.usesUppercaseLabels ? colors.font(size: 11, weight: .medium, mono: true)
                          : .system(size: colors.scaled(12), weight: .heavy, design: theme.monospaced ? .monospaced : .rounded))
                    .tracking(theme.usesUppercaseLabels ? 1.2 : (theme.style.uppercaseLabels ? 2 : 0.5))
                    .accessibilityAddTraits(.isHeader)
                    .foregroundStyle(colors.secondary)
                Spacer()
                ConnectionBadge(state: store.connection, lastUpdated: store.lastUpdated, staleSince: store.snapshot.staleSince)
                ModeSwitcherMenu(tint: colors.secondary)
                optionsMenu(colors)
                Button(action: onClose) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(colors.secondary)
                    .help("Hide HUD (\(store.settings.hudHotkey.display))")
            }
            // Counters stay on one line: full labels, then short ones, then a status dot and the number.
            HStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    counters(stats, colors, labels: .full)
                    counters(stats, colors, labels: .short)
                    counters(stats, colors, labels: .none)
                }
                Spacer(minLength: 0)
            }
            StateMixBar(snapshot: store.snapshot)
                .accessibilityElement()
                .accessibilityLabel(HUDAccessibility.fleetSummary(store.snapshot))
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func optionsMenu(_ colors: ThemeColors) -> some View {
        Menu {
            Picker("Sort", selection: $store.settings.sort) {
                ForEach(SessionSort.allCases) { Text($0.label).tag($0) }
            }
            Picker("Theme", selection: $store.settings.themeId) {
                ForEach(HUDTheme.all) { Text($0.name).tag($0.id) }
            }
            Toggle("Hide idle droids", isOn: $store.settings.hideIdleInHUD)
            Toggle("Click-through", isOn: $store.settings.clickThrough)
            Divider()
            Menu("Saved filters") {
                Button("Clear filter") { store.filterText = "" }
                ForEach(store.settings.savedFilters) { f in
                    Button(f.name) { store.filterText = f.query; showFilter = true }
                }
            }
            Button("Refresh now") { store.refresh() }
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(colors.secondary)
    }

    enum CounterLabels { case full, short, none }

    private func counters(_ stats: HUDStats, _ colors: ThemeColors, labels: CounterLabels) -> some View {
        let items: [(Int, String, String, DroidState)] = [
            (stats.needsInput, "need you", "need", .needsInput),
            (stats.running, "running", "run", .running),
            (stats.queued, "queued", "queue", .queued),
            (stats.idle, "idle", "idle", .idle),
        ]
        // No zero counters: "0 need you" or "0 queued" reads as something to check when there is nothing.
        return HStack(spacing: labels == .full ? 14 : 10) {
            ForEach(items.filter { $0.0 > 0 }, id: \.1) { n, full, short, state in
                counter(n, full, state, colors, shown: labels == .full ? full : (labels == .short ? short : nil))
            }
        }
        .fixedSize()
    }

    private func counter(_ n: Int, _ label: String, _ state: DroidState, _ colors: ThemeColors, shown: String?) -> some View {
        Button {
            store.filterText = n > 0 && store.filterText.isEmpty ? state.filterQuery : ""
        } label: {
            HStack(alignment: shown == nil ? .center : .firstTextBaseline, spacing: 5) {
                if shown == nil { StatusRing(state: state, size: 6) }
                // Only "need you" takes the accent; the other counts stay ink so orange keeps one meaning.
                Text("\(n)")
                    .font(colors.font(size: 20, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(state == .needsInput ? colors.state(state) : colors.text)
                    .contentTransition(.numericText())
                if let shown {
                    Text(shown).hudLabel(colors, size: 9).foregroundStyle(colors.tertiary).lineLimit(1)
                }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(.plain)
        .help("Filter to \(label)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HUDAccessibility.counterLabel(n, state: state))
        .accessibilityHint(n > 0 ? "Shows only these droids" : "")
    }
}

struct ExpandedHUDList: View {
    @EnvironmentObject var store: HUDStore
    var namespace: Namespace.ID
    @Environment(\.hudVisuals) private var visuals

    private var cardTransition: AnyTransition {
        let insertion: AnyTransition = visuals.motion == .off ? .opacity : .move(edge: .top).combined(with: .opacity)
        return .asymmetric(insertion: insertion, removal: .opacity)
    }

    var body: some View {
        let sessions = store.hudSessions
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    if sessions.isEmpty { EmptyHUDState() }
                    ForEach(sessions.prefix(max(store.settings.hudMaxRows, 1) * 4)) { s in
                        SessionCard(session: s, isSelected: store.selectedSessionId == s.id)
                            .matchedGeometryEffect(id: s.id, in: namespace)
                            .transition(cardTransition)
                            .id(s.id)
                    }
                }
                .animation(.hud(visuals.motion), value: sessions.map(\.id))
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .onChange(of: store.selectedSessionId) { _, id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }
}

/// One line per droid, for a small always-visible strip.
struct CompactHUDList: View {
    @EnvironmentObject var store: HUDStore
    var namespace: Namespace.ID
    /// Rows to show before "+N more"; nil shows every droid (the caller scrolls).
    var rowLimit: Int?
    @Environment(\.hudTheme) private var theme
    @Environment(\.hudVisuals) private var visuals

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let sessions = Array(store.hudSessions.prefix(rowLimit ?? .max))
        VStack(spacing: 2) {
            if sessions.isEmpty { EmptyHUDState() }
            ForEach(sessions) { s in
                HStack(spacing: 6) {
                    PulsingDot(state: s.state, size: 7)
                    Text(s.title).font(colors.font(.caption, weight: .medium)).foregroundStyle(colors.text).lineLimit(1)
                    Spacer(minLength: 4)
                    if s.needsInput {
                        Text(s.attention?.kind == .permission ? "APPROVE" : "ANSWER")
                            .font(theme.usesUppercaseLabels ? colors.font(size: 9, weight: .medium, mono: true) : .system(size: 9, weight: .heavy))
                            .tracking(theme.usesUppercaseLabels ? 0.6 : 0)
                            .foregroundStyle(colors.state(.needsInput))
                    } else if s.isActive {
                        ActivityText(session: s, short: true).font(colors.font(.caption2)).foregroundStyle(colors.state(s.state))
                    } else {
                        RelativeText(date: s.updatedAt).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background {
                    if store.selectedSessionId == s.id {
                        RoundedRectangle(cornerRadius: min(5, theme.cornerRadius)).fill(colors.selection)
                            .matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .matchedGeometryEffect(id: s.id, in: namespace)
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(HUDAccessibility.sessionLabel(s, pinned: store.isPinned(s.id), muted: store.isMuted(s.id)))
                .accessibilityAddTraits(store.selectedSessionId == s.id ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
                .accessibilityAction { store.selectedSessionId = s.id }
                .accessibilityAction(named: "Open in Factory") { store.openInFactory(s.id) }
                .onTapGesture(count: 2) { store.openInFactory(s.id) }
                .onTapGesture { store.selectedSessionId = s.id }
                .contextMenu { SessionMenu(session: s) }
            }
            let hidden = store.hudSessions.count - sessions.count
            if hidden > 0 {
                Text("+\(hidden) more").font(colors.font(.caption2)).foregroundStyle(colors.secondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 8)
        .animation(.hud(visuals.motion), value: store.selectedSessionId)
        .animation(.hud(visuals.motion), value: sessions.map(\.id))
    }
}

/// What a droid list shows when it has nothing to list: a connection problem, a filter that
/// matches nothing, or simply no droids yet.
struct EmptyHUDState: View {
    var surface: HUDSurface = .droids
    var compact = true
    @EnvironmentObject var store: HUDStore

    var body: some View {
        SurfaceEmptyState(surface: surface, hasContent: false, filter: store.filterText, compact: compact)
    }
}

struct AllClearBanner: View {
    @Environment(\.hudTheme) private var theme
    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(spacing: 4) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 34)).foregroundStyle(colors.state(.running))
                .hudGlow(colors.state(.running), enabled: !theme.isFlat, radius: 12)
            if theme.isFlat {
                Text("All droids done").hudLabel(colors, size: 11).foregroundStyle(colors.text)
            } else {
                Text(theme.monospaced ? "ALL CLEAR" : "All droids done")
                    .font(.system(size: 14, weight: .heavy, design: theme.monospaced ? .monospaced : .rounded))
                    .tracking(theme.monospaced ? 3 : 0)
                    .foregroundStyle(colors.text)
            }
        }
        .padding(18)
        .background {
            if theme.isFlat {
                RoundedRectangle(cornerRadius: theme.cornerRadius).fill(colors.panel)
                    .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(colors.border, lineWidth: 1))
            } else {
                RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial)
            }
        }
        .padding(.bottom, 40)
    }
}

/// NSVisualEffectView bridge for the frosted-glass panel background.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}
#endif
