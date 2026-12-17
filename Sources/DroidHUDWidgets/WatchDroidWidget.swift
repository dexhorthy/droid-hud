#if os(macOS)
import AppIntents
import DroidHUDCore
import SwiftUI
import WidgetKit

// MARK: Configuration

/// A droid as the widget configuration picker lists it, read from the shared summary.
struct WatchedDroid: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Droid"
    static var defaultQuery = WatchedDroidQuery()

    var id: String
    var title: String
    var subtitle: String

    init(_ d: WidgetDroid) { id = d.id; title = d.title; subtitle = d.subtitle }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
    }
}

struct WatchedDroidQuery: EntityStringQuery {
    private var droids: [WidgetDroid] { SharedData.load()?.droids ?? [] }

    func entities(for identifiers: [String]) async throws -> [WatchedDroid] {
        droids.filter { identifiers.contains($0.id) }.map(WatchedDroid.init)
    }

    func entities(matching string: String) async throws -> [WatchedDroid] {
        let q = string.lowercased()
        return droids.filter { $0.title.lowercased().contains(q) || ($0.repo?.lowercased().contains(q) ?? false) }.map(WatchedDroid.init)
    }

    func suggestedEntities() async throws -> [WatchedDroid] { droids.map(WatchedDroid.init) }
}

struct WatchDroidConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Watch a Droid"
    static var description = IntentDescription("Follow one droid. Leave it empty to follow whichever droid needs you most.")

    @Parameter(title: "Droid")
    var droid: WatchedDroid?
}

// MARK: Timeline

struct WatchEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    /// The droid that was picked, when it is no longer in the summary.
    let pickedId: String?
    let pickedTitle: String?

    var droid: WidgetDroid? {
        guard let snapshot else { return nil }
        if let pickedId { return snapshot.droids.first { $0.id == pickedId } }
        return snapshot.droids.first
    }
}

struct WatchProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WatchEntry {
        WatchEntry(date: Date(), snapshot: .preview(), pickedId: nil, pickedTitle: nil)
    }

    func snapshot(for configuration: WatchDroidConfiguration, in context: Context) async -> WatchEntry {
        let stored = SharedData.load()
        return WatchEntry(date: Date(), snapshot: context.isPreview ? (stored ?? .preview()) : stored,
                          pickedId: configuration.droid?.id, pickedTitle: configuration.droid?.title)
    }

    func timeline(for configuration: WatchDroidConfiguration, in context: Context) async -> Timeline<WatchEntry> {
        let now = Date()
        let stored = SharedData.load()
        let entries = (stored?.timelineDates(now: now) ?? [now]).map {
            WatchEntry(date: $0, snapshot: stored, pickedId: configuration.droid?.id, pickedTitle: configuration.droid?.title)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60)))
    }
}

struct WatchDroidWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.watch, intent: WatchDroidConfiguration.self, provider: WatchProvider()) { entry in
            WatchDroidView(entry: entry)
        }
        .configurationDisplayName("Watch a Droid")
        .description("One droid's state, how long it has run or waited, and a tap to jump to it.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: View

struct WatchDroidView: View {
    let entry: WatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let p = WidgetPalette(theme: entry.snapshot?.theme ?? .defaultTheme)
        Group {
            if let snapshot = entry.snapshot {
                if let droid = entry.droid {
                    droidView(droid, snapshot, p)
                } else {
                    missing(p)
                }
            } else {
                NoDataView(p: p)
            }
        }
        .droidBackground(p)
    }

    @ViewBuilder private func droidView(_ d: WidgetDroid, _ s: WidgetSnapshot, _ p: WidgetPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(snapshot: s, date: entry.date, p: p, title: entry.pickedId == nil ? "Most urgent" : "Watching")
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: d.state.symbolName).foregroundStyle(p.state(d.state))
                    .shadow(color: p.theme.glow ? p.state(d.state).opacity(0.8) : .clear, radius: 4)
                Text(d.state == .needsInput ? (d.attentionLabel ?? "Needs you") : d.state.label)
                    .font(p.font(12, .bold)).foregroundStyle(p.state(d.state)).lineLimit(1)
            }
            Text(d.title).font(p.font(family == .systemSmall ? 13 : 15, .semibold)).foregroundStyle(p.text)
                .lineLimit(family == .systemSmall ? 3 : 2).privacySensitive()
            if family != .systemSmall, let detail = [d.repo, d.branch].compactMap({ $0 }).joined(separator: " · ").nilIfEmpty {
                Text(detail).font(p.font(11)).foregroundStyle(p.secondary).lineLimit(1)
            }
            Group {
                if let since = d.waitingSince {
                    Text("waiting ") + Text(since, style: .relative)
                } else if d.state == .running || d.state == .queued {
                    Text("running ") + Text(d.startedAt, style: .relative)
                } else {
                    Text("updated ") + Text(d.updatedAt, style: .relative) + Text(" ago")
                }
            }
            .font(p.font(10)).foregroundStyle(p.secondary).lineLimit(1)
        }
        .widgetURL(d.link)
    }

    private func missing(_ p: WidgetPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "checkmark.circle").font(.title2).foregroundStyle(p.state(.idle))
            Text(entry.pickedTitle ?? "Nothing to watch").font(p.font(13, .semibold)).foregroundStyle(p.text).lineLimit(3)
            Text(entry.pickedId == nil ? "No droid is working or waiting." : "Finished or archived. Tap to open it.")
                .font(p.font(10)).foregroundStyle(p.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(entry.pickedId.map { DeepLink.session($0).url } ?? DeepLink.show.url)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
#endif
