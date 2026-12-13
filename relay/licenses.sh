#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob nocaseglob

output=$1
registry=${CARGO_HOME:-$HOME/.cargo}/registry/src
rust_docs=$(rustc --print sysroot)/share/doc/rust
mkdir -p "$output"
cp LICENSE "$rust_docs/COPYRIGHT-library.html" "$output/"
cp -R "$rust_docs/licenses" "$output/"

cargo tree --locked --offline --edges normal,build --prefix none |
    awk 'NR > 1 { print $1 "-" substr($2, 2) }' |
    LC_ALL=C sort -u |
    while read -r crate; do
        files=("$registry"/*/"$crate"/{LICENSE*,COPYING*,COPYRIGHT*,NOTICE*,UNLICENSE*})
        if (( ${#files[@]} == 0 )); then
            echo "Missing license files for $crate" >&2
            exit 1
        fi
        mkdir -p "$output/$crate"
        cp -R "${files[@]}" "$output/$crate/"
    done
