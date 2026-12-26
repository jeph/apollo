#!/usr/bin/env bash
set -euo pipefail

api="repos/$GITHUB_REPOSITORY"
newest=$(gh api "$api/actions/workflows/release.yml/runs?per_page=1" --jq '.workflow_runs[0].id')
if [[ "$newest" != "$RUN_ID" ]]; then
  echo "Release run $newest replaced this one"
  exit 0
fi

failed=$(gh api --paginate "$api/actions/runs/$RUN_ID/attempts/$RUN_ATTEMPT/jobs?per_page=100" \
  --jq '.jobs[] | select(.conclusion != "success" and .conclusion != "skipped") | .id')
[[ -n "$failed" ]] || {
  echo 'Found no failed jobs in a failed release' >&2
  exit 1
}
for job in $failed; do
  messages=$(gh api "$api/check-runs/$job/annotations" --jq '.[].message')
  if ! grep -qE 'not acquired by Runner|exceeded the maximum execution time' <<< "$messages"; then
    echo "Job $job failed for a reason other than a missing or frozen runner"
    exit 0
  fi
done

gh api --method POST "$api/actions/runs/$RUN_ID/rerun-failed-jobs"
echo "Reran the jobs that lost their runner after attempt $RUN_ATTEMPT"
