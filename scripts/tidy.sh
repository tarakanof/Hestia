#!/bin/bash
# Removes what finished work leaves behind: stale worktree records, local
# branches already merged into main, and idle per-agent simulators.
# Runs from .githooks/post-merge after every pull into main; safe to run by hand.
# Bash 3.2 compatible.
set -euo pipefail
cd "$(dirname "$0")/.."

# No options: anything else, --help included, must not start the cleanup.
[ $# -eq 0 ] || { echo "usage: scripts/tidy.sh" >&2; exit 2; }

git worktree prune

current="$(git branch --show-current)"
git for-each-ref --merged main --format='%(refname:short)' refs/heads |
  while read -r branch; do
    # Kept even when merged: main, the Pages branch, design prototypes and the
    # current branch.
    case "$branch" in
    main | gh-pages | prototype/* | "$current") continue ;;
    esac
    # -d deletes only branches merged into HEAD (or their upstream) and refuses
    # one checked out in a worktree; print git's reason when it refuses.
    if out=$(git branch -d "$branch" 2>&1); then
      echo "$out"
    else
      echo "kept $branch: $out" >&2
    fi
  done

scripts/sim.sh prune --idle-hours 24
