#!/usr/bin/env bash
set -euo pipefail

if [[ ! -f Casks/apollo.rb ]]; then exit 0; fi
git add Casks/apollo.rb
if git diff --cached --quiet; then exit 0; fi
git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git commit -m "chore(cask): update Apollo to $VERSION"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
(
  umask 077
  printf '%s\n' "${DEPLOY_KEY:?}" > "$work/key"
)
unset DEPLOY_KEY
echo 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' > "$work/known_hosts"
export GIT_SSH_COMMAND="ssh -i $work/key -o IdentityAgent=none -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$work/known_hosts"
git remote set-url origin git@github.com:jeph/homebrew-tap.git
for attempt in 1 2 3; do
  if git push origin HEAD:main; then exit 0; fi
  if [[ $attempt == 3 ]]; then exit 1; fi
  git fetch origin main
  if git merge-base --is-ancestor HEAD FETCH_HEAD; then exit 0; fi
  if git merge-base --is-ancestor FETCH_HEAD HEAD; then exit 1; fi
  git rebase FETCH_HEAD
done
