#!/usr/bin/env bash
# Runs inside the VM. Records the screen for some seconds and writes an MP4 to stdout.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT

SECONDS=0
timeout "$(($1 + 60))" screencapture -x "-V$1" "$folder/screen.mov" >&2
if ((SECONDS < $1)); then
  echo "macOS stopped recording after $SECONDS of $1 seconds. Record again." >&2
  exit 1
fi
avconvert --preset PresetPassthrough --source "$folder/screen.mov" \
  --output "$folder/screen.mp4" >&2
cat "$folder/screen.mp4"
