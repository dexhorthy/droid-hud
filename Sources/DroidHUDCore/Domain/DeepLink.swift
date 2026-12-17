import Foundation

/// `droidhud://` URLs, for Shortcuts, widgets, Spotlight, Raycast/Alfred and links from other apps.
///
///     droidhud://toggle                       show or hide the HUD
///     droidhud://show  droidhud://hide
///     droidhud://dashboard
///     droidhud://refresh
///     droidhud://settings
///     droidhud://next                         focus the droid that has waited on you longest
///     droidhud://needs                        show the HUD filtered to droids that need you
///     droidhud://session/<id>                 focus a session in the HUD
///     droidhud://open/<id>                    open the session in Factory
///     droidhud://reply/<id>?text=...          prefill a reply; the app asks before sending
///     droidhud://search?q=...                 search session messages
///     droidhud://filter?q=is:running          apply a HUD filter
///     droidhud://demo?on=1                    toggle demo mode
///     droidhud://theme/<id>                   switch theme
///
/// Any web page or app can open these links, so parsing is strict: ids must look like ids,
/// text and queries are length-capped and stripped of control characters, and URLs carrying
/// credentials, ports or unknown routes are rejected.
public enum DeepLink: Hashable, Sendable {
    case toggle, show, hide, dashboard, refresh, settings
    case next, needs
    case session(String)
    case open(String)
    case reply(String, text: String?)
    case search(String)
    case filter(String)
    case demo(Bool?)
    case theme(String)

    public static let scheme = "droidhud"
    /// Longest reply text a link may carry.
    public static let maxTextLength = 4000
    /// Longest search or filter query a link may carry.
    public static let maxQueryLength = 300
    /// Longest URL accepted at all.
    public static let maxURLLength = 16_384

    /// Session ids, theme ids: letters, digits and `-_.:`, starting with a letter or digit.
    public static func isValidId(_ id: String) -> Bool {
        guard (1...128).contains(id.count), let first = id.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(first), first.isASCII else { return false }
        return id.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_.:".unicodeScalars.contains($0)) }
    }

    /// Removes control and bidi-override characters and trims, keeping ordinary newlines and tabs.
    public static func sanitize(_ s: String, keepNewlines: Bool) -> String {
        let bidi: Set<UInt32> = [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069, 0x200E, 0x200F]
        let scalars = s.unicodeScalars.filter { u in
            if keepNewlines && (u == "\n" || u == "\t") { return true }
            if bidi.contains(u.value) { return false }
            return !CharacterSet.controlCharacters.contains(u)
        }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == DeepLink.scheme, url.absoluteString.count <= DeepLink.maxURLLength,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              comps.user == nil, comps.password == nil, comps.port == nil else { return nil }

        // Accept both droidhud://route/arg and the opaque form droidhud:route/arg.
        var parts: [String]
        if let host = comps.host, !host.isEmpty {
            parts = [host] + comps.path.split(separator: "/").map(String.init)
        } else {
            parts = comps.path.split(separator: "/").map(String.init)
        }
        guard let route = parts.first?.lowercased(), parts.count <= 2 else { return nil }
        let arg = parts.count > 1 ? parts[1] : nil

        func q(_ name: String) -> String? {
            let values = comps.queryItems?.filter { $0.name == name }.compactMap(\.value) ?? []
            // A repeated parameter is ambiguous: which one did the user see? Refuse it.
            return values.count == 1 ? values[0] : nil
        }
        func repeated(_ name: String) -> Bool { (comps.queryItems?.filter { $0.name == name }.count ?? 0) > 1 }
        func id() -> String? { arg.flatMap { DeepLink.isValidId($0) ? $0 : nil } }
        func query() -> String? {
            guard !repeated("q") else { return nil }
            let raw = DeepLink.sanitize(q("q") ?? "", keepNewlines: false)
            return raw.count <= DeepLink.maxQueryLength ? raw : nil
        }
        // Routes without an argument take none.
        func bare(_ link: DeepLink) -> DeepLink? { arg == nil ? link : nil }

        let link: DeepLink?
        switch route {
        case "toggle": link = bare(.toggle)
        case "show": link = bare(.show)
        case "hide": link = bare(.hide)
        case "dashboard": link = bare(.dashboard)
        case "refresh": link = bare(.refresh)
        case "settings", "preferences": link = bare(.settings)
        case "next": link = bare(.next)
        case "needs": link = bare(.needs)
        case "session": link = id().map { .session($0) }
        case "open": link = id().map { .open($0) }
        case "reply":
            guard let sid = id(), !repeated("text") else { return nil }
            if let raw = q("text") {
                let text = DeepLink.sanitize(raw, keepNewlines: true)
                guard text.count <= DeepLink.maxTextLength else { return nil }
                link = .reply(sid, text: text.isEmpty ? nil : text)
            } else {
                link = .reply(sid, text: nil)
            }
        case "search": link = arg == nil ? query().map { .search($0) } : nil
        case "filter": link = arg == nil ? query().map { .filter($0) } : nil
        case "demo":
            guard arg == nil, !repeated("on") else { return nil }
            switch q("on")?.lowercased() {
            case nil: link = .demo(nil)
            case "1", "true", "on", "yes": link = .demo(true)
            case "0", "false", "off", "no": link = .demo(false)
            default: link = nil
            }
        case "theme": link = id().map { .theme($0) }
        default: link = nil
        }
        guard let link else { return nil }
        self = link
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
        case .next: c.host = "next"
        case .needs: c.host = "needs"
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
        // `+` is legal in a query but many decoders read it as a space; encode it so text survives.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }

    /// Links that change Factory or app state in ways a stranger's web page shouldn't trigger
    /// silently. The app asks before acting on these when they come from outside.
    public var needsConfirmation: Bool {
        switch self {
        case .reply(_, let text): return text != nil
        case .demo: return true
        default: return false
        }
    }
}

/// Stops a web page or script from flooding the app with links: at most `burst` links per
/// `window`, and only one confirmation prompt at a time.
public struct DeepLinkThrottle: Sendable {
    public var burst: Int
    public var window: TimeInterval
    private var recent: [Date] = []
    public private(set) var confirmationOpen = false

    public init(burst: Int = 8, window: TimeInterval = 5) { self.burst = burst; self.window = window }

    public enum Verdict: Equatable, Sendable { case handle, confirm, drop }

    public mutating func admit(_ link: DeepLink, external: Bool = true, now: Date = Date()) -> Verdict {
        recent.removeAll { now.timeIntervalSince($0) >= window }
        guard recent.count < burst else { return .drop }
        recent.append(now)
        guard external, link.needsConfirmation else { return .handle }
        if confirmationOpen { return .drop }
        confirmationOpen = true
        return .confirm
    }

    public mutating func confirmationClosed() { confirmationOpen = false }
}
