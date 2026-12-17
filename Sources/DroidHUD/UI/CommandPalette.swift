#if os(macOS)
import DroidHUDCore
import SwiftUI

/// ⌥⌘K: jump to any droid or run any HUD command by typing.
struct CommandPaletteView: View {
    @EnvironmentObject var store: HUDStore
    var close: () -> Void
    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String?
        let icon: String
        let state: DroidState?
        let run: () -> Void
    }

    var body: some View {
        let theme = store.theme
        let colors = ThemeColors(theme: theme)
        let items = filteredItems
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "command").foregroundStyle(colors.accent)
                TextField("Jump to a droid or run a command…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .medium, design: theme.monospaced ? .monospaced : .rounded))
                    .focused($focused)
                    .onSubmit { activate(items) }
                    .onKeyPress(.downArrow) { selection = min(selection + 1, max(items.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { selection = max(selection - 1, 0); return .handled }
                    .onExitCommand(perform: close)
            }
            .padding(14)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                            HStack(spacing: 10) {
                                if let s = item.state { PulsingDot(state: s) } else {
                                    Image(systemName: item.icon).frame(width: 14).foregroundStyle(colors.accent)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title).font(colors.font(.body, weight: .medium)).foregroundStyle(colors.text).lineLimit(1)
                                    if let sub = item.subtitle {
                                        Text(sub).font(colors.font(.caption)).foregroundStyle(colors.secondary).lineLimit(1)
                                    }
                                }
                                Spacer()
                                if i == selection { Text("↩").foregroundStyle(colors.secondary) }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(i == selection ? colors.accent.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                            .onTapGesture { selection = i; activate(items) }
                            .id(i)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: selection) { _, s in proxy.scrollTo(s) }
            }
        }
        .frame(width: 560, height: 380)
        .background(VisualEffectBackground(material: .hudWindow))
        .background(colors.background.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .hudTheme(theme)
        .preferredColorScheme(theme.prefersDark ? .dark : .light)
        .onAppear { reset() }
        .onReceive(NotificationCenter.default.publisher(for: .paletteOpened)) { _ in reset() }
        .onChange(of: query) { _, _ in selection = 0 }
    }

    private func reset() {
        query = ""
        selection = 0
        focused = true
    }

    private func activate(_ items: [Item]) {
        guard items.indices.contains(selection) else { return }
        close()
        items[selection].run()
    }

    private var commands: [Item] {
        let app = AppDelegate.shared
        var list: [Item] = [
            Item(id: "cmd.toggle", title: store.settings.hudVisible ? "Hide HUD" : "Show HUD", subtitle: "⌥⌘D", icon: "rectangle.on.rectangle", state: nil) { app?.toggleHUD() },
            Item(id: "cmd.dashboard", title: "Open Dashboard", subtitle: nil, icon: "gauge.with.dots.needle.67percent", state: nil) { app?.showDashboard() },
            Item(id: "cmd.next", title: "Jump to next droid that needs me", subtitle: "⌥⌘J", icon: "hand.raised", state: nil) { app?.jumpToNextNeedingSession() },
            Item(id: "cmd.refresh", title: "Refresh now", subtitle: nil, icon: "arrow.clockwise", state: nil) { store.refresh() },
            Item(id: "cmd.mode", title: "Toggle compact HUD", subtitle: nil, icon: "rectangle.compress.vertical", state: nil) {
                store.settings.hudMode = store.settings.hudMode == .compact ? .expanded : .compact
            },
            Item(id: "cmd.click", title: store.settings.clickThrough ? "Disable click-through" : "Enable click-through", subtitle: nil, icon: "cursorarrow.rays", state: nil) {
                store.settings.clickThrough.toggle()
            },
            Item(id: "cmd.demo", title: store.settings.demoMode ? "Exit demo mode" : "Enter demo mode", subtitle: nil, icon: "theatermasks", state: nil) {
                store.settings.demoMode.toggle()
            },
            Item(id: "cmd.settings", title: "Settings…", subtitle: nil, icon: "gearshape", state: nil) { app?.showSettings() },
        ]
        for t in HUDTheme.all {
            list.append(Item(id: "theme.\(t.id)", title: "Theme: \(t.name)", subtitle: nil, icon: "paintpalette", state: nil) { store.settings.themeId = t.id })
        }
        for f in ExportFormat.allCases {
            list.append(Item(id: "export.\(f.rawValue)", title: "Export snapshot as \(f.label)", subtitle: nil, icon: "square.and.arrow.up", state: nil) { store.export(f) })
        }
        for f in store.settings.savedFilters {
            list.append(Item(id: "filter.\(f.id)", title: "Filter: \(f.name)", subtitle: f.query, icon: "line.3.horizontal.decrease.circle", state: nil) {
                store.filterText = f.query
                store.settings.hudVisible = true
            })
        }
        return list
    }

    private var filteredItems: [Item] {
        let sessions = store.snapshot.sessions.map { s in
            Item(id: "s.\(s.id)", title: s.title,
                 subtitle: [s.state.label, s.repo, HUDFormat.model(s.model), HUDFormat.relative(s.updatedAt)].compactMap { $0 }.joined(separator: " · "),
                 icon: "circle", state: s.state) { AppDelegate.shared?.focusSession(s.id) }
        }
        let all = sessions + commands
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Array((sessions.filter { $0.state == .needsInput || $0.state == .running } + commands).prefix(40)) }
        return all
            .compactMap { item -> (Item, Int)? in
                guard let score = FuzzyMatch.score(q, item.title.lowercased() + " " + (item.subtitle ?? "").lowercased()) else { return nil }
                return (item, score)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(40)
            .map(\.0)
    }
}

/// Subsequence fuzzy matching with bonuses for consecutive and word-start hits.
enum FuzzyMatch {
    static func score(_ needle: String, _ haystack: String) -> Int? {
        if haystack.contains(needle) { return 1000 - haystack.count }
        var score = 0
        var hIndex = haystack.startIndex
        var last: String.Index?
        for ch in needle {
            guard let found = haystack[hIndex...].firstIndex(of: ch) else { return nil }
            if let last, haystack.index(after: last) == found { score += 5 }
            if found == haystack.startIndex || haystack[haystack.index(before: found)] == " " { score += 3 }
            score += 1
            last = found
            hIndex = haystack.index(after: found)
        }
        return score
    }
}
#endif
