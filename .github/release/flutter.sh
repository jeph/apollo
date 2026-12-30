#!/usr/bin/env bash
set -euo pipefail

version=3.50.4
case "$RUNNER_OS-$RUNNER_ARCH" in
  Linux-X64)
    path="linux/flutter_linux_$version-stable.tar.xz"
    digest=42e2c5ae1fb14b1653570b17d5f7b30d11cc3fb412d03e695ef8150bb8abf468
    ;;
  macOS-ARM64)
    path="macos/flutter_macos_arm64_$version-stable.zip"
    digest=1a2b7f8d79929ac65234d9e779f88be6f7ef94b1244abd694637c371ed72f8ed
    ;;
  Windows-X64)
    path="windows/flutter_windows_$version-stable.zip"
    digest=e0a7cffff696d6ecb906d4d67b1366a2b35889927f833c47aa994266693bece2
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
