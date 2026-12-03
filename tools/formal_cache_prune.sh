#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/formal_cache_prune.sh — a restored formal/.lake is its sources'.
#
#  certify.yml restores formal/.lake from an earlier run (actions/cache)
#  before `lake build`. Lake rebuilds a module whose sources (or toolchain)
#  changed: its trace holds their hashes, not their times, so a restored
#  build of an edited file is built again. What Lake does not do is take
#  away the build of a module whose source is gone: an `import` of a
#  deleted (or renamed) module would still find its .olean and succeed
#  here, and fail on a fresh build. This removes every build file under
#  .lake/build/{lib/lean,ir} whose module has no source in formal/.
#
#  Run from anywhere; prints what it removes. Exit 0.
# ============================================================
set -u
FORMAL="$(cd "$(dirname "$0")/../formal" && pwd)"
B="$FORMAL/.lake/build"
n=0
for d in "$B/lib/lean" "$B/ir"; do
    [ -d "$d" ] || continue
    while IFS= read -r -d '' f; do
        rel="${f#"$d"/}"
        dir="$(dirname "$rel")"; base="$(basename "$rel")"
        mod="${base%%.*}"                  # A2Call.olean.private.hash -> A2Call
        if [ "$dir" = . ]; then src="$FORMAL/$mod.lean"; else src="$FORMAL/$dir/$mod.lean"; fi
        if [ ! -f "$src" ]; then rm -f "$f"; n=$((n + 1)); echo "removed $rel (no ${src#"$FORMAL"/})"; fi
    done < <(find "$d" -type f -print0)
done
echo "formal_cache_prune: $n build files of modules with no source removed"
