#!/usr/bin/env bash
set -euo pipefail

version=3.50.2
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64)
    path="linux/flutter_linux_$version-stable.tar.xz"
    digest=7a625ddf6a3370342e36e9a8b81092150f02455457ba81a17286e1ad0fd71462
    ;;
  Darwin-arm64)
    path="macos/flutter_macos_arm64_$version-stable.zip"
    digest=b68ccf5b6632f71ab0c8c7071e9e5017880933a311c164a51c7d03719f7d9578
    ;;
  *) echo 'Unsupported Flutter build host' >&2; exit 1 ;;
esac

archive="$RUNNER_TEMP/${path##*/}"
curl --fail --silent --show-error --retry 3 --output "$archive" \
  "https://storage.googleapis.com/flutter_infra_release/releases/stable/$path"
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 --check
case "$archive" in
  *.zip) unzip -q "$archive" -d "$RUNNER_TEMP" ;;
  *.tar.xz) tar -xJf "$archive" -C "$RUNNER_TEMP" ;;
esac
rm "$archive"
echo "$RUNNER_TEMP/flutter/bin" >> "$GITHUB_PATH"
