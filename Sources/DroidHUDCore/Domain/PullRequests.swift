import Foundation

/// A pull request linked from a session, with the session that opened it.
public struct PullRequestLink: Hashable, Sendable, Identifiable, Encodable {
    public var url: String
    /// "owner/repo#123", or "PR #123" when the URL isn't a GitHub pull request URL.
    public var label: String
    public var sessionId: String
    public var sessionTitle: String
    public var state: DroidState
    public var updatedAt: Date
    public var id: String { url }

    public static func label(for url: String) -> String {
        let parts = URL(string: url)?.path.split(separator: "/").map(String.init) ?? []
        if parts.count >= 4, parts[2] == "pull" { return "\(parts[0])/\(parts[1])#\(parts[3])" }
        return HUDFormat.pullRequestLabel(url)
    }
}

extension HUDSnapshot {
    /// Every linked pull request, most recently active session first. A pull request linked
    /// from several sessions is listed once, under the most recently active one.
    public func pullRequestLinks(in sessions: [DroidSession]? = nil) -> [PullRequestLink] {
        var seen = Set<String>()
        var links: [PullRequestLink] = []
        for s in (sessions ?? self.sessions).sorted(by: { $0.updatedAt > $1.updatedAt }) {
            for url in s.pullRequests where seen.insert(url).inserted {
                links.append(PullRequestLink(url: url, label: PullRequestLink.label(for: url), sessionId: s.id,
                                             sessionTitle: s.title, state: s.state, updatedAt: s.updatedAt))
            }
        }
        return links
    }
}
