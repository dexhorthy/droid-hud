#if os(macOS)
import AppKit
import Combine
import DroidHUDCore
import SwiftUI

/// The menu bar item: an icon that reflects the fleet, live counts, and a pulse when a
/// droid needs you. Left click opens the popover; right click opens a menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let store: HUDStore
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    private var pulseTimer: Timer?
    private var pulsePhase = false
    weak var actions: AppActions?

    init(store: HUDStore) {
        self.store = store
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 400, height: 560)
        popover.contentViewController = NSHostingController(rootView: MenuPopoverView().environmentObject(store))

        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel("Droid HUD")
        }
        store.objectWillChange
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] in self?.render() }
            .store(in: &cancellables)
        render()
    }

    func showPopover() {
        guard let button = item.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = buildMenu()
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func render() {
        guard let button = item.button else { return }
        let snap = store.snapshot
        let needs = snap.count(.needsInput)
        let running = snap.count(.running)
        let symbol: String
        switch store.connection {
        case .noKey, .unauthorized: symbol = "key.slash"
        case .offline: symbol = "antenna.radiowaves.left.and.right.slash"
        default: symbol = needs > 0 ? "exclamationmark.bubble.fill" : (running > 0 ? "dot.radiowaves.left.and.right" : "circle.hexagongrid")
        }
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Droid HUD")?.withSymbolConfiguration(config)
        image?.isTemplate = needs == 0
        button.image = image
        if needs > 0 { button.contentTintColor = NSColor(hex: store.theme.needsInput) } else { button.contentTintColor = nil }

        var title = ""
        switch store.settings.menuBarStyle {
        case .iconOnly: title = ""
        case .iconAndCounts: title = running > 0 ? " \(running)" : ""
        case .iconAndNeeds:
            title = needs > 0 ? " \(needs)" : (running > 0 ? " \(running)" : "")
        }
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
        ])
        button.toolTip = "Droid HUD — " + HUDStats(snapshot: snap).summaryLine + " · " + store.connection.label
        updatePulse(needs > 0 && store.settings.pulseMenuBar)
    }

    private func updatePulse(_ on: Bool) {
        if on, pulseTimer == nil {
            pulseTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let button = self.item.button else { return }
                    self.pulsePhase.toggle()
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.6
                        button.animator().alphaValue = self.pulsePhase ? 0.35 : 1
                    }
                }
            }
        } else if !on, let timer = pulseTimer {
            timer.invalidate()
            pulseTimer = nil
            item.button?.alphaValue = 1
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        let stats = HUDStats(snapshot: store.snapshot)
        let header = NSMenuItem(title: stats.summaryLine, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        for s in store.snapshot.needsInput.prefix(5) {
            menu.addItem(ActionMenuItem(title: "◆ " + HUDFormat.truncate(s.title, 40)) { [weak self] in self?.actions?.focusSession(s.id) })
        }
        if !store.snapshot.needsInput.isEmpty { menu.addItem(.separator()) }
        menu.addItem(ActionMenuItem(title: store.settings.hudVisible ? "Hide HUD" : "Show HUD", key: "d") { [weak self] in self?.actions?.toggleHUD() })
        menu.addItem(ActionMenuItem(title: "Open Dashboard", key: "1") { [weak self] in self?.actions?.showDashboard() })
        menu.addItem(ActionMenuItem(title: "Command Palette…", key: "k") { [weak self] in self?.actions?.showPalette() })
        menu.addItem(ActionMenuItem(title: "Refresh Now", key: "r") { [weak self] in self?.store.refresh() })
        menu.addItem(ActionMenuItem(title: "Copy Today's Digest") { [weak self] in self?.store.copyDigest() })
        let snoozeMenu = NSMenu()
        if store.isSnoozed {
            snoozeMenu.addItem(ActionMenuItem(title: "Resume Notifications") { [weak self] in self?.store.snooze(nil) })
            snoozeMenu.addItem(.separator())
        }
        for option in SnoozeOption.allCases {
            snoozeMenu.addItem(ActionMenuItem(title: option.label) { [weak self] in self?.store.snooze(option) })
        }
        let snoozeTitle = store.settings.notifications.snoozedUntil.flatMap { store.isSnoozed ? "Snoozed Until \(HUDFormat.timeOfDay($0))" : nil }
            ?? "Snooze Notifications"
        let snooze = NSMenuItem(title: snoozeTitle, action: nil, keyEquivalent: "")
        snooze.submenu = snoozeMenu
        menu.addItem(snooze)
        menu.addItem(.separator())
        if store.settings.profiles.count > 1 {
            let sub = NSMenu()
            for p in store.settings.profiles {
                let mi = ActionMenuItem(title: p.name) { [weak self] in self?.store.switchProfile(p.id) }
                mi.state = p.id == store.settings.activeProfileId && !store.settings.demoMode ? .on : .off
                sub.addItem(mi)
            }
            let profiles = NSMenuItem(title: "Account", action: nil, keyEquivalent: "")
            profiles.submenu = sub
            menu.addItem(profiles)
        }
        let demo = ActionMenuItem(title: "Demo Mode") { [weak self] in self?.store.settings.demoMode.toggle() }
        demo.state = store.settings.demoMode ? .on : .off
        menu.addItem(demo)
        let exportMenu = NSMenu()
        for f in ExportFormat.allCases {
            exportMenu.addItem(ActionMenuItem(title: f.label + "…") { [weak self] in self?.store.export(f) })
        }
        let export = NSMenuItem(title: "Export Snapshot", action: nil, keyEquivalent: "")
        export.submenu = exportMenu
        menu.addItem(export)
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Settings…", key: ",") { [weak self] in self?.actions?.showSettings() })
        menu.addItem(ActionMenuItem(title: "Quit Droid HUD", key: "q") { NSApp.terminate(nil) })
        return menu
    }
}

/// NSMenuItem that runs a closure.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(title: String, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
    }
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    @objc private func run() { handler() }
}

/// What windows and controllers can ask the app to do.
@MainActor
protocol AppActions: AnyObject {
    func toggleHUD()
    func showDashboard()
    func showSettings()
    func showPalette()
    func focusSession(_ id: String)
}
#endif
