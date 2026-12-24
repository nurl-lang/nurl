/*
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * stdlib/runtime_end.c — code that runs when the program ends
 * (stdlib/std/at_end.nu).
 *
 * main's return and exit() come here through atexit, a panic nobody caught
 * through nurl_panic (nurl__at_end), and a signal that would end the program
 * through the watcher nurl__end_watch starts (runtime_ffi.c §21b). Each piece
 * runs once, the newest first; whoever comes second waits for the one that
 * runs, for the process ends when it returns.
 *
 * Included, not compiled on its own, by stdlib/runtime.c and
 * unikernel/runtime_bare.c, after runtime_context.c.
 */

/* (No includes: the bare runtime has no libc to take them from.) */
int  atexit(void (*fn)(void));
void nurl_eprint(const char *s);
void nurl_eprintln(const char *s);
long long nurl_sleep_blocking_ms(long long ms);
long long nurl_recover(void *fn, void *env);
const char *nurl_panic_last_msg(void);
void *nurl_closure_own_copy(void *env);
extern void (*nurl__at_end)(void);   /* runtime_core.c: what a panic runs before it ends the process */
void nurl__end_watch(void);

typedef struct NurlEndHook {
    struct NurlEndHook *next;
    void *fn, *env;
} NurlEndHook;
static NurlEndHook *nurl__end_hooks;      /* under nurl__end_busy */
static int          nurl__end_busy;       /* a spin lock */
static int          nurl__end_running;    /* threads running a hook */
static NURL_CTX_TLS int nurl__end_here;   /* …and this is one */
static void nurl__end_lock(void)   { while (__atomic_exchange_n(&nurl__end_busy, 1, __ATOMIC_ACQUIRE)) {} }
static void nurl__end_unlock(void) { __atomic_store_n(&nurl__end_busy, 0, __ATOMIC_RELEASE); }

NURL_TLS_FN static void nurl__end_run(void) {
    if (nurl__end_here) return;           /* a hook that exits, or panics */
    nurl__end_here = 1;
    for (;;) {
        nurl__end_lock();
        NurlEndHook *h = nurl__end_hooks;
        if (h) { nurl__end_hooks = h->next; nurl__end_running++; }
        nurl__end_unlock();
        if (!h) break;
        if (nurl_recover(h->fn, h->env)) {
            nurl_eprint("nurl: panic in at_end code: ");
            nurl_eprintln(nurl_panic_last_msg());
        }
        nurl_closure_drop(h->env);
        nurl_free(h);
        nurl__end_lock();
        nurl__end_running--;
        nurl__end_unlock();
    }
    for (;;) {
        nurl__end_lock();
        int more = nurl__end_running;
        nurl__end_unlock();
        if (!more) break;
        nurl_sleep_blocking_ms(1);
    }
    nurl__end_here = 0;
}

long long nurl_end_add(void *fn, void *env) {
    static int registered;
    void *own = nurl_closure_own_copy(env);
    NurlEndHook *h = (NurlEndHook *)nurl_zalloc((long long)sizeof *h);
    h->fn  = fn;
    h->env = own;
    if (!__atomic_exchange_n(&registered, 1, __ATOMIC_SEQ_CST)) {
        __atomic_store_n(&nurl__at_end, nurl__end_run, __ATOMIC_RELEASE);
        atexit(nurl__end_run);
        nurl__end_watch();
    }
    nurl__end_lock();
    h->next = nurl__end_hooks;
    nurl__end_hooks = h;
    nurl__end_unlock();
    return (long long)(__UINTPTR_TYPE__)h;
}

/* The hook is taken back: 1, or 0 when it has run or runs now. */
long long nurl_end_remove(long long id) {
    nurl__end_lock();
    NurlEndHook **at = &nurl__end_hooks;
    while (*at && (long long)(__UINTPTR_TYPE__)*at != id) at = &(*at)->next;
    NurlEndHook *h = *at;
    if (h) *at = h->next;
    nurl__end_unlock();
    if (!h) return 0;
    nurl_closure_drop(h->env);
    nurl_free(h);
    return 1;
}
