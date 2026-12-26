#!/usr/bin/env bash
# Downloads the avatar (not stored in git). Run from anywhere.
set -euo pipefail

# Quaternius Universal Animation Library (Standard), CC0: mannequin with a Rigify skeleton
AVATAR_URL=https://opengameart.org/sites/default/files/universal_animation_librarystandard.zip
AVATAR_SHA256=18ff1a7215f4852b320203e8aaf02a1578b5c8eef9027fbaedfcedc7b85a3ac2
AVATAR_FILE=Godot/AnimationLibrary_Godot_Standard.glb

cd "$(dirname "$0")/.."
if [ -f avatars/avatar.glb ]; then
  exit 0
fi
sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 -o "$tmp/avatar.zip" "$AVATAR_URL"
actual=$(sha256 "$tmp/avatar.zip")
if [ "$actual" != "$AVATAR_SHA256" ]; then
  echo "Avatar download: expected SHA-256 $AVATAR_SHA256, got $actual" >&2
  exit 1
fi
unzip -q "$tmp/avatar.zip" -d "$tmp/avatar"
mkdir -p avatars
glb=$(find "$tmp/avatar" -path "*/$AVATAR_FILE" -print -quit)
[ -n "$glb" ] && cp "$glb" avatars/avatar.glb
test -f avatars/avatar.glb
