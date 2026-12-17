#if os(macOS)
import AppKit
import Combine
import SwiftUI

/// A floating, translucent, always-on-top panel that never steals focus from your editor
/// unless you click into a text field.
final class HUDPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView, .resizable],
                   backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        // Small enough for a one-line strip (900x60) or a narrow column.
        minSize = NSSize(width: 160, height: 44)
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Hosts SwiftUI edge to edge. The panel is titled (so it can resize) with a hidden,
    /// transparent titlebar; left alone, NSHostingView keeps that titlebar's ~28pt as a
    /// safe area and leaves a see-through strip across the top of the panel.
    func host<V: View>(_ view: V) {
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        contentView = host
    }
}

@MainActor
final class HUDPanelController {
    private let store: HUDStore
    private var panel: HUDPanel?
    private var cancellables = Set<AnyCancellable>()
    static let frameName = "DroidHUD.panel"

    init(store: HUDStore) {
        self.store = store
        store.$settings
            .map { ($0.clickThrough, $0.hudOnAllSpaces, $0.hudOpacity) }
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] _ in self?.applySettings() }
            .store(in: &cancellables)
        // dropFirst: show() applies the stored preset when it creates the panel.
        store.$settings
            .map(\.hudSizePreset)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] preset in self?.apply(preset: preset) }
            .store(in: &cancellables)
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func show() {
        let isNew = self.panel == nil
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // The menu only reports preset changes, so a stored preset that the restored frame no longer
        // matches would otherwise stay stuck until another preset is picked. `free` keeps the frame.
        if isNew { apply(preset: store.settings.hudSizePreset) }
        applySettings()
        panel.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    func toggle() {
        store.settings.hudVisible = !isVisible
    }

    func setVisible(_ visible: Bool) { visible ? show() : hide() }

    /// Brings the panel forward and makes it key so the keyboard works in it.
    func focus() {
        show()
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKey()
    }

    func snap(to corner: HUDCorner) {
        if panel == nil { panel = makePanel() }
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let vf = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        let size = panel.frame.size
        let origin: NSPoint
        switch corner {
        case .topRight: origin = NSPoint(x: vf.maxX - size.width, y: vf.maxY - size.height)
        case .topLeft: origin = NSPoint(x: vf.minX, y: vf.maxY - size.height)
        case .bottomRight: origin = NSPoint(x: vf.maxX - size.width, y: vf.minY)
        case .bottomLeft: origin = NSPoint(x: vf.minX, y: vf.minY)
        }
        // An animation started while the panel is off screen is dropped when it is ordered in.
        if panel.isVisible { panel.animator().setFrameOrigin(origin) } else { panel.setFrameOrigin(origin) }
    }

    private func makePanel() -> HUDPanel {
        let panel = HUDPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 520))
        let root = HUDRootView(onClose: { [weak self] in self?.store.settings.hudVisible = false })
            .environmentObject(store)
        panel.host(root)
        if !panel.setFrameUsingName(Self.frameName) {
            self.panel = panel
            snap(to: store.settings.hudCorner)
        }
        panel.setFrameAutosaveName(Self.frameName)
        NotificationCenter.default.publisher(for: NSWindow.didEndLiveResizeNotification, object: panel)
            .sink { [weak self] _ in
                guard let self, self.store.settings.hudSizePreset != .free else { return }
                self.store.settings.hudSizePreset = .free
            }
            .store(in: &cancellables)
        return panel
    }

    /// Resizes the panel to a size preset, keeping the edges nearest its snap corner where they are.
    private func apply(preset: HUDSizePreset) {
        guard let panel, let s = preset.size else { return }
        let old = panel.frame
        let size = NSSize(width: s.width, height: s.height)
        let corner = store.settings.hudCorner
        let keepRight = corner == .topRight || corner == .bottomRight
        let keepTop = corner == .topRight || corner == .topLeft
        var frame = NSRect(x: keepRight ? old.maxX - size.width : old.minX,
                           y: keepTop ? old.maxY - size.height : old.minY,
                           width: size.width, height: size.height)
        if let vf = (panel.screen ?? NSScreen.main)?.visibleFrame {
            frame.size.width = min(frame.width, vf.width)
            frame.size.height = min(frame.height, vf.height)
            frame.origin.x = min(max(frame.minX, vf.minX), vf.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, vf.minY), vf.maxY - frame.height)
        }
        panel.setFrame(frame, display: true, animate: panel.isVisible)
    }

    private func applySettings() {
        guard let panel else { return }
        let s = store.settings
        panel.ignoresMouseEvents = s.clickThrough
        panel.alphaValue = CGFloat(s.hudOpacity)
        var behavior: NSWindow.CollectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        behavior.insert(s.hudOnAllSpaces ? .canJoinAllSpaces : .moveToActiveSpace)
        panel.collectionBehavior = behavior
    }
}
#endif
