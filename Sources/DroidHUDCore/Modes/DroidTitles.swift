import Foundation

/// Droid titles as views should show them. Droids in one workstream usually share a prefix
/// ("Mac views: Radar…", "Mac views: Subway…"), so cutting titles to fit leaves rows that all read
/// "Mac views: S…". `DroidTitles` strips the prefix a group shares, so the part that differs comes first.
public struct DroidTitles: Sendable {
    /// Prefix (separator included) stripped from each workstream's droid titles, keyed by workstream title;
    /// the empty key is droids outside a workstream.
    public let prefixes: [String: String]
    /// Leading "Label: " segments that at least two titles in a group start with, keyed like `prefixes`.
    /// Real workstreams mix prefixes ("Mac views: Radar", "Mac: framework", "Droid HUD PR reviewer"), so no
    /// prefix covers the whole group, yet the droids that do share one should still lose it.
    public let leadPrefixes: [String: Set<String>]

    public init(_ droids: [ModeDroid]) {
        var groups: [String: [String]] = [:]
        for d in droids { groups[d.workstream ?? "", default: []].append(d.title) }
        var prefixes: [String: String] = [:]
        var leads: [String: Set<String>] = [:]
        for (ws, titles) in groups {
            if let p = Self.sharedPrefix(titles) ?? Self.workstreamPrefix(ws, titles) { prefixes[ws] = p }
            let shared = Self.sharedLeadSegments(titles)
            if !shared.isEmpty { leads[ws] = shared }
        }
        self.prefixes = prefixes
        self.leadPrefixes = leads
    }

    /// The title to show for `droid`: its group's shared prefix removed, or failing that a leading
    /// "Label: " it shares with another droid in its group; never empty.
    public func short(_ droid: ModeDroid) -> String {
        short(title: droid.title, workstream: droid.workstream)
    }

    /// `short(_:)` for a title and workstream title from elsewhere (a `DroidSession`, say).
    public func short(title: String, workstream: String?) -> String {
        let ws = workstream ?? ""
        if let p = prefixes[ws], Self.isStrippable(p, from: title) { return Self.strip(p, from: title) }
        if let lead = Self.leadSegment(title), leadPrefixes[ws]?.contains(lead) == true {
            return Self.strip(lead, from: title)
        }
        return title
    }

    /// `short(_:)`, cut in the middle to at most `maxCharacters` for views that draw text themselves.
    public func short(_ droid: ModeDroid, maxCharacters: Int) -> String {
        Self.middleTruncate(short(droid), maxCharacters: maxCharacters)
    }

    // MARK: Rules

    /// Where a title's shared prefix may end. A prefix always ends in one of these, so it never cuts a word.
    static let separators = [": ", " — ", " – ", " - ", " / ", " | ", " · "]

    /// The longest prefix ending in a separator that at least two titles share and every title has,
    /// leaving each one something to show. Nil when there is none.
    public static func sharedPrefix(_ titles: [String]) -> String? {
        guard titles.count >= 2, var common = titles.first else { return nil }
        for t in titles.dropFirst() {
            common = String(zip(common, t).prefix { $0 == $1 }.map(\.0))
            if common.isEmpty { return nil }
        }
        guard let cut = lastSeparatorEnd(in: common) else { return nil }
        let prefix = String(common[..<cut])
        return titles.allSatisfy { isStrippable(prefix, from: $0) } ? prefix : nil
    }

    /// The text up to and including the first ": " ("Mac views: "), when it is at least two characters long.
    static func leadSegment(_ title: String) -> String? {
        guard let r = title.range(of: ": "), title.distance(from: title.startIndex, to: r.lowerBound) >= 2 else { return nil }
        let prefix = String(title[..<r.upperBound])
        return isStrippable(prefix, from: title) ? prefix : nil
    }

    /// Lead segments at least two of `titles` start with.
    static func sharedLeadSegments(_ titles: [String]) -> Set<String> {
        var counts: [String: Int] = [:]
        for t in titles { if let lead = leadSegment(t) { counts[lead, default: 0] += 1 } }
        return Set(counts.filter { $0.value >= 2 }.keys)
    }

    /// A lone droid whose title starts with its workstream's name and a separator ("Payments: QA").
    static func workstreamPrefix(_ workstream: String, _ titles: [String]) -> String? {
        guard !workstream.isEmpty else { return nil }
        for sep in separators {
            let prefix = workstream + sep
            if titles.allSatisfy({ isStrippable(prefix, from: $0) }) { return prefix }
        }
        return nil
    }

    static func lastSeparatorEnd(in s: String) -> String.Index? {
        separators.compactMap { sep -> String.Index? in
            guard let r = s.range(of: sep, options: .backwards),
                  s.distance(from: s.startIndex, to: r.lowerBound) >= 2 else { return nil }
            return r.upperBound
        }.max()
    }

    static func isStrippable(_ prefix: String, from title: String) -> Bool {
        title.hasPrefix(prefix) && title.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces).count >= 2
    }

    /// The rest of the title, in the case it was written in: capitalising would turn "iOS build" into "IOS build".
    static func strip(_ prefix: String?, from title: String) -> String {
        guard let prefix, isStrippable(prefix, from: title) else { return title }
        return String(title.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }

    /// "Radar, RTS sk…Fog of War": keeps the start and the end, which tell similar titles apart.
    public static func middleTruncate(_ s: String, maxCharacters: Int) -> String {
        guard maxCharacters > 0 else { return "" }
        guard s.count > maxCharacters else { return s }
        guard maxCharacters > 2 else { return String(s.prefix(maxCharacters)) }
        let keep = maxCharacters - 1
        let head = (keep + 1) / 2, tail = keep - head
        return s.prefix(head).trimmingCharacters(in: .whitespaces) + "…" + s.suffix(tail).trimmingCharacters(in: .whitespaces)
    }
}

