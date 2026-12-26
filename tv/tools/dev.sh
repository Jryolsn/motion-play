#!/usr/bin/env bash
# Fast test loop on the TV over adb (run on the computer next to the TV).
#   tools/dev.sh install [apk]   install a dev APK (default build/dev-base.apk), keeps app data
#                                but removes a pushed dev pack, so the new APK's code runs
#   tools/dev.sh push [pck]      copy a dev pack (default build/dev.pck) to the TV and restart the app
#   tools/dev.sh watch           push/install automatically whenever build/dev.pck or build/dev-base.apk changes
#   tools/dev.sh reset           remove the dev pack (back to what the APK contains)
#   tools/dev.sh log             last Godot log lines from the TV
# The TV address is TV=<ip> (or ip:port), saved in build/tv_ip after first use.
set -euo pipefail
cd "$(dirname "$0")/.."
# Dev builds have their own package (tools/dev_build.sh --apk), next to the published app.
PKG=com.motionplay.tv.dev
mkdir -p build

tv=${TV:-$(cat build/tv_ip 2>/dev/null || true)}
if [ -z "$tv" ]; then echo "Set the TV address once: TV=192.168.x.y tools/dev.sh $*" >&2; exit 1; fi
case $tv in *:*) ;; *) tv=$tv:5555 ;; esac
echo "$tv" > build/tv_ip

a() { adb -s "$tv" "$@"; }

connect() {
  adb connect "$tv" >/dev/null || true
  if [ "$(a get-state 2>/dev/null)" != device ]; then
    echo "Can't reach the TV at $tv (adb debugging on? allow the prompt on the TV)" >&2
    return 1
  fi
}

restart() {
  a shell am force-stop $PKG
  a logcat -c || true
  a shell monkey -p $PKG -c android.intent.category.LEANBACK_LAUNCHER 1 >/dev/null 2>&1 ||
    a shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
}

save_log() {
  sleep "${1:-8}"
  a logcat -d -s godot:V > build/tv.log 2>/dev/null || true
  grep -E "dev pack|SCRIPT ERROR|Parse Error|ERROR" build/tv.log | head -20 || true
}

# Every step returns on failure: set -e is off inside functions called with || or if.
push() {
  local pck=${1:-build/dev.pck}
  connect || return 1
  a push "$pck" /data/local/tmp/motion-play-dev.pck >/dev/null || return 1
  if ! a shell run-as $PKG cp /data/local/tmp/motion-play-dev.pck files/dev.pck 2>/dev/null; then
    # adb joins its arguments, so the whole command is one quoted string.
    a exec-in "run-as $PKG sh -c 'cat > files/dev.pck'" < "$pck" || return 1
  fi
  restart || return 1
  echo "$(date +%T) pushed $(head -c 60 dev_build.txt 2>/dev/null || basename "$pck")"
  save_log
}

install() {
  local apk=${1:-build/dev-base.apk} out
  connect || return 1
  # -d: a local build may have a lower version code than the one on the TV
  if ! out=$(a install -r -d "$apk" 2>&1); then
    echo "$out" >&2
    return 1
  fi
  # The new APK has the newest code; an old pack would replace it.
  a shell run-as $PKG rm -f files/dev.pck 2>/dev/null || true
  restart || return 1
  echo "$(date +%T) installed $apk"
  save_log
}

if stat -c %Y . >/dev/null 2>&1; then mtime() { stat -c %Y "$1" 2>/dev/null || echo 0; }
else mtime() { stat -f %m "$1" 2>/dev/null || echo 0; }; fi

case ${1:-} in
  install) install "${2:-}" ;;
  push) push "${2:-}" ;;
  reset) connect; a shell run-as $PKG rm -f files/dev.pck; restart; echo "dev pack removed" ;;
  log) connect; a logcat -d -s godot:V | tail -50 ;;
  watch)
    connect || echo "TV not reachable yet, retrying" >&2
    echo "Watching build/ for new builds (Ctrl-C stops)"
    last_pck=$(mtime build/dev.pck); last_apk=$(mtime build/dev-base.apk)
    while true; do
      sleep 1
      m=$(mtime build/dev-base.apk)
      if [ "$m" != "$last_apk" ]; then
        sleep 2; m=$(mtime build/dev-base.apk)
        # Retried only while the TV is unreachable; a refused APK waits for a new file.
        if install; then last_apk=$m
        elif connect 2>/dev/null; then last_apk=$m; echo "$(date +%T) APK refused, waiting for a new build" >&2
        else sleep 5; continue; fi
      fi
      m=$(mtime build/dev.pck)
      if [ "$m" != "$last_pck" ]; then
        sleep 1; m=$(mtime build/dev.pck)
        if push; then last_pck=$m; else sleep 5; fi
      fi
    done ;;
  *) sed -n '2,9p' "$0"; exit 1 ;;
esac
