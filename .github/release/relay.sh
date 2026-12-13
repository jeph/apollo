#!/usr/bin/env bash
set -euo pipefail

arch=$(dpkg --print-architecture)
tag="$IMAGE:$VERSION-$arch"
docker build --provenance=false --platform "linux/$arch" --tag "$tag" \
  --label "org.opencontainers.image.source=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" \
  --label "org.opencontainers.image.revision=$GITHUB_SHA" \
  --label "org.opencontainers.image.version=$VERSION" relay
container=$(docker run -d --name "apollo-release-$GITHUB_RUN_ID-$arch" "$tag")
trap 'docker rm -f "$container"' EXIT
docker exec "$container" curl -fsS --retry 5 --retry-connrefused http://127.0.0.1:8080/health
docker save "$tag" | gzip -1 > "relay-$arch.tar.gz"
echo "arch=$arch" >> "$GITHUB_OUTPUT"
