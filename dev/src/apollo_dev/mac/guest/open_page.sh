#!/usr/bin/env bash
# Runs inside the VM. Opens a web page in Safari, with no other window or tab.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

open -a Safari "$1" --args -ApplePersistenceIgnoreState YES
