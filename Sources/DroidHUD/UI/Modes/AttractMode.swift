import AppKit
import Combine
import DroidHUDCore
import SwiftUI

/// Attract mode: cycles the HUD through view modes on a timer, like an arcade cabinet.
/// The timing and pause rules live in `AttractCycle`; this drives it from a 1s timer.
@MainActor
final class AttractController: ObservableObject {
    /// What to say for 2s after a switch (the new view's name), nil otherwise.
    @Published private(set) var caption: String?
    @Published private(set) var paused = false
    /// The HUD window's size class, kept current by the HUD so the cycle skips views that don't fit.
    var sizeClass: HUDSizeClass = .regular

    private weak var store: HUDStore?
    private var cycle: AttractCycle?
    private var timer: Timer?
    private var sink: AnyCancellable?
    private var captionToken = 0

    static let captionDuration: TimeInterval = 2

    var isRunning: Bool { cycle != nil }

    func bind(_ store: HUDStore) {
        self.store = store
        sink = store.$settings.map(\.attract.enabled).removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] on in self?.setRunning(on) }
    }

    /// A key press, click or menu pick in the HUD.
    func interact() {
        guard cycle != nil else { return }
        cycle?.interact(at: Date())
        refreshPaused()
    }

    func hover(_ inside: Bool) {
        guard let c = cycle, c.hovering != inside else { return }
        cycle?.hover(inside, at: Date())
        refreshPaused()
    }

    private func setRunning(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on, let store else {
            cycle = nil
            paused = false
            return
        }
        cycle = AttractCycle(now: Date(), waiting: Self.waiting(in: store))
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private static func waiting(in store: HUDStore) -> Set<String> {
        Set(store.modeDroids.lazy.filter { $0.status == .waiting }.map(\.id))
    }

    private func tick() {
        guard let store, var c = cycle else { return }
        let now = Date()
        let favorites = store.settings.attract.modeIds
        // With no picks it cycles the featured views; picks can include any view, "More views" too.
        let pool = AttractCycle.pool(modes: (favorites.isEmpty ? ModeRegistry.featured : ModeRegistry.modes).map { ($0.id, $0.sizes) },
                                     favorites: favorites, sizeClass: sizeClass)
        let decision = c.tick(at: now, current: store.currentMode.id, pool: pool,
                              waitingNow: Self.waiting(in: store), interval: store.settings.attract.effectiveInterval)
        cycle = c
        switch decision {
        case .stay: break
        case .show(let id): show(id, caption: ModeRegistry.mode(id).name)
        case .attention(let id):
            if let id { show(id, caption: "Needs you") } else { flash("Needs you") }
        }
        refreshPaused()
    }

    private func show(_ id: String, caption text: String) {
        guard let store else { return }
        withAnimation(.easeInOut(duration: 0.4)) { store.settings.hudModeId = id }
        flash(text)
    }

    private func flash(_ text: String) {
        captionToken += 1
        let token = captionToken
        withAnimation(.easeOut(duration: 0.2)) { caption = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.captionDuration) { [weak self] in
            guard let self, self.captionToken == token else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.caption = nil }
        }
    }

    private func refreshPaused() {
        let p = cycle?.isPaused(at: Date()) ?? false
        if p != paused { paused = p }
    }
}

/// The mode-name caption shown for a moment after each attract-mode switch.
struct AttractCaption: View {
    @ObservedObject var attract: AttractController

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let text = attract.caption {
                Text(text)
                    .dsLabel(text == "Needs you" ? DS.accent : DS.text)
                    .lineLimit(1)
                    .padding(.horizontal, DS.space(2))
                    .padding(.vertical, DS.space(1))
                    .background(DS.surface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(DS.line, lineWidth: DS.Stroke.line))
                    .padding(DS.space(2))
                    .transition(.opacity)
                    .accessibilityLabel("Showing \(text)")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .allowsHitTesting(false)
    }
}

/// Attract-mode items for the view switcher menu.
struct AttractMenuItems: View {
    @EnvironmentObject var store: HUDStore

    var body: some View {
        let favorites = Set(store.settings.attract.modeIds)
        Toggle("Attract mode (cycle views)", isOn: $store.settings.attract.enabled)
        Picker("Cycle every", selection: $store.settings.attract.interval) {
            ForEach(AttractSettings.intervalChoices, id: \.self) { Text("\(Int($0)) seconds").tag($0) }
        }
        Menu("Cycle through") {
            Toggle("Featured views", isOn: Binding(get: { favorites.isEmpty },
                                              set: { if $0 { store.settings.attract.modeIds = [] } }))
            Divider()
            ForEach(ModeRegistry.modes) { mode in
                Toggle(mode.name, isOn: Binding(
                    get: { favorites.contains(mode.id) },
                    set: { on in
                        var ids = store.settings.attract.modeIds.filter { $0 != mode.id }
                        if on { ids.append(mode.id) }
                        store.settings.attract.modeIds = ids
                    }))
            }
        }
    }
}
