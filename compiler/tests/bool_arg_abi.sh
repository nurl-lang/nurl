#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/bool_arg_abi.sh — a `b` handed to C arrives as 0 or 1.
#
#  An i1 argument with no extension attribute defines only its bit 0: the
#  rest of the register is whatever it held. The runtime took the
#  condition of `nurl_vec_slot_take_if` / `nurl_vec_slot_clear_if` as an
#  `int`, so at -O0, where the register kept part of a stack address, a
#  false condition read as true and a match on a `vec_get` result emptied
#  the slots it only read (AGORA-1395). Both sides now agree: nurlc
#  declares the parameter `i1 zeroext`, clang's lowering of a C `_Bool`,
#  and the runtime takes a `_Bool`. An FFI declaration's `b` parameter is
#  declared the same way; a `b` result stays a bare `i1`, which the caller
#  masks, since a C callee need not extend a returned `bool` past its low
#  byte.
#
#  1. The runtime's two definitions take `_Bool cond`.
#  2. A program that reads elements through such a match declares the
#     runtime function with `i1 zeroext`, at the declaration and at every
#     call, and an FFI `b` parameter is `zeroext` (its result is not).
#  3. That program, built at -O0 (where the garbage showed), prints its
#     golden: every element it read is still there.
#
#  Exit codes: 0 pass, 1 a check failed, 2 environment problem.
# ============================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# (a NURLC the caller sets, even to nothing, is the compiler under test:
# never replaced, and a relative one is read from the caller's directory)
if [[ -n "${NURLC+x}" ]]; then
    [[ -n "$NURLC" && -x "$NURLC" ]] || { echo "ERROR: NURLC='$NURLC' is not an executable." >&2; exit 2; }
    NURLC="$(cd "$(dirname "$NURLC")" && pwd)/$(basename "$NURLC")"
fi
cd "$ROOT_DIR" || exit 2

if [[ -z "${NURLC+x}" ]]; then
    NURLC="$ROOT_DIR/build/nurlc"
    [[ -x "$NURLC" ]] || NURLC="$ROOT_DIR/nurlc"
    [[ -x "$NURLC" ]] || { echo "ERROR: nurlc not found — run ./build.sh first." >&2; exit 2; }
