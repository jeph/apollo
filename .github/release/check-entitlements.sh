#!/usr/bin/env bash
set -euo pipefail

ditto -x -k unsigned/Apollo.zip "$RUNNER_TEMP/unpacked"
plutil -convert json -o - unsigned/app/Release.entitlements | jq -e '. == {
  "com.apple.security.app-sandbox": true,
  "com.apple.security.temporary-exception.mach-lookup.global-name": ["io.jeph.apollo-spks", "io.jeph.apollo-spki"],
  "com.apple.security.network.client": true,
  "com.apple.security.network.server": true,
  "com.apple.security.files.downloads.read-write": true,
  "com.apple.security.files.user-selected.read-write": true,
  "com.apple.security.device.audio-input": true
}'
