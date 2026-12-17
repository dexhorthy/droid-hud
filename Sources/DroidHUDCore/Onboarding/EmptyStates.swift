import Foundation

/// Where an empty or error state is shown. Each surface has its own "nothing here yet" copy;
/// connection problems read the same everywhere.
public enum HUDSurface: String, CaseIterable, Sendable {
    case droids, needsYou, workstreams, activity, automations, computers, workspace, search, overview
}

/// One empty or error state: what happened, in plain words, and the one thing to do about it.
public struct EmptyState: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case noKey, rejectedKey, rateLimited, offline, serverTrouble, connecting, noMatches, empty, allCaughtUp
    }

    public enum Tone: String, Equatable, Sendable { case neutral, warning, error }

    public enum Action: String, Equatable, Sendable {
        /// Open the first-run window at the key step.
        case setUp
        /// Open the first-run window to paste a replacement key.
        case replaceKey
        /// Refresh now.
        case retryNow
        /// Open the polling settings.
        case pollLessOften
        /// Switch to simulated droids.
        case tryDemo
        /// Clear the filter box.
        case clearFilter
        /// Open the matching page in Factory.
        case openFactory
    }

    public var kind: Kind
    public var tone: Tone
    /// SF Symbol name.
    public var symbol: String
    public var title: String
    public var message: String
    public var action: Action?

    public var actionLabel: String? {
        guard let action else { return nil }
        switch action {
        case .setUp: return "Set up Droid HUD"
        case .replaceKey: return "Replace API key"
        case .retryNow: return "Retry now"
        case .pollLessOften: return "Poll less often"
        case .tryDemo: return "Try demo mode"
        case .clearFilter: return "Clear filter"
        case .openFactory: return "Open Factory"
        }
    }

    /// What a surface shows when it has nothing to list. Returns nil when it has content.
    ///
    /// Connection problems win over "nothing here", because an empty list fetched with a broken
    /// key isn't the same as having no droids.
    public static func resolve(_ surface: HUDSurface, connection: ConnectionState, lastError: APIError? = nil,
                               hasContent: Bool, filter: String = "", now: Date = Date()) -> EmptyState? {
        if hasContent { return nil }
        if let problem = connectionProblem(connection, lastError: lastError, now: now) { return problem }
        if case .connecting = connection {
            return EmptyState(kind: .connecting, tone: .neutral, symbol: "antenna.radiowaves.left.and.right",
                              title: "Connecting to Factory…", message: "Your droids show up in a moment.", action: nil)
        }
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty, surface.usesFilter {
            return EmptyState(kind: .noMatches, tone: .neutral, symbol: "line.3.horizontal.decrease.circle",
                              title: "Nothing matches “\(HUDFormat.truncate(query, 40))”",
                              message: "Try a shorter filter, or clear it to see every droid.", action: .clearFilter)
        }
        return emptyCopy(surface)
    }

    /// A banner for when a view still has data but the connection is in trouble, so the data may be stale.
    /// Nil while connecting, live or in demo mode.
    public static func notice(connection: ConnectionState, lastError: APIError? = nil, now: Date = Date()) -> EmptyState? {
        connectionProblem(connection, lastError: lastError, now: now).map { state in
            var s = state
            switch s.kind {
            case .offline, .serverTrouble, .rateLimited: s.message = "Showing what Droid HUD saw last. " + s.message
            default: break
            }
            return s
        }
    }

    static func connectionProblem(_ connection: ConnectionState, lastError: APIError?, now: Date) -> EmptyState? {
        switch connection {
        case .live, .demo, .connecting:
            return nil
        case .noKey:
            return EmptyState(kind: .noKey, tone: .neutral, symbol: "key",
                              title: "Add your Factory API key",
                              message: "Droid HUD needs a key to see your droids. It's kept in your Keychain and only sent to Factory.",
                              action: .setUp)
        case .unauthorized:
            return EmptyState(kind: .rejectedKey, tone: .error, symbol: "lock.trianglebadge.exclamationmark",
                              title: "Factory rejected your API key (401)",
                              message: "It may have been revoked, expired or mistyped. Paste a new key to reconnect.",
                              action: .replaceKey)
        case .degraded(let message), .offline(let message, _):
            let retryAt: Date? = { if case .offline(_, let at) = connection { return at }; return nil }()
            let retry = retryAt.map { at -> String in
                let wait = at.timeIntervalSince(now)
                return wait >= 5 ? "Droid HUD tries again in \(HUDFormat.shortAge(wait)) on its own." : "Droid HUD is trying again now."
            } ?? "Droid HUD keeps trying on its own."
            let error = lastError ?? inferError(message)
            switch error {
            case .rateLimited?:
                return EmptyState(kind: .rateLimited, tone: .warning, symbol: "tortoise",
                                  title: "Factory is rate-limiting this key",
                                  message: "Too many requests in a short time. \(retry) Polling less often helps.",
                                  action: .pollLessOften)
            case .server(let status, _)?:
                return EmptyState(kind: .serverTrouble, tone: .warning, symbol: "exclamationmark.icloud",
                                  title: "Factory is having trouble (\(status))",
                                  message: "This is on Factory's side and usually brief. \(retry)", action: .retryNow)
            case .forbidden?:
                return EmptyState(kind: .serverTrouble, tone: .warning, symbol: "lock",
                                  title: "This key can't read your droids",
                                  message: "Factory refused the request (403). Check the key's org and permissions, or use another key.",
                                  action: .replaceKey)
            default:
                return EmptyState(kind: .offline, tone: .warning, symbol: "wifi.slash",
                                  title: "Can't reach Factory",
                                  message: "Check your internet connection or VPN. \(retry)", action: .retryNow)
            }
        }
    }

    /// Best guess at the error behind a connection message, for callers that only have the text.
    static func inferError(_ message: String) -> APIError? {
        let m = message.lowercased()
        if m.contains("rate limited") { return .rateLimited(retryAfter: nil) }
        if m.hasPrefix("server error "), let code = Int(m.dropFirst("server error ".count).prefix(3)) {
            return .server(status: code, message: "")
        }
        if m.hasPrefix("forbidden") { return .forbidden("") }
        return nil
    }

    static func emptyCopy(_ surface: HUDSurface) -> EmptyState {
        func e(_ symbol: String, _ title: String, _ message: String, _ action: Action?, kind: Kind = .empty) -> EmptyState {
            EmptyState(kind: kind, tone: .neutral, symbol: symbol, title: title, message: message, action: action)
        }
        switch surface {
        case .droids, .overview:
            return e("moon.zzz", "No droids yet",
                     "Start a session in Factory and it shows up here within a few seconds.", .openFactory)
        case .needsYou:
            return e("checkmark.circle", "Nobody needs you",
                     "Droids that ask a question or want permission show up here.", nil, kind: .allCaughtUp)
        case .workstreams:
            return e("square.stack.3d.up", "No workstreams yet",
                     "Workstreams group an orchestrator with its agents. Start one in Factory to see its progress here.", .openFactory)
        case .activity:
            return e("waveform.path.ecg", "No activity yet",
                     "Events show up here as droids start, finish and ask for you.", nil)
        case .automations:
            return e("clock.arrow.2.circlepath", "No automations",
                     "Scheduled droids show up here with their recent runs. Create one in Factory.", .openFactory)
        case .computers:
            return e("desktopcomputer", "No computers",
                     "Register a computer in Factory to run droids on your own machines.", .openFactory)
        case .workspace:
            return e("building.columns", "Nothing to show yet",
                     "Usage, readiness reports, wikis and environments appear once your org has them.", .openFactory)
        case .search:
            return e("magnifyingglass", "Search your droids' messages",
                     "Type a word or phrase and press Return.", nil)
        }
    }
}

extension PollScheduler {
    /// Doubles each polling interval, within the ranges Settings offers, for when Factory rate-limits the key.
    public func slowedDown() -> PollScheduler {
        var s = self
        s.activeInterval = min(activeInterval * 2, 60)
        s.idleInterval = min(idleInterval * 2, 300)
        s.backgroundInterval = min(backgroundInterval * 2, 600)
        s.fleetInterval = min(fleetInterval * 2, 600)
        return s
    }
}

extension HUDSurface {
    /// Surfaces whose content is narrowed by the HUD's filter box.
    public var usesFilter: Bool { self == .droids || self == .needsYou }
}
