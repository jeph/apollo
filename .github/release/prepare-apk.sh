#!/usr/bin/env bash
set -euo pipefail

cp build/app/outputs/flutter-apk/app-prod-release.apk ../built.apk
mapping=build/app/outputs/mapping/prodRelease/mapping.txt
test -s "$mapping"
gzip -n -c "$mapping" > ../mapping.txt.gz
