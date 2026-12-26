#!/usr/bin/env bash
# A correction for everyone who has the released version, all together: Android
# and iPhone (EAS Update), Windows and Mac (desktop-update.yml, about ten
# minutes later). One at a time: the push of the branch is the turn. From a
# clean checkout of the commit to publish:
#   scripts/ota.sh "What it corrects"
set -euo pipefail
cd "$(dirname "$0")/.."
message=${1:?"scripts/ota.sh \"What it corrects\""}
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "There are changes without a commit"; exit 1; }
version=$(node -p "require('./app.json').expo.version")
branch="HEAD:refs/heads/ota/$version"
# GitHub starts no workflow for a push whose last commit says "[skip ci]" or
# similar (e.g. a squash-merge title): Windows and Mac would never get it.
if git log -1 --format=%B | grep -qiE '\[(skip ci|ci skip|no ci|skip actions|actions skip)\]|skip-checks: *true'; then
  echo "This commit's message stops GitHub's workflows, so Windows and Mac would not get it. Publish from a commit without [skip ci]."
  exit 1
fi
remote="refs/heads/ota/$version"
tip() { git ls-remote origin "$remote" | cut -f1; }
head=$(git rev-parse HEAD)
# The branch first. It is the turn: GitHub takes this commit only if it contains
# the last correction, and of two that start together it takes one. Until
# 26/12 the phones came first, and a second correction published at the same
# time reached them without the first (its push was refused afterwards).
# Windows and Mac start from this push and need about ten minutes.
if [ "$(tip)" != "$head" ]; then
  git push origin "$branch" || {
    echo "NOT PUBLISHED, on no device. Another correction is on ota/$version and this commit does not contain it:"
    echo "  git fetch origin ota/$version && git merge FETCH_HEAD   (then the tests, then this script again)"
    exit 1
  }
fi
# The same code that Metro bundles now (the preload's copy is made by metro.config.js).
npx eas-cli update --channel preview --environment preview --platform all --message "$message" --non-interactive || {
  echo "PUBLISHED ON WINDOWS AND MAC ONLY: EAS stopped on the phones. Read the error above, then run this script again from this same commit."
  exit 1
}
# Someone published a later correction while this one was going to the phones:
# if theirs got there first, the phones now have this one, without it.
now=$(tip)
if [ "$now" != "$head" ]; then
  echo "A LATER CORRECTION ($now) WAS PUBLISHED MEANWHILE: the phones may have this older one as the last."
  echo "Publish that one again:  git fetch origin ota/$version && git checkout FETCH_HEAD && scripts/ota.sh \"$message\""
  exit 1
fi
echo "Windows and Mac: https://github.com/nelloascioneweb/retrodex/actions/workflows/desktop-update.yml"
