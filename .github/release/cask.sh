#!/usr/bin/env bash
set -euo pipefail

latest=$(gh api "repos/$GITHUB_REPOSITORY/releases/latest" --jq .tag_name)
if [[ $latest != "v$VERSION" ]]; then
  echo "Skipping v$VERSION because $latest is the latest release"
  exit 0
fi

asset="apollo-v$VERSION-macos-universal.dmg"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gh release download "$latest" --repo "$GITHUB_REPOSITORY" --pattern "$asset" --pattern SHA256SUMS --dir "$work"
digest=$(shasum -a 256 "$work/$asset" | cut -d ' ' -f 1)
grep -Fxq "$digest  ./$asset" "$work/SHA256SUMS"

sed -e "s|@VERSION@|$VERSION|g" -e "s|@SHA256@|$digest|g" -e "s|@REPOSITORY@|$GITHUB_REPOSITORY|g" \
  .github/release/apollo.rb > tap/Casks/apollo.rb
ruby -c tap/Casks/apollo.rb
