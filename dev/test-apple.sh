#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../app"
flutter pub get --enforce-lockfile
flutter test --no-pub test/shared/native

flutter build macos --config-only --debug --flavor dev --no-pub
xcodebuild test -quiet -workspace macos/Runner.xcworkspace -scheme dev \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/macos-tests \
  -clonedSourcePackagesDirPath build/macos/SourcePackages \
  -parallel-testing-enabled NO
bash ../dev/check-flutter-windows.sh build/macos-tests/Build/Products/Debug-dev/FlutterMacOS.framework

flutter build ios --config-only --simulator --debug --flavor dev --no-pub
(
  simulator=$(xcrun simctl create "apollo-swift-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro)
  trap 'xcrun simctl delete "$simulator"' EXIT
  xcodebuild test -quiet -workspace ios/Runner.xcworkspace -scheme dev \
    -destination "platform=iOS Simulator,id=$simulator" -derivedDataPath build/ios-tests \
    -clonedSourcePackagesDirPath build/ios/SourcePackages \
    -parallel-testing-enabled NO
)
flutter build ios --release --no-codesign --flavor prod --no-pub
