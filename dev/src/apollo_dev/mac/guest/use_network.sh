#!/usr/bin/env bash
# Runs inside the VM. Takes it off the network or back on. `tart exec` goes on working.
#   on | off
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

if [[ $1 == off ]]; then
  sudo /sbin/ifconfig en0 down
else
  sudo /sbin/ifconfig en0 up
fi
