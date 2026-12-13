#!/usr/bin/env bash
set -euo pipefail

tags=$(gh api --paginate "repos/$GH_REPO/releases?per_page=100" --jq '.[] | select(.draft == false) | .tag_name')
newest=$(grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' <<< "$tags" | sort -V | tail -1)
if [[ "$newest" == "v$VERSION" ]]; then
  docker buildx imagetools create -t "$IMAGE:latest" "$IMAGE@$DIGEST"
  gh release edit "v$VERSION" --latest
fi
