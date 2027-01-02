#!/usr/bin/env bash
# Runs inside the VM. Quits an app and deletes the keys it stored in the keychain.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

app="/Applications/$1"
if [[ ! -d $app ]]; then
  echo "$1 is not installed." >&2
  exit 1
fi
pkill -x "${1%.app}" || true
id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
while security delete-generic-password -s "$id" > /dev/null 2>&1; do :; done
