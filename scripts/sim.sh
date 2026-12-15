#!/bin/bash
# Per-agent simulators for parallel work, so check.sh runs don't collide.
# Each one is named "Hestia <area>" and grows to 3-5 GB, so delete it when the
# slice is done; prune is the safety net. See AGENTS.md (Build & test).
# Bash 3.2 compatible.
set -euo pipefail

PREFIX="Hestia "
TYPE="${HESTIA_SIM_TYPE:-iPad (A16)}"

usage() {
  cat <<'EOF_USAGE'
usage: scripts/sim.sh <command>

  up <area>     create "Hestia <area>" if missing; print its UDID
  down <area>   shut down and delete "Hestia <area>"
  list          list the Hestia simulators: UDID, state, name
  prune         delete every Hestia simulator that is shut down
                (booted ones may belong to a running agent and are kept)

Run tests on your own simulator:
  HESTIA_DESTINATION="id=$(scripts/sim.sh up <area>)" ./scripts/check.sh
EOF_USAGE
}

# Prints "<udid>\t<state>\t<name>" for each Hestia simulator.
hestia_sims() {
  xcrun simctl list devices -j |
    jq -r --arg p "$PREFIX" '.devices[][] | select(.name | startswith($p))
      | [.udid, .state, .name] | @tsv'
}

udid_for() {
  hestia_sims | awk -F '\t' -v n="$PREFIX$1" '$3 == n { print $1; exit }'
}

need_area() {
  if [ -z "${1:-}" ]; then
    usage >&2
    exit 2
  fi
}

delete_sim() {
  xcrun simctl shutdown "$1" >/dev/null 2>&1 || true
  xcrun simctl delete "$1"
}

case "${1:-}" in
up)
  need_area "${2:-}"
  udid="$(udid_for "$2")"
  if [ -z "$udid" ]; then
    udid="$(xcrun simctl create "$PREFIX$2" "$TYPE")"
  fi
  echo "$udid"
  ;;
down)
  need_area "${2:-}"
  udid="$(udid_for "$2")"
  if [ -n "$udid" ]; then
    delete_sim "$udid"
    echo "deleted $PREFIX$2" >&2
  fi
  ;;
list)
  hestia_sims
  ;;
prune)
  hestia_sims | while IFS="$(printf '\t')" read -r udid state name; do
    if [ "$state" = "Shutdown" ]; then
      xcrun simctl delete "$udid"
      echo "deleted $name" >&2
    else
      echo "kept $name ($state)" >&2
    fi
  done
  ;;
-h | --help | help)
  usage
  ;;
*)
  usage >&2
  exit 2
  ;;
esac
