#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/vec_range_version_ir.sh — a `~ <` loop whose Vec
#  accesses index the counter plus an offset fixed for the loop runs as a
#  copy without their checks, entered only when every index the loop can
#  form is inside its Vec (AGORA-1182):
#    - the loop's entry goes to a guard, `loop_check_N.rvg`, that reads
#      the counter's first value, the bound and each Vec's length, and
#      branches to the copy, `loop_check_N.rv`, or to the loop as it was;
#    - the copy reads or writes a scalar element as it is, with no call
#      and no check (fsum: an f64), and tells any other access, by
#      `llvm.assume`, that its index is below the length the guard read
#      (bsum: a bool), and only when nothing in the loop can change a
#      length (shrink: its access stays a call that checks) (AGORA-1276);
#    - an index read from another Vec keeps its check (gather: one of its
#      two accesses is read in place), and a counter that steps by 2 is
#      not copied (every_other);
#    - the module verifies, and every name of a copy is its own;
#    - at -O2 no index check is left in a copy (each function keeps its
#      original loop's).
#  Then the program runs at -O2 and prints what it should — the guard of
#  first_at_least fails (its bound is past the end) and the loop as it was
#  returns in range — and a loop that shrinks its Vec as it goes is copied
#  and still stops at the first index past the new end. A function of the
#  program's own named `vec_at_loc__w` is no Vec access: its loop is not
#  copied; nor is a loop over a generic `Vec` of the program's own (its
#  instance spelled `%Vec__i64` like the library's); nor is a loop with a
#  label that a struct of the program's own is named like (`loop_body_2`).
#
#  A row-major column, the counter times a stride plus an offset, is
#  copied too (AGORA-1198): its guard bounds the counter, the stride and
#  the offsets by 2^30 and tests the column's first and last index.
#
#  A loop nest is copied whole, its one guard ahead of the outer head,
#  each index tested by its range over every counter (AGORA-1267: paint,
#  block_find); a nest that calls a function of the program's has its
#  inner loop copied alone (paint_weighted, and a function the program
#  keeps under a `stdlib/` of its own); a `~ <=` loop is copied
#  (sum_to); and an index bounded by what the branches on the way to its
#  access say, a remainder and an `&&` of compares (spread); and an
#  index the loop keeps in a range, the guard testing where it starts
#  (wrap_sum). An access the guard does not take adds no test to it
#  (gather_guarded: its copy stays at -O2), and a nest whose outer read the
#  guard cannot bound leaves its inner loop to be copied alone (rows_sum).
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
case "$NURLC" in /*) ;; */*) NURLC="$PWD/$NURLC" ;; esac
CLANG="${CLANG:-clang}"
if [ -z "${DL_LIB+set}" ]; then
    DL_LIB=""
    case "$(uname -s)" in Linux) DL_LIB="-ldl" ;; esac
fi
SRC="$SCRIPT_DIR/vec_range_version.nu"

[ -x "$NURLC" ] || { echo "vec_range_version_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-62s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }
eq() { if [ "$2" = "$3" ]; then note "$1" ok; else bad "$1" "$2, not $3"; fi; }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$SRC") > "$WORK/a.ll" 2> "$WORK/a.err" \
    || { echo "vec_range_version_ir: compiling $SRC failed:"; cat "$WORK/a.err"; exit 1; }

# fn <file> <name>: the body of @__nurl_fn.<name>.ctl, the function's body
# when it borrows a Vec in a loop (AGORA-1165), else of @__nurl_fn.<name>
fn() {
    if grep -qF "@__nurl_fn.$2.ctl(" "$1"; then set -- "$1" "$2.ctl"; fi
    awk -v f="@__nurl_fn.$2(" 'index($0, "define ") == 1 && index($0, f) { on = 1 } on { print } on && /^}/ { exit }' "$1"
}
cnt() { grep -cE -- "$2" "$1"; }
# an access the copy reads or writes in place, its element's address taken
# from the data pointer (AGORA-1276); one the copy states, an assume
DIRECT='^  %r[0-9]+ = call i8\* @nurl_vctl_data\(i8\* %r[0-9]+\)$'
STATED='^  call void @llvm.assume\(i1 %r[0-9]+\)$'

for f in fill sum_prev first_at_least gather col_sum col_find paint block_find paint_weighted sum_to spread wrap_sum gather_guarded rows_sum fsum bsum scale first_plus; do
    fn "$WORK/a.ll" "$f" > "$WORK/$f.ll"
    eq "$f: one guard" "$(cnt "$WORK/$f.ll" '^loop_check_[0-9]+\.rvg:$')" 1
    case "$f" in paint|block_find) heads=2 ;; *) heads=1 ;; esac
    eq "$f: one copy ($heads loop head(s))" "$(cnt "$WORK/$f.ll" '^loop_check_[0-9]+\.rv:$')" "$heads"
    eq "$f: the entry branches to the guard" "$(cnt "$WORK/$f.ll" '^  br label %loop_check_[0-9]+\.rvg$')" 1
    case "$f" in scale) nl=3 ;; *) nl=1 ;; esac
    eq "$f: the guard reads the length ($nl Vec(s))" "$(cnt "$WORK/$f.ll" '= call i64 @nurl_vctl_get\(i8\* %r[0-9]+, i64 1\)$')" "$nl"
    eq "$f: the guard picks the copy or the loop" "$(cnt "$WORK/$f.ll" '^  br i1 %r[0-9]+, label %(loop_check_[0-9]+)\.rv, label %loop_check_[0-9]+$')" 1