fi
export NURL_STDLIB="$ROOT_DIR"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-66s %s\n' "$1" "$2"; }
ok() { note "$1" "ok"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

PROG=vec_get_arm_keeps_its_slot

# 1. the runtime's side
for f in nurl_vec_slot_take_if nurl_vec_slot_clear_if; do
    if grep -q "^void $f(_Bool cond," stdlib/runtime_core.c; then ok "runtime: $f takes a _Bool"
    else bad "runtime: $f takes a _Bool" "$(grep -m1 "^void $f(" stdlib/runtime_core.c)"; fi
done

# 2. the compiler's side
if "$NURLC" "$SCRIPT_DIR/$PROG.nu" > "$WORK/p.ll" 2> "$WORK/p.err"; then
    if grep -q '^declare void @nurl_vec_slot_take_if(i1 zeroext, ' "$WORK/p.ll"; then
        ok "nurlc declares nurl_vec_slot_take_if(i1 zeroext, …)"
    else bad "nurlc declares nurl_vec_slot_take_if(i1 zeroext, …)" "$(grep -m1 'nurl_vec_slot_take_if(' "$WORK/p.ll")"; fi
    if grep -q '^declare void @nurl_vec_slot_clear_if(i1 zeroext, ' "$WORK/p.ll"; then
        ok "nurlc declares nurl_vec_slot_clear_if(i1 zeroext, …)"
    else bad "nurlc declares nurl_vec_slot_clear_if(i1 zeroext, …)" "$(grep -m1 'nurl_vec_slot_clear_if(' "$WORK/p.ll")"; fi
    # (and every call says so too, as clang writes a `_Bool` argument: the
    # declaration's attribute alone covers only a direct call)
    nc="$(grep -cE 'call void @nurl_vec_slot_(take|clear)_if\(' "$WORK/p.ll")"
    nz="$(grep -cE 'call void @nurl_vec_slot_(take|clear)_if\(i1 zeroext ' "$WORK/p.ll")"
    if [ "$nc" -gt 0 ] && [ "$nc" = "$nz" ]; then ok "every call of the slot helpers passes its i1 zeroext ($nc)"
    else bad "every call of the slot helpers passes its i1 zeroext" "$nz of $nc"; fi
else
    bad "nurlc compiles $PROG.nu" "$(head -1 "$WORK/p.err")"
fi
printf '& `c` @ nurl_abi_probe b x i n → b\n\n@ main → i {\n    ^ 0\n}\n' > "$WORK/ffi.nu"
if "$NURLC" "$WORK/ffi.nu" > "$WORK/ffi.ll" 2> "$WORK/ffi.err" \
        && grep -q '^declare i1 @nurl_abi_probe(i1 zeroext, i64)' "$WORK/ffi.ll"; then
    ok "an FFI b parameter is declared zeroext, its result a bare i1"
else
    bad "an FFI b parameter is declared zeroext, its result a bare i1" "$(grep -m1 'nurl_abi_probe' "$WORK/ffi.ll" "$WORK/ffi.err" 2>/dev/null)"
fi

# 3. the program at -O0: the IR the nurlc under test wrote in step 2,
# linked as nurl.sh links (nurl.sh itself would take the checkout's
# nurlc), as large_struct_byval_ir.sh does: the opaque-pointer flags
# build.sh chose (exported as OPAQUE_FLAGS; probed here when the test runs
# on its own), a feature library only where the runtime was built with it,
# and a runtime of CLANG's own where CLANG is not the compiler that built
# runtime.o (bitcode reads forward only).
CLANG="${CLANG:-clang}"
if [ -z "${OPAQUE_FLAGS+x}" ]; then
    OPAQUE_FLAGS=""
    printf 'declare void @nurl_opaque_probe(i8*, ptr)\n' > "$WORK/probe.ll"
    if ! "$CLANG" -c "$WORK/probe.ll" -o "$WORK/probe.o" > /dev/null 2>&1 \
        && "$CLANG" -Xclang -opaque-pointers -c "$WORK/probe.ll" -o "$WORK/probe.o" > /dev/null 2>&1; then
        OPAQUE_FLAGS="-Xclang -opaque-pointers"
    fi
fi
DL_LIB=""
[ "$(uname -s)" = Linux ] && DL_LIB="-ldl"
FEATURE_LIBS=""
printf 'int main(void){return 0;}\n' > "$WORK/probe.c"
for f in "sqlite3 -lsqlite3" "pq -lpq"; do
    set -- $f
    [ -f "$ROOT_DIR/stdlib/runtime.$1" ] || continue
    "$CLANG" "$WORK/probe.c" "$2" -o "$WORK/probe" > /dev/null 2>&1 && FEATURE_LIBS="$FEATURE_LIBS $2"
done
RUNTIME_O="$ROOT_DIR/stdlib/runtime.o"
if [ -f "$ROOT_DIR/stdlib/runtime.cc" ] && [ -f "$ROOT_DIR/stdlib/runtime.cflags" ] \
        && [ "$("$CLANG" --version 2>/dev/null | head -1)" != "$(cat "$ROOT_DIR/stdlib/runtime.cc")" ]; then
    RUNTIME_O="$WORK/runtime.o"
    # shellcheck disable=SC2046  # (runtime.cflags: a flag list)
    "$CLANG" -O2 -flto $(cat "$ROOT_DIR/stdlib/runtime.cflags") -c "$ROOT_DIR/stdlib/runtime.c" \
        -o "$RUNTIME_O" > "$WORK/runtime.log" 2>&1 \
        || { bad "a runtime for $CLANG builds" "$(tail -3 "$WORK/runtime.log")"; RUNTIME_O=""; }
fi
# shellcheck disable=SC2086  # (flag lists, split on purpose)
if [ ! -s "$WORK/p.ll" ]; then
    bad "$PROG builds at -O0" "no IR from step 2"
elif [ -z "$RUNTIME_O" ]; then :
elif "$CLANG" -O0 -flto $OPAQUE_FLAGS -Wno-override-module "$WORK/p.ll" "$RUNTIME_O" -o "$WORK/p0" \
        -lm -lpthread $DL_LIB $FEATURE_LIBS > "$WORK/b.log" 2>&1; then
    "$WORK/p0" > "$WORK/out" 2>&1
    rc=$?
    [ "$rc" -eq 0 ] || bad "$PROG at -O0 exits 0" "exit $rc"
    want="$(sed -n '/^OUTPUT$/,$p' "$SCRIPT_DIR/outputs/$PROG.txt" | tail -n +2)"
    if [ "$(cat "$WORK/out")" = "$want" ]; then ok "$PROG at -O0 keeps every element it read"
    else bad "$PROG at -O0 keeps every element it read" "got: $(tr '\n' ' ' < "$WORK/out")"; fi
else
    bad "$PROG builds at -O0" "$(tail -1 "$WORK/b.log")"
fi

if [ "$fails" -ne 0 ]; then echo "bool_arg_abi: $fails check(s) failed"; exit 1; fi
echo "bool_arg_abi: all checks passed"
