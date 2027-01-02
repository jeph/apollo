#!/usr/bin/env bash
# Runs inside the VM. Puts a text on the clipboard.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

printf '%s' "$1" | LC_ALL=en_US.UTF-8 pbcopy
