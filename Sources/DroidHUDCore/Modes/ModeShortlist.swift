import Foundation

/// Which views the switcher shows up front. The rest stay available under "More views"; none are removed.
public enum ModeShortlist {
    /// The views being polished to the design bar, in switcher order. ⌘1–⌘9 select these.
    public static let shortlist = ["overworld", "rts", "radar", "departures", "ticker",
                                   "mission-control", "subway", "kitchen", "swimlanes"]
    /// Plain views that have to exist whatever else is on show.
    public static let utilities = ["cards", "list", "big-numbers", "heatmap", "kanban", "strip"]
    public static var featured: [String] { shortlist + utilities }

    /// `ids` split into the featured ones (in `featured` order) and the rest (in their own order).
    /// Featured ids that aren't in `ids` are skipped.
    public static func split(_ ids: [String]) -> (featured: [String], more: [String]) {
        let known = Set(ids)
        let featured = Self.featured.filter(known.contains)
        let chosen = Set(featured)
        return (featured, ids.filter { !chosen.contains($0) })
    }
}
