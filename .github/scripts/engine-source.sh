#!/usr/bin/env bash
# engine-source.sh
# Puts the engine's source ($ENGINE_REPO at $ENGINE_REF) in ./mkxp-z and its
# commit in ./engine-commit.txt. Codeberg is often down for hours: then the same
# source, licence included, comes from the copy that engine.yml packed for our
# engine-0.1.21 release (all the files, without the history).
# The copy is good for one commit only. To take newer engine code, change
# ENGINE_REF in the four workflows and COMMIT, TREE, COPY and COPY_SHA256 here.
set -euo pipefail
COMMIT=17a5ec6cb3e8d2de05a82451bc4910f36517d322
COMMIT_LINE="$COMMIT 2026-09-19 11:51:10 -0400 support new android subproject"
# Git's own name for all the files of that commit together, and of the copy.
TREE=589ea9498cca598ee241e087c656973267860651
COPY=https://github.com/nelloascioneweb/retrodex/releases/download/engine-0.1.21/engine-src.tar.gz
COPY_SHA256=fdb3d577b8ebe6de87924cc9029e238a32f76f1dd2516d50c4328ebd42a54445

for i in 1 2 3; do
  rm -rf mkxp-z
  if git clone --filter=blob:none "$ENGINE_REPO" mkxp-z && git -C mkxp-z checkout "$ENGINE_REF"; then
    git -C mkxp-z log -1 --format='%H %ci %s' | tee engine-commit.txt
    # The copy must stay the same as the original.
    if [ "$(git -C mkxp-z rev-parse HEAD)" = "$COMMIT" ] && [ "$(git -C mkxp-z rev-parse 'HEAD^{tree}')" != "$TREE" ]; then
      echo "::error::The copy on GitHub is not the source of $COMMIT"; exit 1
    fi
    echo "Engine source: Codeberg"
    exit 0
  fi
  echo "Codeberg did not answer ($i)"; [ $i = 3 ] || sleep 20
done

rm -rf mkxp-z
if [ "$ENGINE_REF" != "$COMMIT" ]; then
  echo "::error::Codeberg does not answer, and the copy on GitHub is of $COMMIT, not of $ENGINE_REF"; exit 1
fi
curl -fsSL --retry 5 --retry-delay 10 -o engine-copy.tar.gz "$COPY"
sum=$( (sha256sum engine-copy.tar.gz 2>/dev/null || shasum -a 256 engine-copy.tar.gz) | cut -d' ' -f1)
[ "$sum" = "$COPY_SHA256" ] || { echo "::error::The copy on GitHub has changed: $sum"; exit 1; }
tar --no-same-owner -xzf engine-copy.tar.gz && rm engine-copy.tar.gz
[ -f mkxp-z/COPYING ]
# The build writes the commit's short name in the program: it is this one.
git init -q mkxp-z
echo "$COMMIT" > mkxp-z/.git/HEAD
[ "$(git -C mkxp-z rev-parse --short HEAD)" = "${COMMIT:0:7}" ]
echo "$COMMIT_LINE" | tee engine-commit.txt
echo "Engine source: the copy on GitHub"
