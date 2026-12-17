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
                            PaletteRow(item: item, isSelected: i == selection, colors: colors)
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
        .background { HUDBackdrop(theme: theme) }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .hudTheme(theme)
        .hudVisuals()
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
            Item(id: "cmd.toggle", title: store.settings.hudVisible ? "Hide HUD" : "Show HUD", subtitle: store.settings.hudHotkey.display, icon: "rectangle.on.rectangle", state: nil) { app?.toggleHUD() },
            Item(id: "cmd.dashboard", title: "Open Dashboard", subtitle: nil, icon: "gauge.with.dots.needle.67percent", state: nil) { app?.showDashboard() },
            Item(id: "cmd.gallery", title: "Open View Gallery", subtitle: nil, icon: "square.grid.3x3", state: nil) { app?.showGallery() },
            Item(id: "cmd.next", title: "Jump to next droid that needs me", subtitle: "⌥⌘J", icon: "hand.raised", state: nil) { app?.jumpToNextNeedingSession() },
            Item(id: "cmd.refresh", title: "Refresh now", subtitle: nil, icon: "arrow.clockwise", state: nil) { store.refresh() },
            Item(id: "cmd.mode", title: "Next HUD view", subtitle: "⌘]", icon: "rectangle.on.rectangle.angled", state: nil) {
                store.stepMode(by: 1)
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
        let sessions: [Item] = store.snapshot.sessions.map { s in
            Item(id: "s.\(s.id)", title: s.title, subtitle: HUDFormat.paletteSubtitle(s), icon: "circle", state: s.state) {
                AppDelegate.shared?.focusSession(s.id)
            }
        }
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            let busy = sessions.filter { $0.state == .needsInput || $0.state == .running }
            return Array((busy + commands).prefix(40))
        }
        return FuzzyMatch.rank(sessions + commands, query: query, limit: 40) { item in
            item.title + " " + (item.subtitle ?? "")
        }
    }
}

private struct PaletteRow: View {
    var item: CommandPaletteView.Item
    var isSelected: Bool
    var colors: ThemeColors

    var body: some View {
        HStack(spacing: 10) {
            if let s = item.state {
                PulsingDot(state: s)
            } else {
                Image(systemName: item.icon).frame(width: 14).foregroundStyle(colors.accent)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(colors.font(.body, weight: .medium)).foregroundStyle(colors.text).lineLimit(1)
                if let sub = item.subtitle {
                    Text(sub).font(colors.font(.caption)).foregroundStyle(colors.secondary).lineLimit(1)
                }
            }
            Spacer()
            if isSelected { Text("↩").foregroundStyle(colors.secondary) }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(isSelected ? colors.selection : .clear, in: RoundedRectangle(cornerRadius: min(6, colors.theme.cornerRadius)))
        .contentShape(Rectangle())
    }
}
#endif
