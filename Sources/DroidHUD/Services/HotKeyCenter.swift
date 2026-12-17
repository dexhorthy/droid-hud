#if os(macOS)
import AppKit
import Carbon.HIToolbox
import DroidHUDCore

extension HUDHotkey {
    var carbonKeyCode: Int {
        switch key {
        case .d: return kVK_ANSI_D
        case .h: return kVK_ANSI_H
        case .period: return kVK_ANSI_Period
        case .space: return kVK_Space
        }
    }

    var carbonModifiers: Int {
        var m = 0
        if modifiers.contains(.command) { m |= cmdKey }
        if modifiers.contains(.option) { m |= optionKey }
        if modifiers.contains(.control) { m |= controlKey }
        if modifiers.contains(.shift) { m |= shiftKey }
        return m
    }
}

/// System-wide keyboard shortcuts via Carbon's RegisterEventHotKey (no accessibility
/// permission required).
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var nextId: UInt32 = 1
    private var eventHandler: EventHandlerRef?

    private init() {}

    /// Registers `key` (a Carbon virtual key code such as `kVK_ANSI_D`) with `modifiers`
    /// (Carbon flags such as `cmdKey | optionKey`). Returns an id for `unregister`.
    @discardableResult
    func register(key: Int, modifiers: Int, handler: @escaping () -> Void) -> UInt32? {
        installHandlerIfNeeded()
        let id = nextId
        nextId += 1
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4448_5544), id: id) // 'DHUD'
        let status = RegisterEventHotKey(UInt32(key), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return nil }
        refs[id] = ref
        handlers[id] = handler
        return id
    }

    func unregisterAll() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
        handlers.removeAll()
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            if status == noErr {
                let id = hotKeyID.id
                DispatchQueue.main.async { HotKeyCenter.shared.fire(id) }
            }
            return noErr
        }, 1, &spec, nil, &eventHandler)
    }
}
#endif
