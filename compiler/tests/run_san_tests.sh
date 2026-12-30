#!/usr/bin/env bash
# ============================================================
#  run_san_tests.sh — run the .nu test corpus under
#  AddressSanitizer + UndefinedBehaviorSanitizer, IN PARALLEL.
#
#  Workflow (per test, run concurrently across NURL_SAN_JOBS workers):
#     1. Compile each .nu with the freshly-built nurlc.
#     2. Link with -fsanitize=address,undefined (matching the
#        sanitized runtime.o that `./build.sh --san` produced).
#     3. Run; capture stdout (test output) and stderr (sanitizer
#        reports) separately.
#     4. Per-test verdict:
#          - PASS:        ran to completion AND stderr empty of
#                         sanitizer markers; exit matches its golden.
#          - SAN_FAIL:    stderr contains ASan/UBSan/LSan output.
#          - TIMEOUT:     the test did not finish within $TIMEOUT.
#          - COMPILE_FAIL / LINK_FAIL: as the normal runner.
#     5. Print per-test summary + grand totals + the first ~40
#        lines of each sanitizer report so you can triage without
#        diving into individual log files.
#
#  EVERY non-PASS verdict fails the run. This used to be true of
#  SAN_FAIL alone, which made the script an unreliable narrator in
#  three distinct ways, all of which read as green:
#    * a hung test writes nothing, so the sanitizer-marker scan finds
#      a clean stderr and scored it PASS — a deadlock, precisely what
#      the fiber park/unpark paths risk, was indistinguishable from
#      success;
#    * COMPILE_FAIL/LINK_FAIL were counted and printed but did not
#      affect the exit code, so a test that stopped building at all
#      was quieter than one that built and misbehaved;
#    * the borrow_* branch had its verdicts inverted — a borrow
#      violation the checker correctly rejected was labelled
#      COMPILE_FAIL, and the actual regression (checker goes silent)
#      was labelled PASS.
#  Under a sanitizer, "no output" is the shape of both perfect health
#  and total failure. Nothing may be scored on the absence of a signal
#  alone.
#
#  Parallelism mirrors run_tests.sh: a `run_one_san` function is
#  exported and fanned out with `xargs -P`. The per-test work touches
#  only $name-keyed files (.ll / bin / logs/$name.*), so there are no
#  shared-state races. Each invocation also owns a unique build/tests-san/run.*
#  directory, so concurrently running the same test never shares artifacts.
#  Default worker count is nproc; override with
#  NURL_SAN_JOBS (CI may cap it to bound peak RAM from concurrent
#  sanitizer links + sanitized processes).
#
#  Pre-req: ./build.sh --san must have been run first so that
#  stdlib/runtime.o contains the sanitizer-instrumented code.
#  This script DOES NOT rebuild — keep concerns separate.
#
#  Leak detection is ON by default (ASAN_OPTIONS=detect_leaks=1): the
#  whole corpus runs leak-clean, so a leak is a SAN_FAIL like any other
#  sanitizer report. It used to be off — the compiler's process-lifetime
#  structures and tests that exit without freeing were expected to leak —
#  until an LSan run over every test showed both expectations false: the
#  compiler's own compile leaks nothing (tools/leakgate.sh), and the three
#  leaks the corpus did show were compiler bugs. LSAN_DETECT_LEAKS=0
#  turns it off for a quick memory-safety-only pass.
#
#  The panic tests (panic_*) run a second time with ASan's quarantine
#  off (quarantine_size_mb=0), so that an address freed during a panic's
#  drain is handed out again while the drain runs, as in a release build
#  (agora #622; see run_one_san).
#
#  Which tests run here is decided by test_skips.sh, shared verbatim
#  with run_tests.sh — see that file for why it is shared.
#
#  Environment toggles:
#     NURL_SAN_JOBS=N     worker count (default nproc)
#     LSAN_DETECT_LEAKS=0 disable leak detection (default on)
#     NURL_SAN_SHARD=i/n  run only the i-th of n round-robin shards
#     TIMEOUT=N           per-test timeout in seconds
#     NURL_HTTP_TESTS=1 / NURL_NET_TESTS=1   (see test_skips.sh)
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
OUTDIR="$SCRIPT_DIR/outputs"

# Tests that `$`-import a helper module spell the path repo-root-relative,
# and nurlc resolves imports against the CWD — anchor to the repo root so
# the runner works from any directory (mirrors run_tests.sh).
cd "$ROOT_DIR" || { echo "ERROR: cannot cd to $ROOT_DIR" >&2; exit 2; }

