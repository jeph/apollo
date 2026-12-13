#!/usr/bin/env bash
set -euo pipefail

case "$BUILD_PROFILE" in
  dev) directory=debug ;;
  release) directory=release ;;
  *)
    echo "Unsupported BUILD_PROFILE: $BUILD_PROFILE (expected 'dev' or 'release')" >&2; exit 2
    ;;
esac

cargo build --locked --profile "$BUILD_PROFILE"
if [[ $# -gt 0 ]]; then
  cp "target/$directory/apollo-relay" "$1"
fi
