#!/usr/bin/env bash
set -euo pipefail

cd app
export JAVA_HOME="$JAVA_HOME_21_X64"
config=android/app/src/prod/google-services.json
: "${FIREBASE_CONFIG:?missing production Firebase client configuration}"
mkdir -p "$(dirname "$config")"
printf '%s' "$FIREBASE_CONFIG" | base64 --decode > "$config"
jq -e '.project_info.project_id and .project_info.project_number and
  any(.client[]; .client_info.android_client_info.package_name == "io.jeph.apollo" and
  .client_info.mobilesdk_app_id and .api_key[0].current_key)' "$config" > /dev/null

flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test tool
dart analyze --fatal-infos
flutter test --no-pub
flutter build apk --config-only --release --flavor prod --no-pub
(cd android && ./gradlew androidQuality)
flutter build apk --release --flavor prod --no-pub --build-name "$VERSION" --build-number "$GITHUB_RUN_NUMBER"
cp build/app/outputs/flutter-apk/app-prod-release.apk ../built.apk
mapping=build/app/outputs/mapping/prodRelease/mapping.txt
test -s "$mapping"
gzip -n -c "$mapping" > ../mapping.txt.gz
