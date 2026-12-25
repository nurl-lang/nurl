#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/ncore/values_parity.sh — the values IR (`nurlc --emit-core=values`,
#  AGORA-1021) reads as the plain IR does for ownership: over every program
#  of tools/ncore/certify/, nurl-cert's translation has the same outcome
#  and the checker (`progOK2B`, `checkA2`, run by Lean on the term) the
#  same verdict from both IRs, and the `sum` lines are the same.
#  docs/dev/CORE_IR.md §8.1.
#
#  Needs build/nurlc, a built nurl-cert (NURL_CERT, default build/nurl-cert)
#  and the built formal/ library (lake build C.A2Prog).
#  Exit 0 iff every program agrees, and nurlc, nurl-cert translate (but for
#  its `unsupported`, exit 2) and Lean each ran to the end.
# ============================================================
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export NURL_STDLIB="$ROOT"
NURLC="${NURLC:-$ROOT/build/nurlc}"
CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
same=0; diff=0; bad=0
for f in tools/ncore/certify/*.nu; do
    b="$(basename "$f" .nu)"
    for m in plain values; do
        flag=--emit-core; [ "$m" = values ] && flag=--emit-core=values
        if ! "$NURLC" "$flag" "$f" > "$TMP/$b.$m.core" 2>/dev/null; then
            echo "  FAILED  $b: nurlc $flag did not run to the end"; echo x > "$TMP/$b.$m.rc"; continue
        fi
        # (translate: 0 the term, 2 `unsupported: <why>`, an expected
        # rejection compared as its own outcome; anything else is a failure)
        "$CERT" translate "$TMP/$b.$m.core" > "$TMP/$b.$m.term" 2>/dev/null
        echo $? > "$TMP/$b.$m.rc"
        # (only a term is checked: Lean runs on the .lean files alone)
        [ "$(cat "$TMP/$b.$m.rc")" = 0 ] && mv "$TMP/$b.$m.term" "$TMP/$b.$m.lean"
    done
done
# the checker's run: its exit status is kept, and must be 0
( cd formal && ls "$TMP"/*.lean 2>/dev/null | xargs -r -P "$(nproc 2>/dev/null || echo 4)" -I{} sh -c 'lake env lean {} > {}.res 2>&1; echo $? > {}.lrc' )
for f in tools/ncore/certify/*.nu; do
    b="$(basename "$f" .nu)"
    ok=1; p=""; v=""
    for m in plain values; do
        rc="$(cat "$TMP/$b.$m.rc")"; o=""
        case "$rc" in
            0)  w="$(tail -1 "$TMP/$b.$m.lean.res" 2>/dev/null)"
                if [ "$(cat "$TMP/$b.$m.lean.lrc" 2>/dev/null)" != 0 ] || { [ "$w" != true ] && [ "$w" != false ]; }; then
                    ok=0; echo "  FAILED  $b: the checker did not run on the $m term: $(echo "$w" | cut -c1-200)"
                fi
                o="translated, checker $w" ;;
            2)  o="not translated (unsupported)" ;;
            x)  ok=0 ;;
            *)  ok=0; echo "  FAILED  $b: nurl-cert translate failed on the $m IR (exit $rc)" ;;
        esac
        if [ "$m" = plain ]; then p="$o"; else v="$o"; fi
    done
    if [ "$ok" = 1 ] && ! cmp -s <(grep -a '^sum' "$TMP/$b.plain.core") <(grep -a '^sum' "$TMP/$b.values.core"); then
        v="$v, other sum lines"
    fi
    if [ "$ok" = 0 ]; then bad=$((bad + 1)); continue; fi
    if [ "$p" = "$v" ]; then same=$((same + 1)); else diff=$((diff + 1)); echo "  DIFFER  $b: plain [$p], values [$v]"; fi
done
echo "values parity: $same programs read alike, $diff differ"
[ "$bad" = 0 ] || echo "values parity: $bad programs not compared (the compiler, the translator or the checker failed)"
[ "$diff" = 0 ] && [ "$bad" = 0 ]
