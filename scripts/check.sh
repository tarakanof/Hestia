#!/usr/bin/env bash
set -euo pipefail

# Local aggregate check. CI runs the same script on a macOS runner.

cd "$(dirname "$0")/.."

echo "== In-app language (scripts/l10n-app-language.sh) =="
./scripts/l10n-app-language.sh

if [ -f HestiaKit/Package.swift ]; then
  echo "== HestiaKit (swift test) =="
  swift test --package-path HestiaKit
fi

project=$(find . -maxdepth 1 -name '*.xcodeproj' | head -n 1)
if [ -z "$project" ]; then
  echo "No Xcode project yet; nothing more to build."
  exit 0
fi

echo "== Hestia app (xcodebuild test) =="
xcodebuild test \
  -project "$project" \
  -scheme "${HESTIA_SCHEME:-Hestia}" \
  -destination "${HESTIA_DESTINATION:-platform=iOS Simulator,name=iPad (A16),OS=latest}" \
  CODE_SIGNING_ALLOWED=NO
