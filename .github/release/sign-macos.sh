#!/usr/bin/env bash
set -euo pipefail

work=$(mktemp -d)
keychain="$work/signing.keychain-db"
api_key="$work/AuthKey_${APPLE_API_KEY_ID:?}.p8"
password=$(openssl rand -hex 32)
cleanup() {
  security list-keychains -d user -s "$HOME/Library/Keychains/login.keychain-db" > /dev/null 2>&1 || true
  security delete-keychain "$keychain" > /dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
(
  umask 077
  printf '%s' "${MACOS_CERTIFICATE_P12_BASE64:?}" | base64 --decode > "$work/signing.p12"
  printf '%s\n' "${APPLE_API_KEY_P8:?}" > "$api_key"
)
unset MACOS_CERTIFICATE_P12_BASE64 APPLE_API_KEY_P8
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 4500 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/signing.p12" -P "${MACOS_CERTIFICATE_PASSWORD:?}" -f pkcs12 -k "$keychain" -T /usr/bin/codesign
unset MACOS_CERTIFICATE_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" > /dev/null
security list-keychains -d user -s "$keychain"

sign() {
  codesign --force --keychain "$keychain" --sign "${MACOS_SIGNING_IDENTITY:?}" --timestamp "$@"
}
notarize() {
  local result="$work/notary.json"
  local auth=(--key "$api_key" --key-id "$APPLE_API_KEY_ID" --issuer "${APPLE_API_ISSUER_ID:?}")
  xcrun notarytool submit "$1" "${auth[@]}" --wait --timeout 30m --no-progress --output-format json > "$result"
  if [[ $(plutil -extract status raw "$result") != Accepted ]]; then
    xcrun notarytool log "$(plutil -extract id raw "$result")" "${auth[@]}"
    exit 1
  fi
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}
create_disk_image() {
  local log="$work/hdiutil.log" attempt
  for attempt in {1..5}; do
    hdiutil create -ov -volname Apollo -srcfolder "$work/disk" -fs APFS -format ULMO Apollo.dmg > "$log" 2>&1 && return
    cat "$log" >&2
    grep -q 'Resource busy' "$log" || return 1
    echo "::warning::macOS was still scanning the new disk image on attempt $attempt of 5"
    sleep 10
  done
  return 1
}

app="$RUNNER_TEMP/unpacked/Apollo.app"
entitlements=unsigned/app/Release.entitlements
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
sign --options runtime "$sparkle/XPCServices/Installer.xpc"
sign --options runtime --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
sign --options runtime "$sparkle/Autoupdate"
sign --options runtime "$sparkle/Updater.app"
find "$app/Contents/Frameworks" -depth \( -name '*.dylib' -o -name '*.framework' \) -print0 |
  while IFS= read -r -d '' component; do
    sign --options runtime "$component"
  done
sign --options runtime --entitlements "$entitlements" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign --display --entitlements - --xml "$app" | plutil -convert json -o - - | jq -S . > "$work/signed.json"
plutil -convert json -o - "$entitlements" | jq -S . | diff - "$work/signed.json"
ditto -c -k --keepParent "$app" "$work/Apollo.zip"
notarize "$work/Apollo.zip" "$app"
spctl --assess --type execute --verbose=2 "$app"

mkdir "$work/disk"
ditto "$app" "$work/disk/Apollo.app"
ln -s /Applications "$work/disk/Applications"
create_disk_image
sign Apollo.dmg
notarize Apollo.dmg Apollo.dmg
spctl --assess --type open --context context:primary-signature --verbose=2 Apollo.dmg
