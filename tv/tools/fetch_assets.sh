#!/usr/bin/env bash
# Downloads the VRM addon and the avatar (not stored in git). Run from anywhere.
set -euo pipefail

# godot-vrm (MIT), Asset Library release 2.1.0
GODOT_VRM_REF=7a743c81571592e4d08b3f9995427dada787106b
# VRoid Studio sample avatar, released by VRoid under CC0
AVATAR_URL=https://opengameart.org/sites/default/files/avatarsample_f.zip

cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if [ ! -f addons/vrm/plugin.cfg ]; then
  curl -fsSL -o "$tmp/vrm.zip" "https://github.com/V-Sekai/godot-vrm/archive/$GODOT_VRM_REF.zip"
  unzip -q "$tmp/vrm.zip" -d "$tmp/vrm"
  mkdir -p addons
  cp -r "$tmp"/vrm/*/addons/vrm "$tmp"/vrm/*/addons/Godot-MToon-Shader addons/
fi

if [ ! -f avatars/avatar.vrm ]; then
  curl -fsSL -o "$tmp/avatar.zip" "$AVATAR_URL"
  unzip -q "$tmp/avatar.zip" -d "$tmp/avatar"
  mkdir -p avatars
  find "$tmp/avatar" -iname '*.vrm' -print -quit | xargs -I{} cp {} avatars/avatar.vrm
  test -f avatars/avatar.vrm
fi
