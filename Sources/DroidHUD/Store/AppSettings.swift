#if os(macOS)
import Foundation
import DroidHUDCore

enum MenuBarStyle: String, Codable, CaseIterable, Identifiable {
    case iconOnly, iconAndCounts, iconAndNeeds
    var id: String { rawValue }
    var label: String {
        switch self {
        case .iconOnly: return "Icon only"
        case .iconAndCounts: return "Icon and running count"
        case .iconAndNeeds: return "Icon and needs-you count"
        }
    }
}

enum HUDCorner: String, Codable, CaseIterable, Identifiable {
    case topRight, topLeft, bottomRight, bottomLeft
    var id: String { rawValue }
    var label: String {
        switch self {
        case .topRight: return "Top right"
        case .topLeft: return "Top left"
        case .bottomRight: return "Bottom right"
        case .bottomLeft: return "Bottom left"
        }
    }
}

/// User preferences, persisted as one JSON blob in UserDefaults. Never holds API keys.
struct AppSettings: Codable, Equatable {
    var themeId = HUDTheme.defaultTheme.id
    var hudOpacity = HUDOpacity.default
    /// Id of the selected HUD view mode (see `ModeRegistry`).
    var hudModeId = "cards"
    /// Last window size preset picked in the view switcher; `free` once the user resizes by hand.
    var hudSizePreset = HUDSizePreset.free
    /// Attract mode: cycle through view modes on a timer.
    var attract = AttractSettings()
    var hudVisible = true
    var clickThrough = false
    var hudOnAllSpaces = true
    var hudCorner = HUDCorner.topRight
    var hudMaxRows = 8
    var hideIdleInHUD = false
    var menuBarStyle = MenuBarStyle.iconAndNeeds
    var pulseMenuBar = true
    var notifications = NotificationSettings()
    var scheduler = PollScheduler()
    var includeSubagents = false
    var maxSessions = 150
    var sort = SessionSort.attention
    var demoMode = false
    var confirmBroadGrants = true
    var celebrateAllClear = true
    var activeProfileId = APIProfile.default.id
    var profiles: [APIProfile] = [APIProfile.default]
    var pinned: Set<String> = []
    var muted: Set<String> = []
    var savedFilters: [SavedFilter] = SavedFilter.defaults
    var hotkeyEnabled = true
    var compactRowsShowRepo = true
    var watch = WatchThresholds()
    var visuals = VisualSettings()
    var hudHotkey = HUDHotkey.default
    /// The first-run window was finished or closed; it doesn't open on its own again.
    var onboardingCompleted = false

    var activeProfile: APIProfile { profiles.first { $0.id == activeProfileId } ?? profiles.first ?? .default }

    static let defaultsKey = "DroidHUD.settings.v1"

    /// Where settings live. `DROIDHUD_DEFAULTS_SUITE` points a test run at its own suite, so a
    /// trial launch (onboarding, error states) leaves the everyday settings untouched.
    static let defaults: UserDefaults = {
        if let suite = ProcessInfo.processInfo.environment["DROIDHUD_DEFAULTS_SUITE"], !suite.isEmpty,
           let d = UserDefaults(suiteName: suite) { return d }
        return .standard
    }()

    /// No settings have been saved yet: this is the app's first launch.
    static var isFirstLaunch: Bool { defaults.data(forKey: defaultsKey) == nil }

    static func load(from defaults: UserDefaults = AppSettings.defaults) -> AppSettings {
        guard let data = defaults.data(forKey: defaultsKey),
              let s = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return s
    }

    func save(to defaults: UserDefaults = AppSettings.defaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }

    private enum LegacyKeys: String, CodingKey { case hudMode }

    // Tolerate settings written by older builds that lack newer keys.
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T {
            do { if let value = try c.decodeIfPresent(T.self, forKey: k) { return value } } catch {}
            return fallback
        }
        themeId = v(.themeId, d.themeId)
        hudOpacity = HUDOpacity.migrate(try? c.decodeIfPresent(Double.self, forKey: .hudOpacity))
        if let id = try? c.decodeIfPresent(String.self, forKey: .hudModeId) {
            hudModeId = id
        } else {
            // Builds before view modes stored "compact" or "expanded" under hudMode.
            let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(String.self, forKey: .hudMode)
            hudModeId = ModeSelection.migrateLegacyHUDMode(legacy)
        }
        hudSizePreset = v(.hudSizePreset, d.hudSizePreset); attract = v(.attract, d.attract)
        hudVisible = v(.hudVisible, d.hudVisible); clickThrough = v(.clickThrough, d.clickThrough)
        hudOnAllSpaces = v(.hudOnAllSpaces, d.hudOnAllSpaces); hudCorner = v(.hudCorner, d.hudCorner)
        hudMaxRows = v(.hudMaxRows, d.hudMaxRows); hideIdleInHUD = v(.hideIdleInHUD, d.hideIdleInHUD)
        menuBarStyle = v(.menuBarStyle, d.menuBarStyle); pulseMenuBar = v(.pulseMenuBar, d.pulseMenuBar)
        notifications = v(.notifications, d.notifications); scheduler = v(.scheduler, d.scheduler)
        includeSubagents = v(.includeSubagents, d.includeSubagents); maxSessions = v(.maxSessions, d.maxSessions)
        sort = v(.sort, d.sort); demoMode = v(.demoMode, d.demoMode); confirmBroadGrants = v(.confirmBroadGrants, d.confirmBroadGrants)
        celebrateAllClear = v(.celebrateAllClear, d.celebrateAllClear); activeProfileId = v(.activeProfileId, d.activeProfileId)
        profiles = v(.profiles, d.profiles); pinned = v(.pinned, d.pinned); muted = v(.muted, d.muted)
        savedFilters = v(.savedFilters, d.savedFilters); hotkeyEnabled = v(.hotkeyEnabled, d.hotkeyEnabled)
        compactRowsShowRepo = v(.compactRowsShowRepo, d.compactRowsShowRepo); watch = v(.watch, d.watch)
        visuals = v(.visuals, d.visuals); hudHotkey = v(.hudHotkey, d.hudHotkey)
        onboardingCompleted = v(.onboardingCompleted, d.onboardingCompleted)
        if profiles.isEmpty { profiles = [.default] }
    }
}

struct SavedFilter: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var query: String

    static let defaults: [SavedFilter] = [
        SavedFilter(name: "Needs me", query: "is:needs"),
        SavedFilter(name: "Running", query: "is:running"),
        SavedFilter(name: "Pinned", query: "is:pinned"),
        SavedFilter(name: "Has PR", query: "is:pr"),
    ]
}
#endif
