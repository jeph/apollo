#!/usr/bin/env bash
set -euo pipefail

git ls-files --cached --others --exclude-standard -z -- '*.sh' |
  xargs -0 uvx --from shellcheck-py==0.11.0.1 shellcheck
git ls-files --cached --others --exclude-standard -z -- '*.sh' |
  xargs -0 uvx --from shfmt-py==4.3.0 shfmt -i 2 -ci -sr -d
for script in .github/release/*.rb; do
  ruby -c "$script"
done
