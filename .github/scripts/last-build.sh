#!/usr/bin/env bash
# last-build.sh <workflow file> <artifact> <folder>
# Downloads an artifact of the newest good build. Only builds of this
# repository's own branches count: a pull request from a fork can run a changed
# workflow and leave a file with the same name.
# On main, where the players' files come from, the build must also be of the
# same sources as here (the workflow's own "paths", itself included), whatever
# the branch. Other branches take the newest one, to try an engine of theirs.
set -euo pipefail
cd "$(dirname "$0")/../.."
into=$3
[[ $into = /* ]] || into=$OLDPWD/$into
sources=()
if [ "$GITHUB_REF" = refs/heads/main ]; then
  while IFS= read -r path; do sources+=(":(glob)$path"); done \
    < <(git show "HEAD:.github/workflows/$1" | sed -n '/^on:/,/^permissions:/s/^ *- "\(.*\)"$/\1/p')
  [ ${#sources[@]} -gt 0 ] || { echo "::error::No paths in $1"; exit 1; }
fi
runs="repos/$GITHUB_REPOSITORY/actions/workflows/$1/runs?per_page=100"
while read -r run commit; do
  # A build may have its files ready while a slower machine is still at work.
  found=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run/artifacts?per_page=100" \
    --jq "[.artifacts[] | select(.name == \"$2\" and (.expired | not)) | .id][0] // empty")
  [ -n "$found" ] || continue
  if [ ${#sources[@]} -gt 0 ]; then
    git cat-file -e "$commit^{commit}" 2>/dev/null || git fetch -q --depth=1 origin "$commit" || continue
    git diff --quiet "$commit" HEAD -- "${sources[@]}" || { echo "$2: not build $run, its sources are not these"; continue; }
  fi
  echo "$2: build $run of $commit"
  gh run download "$run" -R "$GITHUB_REPOSITORY" -n "$2" -D "$into"
  exit 0
done < <(gh api "$runs" --jq '.workflow_runs[]
    | select(.head_repository.id == .repository.id and (.event == "push" or .event == "workflow_dispatch"))
    | "\(.id) \(.head_sha)"')
echo "::error::No $2 of these sources yet: when $1 has finished, run this again"
exit 1
