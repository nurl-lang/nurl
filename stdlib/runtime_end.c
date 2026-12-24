/*
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * stdlib/runtime_end.c — code that runs when the program ends
 * (stdlib/std/at_end.nu).
 *
 * main's return comes here through atexit, nurl_exit and a panic nobody
 * caught through nurl__at_end, and a signal that would end the program
 * through the watcher nurl__end_watch starts (runtime_ffi.c §21b).
 *
 * Each piece runs once and to its end, the newest first, and one at a time:
 * an older one may close what a newer one still writes to. So one context
 * runs them, and whoever comes second waits for it, for the process ends
 * when it returns; and a piece whose scope came first, and runs it, is
 * waited for as well.
 *
 * Included, not compiled on its own, by stdlib/runtime.c and
 * unikernel/runtime_bare.c, after runtime_context.c.
 */

/* (No includes: the bare runtime has no libc to take them from.) */
long long nurl_sleep_blocking_ms(long long ms);
long long nurl_fiber_sleep_ms(long long ms);
long long nurl_recover(void *fn, void *env);
void *nurl_closure_own_copy(void *env);
extern void (*nurl__at_end)(void);   /* runtime_core.c: what runs before the process is ended */
void nurl__end_watch(void);

typedef struct NurlEndHook {
    struct NurlEndHook *next;
    void *fn, *env;
    long long id;                         /* never given twice */
    void **by;                            /* the context whose scope runs it (nurl__locals_home) */
} NurlEndHook;
static int          nurl__end_busy;       /* a spin lock; all of these are under it */
static NurlEndHook *nurl__end_hooks;      /* not run yet, the newest first */
static NurlEndHook *nurl__end_claims;     /* run by their scopes */
static NurlEndHook *nurl__end_begun;      /* run by nurl__end_run, or cut off by an exit within */
static void       **nurl__end_runner;     /* the context that runs those, NULL for none */
static long long    nurl__end_ids;
static void nurl__end_lock(void)   { while (__atomic_exchange_n(&nurl__end_busy, 1, __ATOMIC_ACQUIRE)) {} }
static void nurl__end_unlock(void) { __atomic_store_n(&nurl__end_busy, 0, __ATOMIC_RELEASE); }

/* Another context has something to finish: a fiber lets the others run. */
static void nurl__end_wait(void) {
    nurl__end_unlock();
    if (nurl_fiber_sleep_ms(1) < 0) nurl_sleep_blocking_ms(1);
    nurl__end_lock();
}

/* Out of the list at `at`: the one with `id`, or NULL. */
static NurlEndHook *nurl__end_unlink(NurlEndHook **at, long long id) {
    while (*at && (*at)->id != id) at = &(*at)->next;
    NurlEndHook *h = *at;
    if (h) *at = h->next;
    return h;
}

NURL_TLS_FN static void nurl__end_run(void) {
    void **me = nurl__locals_home();
    nurl__end_lock();
    /* A scope's own piece that ends the program goes no further. */
    for (NurlEndHook **at = &nurl__end_claims, *h; (h = *at); ) {
        if (h->by != me) { at = &h->next; continue; }
        *at = h->next;
        h->next = nurl__end_begun;
        nurl__end_begun = h;
    }
    /* (One that calls exit comes here within itself: the rest runs now.) */
    int within = nurl__end_runner == me;
    while (!within && nurl__end_runner) nurl__end_wait();
    nurl__end_runner = me;
    for (;;) {
        while (nurl__end_claims) nurl__end_wait();
        NurlEndHook *h = nurl__end_hooks;
        if (!h) break;
        nurl__end_hooks = h->next;
        h->next = nurl__end_begun;
        nurl__end_begun = h;
        nurl__end_unlock();
        nurl_recover(h->fn, h->env);
        nurl_recover((void *)nurl_closure_drop, h->env);
        nurl__end_lock();
        nurl__end_begun = h->next;
        nurl_free(h);
    }
    if (!within) nurl__end_runner = 0;
    nurl__end_unlock();
}

long long nurl_end_add(void *fn, void *env) {
    static int ready;                     /* 1: being set up, 2: it is */
    void *own = nurl_closure_own_copy(env);
    NurlEndHook *h = (NurlEndHook *)nurl_zalloc((long long)sizeof *h);
    h->fn  = fn;
    h->env = own;
    int none = 0;
    if (__atomic_compare_exchange_n(&ready, &none, 1, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
        __atomic_store_n(&nurl__at_end, nurl__end_run, __ATOMIC_RELEASE);
        atexit(nurl__end_run);
        nurl__end_watch();
        __atomic_store_n(&ready, 2, __ATOMIC_RELEASE);
    }
    while (__atomic_load_n(&ready, __ATOMIC_ACQUIRE) != 2) nurl_sleep_blocking_ms(1);
    nurl__end_lock();
    long long id = h->id = ++nurl__end_ids;
    h->next = nurl__end_hooks;
    nurl__end_hooks = h;
    nurl__end_unlock();
    return id;
}

/* The piece's scope is over before the program: 1, and it is the scope's to
 * run, with nurl_end_done after it; 0 when it has run or runs now. */
NURL_TLS_FN long long nurl_end_claim(long long id) {
    nurl__end_lock();
    NurlEndHook *h = nurl__end_unlink(&nurl__end_hooks, id);
    if (h) {
        h->by   = nurl__locals_home();
        h->next = nurl__end_claims;
        nurl__end_claims = h;
    }
    nurl__end_unlock();
    return h != 0;
}

void nurl_end_done(long long id) {
    nurl__end_lock();
    NurlEndHook *h = nurl__end_unlink(&nurl__end_claims, id);
    nurl__end_unlock();
    if (!h) return;
    void *env = h->env;
    nurl_free(h);
    nurl_closure_drop(env);
}
