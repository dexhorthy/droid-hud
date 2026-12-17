#if os(macOS)
import AppKit
import Combine
import CoreSpotlight
import DroidHUDCore
import Security
import UniformTypeIdentifiers
import WidgetKit

/// Integration switches, kept apart from `AppSettings` so they can change without touching it.
enum IntegrationPrefs {
    private static let spotlightKey = "DroidHUD.integrations.spotlight"
    private static let widgetsKey = "DroidHUD.integrations.widgets"

    static var spotlightEnabled: Bool {
        get { UserDefaults.standard.object(forKey: spotlightKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: spotlightKey) }
    }

    static var widgetsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: widgetsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: widgetsKey) }
    }
}

/// Wires the store to widgets and Spotlight. Created once by the app delegate.
@MainActor
final class SystemIntegrations {
    let widgets = WidgetBridge()
    let spotlight = SpotlightIndexer()
    private let store: HUDStore
    private var cancellables = Set<AnyCancellable>()

    init(store: HUDStore) {
        self.store = store
        // @Published fires before the store finishes applying an update; hop to the next run
        // loop turn so snapshot, history and connection are all current.
        store.$snapshot
            .combineLatest(store.$connection.removeDuplicates())
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in self?.publish() }
            .store(in: &cancellables)
        store.$settings.map(\.themeId).removeDuplicates().dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.publish(force: true) }
            .store(in: &cancellables)
    }

    func publish(force: Bool = false) {
        if IntegrationPrefs.widgetsEnabled { widgets.publish(store: store, force: force) }
        if IntegrationPrefs.spotlightEnabled { spotlight.update(store.snapshot, isDemo: store.settings.demoMode) }
    }

    func setSpotlight(_ on: Bool) {
        IntegrationPrefs.spotlightEnabled = on
        if on { spotlight.update(store.snapshot, isDemo: store.settings.demoMode, force: true) } else { spotlight.removeAll() }
    }

    func setWidgets(_ on: Bool) {
        IntegrationPrefs.widgetsEnabled = on
        if on { widgets.publish(store: store, force: true) } else { widgets.clear() }
    }
}

// MARK: Widgets

/// Writes the widget summary into the App Group container and asks WidgetKit to reload when
/// something visible changed.
@MainActor
final class WidgetBridge {
    nonisolated static var appGroup: String {
        Bundle.main.object(forInfoDictionaryKey: WidgetSnapshotStore.appGroupInfoKey) as? String ?? WidgetSnapshotStore.defaultAppGroup
    }

    /// nil when the App Group container isn't available (for example `swift run` without a bundle)
    /// or this build isn't entitled to it.
    nonisolated static var sharedStore: WidgetSnapshotStore? {
        guard Bundle.main.bundleIdentifier != nil, hasAppGroupEntitlement,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else { return nil }
        return WidgetSnapshotStore.inContainer(dir)
    }