# Environment gating (network, optional native libs, platform, helper
# modules) — one definition, shared with the normal runner.
# shellcheck source=compiler/tests/test_skips.sh
. "$SCRIPT_DIR/test_skips.sh"

NURLC="$ROOT_DIR/build/nurlc"
RUNTIME="$ROOT_DIR/stdlib/runtime.o"

if [[ ! -x "$NURLC" ]]; then
    echo "ERROR: nurlc not found at $NURLC" >&2
    echo "       Run ./build.sh --san first." >&2
    exit 2
fi
if [[ ! -f "$RUNTIME" ]]; then
    echo "ERROR: runtime.o not found at $RUNTIME" >&2
    echo "       Run ./build.sh --san first." >&2
    exit 2
fi

# Sanitizer-instrumented runtime.o has the `__asan_init` reference;
# a plain runtime.o does not. nm-grep is a cheap pre-flight check that
# saves a confusing per-test link failure later.
if ! nm "$RUNTIME" 2>/dev/null | grep -q "__asan_init\|asan_init"; then
    echo "ERROR: $RUNTIME was not built with -fsanitize=address." >&2
    echo "       Run ./build.sh --san to rebuild it." >&2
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

# Library link flags — same shape as run_tests.sh. Each is only emitted
# when build.sh dropped the corresponding sentinel.
CURL_LIBS=""
[[ -f "$ROOT_DIR/stdlib/runtime.curl" ]]   && CURL_LIBS="$(pkg-config --libs libcurl 2>/dev/null || echo -lcurl)"
OPENSSL_LIBS=""
[[ -f "$ROOT_DIR/stdlib/runtime.openssl" ]] && OPENSSL_LIBS="$(pkg-config --libs openssl 2>/dev/null || echo '-lssl -lcrypto')"
SQLITE3_LIBS=""
[[ -f "$ROOT_DIR/stdlib/runtime.sqlite3" ]] && SQLITE3_LIBS="$(pkg-config --libs sqlite3 2>/dev/null || echo -lsqlite3)"
PQ_LIBS=""
[[ -f "$ROOT_DIR/stdlib/runtime.pq" ]]      && PQ_LIBS="$(pkg-config --libs libpq 2>/dev/null || echo -lpq)"
ZLIB_LIBS=""
[[ -f "$ROOT_DIR/stdlib/runtime.z" ]]       && ZLIB_LIBS="$(pkg-config --libs zlib 2>/dev/null || echo -lz)"
ZSTD_LIBS=""
[[ -f "$ROOT_DIR/stdlib/runtime.zstd" ]]    && ZSTD_LIBS="$(pkg-config --libs libzstd 2>/dev/null || echo -lzstd)"
LINK_LIBS="-lm -lpthread $CURL_LIBS $OPENSSL_LIBS $SQLITE3_LIBS $PQ_LIBS $ZLIB_LIBS $ZSTD_LIBS"

. "$SCRIPT_DIR/test_harness.sh"
WORKDIR=$(create_test_workdir "$ROOT_DIR/build/tests-san") || exit 2
hold_test_workdir "$WORKDIR"
printf 'Artifacts: %s\n' "$WORKDIR"
LOGDIR="$WORKDIR/logs"
mkdir -p "$WORKDIR" "$LOGDIR"

# Generous on purpose. A timeout is now a hard failure, so this bound
# has exactly one job: distinguish a genuine hang from a slow test.
# Sanitized binaries run ~3× slower and every worker is competing with
# concurrent sanitizer links, so a bound tight enough to be "useful"
# would only ever buy flaky red. A real deadlock never finishes.
TIMEOUT="${TIMEOUT:-120}"
# The compile bound is the same kind of bound, for the compiler: the
# nurlc built by `build.sh --san` runs ~14× slower than the normal one
# (an allocation-heavy program under ASan), so test_harness.sh's 60 s —
# sized for the normal compiler — passed a large test as a hang.
# dst_flagship takes 3.9 s to compile normally and 54.6 s sanitized on
# an idle 4-vCPU machine, net_sim_clients 3.5 s and 42.3 s; with four
# workers on a CI runner the first went past 60 s in every merge group.
export NURL_COMPILE_TIMEOUT="${NURL_COMPILE_TIMEOUT:-300}"
JOBS="${NURL_SAN_JOBS:-$(nproc 2>/dev/null || echo 4)}"

