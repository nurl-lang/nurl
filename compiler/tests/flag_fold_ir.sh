#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/flag_fold_ir.sh — the module writer folds every
#  ownership flag it reads (`load i1, ptr @.__nurl_<kind>.<n>`, a
#  `__nurl_clear_if` of one), the first one written after a body too.
#
#  The answers are written at module scope, between the bodies, and the
#  writer reads them back there (__fold_scan_flags). A gap opens on the
#  first byte of its first line; the scan looked for "\n@.__nurl_" one
#  byte further on and never read that line, so the flag written first
#  after a body stayed a load in every function that asked it. LLVM
#  folds it anyway; phase D's drop validator does not, and refused the
#  function: a sink parameter's drop flag "given a computed value"
#  (`moved_on_one_branch_only`, nurl-cert's phase D coverage).
#
#  POSITIVE markers are counted too: each module still drops through a
#  flag (`__dropif_`), so a pass that emitted nothing does not pass.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"

[ -x "$NURLC" ] || { echo "flag_fold_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-58s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

for src in tools/ncore/certify/moved_on_one_branch_only.nu \
           tools/ncore/certify/owner_moved_only_on_an_early_return_from_a_loop.nu \
           examples/gameoflife.nu examples/csv_demo.nu; do
    n="$(basename "$src" .nu)"
    (cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$src") > "$WORK/$n.ll" 2> "$WORK/$n.err" \
        || { bad "$n" "compiling failed: $(head -3 "$WORK/$n.err")"; continue; }
    left="$(grep -cE 'load i1, ptr @\.__nurl_|call void @__nurl_clear_if\(ptr @\.__nurl_' "$WORK/$n.ll")"
    drops="$(grep -c '__dropif_' "$WORK/$n.ll")"
    if [ "$left" != 0 ]; then
        bad "$n: every flag read folded" "$left left: $(grep -m1 -E 'load i1, ptr @\.__nurl_|__nurl_clear_if\(ptr @\.__nurl_' "$WORK/$n.ll")"
    elif [ "$drops" = 0 ]; then
        bad "$n: drops through a flag" "no __dropif_ in the module"
    else
        note "$n: every flag read folded" "ok ($drops __dropif_)"
    fi
done

[ "$fails" = 0 ] || { echo "flag_fold_ir: $fails failure(s)"; exit 1; }
echo "flag_fold_ir: ok"
