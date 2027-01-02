#!/usr/bin/env bash
set -euo pipefail

flutter build macos --release --flavor prod --no-pub --build-name "$VERSION" --build-number "$GITHUB_RUN_NUMBER"
app=build/macos/Build/Products/Release-prod/Apollo.app
plist="$app/Contents/Info.plist"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = io.jeph.apollo
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$VERSION"
test "$(plutil -extract CFBundleVersion raw "$plist")" = "$GITHUB_RUN_NUMBER"
lipo "$app/Contents/MacOS/Apollo" -verify_arch arm64
bash ../dev/check-flutter-windows.sh build/macos/Build/Products/Release-prod/FlutterMacOS.framework
shared="$app/Contents/Frameworks/apollo_shared.framework/apollo_shared"
lipo "$shared" -verify_arch arm64
dart tool/check_shared_library.dart "$shared"
sed "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/io.jeph.apollo/g" macos/Runner/Release.entitlements > Release.entitlements
ditto -c -k --keepParent "$app" ../Apollo.zip
