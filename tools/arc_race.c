/* Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * tools/arc_race.c — the runtime's Arc count primitives under real threads
 * (AGORA-1065). Built by tools/arc_race.sh together with
 * stdlib/runtime_core.c, so it runs the code programs run.
 *
 * One block, three owners. Each round the three threads start together on
 * one block and run stdlib/std/arc.nu's operations on it, as arc.nu calls
 * the primitives (Arc_drop, __arc_weak_release, arc_downgrade,
 * arc_weak_upgrade, arc_clone), in an order the round number picks, with a
 * delay the round number picks, so the instructions of the releases fall
 * between each other's in every way the scheduler can be made to give.
 * One block of rounds in four makes no Weak, so the release that answers 2
 * (the only owner of a block no Weak was made of) runs as well.
 * Nothing is freed: a free is counted. What must hold:
 *   - a holder of a Weak never sees the block freed;
 *   - an upgrade that succeeds finds the value not dropped;
 *   - at the end of the round the block was freed once and the value
 *     dropped once.
 * formal/B/ArcSteps.lean proves these for every interleaving; this runs a
 * few million of them on the compiled primitives, and under TSan.
 *
 * -DARC_RACE_OLD_RUNTIME builds against a runtime from before AGORA-1065
 * (no nurl_arc_downgrade / nurl_arc_weak_release), to see the harness find
 * the race there. */
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

extern long long nurl_arc_share(void *p);
extern long long nurl_arc_release(void *p);
extern long long nurl_atomic_i64_inc_if_live(void *p);
static long long arc_upgrade(long long *c) { return nurl_atomic_i64_inc_if_live(c); }
#ifdef ARC_RACE_OLD_RUNTIME
extern long long nurl_atomic_i64_inc(void *p);
extern long long nurl_rc_release(void *p);
static void arc_downgrade(long long *c) { nurl_atomic_i64_inc(c + 1); }
static long long arc_weak_release(long long *c) { return nurl_rc_release(c + 1); }
#else
extern void nurl_arc_downgrade(void *p);
extern long long nurl_arc_weak_release(void *p);
static void arc_downgrade(long long *c) { nurl_arc_downgrade(c); }
static long long arc_weak_release(long long *c) { return nurl_arc_weak_release(c); }
#endif

/* [count][weak], as ArcImpl lays them out; the value and the block itself
 * are the two counters. */
static struct { long long count, weak; } blk;
static atomic_llong frees, drops;
static atomic_llong go, done1, done2;
static atomic_llong bad_weak, bad_value;
/* releases answered 2 (the only owner of a block no Weak was made of) */
static atomic_llong twos;
static long long rounds = 2000000;

/* __arc_weak_release */
static void weak_release(void) {
    if (arc_weak_release(&blk.count) != 0) atomic_fetch_add(&frees, 1);
}

/* Arc_drop */
static void strong_drop(void) {
    long long last = nurl_arc_release(&blk.count);
    if (last != 0) {
        atomic_fetch_add(&drops, 1);
        if (last == 2) { atomic_fetch_add(&twos, 1); atomic_fetch_add(&frees, 1); } else weak_release();
    }
}

static void held_weak(void) { if (atomic_load(&frees) != 0) atomic_fetch_add(&bad_weak, 1); }

static void delay(long long n) { for (volatile long long i = 0; i < n; i = i + 1) {} }

/* One owner's round: its strong handle goes, by one of these routes. */
static void owner(long long k, long long salt) {
    long long how = (k / 64 + salt) % 6;
    /* One block of rounds in four makes no Weak at all (the drop alone, or
     * a clone and two drops): only there can a release find the weak word
     * exactly 1 and answer 2. */
    if ((k / 64) % 4 == 3) how = ((k + salt) % 2 == 0) ? 0 : 3;
    delay((k + salt * 17) % 48);
    switch (how) {
    case 0:                       /* just the drop */
        strong_drop();
        break;
    case 1:                       /* the ticket: a Weak, the drop, an upgrade */
        arc_downgrade(&blk.count);
        strong_drop();
        held_weak();
        if (arc_upgrade(&blk.count) != 0) {
            if (atomic_load(&drops) != 0) atomic_fetch_add(&bad_value, 1);
            held_weak();
            strong_drop();
        }
        held_weak();
        weak_release();
        break;
    case 2:                       /* a Weak made and dropped, then the drop */
        arc_downgrade(&blk.count);
        held_weak();
        weak_release();
        strong_drop();
        break;
    case 3:                       /* a clone, two drops */
        nurl_arc_share(&blk.count);
        strong_drop();
        delay(k % 7);
        strong_drop();
        break;
    case 4:                       /* a Weak, an upgrade while still an owner */
        arc_downgrade(&blk.count);
        if (arc_upgrade(&blk.count) != 0) strong_drop();
        strong_drop();
        held_weak();
        delay(k % 5);
        held_weak();
        weak_release();
        break;
    default:                      /* a Weak kept past the drop, upgraded late */
        arc_downgrade(&blk.count);
        strong_drop();
        delay(k % 11);
        held_weak();
        if (arc_upgrade(&blk.count) != 0) {
            if (atomic_load(&drops) != 0) atomic_fetch_add(&bad_value, 1);
            strong_drop();
        }
        held_weak();
        weak_release();
        break;
    }
}

static void *worker(void *arg) {
    long long salt = (long long)(size_t)arg;
    atomic_llong *done = salt == 1 ? &done1 : &done2;
    for (long long k = 1; k <= rounds; k = k + 1) {
        while (atomic_load(&go) != k) {}
        owner(k, salt);
        atomic_store(done, k);
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc > 1) rounds = atoll(argv[1]);
    pthread_t t1, t2;
    long long bad_end = 0;
    if (pthread_create(&t1, 0, worker, (void *)(size_t)1) != 0) return 2;
    if (pthread_create(&t2, 0, worker, (void *)(size_t)2) != 0) return 2;
    for (long long k = 1; k <= rounds; k = k + 1) {
        /* arc_new, and two clones handed to the workers */
        blk.count = 3;
        blk.weak = 1;
        atomic_store(&frees, 0);
        atomic_store(&drops, 0);
        atomic_store(&go, k);
        owner(k, 0);
        while (atomic_load(&done1) != k || atomic_load(&done2) != k) {}
        if (atomic_load(&frees) != 1 || atomic_load(&drops) != 1) bad_end = bad_end + 1;
    }
    pthread_join(t1, 0);
    pthread_join(t2, 0);
    long long bw = atomic_load(&bad_weak), bv = atomic_load(&bad_value), tw = atomic_load(&twos);
    /* (a release answers 2 only when it runs alone on its block, which in
     * a round with no Weak it does unless the three drops fall on each
     * other: over thousands of such rounds, never is a broken shortcut) */
    if (rounds >= 4096 && tw == 0) {
        printf("arc_race: FAIL — %lld rounds and no release answered 2: the shortcut for a block no Weak was made of never ran\n", rounds);
        return 1;
    }
    if (bw != 0 || bv != 0 || bad_end != 0) {
        printf("arc_race: FAIL — %lld rounds: freed under a held Weak %lld times, "
               "an upgrade to a dropped value %lld times, "
               "not exactly one free and one drop in %lld rounds\n", rounds, bw, bv, bad_end);
        return 1;
    }
    printf("arc_race: OK — %lld rounds of three owners, every block freed once and its value dropped once, "
           "none under a held Weak (%lld releases answered 2)\n", rounds, tw);
    return 0;
}
