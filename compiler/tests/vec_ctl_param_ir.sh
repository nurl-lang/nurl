#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/vec_ctl_param_ir.sh — a function of the program's own
#  with a loop that borrows a Vec or String by value runs as a body that
#  takes it as its control block, never null (AGORA-1165):
#    - `F.ctl` takes it `i8* nonnull dereferenceable(24) align 8 %x.ctl`
#      (its header may be read anywhere in the body, so LICM lifts those
#      reads out of loops) and rebuilds the handle at entry, the zero
#      block back to null;
#    - `F`, `alwaysinline` (and `linkonce_odr`: in the whole module it is
#      gone once inlined), what the calls name, hands it on as
#      `select(null, @.nurl.peek.zero, block)`, with no `llvm.assume`
#      (one costs every later pass that asks what it knows, and buys
#      nothing here);
#    - calls are as they were;
#    - a function with no loop, one that takes the Vec over (sink), an
#      `inout` handle, a function kept for C (--keep), a closure's body
#      (its address taken) and a module with no `main` keep the handle;
#    - at -O2 an inner loop over three Vecs reads no header in its body.
#  Then the program runs and prints what it should: an empty handle (a
#  null block) crosses as the empty handle it was.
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
SRC="$SCRIPT_DIR/vec_ctl_param.nu"

[ -x "$NURLC" ] || { echo "vec_ctl_param_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-62s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }
has() { if grep -qF -- "$2" "$1"; then note "$3" ok; else bad "$3" "no \`$2\`"; fi; }
hasre() { if grep -qE -- "$2" "$1"; then note "$3" ok; else bad "$3" "no match for \`$2\`"; fi; }
hasnt() { if grep -qF -- "$2" "$1"; then bad "$3" "found \`$2\`"; else note "$3" ok; fi; }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --keep=kept_len "$SRC") > "$WORK/a.ll" 2> "$WORK/a.err" \
    || { echo "vec_ctl_param_ir: compiling $SRC failed:"; cat "$WORK/a.err"; exit 1; }

D='i8\* nonnull dereferenceable\(24\) align 8'
Z='bitcast ([3 x i64]* @.nurl.peek.zero to i8*)'
hasre "$WORK/a.ll" "^define i64 @__nurl_fn\.dot\.ctl\($D %a\.ctl, $D %b\.ctl\) \{" "a looping body takes a borrowed Vec as its block"
hasre "$WORK/a.ll" "^define i64 @__nurl_fn\.count_byte\.ctl\($D %s\.ctl, i64 %c\) \{" "and so a String"
has   "$WORK/a.ll" 'define linkonce_odr i64 @__nurl_fn.dot(%Vec__i64 %a, %Vec__i64 %b) alwaysinline {' "what calls name keeps the handle, inlined"
hasnt "$WORK/a.ll" 'call void @llvm.assume(i1 %vc'                         "it states no assumption about the block"
has   "$WORK/a.ll" "%vc0.s = select i1 %vc0.z, i8* $Z, i8* %vc0.e"           "maps a null block to the zero block"
has   "$WORK/a.ll" '%ret.vc = call i64 @__nurl_fn.dot.ctl(i8* %vc0.s, i8* %vc1.s)' "and hands the blocks to the body"
has   "$WORK/a.ll" "%a.vz = icmp eq i8* %a.ctl, $Z"                          "the body maps the zero block back"
has   "$WORK/a.ll" '%a.vh = select i1 %a.vz, i8* null, i8* %a.ctl'          "to null"
has   "$WORK/a.ll" '%a = insertvalue %Vec__i64 undef, i8* %a.vh, 0'          "and rebuilds the handle"
hasre "$WORK/a.ll" 'call i64 @__nurl_fn\.dot\(%Vec__i64 %r[0-9]+, %Vec__i64 %r[0-9]+\)' "a call is as it was"
has   "$WORK/a.ll" 'define i64 @__nurl_fn.name_len(%String %s) {'           "a function with no loop keeps the handle"
has   "$WORK/a.ll" 'define i64 @__nurl_fn.consume(%Vec__i64 %v) {'          "and so does one that takes the Vec over"
hasnt "$WORK/a.ll" '@__nurl_fn.consume.ctl('                                 "(no body of it takes the block)"
has   "$WORK/a.ll" 'define void @__nurl_fn.fill(%Vec__i64 %v, i64 %n) {'   "and so does one that may grow it"
hasnt "$WORK/a.ll" '@__nurl_fn.fill.ctl('                                    "(its loop writes the header)"
has   "$WORK/a.ll" 'define void @__nurl_fn.grow(%Vec__i64* '                 "an inout Vec keeps its pointer"
has   "$WORK/a.ll" 'define i64 @kept_len(%Vec__i64 '                         "a --keep function keeps the handle"
hasre "$WORK/a.ll" 'call i64 @kept_len\(%Vec__i64 %r[0-9]+\)'                "and so does its call"
hasre "$WORK/a.ll" '^define i64 @__closure_[0-9]+\(i8\* %__env, %Vec__i64 %x\)' "a closure body (its address taken) keeps the handle"
hasre "$WORK/a.ll" 'call i64 %r[0-9]+\(i8\* %r[0-9]+, %Vec__i64 %r[0-9]+\)' "and so does the call through the closure"

# a library: the same functions, no main
sed '/^@ main/,$d' "$SRC" > "$WORK/lib.nu"
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/lib.nu") > "$WORK/lib.ll" 2> "$WORK/lib.err" \
    || { echo "vec_ctl_param_ir: compiling the library failed:"; cat "$WORK/lib.err"; exit 1; }
has   "$WORK/lib.ll" '@dot(%Vec__i64 %a, %Vec__i64 %b)'                     "a module with no main keeps the handle"
hasnt "$WORK/lib.ll" '.ctl('                                                 "and has no body that takes a block"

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
# at -O2 blend's inner loop loads the two elements it reads and nothing
# else: every header (data pointer, length) is read ahead of it. Before
# the handles crossed as their blocks, the second and third Vec's headers
# were reloaded there, behind the first bounds check, every iteration.
# (dot's single loop was hoisted either way: LLVM peels it.)
# shellcheck disable=SC2086  # (a flag list)
if "$CLANG" -O2 -S -emit-llvm $OPAQUE_FLAGS -Wno-override-module "$WORK/a.ll" -o "$WORK/a.opt.ll" > "$WORK/opt.log" 2>&1; then
    loads=$(awk '/^define .*@__nurl_fn\.blend\.ctl\(/ { on = 1 } on && /^[A-Za-z0-9_.]+:/ { blk = $1 } on && / = phi / && blk ~ /^loop_body/ { inl = 1 } on && inl && /^loop_exit/ { print n + 0; exit } on && inl && / = load / { n++ } on && /^}/ { print "none"; exit }' "$WORK/a.opt.ll")
    if [ "$loads" = 2 ]; then note "blend's inner loop at -O2 loads the elements, no header" ok
    else bad "blend's inner loop at -O2 loads the elements, no header" "${loads:-no function} loads"; fi
else
    bad "the module optimises" "$(tail -3 "$WORK/opt.log")"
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
    elif [ "$out" = "35 0 0 5 12 3 7 6 4 9 41 2 5 " ]; then note "the program exits 0 and prints 35 0 0 5 12 3 7 6 4 9 41 2 5" ok
    else bad "the program's output" "$out"; fi
else
    bad "the program builds" "$(tail -3 "$WORK/build.log")"
fi

[ "$fails" -eq 0 ] && { echo "vec_ctl_param_ir: all checks hold"; exit 0; }
echo "vec_ctl_param_ir: $fails check(s) failed"
exit 1
