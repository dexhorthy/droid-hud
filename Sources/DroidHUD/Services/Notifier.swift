#if os(macOS)
import AppKit
import AVFoundation
import DroidHUDCore
import UserNotifications

/// Delivers HUD events as macOS notifications, with actions to approve, reply or open.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let store: HUDStore
    private let speech = AVSpeechSynthesizer()
    weak var actions: AppActions?

    static let needsCategory = "NEEDS_INPUT"
    static let infoCategory = "INFO"

    /// UNUserNotificationCenter crashes when the process has no bundle (e.g. `swift run`).
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    init(store: HUDStore) {
        self.store = store
        super.init()
        guard let center else { return }
        center.delegate = self
        let reply = UNTextInputNotificationAction(identifier: "REPLY", title: "Reply", options: [],
                                                  textInputButtonTitle: "Send", textInputPlaceholder: "Message the droid…")
        let approve = UNNotificationAction(identifier: "APPROVE_ONCE", title: "Allow once", options: [])
        let open = UNNotificationAction(identifier: "OPEN", title: "Open in Factory", options: [.foreground])
        let mute = UNNotificationAction(identifier: "MUTE", title: "Mute this droid", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.needsCategory, actions: [approve, reply, open, mute], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.infoCategory, actions: [open, reply, mute], intentIdentifiers: []),
        ])
    }

    func requestAuthorization() {
        center?.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func handle(_ events: [HUDEvent]) {
        let s = store.settings.notifications
        var soundPlayed = false
        for event in NotificationPolicy.coalesce(events) {
            let decision = NotificationPolicy.decide(event, settings: s, muted: store.settings.muted, pinned: store.settings.pinned)
            guard decision.show, FocusBridge.allows(event, store: store) else { continue }
            post(event)
            if let sound = decision.sound, !soundPlayed {
                SoundPlayer.shared.play(sound, pack: store.soundPack, volume: store.settings.visuals.soundVolume)
                soundPlayed = true
            }
            if s.speak {
                speech.speak(AVSpeechUtterance(string: "\(event.kind.label): \(event.title)"))
            }
        }
    }

    private func post(_ event: HUDEvent) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = event.kind.label
        content.subtitle = event.title
        if let detail = event.detail { content.body = detail }
        content.threadIdentifier = event.sessionId ?? event.kind.rawValue
        let asksForYou = event.kind == .needsInput || event.kind == .waitingTooLong
        content.categoryIdentifier = asksForYou ? Self.needsCategory : Self.infoCategory
        content.interruptionLevel = asksForYou ? .timeSensitive : .active
        if let id = event.sessionId { content.userInfo = ["sessionId": id] }
        center.add(UNNotificationRequest(identifier: event.id.uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let sessionId = response.notification.request.content.userInfo["sessionId"] as? String
        let action = response.actionIdentifier
        let text = (response as? UNTextInputNotificationResponse)?.userText
        Task { @MainActor in
            self.respond(action: action, sessionId: sessionId, text: text)
            completionHandler()
        }
    }

    private func respond(action: String, sessionId: String?, text: String?) {
        guard let id = sessionId else { return }
        switch action {
        case "REPLY":
            if let text, !text.isEmpty { Task { _ = await store.reply(to: id, text: text) } }
        case "APPROVE_ONCE":
            if case .permission(let p)? = store.snapshot.session(id)?.elicitations.first, let once = p.allowOnceOption {
                Task { _ = await store.approve(id, request: p, option: once) }
            } else {
                actions?.focusSession(id)
            }
        case "OPEN":
            store.openInFactory(id)
        case "MUTE":
            if !store.isMuted(id) { store.toggleMute(id) }
        default:
            actions?.focusSession(id)
        }
    }
}
#endif
