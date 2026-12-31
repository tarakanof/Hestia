#!/usr/bin/env bash
set -euo pipefail

# Local aggregate check, and the only gate before a merge: the GitHub workflow
# that runs it is disabled (`gh workflow enable CI` turns it back on).
# Bash 3.2 compatible.

cd "$(dirname "$0")/.."

echo "== In-app language (scripts/l10n-app-language.sh) =="
./scripts/l10n-app-language.sh

logs=$(mktemp -d)
kit=""
# Ctrl-C or a failed app build must not leave the package's build running.
trap '[ -z "$kit" ] || kill "$kit" 2>/dev/null || true; rm -rf "$logs"' EXIT

# The package's tests build and run beside the app's build: neither needs the
# other. Don't boot the simulator meanwhile: on CI its first boot slows both
# builds more than it saves.
swift test --package-path HestiaKit >"$logs/kit.log" 2>&1 &
kit=$!

app() {
  xcodebuild "$1" \
    -project Hestia.xcodeproj \
    -scheme Hestia \
    -destination "${HESTIA_DESTINATION:-platform=iOS Simulator,name=iPad (A16),OS=latest}" \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO
}

echo "== Hestia app (xcodebuild build-for-testing) =="
app build-for-testing

echo "== HestiaKit (swift test) =="
passed=0
wait "$kit" || passed=$?
kit=""
cat "$logs/kit.log"
[ "$passed" -eq 0 ] || exit "$passed"

echo "== Hestia app (xcodebuild test-without-building) =="
app test-without-building
