#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/ncore/values_parity.sh — the values IR (`nurlc --emit-core=values`,
#  AGORA-1021) reads as the plain IR does for ownership: over every program
#  of tools/ncore/certify/, nurl-cert's translation has the same outcome
#  and the checker (`progOK2B`, `checkA2`, run by Lean on the term) the
#  same verdict from both IRs. docs/dev/CORE_IR.md §8.1.
#
#  Needs build/nurlc, a built nurl-cert (NURL_CERT, default build/nurl-cert)
#  and the built formal/ library (lake build C.A2Prog).
#  Exit 0 iff every program agrees.
# ============================================================
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export NURL_STDLIB="$ROOT"
NURLC="${NURLC:-$ROOT/build/nurlc}"
CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
same=0; diff=0
for f in tools/ncore/certify/*.nu; do
    b="$(basename "$f" .nu)"
    for m in plain values; do
        flag=--emit-core; [ "$m" = values ] && flag=--emit-core=values
        "$NURLC" "$flag" "$f" > "$TMP/$b.$m.core" 2>/dev/null
        "$CERT" translate "$TMP/$b.$m.core" > "$TMP/$b.$m.lean" 2>/dev/null
        echo $? > "$TMP/$b.$m.rc"
    done
done
( cd formal && ls "$TMP"/*.lean | xargs -P "$(nproc 2>/dev/null || echo 4)" -I{} sh -c 'lake env lean {} > {}.res 2>&1 || true' )
for f in tools/ncore/certify/*.nu; do
    b="$(basename "$f" .nu)"
    p="$(cat "$TMP/$b.plain.rc") $(tail -1 "$TMP/$b.plain.lean.res")"
    v="$(cat "$TMP/$b.values.rc") $(tail -1 "$TMP/$b.values.lean.res")"
    if [ "$p" = "$v" ]; then same=$((same + 1)); else diff=$((diff + 1)); echo "  DIFFER  $b: plain [$p], values [$v]"; fi
done
echo "values parity: $same programs read alike, $diff differ"
[ "$diff" = 0 ]
