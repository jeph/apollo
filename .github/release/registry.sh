#!/usr/bin/env bash
set -euo pipefail

sources=()
for platform in X64:amd64 ARM64:arm64; do
  arch=${platform#*:}
  archive=(images/relay-"${platform%:*}"-*/relay-"$arch".tar.gz)
  source="docker-archive:${archive[0]}"
  [[ $(skopeo inspect --format '{{.Os}}/{{.Architecture}}' "$source") == "linux/$arch" ]]
  skopeo copy --digestfile digest "$source" "docker://$IMAGE:$VERSION-$arch"
  sources+=("$IMAGE@$(< digest)")
done
docker buildx imagetools create --tag "$IMAGE:$VERSION" --metadata-file index.json "${sources[@]}"
digest=$(jq -er '."containerimage.descriptor".digest | select(test("^sha256:[0-9a-f]{64}$"))' index.json)
docker buildx imagetools inspect --raw "$IMAGE@$digest" | jq -e '
  [.manifests[].platform | .os + "/" + .architecture] | sort == ["linux/amd64", "linux/arm64"]'
echo "digest=$digest" >> "$GITHUB_OUTPUT"
