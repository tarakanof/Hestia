#!/bin/bash
# Lists code that would ignore the language chosen in Settings (#85): text or
# formats that take the process's locale (Hestia/App/AppLanguage.swift). Prints
# nothing when there is none; exits 1 otherwise. See docs/localization.md.
set -euo pipefail
cd "$(dirname "$0")/.."

# String(localized:) needs `bundle: .app`; dates need `.appDateTime`.
found=$(grep -rnE --include='*.swift' --exclude=AppLanguage.swift \
  'String\(localized:|NSLocalizedString|\.dateTime\b|locale: (Locale)?\.(autoupdatingCurrent|current)\b|Locale\.(autoupdatingCurrent|current)\b|locale: Locale = \.(autoupdatingCurrent|current)\b|\.formatted\(\)|\.formatted\((date:|\.number|\.percent|\.units)' \
  Hestia | grep -vE 'bundle: \.app|locale\(\.app\)' || true)

[ -z "$found" ] && exit 0
echo "These ignore the language chosen in Settings:" >&2
printf '%s\n' "$found"
exit 1
