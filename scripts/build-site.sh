#!/usr/bin/env bash
# Assembles the landing page: site/ plus the mockup images, hero and Geist fonts from the repo.
#   scripts/build-site.sh [out-dir]      default: dist/site
# Preview with: python3 -m http.server -d dist/site 8000
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:-dist/site}"
rm -rf "$out"
mkdir -p "$out/assets/mockups"
cp -R site/. "$out/"
rm -f "$out/README.md"
cp design/mockups/*.png "$out/assets/mockups/"
cp docs/images/hero.png docs/images/tui-top-dark.png docs/images/tui-top-light.png "$out/assets/"
mkdir -p "$out/assets/fonts"
cp Sources/DroidHUD/Resources/Fonts/*.ttf Sources/DroidHUD/Resources/Fonts/Geist-OFL.txt "$out/assets/fonts/"
touch "$out/.nojekyll"

# Every local asset the pages reference must exist.
missing=0
while IFS= read -r ref; do
  [[ -e "$out/$ref" ]] || { echo "✗ missing asset: $ref" >&2; missing=1; }
done < <(grep -ohE '(src|href)="[^"#:]+"|url\("[^"]+"\)' "$out"/*.html "$out"/*.css \
         | sed -E 's/^(src|href)="//; s/^url\("//; s/"\)?$//' | sort -u)
[[ $missing == 0 ]] || exit 1
echo "✓ Site assembled in $out ($(du -sh "$out" | cut -f1))"
