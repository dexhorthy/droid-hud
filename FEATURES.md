# Droid HUD features

Status legend:

- **done**: built and verified (tests, or run against the live API or demo data).
- **built**: code complete in the macOS app and compiled by CI on macOS, not yet run on a Mac.
- **partial**: works with a known gap, noted inline.
- **planned**: not started.

## Data and engine

1. **done** Factory API client for sessions, children, workstreams, elicitations, messages, search, automations, runs, computers, metrics, whoami, health and billing limits.
2. **done** Cursor pagination with a repeated-cursor guard.
3. **done** Snapshot engine that merges sessions, workstream members, attention and usage into one view.
4. **done** Attention detection: workstream members via the children endpoint; standalone running sessions by probing pending prompts.
5. **done** Droid states: needs you, running, queued, idle, archived.
6. **done** Workstream grouping with orchestrator and agent roles.
7. **done** Repository and pull request detection from worktrees and GitHub artifacts. Both fields are optional in the API; sessions without them (such as workstream agents with no worktree) show no repo.
8. **done** Adaptive polling: 5s while active, 20s idle, 60s hidden, exponential backoff to 5 min, honours Retry-After.
9. **done** Event diffing (started, finished, needs you, answered, new session, new workstream, automation success and failure, computer offline and online, connection lost and restored).
10. **done** Activity history and sparklines.
11. **done** Fleet stats (state counts, credits, messages, top repos and models, open PRs, automation success rate, longest running).
12. **done** Query language: `is:`, `repo:`, `model:`, `computer:`, `ws:`, `id:`, `branch:`, negation and quoted text.
13. **done** Six sort orders (attention, recent, oldest, title, credits, messages).
14. **done** Export to JSON, CSV (formula-safe) and Markdown.
15. **done** `droidhud://` deep links (toggle, show, dashboard, next, needs, session, open, reply, search, filter, demo, theme). A reply link never sends on its own: the app asks first. Parsing is strict (see 108).
16. **done** Notification policy: per-event choices, quiet hours, urgent override, pinned-only, mutes, coalescing bursts.
17. **done** Credential resolution: Keychain, then `FACTORY_API_KEY`, then config file; keys are masked in all output.
18. **done** Multiple API profiles (account, org, base URL, web URL).
19. **done** Demo mode: a seeded simulated fleet served through the real client path, including answering and replying. It enforces the documented answer rules (listed options only, one answer per question).
20. **done** Human-friendly formatting: ages, durations, credits, bytes, cron schedules in plain English.

## CLI (`droidhud`)

21. **done** `status` snapshot with filters and colors.
22. **done** `watch` live view with an event feed.
23. **done** `needs` lists droids waiting on you, with their prompts.
24. **done** `workstreams` and `show <id>` with recent messages.
25. **done** `search` across messages.
26. **partial** `reply`, `approve`, `deny`, `answer`, `interrupt`. Each uses a documented endpoint and is tested in demo mode, but none has been run against live sessions. Factory enables messages and interrupt for selected orgs only; when the API refuses, the CLI says so and prints the Factory link.
27. **done** `automations`, `computers`, `stats`, `export`, `whoami`.

## macOS app

