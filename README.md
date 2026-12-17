<p align="center">
  <img src="docs/images/hero.png" alt="Droid HUD: the floating HUD panel over the dashboard (mockup rendered from demo data)" width="100%">
</p>

<p align="center">
  <a href="https://github.com/dexhorthy/droid-hud/actions/workflows/ci.yml"><img src="https://github.com/dexhorthy/droid-hud/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/dexhorthy/droid-hud/releases"><img src="https://img.shields.io/github/v/release/dexhorthy/droid-hud?include_prereleases&label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
</p>

# Droid HUD

**Every Factory droid you're running, one glance away.**

Droid HUD is a native macOS menu bar app and floating heads-up display for your [Factory](https://factory.ai) droids. It shows which droids are running, which are done and which are waiting on you, and it lets you answer them without leaving your editor: allow a command, pick an answer, send a reply.

It comes with a terminal twin, `droidhud`, that runs anywhere Swift runs (including Linux) on the same engine.

> **Status:** the core library and CLI are tested on Linux, on macOS and against the live Factory API. The macOS app has been built and run on a real Mac (macOS 26, Xcode 26.2). The app pictures below are still **mockups** rendered from demo data with the app's real theme colors, not screenshots. See [Status](#status).

## Feature tour

### A HUD that floats over everything

A translucent panel stays on top across Spaces and full-screen apps. Droids that need you rise to the top with their question or permission prompt inline, so you can answer from the panel. Compact or expanded, with opacity, click-through and corner snapping.

<img src="design/mockups/hud-panel.png" alt="HUD panel mockup in the Factory Dark theme" width="420">

### The menu bar, at a glance

The menu bar icon shows how many droids need you and pulses until you look. Click for droids, workstreams (with progress bars) and an activity feed; right-click for quick actions, snooze and today's digest.

<img src="design/mockups/menubar-popover.png" alt="Menu bar popover and right-click menu mockup" width="100%">

### Notifications you can act on

Allow once, reply inline, open or mute, straight from the notification. Quiet hours, snooze, per-event choices, sounds and optional spoken alerts. Watchdogs flag droids that go quiet, droids left waiting and a daily credit budget.

<img src="design/mockups/notification.png" alt="Notification mockup with Allow once and Reply" width="560">

### A dashboard for the whole fleet

Fleet stats, an activity chart, top repos, models and spenders, every linked pull request, automations with their 7-day run history, computers and message search across sessions.

<img src="design/mockups/dashboard.png" alt="Dashboard mockup in Factory Light" width="560">

### Widgets and Control Center

Small, medium and large desktop widgets (who needs you, the droid you're watching, the whole board) and Control Center controls, in the same theme as the HUD.

<img src="design/mockups/widgets-desktop.png" alt="Desktop widget and Control Center mockups" width="100%">

### `droidhud top`, in your terminal

The same fleet as a full-screen terminal dashboard on macOS or Linux: needs you, droids under their workstreams with credit burn sparklines, activity, credits and events. Answer, reply and interrupt from the keyboard. This one is a real screenshot of the CLI in demo mode.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/tui-top-light.png">
  <img src="docs/images/tui-top-dark.png" alt="droidhud top: needs you, droids, workstreams, activity, credits and events panes on demo data" width="100%">
</picture>

### Thirteen themes

Factory Dark (the default) and Factory Light follow factory.ai's look: Geist, warm neutrals, hairlines, and orange only for droids that need you. Also Midnight Glass, Minimal Glass, Phosphor, CRT Holo, Grid, Amber Terminal, Synthwave, Paper, Daylight and two high-contrast themes. Every theme meets WCAG AA contrast, follows Reduce Motion, and can mark states with shapes as well as color.

<img src="design/mockups/hud-themes.png" alt="Compact HUD in Factory Dark and Factory Light" width="100%">

### And

- **Command palette** (⌥⌘K) with fuzzy search over droids and actions, plus global hotkeys.
- **Query language** for filters: `is:running repo:web -is:idle model:opus "release notes"`.
- **`droidhud://` links**, Shortcuts actions, Spotlight, launch at login, and export to JSON, CSV or Markdown.
- **Sound packs and motion**: synthesized sound packs, animated status rings and celebrations, all following Reduce Motion.
- **Demo mode** with a simulated fleet, so you can try everything without a key.
- **Update check** against GitHub releases, once a day or on demand. It only tells you; it never installs anything on its own.

The full numbered list, with honest status for each feature, is in [FEATURES.md](FEATURES.md).

## Install

### Download

Get `DroidHUD-<version>.dmg` from [Releases](https://github.com/dexhorthy/droid-hud/releases), open it and drag **Droid HUD** into Applications. Check the download against `SHA256SUMS.txt` from the same release:

```sh
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

Builds are notarized once a Developer ID is configured for releases. Until then, macOS blocks the first launch: open **System Settings → Privacy & Security** and click **Open Anyway**.

### Homebrew

```sh
brew install --cask dexhorthy/tap/droid-hud   # the app
brew install dexhorthy/tap/droidhud           # the CLI (macOS, Linux x86_64)
```

Each release attaches the cask and formula; the tap is set up as described in [packaging/homebrew](packaging/homebrew/README.md).

### From source

Requirements: macOS 14 or later and Xcode 16 (Swift 6).

```sh
git clone https://github.com/dexhorthy/droid-hud.git
cd droid-hud
scripts/install-hooks.sh          # pre-commit secret scan
OPEN=1 scripts/bundle-app.sh      # builds dist/Droid HUD.app and launches it
```

`scripts/mac-check.sh --open` checks everything in one go (toolchain, secret scan, build, tests, CLI smoke test, app bundle and signature) and launches the app. `UNIVERSAL=1 scripts/bundle-app.sh` builds for arm64 and x86_64. Notifications need the bundled app, not `swift run`.

## Add your Factory API key

Create a key in Factory (Settings → API keys). Droid HUD uses the first one it finds:

1. **Keychain (recommended).** On first launch the welcome window asks for the key, tests it and saves it. Later: Droid HUD → Settings → API Keys: paste the key, click **Save to Keychain**, then **Test**. Keys are stored per profile, so you can switch between accounts or orgs. **Run checks** under Diagnostics tests every endpoint the app reads.
2. **Environment variable.** `export FACTORY_API_KEY=fk-...` before launching (handy for the CLI).
3. **Config file.** `~/.config/droid-hud/config.json`:

   ```json
   { "apiKey": "fk-...", "baseURL": "https://api.factory.ai", "webBaseURL": "https://app.factory.ai" }
   ```

   Keep it private: `chmod 600 ~/.config/droid-hud/config.json`.

No key yet? Turn on **Demo mode** (Settings → General) or run `droidhud --demo`.

## Keyboard

| Hotkey | Action |
| --- | --- |
| ⌥⌘D | Show or hide the HUD |
| ⌥⌘K | Command palette |
| ⌥⌘J | Jump to the next droid that needs you |
| ⌥⌘B | Open the menu bar popover |

In the HUD: `j`/`k` move, `a` allows the selected droid's prompt once, `o` opens it in Factory, `p` pins, `m` mutes, `c` switches compact and expanded, `f` or `/` filters, `Esc` clears.

## The CLI

```sh
droidhud --demo                  # try it on simulated data
droidhud                         # snapshot of every droid
droidhud top                     # full-screen terminal dashboard (like htop, for droids)
droidhud watch                   # live view with an event feed
droidhud needs                   # droids waiting on you, longest wait first
droidhud approve <id>            # allow a pending permission prompt once
droidhud reply <id> "ship it"    # send a message
droidhud digest                  # what happened today, ready for stand-up
droidhud prs                     # pull requests your droids opened
droidhud repos                   # droids, PRs and credits per repository
droidhud status --json           # machine-readable output for scripts
droidhud usage                   # plan usage windows and token analytics
droidhud computers               # computers and their health
droidhud doctor                  # check the key and API access
droidhud update                  # is there a newer release?
droidhud help
```

From a checkout, use `swift run droidhud …`. Every command, option, filter and exit code is in the [CLI reference](docs/CLI.md).

### `droidhud top`

A full-screen terminal dashboard that runs on macOS and Linux with no dependencies beyond the binary (raw termios and ANSI escapes). Panes: Needs you (longest wait first, with each prompt's gist), Droids (grouped under their workstreams, with per-droid credit burn sparklines), Workstreams (segmented progress bars), Activity (10-minute chart), Credits (burn rate and top spenders), Events, and a strip for the selected droid.

Keys: `j`/`k` move, `Tab` switches pane, `Enter` answers the selected prompt or shows details, `a` allows once, `d` denies, `r` replies, `i` interrupts, `n` jumps to the next droid waiting on you, `/` filters with the query language, `s` sorts, `t` picks a theme, `z` zooms a pane, `p` pauses, `o` opens in Factory, `?` lists everything. Every write shows what it will send and the endpoint, and waits for `y`; grants broader than one request need a capital `Y`. If Factory refuses, the dashboard says why and `o` opens the session in Factory.

Options: `--theme <id>` (any app theme, such as `factory`, `midnight`, `phosphor`, `tron` or `paper`; `t` lists them), `--color truecolor|256|none` (detected by default; `NO_COLOR` is respected), `--interval S`, plus `--stall`, `--budget` and `--remind` like `watch`. Trailing words are an initial filter: `droidhud top is:running repo:web`.

The terminal's window title shows how many droids need you, so a background tab still tells you; the old title comes back on exit. `f` searches every session's messages (`POST /api/v0/sessions/search`) and opens a match's details. Clicking a row selects it and clicking it again opens it, and the wheel scrolls the pane under the pointer (`--no-mouse` turns this off; Shift-drag still selects text in most terminals). `--bell` also rings the terminal bell when a droid starts waiting on you. `--once` prints a single frame and exits, without needing a terminal: `droidhud top --once --size 120x40 > fleet.txt` (no color when piped unless you pass `--color`).

`scripts/tui-screenshots.sh` captures PNGs of it running in demo mode (needs tmux and Chrome).

## Security and privacy

- Your key stays in the Keychain, your environment or your own config file, and is masked wherever it's shown. It's only ever sent to the Factory API over HTTPS.
- Droid HUD only reads, except when you act: answering a prompt, replying or interrupting. Each uses a documented Factory endpoint ([write audit](docs/write-audit.md)); if Factory refuses, the HUD explains and opens the session in Factory.
- A `droidhud://reply` link never sends on its own. The app asks first, because any web page can open such a link.
- No telemetry. The update check calls GitHub's public releases API without credentials.

Found a vulnerability? See [SECURITY.md](SECURITY.md).

## Development

```sh
swift build
swift test                         # core tests run on macOS and Linux
scripts/check-secrets.sh --all     # scan the tree for credentials
```

| Path | What |
| --- | --- |
| `Sources/DroidHUDCore` | Platform-independent API client, models, snapshot engine, query language, notification policy, themes, demo world, update check |
| `Sources/DroidHUDCLI` | The `droidhud` command |
| `Sources/DroidHUDTUI` | The `droidhud top` full-screen terminal dashboard |
| `Sources/DroidHUD` | The macOS app (SwiftUI + AppKit) |
| `Tests/DroidHUDCoreTests` | Tests, with scrubbed fixtures from the real API |
| `Tests/DroidHUDTUITests` | Terminal dashboard tests (layout, widgets, rendering) |
| `site/` | The landing page, deployed to GitHub Pages |
| `scripts/`, `.github/` | Build, release and CI |

CI runs a secret scan, Linux tests, a macOS build with app bundle, and lint (actionlint, shellcheck). Releases are built from tags; see [docs/RELEASING.md](docs/RELEASING.md). Contributions are welcome: start with [CONTRIBUTING.md](CONTRIBUTING.md).

## Status

The core library and CLI are tested on Linux and macOS and against the live Factory API (read-only). The macOS app has been built, tested (`scripts/mac-check.sh`) and run on a real Mac with macOS 26 and Xcode 26.2, in demo mode and read-only against a live account. Widgets need a build signed with a team ID (`TEAM_ID=… scripts/bundle-app.sh`): ad-hoc builds leave widget data off. The write actions (allow, answer, reply, interrupt) are tested in demo mode and against the OpenAPI spec, not yet against live sessions.

## License

[MIT](LICENSE)