done
eq "fill: its one access is read in place" "$(cnt "$WORK/fill.ll" "$DIRECT")" 1
eq "sum_prev: its one access is read in place" "$(cnt "$WORK/sum_prev.ll" "$DIRECT")" 1
eq "gather: the index list's access is read in place, the lookup not" "$(cnt "$WORK/gather.ll" "$DIRECT")" 1
eq "gather: both accesses are in the copy" "$(awk '/^loop_check_[0-9]+\.rv:$/{on=1} on && /^loop_check_[0-9]+:$/{on=0} on && /@__nurl_fn\.vec_at_loc__i64\(|@nurl_vctl_data\(/{n++} END{print n+0}' "$WORK/gather.ll")" 2
eq "fsum (an f64 element): no assume" "$(cnt "$WORK/fsum.ll" "$STATED")" 0
eq "fsum: the element is loaded as a double" "$(cnt "$WORK/fsum.ll" '= load double, double\* %r[0-9]+, !tbaa !94$')" 1
eq "scale: a double stored in place" "$(cnt "$WORK/scale.ll" '^  store double %r[0-9]+, double\* %r[0-9]+, !tbaa !94$')" 1
eq "scale: a float stored in place" "$(cnt "$WORK/scale.ll" '^  store float %r[0-9]+, float\* %r[0-9]+, !tbaa !94$')" 1
eq "scale: a number stored in place as it is" "$(cnt "$WORK/scale.ll" '^  store i64 7, i64\* %r[0-9]+, !tbaa !94$')" 1
eq "scale: no assume" "$(cnt "$WORK/scale.ll" "$STATED")" 0
eq "first_plus: the read the guard takes is in place" "$(cnt "$WORK/first_plus.ll" "$DIRECT")" 1
eq "first_plus: lut[0] stays a call that checks" "$(awk '/^loop_check_[0-9]+\.rv:$/{on=1} on && /^loop_check_[0-9]+:$/{on=0} on && /@__nurl_fn\.vec_at_loc__i64\(/{n++} END{print n+0}' "$WORK/first_plus.ll")" 1
eq "bsum (a bool element): its access is stated" "$(cnt "$WORK/bsum.ll" "$STATED")" 1
eq "bsum: and read in place nowhere" "$(cnt "$WORK/bsum.ll" "$DIRECT")" 0
for f in col_sum col_find; do
    eq "$f: its one access is read in place" "$(cnt "$WORK/$f.ll" "$DIRECT")" 1
    eq "$f: the guard bounds the stride's values by 2^30" "$(cnt "$WORK/$f.ll" ' = icmp slt i64 [^,]+, 1073741824$')" 4
    eq "$f: the guard multiplies the stride" "$(awk '/\.rvg:$/{on=1} on && /^loop_check_[0-9]+\.rv:$/{on=0} on && / = mul i64 /{n++} END{print n+0}' "$WORK/$f.ll")" 2
done
for f in paint block_find; do
    eq "$f: the nest's guard is ahead of its outer head" "$(cnt "$WORK/$f.ll" '^loop_check_1\.rvg:$')" 1
    eq "$f: its one access is read in place" "$(cnt "$WORK/$f.ll" "$DIRECT")" 1
