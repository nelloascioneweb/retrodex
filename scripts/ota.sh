#!/usr/bin/env bash
# A correction for everyone who has the released version, all together: Android
# and iPhone (EAS Update), Windows and Mac (desktop-update.yml, about ten
# minutes later). From a clean checkout of the commit to publish:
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
# Refused when this commit does not contain the last correction: it would undo it.
git push --dry-run origin "$branch"
# The phones first: if this stops, nobody has the correction yet.
npx eas-cli update --channel preview --environment preview --platform all --message "$message" --non-interactive || {
  echo "NOT PUBLISHED on Windows and Mac, and EAS stopped on the phones: read the error above, then run this script again."
  exit 1
}
git push origin "$branch" || {
  echo "PUBLISHED ON THE PHONES ONLY. For Windows and Mac repeat just this: git push origin $branch"
  exit 1
}
echo "Windows and Mac: https://github.com/nelloascioneweb/retrodex/actions/workflows/desktop-update.yml"
