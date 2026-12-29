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
#      (its address taken), a module with no `main` and a program's own
#      `String` of the library's layout keep the handle (the inout, --keep
#      and closure ones each with a loop too: no loop alone keeps it);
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
# (build.sh exports DL_LIB; run alone, the host's: -ldl on Linux only, and
# an explicit value, empty included, stands)
if [ -z "${DL_LIB+set}" ]; then
    DL_LIB=""
    case "$(uname -s)" in Linux) DL_LIB="-ldl" ;; esac
fi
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
hasntre() { if grep -qE -- "$2" "$1"; then bad "$3" "a match for \`$2\`"; else note "$3" ok; fi; }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --keep=kept_len,kept_sum "$SRC") > "$WORK/a.ll" 2> "$WORK/a.err" \
    || { echo "vec_ctl_param_ir: compiling $SRC failed:"; cat "$WORK/a.err"; exit 1; }

D='i8\* nonnull dereferenceable\(24\) align 8'
Z='bitcast ([3 x i64]* @.nurl.peek.zero to i8*)'
hasre "$WORK/a.ll" "^define i64 @__nurl_fn\.dot\.ctl\($D %\.a\.ctl, $D %\.b\.ctl\) \{" "a looping body takes a borrowed Vec as its block"
hasre "$WORK/a.ll" "^define i64 @__nurl_fn\.count_byte\.ctl\($D %\.s\.ctl, i64 %\.c\) \{" "and so a String"
has   "$WORK/a.ll" 'define linkonce_odr i64 @__nurl_fn.dot(%Vec__i64 %.a, %Vec__i64 %.b) alwaysinline {' "what calls name keeps the handle, inlined"
hasnt "$WORK/a.ll" 'call void @llvm.assume(i1 %vc'                         "it states no assumption about the block"
has   "$WORK/a.ll" "%vc0.s = select i1 %vc0.z, i8* $Z, i8* %vc0.e"           "maps a null block to the zero block"
has   "$WORK/a.ll" '%ret.vc = call i64 @__nurl_fn.dot.ctl(i8* %vc0.s, i8* %vc1.s)' "and hands the blocks to the body"
has   "$WORK/a.ll" "%.a.vz = icmp eq i8* %.a.ctl, $Z"                          "the body maps the zero block back"
has   "$WORK/a.ll" '%.a.vh = select i1 %.a.vz, i8* null, i8* %.a.ctl'          "to null"
has   "$WORK/a.ll" '%.a = insertvalue %Vec__i64 undef, i8* %.a.vh, 0'          "and rebuilds the handle"
A="call void @llvm.assume(i1 true) [ \"dereferenceable\"(i8* %.x.ctl, i64 24), \"dereferenceable\"(i8* %.y.ctl, i64 24), \"dereferenceable\"(i8* %.out.ctl, i64 24) ]"
# (how many of blend.ctl's loop entries the statement precedes, and how
# many times it is made; under --g a line carries `, !dbg !N`, read without;
# a loop versioned by its range checks is entered at its guard,
# `loop_check_N.rvg`, AGORA-1182; blend's two loops are one nest, copied
# whole with one guard, AGORA-1267, and the copy's inner loop,
# `loop_check_N.rv`, is entered with the statement too)
entries() { awk -v a="  $A" -v f="${2:-blend}" 'index($0, "define ") == 1 && index($0, "@__nurl_fn." f ".ctl(") { on = 1 } { l = $0; sub(/, !dbg ![0-9]+$/, "", l) } on && prev == a && l ~ /^  br label %(loop|foreach)_check_[0-9]+(\.rvg?)?$/ { lab = l; sub(/^  br label %/, "", lab); want = lab ":" } on && want != "" && l == want { n++; want = "" } on { prev = l } on && /^}/ { print n + 0; exit }' "$1"; }
made() { awk -v a="  $A" -v f="${2:-blend}" 'index($0, "define ") == 1 && index($0, "@__nurl_fn." f ".ctl(") { on = 1 } { l = $0; sub(/, !dbg ![0-9]+$/, "", l) } on && l == a { n++ } on && /^}/ { print n + 0; exit }' "$1"; }
nas=$(entries "$WORK/a.ll")
if [ "$nas" = 3 ]; then note "states its blocks where each of its loops is entered (the nest's copy's inner one too)" ok
else bad "states its blocks where each of its loops is entered (the nest's copy's inner one too)" "${nas:-no function}"; fi
nall=$(made "$WORK/a.ll")
if [ "$nall" = 3 ]; then note "and nowhere else (no back edge)" ok
else bad "and nowhere else (no back edge)" "${nall:-no function} assumptions"; fi
# an iteration (`~ x a`), not a `~ <` loop: split the same, its blocks
# stated where it is entered (`foreach_check_N`)
hasre "$WORK/a.ll" "^define i64 @__nurl_fn\.weigh\.ctl\($D %\.a\.ctl, $D %\.w\.ctl\) \{" "a body whose only loop is an iteration takes its blocks"
AB="$A"; A="call void @llvm.assume(i1 true) [ \"dereferenceable\"(i8* %.a.ctl, i64 24), \"dereferenceable\"(i8* %.w.ctl, i64 24) ]"
nw=$(entries "$WORK/a.ll" weigh); nwa=$(made "$WORK/a.ll" weigh)
if [ "$nw" = 1 ] && [ "$nwa" = 1 ]; then note "and states them where the iteration is entered" ok
else bad "and states them where the iteration is entered" "${nw:-no function} entries, ${nwa:-no} assumptions"; fi
A="$AB"
# with debug info (--g, and so --coverage) a branch carries `, !dbg !N`:
# the loops are entered there just the same
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --g --keep=kept_len,kept_sum "$SRC") > "$WORK/g.ll" 2> "$WORK/g.err" \
    || { echo "vec_ctl_param_ir: compiling $SRC with --g failed:"; cat "$WORK/g.err"; exit 1; }