28. **built** Menu bar item with needs-you or running count and three display styles.
29. **built** Animated menu bar droid, drawn in code: an orbiting dot and count while droids work, a tinted halo pulse when one needs you, a burst when one finishes, a "z" while snoozed, and distinct offline and signed-out marks. Each state stays distinguishable when motion is off.
30. **built** Menu bar popover with droids, workstreams and an activity feed.
31. **built** Right-click menu with quick actions.
32. **built** Floating HUD panel that stays on top, on every Space and over full-screen apps.
33. **built** Compact and expanded HUD layouts.
34. **built** Thirteen themes in five families: Factory (Factory Dark, the default, and Factory Light), Standard (Midnight Glass, Minimal Glass), Retro and sci-fi (Phosphor, CRT Holo, Grid, Amber Terminal, Synthwave), Accessible (High Contrast, High Contrast Light) and Light (Paper, Daylight). Settings shows them as live swatches.
35. **built** Factory look: Geist and Geist Mono are bundled in the app (OFL), labels and buttons use uppercase Geist Mono, surfaces are flat with 1px hairlines and small corners, and the accent is Factory orange. Buttons pick black or white text by fill brightness.
36. **built** HUD opacity, click-through and corner snapping, with a remembered position.
37. **built** Session cards with state, elapsed time, repo, branch, model, credits and PR link.
38. **partial** Allow or deny permission prompts from the HUD (`POST …/elicitations/{requestId}`), with a confirmation for broad grants such as auto-run. Persistent "always" options aren't accepted by the API, so the HUD doesn't offer them; it shows "More in Factory…" instead. Not yet run against live sessions.
39. **partial** Answer ask-user questions (options, multi-select and free text), one answer per question as the API requires. Not yet run against live sessions.
40. **partial** Reply to a droid, with quick-reply chips (`POST …/messages`). Factory enables this for selected orgs only; if it is refused, the HUD says so and opens the session in Factory.
41. **partial** Interrupt a running droid (`POST …/interrupt`). Enabled for selected orgs only; if refused, the HUD says so and opens the session in Factory.
42. **built** Session detail with recent messages.
43. **built** Pin and mute droids.
44. **built** Keyboard navigation in the HUD (`j`, `k`, `a` allow once, `o`, `p`, `m`, `c`, `f`, `/`, `Esc`).
45. **built** Global hotkeys: toggle HUD, command palette, next droid that needs you, popover.
46. **built** Command palette with fuzzy search over droids and actions.
47. **built** Notifications with actions: Allow once, Reply inline, Open, Mute. Allow once and Reply share the HUD's write paths and fallbacks above.
48. **built** Notification sounds per event and optional spoken alerts, played from the synthesized sound packs (see 119) or macOS sounds.
49. **built** All-clear celebration when every droid is done, with a confetti burst (none when motion is off).
50. **built** Dashboard overview: metric tiles, state mix, activity chart, top repos and models.
51. **built** Session browser with saved filters.
52. **built** Automations view with schedules, recent runs and 7-day run stats chart.
53. **built** Computers view with online status and metrics.
54. **built** Message search across sessions.
55. **built** Export from the app (JSON, CSV, Markdown) via a save panel.
56. **built** Settings: API keys in the Keychain with a Test button, profiles, HUD, notifications, polling.
57. **built** Launch at login.
58. **built** `droidhud://` URL scheme handling.
59. **built** Open in Factory and copy session ID or link.
60. **built** Connection status badge and toasts for errors.

## Project

61. **done** CI: secret scan, Linux tests, macOS build, test and app bundle.
62. **done** Pre-commit secret scan hook.
63. **done** App bundling script (ad-hoc signed, optional universal build).
64. **done** App icon: a droid head with HUD corner brackets on Factory Dark, drawn by `scripts/make-icon.sh` at every `.icns` size (simplified glyph at 32 px and below), checked into `Sources/DroidHUD/Resources/AppIcon.icns` and shipped by `scripts/bundle-app.sh` and the XcodeGen project.

## Watchdogs and automation

65. **done** Stuck-droid alert: a running droid with no activity for 20 minutes (configurable) raises one event.
66. **done** Daily credit budget alert, re-armed each day.
67. **done** `is:stalled` filter in the query language.
68. **done** `droidhud watch --stall M --budget N`.
69. **built** Watchdog settings in the app (Settings → Notifications).
70. **done** Waiting reminder: a droid that has waited on you for 15 minutes (configurable, measured from when it started waiting) raises one "Still waiting on you" event; `droidhud watch --remind M`, and `droidhud needs` shows how long each droid has waited.
71. **built** Reminder settings in the app (Settings → Notifications), with time-sensitive notifications that carry the Allow once and Reply actions.
72. **partial** Shortcuts actions via App Intents (expanded in 103–105). They compile into the app, but SwiftPM builds skip intent metadata extraction, so Shortcuts only lists them in an Xcode build (`scripts/make-xcodeproj.sh`, 112).

