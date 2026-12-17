#!/usr/bin/env bash
# Stamps a release version into the core library (DroidHUDVersion.current).
#   scripts/set-version.sh 0.2.0
#   scripts/set-version.sh v1.0.0-beta.1
# The release workflow runs this from the git tag, so tagged builds report the tag's version.
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:?usage: set-version.sh <version>}"
version="${version#v}"
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$'
if ! [[ "$version" =~ $semver ]]; then
  echo "✗ '$version' is not a release version (expected MAJOR.MINOR.PATCH[-PRERELEASE])." >&2
  exit 1
fi

file=Sources/DroidHUDCore/Version.swift
grep -q 'public static let current = "' "$file" || { echo "✗ No version constant in $file" >&2; exit 1; }
sed -E "s/(public static let current = \")[^\"]*(\")/\1${version}\2/" "$file" > "$file.tmp"
mv "$file.tmp" "$file"
echo "✓ Version set to $version in $file"
