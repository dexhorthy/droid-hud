#!/usr/bin/env bash
# Developer ID signing and notarization for releases. Every step is skipped, with a note, when its
# credentials are missing, so unsigned builds keep working.
#
#   scripts/sign-notarize.sh setup                       import the certificate into a temporary keychain
#   scripts/sign-notarize.sh app "dist/Droid HUD.app"    notarize and staple an app already signed by
#                                                        bundle-app.sh (SIGN_IDENTITY, TEAM_ID)
#   scripts/sign-notarize.sh dmg dist/DroidHUD-0.2.0.dmg sign, notarize and staple a disk image
#
# The app is signed by bundle-app.sh rather than here: it signs the widget extension and the app
# inside-out with their entitlements, which re-signing with --deep would strip.
#
# Environment (all optional; set as GitHub Actions secrets):
#   MACOS_CERTIFICATE_P12_BASE64  Developer ID Application certificate (.p12, base64)
#   MACOS_CERTIFICATE_PASSWORD    its password
#   MACOS_SIGNING_IDENTITY        e.g. "Developer ID Application: Dexter Horthy (TEAMID)"
#   APPLE_ID, APPLE_TEAM_ID, APPLE_APP_PASSWORD   for notarytool (app-specific password)
set -euo pipefail

kind="${1:?usage: sign-notarize.sh setup | app <path> | dmg <path>}"
[[ "$(uname)" == "Darwin" ]] || { echo "Signing needs macOS." >&2; exit 1; }
tmp="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"

can_notarize() { [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_PASSWORD:-}" ]]; }

notarize() {
  if ! can_notarize; then
    echo "▸ No notarization credentials; $1 is signed but not notarized."
    return 1
  fi
  echo "▸ Notarizing $1 (this can take a few minutes)…"
  xcrun notarytool submit "$1" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" --wait
}

case "$kind" in
  setup)
    if [[ -z "${MACOS_CERTIFICATE_P12_BASE64:-}" ]]; then
      echo "▸ No Developer ID certificate configured; the release will be ad-hoc signed."
      exit 0
    fi
    keychain="$tmp/droidhud-signing.keychain-db"
    kc_pass=$(openssl rand -hex 16)
    p12="$tmp/droidhud-cert.p12"
    printf '%s' "$MACOS_CERTIFICATE_P12_BASE64" | base64 --decode > "$p12"
    security create-keychain -p "$kc_pass" "$keychain"
    security set-keychain-settings -lut 3600 "$keychain"
    security unlock-keychain -p "$kc_pass" "$keychain"
    security import "$p12" -k "$keychain" -P "${MACOS_CERTIFICATE_PASSWORD:-}" -T /usr/bin/codesign
    security set-key-partition-list -S apple-tool:,apple: -s -k "$kc_pass" "$keychain" > /dev/null
    existing=()
    while IFS= read -r k; do existing+=("$k"); done < <(security list-keychains -d user | tr -d '" ')
    security list-keychains -d user -s "$keychain" "${existing[@]}"
    rm -f "$p12"
    echo "✓ Signing certificate imported"
    ;;
  app)
    target="${2:?usage: sign-notarize.sh app <path>}"
    if [[ -z "${MACOS_SIGNING_IDENTITY:-}" ]]; then
      echo "▸ Ad-hoc signed; skipping notarization. Users approve the first launch in System Settings → Privacy & Security."
      exit 0
    fi
    codesign --verify --deep --strict "$target"
    codesign -dv "$target" 2>&1 | grep -q '^Authority=Developer ID Application' \
      || { echo "✗ $target isn't signed with a Developer ID. Pass SIGN_IDENTITY to bundle-app.sh." >&2; exit 1; }
    zip="$tmp/notarize-app.zip"
    ditto -c -k --keepParent "$target" "$zip"
    if notarize "$zip"; then xcrun stapler staple "$target"; fi
    rm -f "$zip"
    ;;
  dmg)
    target="${2:?usage: sign-notarize.sh dmg <path>}"
    if [[ -z "${MACOS_SIGNING_IDENTITY:-}" ]]; then
      echo "▸ No Developer ID; leaving $target unsigned."
      exit 0
    fi
    codesign --force --timestamp --sign "$MACOS_SIGNING_IDENTITY" "$target"
    if notarize "$target"; then xcrun stapler staple "$target"; fi
    ;;
  *) echo "unknown command: $kind (expected setup, app or dmg)" >&2; exit 2 ;;
esac
