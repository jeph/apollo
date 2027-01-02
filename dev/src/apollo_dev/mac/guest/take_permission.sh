#!/usr/bin/env bash
# Runs inside the VM. Takes a permission from an installed app, which notices it at once.
# grant_permissions.sh gives it back.
#   <app> <ScreenCapture|PostEvent>
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

id=$(plutil -extract CFBundleIdentifier raw "/Applications/$1/Contents/Info.plist")
tccutil reset "$2" "$id"
# macOS writes this one by itself next to the other, and each of them is enough.
if [[ $2 == PostEvent ]]; then tccutil reset Accessibility "$id"; fi
