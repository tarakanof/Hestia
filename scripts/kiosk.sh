#!/bin/bash
# One-time and maintenance setup of the wall iPad as a kiosk, from the Mac over
# USB with Apple Configurator's cfgutil: erase + supervise, Wi-Fi, Single App
# Mode. Status: first tried 2026-12-08, see issue #11: Single App Mode did not
# relaunch Hestia after a reinstall or a restart. Bash 3.2 compatible.
#
# The supervision identity (certificate + key) lives outside the repo, in
# $HESTIA_SUPERVISION_DIR (default ~/Library/Application Support/Hestia/supervision).
# Losing it means erasing the iPad again to change its profiles silently.
set -euo pipefail
cd "$(dirname "$0")/.."

CFG="${CFGUTIL:-/Applications/Apple Configurator.app/Contents/MacOS/cfgutil}"
SUP="${HESTIA_SUPERVISION_DIR:-$HOME/Library/Application Support/Hestia/supervision}"
OUT="${HESTIA_DEVICE_OUT:-.device}" # git-ignored
LANGUAGE="${HESTIA_LANGUAGE:-en}"
LOCALE="${HESTIA_LOCALE:-en_GB}" # 24-hour clock, °C, week starts Monday

usage() {
  cat <<'EOF'
usage: scripts/kiosk.sh <command>

  identity              create the supervision identity (once per Mac)
  supervise --erase     ERASE the attached iPad, then supervise it and skip
                        Setup Assistant (needs Find My iPad off)
  wifi <ssid> [password-file]
                        install a Wi-Fi profile; asks for the password (or
                        reads it from the file) and never prints it
  lock                  Single App Mode: the iPad runs only Hestia
  unlock                remove Single App Mode (maintenance)
  restart               restart the iPad
  status                supervised, activation, installed profiles
EOF
}

die() { echo "kiosk.sh: $*" >&2; exit 1; }

need_identity() {
  [ -f "$SUP/identity.der" ] && [ -f "$SUP/key.der" ] \
    || die "no supervision identity in $SUP (run: scripts/kiosk.sh identity)"
}

# cfgutil authenticated as the supervising host: profile changes need no tap.
cfg() {
  need_identity
  "$CFG" -C "$SUP/identity.der" -K "$SUP/key.der" "$@"
}

bundle_id() {
  local prefix
  prefix="$(sed -n 's/^[[:space:]]*HESTIA_BUNDLE_ID_PREFIX[[:space:]]*=[[:space:]]*\([^[:space:]]*\).*/\1/p' \
    Config/Local.xcconfig Config/Base.xcconfig 2>/dev/null | head -1 || true)"
  [ -n "$prefix" ] || die "HESTIA_BUNDLE_ID_PREFIX not found in Config/"
  echo "$prefix.hestia"
}

# erase must never pick the wrong device, or several of them.
need_one_device() {
  command -v jq >/dev/null || die "needs jq"
  local n
  n="$({ "$CFG" --format JSON list || true; } | jq '.Output | del(.Errors) | length')"
  [ "$n" = 1 ] || die "connect exactly one device by USB (found ${n:-none})"
}

new_uuid() { uuidgen; }

xml_escape() {
  sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g' -e "s/'/\&apos;/g"
}

cmd_identity() {
  if [ -f "$SUP/identity.der" ]; then
    echo "Supervision identity already exists in $SUP" >&2
    return 0
  fi
  mkdir -p "$SUP"
  chmod 700 "$SUP"
  (
    cd "$SUP"
    umask 077
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 \
      -subj "/CN=Hestia Supervision/O=Hestia" -keyout key.pem -out cert.pem 2>/dev/null
    /usr/bin/openssl x509 -in cert.pem -outform DER -out identity.der
    /usr/bin/openssl rsa -in key.pem -outform DER -out key.der 2>/dev/null
  )
  echo "Created $SUP (keep it; back it up with your other secrets)" >&2
}

