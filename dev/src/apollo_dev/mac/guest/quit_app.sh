#!/usr/bin/env bash
# Runs inside the VM. Ends an app at once, as a crash would.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

name=${1%.app}
pkill -KILL -x "$name" || true
for _ in {1..50}; do
  pgrep -x "$name" > /dev/null || exit 0
  sleep 0.1
done
echo "It would not quit." >&2
exit 1
