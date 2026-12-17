#!/usr/bin/env bash
# Builds the droidhud CLI in release mode and packs it as a tarball for GitHub releases and Homebrew.
#   scripts/package-cli.sh 0.2.0
#
# macOS: universal (arm64 + x86_64) → dist/droidhud-0.2.0-macos-universal.tar.gz
# Linux: this machine's arch, Swift runtime linked statically → dist/droidhud-0.2.0-linux-x86_64.tar.gz
#        (it still needs the system's libcurl, as Foundation's networking uses it)
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:?usage: package-cli.sh <version>}"
version="${version#v}"
args=(-c release --product droidhud)
case "$(uname)" in
  Darwin) args+=(--arch arm64 --arch x86_64); platform="macos-universal" ;;
  Linux) args+=(--static-swift-stdlib); platform="linux-$(uname -m)" ;;
  *) echo "Unsupported platform: $(uname)" >&2; exit 1 ;;
esac

echo "▸ Building droidhud $version ($platform)…"
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)/droidhud"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp "$bin" "$stage/droidhud"
strip "$stage/droidhud" 2>/dev/null || true
if [[ "$(uname)" == "Darwin" ]]; then
  identity="${CODESIGN_IDENTITY:--}"
  if [[ "$identity" == "-" ]]; then
    codesign --force --sign - "$stage/droidhud"
  else
    codesign --force --options runtime --timestamp --sign "$identity" "$stage/droidhud"
  fi
fi
cp LICENSE README.md "$stage/" 2>/dev/null || true

reported=$("$stage/droidhud" version)
[[ "$reported" == "droidhud $version" ]] || { echo "✗ Binary reports '$reported', expected 'droidhud $version'. Run scripts/set-version.sh $version first." >&2; exit 1; }

mkdir -p dist
out="dist/droidhud-${version}-${platform}.tar.gz"
files=(droidhud)
for f in LICENSE README.md; do [[ -f "$stage/$f" ]] && files+=("$f"); done
tar -C "$stage" -czf "$out" "${files[@]}"
echo "✓ Packed $out ($(du -h "$out" | cut -f1))"