    /// Whether this process's signature claims the App Group. Without the claim (ad-hoc builds),
    /// macOS 15+ answers the first write into the group container with an "access data from other
    /// apps" prompt, and the write blocks the main thread until someone answers it.
    nonisolated static var hasAppGroupEntitlement: Bool {
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String]
        else { return false }
        return groups.contains(appGroup)
    }

    private let fileStore = WidgetBridge.sharedStore
    private let writer = DispatchQueue(label: "com.dexhorthy.droidhud.widget-snapshot", qos: .utility)
    private var gate = WidgetReloadGate(minInterval: 60)
    private var lastWrite: Date?
    private var lastSignature: Int?
    private(set) var lastError: String?

    var isAvailable: Bool { fileStore != nil }
    var location: String? { fileStore?.fileURL.path }

    func publish(store: HUDStore, force: Bool = false) {
        guard let fileStore else { return }
        if case .connecting = store.connection, store.snapshot.sessions.isEmpty, !force { return }
        let summary = WidgetSnapshot.make(snapshot: store.snapshot, history: store.history, connection: store.connection,
                                          pinned: store.settings.pinned, muted: store.settings.muted,
                                          thresholds: store.settings.watch, profileName: store.settings.demoMode ? "Demo" : store.activeProfile.name,
                                          themeId: store.settings.themeId)
        let now = Date()
        // Rewrite unchanged data only every 30s, just to keep it from looking stale.
        let changed = summary.contentSignature != lastSignature
        guard force || changed || lastWrite.map({ now.timeIntervalSince($0) >= 30 }) ?? true else { return }
        lastWrite = now
        lastSignature = summary.contentSignature
        let reload = gate.shouldReload(summary, now: now) || force
        // The first touch of an App Group container can block until the user answers macOS's
        // "access data from other apps" prompt, so never write it on the main thread.
        writer.async { [weak self] in
            let failure: String?
            do { try fileStore.write(summary); failure = nil } catch { failure = error.localizedDescription }
            Task { @MainActor in
                guard let self else { return }
                self.lastError = failure
                if failure != nil { self.lastSignature = nil; return }
                if reload {
                    WidgetCenter.shared.reloadAllTimelines()
                    if #available(macOS 26.0, *) { ControlReloader.reload() }
                }
            }
        }
    }

    func clear() {
        guard let fileStore else { return }
        writer.async {
            fileStore.remove()
            Task { @MainActor in WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}

/// ControlCenter only exists in the macOS 26 SDK, so this compiles away with older Xcodes.
enum ControlReloader {
    @available(macOS 26.0, *)
    static func reload() {
        #if compiler(>=6.2)
        ControlCenter.shared.reloadAllControls()
        #endif
    }
}

// MARK: Spotlight

/// Indexes droids and workstreams in Spotlight, sending only what changed.
@MainActor
final class SpotlightIndexer {
    private var indexed: [String: Int] = [:]
    private var lastRun: Date?
    private var didResetIndex = false
    private var indexedDemo: Bool?

    var isAvailable: Bool { CSSearchableIndex.isIndexingAvailable() }
    var count: Int { indexed.count }

    func update(_ snapshot: HUDSnapshot, isDemo: Bool, force: Bool = false) {
        guard isAvailable, Bundle.main.bundleIdentifier != nil, !snapshot.sessions.isEmpty || force else { return }
        let now = Date()
        if !force, let last = lastRun, now.timeIntervalSince(last) < 30 { return }
        lastRun = now
        let index = CSSearchableIndex.default()

        // Start from a clean slate on launch and when switching between demo and real data,
        // so simulated droids never linger in Spotlight.
        if !didResetIndex || indexedDemo != isDemo {
            didResetIndex = true
            indexedDemo = isDemo
            indexed = [:]
            index.deleteSearchableItems(withDomainIdentifiers: [SpotlightIndex.sessionDomain, SpotlightIndex.workstreamDomain]) { _ in }
        }

        let plan = SpotlightIndex.plan(indexed: indexed, current: SpotlightIndex.records(from: snapshot))
        indexed = plan.indexed
        if !plan.delete.isEmpty { index.deleteSearchableItems(withIdentifiers: plan.delete) { _ in } }
        guard !plan.upsert.isEmpty else { return }
        index.indexSearchableItems(plan.upsert.map(item)) { _ in }
    }

    func removeAll() {
        indexed = [:]
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [SpotlightIndex.sessionDomain, SpotlightIndex.workstreamDomain]) { _ in }
    }

    private func item(_ r: SpotlightRecord) -> CSSearchableItem {
        let attrs = CSSearchableItemAttributeSet(contentType: .text)
        attrs.title = r.title
        attrs.displayName = r.title
        attrs.contentDescription = r.detail
        attrs.keywords = r.keywords
        attrs.lastUsedDate = r.updatedAt
        attrs.contentModificationDate = r.updatedAt
        let item = CSSearchableItem(uniqueIdentifier: r.id,
                                    domainIdentifier: r.kind == .session ? SpotlightIndex.sessionDomain : SpotlightIndex.workstreamDomain,
                                    attributeSet: attrs)
        item.expirationDate = Date().addingTimeInterval(30 * 86400)
        return item
    }
}

// MARK: Spotlight results

extension AppDelegate {
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == CSSearchableItemActionType,
              let id = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let link = SpotlightIndex.link(forIdentifier: id) else { return false }
        handle(link)
        return true
    }
}
#endif
