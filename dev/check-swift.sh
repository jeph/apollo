#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../app"
sources=(ios/Runner ios/Notifications ios/NotificationService ios/ShareExtension ios/RunnerTests macos/Runner macos/RunnerTests ../dev/flutter-windows)
xcrun swift-format lint --strict --recursive "${sources[@]}"
swiftlint lint --strict --config .swiftlint.yml "${sources[@]}"
