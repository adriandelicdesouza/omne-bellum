#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

PYTHON_BIN="${PYTHON_BIN:-python3}"
if ! command -v "$PYTHON_BIN" >/dev/null 2>&1; then
  PYTHON_BIN="python"
fi

echo "==> [1/6] check_forbidden.py"
"$PYTHON_BIN" tools/check_forbidden.py

echo "==> [2/6] check_boundaries.py"
"$PYTHON_BIN" tools/check_boundaries.py

echo "==> [3/6] check_schemas.py"
"$PYTHON_BIN" tools/check_schemas.py

echo "==> [4/6] unittest (tools)"
"$PYTHON_BIN" -m unittest discover -s tools

GODOT_BIN="${GODOT_BIN:-}"
if [[ -z "$GODOT_BIN" ]]; then
  if command -v godot4 >/dev/null 2>&1; then
    GODOT_BIN="godot4"
  elif command -v godot >/dev/null 2>&1; then
    GODOT_BIN="godot"
  else
    echo "ERROR: Godot 4 binary not found. Set GODOT_BIN or add godot to PATH." >&2
    exit 1
  fi
fi

if [[ ! -f "$REPO_ROOT/.godot/global_script_class_cache.cfg" ]]; then
  echo "==> First run in this checkout: importing assets"
  "$GODOT_BIN" --headless --import --path "$REPO_ROOT"
fi

echo "==> [5/6] Godot headless project load ($GODOT_BIN)"
"$GODOT_BIN" --headless --quit --path "$REPO_ROOT"

echo "==> [6/6] Godot headless invariant suite (tests/run_tests.gd)"
"$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://tests/run_tests.gd

echo "==> All local CI gates passed."