hasre "$WORK/g.ll" '^  br label %loop_check_[0-9]+, !dbg ' "(under --g, a branch carries its location)"
ng=$(entries "$WORK/g.ll"); nga=$(made "$WORK/g.ll")
if [ "$ng" = 2 ] && [ "$nga" = 2 ]; then note "and under --g its blocks are stated where its loops are entered" ok
else bad "and under --g its blocks are stated where its loops are entered" "${ng:-no function} entries, ${nga:-no} assumptions"; fi
hasre "$WORK/a.ll" 'call i64 @__nurl_fn\.dot\(%Vec__i64 %r[0-9]+, %Vec__i64 %r[0-9]+\)' "a call is as it was"
has   "$WORK/a.ll" 'define i64 @__nurl_fn.name_len(%String %.s) {'           "a function with no loop keeps the handle"
has   "$WORK/a.ll" 'define i64 @__nurl_fn.consume(%Vec__i64 %.v) {'          "and so does one that takes the Vec over"
hasnt "$WORK/a.ll" '@__nurl_fn.consume.ctl('                                 "(no body of it takes the block)"
has   "$WORK/a.ll" 'define void @__nurl_fn.fill(%Vec__i64 %.v, i64 %.n) {'   "and so does one that may grow it"
hasnt "$WORK/a.ll" '@__nurl_fn.fill.ctl('                                    "(its loop writes the header)"
has   "$WORK/a.ll" 'define void @__nurl_fn.grow(%Vec__i64* '                 "an inout Vec keeps its pointer"
has   "$WORK/a.ll" 'define i64 @__nurl_fn.inout_sum(%Vec__i64* '            "and so does one read in a loop"
hasnt "$WORK/a.ll" '@__nurl_fn.inout_sum.ctl('                               "(no body of it takes a block)"
has   "$WORK/a.ll" 'define i64 @kept_len(%Vec__i64 '                         "a --keep function keeps the handle"
hasre "$WORK/a.ll" 'call i64 @kept_len\(%Vec__i64 %r[0-9]+\)'                "and so does its call"
has   "$WORK/a.ll" 'define i64 @kept_sum(%Vec__i64 %.v) nobuiltin {'                    "and a --keep function with a loop"
hasnt "$WORK/a.ll" '@kept_sum.ctl('                                          "(no body of it takes a block)"
hasre "$WORK/a.ll" '^define i64 @__closure_[0-9]+\(i8\* %__env, %Vec__i64 %\.x\)' "a closure body (its address taken) keeps the handle"
hasre "$WORK/a.ll" '^define i64 @__closure_[0-9]+\(i8\* %__env, %Vec__i64 %\.q\)' "and so does one with a loop"
hasntre "$WORK/a.ll" '@__closure_[0-9]+\.ctl\('                            "(no closure body takes a block)"
hasre "$WORK/a.ll" 'call i64 %r[0-9]+\(i8\* %r[0-9]+, %Vec__i64 %r[0-9]+\)' "and so does the call through the closure"

# a library: the same functions, no main
sed '/^@ main/,$d' "$SRC" > "$WORK/lib.nu"
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/lib.nu") > "$WORK/lib.ll" 2> "$WORK/lib.err" \
    || { echo "vec_ctl_param_ir: compiling the library failed:"; cat "$WORK/lib.err"; exit 1; }
has   "$WORK/lib.ll" '@dot(%Vec__i64 %.a, %Vec__i64 %.b)'                     "a module with no main keeps the handle"
hasnt "$WORK/lib.ll" '.ctl('                                                 "and has no body that takes a block"

# a program's own `String` of the same layout, a pointer to anything (here
# a 3-byte literal), is no handle: only the library's String and Vec have a
# 24-byte control block to state
cat > "$WORK/own.nu" <<'NU'
: String { s ptr }
@ count String t i n → i {
    : ~ i k 0
    : ~ i c 0
    ~ < k n {
        ? != ( strlen . t ptr ) 0 { = c + c 1 } {}
        = k + k 1
    }
    ^ c
}
@ main → i {
    : String t @ String { `ab` }
    ^ ( count t 3 )
}
NU
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/own.nu") > "$WORK/own.ll" 2> "$WORK/own.err" \
    || { echo "vec_ctl_param_ir: compiling own.nu failed:"; cat "$WORK/own.err"; exit 1; }