## Diagnostics and scripting

73. **done** `droidhud doctor`: checks the key source, health, identity, and read access to sessions, workstreams, computers and automations, with latency.
74. **built** The same checks in the app under Settings → API Keys → Diagnostics.
75. **done** `--json` output for `droidhud status` (respects filters) and `droidhud needs`.

## Catch-up

76. **done** Daily digest: started, finished, still working, waiting on you, PRs and credits. `droidhud digest [hours]`.
77. **built** "Copy Today's Digest" in the menu bar menu.
78. **done** Snooze policy: silences all notifications until a time (30 min, 1 hour, 4 hours, tomorrow 9:00).
79. **built** Snooze submenu in the menu bar menu, showing when the snooze ends, with a resume option.

## Visibility

80. **built** "Quiet" chip on session cards for stuck droids, with the time of last activity.
81. **done** Quiet count in the CLI status header.
82. **done** Demo world includes a stuck droid; replying to it or interrupting it clears the stuck state.

## Spend

83. **done** Top spenders and credits-by-repo rankings (`droidhud stats`).
84. **built** Dashboard "Top spenders" and "Credits by repo" cards; click a spender to select it.

## Mac readiness

85. **done** `scripts/mac-check.sh`: toolchain, secret scan, build, tests, CLI smoke test, app bundle and signature check in one step.
86. **done** Second compile-risk review: smaller views, and pure app logic moved into the core with 15 more tests.
87. **done** HTML mockups of the HUD, themes, popover, dashboard and notifications (`design/mockups/`).

## Workstreams

88. **done** Workstream progress: agents finished out of total, plus working and waiting counts, with a bar in `droidhud status`.
89. **built** Segmented progress bar and label on each workstream in the menu bar popover.

## Pull requests

90. **done** "Pull request opened" event when a droid links a new pull request, in the watch feed and notifications.
91. **done** `droidhud prs [filter…]`: every linked pull request as owner/repo#number with its droid and state, newest first, with `--json`.
92. **built** Dashboard "Pull requests" card: the eight most recent, click to open on GitHub, right-click to select the droid.
93. **done** Demo droids sometimes open a pull request when they finish.

## Triage

94. **done** Waiting queue: droids that need you, longest wait first. `droidhud needs` uses it, and so does the "next droid that needs you" hotkey.
95. **built** "waiting 12m" chip on session cards once a droid has waited a minute, with the time it started waiting.
96. **done** `droidhud repos`: droids, running, waiting, idle, pull requests and credits per repository, with `--json`.
97. **done** `droidhud open <id>`: prints the session's Factory link and opens it in the browser when run in a terminal.

## Honest writes

98. **done** Write audit: the app writes only through three documented endpoints (answer prompt, send message, interrupt). The test suite checks them against the OpenAPI spec when it is available. Refused writes (403 or 409) explain themselves and open the session in Factory; interrupt sends no body, as the spec defines.

## Widgets, Shortcuts and system integrations

