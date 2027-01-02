#!/usr/bin/env bash
# Runs inside the VM. Forgets whether an app may use the microphone, so that macOS asks.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

id=$(plutil -extract CFBundleIdentifier raw "/Applications/$1/Contents/Info.plist")
of_user=$(sudo find /private/var/containers/Data/ProtectedSystem -path '*/com.apple.TCC/TCC.db')
sudo sqlite3 "$of_user" \
  "DELETE FROM access WHERE service = 'kTCCServiceMicrophone' AND client = '$id'"
sudo killall tccd