/// Which made-up fleet demo mode and the screenshot renderer show.
public enum DemoProfile: String, CaseIterable, Sendable {
    /// The original demo: a busy mix with prompts and an error.
    case story
    /// Shaped like Dexter's real fleet on a calm day: 26 droids, 12 working, 12 idle, 2 done, nobody waiting,
    /// 6 workstreams whose droid titles share a long prefix.
    case real
    /// `real` with one droid waiting on you and one stuck on an offline computer.
    case realWaiting = "real-waiting"

    /// From `--demo-profile=<id>` or `--demo-profile <id>`; nil when absent or unknown.
    public static func fromArguments(_ args: [String]) -> DemoProfile? {
        for (i, a) in args.enumerated() {
            if a.hasPrefix("--demo-profile=") { return DemoProfile(rawValue: String(a.dropFirst("--demo-profile=".count))) }
            if a == "--demo-profile", i + 1 < args.count { return DemoProfile(rawValue: args[i + 1]) }
        }
        return nil
    }

    public var isReal: Bool { self != .story }
}

/// The droids behind `DemoProfile.real`, shared by demo mode and the screenshot renderer.
public enum RealFleet {
    public struct Workstream: Sendable {
        public let title: String
        public let working: Bool
        public let agents: [(title: String, working: Bool)]
    }

    public static let workstreams: [Workstream] = [
        Workstream(title: "Droid HUD: Mac views", working: true, agents: [
            ("Mac views: Radar, RTS skirmish and Fog of War", true),
            ("Mac views: Subway, Departures and the stock Ticker", true),
            ("Mac views: Kitchen tickets and the Swimlanes time axis", true),
            ("Mac views: Mission Control flight loop and Terminal", true),
            ("Mac views: Star Map, Orbits and Constellation", false),
            ("Mac views: Heatmap, Sequencer and Oscilloscope", false),
            ("Mac views: Raid Frames and Scoreboard polish", false),
            ("Mac views: Isometric Colony and Hive cleanup", true),
        ]),
        Workstream(title: "Payments v3 rollout", working: true, agents: [
            ("Payments v3: ledger backfill for EU accounts", true),
            ("Payments v3: Stripe webhook retry hardening", true),
            ("Payments v3: QA checklist for refunds and disputes", false),
            ("Payments v3: migrate invoices to the new schema", true),
        ]),
        Workstream(title: "Q1 reliability push", working: false, agents: [
            ("Reliability: SLO dashboards for the public API", true),
            ("Reliability: chaos testing harness for workers", false),
        ]),
        Workstream(title: "Docs site migration", working: false, agents: [
            ("Docs migration: port the API guides to MDX", true),
            ("Docs migration: build the redirect map", false),
        ]),
        Workstream(title: "Mobile 4.2 release", working: false, agents: [
            ("Mobile 4.2: crash triage from TestFlight", false),
            ("Mobile 4.2: release notes and store screenshots", false),
        ]),
        Workstream(title: "Search relevance", working: false, agents: [
            ("Search relevance: build the offline eval set", false),
        ]),
    ]
    public static let standalone: [(title: String, working: Bool)] = [
        ("Investigate the p99 latency spike on /search", false),
    ]
    /// The only finished droids. Every other non-working droid is idle (no completion time), as in the live fleet.
    public static let doneTitles: Set<String> = [
        "Mobile 4.2: release notes and store screenshots",
        "Investigate the p99 latency spike on /search",
    ]
    /// The droid that waits on you in `DemoProfile.realWaiting`.
    public static let waitingTitle = "Payments v3: ledger backfill for EU accounts"
    /// The working droid that errors in `DemoProfile.realWaiting`: its computer is offline.
    public static let errorTitle = "Mac views: Isometric Colony and Hive cleanup"
    /// The offline computer `errorTitle` runs on.
    public static let offlineMachine = "gpu-box"
}

extension ModeDroid {
    /// The `DemoProfile.real` fleet as view modes see it, identical on every run.
    public static func realFleet(waiting: Bool = false) -> [ModeDroid] {
        var out: [ModeDroid] = []
        func add(_ title: String, working: Bool, workstream: String?) {
            let i = out.count
            let done = !working && RealFleet.doneTitles.contains(title)
            let status: ModeStatus = waiting && title == RealFleet.waitingTitle ? .waiting
                : waiting && title == RealFleet.errorTitle ? .error
                : (working ? .working : (done ? .done : .idle))
            out.append(ModeDroid(
                id: String(format: "real-%02d", i + 1), title: title, status: status, workstream: workstream,
                machine: status == .error ? RealFleet.offlineMachine : (i % 3 == 0 ? "factory-cloud-1" : "dex-macbook-pro"),
                startedAt: demoNow.addingTimeInterval(-Double(1_800 + (i * 1_291) % 10_800)),
                lastActivity: demoNow.addingTimeInterval(-Double(working ? (i * 37) % 120 : 900 + (i * 613) % 7_200)),
                progress: working ? Double(20 + (i * 29) % 70) / 100 : (done ? 1 : nil),
                tokens: 40_000 + (i * 7_919) % 900_000))
        }
        for ws in RealFleet.workstreams {
            add(ws.title, working: ws.working, workstream: nil)
            for a in ws.agents { add(a.title, working: a.working, workstream: ws.title) }
        }
        for s in RealFleet.standalone { add(s.title, working: s.working, workstream: nil) }
        return out
    }
}
