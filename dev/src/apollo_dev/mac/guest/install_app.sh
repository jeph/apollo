#!/usr/bin/env bash
# Runs inside the VM. Replaces an installed app with the one in an archive.
set -euo pipefail

incoming=$(mktemp -d /Applications/.incoming.XXXXXX)
trap 'rm -rf "$incoming"' EXIT
tar -C "$incoming" -xf "$2"
rm -rf "/Applications/$1"
mv "$incoming/$1" /Applications/
