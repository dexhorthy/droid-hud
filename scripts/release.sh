#!/usr/bin/env bash
# Cuts a release: moves CHANGELOG "Unreleased" notes under the new version, stamps the version,
# commits and tags. Pushing the tag starts .github/workflows/release.yml, which builds the
# artifacts and opens a draft GitHub release.
#
#   scripts/release.sh 0.2.0            prepare, commit and tag v0.2.0 (does not push)
#   scripts/release.sh 0.2.0 --dry-run  show what would change
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:?usage: release.sh <version> [--dry-run]}"
version="${version#v}"
dry=0; [[ "${2:-}" == "--dry-run" ]] && dry=1
tag="v$version"

[[ -z "$(git status --porcelain)" ]] || { echo "✗ Commit or stash your changes first." >&2; exit 1; }
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && { echo "✗ Tag $tag already exists." >&2; exit 1; }
grep -q '^## \[Unreleased\]' CHANGELOG.md || { echo "✗ CHANGELOG.md has no '## [Unreleased]' section." >&2; exit 1; }

today=$(date -u +%Y-%m-%d)
awk -v v="$version" -v d="$today" '
  /^## \[Unreleased\]/ && !done { print; print ""; print "## [" v "] - " d; done = 1; next }
  { print }
' CHANGELOG.md > CHANGELOG.md.tmp

if [[ $dry == 1 ]]; then
  diff -u CHANGELOG.md CHANGELOG.md.tmp || true
  rm CHANGELOG.md.tmp
  echo "(dry run) would set version $version, commit and tag $tag"
  exit 0
fi

mv CHANGELOG.md.tmp CHANGELOG.md
scripts/release-notes.sh "$version" >/dev/null || { git checkout CHANGELOG.md; echo "✗ No notes under Unreleased." >&2; exit 1; }
scripts/set-version.sh "$version"
git add CHANGELOG.md Sources/DroidHUDCore/Version.swift
git commit -q -m "Release $version"
git tag -a "$tag" -m "Droid HUD $version"
echo "✓ Tagged $tag. Push it to build the release:"
echo "    git push origin HEAD $tag"
