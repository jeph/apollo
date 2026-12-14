#!/usr/bin/env bash
set -euo pipefail

cd app
printf 'JAVA_HOME=%s\n' "$JAVA_HOME_21_X64" >> "$GITHUB_ENV"
config=android/app/src/prod/google-services.json
: "${FIREBASE_CONFIG:?missing production Firebase client configuration}"
mkdir -p "$(dirname "$config")"
printf '%s' "$FIREBASE_CONFIG" | base64 --decode > "$config"
jq -e '.project_info.project_id and .project_info.project_number and
  any(.client[]; .client_info.android_client_info.package_name == "io.jeph.apollo" and
  .client_info.mobilesdk_app_id and .api_key[0].current_key)' "$config" > /dev/null
