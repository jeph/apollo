#!/usr/bin/env bash
set -euo pipefail

umask 077
tools="$ANDROID_HOME/build-tools/$BUILD_TOOLS"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf '%s' "${KEYSTORE:?missing release keystore}" | base64 --decode > "$work/key.p12"
unset KEYSTORE
: "${PASSWORD:?missing keystore password}"
"$tools/zipalign" -P 16 -f 4 android/built.apk "$work/aligned.apk"
"$tools/apksigner" sign --ks "$work/key.p12" --ks-type PKCS12 --ks-pass env:PASSWORD \
  --ks-key-alias "${ALIAS:?missing key alias}" --v4-signing-enabled false \
  --out signed.apk "$work/aligned.apk"
unset PASSWORD
certificates=$("$tools/apksigner" verify --print-certs signed.apk)
actual=$(sed -n 's/^.*certificate SHA-256 digest: //p' <<< "$certificates" | sort -u)
expected=$(tr -d ':' <<< "$CERT" | tr 'A-F' 'a-f')
[[ "$expected" =~ ^[a-f0-9]{64}$ && "$actual" == "$expected" ]]
badging=$("$tools/aapt2" dump badging signed.apk)
package="package: name='io.jeph.apollo' versionCode='$GITHUB_RUN_NUMBER' versionName='$VERSION'"
[[ "$badging" == "$package"* && "$badging" != *application-debuggable* ]]
mv android/mapping.txt.gz mapping.txt.gz
