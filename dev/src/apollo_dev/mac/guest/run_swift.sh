#!/usr/bin/env bash
# Runs inside the VM. Compiles a Swift script the first time, and then runs it.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

name=$1
source=$2
shift 2

folder=/tmp/apollo-dev-$(shasum <<< "$source" | cut -c1-16)
if [[ ! -x $folder/$name ]]; then
  mkdir -p "$folder"
  printf '%s' "$source" > "$folder/$name.swift"
  swiftc -O -swift-version 6 -o "$folder/$name.partial" "$folder/$name.swift"
  mv "$folder/$name.partial" "$folder/$name"
fi
exec "$folder/$name" "$@"
