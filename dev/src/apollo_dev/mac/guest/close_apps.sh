#!/usr/bin/env bash
# Runs inside the VM. Ends the apps that scenes work in, without what was open in them, and
# lets TextEdit begin with an empty text.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

for app in Safari TextEdit; do
  pkill -KILL -x "$app" || true
  data=$HOME/Library/Containers/com.apple.$app/Data/Library
  sudo rm -rf "$HOME/Library/Saved Application State/com.apple.$app.savedState" \
    "$data/Saved Application State" "$data/Autosave Information"
done
defaults write com.apple.TextEdit NSShowAppCentricOpenPanelInsteadOfUntitledFile -bool false
