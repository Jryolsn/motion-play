#!/usr/bin/env bash
# Phone side of the fast test loop over (wireless) adb, run on the computer.
#   phone/tools/dev.sh watch    start the app; every 10 s save build/phone.log (app log) and
#                               build/phone.png (screen); install build/dev.apk when it changes
#   phone/tools/dev.sh install [apk]   install a debug APK (keeps app data) and start it
# Debug builds are com.motionplay.phone.dev, next to the published app.
# The phone address is PHONE=<ip:port> (wireless debugging), saved in build/phone_ip.
set -euo pipefail
cd "$(dirname "$0")/.."
PKG=com.motionplay.phone.dev
mkdir -p build

phone=${PHONE:-$(cat build/phone_ip 2>/dev/null || true)}
a() { adb -s "$phone" "$@"; }

is_tv() { [[ $(adb -s "$1" shell getprop ro.build.characteristics 2>/dev/null) == *tv* ]]; }

connect() {
  [ -n "$phone" ] && [ "$(a get-state 2>/dev/null)" = device ] && return 0
  if [ -n "$phone" ]; then adb connect "$phone" >/dev/null 2>&1 || true; fi
  if [ -z "$phone" ] || [ "$(a get-state 2>/dev/null)" != device ]; then
    # The port changes when wireless debugging is toggled; mDNS finds the new one.
    # A TV with wireless debugging is announced the same way, so skip TVs.
    local addr found=()
    for addr in $(adb mdns services 2>/dev/null | awk '/_adb-tls-connect/ {print $NF}' | sort -u); do
      adb connect "$addr" >/dev/null 2>&1 || continue
      [ "$(adb -s "$addr" get-state 2>/dev/null)" = device ] || continue
      is_tv "$addr" || found+=("$addr")
    done
    if [ ${#found[@]} -eq 0 ]; then return 1; fi
    if [ ${#found[@]} -gt 1 ]; then
      echo "Several phones found (${found[*]}), set PHONE=<ip:port>" >&2
      return 1
    fi
    phone=${found[0]}
  fi
  [ "$(a get-state 2>/dev/null)" = device ] && echo "$phone" > build/phone_ip
}

start() { a shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }

in_front() {
  local resumed
  resumed=$(a shell dumpsys activity activities 2>/dev/null | grep -E 'ResumedActivity' || true)
  [[ $resumed == *"$PKG/"* ]]
}

snapshot() {
  local pid
  pid=$(a shell pidof $PKG 2>/dev/null | tr -d '\r' || true)
  if [ -z "$pid" ]; then
    echo "$(date +%T) app not running, starting it" >&2
    start; return
  fi
  a logcat -d -t 400 --pid="$pid" > build/phone.log.tmp 2>/dev/null && mv build/phone.log.tmp build/phone.log
  # Only our own screen: never save another app that is in front.
  if in_front; then
    a exec-out screencap -p > build/phone.png.tmp 2>/dev/null && mv build/phone.png.tmp build/phone.png
  fi
  date +%T > build/phone_seen
}

install() {
  local apk=${1:-build/dev.apk} out
  connect || { echo "phone not reachable" >&2; return 1; }
  if ! out=$(a install -r -d "$apk" 2>&1); then
    echo "$out" >&2
    return 1
  fi
  start || return 1
  echo "$(date +%T) installed $apk"
}

if stat -c %Y . >/dev/null 2>&1; then mtime() { stat -c %Y "$1" 2>/dev/null || echo 0; }
else mtime() { stat -f %m "$1" 2>/dev/null || echo 0; }; fi

case ${1:-} in
  install) install "${2:-}" ;;
  watch)
    connect || echo "phone not reachable yet, retrying" >&2
    start || true
    last_apk=$(mtime build/dev.apk)
    while true; do
      if connect; then
        m=$(mtime build/dev.apk)
        if [ "$m" != "$last_apk" ]; then
          sleep 2; m=$(mtime build/dev.apk)
          # A refused APK (e.g. signature mismatch) waits for a new file.
          if install; then last_apk=$m
          elif connect; then last_apk=$m; echo "$(date +%T) APK refused, waiting for a new build" >&2; fi
        fi
        snapshot || true
      else
        echo "$(date +%T) phone not reachable" >&2
      fi
      sleep 10
    done ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
