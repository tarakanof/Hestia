#!/bin/bash
# Lists Hestia strings that have no Russian translation yet.
# Extracts every string from the code (xcodebuild -exportLocalizations, no
# simulator needed) and prints the English text of each one whose Russian
# target is missing or not marked translated. Prints nothing when all are done;
# exits 1 when something is missing. See docs/localization.md.
set -euo pipefail
cd "$(dirname "$0")/.."

out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

xcodebuild -exportLocalizations -project Hestia.xcodeproj -localizationPath "$out" \
  -exportLanguage ru -sdk iphonesimulator >"$out/export.log" 2>&1 || {
  cat "$out/export.log"; exit 2; }

python3 -I - "$out/ru.xcloc/Localized Contents/ru.xliff" <<'PY'
import sys, xml.etree.ElementTree as ET
ns = {"x": "urn:oasis:names:tc:xliff:document:1.2"}
missing = []
for unit in ET.parse(sys.argv[1]).getroot().iterfind(".//x:trans-unit", ns):
    if unit.get("translate") == "no":
        continue
    target = unit.find("x:target", ns)
    if target is None or target.get("state") not in ("translated", "final", "signed-off"):
        missing.append(unit.find("x:source", ns).text or unit.get("id"))
for text in missing:
    print(text)
sys.exit(1 if missing else 0)
PY
