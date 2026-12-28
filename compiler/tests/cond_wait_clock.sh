#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/cond_wait_clock.sh — a bounded wait on a condition variable
#  counts the time that passes, whatever the wall clock is set to.
#
#  The clock of the machine is left alone: the program's own clock_gettime
#  answers CLOCK_REALTIME an hour ahead or an hour behind, and the kernel does
#  not. A deadline counted on the wall clock is then an hour late (the wait
#  does not end) or long past (it ends at once), as after a step of the clock
#  while a wait is under way. Waited on: a Cond in a thread, with nobody to
#  signal it, and the condvar of the resolver's threads, one of which stays for
#  the next lookup (AGORA-1960).
#
#  Linux with clang; elsewhere it says so and passes.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CLANG="${CLANG:-clang}"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# (the compile runs elsewhere: a relative override is the caller's path)
case "$NURLC" in /*) ;; *) NURLC="$PWD/$NURLC" ;; esac

[ -x "$NURLC" ] || { echo "cond_wait_clock: no nurlc — run ./build.sh" >&2; exit 2; }
if [ "$(uname -s)" != Linux ] || ! command -v "$CLANG" > /dev/null; then
    echo "cond_wait_clock: skipped (needs Linux and clang)"; exit 0
fi

WORK="$(mktemp -d)" && [ -n "$WORK" ] || { echo "cond_wait_clock: no temporary directory" >&2; exit 2; }
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/clock.c" <<'EOF'
#define _GNU_SOURCE
#include <dirent.h>
#include <stdlib.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
int clock_gettime(clockid_t clk, struct timespec *ts) {
    int rc = (int)syscall(SYS_clock_gettime, clk, ts);
    const char *by = getenv("WALL_CLOCK_OFF_BY");
    if (rc == 0 && clk == CLOCK_REALTIME && by) ts->tv_sec += atol(by);
    return rc;
}
long long threads_now(void) {
    DIR *d = opendir("/proc/self/task");
    long long n = 0;
    if (!d) return -1;
    for (struct dirent *e; (e = readdir(d));) n += e->d_name[0] != '.';
    closedir(d);
    return n;
}
EOF
cat > "$WORK/waits.nu" <<'EOF'
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

& `c` @ threads_now → i

@ alone → v {
    : Mutex m ( mutex_new )
    : Cond c ( cond_new )
    ( mutex_with m \ → v {
        : i began ( monotonic_ms )
        : b woken ( cond_wait_ms c m 200 )
        : i took - ( monotonic_ms ) began
        ( nurl_println ? woken `woken` ? >= took 195 `waited` `gave up too early` )
    } )
}

unsafe @ threads → i { ^ ( threads_now ) }

@ main → i {
    : i first ( threads )
    ?? ( thread_spawn \ → v { ( alone ) } ) { T t → { ( thread_join t ) } F _ → { ( nurl_println `no thread` ) } }
    // (A thread that was joined may be in the list for a moment more.)
    : ~ i tries 0
    ~ & > ( threads ) first < tries 200 {
        ( sleep_ms 10 )
        = tries + tries 1
    }
    : i before ( threads )
    ?? ( tcp_connect_timeout `localhost` 1 5000 ) { T _c → {} F _ → {} }
    ( sleep_ms 200 )
    ( nurl_println ? > ( threads ) before `the resolver waits` `the resolver left` )
    ^ 0
}
EOF
fail() { echo "cond_wait_clock: $1"; [ -s "${2:-}" ] && head -5 "$2"; exit 1; }
(cd "$WORK" && NURL_STDLIB="$ROOT" "$NURLC" waits.nu) > "$WORK/waits.ll" 2> "$WORK/err" || fail "the program does not compile" "$WORK/err"
libs=(-lm -lpthread -ldl)
printf 'int main(void){return 0;}\n' > "$WORK/probe.c"
for f in "sqlite3 -lsqlite3" "pq -lpq"; do
    read -r feature lib <<< "$f"
    [ -f "$ROOT/stdlib/runtime.$feature" ] && "$CLANG" "$WORK/probe.c" "$lib" -o "$WORK/probe" > /dev/null 2>&1 && libs+=("$lib")
done
read -r -a flags < <(cat "$ROOT/stdlib/runtime.cflags" 2>/dev/null; echo)
"$CLANG" -O1 -Wno-override-module "${flags[@]}" "$WORK/waits.ll" "$WORK/clock.c" "$ROOT/stdlib/runtime.c" -o "$WORK/waits" "${libs[@]}" \
    2> "$WORK/err" || fail "the program does not build" "$WORK/err"

printf 'waited\nthe resolver waits\n' > "$WORK/want"
fails=0
for by in 0 3600 -3600; do
    WALL_CLOCK_OFF_BY=$by timeout 30 "$WORK/waits" > "$WORK/got" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ] || ! cmp -s "$WORK/want" "$WORK/got"; then
        echo "  the wall clock off by $by s: FAIL — exit $rc"; head -5 "$WORK/got"; fails=$((fails + 1))
    fi
done
if [ "$fails" -ne 0 ]; then echo "cond_wait_clock: $fails FAILED"; exit 1; fi
echo "cond_wait_clock: OK"
