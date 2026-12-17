import DroidHUDCore
import Foundation

// Read-only commands over documented endpoints beyond the live HUD: usage limits,
// readiness reports, wikis, environments, one computer, one automation.

let coverageCommands: Set<String> = ["usage", "readiness", "wiki", "environments", "envs", "computer", "automation"]

let coverageUsage = """
  droidhud usage                     Plan usage windows (5 hours, week, month) and token analytics
  droidhud readiness [repo]          Agent readiness reports, newest first
  droidhud wiki [repo-url]           Wiki runs with page counts and video overviews
  droidhud environments              Environments and their latest builds
  droidhud computer <id|name>        One computer: status, disk, resources, last hour of load
  droidhud automation <id>           One automation: schedule, recent runs, failures and pauses
"""

func meter(_ fraction: Double, width: Int = 20) -> String {
    let f = min(max(fraction, 0), 1)
    let full = Int((f * Double(width)).rounded())
    return String(repeating: "█", count: full) + String(repeating: "░", count: width - full)
}

func dateLabel(_ ms: Double) -> String { HUDFormat.relative(Date(timeIntervalSince1970: ms / 1000)) }

/// Runs a coverage command. Returns false when `cmd` isn't one of them.
func runCoverageCommand(_ cmd: String, _ args: [String], client: FactoryClient, st: Style, json: Bool) async throws -> Bool {
    switch cmd {
    case "usage":
        let limits = try await client.billingLimits()
        // Token analytics is for org admins with a human key; anyone else gets a 403.
        let end = Date()
        let analytics: Result<TokenAnalytics, Error>
        do { analytics = .success(try await client.tokenAnalytics(from: end.addingTimeInterval(-6 * 86_400), to: end)) } catch {
            analytics = .failure(error)
        }
        if json {
            struct Out: Encodable { var limits: BillingLimits; var tokens: TokenAnalytics?; var tokensError: String? }
            var out = Out(limits: limits)
            switch analytics {
            case .success(let t): out.tokens = t
            case .failure(let e): out.tokensError = String(describing: e)
            }
            print(try prettyJSON(out)); return true
        }
        print(st.bold("Plan") + "  " + (limits.hasActiveSubscription == true ? st.green("active") : st.yellow("no active subscription"))
              + st.dim("  overage: \(limits.overagePreference ?? "—")"))
        if let l = limits.limits {
            for (tier, windows) in [("Standard", l.standard), ("Core", l.core)] {
                print(st.bold(tier))
                for (name, w) in windows.all {
                    if w.unlimited == true { print("  " + pad(name, 8) + st.dim("unlimited")); continue }
                    let f = w.usedPercent / 100
                    let bar = f >= 0.9 ? st.red(meter(f)) : (f >= 0.7 ? st.yellow(meter(f)) : st.green(meter(f)))
                    let reset = w.secondsRemaining.map { " · resets in " + HUDFormat.duration($0) } ?? ""
                    print("  " + pad(name, 8) + bar + " " + pad(String(format: "%.0f%%", w.usedPercent), 5) + st.dim(reset))
                }
            }
        } else {
            print(st.dim("This plan doesn't report rolling usage windows."))
        }
        switch analytics {
        case .success(let t) where !t.data.isEmpty:
            print(st.bold("Credits, last 7 days") + "  " + HUDFormat.credits(t.totalBillable) + "  "
                  + st.green(Sparkline.render(t.chronological.map { $0.billableTokens ?? 0 })))
        case .success: print(st.dim("No token usage in the last 7 days."))
        case .failure(let e as APIError):
            if case .forbidden = e { print(st.dim("Token analytics need an org admin's personal API key; this key can't read them.")) }
            else { print(st.dim("Token analytics unavailable: \(e)")) }
        case .failure(let e): print(st.dim("Token analytics unavailable: \(e)"))
        }
        return true

    case "readiness":
        let filter = args.first
        var reports = try await client.allReadinessReports(max: 100, repoUrl: filter?.contains("://") == true ? filter : nil)
        if let f = filter, !f.contains("://") { reports = reports.filter { $0.repoLabel.localizedCaseInsensitiveContains(f) } }
        reports.sort { $0.createdAt > $1.createdAt }
        if json { print(try prettyJSON(reports)); return true }
        if reports.isEmpty { print(st.dim("No readiness reports" + (filter.map { " for \($0)" } ?? "") + ".")); return true }
        print(st.dim(pad("REPO", 32) + pad("LEVEL", 7) + pad("BRANCH", 18) + "WHEN"))
        for r in reports {
            print(st.bold(pad(r.repoLabel, 32)) + pad(r.level ?? "—", 7) + pad(r.branch ?? "—", 18) + st.dim(dateLabel(r.createdAt)))
            if let url = FactoryLinks.session(r.sourceSessionId) { print(st.dim("  " + url.absoluteString)) }
        }
        return true

    case "wiki":
        let fetched: [WikiRun]
        if let repo = args.first { fetched = try await client.wikiHistory(repoUrl: repo) } else { fetched = try await client.wikiRuns() }
        let runs = fetched.sorted { $0.createdAt > $1.createdAt }
        if json { print(try prettyJSON(runs)); return true }
        if runs.isEmpty { print(st.dim("No wiki runs yet.")); return true }
        for w in runs {
            let video = w.videoOverview.map { $0.status == "ready" ? st.green(" ▶ video " + ($0.durationSeconds.map { HUDFormat.duration($0) } ?? "")) : st.dim(" video \($0.status)") } ?? ""
            print(st.bold(pad(w.repoLabel, 32)) + pad("\(w.pageCount) pages", 10) + st.dim(pad("\(w.branch)@\(w.commitHash.prefix(7))", 22))
                  + st.dim(dateLabel(w.createdAt)) + video)
            for page in (w.pageTree ?? []).sorted(by: { $0.order < $1.order }).prefix(6) {
                print(st.dim("  · ") + page.title + (page.children.isEmpty ? "" : st.dim(" (+\(page.totalCount - 1))")))
            }
        }
        return true

    case "environments", "envs":
        let list = try await client.environments()
        if json { print(try prettyJSON(list.environments)); return true }
        if list.environments.isEmpty { print(st.dim("No environments.")); return true }
        for e in list.environments.sorted(by: { ($0.isDefault == true ? 0 : 1, $0.name) < ($1.isDefault == true ? 0 : 1, $1.name) }) {
            let dot = e.isReady ? st.green("●") : (e.isFailed ? st.red("✗") : st.yellow("◌"))
            var build = ""
            if let b = e.latestBuild {
                build = "build " + b.status
                if let at = b.finishedAt ?? b.startedAt ?? b.createdAt { build += " " + dateLabel(at) }
            }
            print("\(dot) " + st.bold(pad(e.name, 28)) + pad(e.status, 10) + st.dim(pad(e.scope ?? "", 14) + build)
                  + (e.id == list.defaultEnvironmentId || e.isDefault == true ? st.cyan("  default") : ""))
            if e.isFailed, let reason = e.latestBuild?.failureReason ?? e.failureReason { print("    " + st.red(HUDFormat.truncate(reason, 100))) }
        }
        if let hidden = list.hiddenOrganizationEnvironmentCount, hidden > 0 { print(st.dim("\(hidden) more organization environments are hidden from this key.")) }
        return true

    case "computer":
        guard let key = args.first else { fail(APIError.notFound("usage: droidhud computer <id|name>")) }
        let c: Computer
        do { c = try await client.computer(key) } catch APIError.notFound {
            do { c = try await client.computer(named: key) } catch APIError.notFound {
                fail(APIError.notFound("no computer with id or name \(key)"))
            }
        }
        let samples = (try? await client.computerMetrics(c.id, since: Date().addingTimeInterval(-3600))) ?? []
        if json {
            struct Out: Encodable { var computer: Computer; var metrics: [ComputerMetricSample] }
            print(try prettyJSON(Out(computer: c, metrics: samples))); return true
        }
        let online = c.isOnline()
        print((c.isHealthy ? (online ? st.green("●") : st.dim("○")) : st.red("✗")) + " " + st.bold(c.name) + st.dim("  " + c.id))
        print(st.dim(pad("provider", 12)) + "\(c.providerType ?? "?") · \(c.providerStatus ?? c.status ?? "unknown")")
        if let seen = c.lastSeenAt { print(st.dim(pad("last seen", 12)) + dateLabel(seen)) }
        if let d = c.disk {
            print(st.dim(pad("disk", 12)) + meter(d.usedFraction) + " " + HUDFormat.percent(d.usedFraction)
                  + st.dim(" of " + HUDFormat.bytes(d.totalBytes)))
        }
        if let r = c.effectiveResources {
            let parts = [r.cpuMillis.map { String(format: "%.1f vCPU", $0 / 1000) }, r.memoryMiB.map { HUDFormat.bytes($0 * 1_048_576) + " RAM" },
                         r.diskGiB.map { HUDFormat.bytes($0 * 1_073_741_824) + " disk" }].compactMap { $0 }
            if !parts.isEmpty { print(st.dim(pad("resources", 12)) + parts.joined(separator: " · ")) }
        }
        if let repos = c.clonedRepoDirectories, !repos.isEmpty { print(st.dim(pad("repos", 12)) + repos.joined(separator: ", ")) }
        if !samples.isEmpty {
            print(st.dim(pad("cpu 1h", 12)) + st.green(Sparkline.render(samples.map(\.cpuUsedPct))) + String(format: "  %.0f%% now", samples.last!.cpuUsedPct))
            print(st.dim(pad("memory 1h", 12)) + st.cyan(Sparkline.render(samples.map { $0.memTotal > 0 ? $0.memUsed / $0.memTotal : 0 })))
        }
        if let url = FactoryLinks.computers() { print(st.dim(url.absoluteString)) }
        return true

    case "automation":
        guard let id = args.first else { fail(APIError.notFound("usage: droidhud automation <id>")) }
        async let detail = client.automation(id)
        async let runs = client.automationRuns(id, limit: 20)
        async let alerts = try? client.automationRunAlerts(id, limit: 10)
        let (a, r, al) = try await (detail, runs, alerts)
        if json {
            struct Out: Encodable { var automation: Automation; var runs: [AutomationRun]; var alerts: AutomationRunAlerts? }
            print(try prettyJSON(Out(automation: a, runs: r, alerts: al))); return true
        }
        print((a.isActive ? st.green("●") : st.yellow("○")) + " " + st.bold(a.name) + st.dim("  \(a.status ?? "active")")
              + (a.pausedReason.map { st.yellow("  paused: " + $0.replacingOccurrences(of: "_", with: " ")) } ?? ""))
        print(st.dim(pad("schedule", 12)) + CronDescriber.describe(a.schedule)
              + (a.nextExpectedRunAt.map { st.dim(" · next " + HUDFormat.relative(Date(epochMillis: $0))) } ?? ""))
        if let m = a.model, !m.isEmpty { print(st.dim(pad("model", 12)) + (HUDFormat.model(m) ?? m)) }
        if let c = a.computerName { print(st.dim(pad("computer", 12)) + c) }
        let info = AutomationInfo(automation: a, recentRuns: r)
        let strip = r.prefix(20).reversed().map { run -> String in
            switch run.outcome { case .success?: return st.green("▮"); case .failure?: return st.red("▮"); default: return st.blue("▯") }
        }.joined()
        print(st.dim(pad("runs", 12)) + strip + (info.successRate.map { st.dim("  \(HUDFormat.percent($0)) success") } ?? ""))
        if let p = a.prompt, !p.isEmpty { print(st.dim(pad("prompt", 12)) + HUDFormat.truncate(p.replacingOccurrences(of: "\n", with: " "), 100)) }
        for alert in al?.alerts.prefix(5) ?? [] {
            print("  " + st.red("✗ ") + st.dim(dateLabel(alert.startedAt) + " ") + (alert.failureReason?.replacingOccurrences(of: "_", with: " ") ?? "failed")
                  + (alert.errorMessage.map { st.dim(" — " + HUDFormat.truncate($0, 80)) } ?? ""))
        }
        for e in al?.events?.prefix(3) ?? [] {
            print("  " + st.yellow("! ") + st.dim(dateLabel(e.occurredAt) + " ") + e.eventType.replacingOccurrences(of: "_", with: " ")
                  + (e.reason.map { st.dim(" — " + $0.replacingOccurrences(of: "_", with: " ")) } ?? ""))
        }
        for o in al?.outages?.filter(\.isOngoing) ?? [] {
            print("  " + st.red("⏸ ") + "missed \(o.missedSlotCount ?? 1) scheduled run(s) since " + dateLabel(o.firstMissedSlot))
        }
        if let url = FactoryLinks.automation(a.id) { print(st.dim(url.absoluteString)) }
        return true

    default:
        return false
    }
}
