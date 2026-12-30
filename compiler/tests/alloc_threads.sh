#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/alloc_threads.sh — blocks one thread is given and another
#  gives back to libc (stdlib/runtime_core.c §9a″).
#
#  The runtime cuts small blocks off a region it got from malloc, writing the
#  size words malloc would write. A chunk that goes back to libc has a bit
#  cleared in the size word after it, and where that is the word the next cut
#  writes, the cut put the bit back: libc found its chunks at odds and ended the
#  program ("corrupted size vs. prev_size", "malloc(): invalid
#  next->prev_inuse (unsorted)"). So a region is cut only while the process has
#  one thread. No sanitizer sees this: they replace malloc, and the runtime
#  then asks it for each block.
#
#  One thread allocates and hands every block to a second, which frees it with
#  libc's free, as foreign code does with a text it is given. The sizes are
#  past libc's fastbins, whose chunks are not merged, and the second thread is
#  never more than eight blocks behind, so that it frees the block before the
#  one being cut. Every run of 50,000 blocks ended so. (Whoever waits long gives
#  its processor up: where the two have one between them, each block took a time
#  slice. On a busy machine a turn of the box takes one all the same, so a run
#  ends after four seconds too, with the thousands of blocks it got through. A
#  sleep in its place is quick there, and the two are then never at it at once.)
#
#  Exit 0 iff every run ends well.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CLANG="${CLANG:-clang}"
TIMEOUT="$(command -v timeout || command -v gtimeout)" || { echo "alloc_threads: needs timeout (on macOS: brew install coreutils)"; exit 1; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fail() { echo "alloc_threads: FAIL — $1"; exit 1; }

cat > "$WORK/t.c" <<'C'
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
void *nurl_alloc(long long);
void nurl_free(void *);
#define N 8
static _Atomic(void *) box[N];
static atomic_long blocks = -1;
static void *gives_back(void *unused) {
    (void)unused;
    for (long i = 0; ; i++) {
        void *p;
        for (int spins = 0; !(p = atomic_exchange(&box[i % N], NULL)); spins++) {
            if (atomic_load(&blocks) == i) return NULL;
            if (spins > 1000) sched_yield();
        }
        free(p);
    }
}
int main(void) {
    long n = 50000;
    struct timespec began, now;
    clock_gettime(CLOCK_MONOTONIC, &began);
    /* (Regions of the time before the second thread are there to be cut.) */
    void *mine[64];
    for (int i = 0; i < 64; i++) mine[i] = nurl_alloc(200 + 16 * (i % 3));
    pthread_t t;
    if (pthread_create(&t, NULL, gives_back, NULL) != 0) return 2;
    for (long i = 0; i < n; i++) {
        void *p = nurl_alloc(200 + 16 * (i % 3));
        for (int spins = 0; atomic_load_explicit(&box[i % N], memory_order_relaxed); spins++)
            if (spins > 1000) sched_yield();
        atomic_store(&box[i % N], p);
        if (i % 64 == 63 && clock_gettime(CLOCK_MONOTONIC, &now) == 0 && now.tv_sec - began.tv_sec >= 4) n = i + 1;
    }
    atomic_store(&blocks, n);
    pthread_join(t, NULL);
    for (int i = 0; i < 64; i++) nurl_free(mine[i]);
    puts("ok");
    return 0;
}
C
libs=(-lm -lpthread)
[ "$(uname -s)" = Linux ] && libs+=(-ldl)
if [ -f "$ROOT/stdlib/runtime.sqlite3" ]; then
    read -r -a sqlite < <(pkg-config --libs sqlite3 2>/dev/null || echo -lsqlite3)
    libs+=("${sqlite[@]}")
fi
read -r -a flags < <(cat "$ROOT/stdlib/runtime.cflags" 2>/dev/null; echo)
"$CLANG" -O2 "${flags[@]}" "$WORK/t.c" "$ROOT/stdlib/runtime.c" -o "$WORK/t" "${libs[@]}" 2> "$WORK/err" \
    || { cat "$WORK/err"; fail "the program does not build"; }
for run in 1 2 3; do
    out="$("$TIMEOUT" 120 "$WORK/t" 2>&1)"; rc=$?
    [ $rc != 124 ] || fail "run $run: it did not end in 120 s, and ends itself after four"
    { [ $rc = 0 ] && [ "$out" = ok ]; } || fail "run $run: exit $rc: $(tail -1 <<< "$out")"
done
echo "alloc_threads: ok"
