#!/usr/bin/env bash
# ============================================================
#  run_tests.sh — compiler test runner with PER-TEST golden files.
#
#  For every <name>.nu in this directory the runner produces an
#  "actual record" describing the outcome, and compares it byte-for-
#  byte against the golden file compiler/tests/outputs/<name>.txt.
#
#  Record shapes (the golden file holds exactly these lines):
#
#    normal test          should_fail_* / should_*       borrow_* / diag_*
#    ───────────          ─────────────────────────      ─────────────────
#    COMPILE OK           COMPILE FAIL                   COMPILE FAIL
#    LINK OK                                             ERRORS
#    EXIT <n>                                            <diagnostics>
#    OUTPUT
#    <stdout+stderr>
#
#    A program that compiles prints nothing: anything nurlc has to say
#    about one fails its test. (lint_* asks for warnings and keeps them.)
#
#  Why per-test goldens (vs the old monolithic correct.txt):
#    * a drifting test touches ONE file — diffs are surgical and
#      reviewable, never a 5000-line rebaseline.
#    * adding / deleting a test is adding / deleting one golden.
#    * tests run fully in PARALLEL with zero shared mutable state,
#      so the wall-clock cost is (slowest test), not the sum.
#
#  Regression safety net:
#    * a test whose golden is MISSING fails the run (no silent gaps).
#    * a golden with no matching .nu (ORPHAN) fails the run.
#    => the golden set and the test set are kept in exact bijection.
#
#  Usage:
#    run_tests.sh                 # check against goldens (CI mode)
#    run_tests.sh --update        # (re)write goldens from actual
#    run_tests.sh --update NAME…  # update only the named tests
#    NURL_TEST_JOBS=N             # parallelism (default: nproc)
#    NURL_TEST_SHARD=i/n          # only the i-th of n round-robin shards
#    NURL_TEST_SHARD=i-j/n        # the i-th to the j-th of them
#    NURL_TEST_FAULTS="eintr:1 …" # a program that passes runs again under each
#                                 # (tools/fuzz/faults.sh sets it)
#
#  Artifacts are retained under a unique build/tests/run.* directory, printed
#  at startup; the newest $NURL_TEST_KEEP_RUNS (default 3) earlier runs are
#  kept and older ones removed as a run starts (never one still running).
#  Independent invocations, even of the same tests, never overwrite each
#  other's compiler output, binaries, scratch data or worker records.
#
#  Exit code: 0 iff every test matches its golden, no failures, no
#  missing goldens and no orphans. 1 otherwise. 2 on setup error.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Tests that `$`-import a helper module spell the path repo-root-relative
# (e.g. `$ \`compiler/tests/foo_mod.nu\``). nurlc resolves imports against
# the CWD, so anchor it to the repo root — the runner now works from any
# directory, not only when invoked from root (as build.sh does).
cd "$ROOT_DIR" || { echo "ERROR: cannot cd to $ROOT_DIR" >&2; exit 2; }

NURLC="${NURLC_OVERRIDE:-$ROOT_DIR/build/nurlc}"
RUNTIME="$ROOT_DIR/stdlib/runtime.o"
OUTDIR="$SCRIPT_DIR/outputs"
# Shared helper is loaded before allocating the compiler probe path.
. "$SCRIPT_DIR/test_harness.sh"
WORKDIR=$(create_test_workdir "$ROOT_DIR/build/tests") || exit 2
hold_test_workdir "$WORKDIR"
printf 'Artifacts: %s\n' "$WORKDIR"

UPDATE=0
declare -a ONLY=()
for arg in "$@"; do
    case "$arg" in
        --update) UPDATE=1 ;;
        -*)       echo "unknown flag: $arg" >&2; exit 2 ;;
        *)        ONLY+=("$arg") ;;
    esac
done

if [[ ! -x "$NURLC" ]]; then
    echo "ERROR: nurlc not found at $NURLC — run ./build.sh" >&2
    exit 2
fi
if [[ ! -f "$RUNTIME" ]]; then
    echo "ERROR: runtime.o not found at $RUNTIME" >&2
    exit 2