done
eq "paint_weighted (calls vec_weight, the program's): the guard is the inner loop's" "$(cnt "$WORK/paint_weighted.ll" '^loop_check_1\.rvg:$')" 0
eq "paint_weighted: its one access is read in place" "$(cnt "$WORK/paint_weighted.ll" "$DIRECT")" 1
eq "sum_to (a ~ <= loop): its one access is read in place" "$(cnt "$WORK/sum_to.ll" "$DIRECT")" 1
eq "spread (an index the branches bound): its one access is read in place" "$(cnt "$WORK/spread.ll" "$DIRECT")" 1
eq "wrap_sum (an index the loop keeps in [0, 9]): its one access is read in place" "$(cnt "$WORK/wrap_sum.ll" "$DIRECT")" 1
eq "wrap_sum: the guard tests where the index starts" "$(awk '/\.rvg:$/{on=1} on && /^loop_check_[0-9]+\.rv:$/{on=0} on && / = icmp slt i64 %r[0-9]+, 10$/{n++} END{print n+0}' "$WORK/wrap_sum.ll")" 1
eq "rows_sum (an outer offset read from a Vec): the guard is the inner loop's" "$(cnt "$WORK/rows_sum.ll" '^loop_check_1\.rvg:$')" 0
eq "spread: the guard narrows by the facts (select)" "$(awk '/\.rvg:$/{on=1} on && /^loop_check_[0-9]+\.rv:$/{on=0} on && / = select i1 /{n++} END{print (n>0)}' "$WORK/spread.ll")" 1
# A leaf called in a nest is inlined there and the nest versioned whole
# (AGORA-1276): blur calls `around` no more, its one guard is ahead of the
# outer head, the leaf's loops are in it under their own names (`.i0`),
# and both the leaf's wrapped read and blur's put are read in place.
fn "$WORK/a.ll" blur > "$WORK/blur.ll"
eq "blur: the leaf is inlined (no call of around)" "$(cnt "$WORK/blur.ll" '@__nurl_fn\.around(\.ctl)?\(')" 0
eq "blur: its loops are there, named .i0" "$(cnt "$WORK/blur.ll" '^loop_check_[0-9]+\.i0:$')" 2
eq "blur: one guard, ahead of the outer head" "$(cnt "$WORK/blur.ll" '^loop_check_1\.rvg:$')" 1
eq "blur: no other guard" "$(cnt "$WORK/blur.ll" '^loop_check_[0-9.i]+\.rvg:$')" 1
eq "blur: the wrapped read and the put, in place" "$(cnt "$WORK/blur.ll" "$DIRECT")" 2
eq "blur: the wrap's phi ranges are in the guard (empty ways left out)" "$(awk '/\.rvg:$/{on=1} on && /^loop_check_[0-9]+\.rv:$/{on=0} on && / = select i1 %r[0-9]+, i64 [^,]+, i64 9223372036854775807$/{n++} END{print (n>0)}' "$WORK/blur.ll")" 1
fn "$WORK/a.ll" sum_cells > "$WORK/sc.ll"
eq "sum_cells: the loop-free leaf cell is inlined" "$(cnt "$WORK/sc.ll" '@__nurl_fn\.cell\(')" 0
eq "sum_cells: one guard" "$(cnt "$WORK/sc.ll" '^loop_check_[0-9]+\.rvg:$')" 1
eq "sum_cells: the leaf's read and its own, in place" "$(cnt "$WORK/sc.ll" "$DIRECT")" 2
# (--slot-names: the inlined leaf's own notes go with it — its slot is the
# caller's, and a note would tie it to the leaf's binding by name and line)
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --slot-names "$SRC") > "$WORK/notes.ll" 2> /dev/null
fn "$WORK/notes.ll" sum_cells > "$WORK/scn.ll"
eq "--slot-names: sum_cells has only its own three notes" "$(cnt "$WORK/scn.ll" '; nurl\.slot ')" 3
eq "--slot-names: the leaf cell is inlined there too" "$(cnt "$WORK/scn.ll" '@__nurl_fn\.cell\(')" 0
fn "$WORK/a.ll" sum_named > "$WORK/sn.ll"
eq "sum_named: a leaf parameter spelled like a type keeps the leaf a call" "$([ "$(cnt "$WORK/sn.ll" '@__nurl_fn\.cell_named\(')" -gt 0 ] && echo called)" called
fn "$WORK/a.ll" sum_mixed > "$WORK/sm.ll"
eq "sum_mixed: the call that cannot be inlined stays" "$([ "$(cnt "$WORK/sm.ll" '@__nurl_fn\.cell_named\(')" -gt 0 ] && echo called)" called
eq "sum_mixed: the search goes on past it: cell is inlined" "$(cnt "$WORK/sm.ll" '@__nurl_fn\.cell\(')" 0
fn "$WORK/a.ll" sum_doubled > "$WORK/sd.ll"
eq "sum_doubled: doubled calls twice, a function of the program's — no leaf, still called" "$(cnt "$WORK/sd.ll" '@__nurl_fn\.doubled(\.ctl)?\(')" 1
fn "$WORK/a.ll" every_other > "$WORK/eo.ll"
eq "every_other (a step of 2): no copy" "$(cnt "$WORK/eo.ll" '\.rvg?:$')" 0
# each copy's labels and registers are defined once in the module's function
dup=$(awk 'index($0, "define ") == 1 { delete seen } /^[A-Za-z0-9_.]+:$/ { if ($0 in seen) d++; seen[$0] = 1 } /^  %[A-Za-z0-9_.]+ = / { r = $1; if (r in seen) d++; seen[r] = 1 } END { print d + 0 }' "$WORK/a.ll")
eq "no label or register is defined twice in a function" "$dup" 0

