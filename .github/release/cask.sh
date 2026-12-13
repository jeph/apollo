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

cat > tap/Casks/apollo.rb <<EOF
cask "apollo" do
  version "$VERSION"
  sha256 "$digest"

  url "https://github.com/$GITHUB_REPOSITORY/releases/download/v#{version}/apollo-v#{version}-macos-universal.dmg"
  name "Apollo"
  desc "Encrypted chat client for Hermes Agent"
  homepage "https://github.com/$GITHUB_REPOSITORY"

  auto_updates true
  depends_on macos: :monterey

  app "Apollo.app"

  uninstall quit: "io.jeph.apollo"

  zap trash: [
    "~/Library/Containers/io.jeph.apollo",
    "~/Library/Preferences/io.jeph.apollo.plist",
  ]
end
EOF
