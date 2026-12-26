#!/usr/bin/env bash
# Keeps the newest builds with one tag prefix and deletes the rest. Full releases (main) and
# prereleases (other branches) are counted apart, so branch builds never push out main.
# Sorted by run number, since GitHub's createdAt is the commit date.
# Usage: prune_releases.sh <tag prefix, e.g. phone-v0.1.>   (DRY_RUN=1 only prints)
set -euo pipefail
prefix=$1
list=${RELEASES_JSON:-$(gh release list --limit 200 --json tagName,isPrerelease)}
for pre in true false; do
  keep=10; [ "$pre" = true ] || keep=5
  jq -r --arg p "$prefix" --argjson pre "$pre" --argjson keep "$keep" '
    [.[] | select(.isPrerelease == $pre and (.tagName | startswith($p))
      and (.tagName | ltrimstr($p) | test("^[0-9]+$")))]
    | sort_by(.tagName | ltrimstr($p) | tonumber) | reverse | .[$keep:] | .[].tagName' <<< "$list" |
    while read -r tag; do
      if [ -n "${DRY_RUN:-}" ]; then echo "would delete $tag"; else gh release delete "$tag" --cleanup-tag --yes; fi
    done
done
