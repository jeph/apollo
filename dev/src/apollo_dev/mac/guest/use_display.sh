#!/usr/bin/env bash
# Runs inside the VM. Turns the display off, starts the screen saver, ends both, or tells
# whether the screen is locked or a program keeps the display on.
#   off | saver | on | is-locked | is-kept-on <program>
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

case $1 in
  off) pmset displaysleepnow ;;
  saver) open -a ScreenSaverEngine ;;
  on)
    pkill -x ScreenSaverEngine || true
    caffeinate -u -t 2
    ;;
  is-locked)
    ioreg -n Root -d1 -a |
      plutil -extract IOConsoleUsers.0.CGSSessionScreenIsLocked raw - 2> /dev/null || echo false
    ;;
  is-kept-on)
    pmset -g assertions | awk -v program="($2)" '
      index($0, program) && /PreventUserIdleDisplaySleep|NoDisplaySleepAssertion/ { is_kept = 1 }
      END { print is_kept ? "true" : "false" }'
    ;;
esac
