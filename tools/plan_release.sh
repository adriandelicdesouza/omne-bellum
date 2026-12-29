#!/usr/bin/env bash
# Prints version=<x> when the push that starts after commit <before> changed config/version, else nothing.
set -euo pipefail

BEFORE="${1:-}"
version_at() { git show "$1:project.godot" | sed -n 's/^config\/version="\([^"]*\)"[[:space:]]*$/\1/p'; }

NOW="$(version_at HEAD)"
git cat-file -e "$BEFORE^{commit}" 2>/dev/null || BEFORE="HEAD^"
OLD="$(version_at "$BEFORE")"

if [[ -z "$NOW" || "$NOW" == "$OLD" || "$NOW" == "0.0.0" || "$NOW" == *-dev ]]; then
  echo "No new version to release (now '$NOW', before '$OLD')" >&2
  exit 0
fi
if [[ ! "$NOW" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then
  echo "'$NOW' is not a semantic version" >&2
  exit 1
fi
if [[ ! -s "docs/releases/v$NOW.md" ]]; then
  echo "docs/releases/v$NOW.md is missing" >&2
  exit 1
fi
echo "Releasing v$NOW (was '$OLD')" >&2
echo "version=$NOW"
