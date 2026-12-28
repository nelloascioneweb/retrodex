#!/usr/bin/env bash
# Is every correction that went out over the air also in the code of the next
# version? A correction lives on ota/<version>; the same change has to reach
# main through its own pull request, or the next version takes it away from
# the players (26/12: two corrections were on the phones and on no branch
# towards main).
#   scripts/ota-in-main.sh [commit to check, default HEAD] [ota branch, default: the two newest]
# For each commit of the ota branch that the checked commit does not contain,
# it counts how many of the lines it added are in the same file now. Merges
# and the bundle's own copy of the preload are left out. Fewer than half: it
# is said to be missing, and the script fails.
# Corrections meant for the released version only are listed, by the first
# words of their title, in scripts/ota-only.txt.
set -euo pipefail
cd "$(dirname "$0")/.."
target=${1:-HEAD}
if [ $# -ge 2 ]; then
  branches=("$2")
else
  mapfile -t branches < <(git ls-remote --heads origin 'ota/*' | cut -f2 | sed 's#refs/heads/##' | sort -t/ -k2 -V | tail -2)
fi
only=scripts/ota-only.txt
missing=0
for branch in "${branches[@]}"; do
  git fetch -q origin "$branch"
  tip=$(git rev-parse FETCH_HEAD)
  echo "== $branch ($(git rev-parse --short "$tip")) against $(git rev-parse --short "$target")"
  while read -r commit; do
    title=$(git log -1 --format=%s "$commit")
    if [ -f "$only" ] && grep -qFf <(grep -vE '^(#|$)' "$only") <<<"$title"; then
      echo "   only for the released version: $title"
      continue
    fi
    total=0; found=0
    while IFS= read -r file; do
      case "$file" in *preload.generated.ts|"") continue ;; esac
      now=$(git show "$target:$file" 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' || true)
      while IFS= read -r line; do
        # Lines that say something: a lone "end" or brace is everywhere.
        [ "${#line}" -ge 12 ] || continue
        total=$((total + 1))
        grep -qFx -- "$line" <<<"$now" && found=$((found + 1))
      done < <(git show --format= --unified=0 "$commit" -- "$file" | grep '^+' | grep -v '^+++' | cut -c2- | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | sort -u)
    done < <(git show --format= --name-only "$commit")
    [ "$total" -gt 0 ] || continue
    if [ $((found * 2)) -lt "$total" ]; then
      echo "   MISSING ($found of $total lines): $(git rev-parse --short "$commit") $title"
      missing=1
    fi
  done < <(git rev-list --no-merges "$target..$tip")
done
[ "$missing" = 0 ] && echo "Every correction is in $(git rev-parse --short "$target")." || {
  echo "Bring the missing corrections to main with a pull request before the new version, or list them in $only."
  exit 1
}
