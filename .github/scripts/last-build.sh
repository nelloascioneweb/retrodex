#!/usr/bin/env bash
# last-build.sh <workflow file> <artifact> <folder>
# Downloads an artifact of the newest good build. Only builds of this
# repository's own branches count: a pull request from a fork can run a changed
# workflow and leave a file with the same name.
set -euo pipefail
runs="repos/$GITHUB_REPOSITORY/actions/workflows/$1/runs?per_page=50"
for run in $(gh api "$runs" --jq '.workflow_runs[]
    | select(.head_repository.id == .repository.id and (.event == "push" or .event == "workflow_dispatch"))
    | .id'); do
  # A build may have its files ready while a slower machine is still at work.
  found=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run/artifacts?per_page=100" \
    --jq "[.artifacts[] | select(.name == \"$2\" and (.expired | not)) | .id][0] // empty")
  [ -n "$found" ] || continue
  echo "$2: build $run"
  gh run download "$run" -R "$GITHUB_REPOSITORY" -n "$2" -D "$3"
  exit 0
done
echo "::error::No $2 yet: run $1 first"
exit 1