fi
if [[ "${NURL_SAN:-0}" == "1" ]]; then
    echo "NURL_SAN=1 — use ./compiler/tests/run_san_tests.sh for sanitized runs." >&2
    exit 2
fi

CLANG="${CLANG:-clang}"
if ! command -v "$CLANG" &>/dev/null; then
    for c in /usr/lib/llvm/bin/clang /usr/local/bin/clang; do
        [ -x "$c" ] && CLANG="$c" && break
    done
fi
if ! command -v "$CLANG" &>/dev/null; then
    echo "ERROR: clang not found" >&2
    exit 2
fi

# Opaque-pointer capability, asked of the compiler rather than inferred
# from its version string — see the long note in build.sh for why the
# version number lies on macOS. build.sh has already gated the build on
# this; here it only needs to reach the per-test link, since a corpus
# whose every test fails to compile is not a useful diagnosis.
OPAQUE_FLAGS=""
_probe_ll="$WORKDIR/.opaque_probe.ll"
mkdir -p "$WORKDIR"
printf 'declare void @nurl_opaque_probe(i8*, ptr)\n' > "$_probe_ll"
if ! "$CLANG" -c "$_probe_ll" -o /dev/null >/dev/null 2>&1; then
    OPAQUE_FLAGS="-Xclang -opaque-pointers"
fi
rm -f "$_probe_ll"

# A program is built as nurl.sh builds it: in one pass, from a module that keeps
# its names to itself, with the runtime's machine code (nurl.sh, "One pass"),
# where build.sh made what that takes and this clang is the one that made it.
# NURL_LTO=thin, or any other value, has all of them linked with its bitcode.
ONE_PASS=""
_rt="${RUNTIME%.o}"
if [[ -z "${NURL_LTO:-}" && -f "$_rt.hot.bc" && -f "$_rt.native.o" && -f "$_rt.cc" ]] \
   && [[ "$("$CLANG" --version 2>/dev/null | head -1)" == "$(cat "$_rt.cc")" ]]; then
    ONE_PASS="--whole-program"
fi
build_program() {  # ll bin
    if [[ -n "$ONE_PASS" ]]; then
        test_object "$1" "$2.o" "$CLANG" -O3 -ffunction-sections \
            -Xclang -mlink-builtin-bitcode -Xclang "${RUNTIME%.o}.hot.bc" $OPAQUE_FLAGS || return 1
        "$CLANG" -Wl,--as-needed -Wl,--gc-sections "$2.o" "${RUNTIME%.o}.native.o" $LINK_LIBS -o "$2"
        local rc=$?
        rm -f "$2.o"
        return $rc
    fi
    "$CLANG" -O2 -flto $OPAQUE_FLAGS "$1" "$RUNTIME" $LINK_LIBS -o "$2"
}

# Per-feature link flags — resolved once, shared by every worker.
# Programs that don't pull in the matching stdlib module link fine
# either way; these just satisfy the symbols when something does.
feature_libs() {  # sentinel-file  pkg-config-name  fallback-flags
    [[ -f "$ROOT_DIR/stdlib/$1" ]] || return 0
    if command -v pkg-config &>/dev/null && pkg-config --exists "$2" 2>/dev/null; then
        pkg-config --libs "$2"
    else
        printf '%s' "$3"
    fi
}
CURL_LIBS=$(feature_libs runtime.curl    libcurl "-lcurl")
OPENSSL_LIBS=$(feature_libs runtime.openssl openssl "-lssl -lcrypto")
SQLITE3_LIBS=$(feature_libs runtime.sqlite3 sqlite3 "-lsqlite3")
PQ_LIBS=$(feature_libs runtime.pq        libpq   "-lpq")
ZLIB_LIBS=$(feature_libs runtime.z       zlib    "-lz")
ZSTD_LIBS=$(feature_libs runtime.zstd    libzstd "-lzstd")

DL_LIB=""
case "$(uname -s)" in Linux) DL_LIB="-ldl" ;; esac
LINK_LIBS="$(printf '%s' "-lm -lpthread $DL_LIB $CURL_LIBS $OPENSSL_LIBS $SQLITE3_LIBS $PQ_LIBS $ZLIB_LIBS $ZSTD_LIBS" | tr -s ' ' | sed 's/ *$//')"