99. **done** Widget summary in the core: `WidgetSnapshot` (counts, most urgent droids, activity sparkline, credits today, budget, connection, theme), written atomically to the App Group container, with version and size checks, and a reload gate that spends WidgetKit's budget only on visible changes (immediately when the needs-you count or connection changes, otherwise at most once a minute).
100. **built** Widgets: Needs You (small), Droid Fleet (medium), Droid Board (large: five droids; extra large: two columns of five). They follow the HUD theme (on the Factory themes: flat panel with a hairline, Geist with uppercase Geist Mono labels, light numerals and a plain activity line; the extension bundles its own copy of Geist), show "waiting 18m" / "running 2h" labels in the HUD cards' short form (computed in the core and refreshed each minute by the timeline, not drawn as clocks that read like a time of day), flag stale data after 10 minutes, and tap through to the next droid, a session or the dashboard.
101. **built** Watch a Droid widget (small, medium): pick one droid in the widget's settings, or leave it empty to follow whichever needs you most.
102. **built** Control Center and menu bar controls on macOS 26: Next Droid (shows the needs-you count) and Toggle Droid HUD. Compiled only with the macOS 26 SDK (Swift 6.2); older Xcodes leave them out.
103. **built** Shortcuts actions: Get Droid Status (spoken sentence), Find Droids (by state and text, returns droids), Open Droid in HUD, Open Droid in Factory, Show Next Droid That Needs Me, Snooze Droid Notifications, Toggle HUD, Open Dashboard, Refresh. Droids are a Shortcuts type with title, state, repo, branch, waiting-since, pull requests and Factory link.
104. **built** Write actions for Shortcuts, each asking for confirmation first: Reply to Droid (`POST …/messages`) and Allow Droid Once (`POST …/elicitations/{requestId}`). They share the HUD's write paths and fallbacks, so a refusal opens the droid in Factory.
105. **built** Siri phrases for status, next droid, find, open, reply, toggle, snooze and dashboard.
106. **built** Spotlight: droids and workstreams are indexed with state, repo, branch, workstream, model and PR keywords; only changed items are re-sent; demo droids are cleared when you leave demo mode; picking a result focuses the droid in the HUD. Can be turned off (Settings → Integrations), which removes them.
107. **built** Focus filter: per Focus, choose All alerts / Only droids that need me / Only pinned droids / No alerts, limit to some repositories, and hide the HUD (it comes back when the Focus ends, unless you changed it meanwhile).
108. **done** `droidhud://` hardening: ids must look like ids, text and queries are length-capped and stripped of control and bidi-override characters, URLs with credentials, ports, extra path parts or repeated parameters are rejected, links are rate-limited (8 per 5 seconds), only one confirmation prompt shows at a time, and a link that switches demo mode asks first.
109. **done** Core logic for the above, tested on Linux: droid lookup for Shortcuts, spoken fleet status, reply validation, Spotlight records and diffing, Focus filter rules and HUD restore.
110. **built** Settings → Integrations: widget and Spotlight switches, App Group status, the active Focus filter, and copyable `droidhud://` links.
111. **built** `scripts/bundle-app.sh` embeds the widget extension (`Contents/PlugIns/DroidHUDWidgets.appex`, sandboxed, App Group entitlement) and signs inside-out. `WIDGETS=0` leaves it out; `TEAM_ID` and `SIGN_IDENTITY` sign with a real identity. Ad-hoc builds embed the widgets, but macOS may not let an ad-hoc widget read the App Group, so widgets may show "Open Droid HUD" until the app is signed with a team.
112. **built** `Xcode/project.yml` (XcodeGen) and `scripts/make-xcodeproj.sh`: an Xcode build of the app and widget extension, which is the build that makes Shortcuts and Siri list the actions.
113. **planned** Lock Screen widgets: macOS has no Lock Screen widget slots; the same widgets show on the desktop and in Notification Center.

## Planned

114. **built** Desktop widget: see 99–102.
115. **partial** Screenshots in the README: the README shows a hero image and mockups rendered from demo data; real screenshots need a Mac build.

## Look, motion and sound

The macOS items in this section were written against the macOS 14 SDK and reviewed for compile risk; macOS CI has not built them yet.

