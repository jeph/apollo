#!/usr/bin/env bash
# Runs inside the VM. Replaces an installed app with the one in an archive.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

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

  # The keychain knows such an app only by its hash and would ask for the login password,
  # in a dialog that ignores posted keys. All VMs have the password of the public image.
  if security find-generic-password -s "$id" > /dev/null 2>&1; then
    hash=$(codesign --display --verbose=3 "$app" 2>&1 | sed -n 's/^CDHash=//p')
    security set-generic-password-partition-list -s "$id" -S "cdhash:$hash" -k admin > /dev/null
  fi
fi

rm -rf "/Applications/$1"
mv "$app" /Applications/
