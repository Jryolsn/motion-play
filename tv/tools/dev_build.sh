#!/usr/bin/env bash
# Builds a dev pack (build/dev.pck) for tools/dev.sh, or with --apk a debug APK
# (feature "dev") that loads it (build/dev-base.apk). Needs Godot 4.7.2 with Android templates
# (see .github/workflows/tv.yml). Usage: tools/dev_build.sh [--apk] [note]
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
apk=false
if [ "${1:-}" = --apk ]; then apk=true; shift; fi
mkdir -p build
echo "$(date "+%m-%d %H:%M") ${1:-}" > dev_build.txt
if $apk; then
  : "${GODOT_ANDROID_KEYSTORE_DEBUG_PATH:=$PWD/../phone/app/debug.keystore}"
  export GODOT_ANDROID_KEYSTORE_DEBUG_PATH GODOT_ANDROID_KEYSTORE_DEBUG_USER=androiddebugkey \
    GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=android
  # Only APKs with the "dev" feature load the pack. Own package and name, so the dev build
  # installs next to the published (release-signed) app.
  cp export_presets.cfg build/export_presets.cfg.bak
  trap 'mv build/export_presets.cfg.bak export_presets.cfg' EXIT
  sed -i.tmp -e 's/^custom_features=""/custom_features="dev"/' \
    -e 's/^version\/name=.*/version\/name="dev"/' \
    -e 's/^package\/unique_name=.*/package\/unique_name="com.motionplay.tv.dev"/' \
    -e 's/^package\/name=.*/package\/name="Motion Play TV dev"/' export_presets.cfg && rm -f export_presets.cfg.tmp
  rm -f build/dev-base.apk
  "$GODOT" --headless --path . --export-debug "Android TV" build/dev-base.apk
  test -f build/dev-base.apk
else
  rm -f build/dev.pck
  "$GODOT" --headless --path . --export-pack "Android TV" build/dev.pck
  test -f build/dev.pck
fi
