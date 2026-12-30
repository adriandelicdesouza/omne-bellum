#!/usr/bin/env bash
# Builds the sound lab for Windows: tools/build_lab.sh <output folder>
# Needs GODOT_BIN and the matching export templates. Works on a copy of HEAD, with the lab as the first screen.
set -euo pipefail

mkdir -p "$1"
OUT="$(cd "$1" && pwd)"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-godot}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git -C "$REPO_ROOT" archive --prefix=src/ HEAD | tar -x -C "$WORK"
SRC="$WORK/src"
rm -rf "$SRC/addons/zylann.voxel"
sed -i 's|^run/main_scene=.*|run/main_scene="res://scenes/sound_lab.tscn"|; s|^config/name=.*|config/name="Omne Bellum Sound Lab"|' "$SRC/project.godot"
sed -i 's|, scripts/ui/sound_lab.gd\*, scenes/sound_lab.tscn||' "$SRC/export_presets.cfg"
timeout 300 "$GODOT_BIN" --headless --import --path "$SRC"

for ARCH in x86_64 arm64; do
  sed -i "s|^binary_format/architecture=.*|binary_format/architecture=\"$ARCH\"|" "$SRC/export_presets.cfg"
  BUILD="$WORK/$ARCH/OmneBellumSoundLab"
  mkdir -p "$BUILD"
  timeout 300 "$GODOT_BIN" --headless --path "$SRC" --export-release Windows "$BUILD/SoundLab.exe"
  test -s "$BUILD/SoundLab.exe"
  test -s "$BUILD/SoundLab.pck"
  cp "$SRC/THIRD-PARTY-NOTICES.md" "$BUILD/"
  rm -f "$OUT/SoundLab-windows-$ARCH.zip"
  (cd "$WORK/$ARCH" && zip -qr "$OUT/SoundLab-windows-$ARCH.zip" OmneBellumSoundLab)
done
ls -l "$OUT"
