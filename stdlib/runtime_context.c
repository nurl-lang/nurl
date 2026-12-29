/* stdlib/runtime_context.c — what a running context carries: a thread
 * outside fibers, a fiber inside one.
 *
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * Included, not compiled on its own: by stdlib/runtime.c before
 * runtime_ffi.c (the hosted M:N runtime) and by unikernel/runtime_bare.c
 * (the cooperative one). The includer's scheduler defines
 *
 *   void **nurl__locals_home(void)   where the running context keeps its
 *                                    block of values
 *
 * starts a context with nurl__locals_for_new(env) as that block, and calls
 * nurl__context_ended() on a context whose body has returned. Its random
 * source is nurl_rand_fill. Where a process can fork it defines
 * NURL_CTX_FORK, with <pthread.h> included. */

#ifndef NURL_TLS_FN
#  define NURL_TLS_FN __attribute__((noinline))
#endif
#if defined(__wasi__) && !defined(__wasm_atomics__)
#  define NURL_CTX_TLS
#else
#  define NURL_CTX_TLS __thread
#endif

/* The allocator and the panic (runtime_core.c). No includes: the bare
 * runtime has no libc to take them from. */
void *nurl_zalloc(long long bytes);
void *nurl_realloc(void *ptr, long long bytes);
void  nurl_free(void *ptr);
void  nurl_panic(const char *msg);
/* A closure's environment, and a panic's journal (runtime_core.c): `drop`
 * runs on `slot` when a panic leaves the frame before it is forgotten. */
void  nurl_closure_drop(void *env);
void  nurl_journal_push_drop2(void *slot, void *flag, void (*drop)(void *));
void  nurl_journal_forget_slot(void *slot);
void  nurl_cc_context_end(void);           /* its refcount cycles (runtime_core.c) */
int   atexit(void (*fn)(void));

/* ── Random identifiers ─────────────────────────────────────────────────
 * A 64-bit identifier out of the operating system's random source, never 0.
 * Each thread draws 1 KB at a time, so an identifier costs a copy and not a
 * system call; a byte is handed out once, and a forked child, which has its
 * parent's bytes, draws its own. (std/random.nu: rand_id64) */
long long nurl_rand_fill(unsigned char *buf, long long n);
static NURL_CTX_TLS struct { long long left; unsigned char b[1024]; } nurl__ids;
/* (In the child, on the thread that forked: the only one there is. Where
 * there is no pthread_atfork, unikernel/nolibc's fork calls it.) */
NURL_TLS_FN void nurl__ids_atfork_child(void) { nurl__ids.left = 0; }
#ifdef NURL_CTX_FORK
static void nurl__ids_fork_aware(void) { pthread_atfork(NULL, NULL, nurl__ids_atfork_child); }
#endif
NURL_TLS_FN long long nurl_rand_id(void) {
    long long id = 0;
    while (id == 0) {
        if (nurl__ids.left == 0) {
#ifdef NURL_CTX_FORK
            static pthread_once_t once = PTHREAD_ONCE_INIT;
            pthread_once(&once, nurl__ids_fork_aware);
#endif
            if (!nurl_rand_fill(nurl__ids.b, sizeof nurl__ids.b))
                nurl_panic("random: CSPRNG (nurl_rand_fill) failed");
            nurl__ids.left = sizeof nurl__ids.b;
        }
        nurl__ids.left -= (long long)sizeof id;
        __builtin_memcpy(&id, nurl__ids.b + nurl__ids.left, sizeof id);
    }
    return id;
}

/* ── Values a context carries (stdlib/std/fiber_local.nu) ─────────────────────
 * A context — a thread outside fibers, a fiber inside one — may carry a
 * value for each key a program made (nurl_local_key). They live in one
 * block the context owns, allocated by the first value put in it: a
 * context that carries none is a null pointer, and that pointer is all a
 * program that never makes a key pays for. The scheduler does not move the
 * block at a switch; it is found through the running fiber
 * (nurl__locals_home, defined beside each scheduler).
 *
 * What a context starts, a fiber or a thread, begins with a copy of what
 * its starter carries (nurl_locals_copy, on the starter), and a context
 * that ends drops what it holds (nurl_locals_end, on the context itself),
 * the program's main one at exit.
 *
 * Copying a value and dropping one may run code of the program's, which
 * may read and set any FiberLocal, and panic. So no pointer into a block is
 * held across either: a value is out of its place while it is copied
 * (std/fiber_local.nu), a block that is released is no context's, and what a
 * panic would leave behind is in its journal. */
