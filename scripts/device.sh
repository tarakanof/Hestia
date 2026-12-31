#!/bin/bash
# Device loop for the wall iPad without Xcode debugging (Xcode 27 can't debug
# iPadOS 16). Uses Apple Configurator's cfgutil and macOS's log tool, and
# pymobiledevice3 (optional) for screenshots and launching.
# See docs/testing/device-testing.md. Bash 3.2 compatible.
set -euo pipefail
cd "$(dirname "$0")/.."

CFG="${CFGUTIL:-/Applications/Apple Configurator.app/Contents/MacOS/cfgutil}"
OUT="${HESTIA_DEVICE_OUT:-.device}" # git-ignored
IPA="$OUT/export/Hestia.ipa"
# uv's tool folder isn't on every agent's PATH.
PMD="${PYMOBILEDEVICE3:-$(command -v pymobiledevice3 || echo "$HOME/.local/bin/pymobiledevice3")}"

usage() {
  cat <<'EOF'
usage: scripts/device.sh <command>

  build                      archive and export an ad hoc IPA (the iPad needs
                             Developer Mode on; see device-testing.md)
  install [ipa]              install the IPA on the attached iPad; leaves
                             Hestia closed (start it with launch)
  run                        build, install, then launch (without
                             pymobiledevice3, someone taps the icon)
  launch                     start Hestia, stopping a running copy first
  screenshot [file]          save the iPad's screen as a PNG and print its path
                             (default: .device/screens/<time>.png)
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

need_pmd() {
  [ -x "$PMD" ] || die "pymobiledevice3 not found" \
    "(run: uv tool install --managed-python pymobiledevice3)"
}

# The attached iPad. pymobiledevice3 also sees other people's iPads over Wi-Fi,
# so every call to it names this one.
udid() {
  command -v jq >/dev/null || die "needs jq"
  local ids
  # cfgutil get exits 1 on a supervised iPad even when it answers.
  ids="$({ "$CFG" --format JSON get UDID || true; } \
    | jq -r '.Output | to_entries[] | select(.key != "Errors") | .value.UDID' || true)"
  [ -n "$ids" ] || die "no iPad attached"
  [ "$(echo "$ids" | wc -l)" -eq 1 ] || die "more than one device attached; unplug the others"
  echo "$ids"
}

bundle_id() {
  local prefix
  prefix="$(sed -n 's/^[[:space:]]*HESTIA_BUNDLE_ID_PREFIX[[:space:]]*=[[:space:]]*\([^[:space:]]*\).*/\1/p' \
    Config/Local.xcconfig Config/Base.xcconfig 2>/dev/null | head -1 || true)"
  [ -n "$prefix" ] || die "HESTIA_BUNDLE_ID_PREFIX not found in Config/"
  echo "$prefix.hestia"
}

# Apple's developer disk image, which launching and screenshots need. The iPad
# drops it on every restart; loading it again when it is there does nothing.
mount_image() {
  "$PMD" mounter auto-mount --udid "$1" >&2 || die "couldn't load the developer disk image"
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

# Where the iPad keeps the installed app; every install moves it. Empty when
# Hestia isn't installed; fails when the iPad doesn't answer.
app_path() {
  "$PMD" apps query --udid "$1" "$2" 2>/dev/null | jq -r '.[].Path'
}

# The iPad holds an install back for as long as the old copy runs, though cfgutil
# has reported it done: stop Hestia, then wait for the new copy. Needs the
# developer disk image when there was an old copy.
finish_install() {
  local id="$1" app="$2" old="$3" pid=0 now end
  [ -z "$old" ] || pid="$("$PMD" developer dvt process-id-for-bundle-id --udid "$id" "$app" | tail -1)" \
    || die "couldn't look for the old copy; swipe Hestia away to finish the install"
  if [ "$pid" != 0 ]; then
    "$PMD" developer dvt kill --udid "$id" "$pid" >&2 \
      || die "couldn't stop the old copy; swipe Hestia away to finish the install"
  fi
  end=$((SECONDS + 30))
  while [ "$SECONDS" -lt "$end" ]; do
    now="$(app_path "$id" "$app")" || now=""
    [ -z "$now" ] || [ "$now" = "$old" ] || return 0
    sleep 1
  done
  die "the iPad still has the old copy; install again"
}

cmd_install() {
  need_cfgutil
  local ipa="${1:-$IPA}"
  [ -f "$ipa" ] || die "no IPA at $ipa (run: scripts/device.sh build)"
  local id="" app="" old=""
  if [ -x "$PMD" ]; then
    id="$(udid)" || exit 1
    app="$(bundle_id)" || exit 1
    # An unknown old copy would pass for the new one later.
    old="$(app_path "$id" "$app")" || die "the iPad doesn't say which copy it has; try again"
    # Before the install, so a failure leaves nothing half done. A first install
    # has nothing to stop, and may come before Developer Mode is on.
    [ -z "$old" ] || mount_image "$id"
  fi
  "$CFG" install-app "$ipa"
  [ -z "$id" ] || finish_install "$id" "$app" "$old"
  if [ -n "$id" ]; then
    echo "Installed." >&2
  else
    echo "Installed. Someone swipes Hestia away if it is open, waits ten" \
      "seconds and taps its icon." >&2
  fi
}

cmd_launch() {
  need_cfgutil
  need_pmd
  local id app
  id="$(udid)" || exit 1
  app="$(bundle_id)" || exit 1
  mount_image "$id"
  "$PMD" developer dvt launch --udid "$id" --kill-existing "$app" >&2 \
    || die "couldn't launch $app"
}

cmd_screenshot() {
  need_cfgutil
  need_pmd
  local id out
  id="$(udid)" || exit 1
  out="${1:-$OUT/screens/$(date +%Y%m%d-%H%M%S).png}"
  mkdir -p "$(dirname "$out")"
  mount_image "$id"
  "$PMD" developer dvt screenshot --udid "$id" "$out" >&2 || die "couldn't take a screenshot"
  echo "$out"
}

cmd_run() {
  cmd_build >/dev/null
  cmd_install
  # The install worked, so a launch that doesn't is a warning. The parentheses
  # keep its die from ending the script.
  (cmd_launch) || echo "Not launched: tap the Hestia icon on the iPad." >&2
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
  local last="30m"
  while [ $# -gt 0 ]; do
    case "$1" in
      --last) last="${2:?--last needs a value like 30m}"; shift ;;
      *) die "collect: unknown option $1" ;;
    esac
    shift
  done
  local id dir
  id="$(udid)" || exit 1
  dir="$OUT/collect-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$dir"
  # log collect from a device must run as root.
  if [ -n "${HESTIA_SUDO_PASSWORD_FILE:-}" ]; then
    sudo -S -p '' /usr/bin/log collect --device-udid "$id" --last "$last" \
      --output "$dir/device.logarchive" <"$HESTIA_SUDO_PASSWORD_FILE"
  else
    sudo /usr/bin/log collect --device-udid "$id" --last "$last" \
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
  run) shift; cmd_run ;;
  launch) shift; cmd_launch ;;
  screenshot) shift; cmd_screenshot "$@" ;;
  logs) shift; cmd_logs "$@" ;;
  collect) shift; cmd_collect "$@" ;;
  info) shift; cmd_info "$@" ;;
  -h | --help | help | "") usage ;;
  *) usage >&2; exit 2 ;;
esac
