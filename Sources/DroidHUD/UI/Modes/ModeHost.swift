import AppKit
import DroidHUDCore
import SwiftUI

private struct HUDStoreKey: EnvironmentKey {
    static let defaultValue: HUDStore? = nil
}

extension EnvironmentValues {
    /// The live store when a mode runs inside the HUD; nil in previews and demo contexts.
    var hudStore: HUDStore? {
        get { self[HUDStoreKey.self] }
        set { self[HUDStoreKey.self] = newValue }
    }
}

extension HUDStore {
    /// The HUD's droids (filtered and sorted as the HUD shows them) as view modes see them.
    var modeDroids: [ModeDroid] {
        let droids = ModeDroid.from(hudSessions, in: snapshot)
        // Live sessions have no progress; the demo world simulates one so progress-based views have data.
        guard let demo = demoWorld?.progressBySession() else { return droids }
        return droids.map { $0.with(progress: demo[$0.id]) }
    }

    var currentMode: ModeDescriptor { ModeRegistry.mode(settings.hudModeId) }

    func selectMode(_ id: String) {
        attract.interact()
        settings.hudModeId = id
    }

    func stepMode(by delta: Int) {
        attract.interact()
        if let next = ModeSelection.step(currentMode.id, ids: ModeRegistry.ids, by: delta) { settings.hudModeId = next }
    }

    /// Select the n-th registered mode (1-based, for ⌘1–⌘9).
    func selectMode(number n: Int) {
        attract.interact()
        let ids = ModeRegistry.ids
        if n >= 1 && n <= ids.count { settings.hudModeId = ids[n - 1] }
    }
}

/// Draws the selected mode into the space it is given.
struct ModeHost: View {
    @EnvironmentObject var store: HUDStore
    let mode: ModeDescriptor
    /// The window's size class; the mode gets the nearest one it supports.
    let windowClass: HUDSizeClass
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.hudTheme) private var theme

    var body: some View {
        // The ZStack lets the old and new mode overlap while they crossfade instead of stacking.
        ZStack {
            content.id(mode.id).transition(.opacity)
        }
    }

    @ViewBuilder private var content: some View {
        let stripFallback = windowClass.needsStripFallback(supported: mode.sizes)
        let shown = stripFallback ? StripMode.descriptor : mode
        if shown.usesEvents {
            EventsReader(feed: store.toolFeed) { frame(shown, stripFallback: stripFallback, events: $0) }
        } else {
            frame(shown, stripFallback: stripFallback, events: [])
        }
    }

    private func frame(_ shown: ModeDescriptor, stripFallback: Bool, events: [ToolEvent]) -> some View {
        GeometryReader { geo in
            let palette = DS.Palette(theme: theme)
            let droids = store.modeDroids
            let ids = Set(droids.map(\.id))
            let ctx = ModeContext(
                droids: droids,
                sizeClass: stripFallback ? .strip : windowClass.nearest(in: mode.sizes),
                size: geo.size,
                now: Date(),
                reduceMotion: systemReduceMotion || store.settings.visuals.effectiveMotion(systemReduceMotion: systemReduceMotion) == .off,
                open: { [weak store] id in store?.openInFactory(id) },
                focus: { [weak store] id in store?.selectedSessionId = id },
                palette: palette,
                events: events.isEmpty ? [] : events.filter { ids.contains($0.sessionId) })
            shown.make(ctx)
                .frame(width: geo.size.width, height: geo.size.height)
                .environment(\.hudStore, store)
                .environment(\.modePalette, palette)
                .environment(\.colorScheme, palette.colorScheme)
        }
    }
}

/// Redraws its content when the tool feed publishes, so only modes that show events pay for it.
private struct EventsReader<Content: View>: View {
    @ObservedObject var feed: ToolEventFeed
    @ViewBuilder let content: ([ToolEvent]) -> Content
    var body: some View {
        content(feed.events)
            .onAppear { feed.acquire() }
            .onDisappear { feed.release() }
    }
}

/// The view switcher: a menu button listing every mode by category, plus window size presets.
struct ModeSwitcherMenu: View {
    @EnvironmentObject var store: HUDStore
    var tint: Color = DS.textDim

    var body: some View {
        let current = store.currentMode
        let modes = ModeRegistry.modes
        Menu {
            ForEach(ModeCategory.allCases, id: \.self) { category in
                let inCategory = modes.enumerated().filter { $0.element.category == category }
                if !inCategory.isEmpty {
                    Section(category.label) {
                        ForEach(inCategory, id: \.element.id) { pair in
                            let index = pair.offset, mode = pair.element
                            Button {
                                store.selectMode(mode.id)
                            } label: {
                                Label(index < 9 ? "\(mode.name)  ⌘\(index + 1)" : mode.name,
                                      systemImage: mode.id == current.id ? "checkmark" : mode.symbol)
                            }
                            .help(mode.blurb)
                        }
                    }
                }
            }
            Divider()
            Button("Next view  ⌘]") { store.stepMode(by: 1) }
            Button("Previous view  ⌘[") { store.stepMode(by: -1) }
            Button("View Gallery…") { AppDelegate.shared?.showGallery() }
            Divider()
            AttractMenuItems()
            Divider()
            Picker("Window size", selection: $store.settings.hudSizePreset) {
                ForEach(HUDSizePreset.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            Image(systemName: current.symbol)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(tint)
        .help("View: \(current.name) (⌘[ / ⌘] to switch)")
        .accessibilityLabel("Switch view, current view \(current.name)")
    }
}

/// Invisible buttons that carry the ⌘1–⌘9, ⌘[ and ⌘] view shortcuts while the HUD is key.
struct ModeShortcuts: View {
    @EnvironmentObject var store: HUDStore

    var body: some View {
        ZStack {
            ForEach(1...9, id: \.self) { n in
                Button("") { store.selectMode(number: n) }
                    .keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
            }
            Button("") { store.stepMode(by: -1) }.keyboardShortcut("[", modifiers: .command)
            Button("") { store.stepMode(by: 1) }.keyboardShortcut("]", modifiers: .command)
        }
        .buttonStyle(.plain)
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A plain one-line droid row in Factory style, for modes and previews that have only a `ModeContext`.
struct ModeDroidRow: View {
    let droid: ModeDroid
    let ctx: ModeContext

    var body: some View {
        Button { ctx.open(droid.id) } label: {
            let p = ctx.palette
            HStack(spacing: DS.space(2)) {
                Circle().fill(p.status(droid.status)).frame(width: 6, height: 6)
                DroidTitle(droid, ctx: ctx)
                Spacer(minLength: DS.space(1))
                Text(droid.status.label).dsType(.label, droid.status == .waiting ? p.accent : p.text2, in: p)
                    .lineLimit(1)
            }
            .padding(.horizontal, DS.space(2))
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(droid.title) · \(droid.status.label)")
    }
}

/// Droids waiting on you in the attention slot at the top, then `ModeDroidRow`s for the rest in a scroll
/// view, with an empty state.
struct ModeDroidList: View {
    let ctx: ModeContext

    var body: some View {
        if ctx.droids.isEmpty {
            Text("No droids").dsType(.label, ctx.palette.text2, in: ctx.palette).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // The slot scrolls with the rows: with many droids waiting it can be taller than the window.
            ScrollView {
                VStack(spacing: 0) {
                    AttentionSlot(ctx: ctx, maxRows: .max)
                    LazyVStack(spacing: 0) {
                        ForEach(ctx.droids.filter { $0.status != .waiting }) { ModeDroidRow(droid: $0, ctx: ctx) }
                    }
                    .padding(DS.space(1))
                }
            }
        }
    }
}
