#!/usr/bin/env bash
set -euo pipefail

version="0.1.$((GITHUB_RUN_NUMBER - 1))"
refs=$(gh api "repos/$GITHUB_REPOSITORY/git/matching-refs/tags/v$version")
existing=$(jq -r --arg tag "refs/tags/v$version" '.[] | select(.ref == $tag) | .object.sha' <<< "$refs")
if [[ -n "$existing" ]]; then
  [[ "$existing" == "$GITHUB_SHA" ]] || {
    echo 'Release tag already belongs to another commit' >&2; exit 1
  }
  echo "v$version already tagged"
  exit 0
fi
echo "version=$version" >> "$GITHUB_OUTPUT"
