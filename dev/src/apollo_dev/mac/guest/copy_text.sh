#!/usr/bin/env bash
# Runs inside the VM. Puts a text on the clipboard.
set -euo pipefail

printf '%s' "$1" | LC_ALL=en_US.UTF-8 pbcopy
