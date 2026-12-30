#!/usr/bin/env bash
set -euo pipefail

# Local aggregate check. CI runs the same script on a macOS runner.
# Bash 3.2 compatible.

cd "$(dirname "$0")/.."

echo "== In-app language (scripts/l10n-app-language.sh) =="
./scripts/l10n-app-language.sh

project=$(find . -maxdepth 1 -name '*.xcodeproj' | head -n 1)
logs=$(mktemp -d)
kit=""
# Ctrl-C or a failed app build must not leave the package's build running.
trap '[ -z "$kit" ] || kill "$kit" 2>/dev/null || true; rm -rf "$logs"' EXIT

# The package's tests build and run beside the app's build: neither needs the
# other. Don't boot the simulator meanwhile: on CI its first boot slows both
# builds more than it saves.
if [ -f HestiaKit/Package.swift ]; then
  swift test --package-path HestiaKit >"$logs/kit.log" 2>&1 &
  kit=$!
fi

app() {
  xcodebuild "$1" \
    -project "$project" \
    -scheme "${HESTIA_SCHEME:-Hestia}" \
    -destination "${HESTIA_DESTINATION:-platform=iOS Simulator,name=iPad (A16),OS=latest}" \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO
}

if [ -n "$project" ]; then
  echo "== Hestia app (xcodebuild build-for-testing) =="
  app build-for-testing
fi

if [ -n "$kit" ]; then
  echo "== HestiaKit (swift test) =="
  passed=0
  wait "$kit" || passed=$?
  kit=""
  cat "$logs/kit.log"
  [ "$passed" -eq 0 ] || exit "$passed"
fi

if [ -z "$project" ]; then
  echo "No Xcode project yet; nothing more to build."
  exit 0
fi

echo "== Hestia app (xcodebuild test-without-building) =="
app test-without-building
