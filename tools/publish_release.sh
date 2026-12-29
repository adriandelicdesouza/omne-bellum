#!/usr/bin/env bash
# Publishes one version: tools/publish_release.sh <version> <commit> <folder with the zips>
# Files go up on a draft first, so nobody sees a release without its builds. Needs gh and GH_TOKEN.
set -euo pipefail

TAG="v$1"
COMMIT="$2"
FILES=("$3/OmneBellum-$TAG-windows-x86_64.zip" "$3/OmneBellum-$TAG-windows-arm64.zip")
for FILE in "${FILES[@]}"; do test -s "$FILE"; done

DRAFT="$(gh release list --limit 100 --json tagName,isDraft --jq ".[] | select(.tagName == \"$TAG\") | .isDraft")"
if [[ "$DRAFT" == *false* ]]; then
  echo "$TAG is already published. Leaving it alone."
  exit 0
fi

TAGGED="$(git ls-remote origin "refs/tags/$TAG" "refs/tags/$TAG^{}" | tail -n 1 | cut -f 1)"
if [[ -n "$TAGGED" && "$TAGGED" != "$COMMIT" ]]; then
  echo "$TAG already points at $TAGGED, not $COMMIT. Published tags never move." >&2
  exit 1
fi

if [[ -z "$DRAFT" ]]; then
  KIND=()
  if [[ "$1" == *-* ]]; then KIND=(--prerelease); fi
  gh release create "$TAG" --draft --target "$COMMIT" --title "$TAG" --notes-file "docs/releases/$TAG.md" "${KIND[@]}"
fi
gh release upload "$TAG" "${FILES[@]}" --clobber
gh release edit "$TAG" --draft=false
echo "Published $TAG"
