#!/usr/bin/env bash
set -euo pipefail

version=0.65.1
digest=c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0
tools=$(mktemp -d)
trap 'rm -rf "$tools"' EXIT
archive="$tools/swiftlint.zip"
curl --fail --silent --show-error --location --retry 3 --output "$archive" \
  "https://github.com/realm/SwiftLint/releases/download/$version/portable_swiftlint.zip"
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 --check
ditto -x -k "$archive" "$tools"
PATH="$tools:$PATH" bash dev/check-swift.sh
