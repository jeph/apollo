#!/usr/bin/env bash
# Runs inside the VM. Ends an app at once. TRAP as the signal is what a crash in Swift sends,
# which the app itself still notices.
#   <app> [signal]
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

name=${1%.app}
# macOS would put a window about the crash in front.
defaults write com.apple.CrashReporter DialogType none
pkill "-${2:-KILL}" -x "$name" || true
for _ in {1..50}; do
  pgrep -x "$name" > /dev/null || exit 0
  sleep 0.1
done
echo "It would not quit." >&2
exit 1
