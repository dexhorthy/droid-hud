# Releasing Droid HUD

Releases are built by GitHub Actions from a version tag. You prepare the tag locally; the workflow
builds, checks and uploads everything, and leaves a **draft** release for you to review and publish.

## Cut a release

```sh
git switch main && git pull
scripts/release.sh 0.2.0 --dry-run    # preview the CHANGELOG change
scripts/release.sh 0.2.0              # moves Unreleased notes under [0.2.0], stamps the version, commits, tags v0.2.0
git push origin HEAD v0.2.0
```

Use a pre-release version (`1.0.0-beta.1`) to publish a pre-release; the app only offers those to people
who turned on "Include pre-releases".

## What the workflow does

`.github/workflows/release.yml`, on a `v*` tag:

| Job | Runs on | Produces |
| --- | --- | --- |
| Version | Ubuntu | Checks the tag is SemVer and that CHANGELOG.md has a section for it |
| macOS app and CLI | macos-15 | `DroidHUD-<v>.dmg`, `DroidHUD-<v>.zip` (universal app), `droidhud-<v>-macos-universal.tar.gz`; runs the tests and verifies architectures, signature, Info.plist version and the CLI's reported version |
| Linux CLI | swift:6.0 container | `droidhud-<v>-linux-x86_64.tar.gz` (Swift runtime linked statically; needs libcurl) |
| Draft GitHub release | Ubuntu | Homebrew `droid-hud.rb` and `droidhud.rb` with real checksums, `SHA256SUMS.txt`, release notes from CHANGELOG.md, and a draft release with every file attached |

Run the workflow by hand (Actions → Release → Run workflow) to build the artifacts for any version
without creating a release. They're attached to the run.

## Signing and notarization

Without secrets, the app is ad-hoc signed. It runs, but macOS warns on first launch and users must
approve it in System Settings → Privacy & Security. To ship a notarized build, add these repository
secrets. The workflow imports the certificate (`scripts/sign-notarize.sh setup`), passes the identity
and team to `scripts/bundle-app.sh` (which signs the widget extension and the app with their
entitlements, and uses the App Group `<TEAM_ID>.com.dexhorthy.droidhud`), then notarizes and staples
the app and the disk image:

| Secret | What it is |
| --- | --- |
| `MACOS_CERTIFICATE_P12_BASE64` | Developer ID Application certificate exported as .p12, then `base64 -i cert.p12` |
| `MACOS_CERTIFICATE_PASSWORD` | The .p12 password |
| `MACOS_SIGNING_IDENTITY` | For example `Developer ID Application: Dexter Horthy (TEAMID)` |
| `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD` | Apple ID, team ID and an app-specific password for `notarytool` |

## After publishing

1. Review the draft release on GitHub, then publish it. The app's update check sees it right away
   (`droidhud update` shows the same thing).
2. Update the Homebrew tap: copy `droid-hud.rb` to `Casks/` and `droidhud.rb` to `Formula/` in
   `dexhorthy/homebrew-tap` (see `packaging/homebrew/README.md`).
3. The landing page in `site/` deploys on its own when `site/` changes on main.

## Local building blocks

| Script | Does |
| --- | --- |
| `scripts/set-version.sh <v>` | Stamps `DroidHUDVersion.current` |
| `scripts/bundle-app.sh` | Builds and signs `dist/Droid HUD.app` with its widget extension (`UNIVERSAL=1` for both architectures; ad hoc unless `SIGN_IDENTITY` is set) |
| `scripts/make-dmg.sh <v>` | Packs the app into `dist/DroidHUD-<v>.dmg` |
| `scripts/sign-notarize.sh setup\|app\|dmg` | Certificate import, notarization and stapling, and disk image signing, when configured |
| `scripts/package-cli.sh <v>` | Builds and tars the CLI for this platform |
| `scripts/release-notes.sh <v>` | Prints that version's CHANGELOG section |
| `scripts/render-homebrew.sh <v> dist` | Fills the Homebrew templates with checksums |
| `scripts/build-site.sh <out>` | Assembles the landing page with the mockup images |
| `scripts/render-hero.sh` | Re-renders `docs/images/hero.png` |