# Which tests this host can run at all — network, optional native libs,
# platform APIs, helper modules. Shared verbatim with run_san_tests.sh;
# see test_skips.sh for why it does not live here any more.
# shellcheck source=compiler/tests/test_skips.sh
. "$SCRIPT_DIR/test_skips.sh"

MAX_OUT_LINES="${MAX_OUT_LINES:-200}"
# A healthy test finishes in well under a second; the timeout only
# exists to catch a genuine hang. Kept generous so it never fires
# spuriously on a slow process *start* when many parallel clang/LTO
# jobs are saturating the CPU (heavy-link tests pull in
# libcurl/openssl/pq/sqlite, inflating loader cost under contention).
TIMEOUT="${TIMEOUT:-60}"
JOBS="${NURL_TEST_JOBS:-$(nproc 2>/dev/null || echo 4)}"

init_test_harness || exit 2
init_test_objects "$CLANG" ${ONE_PASS:+"${RUNTIME%.o}.hot.bc"} || exit 2

mkdir -p "$OUTDIR" "$WORKDIR"

# Append out_file to dst, capping lines to avoid runaway-output
# golden explosions.
append_capped() {
    local dst="$1" out_file="$2" lines
    lines=$(wc -l < "$out_file")
    if [[ $lines -le $MAX_OUT_LINES ]]; then
        cat "$out_file" >> "$dst"
    else
        head -n "$MAX_OUT_LINES" "$out_file" >> "$dst"
        printf '[... %d more lines truncated ...]\n' "$((lines - MAX_OUT_LINES))" >> "$dst"
    fi
}

# Strip the absolute repo-root prefix so records are checkout-portable.
# Strip the absolute repo root from a captured file so diagnostics compare
# path-stable against the golden. `sed -i` is NOT portable — GNU edits in
# place, but BSD sed (FreeBSD, macOS) requires a backup-suffix argument and
# otherwise mis-parses the script as the suffix (this silently left paths
# unstripped on FreeBSD). Write to a temp file and move it back instead.
# Rewrite absolute paths to repo-relative, and collapse this invocation's
# own artifact directory. WORKDIR is build/tests/run.<random> so concurrent
# runners cannot overwrite each other; that random name must never reach a
# golden, or the golden can never match again (the Windows runner records
# argv[0], which is exactly such a path). Both runners honour the rule.
WORKDIR_LEAF=$(basename "$WORKDIR")
strip_root() {
    sed -e "s|$ROOT_DIR/||g" -e "s|build/tests/$WORKDIR_LEAF/|build/tests/|g" \
        "$1" > "$1.sr" && mv -f "$1.sr" "$1"
}

# The program `bin` of test `name`, its output to `out`; its exit status. What
# follows is set in its environment. Each run has its OWN scratch dir so
# relative-path file side effects (a test writing `out.txt`, creating `pkg/`,
# …) can never collide with a sibling running concurrently. The binary is
# hard-linked in and invoked as `./$name` so argv[0] stays exactly `./$name`
# (some tests print it) — a copy-free link, falling back to cp across
# filesystems.
# -k: plain `timeout` only sends SIGTERM, which a test spinning in a tight
# loop can ignore indefinitely — such leftovers have been found burning a core
# each 12 hours after their run. Declaring a hang is not the same as ending it.
# The program's stderr joins its stdout in `$out`; `timeout`'s own does not: on
# a host that dumps core (a container's piped core_pattern ignores `ulimit -c`)
# it adds "the monitored command dumped core" after a test that aborts (oom_*:
# the runtime's out-of-memory report), whose record is EXIT 134 and the
# program's output on every host. (`exec` keeps argv[0] `./$name` and the
# process timeout signals the test's own.)
run_program() {  # name bin out [VAR=value…]
    local name="$1" bin="$2" out="$3" rundir="$WORKDIR/run/$1" code
    shift 3
    rm -rf "$rundir"; mkdir -p "$rundir"
    ln "$bin" "$rundir/$name" 2>/dev/null || cp "$bin" "$rundir/$name"
    ( cd "$rundir" && $TIMEOUT_CMD ${TIMEOUT_CMD:+-k 5s "${TIMEOUT}s"} /bin/sh -c 'p="$0"; exec ${1:+env "$@"} "$p" 2>&1' "./$name" "$@" > "$out" ) 2>/dev/null
    code=$?
    rm -rf "$rundir"
    return "$code"
}

