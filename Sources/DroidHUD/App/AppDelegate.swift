#if os(macOS)
import AppKit
import Carbon.HIToolbox
import Combine
import DroidHUDCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, AppActions {
    static private(set) weak var shared: AppDelegate?

    let store: HUDStore
    private var statusItem: StatusItemController?
    private var hud: HUDPanelController?
    private var notifier: Notifier?
    private var dashboardWindow: NSWindow?
    private var galleryWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var paletteWindow: NSPanel?
    private(set) var integrations: SystemIntegrations?
    private var linkThrottle = DeepLinkThrottle()
    private var cancellables = Set<AnyCancellable>()

    override init() {
        store = HUDStore()
        super.init()
        AppDelegate.shared = self
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make(settingsTarget: self, settingsAction: #selector(showSettingsFromMenu(_:)))
        let hud = HUDPanelController(store: store)
        self.hud = hud
        let status = StatusItemController(store: store)
        status.actions = self
        statusItem = status
        let notifier = Notifier(store: store)
        notifier.actions = self
        notifier.requestAuthorization()
        self.notifier = notifier

        store.onEvents = { [weak notifier] events in notifier?.handle(events) }
        integrations = SystemIntegrations(store: store)
        store.onHUDVisibilityChange = { [weak hud] visible in hud?.setVisible(visible) }
        store.start()
        UpdateController.shared.start(store: store)
        if store.settings.hudVisible { hud.show() }

        registerHotKeys()
        store.$settings.map { HotkeyChoice(enabled: $0.hotkeyEnabled, toggle: $0.hudHotkey) }.removeDuplicates().dropFirst()
            .sink { [weak self] _ in self?.registerHotKeys() }
            .store(in: &cancellables)
        store.$settings.map(\.hudCorner).removeDuplicates().dropFirst()
            .sink { [weak hud] corner in hud?.snap(to: corner) }
            .store(in: &cancellables)

        openRequestedWindows()
        if let step = Self.requestedOnboardingStep() {
            showOnboarding(at: step)
        } else if OnboardingPolicy.shouldShow(completed: store.settings.onboardingCompleted, isFirstLaunch: store.isFirstLaunch,
                                              hasKey: store.hasAnyKey, demoMode: store.settings.demoMode) {
            showOnboarding()
        }
        if ProcessInfo.processInfo.arguments.contains("--gallery") { showGallery() }
    }

    private struct HotkeyChoice: Equatable {
        var enabled: Bool
        var toggle: HUDHotkey
    }

    /// `--show=popover,dashboard,settings,palette` opens those windows at launch, for screenshots and QA.
    private func openRequestedWindows() {
        guard let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--show=") }) else { return }
        let names = arg.dropFirst("--show=".count).split(separator: ",").map(String.init)
        // The status item button has no window frame until the first layout pass.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            for name in names {
                switch name {
                case "dashboard": self.showDashboard()
                case "settings": self.showSettings()
                case "palette": self.showPalette()
                case "popover": self.statusItem?.showPopover()
                default: break
                }
            }
        }
    }

    /// `--onboarding` opens the first-run window at the start; `--onboarding-step=<name>` at a step.
    private static func requestedOnboardingStep() -> OnboardingStep? {
        let args = ProcessInfo.processInfo.arguments
        if let arg = args.first(where: { $0.hasPrefix("--onboarding-step=") }) {
            return OnboardingStep(name: String(arg.dropFirst("--onboarding-step=".count))) ?? .welcome
        }
        return args.contains("--onboarding") ? .welcome : nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboard()
        return true
    }

    // MARK: Hotkeys

    private func registerHotKeys() {
        HotKeyCenter.shared.unregisterAll()
        guard store.settings.hotkeyEnabled else { return }
        let mods = cmdKey | optionKey
        let toggle = store.settings.hudHotkey
        HotKeyCenter.shared.register(key: toggle.carbonKeyCode, modifiers: toggle.carbonModifiers) { [weak self] in self?.toggleHUD() }
        HotKeyCenter.shared.register(key: kVK_ANSI_K, modifiers: mods) { [weak self] in self?.showPalette() }
        HotKeyCenter.shared.register(key: kVK_ANSI_J, modifiers: mods) { [weak self] in self?.jumpToNextNeedingSession() }
        HotKeyCenter.shared.register(key: kVK_ANSI_B, modifiers: mods) { [weak self] in self?.statusItem?.showPopover() }
    }

    // MARK: AppActions

    func toggleHUD() {
        store.settings.hudVisible.toggle()
    }

    func closePopover() {
        NSApp.keyWindow?.performClose(nil)
    }

    func showDashboard() {
        if dashboardWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Droid HUD"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: DashboardView().environmentObject(store))
            window.setFrameAutosaveName("DroidHUD.dashboard")
            if window.frame.origin == .zero { window.center() }
            dashboardWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        dashboardWindow?.makeKeyAndOrderFront(nil)
    }

    func showGallery() {
        if galleryWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1090, height: 760),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "View Gallery"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            // The gallery paints its own theme background (under the titlebar too) and sets the colour scheme,
            // so the window follows theme changes while open.
            let palette = DS.Palette(theme: store.theme)
            window.backgroundColor = NSColor(palette.bg)
            let gallery = ModeGalleryView { [weak self] _ in self?.store.settings.hudVisible = true }
            window.contentView = NSHostingView(rootView: gallery.environmentObject(store))
            window.setFrameAutosaveName("DroidHUD.gallery")
            if window.frame.origin == .zero { window.center() }
            galleryWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        galleryWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettingsFromMenu(_ sender: Any?) { showSettings() }

    func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Droid HUD Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView().environmentObject(store))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// The first-run window. While it's open the app shows in the Dock, so it's easy to get back to.
    func showOnboarding(at step: OnboardingStep = .welcome) {
        if let window = onboardingWindow {
            NotificationCenter.default.post(name: .onboardingGoTo, object: step)
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 540),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Welcome to Droid HUD"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        let view = OnboardingView(start: step, finish: { [weak window] in window?.performClose(nil) })
            .environmentObject(store)
        let hosting = NSHostingView(rootView: view)
        window.contentView = hosting
        // Size to the SwiftUI content before centering so the window is centered at its real height.
        window.setContentSize(hosting.fittingSize)
        window.center()
        onboardingWindow = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === onboardingWindow else { return }
        // Closing counts as done: the window doesn't come back on its own, only from Settings.
        if !store.settings.onboardingCompleted { store.settings.onboardingCompleted = true }
        onboardingWindow = nil
        NSApp.setActivationPolicy(.accessory)
    }

    func snapHUD(to corner: HUDCorner) {
        hud?.snap(to: corner)
    }

    func showPalette() {
        if paletteWindow == nil {
            let panel = HUDPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 380))
            panel.level = .modalPanel
            panel.hidesOnDeactivate = true
            panel.host(CommandPaletteView(close: { [weak panel] in panel?.orderOut(nil) }).environmentObject(store))
            paletteWindow = panel
        }
        guard let panel = paletteWindow else { return }
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: f.maxY - panel.frame.height - f.height * 0.18))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .paletteOpened, object: nil)
    }

    func focusSession(_ id: String) {
        store.selectedSessionId = id
        store.filterText = ""
        if !store.settings.hudVisible { store.settings.hudVisible = true }
        hud?.focus()
    }

    func jumpToNextNeedingSession() {
        guard let next = store.snapshot.nextNeedingSession(after: store.selectedSessionId) else {
            store.showToast("Nobody needs you right now")
            hud?.show()
            return
        }
        focusSession(next.id)
    }

    // MARK: URL scheme

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: string), let link = DeepLink(url: url) else { return }
        switch linkThrottle.admit(link) {
        case .drop: return
        case .handle: handle(link, external: true)
        case .confirm:
            handle(link, external: true)
            linkThrottle.confirmationClosed()
        }
    }

    private func confirmLinkDemo(_ on: Bool?) -> Bool {
        let alert = NSAlert()
        let target = on ?? !store.settings.demoMode
        alert.messageText = target ? "Switch to demo mode?" : "Leave demo mode?"
        alert.informativeText = target ? "A link asked Droid HUD to show simulated droids instead of your real ones."
                                       : "A link asked Droid HUD to go back to your real droids."
        alert.addButton(withTitle: target ? "Use Demo" : "Leave Demo")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Any web page can open a droidhud:// link, so a link never sends a message on its own.
    private func confirmLinkReply(to id: String, text: String) {
        let alert = NSAlert()
        alert.messageText = "Send this message?"
        let title = store.snapshot.session(id)?.title ?? id
        alert.informativeText = "A link asked Droid HUD to send this to “\(title)”:\n\n\(HUDFormat.truncate(text, 600))"
        alert.addButton(withTitle: "Send")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { _ = await store.reply(to: id, text: text) }
    }

    /// `external` is true for links opened by other apps or web pages.
    func handle(_ link: DeepLink, external: Bool = false) {
        switch link {
        case .toggle: toggleHUD()
        case .show: store.settings.hudVisible = true
        case .hide: store.settings.hudVisible = false
        case .dashboard: showDashboard()
        case .refresh: store.refresh()
        case .settings: showSettings()
        case .next: jumpToNextNeedingSession()
        case .needs:
            store.filterText = DroidState.needsInput.filterQuery
            store.settings.hudVisible = true
        case .session(let id): focusSession(id)
        case .open(let id): store.openInFactory(id)
        case .reply(let id, let text):
            focusSession(id)
            if let text, !text.isEmpty { confirmLinkReply(to: id, text: text) }
        case .search(let q):
            showDashboard()
            NotificationCenter.default.post(name: .dashboardSearch, object: q)
        case .filter(let q):
            store.filterText = q
            store.settings.hudVisible = true
        case .demo(let on):
            if external && !confirmLinkDemo(on) { return }
            store.settings.demoMode = on ?? !store.settings.demoMode
        case .theme(let id): store.settings.themeId = HUDTheme.named(id).id
        }
    }
}

extension Notification.Name {
    static let paletteOpened = Notification.Name("DroidHUD.paletteOpened")
    static let dashboardSearch = Notification.Name("DroidHUD.dashboardSearch")
    static let onboardingGoTo = Notification.Name("DroidHUD.onboardingGoTo")
}
#endif
