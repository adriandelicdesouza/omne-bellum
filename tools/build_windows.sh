#!/usr/bin/env bash
# Builds the Windows zips for one version: tools/build_windows.sh <version> <output folder>
# Needs GODOT_BIN and the matching export templates. Works on a copy, so the checkout is left alone.
set -euo pipefail

VERSION="$1"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-godot}"
TEMPLATES="${GODOT_TEMPLATES:-$HOME/.local/share/godot/export_templates/4.8.stable}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Godot can exit 0 after an error, so its output is checked too.
run_godot() {
  timeout 300 "$GODOT_BIN" --headless "$@" 2>&1 | tee "$WORK/godot.log"
  if grep -qE "^(SCRIPT )?ERROR" "$WORK/godot.log"; then
    echo "Godot reported errors" >&2
    exit 1
  fi
}

git -C "$REPO_ROOT" archive --prefix=src/ HEAD | tar -x -C "$WORK"
SRC="$WORK/src"
# The voxel add-on has no files here for Linux or Windows on Arm, and nothing the player can reach uses it yet.
rm -rf "$SRC/addons/zylann.voxel"
run_godot --import --path "$SRC"
run_godot --path "$SRC" --script res://tools/engine_license.gd -- "$WORK/GODOT-LICENSE.txt"

for ARCH in x86_64 arm64; do
  sed -i "s|^binary_format/architecture=.*|binary_format/architecture=\"$ARCH\"|" "$SRC/export_presets.cfg"
  grep -q "^binary_format/architecture=\"$ARCH\"" "$SRC/export_presets.cfg"
  BUILD="$WORK/$ARCH/OmneBellum"
  mkdir -p "$BUILD"
  run_godot --path "$SRC" --export-release Windows "$BUILD/OmneBellum.exe"
  test -s "$BUILD/OmneBellum.exe"
  test -s "$BUILD/OmneBellum.pck"
  cp "$SRC/THIRD-PARTY-NOTICES.md" "$WORK/GODOT-LICENSE.txt" "$BUILD/"
done

# The game data is the same on every system, so start it here with the Linux template.
mkdir "$WORK/smoke"
cp "$TEMPLATES/linux_release.x86_64" "$WORK/smoke/OmneBellum"
chmod +x "$WORK/smoke/OmneBellum"
cp "$WORK/x86_64/OmneBellum/OmneBellum.pck" "$WORK/smoke/"
timeout 120 "$WORK/smoke/OmneBellum" --headless --quit-after 300 2>&1 | tee "$WORK/smoke.log"
if grep -qE "^(SCRIPT )?ERROR" "$WORK/smoke.log"; then
  echo "The exported game reported errors" >&2
  exit 1
fi

for ARCH in x86_64 arm64; do
  ZIP="$OUT/OmneBellum-v$VERSION-windows-$ARCH.zip"
  rm -f "$ZIP"
  (cd "$WORK/$ARCH" && zip -qr "$ZIP" OmneBellum)
  echo "Built $ZIP"
done