116. **done** Theme styles in the core: backdrop (solid, glass, scanlines, CRT, grid), status-ring style, glow, border width, label case, brand title, family and matching sound pack for every theme.
117. **done** Contrast checks: every theme meets WCAG AA (4.5:1 text, 3:1 state colors) and a test keeps it that way; "Increase contrast" derives a 7:1 version of any theme. Factory Light's secondary, queued and idle grays were darkened slightly to pass.
118. **done** Motion model: full, subtle and off, following the system's Reduce Motion unless you override it. Per-state motion (running sweeps, needs-you ripples faster, idle is still), deterministic confetti, and celebration rules (one per droid, a pull request beats a plain finish).
119. **done** Six sound packs synthesized in code, no audio files: Factory (quiet wooden taps, the Factory themes' default), Holo, Arcade, Glass, Grid, plus macOS sounds and Silent. Rendered to 16-bit WAV, normalized, click-free; `DROIDHUD_EXPORT_SOUNDS=/some/dir swift test --filter testExportSoundsWhenAsked` writes them out for listening.
120. **built** Animated status rings around each droid's dot (arc, ticks or orbit by theme; hairlines on the Factory themes), a ripple while it needs you, and a steady halo when motion is off.
121. **built** Themed backdrops: CRT tube (scanlines, refresh bar, flicker, vignette, RGB fringe) and a scrolling Tron grid floor with a synthwave sun. A setting turns these effects off.
122. **built** Matched-geometry transitions: cards morph between compact and expanded layouts, the selection highlight slides between rows, and new droids slide in.
123. **built** "Done" and "PR opened" celebration on a card when its droid finishes, with a small confetti burst in the theme's colors (Factory themes keep to neutrals and orange).
124. **built** Settings → Look & Sound: theme gallery, motion level, Reduce Motion override, text size, contrast, state shapes, celebrations, backdrop effects, sound pack, volume and previews, and a live contrast report.
125. **built** Accessibility: VoiceOver labels for each card header (state, title, wait time, repo) with Reply, Open, Pin and Mute actions, spoken counters and fleet summary, header traits; text size setting scales every HUD font; optional shapes per state so state never relies on color alone (on by default in the Accessible themes and when the system asks to differentiate without color); Increase Contrast follows the system setting.

## Tests and API coverage

126. **done** Contract tests: for 32 Factory API operations the HUD uses, JSON bodies synthesized from the OpenAPI response schemas (a minimal body with only required fields and a full body with every field) must decode into the HUD's models. A second suite checks every request the client builds (method, path, query parameters) against the spec's 149 operations, including demo mode's calls. `Tests/tools/contract_fixtures.py` regenerates the bodies from a fresh `openapi.json`.
127. **done** Two API contract bugs found and fixed: session `tags` are objects, not strings (a tagged session would have failed the whole session list), and computer metrics take an ISO 8601 `start`, not epoch milliseconds.
128. **done** Live fixtures: `Tests/tools/capture_live_fixtures.py` records read-only GET responses from the real API, scrubbed of ids, text, URLs and IPs, and the tests decode them. The service account used here sees few sessions, so the fleet-scale cases use generated data.
129. **done** Mock Factory API: an in-process mock for tests (routes by operation, injects 429/5xx/timeouts, skews the server clock, logs requests the spec doesn't document) and a real HTTP mock, `Tests/tools/mock_factory_server.py`. `Tests/tools/cli_smoke.sh` runs 23 CLI commands against the HTTP mock, in CI (the Linux job in `.github/workflows/ci.yml`) and on the packaged Linux CLI in the release workflow. It then arms faults (503, 502, 429, 401) and checks each command either recovers or fails with a clear message.
130. **done** Edge cases under test: pagination (repeated cursors, empty pages, page caps), 429 and 5xx backoff, `Retry-After` as seconds or an HTTP date, auth failures not retried as outages, ids with slashes or spaces escaped as one path segment, base URLs with a path prefix.
131. **done** Clock-skew correction: the client estimates the server's clock offset from response `Date` headers and shifts timestamps when it is 5 seconds or more, so "waiting 3m" stays right on a Mac whose clock is off. Times slightly in the future read "just now".
132. **done** Pending prompts no longer flicker: if a prompt fetch fails, the droid keeps its previous prompts and stays "needs you". Likewise a failed automations or runs fetch keeps the last ones, so the next refresh doesn't announce old runs again. Prompt fetches are capped at 32 per refresh, flagged droids first, oldest first.
133. **done** Scale: snapshot build is index-based (10,000 sessions in about 0.25 s, debug build on Linux); per-workstream agents and progress are computed in one pass (`agentsByWorkstream()`, `workstreamProgress()`). Performance tests hold budgets for 2,000 and 10,000 sessions and a full refresh of 1,500 sessions through the mock.
134. **done** More API coverage in the core client: computer by id and by name, computer providers, automation detail, automation run alerts, org default automation target, readiness reports, wiki runs and history, environments, token analytics. Each is a documented GET; demo mode answers all of them.
135. **done** CLI: `droidhud usage` (credit windows and limits), `readiness [repo]`, `wiki [repo-url]`, `environments`, `computer <id|name>`, `automation <id>`, each with `--json`. Run read-only against the live API: the service account has no usage windows, readiness reports or wikis, and token analytics returns 403 for it, which the CLI explains.
136. **built** Dashboard "Workspace" page: plan usage windows (Standard and Core, 5 hours/week/month) as meters with "resets in", the newest agent readiness report per repo (click opens its session), wiki runs with page counts and video status, and environments with build status and failure reasons; each card loads in parallel and fails on its own, with a quiet "This key can't read …" for 403s.

## Release and distribution

137. **done** Update check against GitHub releases: SemVer comparison, pre-release channel, skip this version, rate-limit handling, once a day by default. Tested against mocked GitHub responses and run live (`droidhud update`).
138. **done** `droidhud version` and `droidhud update [--pre] [--json]`; neither needs a Factory key.
139. **built** In-app update check: "Check for Updates…" / "Update Available…" in the menu bar menu, Settings → General → Updates, and a toast when a daily check finds one. Homebrew installs are pointed at `brew upgrade --cask droid-hud`. Nothing installs on its own.
140. **built** Release workflow (`.github/workflows/release.yml`): on a `v*` tag, a universal app, DMG, zip, CLI tarballs for macOS and Linux x86_64, SHA-256 checksums, rendered Homebrew cask and formula, and a draft GitHub release with notes from CHANGELOG.md. Passes actionlint; the Linux CLI, Homebrew rendering, release notes and `scripts/release.sh` run on Linux. The macOS jobs haven't run yet.
141. **built** Optional Developer ID signing and notarization (`scripts/sign-notarize.sh`), used when the signing secrets are set; ad-hoc signing otherwise.
142. **done** Homebrew cask and CLI formula templates (`packaging/homebrew`), rendered with real checksums per release.
143. **done** `scripts/release.sh`: moves Unreleased notes in CHANGELOG.md under the new version, stamps it, commits and tags.
144. **done** Landing page in `site/` (plain HTML and CSS, theme switcher, real CLI demo output), built by `.github/workflows/pages.yml`, which deploys to GitHub Pages once Pages is turned on and `PAGES_ENABLED` is set.
145. **done** README with hero image and feature tour, CONTRIBUTING, SECURITY, LICENSE (MIT), CHANGELOG, docs/RELEASING.md, issue and pull request templates, Dependabot for actions.
146. **done** Lint workflow: actionlint, shellcheck, Ruby syntax of the Homebrew templates and a release-tooling dry run.

## Terminal dashboard (`droidhud top`)

147. **done** Full-screen dashboard on macOS and Linux with no dependencies: raw termios, alternate screen, only changed rows redrawn, resize-aware, terminal restored on exit.
148. **done** Responsive layouts: wide (sidebar with activity, credits, workstreams, events), medium (sparkline strip, workstreams and events side by side), narrow, and a message below 40×12. `z` zooms the focused pane.
149. **done** Needs-you pane: longest wait first, prompt gist (command and impact, or question and options), wait time turning red after 15 minutes, pulsing marker.
150. **done** Droids table grouped under workstreams, with spinners, quiet (stuck) markers, elapsed time, per-droid credit burn sparklines, credits, model and repo. Columns drop as the terminal narrows.
151. **done** Workstreams pane with segmented progress bars (done, working, waiting); `Enter` filters the droids to that workstream.
152. **done** Activity chart (10 minutes, amber where droids waited on you), credits pane with burn rate and top spenders, event feed.
153. **done** Keyboard navigation: `j`/`k`, `g`/`G`, page keys, `Tab`, `1`–`4`, `n` next waiting droid, `?` help.
154. **done** Filter with the query language (`/`), six sorts (`s`), grouping (`w`), hide idle (`.`), pause (`p`), refresh (`R`).
155. **partial** Answer from the terminal: allow once, pick any API-accepted option, answer questions by number or typed text (multi-question and multi-select), deny or dismiss, reply, interrupt. Each shows what it will send and its endpoint and waits for `y` (capital `Y` for broad grants); refusals explain and `o` opens Factory. Tested in demo mode and against the demo world through the real client; not run against live sessions.
156. **done** Every app theme in truecolor or 256 colors, a live-preview theme picker (`t`), and a monochrome mode (`--color none`, `NO_COLOR`).
157. **done** Session details with recent messages (`v`), open in Factory (`o`).
158. **done** Demo mode replays ten minutes of the simulated fleet so the charts have history on first draw.
159. **done** 70 tests for layout at every size, frame geometry, wide characters, row diffing, colors, key parsing and every write flow.
160. **done** `scripts/tui-screenshots.sh`: real PNG captures of `droidhud top` running in demo mode (tmux, rendered in headless Chrome).

## Tests and API coverage, continued

161. **done** CLI retries: one-shot commands retry a 429, 5xx or network error up to twice (waiting out `Retry-After` up to 10 s, otherwise 0.5 s then 1 s). Only GETs and writes that carry an `Idempotency-Key` are retried, reusing the same key as the API asks, so a reply is never sent twice; interrupt is never retried. The HUD and `droidhud watch` keep their own poll backoff and don't retry inside a request.

## Release and distribution, continued

162. **done** `docs/CLI.md`: every command, option, filter, environment variable and exit code, with scripting examples. Linked from the README.
163. **done** `droidhud top` in the README feature tour and on the landing page: real captures in Factory Dark and Light that follow the reader's color scheme, regenerated by `scripts/render-tui-images.sh`.

## Terminal dashboard, continued

164. **done** Window title shows how many droids need you (the old title comes back on exit), and an opt-in bell (`--bell`) rings when a droid starts waiting on you. Checked in tmux: title set and restored, bell only with `--bell`.
165. **done** `droidhud top --once [--size WxH]`: one frame to stdout for pipes, CI and status scripts; plain text when piped, exit 1 when nothing could load.
166. **done** Header chips drop whole, lowest priority first, so "need you" survives on narrow terminals; a failed first load shows the error instead of "Loading…"; monochrome workstream bars use a distinct shape per segment.
167. **done** Mouse: click selects a row in any pane, a second click opens it like `Enter`, the wheel scrolls the pane under the pointer; modals ignore the mouse. `--no-mouse` leaves the mouse to the terminal. Checked in tmux with raw SGR mouse reports; mouse mode is switched off on exit.
168. **done** Message search (`f`): searches every session's messages through `POST /api/v0/sessions/search`, lists matches with snippets, opens a match's details, or opens Factory for sessions outside the current list. Run in demo mode only; not tried with the live key.
169. **done** Progress bars: the empty part is a subtle track tuned per theme (about 1.3:1 against the panel), and the finished part no longer uses the text color in themes whose accent is the text color (Factory Dark and Light, Phosphor, Amber), where it read as a solid white or black block. A test checks every theme. Modal drop shadows no longer erase the footer under them.

## First run and empty states

170. **done** First-run onboarding window: welcome, paste an API key (tested first, saved to the Keychain only if Factory accepts it), the `droidhud doctor` checks with a one-line verdict and one next action, theme picker with live preview, HUD corner and show/hide hotkey, and **Try demo mode**. It opens once (on first launch without a key) and comes back from Settings → General → **Show Welcome Again…**. Checked on a real Mac against the mock API: rejected key (401) not saved, good key saved and all 8 checks green, theme and corner applied live.
171. **done** Empty and error states for the HUD, menu bar popover, dashboard sections and search: no key, no droids yet, offline, key rejected (401), rate-limited (429), Factory errors (5xx), no access (403). Each says what happened and offers one action (set up, replace key, retry now, poll less often, open Factory). A stale-data banner keeps the last droids visible when a refresh fails. Logic lives in `DroidHUDCore` (`EmptyState`, `ConnectionVerdict`, `OnboardingFlow`) with tests.
172. **done** Main menu (App, Edit, Window) so ⌘V, ⌘C, ⌘A and ⌘Z work in every text field, including the API key field.
