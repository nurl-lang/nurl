#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/large_struct_byval_ir.sh — a struct of 64 or more
#  scalar leaves crosses a call of the program's own as `ptr byval`, and
#  nothing another module can reach changes its ABI (AGORA-1145):
#    - a program function takes it `ptr byval(%Big)`, and its call passes it so;
#    - a function kept for C (--keep) keeps the aggregate, at its header
#      and its call;
#    - the clone helper (`linkonce_odr`, which another module may define
#      too, with the aggregate) is rewritten under its own name,
#      `__nurl_clone_Big.bv`, and the plain name is gone from the module;
#    - a module with no `main` (a library) is left as it is: no byval.
#  Then the program runs and prints what it should.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
SRC="$SCRIPT_DIR/large_struct_byval.nu"

[ -x "$NURLC" ] || { echo "large_struct_byval_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-62s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }
has() { if grep -qF -- "$2" "$1"; then note "$3" ok; else bad "$3" "no \`$2\`"; fi; }
hasnt() { if grep -qF -- "$2" "$1"; then bad "$3" "found \`$2\`"; else note "$3" ok; fi; }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --keep=kept_total "$SRC") > "$WORK/a.ll" 2> "$WORK/a.err" \
    || { echo "large_struct_byval_ir: compiling $SRC failed:"; cat "$WORK/a.err"; exit 1; }

has   "$WORK/a.ll" 'define i64 @__nurl_fn.total(ptr byval(%Big)'   "a program function takes it byval"
has   "$WORK/a.ll" 'call i64 @__nurl_fn.total(ptr byval(%Big)'     "its call passes it byval"
has   "$WORK/a.ll" 'define i64 @kept_total(%Big '                  "a --keep function keeps the aggregate"
has   "$WORK/a.ll" 'call i64 @kept_total(%Big '                    "and so does its call"
has   "$WORK/a.ll" '@__nurl_clone_Big.bv(ptr byval(%Big)'          "the clone helper is rewritten as NAME.bv"
hasnt "$WORK/a.ll" '@__nurl_clone_Big('                            "the plain clone helper's name is gone"

# a library: the same struct and function, no main
sed '/^@ main/,$d' "$SRC" > "$WORK/lib.nu"
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/lib.nu") > "$WORK/lib.ll" 2> "$WORK/lib.err" \
    || { echo "large_struct_byval_ir: compiling the library failed:"; cat "$WORK/lib.err"; exit 1; }
has   "$WORK/lib.ll" '@total(%Big '                                "a module with no main keeps the aggregate"
hasnt "$WORK/lib.ll" 'byval(%Big)'                                 "and passes nothing byval"

# the program runs, and every crossing carried the value
if (cd "$ROOT" && NURL_STDLIB="$ROOT" ./nurl.sh --keep=kept_total "$SRC" "$WORK/prog") > "$WORK/build.log" 2>&1; then
    out="$("$WORK/prog" 2>&1 | tr '\n' ' ')"
    if [ "$out" = "63 68 1 5 " ]; then note "the program prints 63 68 1 5" ok; else bad "the program's output" "$out"; fi
else
    bad "the program builds" "$(tail -3 "$WORK/build.log")"
fi

[ "$fails" -eq 0 ] && { echo "large_struct_byval_ir: all checks hold"; exit 0; }
echo "large_struct_byval_ir: $fails check(s) failed"
exit 1