FEATURE_LIBS=""
printf 'int main(void){return 0;}\n' > "$WORK/probe.c"
for f in "sqlite3 -lsqlite3" "pq -lpq"; do
    set -- $f
    [ -f "$ROOT/stdlib/runtime.$1" ] || continue
    "$CLANG" "$WORK/probe.c" "$2" -o "$WORK/probe" > /dev/null 2>&1 && FEATURE_LIBS="$FEATURE_LIBS $2"
done
if [ -z "${OPAQUE_FLAGS+x}" ]; then
    OPAQUE_FLAGS=""
    printf 'declare void @nurl_opaque_probe(i8*, ptr)\n' > "$WORK/probe.ll"
    if ! "$CLANG" -c "$WORK/probe.ll" -o "$WORK/probe.o" > /dev/null 2>&1 \
        && "$CLANG" -Xclang -opaque-pointers -c "$WORK/probe.ll" -o "$WORK/probe.o" > /dev/null 2>&1; then
        OPAQUE_FLAGS="-Xclang -opaque-pointers"
    fi
fi
# runtime.o is bitcode from the compiler that built the toolchain; a CLANG
# that is another compiler links a runtime of its own (vec_ctl_param_ir.sh).
RUNTIME_O="$ROOT/stdlib/runtime.o"
if [ -f "$ROOT/stdlib/runtime.cc" ] && [ -f "$ROOT/stdlib/runtime.cflags" ] \
        && [ "$("$CLANG" --version 2>/dev/null | head -1)" != "$(cat "$ROOT/stdlib/runtime.cc")" ]; then
    RUNTIME_O="$WORK/runtime.o"
    # shellcheck disable=SC2046  # (runtime.cflags: a flag list)
    "$CLANG" -O2 -flto $(cat "$ROOT/stdlib/runtime.cflags") -c "$ROOT/stdlib/runtime.c" \
        -o "$RUNTIME_O" > "$WORK/runtime.log" 2>&1 \
        || { bad "a runtime for $CLANG builds" "$(tail -3 "$WORK/runtime.log")"; RUNTIME_O=""; }
fi
# build <ll> <exe>
build() {
    # shellcheck disable=SC2086  # (flag lists, split on purpose)
    "$CLANG" -O2 -flto $OPAQUE_FLAGS -Wno-override-module "$1" "$RUNTIME_O" \
        -lm -lpthread $DL_LIB $FEATURE_LIBS -o "$2" > "$WORK/build.log" 2>&1
}
if [ -z "$RUNTIME_O" ]; then :
elif build "$WORK/a.ll" "$WORK/prog"; then
    "$WORK/prog" > "$WORK/out.txt" 2>&1
    rc=$?
    out="$(tr '\n' ' ' < "$WORK/out.txt")"
    if [ "$rc" -ne 0 ]; then bad "the program exits 0" "exit $rc: $out"
    else eq "the program exits 0 and prints what it should" "$out" "1000 45 3 -1 190 20 21 480 4 -1 1017 36 8 -1 6 360 0 105 27 19 630 8 2 43 19 30780 30 552 552 828 300 "; fi
