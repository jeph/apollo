#!/usr/bin/env bash
set -euo pipefail

version=3.50.3
case "$RUNNER_OS-$RUNNER_ARCH" in
  Linux-X64)
    path="linux/flutter_linux_$version-stable.tar.xz"
    digest=2e33e549e2dc61593bad95296ca55da2bae072c2d84e9c010d80a982037364ce
    ;;
  macOS-ARM64)
    path="macos/flutter_macos_arm64_$version-stable.zip"
    digest=2a6c9fef5472d4edf8ca56ac32ba9b09220146c10e07ca219cd4b7d65cb981ae
    ;;
  Windows-X64)
    path="windows/flutter_windows_$version-stable.zip"
    digest=83e0f5179acbef95a2f01db609753820296834fb7b4e15907a425726fb9963b3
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
