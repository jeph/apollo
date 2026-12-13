#!/usr/bin/env bash
set -euo pipefail

version=3.50.2
case "$RUNNER_OS-$RUNNER_ARCH" in
  Linux-X64)
    path="linux/flutter_linux_$version-stable.tar.xz"
    digest=7a625ddf6a3370342e36e9a8b81092150f02455457ba81a17286e1ad0fd71462
    ;;
  macOS-ARM64)
    path="macos/flutter_macos_arm64_$version-stable.zip"
    digest=b68ccf5b6632f71ab0c8c7071e9e5017880933a311c164a51c7d03719f7d9578
    ;;
  Windows-X64)
    path="windows/flutter_windows_$version-stable.zip"
    digest=66e36808bef44e7eea605e13cb18e809ff6529d4fbda8bb330a0a1e6603775e8
    ;;
  *)
    echo "Unsupported Flutter host: $RUNNER_OS-$RUNNER_ARCH" >&2; exit 1
    ;;
esac
root="$RUNNER_TEMP"
if [[ $RUNNER_OS == Windows ]]; then root=$(cygpath -u "$RUNNER_TEMP"); fi
archive="$root/${path##*/}"
curl --fail --silent --show-error --retry 3 --output "$archive" \
  "https://storage.googleapis.com/flutter_infra_release/releases/stable/$path"
case "$RUNNER_OS" in
  Windows)
    printf '%s  %s\n' "$digest" "$archive" | sha256sum --check
    7z x -bd -o"$RUNNER_TEMP" "$archive"
    cygpath -w "$root/flutter/bin" >> "$GITHUB_PATH"
    ;;
  *)
    printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 --check
    if [[ $RUNNER_OS == macOS ]]; then
      ditto -x -k "$archive" "$root"
    else
      tar -xJf "$archive" -C "$root"
    fi
    echo "$root/flutter/bin" >> "$GITHUB_PATH"
    ;;
esac
rm "$archive"