cmd_supervise() {
  [ "${1:-}" = "--erase" ] || die "supervise erases the iPad; pass --erase to confirm"
  need_identity
  need_one_device
  echo "Erasing the iPad…" >&2
  "$CFG" erase
  echo "Waiting for the iPad to come back (several minutes)…" >&2
  "$CFG" --timeout 900 --progress prepare --supervised --name "Hestia" \
    --host-cert "$SUP/identity.der" --skip-all \
    --language "$LANGUAGE" --locale "$LOCALE"
  cmd_status
}

cmd_wifi() {
  local ssid="${1:?wifi needs <ssid>}" pwfile="${2:-}" password=""
  if [ -n "$pwfile" ]; then
    [ -f "$pwfile" ] || die "no password file at $pwfile"
    password="$(cat "$pwfile")"
  else
    IFS= read -rsp "Wi-Fi password: " password || die "no password"
    echo >&2
  fi
  [ -n "$password" ] || die "the password is empty"
  need_identity # before the password is written to the profile
  mkdir -p "$OUT"
  local id
  profile="$OUT/wifi.mobileconfig" # global: the exit trap reads it
  id="$(bundle_id)"
  # The profile holds the password: remove it however this ends.
  trap 'rm -f "$profile"' EXIT
  trap 'exit 130' INT TERM HUP
  (
    umask 077
    cat >"$profile" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>PayloadContent</key><array><dict>
    <key>PayloadType</key><string>com.apple.wifi.managed</string>
    <key>PayloadIdentifier</key><string>$id.wifi.payload</string>
    <key>PayloadUUID</key><string>$(new_uuid)</string>
    <key>PayloadVersion</key><integer>1</integer>
    <key>SSID_STR</key><string>$(printf '%s' "$ssid" | xml_escape)</string>
    <key>EncryptionType</key><string>Any</string>
    <key>Password</key><string>$(printf '%s' "$password" | xml_escape | tr -d '\n')</string>
    <key>AutoJoin</key><true/>
  </dict></array>
  <key>PayloadDisplayName</key><string>Hestia Wi-Fi</string>
  <key>PayloadIdentifier</key><string>$id.wifi</string>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadUUID</key><string>$(new_uuid)</string>
  <key>PayloadVersion</key><integer>1</integer>
</dict></plist>
EOF
  )
  cfg install-profile "$profile" || die "installing the Wi-Fi profile failed"
}

cmd_lock() {
  mkdir -p "$OUT"
  local profile="$OUT/applock.mobileconfig" id
  id="$(bundle_id)"
  cat >"$profile" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>PayloadContent</key><array><dict>
    <key>PayloadType</key><string>com.apple.app.lock</string>
    <key>PayloadIdentifier</key><string>$id.applock.payload</string>
    <key>PayloadUUID</key><string>$(new_uuid)</string>
    <key>PayloadVersion</key><integer>1</integer>
    <key>App</key><dict>
      <key>Identifier</key><string>$id</string>
      <key>Options</key><dict><key>DisableAutoLock</key><true/></dict>
    </dict>
  </dict></array>
  <key>PayloadDisplayName</key><string>Hestia Single App Mode</string>
  <key>PayloadIdentifier</key><string>$id.applock</string>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadUUID</key><string>$(new_uuid)</string>
  <key>PayloadVersion</key><integer>1</integer>
</dict></plist>
EOF
  cfg install-profile "$profile"
}

cmd_unlock() {
  cfg remove-profile "$(bundle_id).applock"
}

cmd_restart() {
  cfg restart
}

cmd_status() {
  # cfgutil get exits 1 on a supervised iPad even when it answers.
  { "$CFG" --format JSON get isSupervised activationState passcodeProtected || true; } \
    | jq '.Output | del(.Errors)'
}

case "${1:-}" in
  identity) shift; cmd_identity ;;
  supervise) shift; cmd_supervise "$@" ;;
  wifi) shift; cmd_wifi "$@" ;;
  lock) shift; cmd_lock ;;
  unlock) shift; cmd_unlock ;;
  restart) shift; cmd_restart ;;
  status) shift; cmd_status ;;
  -h | --help | help | "") usage ;;
  *) usage >&2; exit 2 ;;
esac
