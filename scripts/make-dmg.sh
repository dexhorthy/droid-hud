#!/usr/bin/env bash
# Packs dist/Droid HUD.app into a drag-to-Applications disk image.
#   scripts/make-dmg.sh 0.2.0        → dist/DroidHUD-0.2.0.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "$(uname)" == "Darwin" ]] || { echo "Making a DMG needs macOS (hdiutil)." >&2; exit 1; }
version="${1:?usage: make-dmg.sh <version>}"
version="${version#v}"
app="dist/Droid HUD.app"
dmg="dist/DroidHUD-${version}.dmg"
[[ -d "$app" ]] || { echo "✗ $app not found. Run scripts/bundle-app.sh first." >&2; exit 1; }

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Droid HUD.app"
ln -s /Applications "$stage/Applications"
cat > "$stage/Read Me First.txt" <<TXT
Droid HUD ${version}

1. Drag Droid HUD into Applications.
2. Open it. If macOS says it can't verify the developer, right-click the app and choose Open.
3. Add your Factory API key in Settings → API Keys (it is stored in your Keychain).

Docs: https://github.com/dexhorthy/droid-hud
TXT

rm -f "$dmg"
hdiutil create -quiet -volname "Droid HUD ${version}" -srcfolder "$stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$dmg"
hdiutil verify -quiet "$dmg"
echo "✓ Built $dmg ($(du -h "$dmg" | cut -f1))"
