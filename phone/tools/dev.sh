#!/usr/bin/env bash
# Phone side of the fast test loop over (wireless) adb, run on the computer.
#   phone/tools/dev.sh watch    start the app; every 10 s save build/phone.log (app log) and
#                               build/phone.png (screen); install build/dev.apk when it changes
#   phone/tools/dev.sh install [apk]   install a debug APK (keeps app data) and start it
# The phone address is PHONE=<ip:port> (wireless debugging), saved in build/phone_ip.
set -euo pipefail
cd "$(dirname "$0")/.."
PKG=com.motionplay.phone
mkdir -p build

phone=${PHONE:-$(cat build/phone_ip 2>/dev/null || true)}
a() { adb -s "$phone" "$@"; }

connect() {
  [ -n "$phone" ] && [ "$(a get-state 2>/dev/null)" = device ] && return 0
  [ -n "$phone" ] && adb connect "$phone" >/dev/null 2>&1 || true
  if [ -z "$phone" ] || [ "$(a get-state 2>/dev/null)" != device ]; then
    # The port changes when wireless debugging is toggled; mDNS finds the new one.
    local found
    found=$(adb mdns services 2>/dev/null | awk '/_adb-tls-connect/ {print $NF; exit}')
    [ -n "$found" ] || return 1
    phone=$found
    adb connect "$phone" >/dev/null 2>&1 || true
  fi
  [ "$(a get-state 2>/dev/null)" = device ] && echo "$phone" > build/phone_ip
}

start() { a shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }

snapshot() {
  local pid
  pid=$(a shell pidof $PKG 2>/dev/null | tr -d '\r' || true)
  if [ -z "$pid" ]; then
    echo "$(date +%T) app not running, starting it" >&2
    start; return
  fi
  a logcat -d -t 400 --pid="$pid" > build/phone.log.tmp 2>/dev/null && mv build/phone.log.tmp build/phone.log
  a exec-out screencap -p > build/phone.png.tmp 2>/dev/null && mv build/phone.png.tmp build/phone.png
  date +%T > build/phone_seen
}

install() {
  connect || { echo "phone not reachable" >&2; return 1; }
  a install -r -d "${1:-build/dev.apk}"
  start
  echo "$(date +%T) installed ${1:-build/dev.apk}"
}

mtime() { stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null || echo 0; }

case ${1:-} in
  install) install "${2:-}" ;;
  watch)
    connect || echo "phone not reachable yet, retrying" >&2
    start || true
    last_apk=$(mtime build/dev.apk)
    while true; do
      if connect; then
        m=$(mtime build/dev.apk)
        if [ "$m" != "$last_apk" ]; then sleep 2; last_apk=$(mtime build/dev.apk); install || true; fi
        snapshot || true
      else
        echo "$(date +%T) phone not reachable" >&2
      fi
      sleep 10
    done ;;
  *) sed -n '2,7p' "$0"; exit 1 ;;
esac
