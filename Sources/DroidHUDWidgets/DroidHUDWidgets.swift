#if os(macOS)
import DroidHUDCore
import SwiftUI
import WidgetKit

@main
struct DroidHUDWidgetBundle: WidgetBundle {
    var body: some Widget {
        NeedsYouWidget()
        FleetWidget()
        DroidBoardWidget()
        WatchDroidWidget()
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            NextDroidControl()
            ToggleHUDControl()
        }
        #endif
    }
}

enum WidgetKind {
    static let needs = "com.dexhorthy.droidhud.widget.needs"
    static let fleet = "com.dexhorthy.droidhud.widget.fleet"
    static let board = "com.dexhorthy.droidhud.widget.board"
    static let watch = "com.dexhorthy.droidhud.widget.watch"
}

/// Reads what the app wrote to the shared App Group container.
enum SharedData {
    static var appGroup: String {
        Bundle.main.object(forInfoDictionaryKey: WidgetSnapshotStore.appGroupInfoKey) as? String ?? WidgetSnapshotStore.defaultAppGroup
    }

    static var store: WidgetSnapshotStore? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup).map(WidgetSnapshotStore.inContainer)
    }

    static func load() -> WidgetSnapshot? { store?.read() }
}

// MARK: Fleet timeline

struct FleetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct FleetProvider: TimelineProvider {
    func placeholder(in context: Context) -> FleetEntry {
        FleetEntry(date: Date(), snapshot: .preview())
    }

    func getSnapshot(in context: Context, completion: @escaping (FleetEntry) -> Void) {
        let now = Date()
        let stored = SharedData.load()
        completion(FleetEntry(date: now, snapshot: context.isPreview ? (stored ?? .preview(now: now)) : stored))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FleetEntry>) -> Void) {
        let now = Date()
        let stored = SharedData.load()
        let dates = stored?.timelineDates(now: now) ?? [now]
        // The app asks for reloads when something changes; this is only a safety net.
        completion(Timeline(entries: dates.map { FleetEntry(date: $0, snapshot: stored) },
                            policy: .after(now.addingTimeInterval(15 * 60))))
    }
}

// MARK: Widgets

struct NeedsYouWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.needs, provider: FleetProvider()) { entry in
            NeedsYouView(entry: entry)
        }
        .configurationDisplayName("Needs You")
        .description("How many droids are waiting on you, and who has waited longest.")
        .supportedFamilies([.systemSmall])
    }
}

struct FleetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.fleet, provider: FleetProvider()) { entry in
            FleetView(entry: entry)
        }
        .configurationDisplayName("Droid Fleet")
        .description("Waiting and running droids, recent activity and today's credits.")
        .supportedFamilies([.systemMedium])
    }
}

struct DroidBoardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.board, provider: FleetProvider()) { entry in
            DroidBoardView(entry: entry)
        }
        .configurationDisplayName("Droid Board")
        .description("Every droid that needs you or is working, with activity and credits.")
        .supportedFamilies([.systemLarge, .systemExtraLarge])
    }
}
#endif

#if !os(macOS)
// WidgetKit is macOS-only here; this stub keeps `swift build` working on Linux.
@main
enum DroidHUDWidgetsUnsupported {
    static func main() { print("Droid HUD widgets need macOS.") }
}
#endif
