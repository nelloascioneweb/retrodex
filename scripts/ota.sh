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
# Refused when this commit does not contain the last correction: it would undo it.
git push origin "HEAD:refs/heads/ota/$version"
npx eas-cli update --channel preview --platform all --message "$message"
echo "Windows and Mac: https://github.com/nelloascioneweb/retrodex/actions/workflows/desktop-update.yml"
