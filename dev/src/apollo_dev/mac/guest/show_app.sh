#!/usr/bin/env bash
# Runs inside the VM. Brings the window of an app to the front, as its icon in the Dock does.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

open -a "/Applications/$1"
