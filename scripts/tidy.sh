#!/bin/bash
# Removes what finished work leaves behind: stale worktree records, local
# branches already merged into main, and idle per-agent simulators.
# Runs from .githooks/post-merge after every pull into main; safe to run by hand.
# Bash 3.2 compatible.
set -euo pipefail
cd "$(dirname "$0")/.."

IDLE_HOURS=24
case "${1:-}" in
"") ;;
--sims-idle-hours)
  case "${2:-}" in
  "" | *[!0-9]*) echo "usage: scripts/tidy.sh [--sims-idle-hours N]" >&2; exit 2 ;;
  esac
  IDLE_HOURS="$2"
  ;;
*)
  echo "usage: scripts/tidy.sh [--sims-idle-hours N]" >&2
  exit 2
  ;;
esac

git worktree prune

# Branches kept even when merged: main, the Pages branch and design prototypes.
keep() {
  case "$1" in
  main | gh-pages | prototype/*) return 0 ;;
  esac
  return 1
}

current="$(git branch --show-current)"
git for-each-ref --merged main --format='%(refname:short)' refs/heads |
  while read -r branch; do
    if keep "$branch" || [ "$branch" = "$current" ]; then
      continue
    fi
    # -d deletes only branches merged into HEAD (or their upstream) and refuses
    # one checked out in a worktree; print git's reason when it refuses.
    if out=$(git branch -d "$branch" 2>&1); then
      echo "$out"
    else
      echo "kept $branch: $out" >&2
    fi
  done

if command -v xcrun >/dev/null 2>&1; then
  scripts/sim.sh prune --idle-hours "$IDLE_HOURS"
fi
