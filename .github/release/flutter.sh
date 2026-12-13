#!/usr/bin/env bash
set -euo pipefail

version=3.50.2
path="linux/flutter_linux_$version-stable.tar.xz"
digest=7a625ddf6a3370342e36e9a8b81092150f02455457ba81a17286e1ad0fd71462
archive="$RUNNER_TEMP/${path##*/}"
curl --fail --silent --show-error --retry 3 --output "$archive" \
  "https://storage.googleapis.com/flutter_infra_release/releases/stable/$path"
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 --check
tar -xJf "$archive" -C "$RUNNER_TEMP"
rm "$archive"
echo "$RUNNER_TEMP/flutter/bin" >> "$GITHUB_PATH"
