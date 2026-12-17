#!/usr/bin/env bash
# Refreshes the `droidhud top` images used by the README and the landing page:
# docs/images/tui-top-dark.png (Factory Dark) and docs/images/tui-top-light.png (Factory Light).
# Captures them with scripts/tui-screenshots.sh, crops away the backdrop, rounds the window
# corners and quantizes to 256 colors to keep each image under ~300 KB.
#   scripts/render-tui-images.sh      (needs tmux, python3, Chrome and ImageMagick)
set -euo pipefail
cd "$(dirname "$0")/.."
for tool in convert identify tmux python3; do
  command -v "$tool" >/dev/null || { echo "$tool is required (ImageMagick provides convert and identify)" >&2; exit 2; }
done
chrome="${CHROME:-$(command -v google-chrome || command -v chromium || command -v chromium-browser || echo "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")}"
[[ -x "$chrome" ]] || { echo "Chrome or Chromium is required (set CHROME to its path)" >&2; exit 2; }
export CHROME="$chrome"

shots="$(mktemp -d)"
trap 'rm -rf "$shots"' EXIT
scripts/tui-screenshots.sh "$shots" >/dev/null

# tui-screenshots.sh renders at 2x with a 36px (top) / 40px (left) backdrop around the window.
render() {
  local src="$1" dest="$2" w h
  w=$(( $(identify -format '%w' "$src") - 160 ))
  h=$(( $(identify -format '%h' "$src") - 144 ))
  convert "$src" -crop "${w}x${h}+80+72" +repage "$shots/crop.png"
  convert -size "${w}x${h}" xc:none -fill white -draw "roundrectangle 0,0,$((w - 1)),$((h - 1)),24,24" "$shots/mask.png"
  convert "$shots/crop.png" "$shots/mask.png" -alpha off -compose CopyOpacity -composite -strip "PNG8:$dest"
  echo "✓ $dest ($(du -h "$dest" | cut -f1))"
}
mkdir -p docs/images
render "$shots/tui-overview.png" docs/images/tui-top-dark.png
render "$shots/tui-light.png" docs/images/tui-top-light.png