else
    bad "the program builds" "$(tail -3 "$WORK/build.log")"
fi

# At -O2 the copy's checks are gone: each function keeps the one call of
# the index panic its original loop has (gather: its two accesses in the
# loop as it was, and the lookup's in the copy, three), where the copy with
# its checks would add one more. (Without the assumes, LLVM keeps the
# copy's: 2, 2, 2 and 4.)
# shellcheck disable=SC2086  # (a flag list)
if "$CLANG" -O2 -S -emit-llvm $OPAQUE_FLAGS -Wno-override-module "$WORK/a.ll" -o "$WORK/a.opt.ll" > "$WORK/opt.log" 2>&1; then
    for e in fill:1 sum_prev:1 first_at_least:1 gather:3 col_sum:1 col_find:1 paint:1 block_find:1 paint_weighted:1 sum_to:1 spread:1 wrap_sum:1 gather_guarded:3 rows_sum:2 fsum:1 bsum:1 scale:3; do
        fn "$WORK/a.opt.ll" "${e%%:*}" > "$WORK/opt_${e%%:*}.ll"
        eq "${e%%:*} at -O2: the copy keeps no index check" \
            "$(cnt "$WORK/opt_${e%%:*}.ll" 'call .*@__nurl_fn\.__vec_index_panic_at__')" "${e#*:}"
    done
else
    bad "the module optimises at -O2" "$(tail -3 "$WORK/opt.log")"
fi

# A loop that shrinks its Vec as it goes: the guard holds at entry (the
# length is 8), so the copy runs, and its access keeps the check against
# the length it reads, which the truncate lowered to 4.
cat > "$WORK/shrink.nu" <<'NU'
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k 8 { ( vec_push [i] v k ) = k + k 1 }
    : ~ i s 0
    = k 0
    ~ < k 8 {
        = s + s ( vec_at [i] v k )
        : b cut ( vec_truncate [i] v 4 )
        = k + k 1
    }
    ( nurl_println ( nurl_str_int s ) )
    ^ 0
}
NU
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/shrink.nu") > "$WORK/s.ll" 2> "$WORK/s.err" \
    || bad "the shrinking loop compiles" "$(head -3 "$WORK/s.err")"
eq "the shrinking loop is copied" "$(cnt "$WORK/s.ll" '^loop_check_[0-9]+\.rvg:$')" 1
# (a call in it may change the length: the access stays a call that checks
# against the length it reads, AGORA-1276)
awk 'index($0, "define ") == 1 && index($0, "@_nurl_main(") { on = 1 } on { print } on && /^}/ { exit }' "$WORK/s.ll" > "$WORK/s_main.ll"
eq "and its access stays a call, stated" "$(cnt "$WORK/s_main.ll" "$STATED")" 1
eq "and is read in place nowhere" "$(cnt "$WORK/s_main.ll" "$DIRECT")" 0
if [ -z "$RUNTIME_O" ]; then :
elif build "$WORK/s.ll" "$WORK/shrink"; then
    # (the abort's report from the shell, not the program, kept out)
    rc=$( { "$WORK/shrink" > "$WORK/s.out" 2>&1; echo $?; } 2> /dev/null )
    if [ "$rc" -ne 0 ] && grep -q 'the index is 4 but the length is 4' "$WORK/s.out"; then
        note "and stops at the first index past the new end" ok
    else bad "and stops at the first index past the new end" "exit $rc: $(head -2 "$WORK/s.out" | tr '\n' ' ')"; fi
else
    bad "the shrinking loop builds" "$(tail -3 "$WORK/build.log")"
fi

# A function of the program's own spelled like the library's accessor
# (`vec_at_loc__i64`, over the library's Vec) is its own code: no access,
# so no guard and no copy, and its body runs (CodeRabbit on github#2896).
cat > "$WORK/ua.nu" <<'NU'
$ `stdlib/core/vec.nu`

@ vec_at_loc__i64 ( Vec i ) v i k s at → i { ^ + k 100 }

@ sum3 ( Vec i ) v → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k 3 {
        = s + s ( vec_at_loc__i64 v k `` )
        = k + k 1
    }
    ^ s
}

