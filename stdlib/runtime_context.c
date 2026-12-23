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
 * starts a context with nurl__locals_for_new() as that block, and calls
 * nurl__locals_ended() on a context whose body has returned. Its random
 * source is nurl_rand_fill. */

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

/* ── Random identifiers ─────────────────────────────────────────────────
 * A 64-bit identifier out of the operating system's random source, never 0.
 * Each thread draws 1 KB at a time, so an identifier costs a copy and not a
 * system call; a byte is handed out once. (std/random.nu: rand_id) */
long long nurl_rand_fill(unsigned char *buf, long long n);
NURL_TLS_FN long long nurl_rand_id(void) {
    static NURL_CTX_TLS struct { long long left; unsigned char b[1024]; } pool;
    long long id = 0;
    while (id == 0) {
        if (pool.left == 0) {
            if (!nurl_rand_fill(pool.b, sizeof pool.b))
                nurl_panic("random: CSPRNG (nurl_rand_fill) failed");
            pool.left = sizeof pool.b;
        }
        pool.left -= (long long)sizeof id;
        __builtin_memcpy(&id, pool.b + pool.left, sizeof id);
    }
    return id;
}

/* ── Values a context carries (stdlib/std/local.nu) ─────────────────────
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
 * that ends drops what it holds (nurl_locals_end, on the context itself,
 * where a destructor may do whatever code of the program may). */
#define NURL_LOCAL_KEYS 64
typedef struct {
    long long off, size;
    void (*copy)(void *env, void *from, void *to);  /* a value of its own into `to` */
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
        key->copy = (void (*)(void *, void *, void *))copy;
        key->drop = (void (*)(void *, void *))drop;
        __atomic_store_n(&nurl__local_keys, k + 1, __ATOMIC_RELEASE);
    }
    __atomic_store_n(&nurl__local_making, 0, __ATOMIC_RELEASE);
    if (k >= NURL_LOCAL_KEYS)
        nurl_panic("local_new: a program can make 64 kinds of Local; make them once, at start");
    return k;
}

/* The running context's value of `key`, 0 when it has none. */
NURL_TLS_FN void *nurl_local_at(long long key) {
    NurlLocals *l = (NurlLocals *)*nurl__locals_home();
    return l && (l->has >> key & 1) ? l->at + nurl__local_key[key].off : 0;
}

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
        l = (NurlLocals *)nurl_realloc(l, (long long)sizeof *l + need);
        if (!had) l->has = 0;
        __builtin_memset(l->at + had, 0, (unsigned long)(need - had));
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

/* What a context started here begins with: 0 when this one carries
 * nothing. (The schedulers ask through the two wrappers below, which a
 * program that makes no key does not even call: nothing then writes
 * nurl__local_keys, and the linker's optimiser folds the test.) */
NURL_TLS_FN void *nurl_locals_copy(void) {
    NurlLocals *from = (NurlLocals *)*nurl__locals_home();
    if (__builtin_expect(!from || !from->has, 1)) return 0;
    NurlLocals *to = (NurlLocals *)nurl_zalloc((long long)sizeof *to + from->room);
    to->room = from->room;
    for (unsigned long long todo = from->has; todo; todo &= todo - 1) {
        const NurlLocalKey *k = &nurl__local_key[__builtin_ctzll(todo)];
        k->copy(0, from->at + k->off, to->at + k->off);
        to->has |= todo & -todo;
    }
    return to;
}

/* Drops the values of a block nobody runs with. */
void nurl_locals_drop(void *block) {
    NurlLocals *l = (NurlLocals *)block;
    if (!l) return;
    while (l->has) {
        int key = __builtin_ctzll(l->has);
        l->has &= l->has - 1;
        nurl__local_key[key].drop(0, l->at + nurl__local_key[key].off);
    }
    nurl_free(l);
}

/* The running context ends. A destructor may put a value back; whatever it
 * leaves is dropped as well. */
NURL_TLS_FN void nurl_locals_end(void) {
    for (void **home = nurl__locals_home(); *home; home = nurl__locals_home()) {
        void *l = *home;
        *home = 0;
        nurl_locals_drop(l);
    }
}
static inline void *nurl__locals_for_new(void) { return nurl__local_keys ? nurl_locals_copy() : 0; }
static inline void nurl__locals_ended(void)    { if (nurl__local_keys) nurl_locals_end(); }