# ── run_one <name> ──────────────────────────────────────────────
#   Produces $WORKDIR/$name.actual (the record) and prints a single
#   verdict token to stdout: PASS | FAIL | MISSING | UPDATED | SKIP.
#   On FAIL it also writes $WORKDIR/$name.diff for the report.
run_one() {
    local name="$1"
    local src="$SCRIPT_DIR/$name.nu"
    local ll="$WORKDIR/$name.ll"
    local bin="$WORKDIR/$name"
    local out="$WORKDIR/$name.out"
    local err="$WORKDIR/$name.err"
    local act="$WORKDIR/$name.actual"
    local gold="$OUTDIR/$name.txt"
    rm -f "$ll" "$bin" "$out" "$err" "$act" "$WORKDIR/$name.diff"

    if [[ -n "$(is_skipped "$name")" ]]; then echo SKIP; return; fi

    local mode code
    mode=$(test_mode "$name")
    case "$mode" in reject|compile|run) ;; *) echo "Invalid test mode: $mode" > "$WORKDIR/$name.diff"; echo FAIL; return ;; esac
    compile_test "$name" "$src" ${ONE_PASS:+"$ONE_PASS"} > "$ll" 2>"$err"
    code=$?
    if [[ "$code" != 0 && "$code" != 1 ]]; then
        printf 'Compiler failed with exit %s (timeout=%ss); see %s\n' "$code" "$NURL_COMPILE_TIMEOUT" "$err" > "$WORKDIR/$name.diff"
        echo FAIL; return
    fi
    if [[ "$mode" == reject && "$code" == 0 || "$mode" != reject && "$code" != 0 ]]; then
        printf 'Unexpected compiler exit %s for %s test; see %s\n' "$code" "$mode" "$err" > "$WORKDIR/$name.diff"
        echo FAIL; return
    fi
    if [[ "$mode" == reject ]]; then
        echo "COMPILE FAIL" > "$act"
        if [[ "$name" != should_fail_* && -s "$err" ]]; then
            strip_root "$err"; echo ERRORS >> "$act"; append_capped "$act" "$err"
        fi
    elif [[ -s "$err" && "$name" != lint_* ]]; then
        { echo "The compiler accepts the program and says something about it:"; cat "$err"; } > "$WORKDIR/$name.diff"
        echo FAIL; return
    elif [[ "$mode" == compile ]]; then
        echo "COMPILE OK" > "$act"
        if [[ -s "$err" ]]; then strip_root "$err"; echo WARNINGS >> "$act"; append_capped "$act" "$err"; fi
    else
        if ! build_program "$ll" "$bin" 2>"$err"; then
            strip_root "$err"
            { echo "COMPILE OK"; echo "LINK FAIL"; } > "$act"; append_capped "$act" "$err"
        else
            run_program "$name" "$bin" "$out"
            code=$?
            if [[ "$code" == 124 || "$code" == 137 ]]; then
                echo "Runtime timed out or was killed; see $out" > "$WORKDIR/$name.diff"
                echo FAIL; return
            fi
            { echo "COMPILE OK"; } > "$act"
            # Runtime output too: an index panic names its caller's
            # file (as compiled — absolute here), and the Windows runner
            # strips the same prefix from its output.
            strip_root "$out"
            { echo "LINK OK"; printf 'EXIT %d\n' "$code"; echo "OUTPUT"; } >> "$act"
            append_capped "$act" "$out"
        fi
    fi

    # Byte-compare AFTER stripping trailing \r — the contract .gitattributes
    # documents ("test goldens are byte-compared after \r-normalisation").
    # Goldens are checked in as LF (`compiler/tests/outputs/*.txt text eol=lf`),
    # but three HTTP tests legitimately EMIT \r\n — they golden HTTP wire
    # output — so a raw cmp can only ever match on a checkout whose goldens
    # still carry CRLF, i.e. exactly the drift that stamped every release
    # binary "-dirty". The Windows runner (run_tests.ps1) already normalises;
    # this makes the posix runner honour the same contract.
    sed 's/\r$//' "$act" > "$act.nrm" && mv -f "$act.nrm" "$act"
    if [[ "$UPDATE" == "1" ]]; then publish_test_golden "$act" "$gold" || return 1; echo UPDATED; return; fi
    if [[ ! -f "$gold" ]]; then echo MISSING; return; fi
    if ! cmp -s "$act" "$gold"; then
        diff -u "$gold" "$act" > "$WORKDIR/$name.diff" 2>/dev/null
        echo FAIL; return
    fi
    # Once more under each of NURL_TEST_FAULTS (tools/fuzz/faults.sh): the
    # kernel's rare answers must not change what the program says.
    if [[ "$mode" == run && -n "${NURL_TEST_FAULTS:-}" ]]; then
        local f
        for f in $NURL_TEST_FAULTS; do
            run_program "$name" "$bin" "$out" "FAULT=${f%%:*}" "FAULT_SEED=${f#*:}" "LD_PRELOAD=$NURL_TEST_FAULT_LIB"
            code=$?
            strip_root "$out"
            # (what comes before the run is the golden's own)
            { sed '/^LINK OK\r*$/,$d' "$gold"; echo "LINK OK"; printf 'EXIT %d\n' "$code"; echo "OUTPUT"; } > "$act"
            append_capped "$act" "$out"
            sed 's/\r$//' "$act" > "$act.nrm" && mv -f "$act.nrm" "$act"
            if ! cmp -s "$act" "$gold"; then
                { echo "under fault $f:"; diff -u "$gold" "$act"; } > "$WORKDIR/$name.diff" 2>/dev/null
                echo FAIL; return
            fi
        done
    fi
    echo PASS
}
# is_skipped and its helpers are exported by test_skips.sh itself, so a
# runner cannot half-export the predicate set and gate differently in
# the workers than in the parent.
export -f run_one build_program run_program append_capped strip_root
export ONE_PASS NURLC RUNTIME OUTDIR WORKDIR SCRIPT_DIR ROOT_DIR CLANG LINK_LIBS TIMEOUT_CMD OPAQUE_FLAGS
export MAX_OUT_LINES TIMEOUT UPDATE