@ main → i {
    : ( Vec i ) v ( vec_zeroed [i] 3 )
    ( nurl_println ( nurl_str_int ( sum3 v ) ) )
    ^ 0
}
NU
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/ua.nu") > "$WORK/ua.ll" 2> "$WORK/ua.err" \
    || bad "the program's own vec_at_loc__i64 compiles" "$(head -3 "$WORK/ua.err")"
eq "the program's own vec_at_loc__i64: no guard" "$(cnt "$WORK/ua.ll" '^loop_check_[0-9]+\.rvg:$')" 0
if [ -z "$RUNTIME_O" ]; then :
elif build "$WORK/ua.ll" "$WORK/ua"; then
    eq "and its body runs" "$("$WORK/ua" 2>&1)" 303
else
    bad "the program's own vec_at_loc__i64 builds" "$(tail -3 "$WORK/build.log")"
fi

# A fact one-sided on a sum says nothing of its operand: the words wrap,
# so `a + 1 < 0` holds for a = 2^63 - 1 too. The loop below reaches its
# access with that a, and the access must keep its check and stop the
# program (a range read off the one-sided fact let the copy assume the
# index in range: CodeRabbit on github#2858).
cat > "$WORK/wrap.nu" <<'NU'
$ `stdlib/core/vec.nu`

@ probe ( Vec i ) v i a i n → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k n {
        ? < + a 1 0 { = s + s ( vec_at [i] v a ) } {}
        = k + k 1
    }
    ^ s
}

@ main → i {
    : ( Vec i ) v ( vec_zeroed [i] 8 )
    ( nurl_println ( nurl_str_int ( probe v 9223372036854775807 2 ) ) )
    ^ 0
}
NU
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/wrap.nu") > "$WORK/w.ll" 2> "$WORK/w.err" \
    || bad "the wrapping sum's loop compiles" "$(head -3 "$WORK/w.err")"
if [ -z "$RUNTIME_O" ]; then :
elif build "$WORK/w.ll" "$WORK/wrap"; then
    rc=$( { "$WORK/wrap" > "$WORK/w.out" 2>&1; echo $?; } 2> /dev/null )
    if [ "$rc" -ne 0 ] && grep -q 'the index is 9223372036854775807' "$WORK/w.out"; then
        note "a one-sided fact on a wrapping sum: the access keeps its check" ok
    else bad "a one-sided fact on a wrapping sum: the access keeps its check" "exit $rc: $(head -2 "$WORK/w.out" | tr '\n' ' ')"; fi
else
    bad "the wrapping sum's loop builds" "$(tail -3 "$WORK/build.log")"
fi

# A function of the program's own named like the Vec's access,
# `vec_at_loc__w`, taking a struct: its calls are no Vec access, and the
# loop over them is not copied (the guard would read the struct as a Vec's
# control block; the IR did not verify).
cat > "$WORK/own.nu" <<'NU'
: W { i a i b }
@ vec_at_loc__w W w i k s at i l i c → i { ^ + . w a k }

@ main → i {
    : W w @ W { 1 2 }
    : ~ i k 0
    : ~ i s 0
    ~ < k 10 { = s + s ( vec_at_loc__w w k `x` 1 2 )  = k + k 1 }
    ( nurl_println ( nurl_str_int s ) )
    ^ 0
}
NU
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/own.nu") > "$WORK/o.ll" 2> "$WORK/o.err" \
    || bad "a function named vec_at_loc__w compiles" "$(head -3 "$WORK/o.err")"
eq "its loop is not copied" "$(cnt "$WORK/o.ll" '^loop_check_[0-9]+\.rvg:$')" 0
if [ -z "$RUNTIME_O" ]; then :
elif build "$WORK/o.ll" "$WORK/own"; then
    eq "and the program prints what it should" "$("$WORK/own" 2>&1)" 55
else
    bad "the program with vec_at_loc__w builds" "$(tail -3 "$WORK/build.log")"
fi

# A generic `Vec` of the program's own, with a `vec_at_loc__i64` of its
# own: its instance is spelled `%Vec__i64` too, but it is no library Vec
# (__vctl_ty: the template is not core/vec.nu's), so the loop over its
# calls is not copied (the guard read field 0, an `i64`, as the control
# block; the IR did not verify). Compiled only: its drop is another matter.
cat > "$WORK/uvec.nu" <<'NU'
: Vec [T] { T a T b }
@ vec_at_loc__i64 ( Vec i ) w i k s at → i { ^ + . w a k }

