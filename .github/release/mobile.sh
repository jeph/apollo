#!/usr/bin/env bash
set -euo pipefail

cd app
args=(--release --flavor prod --no-pub --build-name "$VERSION" --build-number "$GITHUB_RUN_NUMBER")
: "${FIREBASE_CONFIG:?missing production Firebase client configuration}"
case "$1" in
  android)
    export JAVA_HOME="$JAVA_HOME_21_X64"
    config=android/app/src/prod/google-services.json
    mkdir -p "$(dirname "$config")"
    printf '%s' "$FIREBASE_CONFIG" | base64 --decode > "$config"
    jq -e '.project_info.project_id and .project_info.project_number and
      any(.client[]; .client_info.android_client_info.package_name == "io.jeph.apollo" and
      .client_info.mobilesdk_app_id and .api_key[0].current_key)' "$config" >/dev/null
    flutter pub get --enforce-lockfile
    dart format --output=none --set-exit-if-changed lib test tool
    dart analyze --fatal-infos
    flutter test --no-pub
    flutter build apk "${args[@]}"
    cp build/app/outputs/flutter-apk/app-prod-release.apk ../built.apk
    mapping=build/app/outputs/mapping/prodRelease/mapping.txt
    test -s "$mapping"
    gzip -n -c "$mapping" > ../mapping.txt.gz
    ;;
  ios)
    config=ios/Firebase/prod/GoogleService-Info.plist
    mkdir -p "$(dirname "$config")"
    printf '%s' "$FIREBASE_CONFIG" | base64 -D > "$config"
    for key in GOOGLE_APP_ID GCM_SENDER_ID PROJECT_ID API_KEY; do
      plutil -extract "$key" raw -o - "$config" >/dev/null
    done
    flutter pub get --enforce-lockfile
    flutter build ios --no-codesign "${args[@]}"
    package="$RUNNER_TEMP/Payload"
    mkdir "$package"
    cp -R build/ios/iphoneos/Runner.app "$package/"
    app="$package/Runner.app"
    cmp "$config" "$app/GoogleService-Info.plist"
    for target in "$app" "$app/PlugIns/NotificationService.appex"; do
      [[ $(plutil -extract CFBundleShortVersionString raw -o - "$target/Info.plist") == "$VERSION" ]]
      [[ $(plutil -extract CFBundleVersion raw -o - "$target/Info.plist") == "$GITHUB_RUN_NUMBER" ]]
    done
    (cd "$RUNNER_TEMP" && zip -qry "$GITHUB_WORKSPACE/unsigned.ipa" Payload)
    ;;
  *) echo 'Expected android or ios' >&2; exit 1 ;;
esac
