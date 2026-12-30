#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/tsan_gate.sh — programs with threads and fibers under
#  ThreadSanitizer: no data race in the runtime's C, in the library's
#  .nu code or in the program (AGORA-1449).
#
#  The programs are corpus tests (compiler/tests/<name>.nu): the scheduler,
#  channels, locks, reactors, and a TLS + HTTP/3 pair whose handshakes build
#  the shared crypto tables on two threads. Each is built with
#  NURL_SAN=thread and run; a report of any kind fails the gate, and so does
#  a program that hangs or crashes. What a program prints is not compared
#  here, run_tests.sh does that.
#
#  A control program with a race of its own is run first: a build in which
#  TSan sees nothing must not pass.
#
#  Usage:  tools/tsan_gate.sh              the programs below
#          tools/tsan_gate.sh --all        every corpus test that imports a
#                                          concurrent module
#          tools/tsan_gate.sh NAME…        these
#  Env:    TSAN_JOBS   programs at once (default: CPUs)
#          TSAN_LIMIT  seconds one may run (default 120)
#  Needs ./build.sh and a clang with the TSan runtime.
# ============================================================
set -u
cd "$(dirname "$0")/.."
export NURL_SAN=thread
jobs="${TSAN_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
export LIMIT="${TSAN_LIMIT:-120}"
WORK="$(mktemp -d -t tsan-gate.XXXXXX)"; export WORK
trap 'rm -rf "$WORK"' EXIT

NAMES="runtime_started_by_many_threads runtime_restarted_sleeps runtime_stop_ends_fibers runtime_stop_against_spawns async_basic async_chan chan_pairs_park_and_wake async_mn async_sleep async_udp
async_http_server cond_fiber_park fiber_sleep_timer_not_lost net_full_duplex_fibers relay_server_live http3_streams
http_server_dos signal_basic println_whole_lines print_buf_two_threads
net_sim_crash_while_connecting net_listener_asked_while_stopped net_tls_listen_two_threads signal_listener_gone
quic_server_steered_beside_a_running_one http_server_hook_closes_while_drained local_values local_copy_hook trace_concurrent trace_span http_telemetry metric metric_plan_read_while_set http_measure log_record"

if [ "${1:-}" = --all ]; then
    # (diag_, should_fail_ and borrow_ tests are programs the compiler refuses.)
    NAMES="$(cd compiler/tests && grep -lE 'stdlib/(std/(thread|chan|async|rwlock|atomic|arc|par|net|tls_server|timer)|ext/(http_server|http3_[a-z]*|websocket|mqtt))\.nu' ./*.nu \
        | sed 's|^\./||; s|\.nu$||' | grep -vE '^(diag|should_fail|borrow)_')"
