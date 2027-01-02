#!/usr/bin/env bash
# Runs inside the VM. Opens an installed app after quitting an earlier run of it, and
# prints its process ID. Everything after the log file goes to `open`.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

app=/Applications/$1
log=$2
shift 2

fail() {
  echo "$*" >&2
  exit 1
}

processes_in() {
  LC_ALL=en_US.UTF-8 ps -axo pid=,comm= | while read -r pid path; do
    case $path in
      "$1"/*) echo "$pid" ;;
    esac
  done
}

quit_earlier_run() {
  local signal
  for signal in TERM KILL; do
    for _ in {1..25}; do
      running=$(processes_in "$app")
      [[ -n $running ]] || return 0
      xargs kill "-$signal" <<< "$running" 2> /dev/null || true
      sleep 0.2
    done
  done
  fail "An earlier run would not quit."
}

[[ -d $app ]] || fail "It is not installed. Run 'mac install' first."
quit_earlier_run
rm -f "$log"
open -n --stdout "$log" --stderr "$log" -a "$app" "$@"

for _ in {1..100}; do
  started=$(processes_in "$app/Contents/MacOS" | head -n 1)
  [[ -z $started ]] || break
  sleep 0.2
done
[[ -z $started ]] || sleep 2
if [[ -z $started ]] || ! kill -0 "$started" 2> /dev/null; then
  fail "It stopped right after it was opened. $(tail -n 15 "$log" 2> /dev/null)"
fi
echo "$started"
