#!/usr/bin/env bash
# Runs inside the VM. Replaces an installed app with the one in an archive.
set -euo pipefail

incoming=$(mktemp -d /Applications/.incoming.XXXXXX)
trap 'rm -rf "$incoming"' EXIT
tar -C "$incoming" -xf "$2"
app=$incoming/$1

# macOS ties permissions to an app's designated requirement. A build without a certificate
# is known by its hash, so each new build would lose them. Its bundle ID stays the same.
if [[ $(codesign --display --verbose "$app" 2>&1) == *Signature=adhoc* ]]; then
  id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
  codesign --force --sign - --preserve-metadata=entitlements,flags,runtime \
    --requirements "=designated => identifier \"$id\"" "$app"
fi

rm -rf "/Applications/$1"
mv "$app" /Applications/