# Leak detection on by default — see file header.
#
# When it is on, drop stack and register roots. LSan scans the exiting thread's stack
# for pointers, and by the time it runs main has already returned — so a
# dead frame that happens to still hold the pointer marks a real leak
# "reachable". Whether it does is a property of the machine: a 12-core
# dev box called async_chan clean and a 4-core CI runner called the same
# binary leaky, and the leak was real. Without this the gate is a coin
# flip that lands heads on the developer's machine. A register still
# holding the pointer does the same, so register roots go too (agora
# #532; tools/fuzz/holes/check.sh checks its probes the same way). The
# whole corpus passes with both off, so nothing here relies on either.
if [[ "${LSAN_DETECT_LEAKS:-1}" == "1" ]]; then
    export LSAN_OPTIONS="${LSAN_OPTIONS:+${LSAN_OPTIONS}:}use_stacks=0:use_registers=0"
fi
export ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=${LSAN_DETECT_LEAKS:-1}:abort_on_error=0:halt_on_error=0:print_stacktrace=1}"
export UBSAN_OPTIONS="${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=0}"

# The one definition of "a sanitizer said something": ASan
# "AddressSanitizer:", UBSan "runtime error:" /
# "UndefinedBehaviorSanitizer:", LSan "LeakSanitizer:". Checked against
# every golden in outputs/ — none contains any of these strings, so a
# match cannot be a test legitimately printing one.
SAN_MARKERS='AddressSanitizer|UndefinedBehaviorSanitizer|runtime error:|LeakSanitizer'

init_test_harness || exit 2
init_test_objects "$CLANG" || exit 2

