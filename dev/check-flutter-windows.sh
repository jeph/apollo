#!/usr/bin/env bash
set -euo pipefail

frameworks=$(cd "$(dirname "$1")" && pwd)
cd "$(dirname "$0")"
runner=../app/macos/Runner
check=$(mktemp -d)
trap 'rm -r "$check"' EXIT
xcrun swiftc -swift-version 6 -warnings-as-errors \
  -F "$frameworks" -framework FlutterMacOS -Xlinker -rpath -Xlinker "$frameworks" \
  "$runner/FlutterWindowSupport.swift" "$runner/MainWindowEngine.swift" \
  "$runner/WindowPresence.swift" flutter-windows/main.swift -o "$check/flutter-windows"
"$check/flutter-windows"
