#!/usr/bin/env bash
# Fills the Homebrew templates in packaging/homebrew with a release's version and checksums.
#   scripts/render-homebrew.sh 0.2.0 dist        → dist/homebrew/droid-hud.rb, dist/homebrew/droidhud.rb
# Expects DroidHUD-<v>.dmg, droidhud-<v>-macos-universal.tar.gz and droidhud-<v>-linux-x86_64.tar.gz
# in the given directory. Copy the results into your tap (Casks/ and Formula/).
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:?usage: render-homebrew.sh <version> <dist-dir>}"
version="${version#v}"
dir="${2:?usage: render-homebrew.sh <version> <dist-dir>}"

sha() {
  local f="$dir/$1"
  [[ -f "$f" ]] || { echo "✗ $f not found" >&2; exit 1; }
  if command -v sha256sum >/dev/null; then sha256sum "$f" | cut -d' ' -f1; else shasum -a 256 "$f" | cut -d' ' -f1; fi
}

dmg_sha=$(sha "DroidHUD-${version}.dmg")
mac_sha=$(sha "droidhud-${version}-macos-universal.tar.gz")
linux_sha=$(sha "droidhud-${version}-linux-x86_64.tar.gz")

mkdir -p "$dir/homebrew"
render() {
  sed -e "s/__VERSION__/${version}/g" \
      -e "s/__DMG_SHA256__/${dmg_sha}/g" \
      -e "s/__MACOS_SHA256__/${mac_sha}/g" \
      -e "s/__LINUX_X86_64_SHA256__/${linux_sha}/g" \
      "packaging/homebrew/$1.template" > "$dir/homebrew/$1"
  if grep -q '__[A-Z0-9_]*__' "$dir/homebrew/$1"; then
    echo "✗ Unfilled placeholder in $dir/homebrew/$1" >&2; exit 1
  fi
  echo "✓ $dir/homebrew/$1"
}
render droid-hud.rb
render droidhud.rb
