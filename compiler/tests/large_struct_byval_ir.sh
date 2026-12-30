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
#    - a closure's body, whose address is taken, keeps the aggregate, and
#      so does the indirect call through the closure;
#    - a module with no `main` (a library) is left as it is: no byval;
#    - split into parts (--split), a part declares a function another part
#      defines as its definition takes it: `ptr byval` (AGORA-1278).
#  Then the program runs and prints what it should, whole and split.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# A relative override names a path from where the script was started: resolve
# it before the compile runs from the repository root.
case "$NURLC" in /*) ;; */*) NURLC="$PWD/$NURLC" ;; esac
CLANG="${CLANG:-clang}"
SRC="$SCRIPT_DIR/large_struct_byval.nu"

[ -x "$NURLC" ] || { echo "large_struct_byval_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-62s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }
has() { if grep -qF -- "$2" "$1"; then note "$3" ok; else bad "$3" "no \`$2\`"; fi; }
hasre() { if grep -qE -- "$2" "$1"; then note "$3" ok; else bad "$3" "no match for \`$2\`"; fi; }
hasnt() { if grep -qF -- "$2" "$1"; then bad "$3" "found \`$2\`"; else note "$3" ok; fi; }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --keep=kept_total "$SRC") > "$WORK/a.ll" 2> "$WORK/a.err" \
    || { echo "large_struct_byval_ir: compiling $SRC failed:"; cat "$WORK/a.err"; exit 1; }

has   "$WORK/a.ll" 'define i64 @__nurl_fn.total(ptr byval(%Big)'   "a program function takes it byval"
has   "$WORK/a.ll" 'call i64 @__nurl_fn.total(ptr byval(%Big)'     "its call passes it byval"
has   "$WORK/a.ll" 'define i64 @kept_total(%Big '                  "a --keep function keeps the aggregate"
has   "$WORK/a.ll" 'call i64 @kept_total(%Big '                    "and so does its call"
has   "$WORK/a.ll" '@__nurl_clone_Big.bv(ptr byval(%Big)'          "the clone helper is rewritten as NAME.bv"
has   "$WORK/a.ll" 'define i64 @__closure_1(i8* %__env, %Big %.x)'  "a closure body (its address taken) keeps the aggregate"
hasre "$WORK/a.ll" 'call i64 %r[0-9]+\(i8\* %r[0-9]+, %Big %r[0-9]+\)' "and so does the call through the closure"
hasnt "$WORK/a.ll" '@__nurl_clone_Big('                            "the plain clone helper's name is gone"

# a library: the same struct and function, no main
sed '/^@ main/,$d' "$SRC" > "$WORK/lib.nu"
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/lib.nu") > "$WORK/lib.ll" 2> "$WORK/lib.err" \
    || { echo "large_struct_byval_ir: compiling the library failed:"; cat "$WORK/lib.err"; exit 1; }
has   "$WORK/lib.ll" '@total(%Big '                                "a module with no main keeps the aggregate"
hasnt "$WORK/lib.ll" 'byval(%Big)'                                 "and passes nothing byval"

# the same program split into parts (--split): a part that calls a
# function another part defines declares it with the signature its
# definition and its calls have — large parameters `ptr byval` — and a
# function that keeps its aggregate is declared with it (AGORA-1278). (A part
# declares what it calls and has no copy of: the two are made too large for one.)
mkdir -p "$WORK/sp"
awk '/^@ (total|kept_total) / {
    more = ": ~ i n 0"
    for (k = 0; k < 90; k++) more = more " = n + * n 3 . b a0"
    sub(/\{ \^ /, "{ " more " ^ + n ")
} { print }' "$SRC" > "$WORK/sp/large.nu"
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --keep=kept_total --split=4 --split-out="$WORK/sp/p" --split-min=1 "$WORK/sp/large.nu") \
    > "$WORK/sp.ll" 2> "$WORK/sp.err" \
    || { echo "large_struct_byval_ir: compiling $SRC with --split failed:"; cat "$WORK/sp.err"; exit 1; }
cat "$WORK"/sp/p.*.ll > "$WORK/parts.ll" 2> /dev/null
has   "$WORK/parts.ll" 'declare i64 @__nurl_fn.total(ptr byval(%Big) align 8)' "split: another part declares it byval"
hasnt "$WORK/parts.ll" 'declare i64 @__nurl_fn.total(%Big'                     "split: no part declares it with the aggregate"
has   "$WORK/parts.ll" 'declare i64 @kept_total(%Big)'                         "split: a --keep function is declared with the aggregate"

