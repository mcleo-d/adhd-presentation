#!/usr/bin/env bash
# Privacy sweep for family-reference terms across this repo.
#
# Two failure modes have already let a leak through here - this script
# exists specifically not to repeat them:
#   1. macOS `git grep -E` does not honour `\b`. It silently returns zero
#      hits even when real ones exist. This script uses `-P` throughout.
#   2. A `*.md` pathspec misses references living in code comments (.jsx,
#      .js, .css, etc). This script sweeps every tracked file, no pathspec
#      restriction, except itself.
#
# Usage:
#   scripts/privacy-check.sh              sweep the working tree
#   scripts/privacy-check.sh --all-refs   sweep every commit on every ref,
#                                          plus every commit message
#
# Exit codes:
#   0  no hits in either tier
#   1  one or more Tier A hits - hard fail, halt
#   2  Tier B hits only - NOT a pass, requires explicit human sign-off
#
# The term lists below are machine config for a grep pattern, not prose
# about any person. Do not treat editing this file as a disclosure.

set -uo pipefail

TIER_A='\b(son|sons|daughter|daughters|my boy|my girl|kid|kids|photo-of-son)\b'
TIER_B='\b(child|children|my family|he|him|his)\b'

sweep_worktree() {
  git grep -nIP "$1" -- ':(exclude)scripts/privacy-check.sh' 2>/dev/null
  return 0
}

sweep_all_refs() {
  local rev
  for rev in $(git rev-list --all); do
    git grep -nIP "$1" "$rev" -- ':(exclude)scripts/privacy-check.sh' 2>/dev/null | sed "s|^|$rev:|"
  done
  return 0
}

sweep_commit_messages() {
  git log --all --format='%H%x01%B%x02' | python3 -c "
import sys, re
pattern = re.compile(r'''$1''')
blob = sys.stdin.read()
for entry in blob.split(chr(2)):
    entry = entry.strip()
    if not entry:
        continue
    sha, body = entry.split(chr(1), 1)
    for i, line in enumerate(body.split(chr(10)), 1):
        if pattern.search(line):
            print(f'{sha}:commit-message:{i}:{line}')
"
}

count_hits() {
  if [ -z "$1" ]; then
    echo 0
  else
    printf '%s\n' "$1" | grep -c .
  fi
}

MODE="${1:-}"

if [ "$MODE" = "--all-refs" ]; then
  echo "== Sweeping every commit on every ref, and every commit message =="
  A_HITS="$(sweep_all_refs "$TIER_A")"$'\n'"$(sweep_commit_messages "$TIER_A")"
  B_HITS="$(sweep_all_refs "$TIER_B")"$'\n'"$(sweep_commit_messages "$TIER_B")"
else
  echo "== Sweeping working tree (all tracked files) =="
  A_HITS="$(sweep_worktree "$TIER_A")"
  B_HITS="$(sweep_worktree "$TIER_B")"
fi

A_HITS="$(printf '%s\n' "$A_HITS" | grep -v '^$' || true)"
B_HITS="$(printf '%s\n' "$B_HITS" | grep -v '^$' || true)"

A_COUNT=$(count_hits "$A_HITS")
B_COUNT=$(count_hits "$B_HITS")

echo ""
echo "== TIER A (hard fail) =="
if [ "$A_COUNT" -gt 0 ]; then
  printf '%s\n' "$A_HITS"
fi
echo "Tier A count: $A_COUNT"

echo ""
echo "== TIER B (human review required) =="
if [ "$B_COUNT" -gt 0 ]; then
  printf '%s\n' "$B_HITS"
fi
echo "Tier B count: $B_COUNT"

echo ""
if [ "$A_COUNT" -gt 0 ]; then
  echo "RESULT: FAIL (Tier A hits present)"
  exit 1
elif [ "$B_COUNT" -gt 0 ]; then
  echo "RESULT: REVIEW REQUIRED (Tier B hits only, not a pass)"
  exit 2
else
  echo "RESULT: CLEAN"
  exit 0
fi
