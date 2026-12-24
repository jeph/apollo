#!/usr/bin/env bash
set -euo pipefail

uv run --locked ruff format --check
uv run --locked ruff check
uv run --locked ty check
uv run --locked pytest
for package in app plugin relay dev dev/fake-llm dev/fake-voice; do
  cmp ../LICENSE "../$package/LICENSE"
done
git -C .. archive --format=tar.gz --prefix=apollo/ --output=plugin.tar.gz HEAD:plugin \
  LICENSE __init__.py plugin.yaml pyproject.toml uv.lock src