has   "$WORK/own.ll" 'define i64 @__nurl_fn.count(%String %.t, i64 %.n) {'    "a program's own one-pointer String keeps the aggregate"
hasnt "$WORK/own.ll" '.ctl('                                                 "(no body of it takes a block)"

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
# at -O2 no read of a header (a load from a block parameter `%x.ctl`, or
# from a getelementptr of one) is left in blend's innermost loops: each is
# read ahead of them, once a row. Before the handles crossed as their
# blocks, the second and third Vec's headers were reloaded behind the first
# bounds check, every iteration; and from LLVM 21 on, without the
# assumption each loop entry states, the parameter's `dereferenceable`
# alone did not lift them past that check (it holds at entry only). A
# block's loop depth is the number of back edges (a branch to a block at or
# above it) whose span holds it; the vectoriser may add a loop, so what is
# counted is where the header reads are, not the loads (a heuristic: depth
# is read from the blocks' layout, and a header read is a load from a block
# parameter or an address made from one by GEPs). The rule: no header
# read in any loop inside the row loop (depth 2 or more, each of them, not
# only the deepest); the row loop (depth 1) reads them once a row.
# (dot's single loop was hoisted either way: LLVM peels it.)
# shellcheck disable=SC2086  # (a flag list)
if "$CLANG" -O2 -S -emit-llvm $OPAQUE_FLAGS -Wno-override-module "$WORK/a.ll" -o "$WORK/a.opt.ll" > "$WORK/opt.log" 2>&1; then
    hdr=$(awk '
        /^define .*@__nurl_fn\.blend\.ctl\(/ { on = 1; nb = 1; pos["entry"] = 1; next }
        on && /^}/ { on = 0; next }
        !on { next }
        /^[A-Za-z0-9_.]+:/ { nb++; b = $1; sub(/:$/, "", b); pos[b] = nb; next }
        / = getelementptr / && match($0, /, ptr %[A-Za-z0-9_.]+,/) {
            # (an address into a block: a GEP of a `.ctl` parameter, or of
            # such an address, any number deep)
            a = substr($0, RSTART + 6, RLENGTH - 7)
            if (a ~ /\.ctl$/ || (a in g)) { split($0, d, " = "); sub(/^ +/, "", d[1]); g[d[1]] = 1 }
            next
        }
        / = load / && match($0, /, ptr %[A-Za-z0-9_.]+/) {
            a = substr($0, RSTART + 6, RLENGTH - 6)
            if (a ~ /\.ctl$/ || (a in g)) { nh++; hb[nh] = nb }
            next
        }
        /^  br / {
            r = $0
            while (match(r, /label %[A-Za-z0-9_.]+/)) { ne++; ef[ne] = nb; et[ne] = substr(r, RSTART + 7, RLENGTH - 7); r = substr(r, RSTART + RLENGTH) }
        }
        END {
            for (e = 1; e <= ne; e++) { t = pos[et[e]]; if (t && t <= ef[e]) { nl++; lh[nl] = t; ll[nl] = ef[e] } }
            for (k = 1; k <= nb; k++) { dp = 0; for (l = 1; l <= nl; l++) if (lh[l] <= k && k <= ll[l]) dp++; dep[k] = dp; if (dp > mx) mx = dp }
            for (h = 1; h <= nh; h++) if (dep[hb[h]] >= 2) bad++
            print nh + 0, bad + 0, mx + 0
        }' "$WORK/a.opt.ll")
    set -- $hdr
    if [ "${1:-0}" -ge 3 ] && [ "${2:-1}" = 0 ] && [ "${3:-0}" -ge 2 ]; then note "blend's inner loops at -O2 read no header, each read ahead" ok
    else bad "blend's inner loops at -O2 read no header, each read ahead" "${2:-?} of ${1:-?} header reads inside the row loop (${3:-?} loop levels)"; fi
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
        -lm -lpthread $DL_LIB $FEATURE_LIBS -o "$WORK/prog" > "$WORK/build.log" 2>&1; then
    "$WORK/prog" > "$WORK/out.txt" 2>&1
    rc=$?
    out="$(tr '\n' ' ' < "$WORK/out.txt")"
    if [ "$rc" -ne 0 ]; then bad "the program exits 0" "exit $rc: $out"
    elif [ "$out" = "35 0 0 5 12 3 7 6 4 9 41 2 5 3 0 0 35 6 6 6 " ]; then note "the program exits 0 and prints 35 0 0 5 12 3 7 6 4 9 41 2 5 3 0 0 35 6 6 6" ok
    else bad "the program's output" "$out"; fi
else
    bad "the program builds" "$(tail -3 "$WORK/build.log")"
fi

[ "$fails" -eq 0 ] && { echo "vec_ctl_param_ir: all checks hold"; exit 0; }
echo "vec_ctl_param_ir: $fails check(s) failed"
exit 1
