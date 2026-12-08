#!/bin/bash
# Device loop for the wall iPad without Xcode debugging (Xcode 27 can't debug
# iPadOS 16). Uses Apple Configurator's cfgutil and macOS's log tool.
# See docs/testing/device-testing.md. Bash 3.2 compatible.
set -euo pipefail
cd "$(dirname "$0")/.."

CFG="${CFGUTIL:-/Applications/Apple Configurator.app/Contents/MacOS/cfgutil}"
OUT="${HESTIA_DEVICE_OUT:-.device}" # git-ignored
IPA="$OUT/export/Hestia.ipa"

usage() {
  cat <<'EOF'
usage: scripts/device.sh <command>

  build                      archive and export an ad hoc IPA (the iPad needs
                             Developer Mode on; see device-testing.md)
  install [ipa]              install the IPA on the attached iPad
  run                        build, then install
  logs [--system|--all] [--out FILE]
                             stream the iPad's log to the terminal and FILE;
                             no password; Ctrl-C stops. Default: Hestia's own
                             messages plus terminations, memory kills, crashes.
                             --system: every line naming Hestia. --all: all.
  collect [--last 30m]       pull the iPad's stored log archive and extract the
                             Hestia lines (needs sudo; set
                             HESTIA_SUDO_PASSWORD_FILE to pipe the password)
  info                       iPadOS version, battery, supervision
EOF
}

die() { echo "device.sh: $*" >&2; exit 1; }

need_cfgutil() {
  [ -x "$CFG" ] || die "cfgutil not found at $CFG (install Apple Configurator)"
}

team() {
  sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*\([A-Z0-9]*\).*/\1/p' \
    Config/Local.xcconfig 2>/dev/null | head -1
}

cmd_build() {
  local t
  t="$(team || true)"
  [ -n "$t" ] || die "set DEVELOPMENT_TEAM in Config/Local.xcconfig"
  mkdir -p "$OUT"
  rm -rf "$OUT/Hestia.xcarchive" "$OUT/export"
  cat >"$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>release-testing</string>
<key>teamID</key><string>$t</string>
<key>signingStyle</key><string>automatic</string>
</dict></plist>
EOF
  echo "Archiving (log: $OUT/build.log)…" >&2
  if ! xcodebuild archive -project Hestia.xcodeproj -scheme Hestia \
      -destination generic/platform=iOS -archivePath "$OUT/Hestia.xcarchive" \
      -allowProvisioningUpdates >"$OUT/build.log" 2>&1; then
    tail -30 "$OUT/build.log" >&2
    die "archive failed"
  fi
  if ! xcodebuild -exportArchive -archivePath "$OUT/Hestia.xcarchive" \
      -exportPath "$OUT/export" -exportOptionsPlist "$OUT/ExportOptions.plist" \
      -allowProvisioningUpdates >>"$OUT/build.log" 2>&1; then
    tail -30 "$OUT/build.log" >&2
    die "export failed (is the iPad registered in the developer account?)"
  fi
  echo "$IPA"
}

cmd_install() {
  need_cfgutil
  local ipa="${1:-$IPA}"
  [ -f "$ipa" ] || die "no IPA at $ipa (run: scripts/device.sh build)"
  "$CFG" install-app "$ipa"
  echo "Installed. iPadOS stops the old copy; someone taps the Hestia icon" \
    "to start it." >&2
}

# Hestia's own messages, plus the system's lines about it ending: termination,
# memory (jetsam) kills and crash reports.
APP_LINES=' hestia\[[0-9]+\] |(terminating with context|termination reported|reportcrash|osanalyticshelper|jetsam|memorystatus).*hestia'

cmd_logs() {
  need_cfgutil
  local level=app out=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --system) level=system ;;
      --all) level=all ;;
      --out) out="${2:?--out needs a file}"; shift ;;
      *) die "logs: unknown option $1" ;;
    esac
    shift
  done
  [ -n "$out" ] || out="$OUT/logs/$(date +%Y%m%d-%H%M%S).log"
  mkdir -p "$(dirname "$out")"
  echo "Streaming the iPad log ($level) to $out (Ctrl-C to stop)…" >&2
  # cfgutil only flushes line by line on a terminal, so give it a pseudo-terminal.
  script -q /dev/null "$CFG" syslog </dev/null | LC_ALL=C sed -l 's/\r$//' | {
    case "$level" in
      app) grep -iE --line-buffered "$APP_LINES" ;;
      # every line naming Hestia; wifid names the foreground app every 5 s
      system) grep -i --line-buffered 'hestia' | grep -v --line-buffered 'wifid' ;;
      all) cat ;;
    esac
  } | tee -a "$out"
}

cmd_collect() {
  need_cfgutil
  command -v jq >/dev/null || die "needs jq"
  local last="30m"
  while [ $# -gt 0 ]; do
    case "$1" in
      --last) last="${2:?--last needs a value like 30m}"; shift ;;
      *) die "collect: unknown option $1" ;;
    esac
    shift
  done
  local udid dir
  udid="$({ "$CFG" --format JSON get UDID || true; } \
    | jq -r '.Output | to_entries[] | select(.key != "Errors") | .value.UDID' | head -1 || true)"
  [ -n "$udid" ] || die "no iPad attached"
  dir="$OUT/collect-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$dir"
  # log collect from a device must run as root.
  if [ -n "${HESTIA_SUDO_PASSWORD_FILE:-}" ]; then
    sudo -S -p '' /usr/bin/log collect --device-udid "$udid" --last "$last" \
      --output "$dir/device.logarchive" <"$HESTIA_SUDO_PASSWORD_FILE"
  else
    sudo /usr/bin/log collect --device-udid "$udid" --last "$last" \
      --output "$dir/device.logarchive"
  fi
  /usr/bin/log show --archive "$dir/device.logarchive" --info --debug --style compact \
    --predicate 'subsystem ENDSWITH ".hestia" OR process == "Hestia" OR eventMessage CONTAINS[c] ".hestia"' \
    >"$dir/hestia.log"
  echo "$dir/hestia.log ($(wc -l <"$dir/hestia.log" | tr -d ' ') lines; full archive: $dir/device.logarchive)"
}

cmd_info() {
  need_cfgutil
  # cfgutil get exits 1 on a supervised iPad even when it answers.
  { "$CFG" --format JSON get name firmwareVersion batteryCurrentCapacity batteryIsCharging isSupervised || true; } \
    | jq '.Output | del(.Errors)'
}

case "${1:-}" in
  build) shift; cmd_build "$@" ;;
  install) shift; cmd_install "$@" ;;
  run) shift; cmd_build >/dev/null && cmd_install ;;
  logs) shift; cmd_logs "$@" ;;
  collect) shift; cmd_collect "$@" ;;
  info) shift; cmd_info "$@" ;;
  -h | --help | help | "") usage ;;
  *) usage >&2; exit 2 ;;
esac