#define NURL_LOCAL_KEYS 64
typedef struct {
    long long off, size;
    void (*copy)(void *env, long long key, void *to);  /* the running context's value, a copy, into `to` */
    void (*drop)(void *env, void *at);
} NurlLocalKey;
static NurlLocalKey nurl__local_key[NURL_LOCAL_KEYS];
static int          nurl__local_keys;     /* released once the key is written */
static int          nurl__local_making;   /* a spin lock: keys are made a few times a run */
typedef struct {
    unsigned long long has;               /* bit k: key k has a value */
    long long          room;              /* bytes at `at` */
    char               at[] __attribute__((aligned(16)));
} NurlLocals;

/* Where the running context keeps its block. */
void **nurl__locals_home(void);

/* A key for a value of `size` bytes, with a closure's code (no captures) to
 * copy one and one to drop it. Keys are never given back. */
long long nurl_local_key(long long size, void *copy, void *drop) {
    while (__atomic_exchange_n(&nurl__local_making, 1, __ATOMIC_ACQUIRE)) {}
    int k = nurl__local_keys;
    if (k < NURL_LOCAL_KEYS) {
        NurlLocalKey *key = &nurl__local_key[k];
        key->off  = k ? (key[-1].off + key[-1].size + 15) & ~15LL : 0;
        key->size = size;
        key->copy = (void (*)(void *, long long, void *))copy;
        key->drop = (void (*)(void *, void *))drop;
        __atomic_store_n(&nurl__local_keys, k + 1, __ATOMIC_RELEASE);
    }
    __atomic_store_n(&nurl__local_making, 0, __ATOMIC_RELEASE);
    if (k >= NURL_LOCAL_KEYS)
        nurl_panic("fiber_local_new: a program can make 64 kinds of FiberLocal; make them once, at start");
    return k;
}

/* The running context's value of `key`, 0 when it has none. */
NURL_TLS_FN void *nurl_local_at(long long key) {
    NurlLocals *l = (NurlLocals *)*nurl__locals_home();
    return l && (l->has >> key & 1) ? l->at + nurl__local_key[key].off : 0;
}

void nurl_context_end(void);

/* The same place, made now if the context has no value there (all zero). It
 * stays where it is until the context makes room for another key. */
NURL_TLS_FN void *nurl_local_place(long long key) {
    void **home = nurl__locals_home();
    NurlLocals *l = (NurlLocals *)*home;
    if (__builtin_expect(l && (l->has >> key & 1), 1)) return l->at + nurl__local_key[key].off;
    const NurlLocalKey *k = &nurl__local_key[key];
    long long need = k->off + k->size;
    if (!l || l->room < need) {
        long long had = l ? l->room : 0;
        int fresh = !l;
        static int at_exit;
        if (fresh && !__atomic_load_n(&at_exit, __ATOMIC_RELAXED)
            && !__atomic_exchange_n(&at_exit, 1, __ATOMIC_RELAXED)) atexit(nurl_context_end);
        l = (NurlLocals *)nurl_realloc(l, (long long)sizeof *l + need);
        if (fresh) l->has = 0;
        __builtin_memset((char *)(l + 1) + had, 0, (unsigned long)(need - had));
        l->room = need;
        *home = l;
    }
    __builtin_memset(l->at + k->off, 0, (unsigned long)k->size);
    l->has |= 1ULL << key;
    return l->at + k->off;
}

/* The context has no value of `key` any more; its bytes are the caller's to
 * have moved out before. */
NURL_TLS_FN void nurl_local_unset(long long key) {
    NurlLocals *l = (NurlLocals *)*nurl__locals_home();
    if (l) l->has &= ~(1ULL << key);
}

/* The values of a block no context has any more, dropped, and the block with
 * them. A value leaves the block before its destructor runs: where that
 * panics, the panic's drain goes on with the ones left. */
