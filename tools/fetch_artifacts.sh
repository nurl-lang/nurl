#!/usr/bin/env bash
# tools/fetch_artifacts.sh DIR [GLOB] — the artifacts of this workflow run whose
# name matches GLOB (default: all), unpacked together into DIR.
#
# In place of actions/download-artifact, which calls a Buffer constructor Node has
# deprecated and says so in the log. Each archive is held to the sha256 GitHub
# recorded at its upload. An artifact uploaded again by a re-run counts once, the
# last. No artifact that matches is an error.
#
# environment: GITHUB_REPOSITORY, GITHUB_RUN_ID, GH_TOKEN (`actions: read`)
set -euo pipefail
dir="$1" glob="${2:-*}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$dir"
# api FILE ARG…: the answer into FILE, five tries
api() {
    local out="$1" try
    shift
    for try in 1 2 3 4 5; do
        if gh api "$@" > "$out"; then return 0; fi
        sleep $((try * 5))
    done
    return 1
}
for page in $(seq 1 20); do
    api "$tmp/page" "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/artifacts?per_page=100&page=$page" \
        --jq '.artifacts[] | [.id, (.digest // "" | ltrimstr("sha256:")), .name] | @tsv'
    cat "$tmp/page" >> "$tmp/all"
    [ "$(wc -l < "$tmp/page")" -eq 100 ] || break
done
n=0
while IFS=$'\t' read -r id digest name; do
    # shellcheck disable=SC2053  # a pattern on purpose
    [[ $name == $glob ]] || continue
    api "$tmp/a.zip" "repos/$GITHUB_REPOSITORY/actions/artifacts/$id/zip"
    echo "$digest  $tmp/a.zip" | sha256sum -c - > /dev/null
    unzip -qo "$tmp/a.zip" -d "$dir"
    echo "$name"
    n=$((n + 1))
done < <(sort -t $'\t' -k3,3 -k1,1nr "$tmp/all" | awk -F '\t' '!seen[$3]++')
[ "$n" -gt 0 ] || { echo "fetch_artifacts.sh: no artifact of this run matches '$glob'" >&2; exit 1; }
