#!/usr/bin/env bash
# Runs inside the VM. Quits an app and writes its settings, which it reads when it starts.
#   <app> [<key> <-bool|-int|-string> <value>]...
set -euo pipefail

app="/Applications/$1"
if [[ ! -d $app ]]; then
  echo "$1 is not installed." >&2
  exit 1
fi
pkill -x "${1%.app}" || true
for _ in {1..50}; do
  pgrep -x "${1%.app}" > /dev/null || break
  sleep 0.2
done
id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
folder="$HOME/Library/Containers/$id/Data/Library/Preferences"
if [[ ! -d $folder ]]; then
  echo "$1 has never run. Open it once first." >&2
  exit 1
fi
shift
while (($# > 0)); do
  defaults write "$folder/$id.plist" "$1" "$2" "$3"
  shift 3
done
