#!/usr/bin/env bash
set -euo pipefail

mkdir dist
mv artifacts/notarized-*/Apollo.dmg "dist/apollo-v$VERSION-macos-universal.dmg"
mv artifacts/notarized-*/appcast.xml dist/appcast.xml
mv artifacts/windows-*/Apollo.zip "dist/apollo-v$VERSION-windows-x64.zip"
mv artifacts/signed-*/signed.apk "dist/apollo-v$VERSION.apk"
mv artifacts/signed-*/mapping.txt.gz "dist/apollo-v$VERSION-mapping.txt.gz"
mv artifacts/plugin-*/plugin.tar.gz "dist/apollo-plugin-v$VERSION.tar.gz"
mv artifacts/relay-X64-*/relay-amd64.tar.gz "dist/apollo-relay-v$VERSION-linux-amd64.tar.gz"
mv artifacts/relay-ARM64-*/relay-arm64.tar.gz "dist/apollo-relay-v$VERSION-linux-arm64.tar.gz"
cd dist
for file in ./*; do [[ -f "$file" && -s "$file" && ! -L "$file" ]]; done
sha256sum ./* > SHA256SUMS