elif [ $# -gt 0 ]; then
    NAMES="$*"
fi

# ThreadSanitizer needs a memory layout the kernel's address randomisation
# may not give it (vm.mmap_rnd_bits above 28 on x86-64), and dies before
# main then: that is the machine, not a finding, so it runs with the
# randomisation off where setarch can do that.
run_tsan() {
    TSAN_OPTIONS="exitcode=66:second_deadlock_stack=1${TSAN_OPTIONS:+:$TSAN_OPTIONS}" timeout -k 5 "$LIMIT" "$@" </dev/null >"$OUT" 2>"$ERR"; local rc=$?
    if [ $rc -ne 0 ] && grep -qE 'incompatible memory layout|unexpected memory mapping' "$ERR" && command -v setarch >/dev/null 2>&1; then
        TSAN_OPTIONS="exitcode=66:second_deadlock_stack=1${TSAN_OPTIONS:+:$TSAN_OPTIONS}" timeout -k 5 "$LIMIT" setarch "$(uname -m)" -R "$@" </dev/null >"$OUT" 2>"$ERR"; rc=$?
    fi
    return $rc
}
export -f run_tsan

one() {
    local n="$1" b="$WORK/$1" rc
    OUT="$b.out" ERR="$b.err"
    if ! ./nurl.sh -O1 -g "compiler/tests/$n.nu" "$b" >"$b.log" 2>&1; then
        echo "FAIL $n: does not build: $(grep -m1 -E 'error|ERROR' "$b.log" | cut -c1-140)"; return
    fi
    # ThreadSanitizer ends a child that starts a thread after a fork with
    # threads, unless told not to. That is what this one tests.
    if [ "$n" = net_resolve_after_fork ]; then export TSAN_OPTIONS="die_after_fork=0${TSAN_OPTIONS:+:$TSAN_OPTIONS}"; fi
    # In a directory of its own, as run_tests.sh runs it: some write files.
    mkdir -p "$b.dir"
    (cd "$b.dir" && run_tsan "$b"); rc=$?
    if grep -q 'ThreadSanitizer' "$ERR"; then
        echo "FAIL $n: $(grep -hE '^SUMMARY: ThreadSanitizer|ThreadSanitizer:DEADLYSIGNAL|FATAL: ThreadSanitizer|ThreadSanitizer: CHECK failed' "$ERR" | sort -u | head -4 | cut -c1-160 | paste -sd';')"
        cp "$ERR" "$WORK/../tsan-$n.txt" 2>/dev/null
        cp "$ERR" "$b.report"
    elif [ $rc -eq 124 ] || [ $rc -eq 137 ]; then echo "FAIL $n: still running after $LIMIT s"
    elif [ $rc -gt 128 ]; then echo "FAIL $n: signal $((rc-128)): $(head -1 "$ERR" | cut -c1-120)"
    # (A program that stops early has not run what it is here for. What it
    # exits with is in its golden.)
    elif [ $rc -ne "$(sed -n 's/^EXIT //p' "compiler/tests/outputs/$n.txt" 2>/dev/null | grep -m1 . || echo 0)" ]; then
        echo "FAIL $n: exit $rc: $(tail -1 "$OUT" | cut -c1-120)"
    else echo "ok   $n"; fi
    rm -rf "$b" "$b.ll" "$b.dir"
}
export -f one

cat > "$WORK/control.nu" <<'EOF'
$ `stdlib/std/thread.nu`
$ `stdlib/core/vec.nu`
: ~ ( Vec i ) g_shared 0
unsafe @ bump → v { ( vec_set [i] g_shared 0 + ( vec_at [i] g_shared 0 ) 1 ) }
@ go → !Thread ThreadErr { ^ ( thread_spawn \ → v { ( bump ) } ) }
unsafe @ main → i {
    = g_shared ( vec_new [i] )
    ( vec_push [i] g_shared 0 )
    ?? ( go ) { T a → { ?? ( go ) { T b → { ( thread_join b ) } F e → {} } ( thread_join a ) } F e → {} }
    ^ 0
}
EOF
if ! ./nurl.sh -O1 "$WORK/control.nu" "$WORK/control" >"$WORK/control.log" 2>&1; then
    echo "FAIL control: does not build:"; tail -5 "$WORK/control.log"; exit 1
fi
OUT="$WORK/control.out" ERR="$WORK/control.err"
run_tsan "$WORK/control"
grep -q 'ThreadSanitizer: data race' "$ERR" || { echo "FAIL control: two threads write one word and ThreadSanitizer reports nothing"; head -5 "$ERR"; exit 1; }

# shellcheck disable=SC2086
printf '%s\n' $NAMES | xargs -P "$jobs" -n 1 bash -c 'one "$1"' _ | sort > "$WORK/verdicts"
cat "$WORK/verdicts"
# The start of each report: a run elsewhere may not show it again.
for f in "$WORK"/*.report; do
    [ -f "$f" ] || continue
    echo "── $(basename "$f" .report)"
    head -n 40 "$f" | cut -c1-220
done
bad=$(grep -c '^FAIL' "$WORK/verdicts")
echo "tsan_gate: $(wc -l < "$WORK/verdicts") program(s), $bad with a report"
[ "$bad" -eq 0 ]
