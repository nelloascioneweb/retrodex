#!/usr/bin/env bash
# The errors that stopped a game, counted, from the logs given as arguments.
# Exit status 0 when there is at least one.
# Ruby frees objects of the game before while the next one runs, and what their
# finalizers call is gone by then: Ruby warns, prints the error and goes on, so
# the error right after "Exception in finalizer" is not one that stops a game.
set -o pipefail
awk 'FNR == 1 { freed = 0 }
  /warning: Exception in finalizer/ { freed = 1; next }
  { if (/\([A-Z][A-Za-z:]*Error\)$/ && !freed) print; freed = 0 }' "$@" |
  sort | uniq -c | grep .
