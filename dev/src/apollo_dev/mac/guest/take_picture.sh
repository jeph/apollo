#!/usr/bin/env bash
# Runs inside the VM. Writes a PNG of the screen to stdout.
set -euo pipefail

folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
picture=$folder/screen.png

# On a busy Mac the display now and then refuses the first picture.
for _ in {1..3}; do
  timeout 20 screencapture -x "$picture" >&2 || true
  [[ ! -s $picture ]] || break
done
cat "$picture"
