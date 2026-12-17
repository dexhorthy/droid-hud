import Foundation

/// `droidhud://` URLs, for Shortcuts, Raycast/Alfred and links from other apps.
///
///     droidhud://toggle                       show or hide the HUD
///     droidhud://show  droidhud://hide
///     droidhud://dashboard
///     droidhud://refresh
///     droidhud://session/<id>                 focus a session in the HUD
///     droidhud://open/<id>                    open the session in Factory
///     droidhud://reply/<id>?text=...          send a message to a session
///     droidhud://search?q=...                 search session messages
///     droidhud://filter?q=is:running          apply a HUD filter
///     droidhud://demo?on=1                    toggle demo mode
///     droidhud://theme/<id>                   switch theme
public enum DeepLink: Hashable, Sendable {
    case toggle, show, hide, dashboard, refresh, settings
    case session(String)
    case open(String)
    case reply(String, text: String?)
    case search(String)
    case filter(String)
    case demo(Bool?)
    case theme(String)

    public static let scheme = "droidhud"

    public init?(url: URL) {
        guard url.scheme?.lowercased() == DeepLink.scheme else { return nil }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        func q(_ name: String) -> String? { comps?.queryItems?.first { $0.name == name }?.value }
        let host = (url.host ?? "").lowercased()
        let arg = url.pathComponents.filter { $0 != "/" }.first
        switch host {
        case "toggle": self = .toggle
        case "show": self = .show
        case "hide": self = .hide
        case "dashboard": self = .dashboard
        case "refresh": self = .refresh
        case "settings", "preferences": self = .settings
        case "session": guard let id = arg else { return nil }; self = .session(id)
        case "open": guard let id = arg else { return nil }; self = .open(id)
        case "reply": guard let id = arg else { return nil }; self = .reply(id, text: q("text"))
        case "search": self = .search(q("q") ?? "")
        case "filter": self = .filter(q("q") ?? "")
        case "demo": self = .demo(q("on").map { $0 == "1" || $0 == "true" })
        case "theme": guard let id = arg else { return nil }; self = .theme(id)
        default: return nil
        }
    }

    public var url: URL {
        var c = URLComponents()
        c.scheme = DeepLink.scheme
        switch self {
        case .toggle: c.host = "toggle"
        case .show: c.host = "show"
        case .hide: c.host = "hide"
        case .dashboard: c.host = "dashboard"
        case .refresh: c.host = "refresh"
        case .settings: c.host = "settings"
        case .session(let id): c.host = "session"; c.path = "/" + id
        case .open(let id): c.host = "open"; c.path = "/" + id
        case .reply(let id, let text):
            c.host = "reply"; c.path = "/" + id
            if let text { c.queryItems = [URLQueryItem(name: "text", value: text)] }
        case .search(let q): c.host = "search"; c.queryItems = [URLQueryItem(name: "q", value: q)]
        case .filter(let q): c.host = "filter"; c.queryItems = [URLQueryItem(name: "q", value: q)]
        case .demo(let on):
            c.host = "demo"
            if let on { c.queryItems = [URLQueryItem(name: "on", value: on ? "1" : "0")] }
        case .theme(let id): c.host = "theme"; c.path = "/" + id
        }
        return c.url!
    }
}