@ walk ( Vec i ) w i n → i {
    : ~ i s 0
    : ~ i x 0
    ~ < x n {
        = s + s ( vec_at_loc__i64 w x `x` )
        = x + x 1
    }
    ^ s
}

@ main → i {
    : ( Vec i ) w @ ( Vec i ) { 1 2 }
    ^ ( walk w 2 )
}
NU
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/uvec.nu") > "$WORK/u.ll" 2> "$WORK/u.err" \
    || bad "a program's own generic Vec compiles" "$(head -3 "$WORK/u.err")"
eq "a program's own Vec__i64: its loop is not copied" "$(cnt "$WORK/u.ll" '^loop_check_[0-9]+\.rvg:$')" 0

# A function the program keeps under a `stdlib/` directory of its own is
# the program's, not the library's: a nest that calls it has its inner
# loop copied alone, as paint_weighted's.
mkdir -p "$WORK/app/vendor/stdlib"
printf '@ lib_weight i c → i { ^ + c 1 }\n' > "$WORK/app/vendor/stdlib/weighted.nu"
cat > "$WORK/app/main.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `vendor/stdlib/weighted.nu`

@ paint_lib ( Vec i ) fb i w i n → i {
    : ~ i s 0
    : ~ i y 0
    ~ < y n {
        : i wt ( lib_weight y )
        : ~ i x 0
        ~ < x n {
            = s + s * wt ( vec_at [i] fb + * y w x )
            = x + x 1
        }
        = y + y 1
    }
    ^ s
}

@ main → i {
    : ( Vec i ) fb ( vec_zeroed [i] 4 )
    ^ ( paint_lib fb 2 2 )
}
NU
(cd "$WORK/app" && NURL_STDLIB="$ROOT" "$NURLC" main.nu) > "$WORK/app.ll" 2> "$WORK/app.err" \
    || bad "a program's own vendor/stdlib/ file compiles" "$(head -3 "$WORK/app.err")"
eq "a program's own stdlib/ function: the nest is not copied whole" "$(cnt "$WORK/app.ll" '^loop_check_1\.rvg:$')" 0
eq "a program's own stdlib/ function: the inner loop is copied" "$(cnt "$WORK/app.ll" '^loop_check_4\.rvg:$')" 1

# A struct of the program's own named like one of the loop's labels,
# `loop_body_N`, read in that loop: the copy renames the loop's labels
# and registers wherever they are spelled, and the type `%loop_body_N` is
# spelled the same way, so such a loop is not copied. N runs over a
# range, and at least one N must be a label of the loop, or the check
# proves nothing. (A type named like a register, `r24`, is refused:
# diag_type_named_like_a_register.nu.)
hit=0; badn=""
for N in $(seq 1 12); do
    cat > "$WORK/ln.nu" <<NU
\$ \`stdlib/core/vec.nu\`
: loop_body_$N { i a i b }

@ f ( Vec i ) v i n → i {
    : ~ i k 0
    : ~ i s 0
    ~ < k n { : loop_body_$N w @ loop_body_$N { ( vec_at [i] v k ) 2 } = s + s . w a = k + k 1 }
    ^ s
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    ( nurl_println ( nurl_str_int ( f v 1 ) ) )
    ^ 0
}
NU
    (cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/ln.nu") > "$WORK/ln.ll" 2> /dev/null || { badn="$badn $N(nurlc)"; continue; }
    fn "$WORK/ln.ll" f > "$WORK/ln_f.ll"
    if grep -qE "^loop_body_$N:$" "$WORK/ln_f.ll"; then
        hit=$((hit + 1))
        [ "$(cnt "$WORK/ln_f.ll" '\.rvg:$')" = 0 ] || badn="$badn $N(copied)"
    fi
    # shellcheck disable=SC2086  # (a flag list)
    "$CLANG" -c $OPAQUE_FLAGS -Wno-override-module "$WORK/ln.ll" -o "$WORK/ln.o" > /dev/null 2>&1 || badn="$badn $N(clang)"
done
if [ "$hit" -eq 0 ]; then bad "a struct named like a label of the loop" "no N in 1..12 is such a label"
else eq "a struct named like a label of the loop: no copy, the IR verifies" "${badn:-none}" none; fi

[ "$fails" -eq 0 ] && { echo "vec_range_version_ir: all checks hold"; exit 0; }
echo "vec_range_version_ir: $fails check(s) failed"
exit 1
