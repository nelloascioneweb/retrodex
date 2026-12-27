#!/usr/bin/env bash
# A correction for everyone who has the released version, all together: Android
# and iPhone (EAS Update), Windows and Mac (desktop-update.yml, about ten
# minutes later). From a clean checkout of the commit to publish:
#   scripts/ota.sh "What it corrects"
#   scripts/ota.sh --computers "What it changes"    Windows and Mac only: something
#     that phones do not have. They get the same code with the next correction.
set -euo pipefail
cd "$(dirname "$0")/.."
phones=yes
if [ "${1:-}" = --computers ]; then phones=no; shift; fi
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
# Refused when this commit does not contain the last correction: it would undo it.
git push --dry-run origin "$branch"
# Two of us starting from the same correction both pass the check above, and
# the phones would get the second one without the first. So this commit is
# written down on GitHub before anything is published: a ref that starts no
# workflow and only moves forward. Whoever comes second is refused here, with
# nothing published. After a correction that was given up, move it back with:
#   git push origin "+refs/remotes/origin/ota/$version:$claim"
claim="refs/ota-claims/$version"
git push origin "HEAD:$claim" || {
  echo "NOTHING PUBLISHED. Another correction for $version is being published, or was published, from a commit this one does not contain."
  echo "Do: git fetch origin \"$claim\" && git log -1 FETCH_HEAD   then start again from that commit."
  exit 1
}
# The phones first: if this stops, nobody has the correction yet.
[ "$phones" = no ] || npx eas-cli update --channel preview --environment preview --platform all --message "$message" --non-interactive || {
  echo "NOT PUBLISHED on Windows and Mac, and EAS stopped on the phones: read the error above, then run this script again."
  exit 1
}
git push origin "$branch" || {
  [ "$phones" = yes ] || { echo "NOTHING PUBLISHED. Repeat just this: git push origin $branch"; exit 1; }
  echo "PUBLISHED ON THE PHONES ONLY. For Windows and Mac repeat just this: git push origin $branch"
  exit 1
}
echo "Windows and Mac: https://github.com/nelloascioneweb/retrodex/actions/workflows/desktop-update.yml"
