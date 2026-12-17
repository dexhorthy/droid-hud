# Droid HUD

A native macOS heads-up display for every Factory droid you have running. It lives in the menu bar, floats a HUD over your desktop, and tells you the moment a droid finishes or needs you. You can approve permission prompts, answer questions and reply without opening Factory.

It ships with a terminal twin, `droidhud`, that runs anywhere Swift runs (including Linux) and uses the same engine.

> Screenshots to come. The app has not yet been run on a Mac; see [Status](#status). Until then, here are **mockups** rendered from demo data with the app's real theme colors (HTML replicas, not app screenshots; regenerate with `python3 design/mockups/build.py`):

| HUD panel | Menu bar popover |
| --- | --- |
| ![HUD panel mockup](design/mockups/hud-panel.png) | ![Menu bar popover mockup](design/mockups/menubar-popover.png) |

More: [dashboard](design/mockups/dashboard.png), [Factory Dark and Light themes](design/mockups/hud-themes.png), [notification](design/mockups/notification.png).

## What it does

- **Menu bar item** with a live count of droids that need you, a pulsing icon, and a popover with every droid, workstream and recent event.
- **Floating HUD panel** that stays on top across Spaces, with themes (Factory Dark by default, Factory Light, Midnight Glass, Phosphor, Amber, Synthwave, Paper), opacity, click-through and corner snapping.
- **Act in place**: allow or deny permission prompts, answer ask-user questions, send a reply, interrupt a droid. These use Factory's documented session endpoints. Factory enables replies and interrupts for selected orgs only, and some prompt options can only be chosen in Factory. When the API says no, the HUD tells you and opens the session in Factory.
- **Notifications** with actions (Allow once, Reply, Open, Mute), quiet hours, per-event choices, sounds and optional speech.
- **Dashboard window** with fleet stats, activity charts, a session browser, automations and their runs, computers and their metrics, and message search.
- **Command palette** (⌥⌘K) and global hotkeys.
- **Query language** for filtering: `is:running repo:web -is:idle model:opus "release notes"`.
- **Demo mode** with a simulated fleet, so you can try everything without a key.

The full numbered list, with status, is in [FEATURES.md](FEATURES.md).

## Setup: add your Factory API key

Create a key in the Factory app (Settings → API keys). Droid HUD looks for it in this order and uses the first one it finds:

1. **Keychain (recommended).** Open Droid HUD → Settings → API Keys, paste the key, click **Save to Keychain**, then **Test**. Keys are stored per profile, so you can switch between accounts or orgs.
2. **Environment variable.** `export FACTORY_API_KEY=fk-...` before launching (handy for the CLI).
3. **Config file.** `~/.config/droid-hud/config.json`:

   ```json
   { "apiKey": "fk-...", "baseURL": "https://api.factory.ai", "webBaseURL": "https://app.factory.ai" }
   ```

   Keep this file private (`chmod 600`). It is git-ignored in this repo.

Droid HUD only reads your sessions, except when you explicitly approve, answer, reply or interrupt from the HUD.

## Build and run on a Mac

Requirements: macOS 14 or later and Xcode 16 (Swift 6 toolchain).

```sh
git clone https://github.com/dexhorthy/droid-hud.git
cd droid-hud
scripts/install-hooks.sh          # pre-commit secret scan
OPEN=1 scripts/bundle-app.sh      # builds dist/Droid HUD.app and launches it
```

To check everything in one go (toolchain, secret scan, build, tests, CLI smoke test, app bundle and signature), run:

```sh
scripts/mac-check.sh --open       # --clean for a fresh .build; full log in dist/mac-check.log
```

`UNIVERSAL=1 scripts/bundle-app.sh` builds an arm64 + x86_64 app. The app is ad-hoc signed, so the first launch may need right-click → Open. Notifications need the bundled app (not `swift run`).

For quick iteration you can also run `swift run DroidHUD`, or open `Package.swift` in Xcode.

Default hotkeys:

| Hotkey | Action |
| --- | --- |
| ⌥⌘D | Show or hide the HUD |
| ⌥⌘K | Command palette |
| ⌥⌘J | Jump to the next droid that needs you |
| ⌥⌘B | Open the menu bar popover |

In the HUD: `j`/`k` move, `a` allows the selected droid's permission prompt once, `o` opens in Factory, `p` pins, `m` mutes, `c` switches between compact and expanded, `f` or `/` opens the filter, `Esc` clears it.

## The CLI

```sh
swift run droidhud --demo          # try it on simulated data
swift run droidhud                 # snapshot of every droid
swift run droidhud --demo top      # full-screen terminal dashboard (like htop, for droids)
swift run droidhud watch           # live view with an event feed
swift run droidhud needs           # only droids waiting on you
swift run droidhud approve <id>    # allow a pending permission prompt once
swift run droidhud doctor          # check the key and API access
swift run droidhud digest          # what happened today, ready to paste into a stand-up
swift run droidhud prs             # every pull request your droids linked, newest first
swift run droidhud repos           # droids, PRs and credits per repository
swift run droidhud status --json   # machine-readable output for scripts
swift run droidhud help
```

### `droidhud top`

A full-screen terminal dashboard that runs on macOS and Linux with no dependencies beyond the binary (raw termios and ANSI escapes). Panes: Needs you (longest wait first, with each prompt's gist), Droids (grouped under their workstreams, with per-droid credit burn sparklines), Workstreams (segmented progress bars), Activity (10-minute chart), Credits (burn rate and top spenders), Events, and a strip for the selected droid.

Keys: `j`/`k` move, `Tab` switches pane, `Enter` answers the selected prompt or shows details, `a` allows once, `d` denies, `r` replies, `i` interrupts, `n` jumps to the next droid waiting on you, `/` filters with the query language, `s` sorts, `t` picks a theme, `z` zooms a pane, `p` pauses, `o` opens in Factory, `?` lists everything. Every write shows what it will send and the endpoint, and waits for `y`; grants broader than one request need a capital `Y`. If Factory refuses, the dashboard says why and `o` opens the session in Factory.

Options: `--theme <id>` (any app theme, such as `factory`, `midnight`, `phosphor`, `tron` or `paper`; `t` lists them), `--color truecolor|256|none` (detected by default; `NO_COLOR` is respected), `--interval S`, plus `--stall`, `--budget` and `--remind` like `watch`. Trailing words are an initial filter: `droidhud top is:running repo:web`.

`scripts/tui-screenshots.sh` captures PNGs of it running in demo mode (needs tmux and Chrome).

## Development

```sh
swift build
swift test                         # core tests run on macOS and Linux
scripts/check-secrets.sh --all     # scan the tree for credentials
```

Layout:

- `Sources/DroidHUDCore`: platform-independent API client, models, snapshot engine, query language, notification policy, themes, demo world.
- `Sources/DroidHUDCLI`: the `droidhud` command.
- `Sources/DroidHUDTUI`: `droidhud top`: screen buffer, layout, key parsing, the dashboard model and renderer, and the terminal run loop.
- `Tests/DroidHUDTUITests`: layout, rendering and key-handling tests for `droidhud top`.
- `Sources/DroidHUD`: the macOS app (SwiftUI + AppKit).
- `Tests/DroidHUDCoreTests`: tests with scrubbed fixtures from the real API.

CI (`.github/workflows/ci.yml`) runs a secret scan, Linux tests, and a macOS build, test and app bundle.

## Status

The core library and CLI are tested on Linux and against the live Factory API. The macOS app is code-complete but was written on Linux, so it has not been compiled or run on a Mac yet; the macOS CI job is the first check. Expect some fixes there.
