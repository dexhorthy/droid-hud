# Changelog

All notable changes to Droid HUD are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). `scripts/release.sh` moves the Unreleased notes under
a new version when you cut a release.

## [Unreleased]

The first release. Everything below is new.

### macOS app

- Menu bar item with a live needs-you or running count, a pulsing icon while a droid waits on you, and a popover with droids, workstreams and an activity feed.
- Floating HUD panel that stays on top across Spaces and full-screen apps, in compact and expanded layouts, with opacity, click-through and corner snapping.
- Thirteen themes, with Factory Dark as the default and Factory Light beside it; every theme meets WCAG AA contrast. Sound packs, animated status rings, celebrations and Reduce Motion support.
- Desktop widgets (small, medium and large), Control Center controls, Shortcuts actions, Spotlight and a Focus filter.
- Act in place: allow or deny permission prompts, answer ask-user questions, reply and interrupt, each through a documented Factory endpoint. When Factory refuses, the HUD explains and opens the session in Factory.
- Notifications with Allow once, Reply, Open and Mute actions; quiet hours, snooze, per-event choices, sounds and spoken alerts.
- Watchdogs: stuck-droid alerts, a daily credit budget and reminders when a droid keeps waiting on you.
- Dashboard window: fleet stats, activity chart, top repos, models and spenders, pull requests, automations with 7-day run stats, computers, and message search.
- Command palette (⌥⌘K), global hotkeys and keyboard navigation in the HUD.
- `droidhud://` links, launch at login and export to JSON, CSV or Markdown.
- Update check against GitHub releases: once a day (or on demand from the menu bar and Settings → General), with skip-this-version and an optional pre-release channel.

### `droidhud` CLI

- `status`, `watch`, `needs`, `workstreams`, `show`, `search`, `automations`, `computers`, `stats`, `prs`, `repos`, `digest`, `export`, `whoami`, `doctor` and `open`.
- `reply`, `approve`, `deny`, `answer` and `interrupt` through the same documented endpoints as the app.
- `--json` output for scripting, the HUD query language for filters, and `--demo` for a simulated fleet.
- `top`: a full-screen terminal dashboard with panes for needs you, droids, workstreams, activity, credits and events. Answer, reply and interrupt from the keyboard, with a confirmation that shows the endpoint before each write. Any app theme, truecolor or 256 colors.
- `usage`, `readiness`, `wiki`, `environments`, `computer <id|name>` and `automation <id>`, each with `--json`.
- `version` and `update` (checks GitHub for a newer release; needs no key).
- Retries a 429, 5xx or network error up to twice, waiting out a `Retry-After` of up to 10 seconds, so one hiccup doesn't fail a command. A reply is never sent twice, and interrupt is never retried.
- A full command reference with filters, JSON output and exit codes in `docs/CLI.md`.

### Project

- Credentials from the Keychain, `FACTORY_API_KEY` or `~/.config/droid-hud/config.json`, never stored in the repo; a pre-commit and CI secret scan.
- Release workflow: universal app, DMG, zip, CLI tarballs for macOS and Linux, SHA-256 checksums, Homebrew cask and formula, and a draft GitHub release for every `v*` tag. Developer ID signing and notarization run when the secrets are set.
- A landing page in `site/`, published to GitHub Pages.
