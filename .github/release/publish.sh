#!/usr/bin/env bash
set -euo pipefail

cat > notes.md << EOF
**Android** · Install the signed universal APK. The mapping file is for crash reports.

**macOS** · Run \`brew install --cask jeph/tap/apollo\` for the latest release, or open this version's signed and notarized universal DMG and drag Apollo to Applications. Supports Apple silicon and Intel.

**Windows x64** · Extract the entire ZIP and run \`apollo.exe\` inside the Apollo folder. The Windows executable is unsigned.

**Desktop pairing** · Run \`hermes apollo pair\` on your Hermes machine and paste the full one-time code in Apollo.

**Hermes** · Install this exact plugin revision with
\`hermes plugins install jeph/apollo#plugin --ref $GITHUB_SHA\`.
To change an existing pin, add \`--force\` and restart the gateway after installation.

The plugin uses the ChatGPT sign-in of your Hermes, only for Live on Android.

Update the app and the plugin together. Hermes doesn't update this plugin by itself. [Update Apollo](https://github.com/jeph/apollo/blob/$GITHUB_SHA/README.md#update-apollo) has the steps.

**Relay** · Pull the amd64 or arm64 image with \`docker pull $IMAGE@$DIGEST\` or use \`docker load -i\` with the matching Linux archive.

[Installation and configuration](https://github.com/jeph/apollo/blob/$GITHUB_SHA/README.md)
EOF
gh release create "v$VERSION" dist/* --target "$GITHUB_SHA" --title "Apollo $VERSION" \
  --notes-file notes.md --generate-notes --latest=false