static void nurl__locals_release_slot(void *slot);
static void nurl__locals_release(NurlLocals *l) {
    nurl_journal_push_drop2(&l, 0, nurl__locals_release_slot);
    while (l->has) {
        int key = __builtin_ctzll(l->has);
        l->has &= l->has - 1;
        nurl__local_key[key].drop(0, l->at + nurl__local_key[key].off);
    }
    nurl_journal_forget_slot(&l);
    nurl_free(l);
}
static void nurl__locals_release_slot(void *slot) { nurl__locals_release(*(NurlLocals **)slot); }

/* The running context ends: its destructors find no values, and what one
 * puts back is dropped as well. */
NURL_TLS_FN void nurl_locals_end(void) {
    for (void **home = nurl__locals_home(); *home; home = nurl__locals_home()) {
        NurlLocals *l = (NurlLocals *)*home;
        *home = 0;
        nurl__locals_release(l);
    }
}

/* The block of a context that never ran, dropped by the running one, which
 * lends its place meanwhile: the destructors find what they would have
 * found at that context's end, and nothing they set stays with this one. */
static void nurl__locals_take_back(void *mine) {
    nurl_journal_push_drop2(mine, 0, nurl__locals_take_back);   /* (again, where a destructor panics) */
    nurl_locals_end();
    nurl_journal_forget_slot(mine);
    *nurl__locals_home() = *(void **)mine;
}
NURL_TLS_FN void nurl_locals_drop(void *block) {
    if (!block) return;
    void *mine = *nurl__locals_home();
    *nurl__locals_home() = block;
    nurl__locals_take_back(&mine);
}

/* What a context started here begins with: 0 when this one carries
 * nothing. `env` is the new context's closure environment, already its
 * own: a panic in a value's copy hook starts nothing and drops both. (The
 * schedulers ask through the two wrappers below, which a program that
 * makes no key does not even call: nothing then writes nurl__local_keys,
 * and the linker's optimiser folds the test.) */
static void nurl__env_slot(void *slot)         { nurl_closure_drop(*(void **)slot); }
static void nurl__locals_drop_slot(void *slot) { nurl_locals_drop(*(void **)slot); }
NURL_TLS_FN void *nurl_locals_copy(void *env) {
    NurlLocals *from = (NurlLocals *)*nurl__locals_home();
    if (__builtin_expect(!from || !from->has, 1)) return 0;
    NurlLocals *to = (NurlLocals *)nurl_zalloc((long long)sizeof *to + from->room);
    to->room = from->room;
    nurl_journal_push_drop2(&env, 0, nurl__env_slot);
    nurl_journal_push_drop2(&to, 0, nurl__locals_drop_slot);
    for (unsigned long long todo = from->has; todo; todo &= todo - 1) {
        int key = __builtin_ctzll(todo);
        /* (Asked again for each: the hook before may have changed them.) */
        if (!nurl_local_at(key)) continue;
        nurl__local_key[key].copy(0, key, to->at + nurl__local_key[key].off);
        to->has |= todo & -todo;
    }
    nurl_journal_forget_slot(&to);
    nurl_journal_forget_slot(&env);
    return to;
}

/* What was made for a context that could not be started, dropped: its values
 * and its closure's environment. */
static void nurl__unstarted_drop(void *locals, void *env) {
    nurl_journal_push_drop2(&env, 0, nurl__env_slot);
    nurl_locals_drop(locals);
    nurl_journal_forget_slot(&env);
    nurl_closure_drop(env);
}
static inline int   nurl__locals_any(void)          { return __atomic_load_n(&nurl__local_keys, __ATOMIC_RELAXED) != 0; }
static inline void *nurl__locals_for_new(void *env) { return nurl__locals_any() ? nurl_locals_copy(env) : 0; }

/* The running context is over: its values go, and its refcount cycles. A
 * destructor of either may leave more of the other. */
NURL_TLS_FN void nurl_context_end(void) {
    do {
        nurl_locals_end();
        nurl_cc_context_end();
    } while (*nurl__locals_home());
}
/* (A program that makes no key never calls that. The first key may be made by
 * a destructor of the cycles.) */
static inline void nurl__context_ended(void) {
    if (!nurl__locals_any()) nurl_cc_context_end();
    if (nurl__locals_any())  nurl_context_end();
}
