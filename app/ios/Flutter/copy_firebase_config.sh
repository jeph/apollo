#!/bin/sh
set -eu

flavor="${CONFIGURATION##*-}"
plist="$SRCROOT/Firebase/$flavor/GoogleService-Info.plist"
if [ ! -f "$plist" ]; then
    rm -f "$SCRIPT_OUTPUT_FILE_0"
    exit 0
fi

bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :BUNDLE_ID' "$plist")
if [ "$bundle_id" != "$PRODUCT_BUNDLE_IDENTIFIER" ]; then
    echo "error: $plist must match bundle ID $PRODUCT_BUNDLE_IDENTIFIER" >&2
    exit 1
fi

cp "$plist" "$SCRIPT_OUTPUT_FILE_0"
