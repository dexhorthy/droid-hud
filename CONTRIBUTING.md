# Contributing to Droid HUD

Thanks for helping. Droid HUD is a Swift package: a platform-independent core (`DroidHUDCore`), a CLI
(`droidhud`) and a macOS app (`DroidHUD`). Most logic lives in the core so it can be tested on Linux.

## Set up

```sh
git clone https://github.com/dexhorthy/droid-hud.git
cd droid-hud
scripts/install-hooks.sh     # pre-commit secret scan, required
swift build
swift test
```

You need Swift 6 (Xcode 16 on macOS 14+, or a Swift 6 toolchain on Linux). The app target builds only on
macOS; on Linux it compiles to a stub, so `swift build` and `swift test` work everywhere.

Try things without a Factory key: `swift run droidhud --demo`, or turn on Demo mode in the app.

On a Mac, `scripts/mac-check.sh --open` runs the whole check (toolchain, secret scan, build, tests,
CLI smoke test, app bundle and signature) and launches the app.

## Making a change

- **Put logic in the core.** If it can be expressed without AppKit or SwiftUI, it belongs in
  `Sources/DroidHUDCore` with a test in `Tests/DroidHUDCoreTests`. Views should stay thin.
- **Only documented endpoints.** Every call must map to an endpoint in Factory's public API
  ([OpenAPI spec](https://docs.factory.com/openapi.json)). If the API can't do something, open the
  session in Factory instead of guessing. Writes need an entry in `WriteAction` and a test.
- **Never commit credentials.** Keys come from the Keychain, `FACTORY_API_KEY` or
  `~/.config/droid-hud/config.json`. Test fixtures are scrubbed; use placeholders such as `fk-example`.
  The pre-commit hook and CI run `scripts/check-secrets.sh`.
- **Keep FEATURES.md honest.** Mark new features `done` (tested or run), `built` (macOS code not yet run
  on a Mac), `partial` (with the gap noted) or `planned`.
- **Add a line to CHANGELOG.md** under `## [Unreleased]` for anything a user would notice.
- **Shell scripts and workflows** must pass `shellcheck scripts/*.sh` and `actionlint`. The Lint workflow
  checks both.

## Pull requests

Small, focused pull requests are easiest to review. Fill in the template: what changed, how you
tested it, and screenshots or a recording for anything visible. CI runs the secret scan, Linux tests,
a macOS build with app bundle, and lint.

## Releasing

Maintainers: see [docs/RELEASING.md](docs/RELEASING.md).

## Code of conduct

Be kind and assume good intent. Harassment isn't tolerated; maintainers may remove comments or ban
contributors who don't follow this.
