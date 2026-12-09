#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/join_retdyn_ir.sh — a `?` / `??` join whose arms each
#  hand back a call's own answer answers as `^ ( g … )` would (AGORA-1191).
#
#  When every callee owns, the function answers "owned" statically. Its
#  core IR `sum` line carries no `retdyn`, its module-end
#  `@.__nurl_retdyn` constant is false, and no `__nurl_hown_pub` is left
#  in its body. This covers a ternary, a nested ternary and an exhaustive
#  `??`. A join of a lending arm and an owning one still answers per call
#  (`mixed`), and so does one whose lending callee is compiled after it
#  (`fwd_mixed`), decided at the module's end and reported in `sum` too,
#  as is a function with no join that the module's end makes per call
#  (`ret_mixed`, AGORA-1205).
#
#  join_of_owning_calls_answers_statically.nu checks the values. POSITIVE
#  markers are counted too: the mixed functions must still say retdyn=1.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
SRC="$SCRIPT_DIR/join_of_owning_calls_answers_statically.nu"

[ -x "$NURLC" ] || { echo "join_retdyn_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-58s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --emit-core "$SRC") > "$WORK/a.core" 2> "$WORK/a.err" \
    || { echo "join_retdyn_ir: --emit-core of $SRC failed:"; cat "$WORK/a.err"; exit 1; }
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$SRC") > "$WORK/a.ll" 2> "$WORK/a.err" \
    || { echo "join_retdyn_ir: compiling $SRC failed:"; cat "$WORK/a.err"; exit 1; }

# (awk on tab-separated fields: FreeBSD's grep has no Perl patterns)
sum_line() { awk -F'\t' -v f="$1" '$1 == "sum" && $2 == f' "$WORK/a.core"; }
sum_has() { sum_line "$1" | grep -q 'retdyn=1'; }
body() { awk -v f="define %String @__nurl_fn.$1(" 'index($0, f) == 1 { on = 1 } on { print } on && /^}/ { exit }' "$WORK/a.ll"; }

for f in tern nested matched; do
    if [ -z "$(sum_line "$f")" ]; then bad "$f: listed in the core IR" "no sum line"
    elif sum_has "$f"; then bad "$f: answers owned statically" "sum says retdyn=1"
    elif [ -z "$(body "$f")" ]; then bad "$f: body in the IR" "not found"
    elif body "$f" | grep -q '__nurl_hown_pub'; then bad "$f: no run-time publish" "$(body "$f" | grep -m1 __nurl_hown_pub)"
    else note "$f: owned statically, no publish" "ok"; fi
done
for f in mixed fwd_mixed ret_mixed; do
    if sum_has "$f"; then note "$f: still answers per call" "ok"
    else bad "$f: still answers per call" "sum has no retdyn=1"; fi
done
# (the caller of each static function asks a constant false retdyn)
if grep -q '@__nurl_ret_own(ptr @\.__nurl_retdyn' "$WORK/a.ll"; then
    note "a per-call answer is still read where one is" "ok"
else bad "a per-call answer is still read where one is" "no __nurl_ret_own in the module"; fi

[ "$fails" = 0 ] || { echo "join_retdyn_ir: $fails failure(s)"; exit 1; }
echo "join_retdyn_ir: ok"
