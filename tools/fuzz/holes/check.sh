#!/bin/bash
# tools/fuzz/holes/check.sh — the soundness hole count.
#
# Every program here is memory-unsafe or leaks, written in SAFE code (no
# `*T`, no `nurl_alloc`, no FFI of its own). The goal is that the compiler
# rejects every one of them. For each file:
#   REJECTED  — the checker caught it (the goal);
#   HOLE      — it compiled, and ASan/LSan faulted at run time (a proven hole),
#               or the probe's own check failed (`probe check failed:` on
#               stderr: elements lost or held twice, a count wrong);
#               A probe with a `// check: default-build` line also runs
#               its default build, and a signal there is a HOLE too;
#   ACCEPTED  — it compiled and ran clean (the probe no longer reaches the
#               fault, or the fault is timing-dependent; inspect).
#   UNCHECKED — no verdict: the build failed without a compile error (a
#               missing stdlib/runtime.o, a broken toolchain), the sanitizer
#               build produced no binary (no ASan runtime, libclang_rt.asan),
#               or the run outlived HOLES_TIMEOUT (default 60 s). Counted as
#               a failure, never as rejected or clean.
#   MISMATCH  — the verdict is not the one the probe's `// map:` line
#               promises (map.sh's table): a guard now refused, or a
#               probe that runs clean where it should be refused. Or the
#               compiler refused it for its spelling, a condition with a part
#               too many (`? & a b c`): then its rule was never asked.
#               tools/check_strict_arity.sh leaves the probes to this.
# Exit status = the number of HOLEs, UNCHECKED probes and MISMATCHes
# (at most 255).
#
#   tools/fuzz/holes/check.sh                 # all probes
#   tools/fuzz/holes/check.sh drop_try_*.nu   # some
#   HOLES_JOBS=N                              # probes at once (default: CPUs)
#
# Probes are independent, so they are checked in parallel (Agora #251: one
# at a time they took 6.6 min of CI's critical path). Each writes its
# verdict line to its own file, and the report prints them in the order the
# probes were given, so it reads the same at any HOLES_JOBS.
#
# A probe is named for what it breaks (lower_snake_case, no number), and
# its leading comment block carries a `// map: rule | phase | nurlc | old id
# | note` line: tools/fuzz/holes/map.sh writes formal/corpus/map.tsv from
# those lines (Agora #212). A new probe needs no number claimed anywhere.
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
DIR="$ROOT/tools/fuzz/holes"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
limit="${HOLES_TIMEOUT:-60}"
jobs="${HOLES_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
cd "$DIR"
# (stdlib/: a probe that must sit in a directory named `stdlib` —
# trusted_by_path_substring, a program's own code there is not the trusted
# standard library.)
files=("$@"); [ ${#files[@]} -eq 0 ] && files=(*.nu stdlib/*.nu)

# check_one INDEX SOURCE LABEL: print exactly one verdict line for the probe
# at SOURCE, named LABEL (a probe's own name, or `twin:` and its name).
check_one() {
    local src="$2" f="$3" b out rc sout r rr k
    b="$TMP/$1.$(basename "$src" .nu)"
    # The sanitizer build is the one that runs, so it is the one that says
    # whether nurlc takes the probe. The default build is linked only where the
    # probe asks to have it run; of any other its module is verified (below).
    local plain=""
    grep -q '^// check: default-build' "$src" && plain=1
    if [ -n "$plain" ]; then out=$(cd "$ROOT" && ./nurl.sh "$src" "$b" 2>&1); rc=$?
    else out=$(cd "$ROOT" && NURL_SAN=1 ./nurl.sh "$src" "${b}_san" 2>&1); rc=$?; fi
    if [ $rc -ne 0 ]; then
        # Rejected means the compiler refused it: nurlc names the place in
        # a source file (`f.nu:LINE:COL: error:`). A build that failed
        # otherwise never reached the checker: with no stdlib/runtime.o, or
        # a linker that fails, every probe "was rejected" and the run
        # reported no holes.
        if grep -qE ': error: the condition (is .* is no part of it|of this .\?. ends before)' <<<"$out"; then
            echo "MISMATCH  $f: refused for the arity of a condition, not by a rule: $(grep -m1 -oE 'error: the condition .{0,90}' <<<"$out")"
        elif grep -qE '\.nu:[0-9]+:[0-9]+: error:' <<<"$out"; then
            echo "REJECTED  $f: $(grep -m1 -oE 'error: .{0,110}' <<<"$out")"
        else
            echo "UNCHECKED $f: the build failed without a compile error: $(grep -m1 -v '^\s*$' <<<"$out" | cut -c1-110)"
        fi
        return
    fi
    # A probe marked `// check: default-build` runs its default build first:
    # a fault the sanitizer's allocator hides (it aligns blocks differently
    # from malloc, so a wide vector store that faults on a block ≡ 16 mod 32
    # runs clean under it, AGORA-1066) shows only there.
    if [ -n "$plain" ]; then
        r=$(timeout "$limit" "$b" 2>&1 >/dev/null); rr=$?
        if grep -q "probe check failed" <<<"$r"; then echo "HOLE      $f: probe check failed (default build)"; return
        elif [ $rr -eq 124 ]; then echo "UNCHECKED $f: still running in the default build after ${limit} s"; return
        elif [ $rr -gt 128 ]; then echo "HOLE      $f: signal $((rr-128)) in the default build"; return; fi
    fi
    if [ -n "$plain" ]; then
        sout=$(cd "$ROOT" && NURL_SAN=1 ./nurl.sh "$src" "${b}_san" 2>&1)
    else
        sout="$out"
        # (LLVM's own verifier reads the default build's module: what clang
        # would refuse there is no verdict, as it was when it was linked)
        r=$(cd "$ROOT" && set -o pipefail && NURL_STDLIB="${NURL_STDLIB:-$ROOT}" ./build/nurlc --whole-program "$src" 2>/dev/null | verify_module 2>&1) || {
            echo "UNCHECKED $f: LLVM refuses the module of its default build: $(grep -m1 -v '^\s*$' <<<"$r" | cut -c1-110)"; return; }
    fi
    # A sanitizer build that produced no binary is no verdict either. Without
    # the ASan runtime the missing binary was run, printed no fault, and the
    # probe was counted clean.
    if [ ! -x "${b}_san" ]; then
        echo "UNCHECKED $f: the sanitizer build failed: $(grep -m1 -v '^\s*$' <<<"$sout" | cut -c1-110)"
        return
    fi
    # (A frame handed out lives on ASan's fake stack: without
    # detect_stack_use_after_return a read through it after the return
    # "runs clean".)
    # (Leaks are checked with LSan's stack and register scan off: at exit a
    # dead frame or a register still holding a pointer made a real leak
    # "reachable", so a probe passed on where codegen happened to leave it
    # (agora #532), as run_san_tests.sh explains. The probes known to leak
    # that way, each with its task, are in open/lsan_strict.txt and keep
    # the default scan until it closes.)
    local lsan="use_stacks=0:use_registers=0"
    awk -v p="$(basename "$src")" '!/^#/ && $1 == p { f = 1 } END { exit !f }' "$DIR/open/lsan_strict.txt" 2>/dev/null && lsan=""
    r=$(LSAN_OPTIONS="${LSAN_OPTIONS:+$LSAN_OPTIONS${lsan:+:}}$lsan" ASAN_OPTIONS="${ASAN_OPTIONS:+$ASAN_OPTIONS:}detect_stack_use_after_return=1" timeout "$limit" "${b}_san" 2>&1 >/dev/null); rr=$?
    # (A probe whose own check of what it holds failed — elements lost or
    # held twice, a count wrong, which no sanitizer sees — says so on stderr
    # with `probe check failed:`, and that is a hole like a fault.)
    k=$(grep -m1 -oE "heap-use-after-free|double-free|attempting free|heap-buffer-overflow|stack-use-after-return|stack-use-after-scope|stack-overflow|detected memory leaks|SEGV|runtime error|probe check failed" <<<"$r")
    # (Any other report a sanitizer stops the run with is a fault too: the
    # list above names the common ones for the verdict line, and a kind it
    # missed — an ASan stack-overflow on a write through a null handle —
    # read as "ran clean", AGORA-1062. The exit status is not the test: an
    # uncaught panic aborts, by design, and a probe may return any code.)
    [ -n "$k" ] || k=$(grep -m1 -oE "ERROR: (Address|Leak|UndefinedBehavior|Thread)Sanitizer: [a-z-]+|(Address|Leak|UndefinedBehavior|Thread)Sanitizer:DEADLYSIGNAL" <<<"$r")
    if [ -n "$k" ]; then echo "HOLE      $f: $k"
    elif [ $rr -eq 124 ]; then echo "UNCHECKED $f: still running under ASan after ${limit} s"
    else echo "ACCEPTED  $f: ran clean"; fi
}
export -f check_one
# LLVM's verifier (clang does not run it over a module it is given; where there
# is no llvm-as, that clang takes the module has to do).
LLVM_AS="${LLVM_AS:-llvm-as}"
verify_module() {
    if command -v "$LLVM_AS" >/dev/null; then "$LLVM_AS" -o /dev/null -
    else "${CLANG:-clang}" -x ir -c -O0 -w -o /dev/null -; fi
}
export -f verify_module
export ROOT DIR TMP limit LLVM_AS

# Every probe, then each one's elaborated twin (elab.py): its producer form
# bound by `:` first, the consumer reading the binding — the calculus's
# shape, and the path every consumer takes once producers are elaborated
# (Agora #222). A twin that faults is a hole like any other (Agora #242);
# the ones known open are listed in open/twins.txt and not run. (A probe
# listed in open/lsan_strict.txt keeps LSan's default scan, twin included.)
srcs=(); labels=()
for f in "${files[@]}"; do srcs+=("$DIR/$f"); labels+=("$f"); done
elab_failed=0
if [ -f "$DIR/elab.py" ]; then
    if twins=$(python3 "$DIR/elab.py" "$TMP/twins" "${files[@]}"); then
        for t in $twins; do srcs+=("$TMP/twins/$t"); labels+=("twin:$t"); done
    else
        elab_failed=1
    fi
fi
mkdir -p "$TMP/v"
for i in "${!srcs[@]}"; do printf '%s\t%s\t%s\0' "$i" "${srcs[$i]}" "${labels[$i]}"; done \
    | xargs -0 -P "$jobs" -n 1 bash -c 'IFS=$'"'"'\t'"'"' read -r i s f <<<"$1"; check_one "$i" "$s" "$f" > "$TMP/v/$i"' _
holes=0
unchecked=0
mismatched=0
[ $elab_failed -eq 0 ] || { echo "UNCHECKED elab.py failed: no twin was checked"; unchecked=$((unchecked+1)); }
# The verdict each probe's `// map:` line promises (the table's column 5,
# `nurlc`: `rejected` or `runs-clean`). A guard the checker starts to
# refuse, or a probe it stops refusing that still runs clean, is a change
# in what the language accepts: it fails here, not only in a hand-run
# comparison (a guard of #265's read REJECTED for a day, agora #318).
# (Read through map.sh, as the table is generated where it is read: no
# build has to have written formal/corpus/map.tsv first.)
declare -A want=()
if mtable=$(sh "$DIR/map.sh"); then
    while IFS=$'\t' read -r mname _ _ _ mverdict _; do
        want["${mname##*/}"]="$mverdict"
    done < <(tail -n +2 <<<"$mtable")
else
    echo "UNCHECKED map.sh failed: no verdict was compared with its map line"; unchecked=$((unchecked+1))
fi
for i in "${!srcs[@]}"; do
    if [ -s "$TMP/v/$i" ]; then
        line=$(cat "$TMP/v/$i")
    else
        line="UNCHECKED ${labels[$i]}: the check itself printed no verdict"
    fi
    echo "$line"
    case "$line" in
        HOLE*)      holes=$((holes+1)) ;;
        UNCHECKED*) unchecked=$((unchecked+1)) ;;
        MISMATCH*)  mismatched=$((mismatched+1)) ;;
    esac
    # (A twin has no row of its own: it is checked for holes only.)
    case "${labels[$i]}" in twin:*) continue ;; esac
    w="${want[$(basename "${labels[$i]}" .nu)]:-}"
    if [[ "$line" == REJECTED* && "$w" == runs-clean ]] || [[ "$line" == ACCEPTED* && "$w" == rejected ]]; then
        echo "MISMATCH  ${labels[$i]}: ${line%% *}, but its map line says $w"
        mismatched=$((mismatched+1))
    fi
done
echo "holes: $holes"
[ $unchecked -eq 0 ] || echo "unchecked: $unchecked (no verdict: see the UNCHECKED lines)"
[ $mismatched -eq 0 ] || echo "mismatched: $mismatched (a verdict differs from the probe's map line: see the MISMATCH lines)"
# (An exit status is one byte: 256 failures would read as success.)
n=$((holes + unchecked + mismatched)); [ $n -gt 255 ] && n=255
exit $n