# the program runs, and every crossing carried the value — built from the
# very module checked above (the same compiler: nurl.sh picks its own)
# The link takes what nurl.sh's would: the opaque-pointer flags build.sh
# chose (exported as OPAQUE_FLAGS; probed here when the test runs on its
# own), and a feature library only where the runtime was built with it
# (its stdlib/runtime.<feature> sentinel) and this host links it.
if [ -z "${OPAQUE_FLAGS+x}" ]; then
    OPAQUE_FLAGS=""
    printf 'declare void @nurl_opaque_probe(i8*, ptr)\n' > "$WORK/probe.ll"
    if ! "$CLANG" -c "$WORK/probe.ll" -o "$WORK/probe.o" > /dev/null 2>&1 \
        && "$CLANG" -Xclang -opaque-pointers -c "$WORK/probe.ll" -o "$WORK/probe.o" > /dev/null 2>&1; then
        OPAQUE_FLAGS="-Xclang -opaque-pointers"
    fi
fi
FEATURE_LIBS=""
printf 'int main(void){return 0;}\n' > "$WORK/probe.c"
for f in "sqlite3 -lsqlite3" "pq -lpq"; do
    set -- $f
    [ -f "$ROOT/stdlib/runtime.$1" ] || continue
    "$CLANG" "$WORK/probe.c" "$2" -o "$WORK/probe" > /dev/null 2>&1 && FEATURE_LIBS="$FEATURE_LIBS $2"
done
# runtime.o is bitcode from the compiler that built the toolchain (its
# runtime.cc), and bitcode reads forward only: a CLANG that is another
# compiler links a runtime of its own — the same source and feature
# defines (runtime.cflags), its LLVM — as nurl.sh's does.
RUNTIME_O="$ROOT/stdlib/runtime.o"
if [ -f "$ROOT/stdlib/runtime.cc" ] && [ -f "$ROOT/stdlib/runtime.cflags" ] \
        && [ "$("$CLANG" --version 2>/dev/null | head -1)" != "$(cat "$ROOT/stdlib/runtime.cc")" ]; then
    RUNTIME_O="$WORK/runtime.o"
    # shellcheck disable=SC2046  # (runtime.cflags: a flag list)
    "$CLANG" -O2 -flto $(cat "$ROOT/stdlib/runtime.cflags") -c "$ROOT/stdlib/runtime.c" \
        -o "$RUNTIME_O" > "$WORK/runtime.log" 2>&1 \
        || { bad "a runtime for $CLANG builds" "$(tail -3 "$WORK/runtime.log")"; RUNTIME_O=""; }
fi
# shellcheck disable=SC2086  # (flag lists, split on purpose)
if [ -z "$RUNTIME_O" ]; then :
elif "$CLANG" -O2 -flto $OPAQUE_FLAGS -Wno-override-module "$WORK/a.ll" "$RUNTIME_O" \
        -lm -lpthread ${DL_LIB--ldl} $FEATURE_LIBS -o "$WORK/prog" > "$WORK/build.log" 2>&1; then
    "$WORK/prog" > "$WORK/out.txt" 2>&1
    rc=$?
    out="$(tr '\n' ' ' < "$WORK/out.txt")"
    if [ "$rc" -ne 0 ]; then bad "the program exits 0" "exit $rc: $out"
    elif [ "$out" = "63 68 1 5 2 " ]; then note "the program exits 0 and prints 63 68 1 5 2" ok
    else bad "the program's output" "$out"; fi
else
    bad "the program builds" "$(tail -3 "$WORK/build.log")"
fi
# shellcheck disable=SC2086  # (flag lists, split on purpose)
if [ -z "$RUNTIME_O" ]; then :
elif "$CLANG" -O2 -flto $OPAQUE_FLAGS -Wno-override-module "$WORK"/sp/p.*.ll "$RUNTIME_O" \
        -lm -lpthread ${DL_LIB--ldl} $FEATURE_LIBS -o "$WORK/sprog" > "$WORK/sbuild.log" 2>&1; then
    "$WORK/sprog" > "$WORK/sout.txt" 2>&1
    rc=$?
    out="$(tr '\n' ' ' < "$WORK/sout.txt")"
    if [ "$rc" -ne 0 ]; then bad "the split program exits 0" "exit $rc: $out"
    elif [ "$out" = "63 68 1 5 2 " ]; then note "the split program exits 0 and prints 63 68 1 5 2" ok
    else bad "the split program's output" "$out"; fi
else
    bad "the split program builds" "$(tail -3 "$WORK/sbuild.log")"
fi

[ "$fails" -eq 0 ] && { echo "large_struct_byval_ir: all checks hold"; exit 0; }
echo "large_struct_byval_ir: $fails check(s) failed"
exit 1
