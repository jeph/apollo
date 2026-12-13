#!/usr/bin/env bash
set -euo pipefail

: "${SPARKLE_ED_PRIVATE_KEY:?missing Sparkle key}"
framework="$RUNNER_TEMP/unpacked/Apollo.app/Contents/Frameworks/Sparkle.framework"
sparkle_version=$(plutil -extract CFBundleShortVersionString raw "$framework/Resources/Info.plist")
archive="$RUNNER_TEMP/sparkle.tar.xz"
curl --fail --silent --show-error --location --output "$archive" \
  "https://github.com/sparkle-project/Sparkle/releases/download/$sparkle_version/Sparkle-$sparkle_version.tar.xz"
echo "1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27  $archive" | shasum -a 256 --check
mkdir "$RUNNER_TEMP/sparkle" "$RUNNER_TEMP/updates"
tar -xf "$archive" -C "$RUNNER_TEMP/sparkle"
asset="$RUNNER_TEMP/updates/apollo-v$VERSION-macos-universal"
cp Apollo.dmg "$asset.dmg"
printf '<a href="https://github.com/%s/releases/tag/v%s">View release notes on GitHub</a>' \
  "$GITHUB_REPOSITORY" "$VERSION" > "$asset.html"
printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$RUNNER_TEMP/sparkle/bin/generate_appcast" --ed-key-file - \
  --download-url-prefix "https://github.com/$GITHUB_REPOSITORY/releases/download/v$VERSION/" \
  -o "$GITHUB_WORKSPACE/appcast.xml" "$RUNNER_TEMP/updates"