# ── per-test worker (exported, fanned out with xargs -P) ─────────
# Echoes a single "<name> <VERDICT>" line; writes its own logs under
# $LOGDIR/$name.*  — no shared mutable state, safe to run concurrently.
run_one_san() {
    local name="$1"
    local src="$SCRIPT_DIR/$name.nu"

    if [[ -n "$(is_skipped "$name")" ]]; then echo "$name SKIP"; return; fi

    local ll="$WORKDIR/$name.ll"
    local bin="$WORKDIR/$name"
    local stdout_log="$LOGDIR/$name.stdout"
    local stderr_log="$LOGDIR/$name.stderr"
    rm -f "$LOGDIR/$name.hang"

    local mode code cerr="$LOGDIR/$name.compile.stderr"
    mode=$(test_mode "$name")
    case "$mode" in reject|compile|run) ;; *) echo "$name COMPILE_FAIL"; return ;; esac
    if [[ ! -f "$OUTDIR/$name.txt" ]]; then echo "$name COMPILE_FAIL"; return; fi
    compile_test "$name" "$src" --sanitize-address > "$ll" 2>"$cerr"
    code=$?
    if grep -qE "$SAN_MARKERS" "$cerr"; then
        cp -f "$cerr" "$stderr_log"; echo "$name SAN_FAIL"; return
    fi
    if [[ "$code" != 0 && "$code" != 1 ]]; then
        printf 'Compiler exit %s (timeout=%ss)\n' "$code" "$NURL_COMPILE_TIMEOUT" >> "$cerr"
        echo "$name COMPILE_FAIL"; return
    fi
    if [[ "$mode" == reject ]]; then
        if [[ "$code" == 1 ]]; then echo "$name PASS"; else echo "$name COMPILE_FAIL"; fi
        return
    fi
    if [[ "$code" != 0 ]]; then echo "$name COMPILE_FAIL"; return; fi
    if [[ "$mode" == compile ]]; then echo "$name PASS"; return; fi

    # shellcheck disable=SC2086
    if ! { test_object "$ll" "$bin.o" "$CLANG" -O1 -fsanitize=address,undefined -fno-omit-frame-pointer &&
           "$CLANG" -O1 -fsanitize=address,undefined -fno-omit-frame-pointer \
               "$bin.o" "$RUNTIME" $LINK_LIBS -o "$bin"; } 2>"$stderr_log"; then
        echo "$name LINK_FAIL"; return
    fi

    # The panic tests run twice: as every test does, and again with ASan's
    # quarantine off. The quarantine keeps a freed block out of malloc's
    # hands for a long while, so an address a panic's drain has freed never
    # comes back while the drain runs — and what the drain does with a
    # reused address is never seen: its record of freed addresses skipped
    # the free of a block malloc had placed at one of them, a leak in every
    # release build that this run called clean (agora #622). With the
    # quarantine off malloc hands the address straight back, as it does in
    # a release build, and LeakSanitizer sees the block.
    #
    # The oom_* tests ask for a block no allocator can serve, to see what the
    # program does when malloc answers NULL. ASan's own malloc does not
    # answer: it reports the size and stops, so the code under test never
    # runs. allocator_may_return_null=1 makes it answer NULL as libc does.
    local pass passes=("")
    [[ "$name" == panic_* ]] && passes+=("quarantine_size_mb=0")
    [[ "$name" == oom_* ]] && passes=("allocator_may_return_null=1")
    for pass in "${passes[@]}"; do
        # Each test runs in its OWN scratch dir, as in run_tests.sh: relative-path
        # file side effects (a test writing `out.txt`, creating `pkg/`, …) would
        # otherwise collide with a sibling running concurrently — every worker
        # shared one CWD here. The binary is hard-linked in and invoked as
        # `./$name` so argv[0] stays exactly `./$name` (some tests print it).
        local rundir="$WORKDIR/run/$name"
        rm -rf "$rundir"; mkdir -p "$rundir"
        ln "$bin" "$rundir/$name" 2>/dev/null || cp "$bin" "$rundir/$name"
        local rc=0
        # Run under our own watchdog rather than `timeout`, for one reason:
        # `timeout` kills the process and leaves nothing to look at, and a
        # hang reported with no evidence is only marginally better than a
        # hang scored PASS. The next reader still cannot tell a deadlock in
        # the program from one in the sanitizer's own at-exit leak check —
        # and stdout cannot settle it either, because it is a file here, so
        # a killed process loses its buffer whether or not main finished.
        # /proc answers it without gdb: "anon_pipe_read" in the main thread
        # is LeakSanitizer's stop-the-world tracer, "futex_wait" across
        # several threads is our own join. Dump that, THEN kill.
        #
        # SIGKILL, not SIGTERM: a test spinning in a tight loop with no
        # handler ignores SIGTERM for as long as the machine is up — four
        # such processes, mutation-test leftovers spinning inside
        # tcpseg_parse's option loop, were found burning a core each 12
        # hours after the run that started them. Declaring a hang is not the
        # same as ending it.
        ( cd "$rundir" && ASAN_OPTIONS="${ASAN_OPTIONS}${pass:+:$pass}" exec "./$name" >"$stdout_log" 2>"$stderr_log" ) &
        local pid=$!
        (   sleep "$TIMEOUT"
            kill -0 "$pid" 2>/dev/null || exit 0
            {   echo "hung after ${TIMEOUT}s (pid $pid) — thread states at the kill:"
                for t in /proc/"$pid"/task/*; do
                    [[ -d "$t" ]] || continue
                    printf '  tid %-8s state=%-2s wchan=%-24s comm=%s\n' \
                        "${t##*/}" \
                        "$(awk '{print $3}' "$t/stat" 2>/dev/null)" \
                        "$(cat "$t/wchan" 2>/dev/null)" \
                        "$(cat "$t/comm" 2>/dev/null)"
                done
            } >"$LOGDIR/$name.hang" 2>/dev/null
            kill -KILL "$pid" 2>/dev/null
        ) & local watchdog=$!
        wait "$pid" 2>/dev/null || rc=$?
        kill "$watchdog" 2>/dev/null; wait "$watchdog" 2>/dev/null
        # The watchdog, not the exit status, is what decides "hung": a test
        # killed for hanging exits 137, and 137 is also a legal exit status
        # for a test that killed itself on purpose.
        [[ -f "$LOGDIR/$name.hang" ]] && rc=124
        rm -rf "$rundir"

        # Sanitizer-marker scan: ASan "AddressSanitizer:", UBSan
        # "runtime error:" / "UndefinedBehaviorSanitizer:", LSan "LeakSanitizer:".
        #
        # Checked before the timeout so the verdict names the root cause: with
        # halt_on_error=0 a reported error does not stop the program, so a test
        # can report AND then hang, and the report is the actionable half. The
        # hang is not lost — the watchdog's .hang dump makes the report section
        # say so, which matters when the memory bug is fixed and the hang is
        # still there.
        #
        # An oom_* test's pass asks ASan to answer NULL, and ASan says so on
        # stderr ("WARNING: AddressSanitizer failed to allocate 0x… bytes").
        # That line is the answer the pass asked for, not a finding: it alone
        # is left out of the scan, and only for those tests.
        local scan_skip='^$'
        [[ "$name" == oom_* ]] && scan_skip='^==[0-9]+==WARNING: AddressSanitizer failed to allocate 0x[0-9a-f]+ bytes$'
        if grep -vE "$scan_skip" "$stderr_log" | grep -qE "$SAN_MARKERS"; then
            [[ -n "$pass" ]] && printf '(the pass with ASAN_OPTIONS+=%s)\n' "$pass" >> "$stderr_log"
            echo "$name SAN_FAIL"; return
        fi
        if (( rc == 124 )); then
            echo "$name TIMEOUT"; return
        fi

        # Deliberate nonzero exits have a baseline; an unreported crash or
        # new failure is not evidence of a clean sanitizer run.
        local expected_exit
        expected_exit=$(awk '/^EXIT / { sub(/\r$/, ""); print $2; exit }' "$OUTDIR/$name.txt")
        if [[ "$rc" != "$expected_exit" ]]; then
            printf 'Runtime exit %s; expected %s%s\n' "$rc" "$expected_exit" "${pass:+ (the pass with ASAN_OPTIONS+=$pass)}" >> "$stderr_log"
            echo "$name RUN_FAIL"; return
        fi
    done
    echo "$name PASS"
}
export -f run_one_san
export SCRIPT_DIR OUTDIR WORKDIR LOGDIR NURLC RUNTIME CLANG LINK_LIBS TIMEOUT SAN_MARKERS

