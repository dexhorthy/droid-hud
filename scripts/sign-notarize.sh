#!/usr/bin/env bash
# Signs with a Developer ID and notarizes, when the credentials are present. Without them it leaves
# the ad-hoc signature from bundle-app.sh in place and says so, so unsigned builds still work.
#
#   scripts/sign-notarize.sh app "dist/Droid HUD.app"
#   scripts/sign-notarize.sh dmg dist/DroidHUD-0.2.0.dmg
#
# Environment (all optional; set as GitHub Actions secrets):
#   MACOS_CERTIFICATE_P12_BASE64  Developer ID Application certificate (.p12, base64)
#   MACOS_CERTIFICATE_PASSWORD    its password
#   MACOS_SIGNING_IDENTITY        e.g. "Developer ID Application: Dexter Horthy (TEAMID)"
#   APPLE_ID, APPLE_TEAM_ID, APPLE_APP_PASSWORD   for notarytool (app-specific password)
set -euo pipefail

kind="${1:?usage: sign-notarize.sh app|dmg <path>}"
target="${2:?usage: sign-notarize.sh app|dmg <path>}"
[[ "$(uname)" == "Darwin" ]] || { echo "Signing needs macOS." >&2; exit 1; }
[[ -e "$target" ]] || { echo "✗ $target not found" >&2; exit 1; }

if [[ -z "${MACOS_CERTIFICATE_P12_BASE64:-}" || -z "${MACOS_SIGNING_IDENTITY:-}" ]]; then
  echo "▸ No Developer ID certificate configured; keeping the ad-hoc signature on $target."
  echo "  Users will need right-click → Open on first launch."
  exit 0
fi

tmp="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
keychain="$tmp/droidhud-signing.keychain-db"
if [[ ! -f "$keychain" ]]; then
  kc_pass=$(openssl rand -hex 16)
  p12="$tmp/droidhud-cert.p12"
  printf '%s' "$MACOS_CERTIFICATE_P12_BASE64" | base64 --decode > "$p12"
  security create-keychain -p "$kc_pass" "$keychain"
  security set-keychain-settings -lut 3600 "$keychain"
  security unlock-keychain -p "$kc_pass" "$keychain"
  security import "$p12" -k "$keychain" -P "${MACOS_CERTIFICATE_PASSWORD:-}" -T /usr/bin/codesign
  security set-key-partition-list -S apple-tool:,apple: -s -k "$kc_pass" "$keychain" >/dev/null
  existing=()
  while IFS= read -r k; do existing+=("$k"); done < <(security list-keychains -d user | tr -d '" ')
  security list-keychains -d user -s "$keychain" "${existing[@]}"
  rm -f "$p12"
fi

notarize() {
  if [[ -z "${APPLE_ID:-}" || -z "${APPLE_TEAM_ID:-}" || -z "${APPLE_APP_PASSWORD:-}" ]]; then
    echo "▸ No notarization credentials; $1 is signed but not notarized."
    return 0
  fi
  echo "▸ Notarizing $1 (this can take a few minutes)…"
  xcrun notarytool submit "$1" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" --wait
}

case "$kind" in
  app)
    echo "▸ Signing $target with Developer ID"
    codesign --force --deep --options runtime --timestamp --sign "$MACOS_SIGNING_IDENTITY" "$target"
    codesign --verify --deep --strict --verbose=2 "$target"
    zip="$tmp/notarize-app.zip"
    ditto -c -k --keepParent "$target" "$zip"
    notarize "$zip"
    rm -f "$zip"
    if [[ -n "${APPLE_ID:-}" ]]; then xcrun stapler staple "$target"; fi
    ;;
  dmg)
    echo "▸ Signing $target with Developer ID"
    codesign --force --timestamp --sign "$MACOS_SIGNING_IDENTITY" "$target"
    notarize "$target"
    if [[ -n "${APPLE_ID:-}" ]]; then xcrun stapler staple "$target"; fi
    ;;
  *) echo "unknown kind: $kind (expected app or dmg)" >&2; exit 2 ;;
esac
echo "✓ Signed $target"