# ── collect the test set ────────────────────────────────────────
shopt -s nullglob
all_tests=("$SCRIPT_DIR"/*.nu)
shopt -u nullglob
if [[ ${#all_tests[@]} -eq 0 ]]; then
    echo "ERROR: no .nu files in $SCRIPT_DIR" >&2; exit 2
fi
declare -a names=()
for src in "${all_tests[@]}"; do src="${src##*/}"; names+=("${src%.nu}"); done
IFS=$'\n' names=($(printf '%s\n' "${names[@]}" | test_order)); unset IFS

# When given explicit NAMEs, restrict to those.
if [[ ${#ONLY[@]} -gt 0 ]]; then names=("${ONLY[@]}"); fi
validate_test_selection "${names[@]}" || exit 2

# Optional sharding, so CI can spread the corpus over several runners, as
# run_san_tests.sh does: every n-th test in test_order's order, so the shards
# are close in cost and together exactly the unsharded set. (Orphan goldens
# are looked for in every shard.)
if [[ -n "${NURL_TEST_SHARD:-}" ]]; then
    if [[ ! "$NURL_TEST_SHARD" =~ ^([1-9][0-9]*)(-([1-9][0-9]*))?/([1-9][0-9]*)$ ]] \
        || (( BASH_REMATCH[1] > ${BASH_REMATCH[3]:-${BASH_REMATCH[1]}} \
              || ${BASH_REMATCH[3]:-${BASH_REMATCH[1]}} > BASH_REMATCH[4] )); then
        echo "ERROR: NURL_TEST_SHARD must be i/n or i-j/n with 1 <= i <= j <= n (got '$NURL_TEST_SHARD')" >&2; exit 2
    fi
    shard_i=${BASH_REMATCH[1]}; shard_j=${BASH_REMATCH[3]:-$shard_i}; shard_n=${BASH_REMATCH[4]}
    declare -a sharded=()
    for idx in "${!names[@]}"; do
        (( idx % shard_n >= shard_i - 1 && idx % shard_n < shard_j )) && sharded+=("${names[$idx]}")
    done
    (( ${#sharded[@]} > 0 )) || { echo "ERROR: shard $NURL_TEST_SHARD selects no tests" >&2; exit 2; }
    echo "Shard $NURL_TEST_SHARD: ${#sharded[@]} of ${#names[@]} tests"
    names=("${sharded[@]}")
fi

validate_test_selection "${names[@]}" || exit 2
printf '%s\n' "${names[@]}" > "$WORKDIR/.selected"

# ── run in parallel ─────────────────────────────────────────────
worker_status=0
printf '%s\n' "${names[@]}" \
    | xargs -P "$JOBS" -I{} bash -c 'v=$(run_one "$1") || exit; printf "%s %s\n" "$1" "$v"' _ '{}' \
    > "$WORKDIR/.verdicts" 2>"$WORKDIR/.workers.stderr" || worker_status=$?
if ! validate_test_verdicts "$WORKDIR/.selected" "$WORKDIR/.verdicts" 'PASS FAIL MISSING UPDATED SKIP' || (( worker_status != 0 )); then
    echo "ERROR: test worker protocol failed (xargs exit $worker_status); see $WORKDIR/.workers.stderr" >&2
    exit 1
fi

# ── aggregate ───────────────────────────────────────────────────
pass=0 fail=0 missing=0 updated=0 skip=0
declare -a failed=() missed=()
while read -r name verdict; do
    case "$verdict" in
        PASS)    ((pass++)) ;;
        UPDATED) ((updated++)) ;;
        SKIP)    ((skip++)) ;;
        FAIL)    ((fail++));    failed+=("$name") ;;
        MISSING) ((missing++)); missed+=("$name") ;;
    esac
done < <(LC_ALL=C sort "$WORKDIR/.verdicts")

# ── orphan goldens (golden with no matching, non-skipped test) ──
declare -a orphans=()
if [[ ${#ONLY[@]} -eq 0 ]]; then
    shopt -s nullglob
    for g in "$OUTDIR"/*.txt; do
        gname="${g##*/}"; gname="${gname%.txt}"
        if [[ ! -f "$SCRIPT_DIR/$gname.nu" ]]; then orphans+=("$gname"); fi
    done
    shopt -u nullglob
fi

# ── report ──────────────────────────────────────────────────────
status=0

if [[ "$UPDATE" == "1" ]]; then
    echo "Updated $updated golden(s); skipped $skip; failed $fail."
    for name in "${failed[@]}"; do
        echo "--- $name ---"
        cat "$WORKDIR/$name.diff" 2>/dev/null
    done
    [[ ${#orphans[@]} -gt 0 ]] && {
        echo "NOTE: ${#orphans[@]} orphan golden(s) remain (no .nu): ${orphans[*]}"
    }
    (( fail == 0 && missing == 0 && ${#orphans[@]} == 0 ))
    exit $?
fi

if [[ $fail -gt 0 ]]; then
    echo "=== $fail test(s) differ from their golden ==="
    for name in "${failed[@]}"; do
        echo; echo "--- $name ---"
        cat "$WORKDIR/$name.diff" 2>/dev/null
    done
    status=1
fi
if [[ $missing -gt 0 ]]; then
    echo
    echo "=== $missing test(s) have NO golden (run: run_tests.sh --update ${missed[*]}) ==="
    printf '  %s\n' "${missed[@]}"
    status=1
fi
if [[ ${#orphans[@]} -gt 0 ]]; then
    echo
    echo "=== ${#orphans[@]} orphan golden(s) — delete or add the .nu ==="
    printf '  %s\n' "${orphans[@]}"
    status=1
fi

echo
echo "PASS $pass · FAIL $fail · MISSING $missing · ORPHAN ${#orphans[@]} · SKIP $skip  (jobs=$JOBS)"
[[ $status -eq 0 ]] && echo "TESTS PASSED" || echo "TESTS FAILED"
exit "$status"
