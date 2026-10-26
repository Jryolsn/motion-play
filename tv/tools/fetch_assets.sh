#!/usr/bin/env bash
# Downloads the avatar (not stored in git). Run from anywhere.
set -euo pipefail

# Quaternius Universal Animation Library (Standard), CC0: mannequin with a Rigify skeleton
AVATAR_URL=https://opengameart.org/sites/default/files/universal_animation_librarystandard.zip
AVATAR_FILE=Godot/AnimationLibrary_Godot_Standard.glb

cd "$(dirname "$0")/.."
if [ -f avatars/avatar.glb ]; then
  exit 0
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/avatar.zip" "$AVATAR_URL"
unzip -q "$tmp/avatar.zip" -d "$tmp/avatar"
mkdir -p avatars
find "$tmp/avatar" -path "*/$AVATAR_FILE" -print -quit | xargs -I{} cp {} avatars/avatar.glb
test -f avatars/avatar.glb