# ── collect the test set ────────────────────────────────────────
shopt -s nullglob
tests=("$SCRIPT_DIR"/*.nu)
shopt -u nullglob
if [[ ${#tests[@]} -eq 0 ]]; then echo "ERROR: no .nu files in $SCRIPT_DIR" >&2; exit 2; fi
declare -a names=()
for src in "${tests[@]}"; do src="${src##*/}"; names+=("${src%.nu}"); done
# Optional filter: if test names are passed as arguments, run only those
# (CI steps that pin a feature's tests next to its own interop checks).
# No args → the whole corpus.
#
# EVERY requested name must exist. Tolerating the missing ones and
# running the rest would let the leak gate quietly shrink — rename one
# pinned test and the gate keeps reporting green over a smaller set,
# which is the failure mode this whole script is being fixed for.
if [[ $# -gt 0 ]]; then
    declare -a filtered=() unknown=()
    for want in "$@"; do
        local_found=0
        for have in "${names[@]}"; do
            [[ "$have" == "$want" ]] && { filtered+=("$have"); local_found=1; break; }
        done
        (( local_found )) || unknown+=("$want")
    done
    if [[ ${#unknown[@]} -gt 0 ]]; then
        echo "ERROR: requested tests do not exist: ${unknown[*]}" >&2; exit 2
    fi
    names=("${filtered[@]}")
fi
IFS=$'\n' names=($(printf '%s\n' "${names[@]}" | test_order)); unset IFS

# Optional sharding, so CI can spread the corpus over several runners:
# NURL_SAN_SHARD=i/n (1 ≤ i ≤ n) keeps every n-th test of the list,
# starting at the i-th. Round-robin over test_order's order keeps
# the shards close in size and cost, and the n shards together are
# exactly the unsharded set — no test can fall between two of them.
if [[ -n "${NURL_SAN_SHARD:-}" ]]; then
    if [[ ! "$NURL_SAN_SHARD" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] \
        || (( BASH_REMATCH[2] < 1 || BASH_REMATCH[1] < 1 || BASH_REMATCH[1] > BASH_REMATCH[2] )); then
        echo "ERROR: NURL_SAN_SHARD must be i/n with 1 <= i <= n (got '$NURL_SAN_SHARD')" >&2; exit 2
    fi
    shard_i=${BASH_REMATCH[1]}; shard_n=${BASH_REMATCH[2]}
    declare -a sharded=()
    for idx in "${!names[@]}"; do
        (( idx % shard_n == shard_i - 1 )) && sharded+=("${names[$idx]}")
    done
    (( ${#sharded[@]} > 0 )) || { echo "ERROR: shard $NURL_SAN_SHARD selects no tests" >&2; exit 2; }
    echo "Shard $shard_i/$shard_n: ${#sharded[@]} of ${#names[@]} tests"
    names=("${sharded[@]}")
fi

validate_test_selection "${names[@]}" || exit 2
printf '%s\n' "${names[@]}" > "$WORKDIR/.selected"

# ── run in parallel ─────────────────────────────────────────────
VERDICTS="$WORKDIR/.verdicts"
worker_status=0
printf '%s\n' "${names[@]}" \
    | xargs -P "$JOBS" -I{} bash -c 'run_one_san "$1"' _ '{}' \
    > "$VERDICTS" 2>"$WORKDIR/.workers.stderr" || worker_status=$?
if ! validate_test_verdicts "$WORKDIR/.selected" "$VERDICTS" 'PASS SKIP SAN_FAIL TIMEOUT COMPILE_FAIL LINK_FAIL RUN_FAIL' || (( worker_status != 0 )); then
    echo "ERROR: test worker protocol failed (xargs exit $worker_status); see $WORKDIR/.workers.stderr" >&2
    exit 1
fi

# ── report ──────────────────────────────────────────────────────
printf '%-44s %s\n' "TEST" "VERDICT"
printf '%-44s %s\n' "----" "-------"
LC_ALL=C sort "$VERDICTS" | while read -r name verdict; do
    printf '%-44s %s\n' "$name" "$verdict"
done

n_total=0; n_pass=0; n_san_fail=0; n_compile_fail=0; n_link_fail=0
n_skip=0; n_timeout=0; n_run_fail=0
declare -a san_fails=() other_fails=()
while read -r name verdict; do
    n_total=$((n_total + 1))
    case "$verdict" in
        PASS)         n_pass=$((n_pass + 1)) ;;
        SKIP)         n_skip=$((n_skip + 1)) ;;
        SAN_FAIL)     n_san_fail=$((n_san_fail + 1)); san_fails+=("$name") ;;
        TIMEOUT)      n_timeout=$((n_timeout + 1));      other_fails+=("$name TIMEOUT") ;;
        COMPILE_FAIL) n_compile_fail=$((n_compile_fail + 1)); other_fails+=("$name COMPILE_FAIL") ;;
        RUN_FAIL)     n_run_fail=$((n_run_fail + 1)); other_fails+=("$name RUN_FAIL") ;;
        LINK_FAIL)    n_link_fail=$((n_link_fail + 1));  other_fails+=("$name LINK_FAIL") ;;
    esac
done < "$VERDICTS"

echo
echo "── Sanitized run summary ──"
echo "  total      : $n_total"
echo "  PASS       : $n_pass     (includes tests with non-zero deliberate exit)"
echo "  SKIP       : $n_skip"
echo "  SAN_FAIL   : $n_san_fail     (AddressSanitizer / UBSan / LSan caught a problem)"
echo "  TIMEOUT    : $n_timeout     (did not finish in ${TIMEOUT}s — treat as a hang)"
echo "  COMPILE    : $n_compile_fail"
echo "  LINK       : $n_link_fail"
echo "  RUN        : $n_run_fail"
echo "  logs       : $LOGDIR     (jobs=$JOBS)"
echo

if (( n_san_fail > 0 )); then
    echo "── First sanitizer report from each SAN_FAIL test ──"
    for nm in "${san_fails[@]}"; do
        echo
        echo "▶ $nm"
        [[ -f "$LOGDIR/$nm.hang" ]] && \
            echo "  (this test ALSO timed out — the hang outlives the report below)"
        head -40 "$LOGDIR/$nm.stderr"
        echo "  …(see $LOGDIR/$nm.stderr for the full report)"
    done
fi

if (( ${#other_fails[@]} > 0 )); then
    echo
    echo "── Tests that did not produce a verdict to sanitize ──"
    printf '  %s\n' "${other_fails[@]}"
    # A hang with no evidence is only marginally better than a hang
    # scored PASS: the next reader still cannot tell a deadlock in the
    # program from one in the sanitizer's at-exit leak check. What the
    # test managed to WRITE before it stopped separates the two — a test
    # that printed its last line and then hung was past main's work, so
    # the hang is in teardown or in the leak check, not in the run.
    for nm in "${other_fails[@]%% *}"; do
        [[ -f "$LOGDIR/$nm.hang" ]] || continue
        echo
        sed 's/^/  /' "$LOGDIR/$nm.hang"
    done
fi

# Anything that is not PASS or SKIP fails the run. See the file header:
# scoring on the absence of a sanitizer report is exactly how a hang, a
# broken build and an inverted borrow verdict all read as success.
if (( n_san_fail + n_timeout + n_compile_fail + n_link_fail + n_run_fail > 0 )); then
    exit 1
fi

exit 0
