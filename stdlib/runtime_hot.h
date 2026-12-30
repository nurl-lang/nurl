/* Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * stdlib/runtime_hot.h — the runtime's functions that a program has in its own
 * code: an allocation that a freelist answers, a reference counted, a buffer or
 * a closure released, a word that threads share, a number's bits, a question about
 * the CPU. Each is a few instructions, and a call of it would be as many again.
 *
 * runtime_core.c includes this and defines them, as any other function. And
 * runtime_hot.c includes it once more to make stdlib/runtime.hot.bc, where each
 * is `extern inline` in the old GNU meaning: a body for whoever compiles a
 * program to put in place of the call (`available_externally` to LLVM), and no
 * definition. A program is compiled with that beside it and linked with the
 * runtime as machine code (nurl.sh, "One pass").
 *
 * So what stands here must be short, and must name nothing `static` of the
 * runtime's: what it reaches is NURL__SHARED, visible to the linker and to
 * nobody outside the program. */
#ifndef NURL_RUNTIME_HOT_H
#define NURL_RUNTIME_HOT_H

#ifdef NURL_RUNTIME_HOT_BODIES
#  define NURL_HOT extern inline __attribute__((gnu_inline))
#else
#  define NURL_HOT
#endif
#if defined(__ELF__)
#  define NURL__SHARED __attribute__((visibility("hidden")))
#else
#  define NURL__SHARED
#endif

/* NURL_TLS_FN marks every exported runtime function that touches a
 * thread-local, directly or through a static helper. A fiber can suspend
 * on one worker thread and resume on another, but the compiler assumes a
 * function never changes threads: once such a function is inlined into a
 * NURL function (the runtime is LTO bitcode), the thread-local's address
 * is computed once at that function's entry and reused after every call —
 * including a yield that moved the fiber. The fiber then read and wrote
 * another thread's journal and return-ownership channel (a double free in
 * a panic drain; `churn` in the recover_fiber_interleave test showed
 * `mov %fs:0x0` hoisted across nurl_fiber_yield). Out of line, the
 * address is computed on the thread the call runs on. The set is the
 * transitive closure over the runtime's call graph; nurl_fiber_yield and
 * its siblings in runtime_ffi.c were already out of line. */
#define NURL_TLS_FN __attribute__((noinline))
/* The few thread-locals the tiny, hot wrappers read (the return-ownership
 * channel, the journal's "anything to do?" checks) would pay a call per use
 * that way — +19% instructions per HTTP request. On ELF x86_64 / aarch64
 * they are read and written with one `asm volatile` instead, which the
 * compiler can neither hoist nor merge across a call, so those wrappers
 * stay inline and stay fiber-safe. The variables carry fixed, hidden
 * names (not `static`) so the assembly can name them after ThinLTO. */
#if !defined(__wasi__) && defined(__ELF__) && defined(__x86_64__)
#  define NURL_TLS_ASM 1
#  define NURL_TLS_LD(T, sym) __extension__ ({ T v_; \
       __asm__ volatile("mov %%fs:" #sym "@tpoff, %0" : "=r"(v_)); v_; })
#  define NURL_TLS_ST(sym, v) do { __typeof__(sym) v_ = (v); \
       __asm__ volatile("mov %0, %%fs:" #sym "@tpoff" :: "r"(v_) : "memory"); } while (0)
#elif !defined(__wasi__) && defined(__ELF__) && defined(__aarch64__)
#  define NURL_TLS_ASM 1
#  define NURL__TLS_ADR(sym) "mrs %1, tpidr_el0\n\tadd %1, %1, #:tprel_hi12:" #sym \
       ", lsl #12\n\tadd %1, %1, #:tprel_lo12_nc:" #sym "\n\t"
#  define NURL_TLS_LD(T, sym) __extension__ ({ T v_; void *a_; \
       __asm__ volatile(NURL__TLS_ADR(sym) "ldr %0, [%1]" : "=r"(v_), "=&r"(a_)); v_; })
#  define NURL_TLS_ST(sym, v) do { __typeof__(sym) v_ = (v); void *a_; \
       __asm__ volatile(NURL__TLS_ADR(sym) "str %0, [%1]" : "+r"(v_), "=&r"(a_) :: "memory"); } while (0)
#else
#  define NURL_TLS_ASM 0
#  define NURL_TLS_LD(T, sym) ((T)(sym))
#  define NURL_TLS_ST(sym, v) ((sym) = (v))
#endif
/* A wrapper whose thread-local accesses all go through NURL_TLS_LD/ST:
 * inline where those are asm, out of line where they are plain C. */
#if NURL_TLS_ASM
#  define NURL_TLS_WRAP
#else
#  define NURL_TLS_WRAP NURL_TLS_FN
#endif
/* The thread-locals they go to. */
#if defined(NURL_RUNTIME_HOT_BODIES)
#  define NURL_TLS_HOT extern __thread __attribute__((visibility("hidden")))
#elif defined(__wasi__) && !defined(__wasm_atomics__)
#  define NURL_TLS_HOT static
#else
#  define NURL_TLS_HOT __thread __attribute__((visibility("hidden"), used))
#endif

void *nurl_alloc(long long bytes);
void  nurl_free(void *ptr);

/* ── Allocation (runtime_core.c, §9 and §9a″) ── */
struct nurl__actr {
    unsigned long long alloc;
    unsigned long long freed;
    struct nurl__actr *next;
};
static inline void nurl__actr_bump(unsigned long long *slot) {
    __atomic_store_n(slot, __atomic_load_n(slot, __ATOMIC_RELAXED) + 1, __ATOMIC_RELAXED);
}
/* Is the thread's cache of freed blocks in its finer form, on glibc's own chunks
 * (§9a″)? Not under a sanitizer (§9a says why). */
#if defined(__SANITIZE_ADDRESS__)
#  define NURL__SC_ASAN 1
#elif defined(__has_feature)
#  if __has_feature(address_sanitizer)
#    define NURL__SC_ASAN 1
#  endif
#endif
#if defined(__SANITIZE_THREAD__)
#  define NURL_TSAN 1
#elif defined(__has_feature)
#  if __has_feature(thread_sanitizer)
#    define NURL_TSAN 1
#  endif
#endif
#if !defined(NURL__SC_ASAN) && !defined(NURL_TSAN) && defined(__GLIBC__) && NURL_TLS_ASM
#  define NURL__TILED 1
#endif
#ifdef NURL__TILED
enum {
    NURL__TL_CLASSES = 32,                     /* blocks of 24, 40, … 520 bytes */
    NURL__TL_BUDGET  = 1 << 20,                /* bytes of free blocks any class keeps */
    NURL__TL_KEEP    = 1 << 23,                /* … and of those cut for it, on top */
    NURL__TL_REGION  = 1 << 16,                /* the most one region holds */
};
NURL_TLS_HOT void              *nurl__tl_head[NURL__TL_CLASSES];
NURL_TLS_HOT unsigned           nurl__tl_room[NURL__TL_CLASSES];
NURL_TLS_HOT struct nurl__actr *nurl__tl_ctr;
#  if defined(__x86_64__)
#    define NURL__TL_LDX(T, sym, i, sz) __extension__ ({ T v_; \
         if (__builtin_constant_p(i)) __asm__ volatile("mov %%fs:" #sym "@tpoff+%c1, %0" : "=r"(v_) : "i"((i) * sz)); \
         else __asm__ volatile("mov %%fs:" #sym "@tpoff(,%1," #sz "), %0" : "=r"(v_) : "r"((size_t)(i))); v_; })
#    define NURL__TL_STX(sym, i, v, sz) do { __typeof__(v) v_ = (v); \
         if (__builtin_constant_p(i)) __asm__ volatile("mov %0, %%fs:" #sym "@tpoff+%c1" :: "r"(v_), "i"((i) * sz) : "memory"); \
         else __asm__ volatile("mov %0, %%fs:" #sym "@tpoff(,%1," #sz ")" :: "r"(v_), "r"((size_t)(i)) : "memory"); } while (0)
#    define NURL__TL_INCX(sym, i) do { \
         if (__builtin_constant_p(i)) __asm__ volatile("incl %%fs:" #sym "@tpoff+%c0" :: "i"((i) * 4) : "memory", "cc"); \
         else __asm__ volatile("incl %%fs:" #sym "@tpoff(,%0,4)" :: "r"((size_t)(i)) : "memory", "cc"); } while (0)
#  else
#    define NURL__TL_LDX(T, sym, i, sz) __extension__ ({ T v_; void *a_; \
         __asm__ volatile(NURL__TLS_ADR(sym) : "=&r"(v_), "=&r"(a_)); \
         __asm__ volatile("ldr %" NURL__TL_W##sz "0, [%1, %2]" : "=r"(v_) : "r"(a_), "r"((size_t)(i) * sz)); v_; })
#    define NURL__TL_STX(sym, i, v, sz) do { __typeof__(v) v_ = (v), t_; void *a_; \
         __asm__ volatile(NURL__TLS_ADR(sym) : "=&r"(t_), "=&r"(a_)); \
         __asm__ volatile("str %" NURL__TL_W##sz "0, [%1, %2]" :: "r"(v_), "r"(a_), "r"((size_t)(i) * sz) : "memory"); } while (0)
#    define NURL__TL_W8 "x"
#    define NURL__TL_W4 "w"
#    define NURL__TL_INCX(sym, i) NURL__TL_STX(sym, i, NURL__TL_LDX(unsigned, sym, i, 4) + 1, 4)
#  endif
/* The class whose blocks hold n bytes; NURL__TL_CLASSES or more: none. */
static inline size_t nurl__tl_class(size_t n) { return n <= 24 ? 0 : ((n + 7) >> 4) - 1; }
static inline void *nurl__tl_take(size_t c) {
    void *p = NURL__TL_LDX(void *, nurl__tl_head, c, 8);
    if (p) {
        NURL__TL_STX(nurl__tl_head, c, *(void **)p, 8);
        NURL__TL_INCX(nurl__tl_room, c);
    }
    return p;
}
NURL__SHARED void *nurl__alloc_miss(long long bytes);
/* A hit: a head that is not null means that the thread's counters are there
 * (nurl__tl_open comes before the first release that parks a block). Inline
 * in the program: for a size known there the class is a constant and the
 * whole is nine instructions. */
static inline void *nurl__tl_hit(size_t c) {
    void *p = nurl__tl_take(c);
    if (__builtin_expect(p != NULL, 1)) {
        struct nurl__actr *a = NURL_TLS_LD(struct nurl__actr *, nurl__tl_ctr);
        nurl__actr_bump(&a->alloc);
    }
    return p;
}
NURL_HOT NURL_TLS_WRAP void* nurl_alloc(long long bytes) {
    size_t c = nurl__tl_class((size_t)bytes);
    void *p = __builtin_expect(c < NURL__TL_CLASSES, 1) ? nurl__tl_hit(c) : NULL;
    return __builtin_expect(p != NULL, 1) ? p : nurl__alloc_miss(bytes);
}
#endif
/* Back-compat alias. */
NURL_HOT void* nurl_malloc(long long bytes) { return nurl_alloc(bytes); }

/* ── What a call hands back ── */
/* Dynamic string-return proof belongs to the executing thread. The compiler
 * captures it immediately after a call, before any destructor or defer can
 * publish another result. WASI without threads has one execution context. */
NURL_TLS_HOT long long nurl__ret_owned;
NURL_HOT NURL_TLS_WRAP long long nurl_ret_owned_get(void) { return NURL_TLS_LD(long long, nurl__ret_owned); }
NURL_HOT NURL_TLS_WRAP void nurl_ret_owned_set(long long proof) { NURL_TLS_ST(nurl__ret_owned, proof); }

/* Per-call ownership of a returned handle (String / Vec / owning struct or
 * enum, or an option of one), published by a callee whose paths differ
 * (docs/MEMORY.md §7.6). Kept apart from the string proof above: a caller
 * reads that one for callees that never publish it. */
NURL_TLS_HOT long long nurl__ret_hown;
NURL_HOT NURL_TLS_WRAP long long nurl_ret_hown_get(void) { return NURL_TLS_LD(long long, nurl__ret_hown); }
NURL_HOT NURL_TLS_WRAP void nurl_ret_hown_set(long long own) { NURL_TLS_ST(nurl__ret_hown, own); }

/* ── Closures' environments (docs/MEMORY.md §7.4) ── */
/* Closure environments (docs/MEMORY.md §7.4). A capturing closure's env is
 * one heap block whose first word points at a compiler-emitted descriptor:
 * the block's size, and two optional thunks over the captures that are
 * themselves closures — `drop` releases their envs, `clone` replaces each
 * with a fresh copy. Every owner of an env releases it through
 * nurl_closure_drop, so an env owning other envs frees the whole tree, and
 * a borrowed closure stored into an owning place (a struct field, another
 * closure's captures, a spawned fiber) is copied with nurl_closure_clone.
 * A closure that captures nothing has a null env; both calls accept it. */
typedef struct NurlCenvVt {
    long long size;
    void (*drop)(void *env);
    void (*clone)(void *env);
    void (*trace)(void *env, void *vis);   /* the owned handles, for the cycle collector */
    /* An env that only views some of its captures (a String, a Vec, a handle
     * the enclosing frame still owns and drops): `own` describes the same
     * env owning every one of them, and `adopt` copies the viewed ones in.
     * Both null when the env owns all it captures. */
    const struct NurlCenvVt *own;
    void (*adopt)(void *env);
    /* The crossing check (docs/MEMORY.md §6.5): panics unless every handle
     * whose copies are one state that the captures reach has no owner but
     * the env (or, in an env that views it, the binding it lends). Null
     * when no capture reaches one. */
    void (*sendck)(void *env, const char *what);
} NurlCenvVt;

/* An env its maker hands over: a closure literal (or a closure a call
 * returned) written as the argument of a spawn, which the caller does not
 * drop after the call (the compiler's gen_call). The low bit of its
 * descriptor word says so — descriptors are aligned — set by
 * nurl_closure_handover and taken off by the nurl_closure_own_copy that
 * adopts the env in place instead of copying it. Every reader of the
 * descriptor masks it, so a panic before the spawn (the journal drops the
 * env) or the crossing check sees the env as it was. */
#define NURL__CENV_HANDED ((uintptr_t)1)
static inline NurlCenvVt *nurl__cenv_vt(void *env) {
    return (NurlCenvVt *)(*(uintptr_t *)env & ~NURL__CENV_HANDED);
}

/* nurl_closure_drop past its NULL test. A module carries
 * nurl_closure_drop as an inline NULL test that calls this (emit_header in
 * compiler/nurlc.nu), as it does nurl_free: the most common release is of
 * NULL, a closure binding lent its value (a closure read out of a
 * container and only called) whose owner slot stays empty, and as a call
 * each such release reached the runtime's test (bench/
 * captured_closure_queue: 10M calls, 13 % of its instructions). */
NURL_HOT void nurl_closure_drop_nonnull(void *env) {
    NurlCenvVt *vt = nurl__cenv_vt(env);
    if (vt && vt->drop) vt->drop(env);
    nurl_free((char *)env);
}

void nurl_journal_push(void *p);   /* the panic journal, runtime_core.c */
void nurl_journal_forget(void *p);
NURL_HOT void *nurl_closure_clone(void *env) {
    if (!env) return NULL;
    NurlCenvVt *vt = nurl__cenv_vt(env);
    void *copy = nurl_alloc(vt->size);
    memcpy(copy, env, (size_t)vt->size);
    *(uintptr_t *)copy &= ~NURL__CENV_HANDED;
    if (vt->clone) {
        /* (AGORA-2055: a capture's copy may panic. The method holds the
         * captures it has copied by then; the block is held here.) */
        nurl_journal_push(copy);
        vt->clone(copy);
        nurl_journal_forget(copy);
    }
    return copy;
}

/* ── Bytes ── */
NURL_HOT void  nurl_memcpy(void *dst, const void *src, long long bytes) {
    /* Zero bytes touch nothing — not even a null source (an empty or
     * null string's bytes), which C's memcpy may not be handed. */
    if (bytes <= 0) return;
    memcpy(dst, src, (size_t)bytes);
}
NURL_HOT void  nurl_memset(void *dst, long long byte, long long bytes) {
    memset(dst, (int)byte, (size_t)bytes);
}

/* Overlap-safe sibling of nurl_memcpy — use when dst/src can alias
 * (e.g. shifting the tail of a buffer over its head after consuming a
 * prefix). nurl_memcpy stays strict so ASan keeps flagging accidents. */
NURL_HOT void  nurl_memmove(void *dst, const void *src, long long bytes) {
    if (bytes <= 0) return;
    memmove(dst, src, (size_t)bytes);
}

/* a[0..n) == b[0..n)? What two Strings, keys or slices of one length ask:
 * most are short, and those are two overlapping loads of each side with no
 * call. */
NURL_HOT long long nurl_bytes_same(const void *a, const void *b, long long n) {
    const char *p = (const char *)a, *q = (const char *)b;
    if (n >= 8) {
        uint64_t x, y, z, w;
        if (n > 16) return memcmp(p, q, (size_t)n) == 0;
        memcpy(&x, p, 8); memcpy(&y, q, 8);
        memcpy(&z, p + n - 8, 8); memcpy(&w, q + n - 8, 8);
        return ((x ^ y) | (z ^ w)) == 0;
    }
    if (n >= 4) {
        uint32_t x, y, z, w;
        memcpy(&x, p, 4); memcpy(&y, q, 4);
        memcpy(&z, p + n - 4, 4); memcpy(&w, q + n - 4, 4);
        return ((x ^ y) | (z ^ w)) == 0;
    }
    if (n <= 0) return 1;
    return ((p[0] ^ q[0]) | (p[n >> 1] ^ q[n >> 1]) | (p[n - 1] ^ q[n - 1])) == 0;
}

/* 4-byte-stride typed accessors for packed binary buffers (e.g. the
 * float32 / int32 arrays that GPU kernels, image data, and wire formats
 * use). The 8-byte nurl_peek/poke can't address a 4-byte array at
 * its natural stride; these can. Pure, dependency-free — they ship to
 * every target (no GPU required). i32 reads sign-extend; f32 round-trips
 * through the platform float so NURL's `f` (double) sees the widened
 * value and stores narrow it back. NULL base is a safe no-op / 0. */
NURL_HOT int  nurl_peek_i32(const void *base, long long idx) {
    if (!base) return 0;
    return ((const int*)base)[(size_t)idx];
}
NURL_HOT void nurl_poke_i32(void *base, long long idx, int val) {
    if (!base) return;
    ((int*)base)[(size_t)idx] = val;
}
NURL_HOT double nurl_peek_f32(const void *base, long long idx) {
    if (!base) return 0.0;
    return (double)((const float*)base)[(size_t)idx];
}
NURL_HOT void nurl_poke_f32(void *base, long long idx, double val) {
    if (!base) return;
    ((float*)base)[(size_t)idx] = (float)val;
}

/* The `bytes` bytes at `p` will be written soon (core/vec.nu:
 * _vec_prefetch_end). */
NURL_HOT void nurl_prefetch_write(void *p, long long bytes) {
    for (long long k = 0; k < bytes; k += 64) __builtin_prefetch((char *)p + k, 1, 3);
}

/* All of the `bytes` bytes at `p` can be read: said by nurlc of each slice that a
 * looping `simd` function is given (__simd_slice_facts), so that a loop may read an
 * element ahead of the test that the source has before it. It is a call, not
 * `llvm.assume` in the program's module, because not every LLVM takes a length
 * that is known at run time there: 22 does, and the verifier of 18 refuses the
 * module. The compiler that makes this file says what it can, and one before 22
 * says nothing. */
NURL_HOT void nurl_readable(const void *p, long long bytes) {
#if defined(__clang__) && defined(__has_builtin) && !defined(__apple_build_version__) && __clang_major__ >= 22
#  if __has_builtin(__builtin_assume_dereferenceable)
    __builtin_assume_dereferenceable(p, (size_t)bytes);
#  endif
#endif
    (void)p; (void)bytes;
}

/* ── Numbers ── */
/* IEEE-754 bit reinterpretation (memcpy = strict-aliasing-safe, zero-alloc).
 * Exposed to NURL via stdlib/std/floatbits.nu. f32 patterns are returned
 * zero-extended into the low 32 bits so they serialise as a plain u32. */
NURL_HOT long long nurl_f64_to_bits(double x) { long long b; memcpy(&b, &x, 8); return b; }
NURL_HOT double    nurl_bits_to_f64(long long b) { double x; memcpy(&x, &b, 8); return x; }
NURL_HOT long long nurl_f32_to_bits(float x) { unsigned int b; memcpy(&b, &x, 4); return (long long)b; }
NURL_HOT float     nurl_bits_to_f32(long long b) { unsigned int u = (unsigned int)b; float x; memcpy(&x, &u, 4); return x; }

/* IEEE-754 bit-pun helpers for stdlib/ext/msgpack.nu's float wire codec.
 * NURL's `#` cast does numeric conversion (fptosi/sitofp); these
 * reinterpret bits via memcpy — strict-aliasing-safe. */
NURL_HOT long long nurl_f64_bits(double x) {
    long long bits;
    memcpy(&bits, &x, 8);
    return bits;
}

NURL_HOT double nurl_f64_from_bits(long long bits) {
    double x;
    memcpy(&x, &bits, 8);
    return x;
}

NURL_HOT double nurl_f32_from_bits(long long bits) {
    unsigned int u = (unsigned int)bits;
    float f;
    memcpy(&f, &u, 4);
    return (double)f;
}

/* isnan/isinf are libm macros, not symbols — wrap for FFI. NURL's
 * `!=` lowers to `fcmp one` (ordered) so `x != x` is false for NaN. */
NURL_HOT long long nurl_is_nan(double x) { return __builtin_isnan(x) ? 1 : 0; }
NURL_HOT long long nurl_is_inf(double x) { return __builtin_isinf(x) ? 1 : 0; }

/* ── Counts ── */
/* Owner counts of library handles (stdlib/core/rcbox.nu, Cell): a count
 * of 1 read by an owner that RELEASES means it is the ONLY owner — nobody
 * else holds a reference that could share or release concurrently — so the
 * release may skip the locked read-modify-write. _share returns p's count
 * before the share; _release returns 1 when the caller was the last owner
 * and must free. The load is seq_cst, as every access to a count is, so the
 * runs of this code are the interleavings of its instructions, and for
 * every one of them an owner that reads 1 is the only holder
 * (formal/B/ArcSteps.lean, `rc_sole`).
 *
 * A share takes no such shortcut: it is asked of a borrow as often as of
 * an owner (a handle cloned out of a shared Arc's payload, a Mutex a struct
 * every thread reads holds), and several threads can borrow the one owner's
 * handle at once. Each would read 1 and store 2, and the count would lose
 * all but one of their shares (h211). */
NURL_HOT long long nurl_rc_share(void *p) {
    if (!p) return 0;
    long long *c = (long long *)p;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)c, 1);
#else
    return __atomic_fetch_add(c, 1, __ATOMIC_SEQ_CST);
#endif
}

NURL_HOT long long nurl_rc_release(void *p) {
    if (!p) return 0;
    long long *c = (long long *)p;
    /* (the builtin on every target, Windows too: a seq_cst load is a plain
     * load instruction, where a volatile read is ordered by nothing) */
    if (__atomic_load_n(c, __ATOMIC_SEQ_CST) == 1) return 1;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)c, -1) == 1;
#else
    return __atomic_sub_fetch(c, 1, __ATOMIC_SEQ_CST) <= 0;
#endif
}

/* Atomic refcount primitives over a heap-resident i64 for Arc[T].
 *   _inc returns the OLD value; _dec_fetch returns the NEW value
 *   (Arc's free path needs post-decrement == 0). All SEQ_CST. */
NURL_HOT long long nurl_atomic_i64_inc(void *p) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)p, 1);
#else
    return __atomic_fetch_add((long long*)p, 1, __ATOMIC_SEQ_CST);
#endif
}

NURL_HOT long long nurl_atomic_i64_dec_fetch(void *p) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)p, -1) - 1;
#else
    return __atomic_sub_fetch((long long*)p, 1, __ATOMIC_SEQ_CST);
#endif
}

/* Arc's two words (stdlib/std/arc.nu: [count][weak][value]).
 *
 * `count` is the strong handles. `weak` is the Weak handles plus one held
 * by the strong handles together, with one bit beside the number:
 * NURL_ARC_MADE, "a Weak was made of this block, ever". arc_downgrade sets
 * it in the same compare-and-swap that counts its Weak, and nothing
 * clears it.
 *
 * That bit is what lets the last drop of a block skip the locked
 * read-modify-writes. A releasing owner reads the count, then the weak
 * word. A count of 1: it is the only strong handle now. A weak word of
 * exactly 1 after that: no Weak was ever made, so none existed at the
 * load of the count, none could upgrade since, and only an owner makes a
 * Weak or another owner, which the reader alone is. Nothing can appear
 * after the load of the weak word either: the block is its to free.
 *
 * Without the bit the two loads cannot say that, in either order
 * (AGORA-1065). `weak` first, then the count: another owner downgrades and
 * drops its strong handle between them, and both read 1 under a live
 * Weak. The count first: a Weak upgrades and is dropped between them, and
 * both read 1 under a live strong handle. In both the block was freed
 * under a handle.
 *
 * Every access to the two words is one seq_cst operation, the loads too
 * (the same instruction as an acquire load on x86-64 and AArch64), so the
 * runs of this code are the interleavings of these operations. That is
 * the machine formal/B/ArcSteps.lean proves: `arc_sole` for the two loads
 * below, no access to a freed block, one drop, one free. */
#define NURL_ARC_MADE 0x4000000000000000LL

/* (the builtin on every target, Windows too: a seq_cst load is a plain
 * load instruction there, where the Interlocked spelling of one is a
 * locked compare-and-swap and a volatile read is ordered by nothing) */
static inline long long nurl__arc_load(long long *c) {
    return __atomic_load_n(c, __ATOMIC_SEQ_CST);
}

NURL_HOT long long nurl_arc_share(void *p) {
    if (!p) return 0;
    long long *c = (long long *)p;
    /* (always the locked add: a share can be asked of a borrow — see
     * nurl_rc_share) */
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)c, 1);
#else
    return __atomic_fetch_add(c, 1, __ATOMIC_SEQ_CST);
#endif
}

/* 0: other owners remain. 1: the caller was the last strong owner — the
 * value goes, and the strong handles' weak share with it
 * (nurl_arc_weak_release). 2: it was the only owner and no Weak was ever
 * made — the value goes and the block is its to free outright. */
NURL_HOT long long nurl_arc_release(void *p) {
    if (!p) return 0;
    long long *c = (long long *)p;
    /* (the weak word is looked at first as well: a block a Weak was made of
     * never takes the shortcut, and is then not asked for its count — a
     * load of the count right behind this thread's own clone or upgrade
     * waits for that locked write. The decision is the two loads after it.) */
    if (nurl__arc_load(c + 1) == 1 && nurl__arc_load(c) == 1 && nurl__arc_load(c + 1) == 1) return 2;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)c, -1) == 1;
#else
    return __atomic_sub_fetch(c, 1, __ATOMIC_SEQ_CST) <= 0;
#endif
}

/* A Weak's upgrade (stdlib/std/arc.nu): one more strong owner, but only
 * while there is still one — 1 when the count went up, 0 when it was zero. */
NURL_HOT long long nurl_atomic_i64_inc_if_live(void *p) {
    if (!p) return 0;
#ifdef _WIN32
    LONG64 cur = InterlockedCompareExchange64((volatile LONG64*)p, 0, 0);
    while (cur > 0) {
        LONG64 seen = InterlockedCompareExchange64((volatile LONG64*)p, cur + 1, cur);
        if (seen == cur) return 1;
        cur = seen;
    }
    return 0;
#else
    long long cur = __atomic_load_n((long long*)p, __ATOMIC_SEQ_CST);
    while (cur > 0) {
        if (__atomic_compare_exchange_n((long long*)p, &cur, cur + 1, 0,
                                        __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)) return 1;
    }
    return 0;
#endif
}

NURL_HOT long long nurl_atomic_i64_load(void *p) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedCompareExchange64((volatile LONG64*)p, 0, 0);
#else
    long long v;
    __atomic_load((long long*)p, &v, __ATOMIC_SEQ_CST);
    return v;
#endif
}

/* The read-modify-write half of stdlib/std/atomic.nu's `Atomic`: a counter
 * any number of threads change at once (transaction ids, log sequence
 * numbers, pin counts). All SEQ_CST. _fetch_add, _swap and _fetch_max
 * return the value BEFORE the operation; _cas returns the value it found,
 * which equals `expect` exactly when it stored `desired`. */
NURL_HOT void nurl_atomic_i64_store(void *p, long long v) {
    if (!p) return;
#ifdef _WIN32
    (void)InterlockedExchange64((volatile LONG64*)p, (LONG64)v);
#else
    __atomic_store_n((long long*)p, v, __ATOMIC_SEQ_CST);
#endif
}
/* A double kept in a word that several threads change (stdlib/std/metric.nu's
 * sums, smallest and greatest values). Relaxed: a reader takes each word for
 * what it is, and no other memory hangs on it. */
NURL_HOT void nurl_atomic_f64_add(void *p, double x) {
    long long was = __atomic_load_n((long long*)p, __ATOMIC_RELAXED);
    while (!__atomic_compare_exchange_n((long long*)p, &was, nurl_f64_to_bits(nurl_bits_to_f64(was) + x), 1,
                                        __ATOMIC_RELAXED, __ATOMIC_RELAXED)) {}
}
NURL_HOT void nurl_atomic_f64_min(void *p, double x) {
    long long was = __atomic_load_n((long long*)p, __ATOMIC_RELAXED);
    while (x < nurl_bits_to_f64(was) &&
           !__atomic_compare_exchange_n((long long*)p, &was, nurl_f64_to_bits(x), 1, __ATOMIC_RELAXED, __ATOMIC_RELAXED)) {}
}
NURL_HOT void nurl_atomic_f64_max(void *p, double x) {
    long long was = __atomic_load_n((long long*)p, __ATOMIC_RELAXED);
    while (x > nurl_bits_to_f64(was) &&
           !__atomic_compare_exchange_n((long long*)p, &was, nurl_f64_to_bits(x), 1, __ATOMIC_RELAXED, __ATOMIC_RELAXED)) {}
}

/* The store that lets a word's lock go (stdlib/std/span_data.nu): what was
 * written before it is seen by whoever then reads `v` there. It says no more,
 * so on x86-64 it is a plain store and not a locked exchange. */
NURL_HOT void nurl_atomic_i64_store_release(void *p, long long v) {
    if (p) __atomic_store_n((long long*)p, v, __ATOMIC_RELEASE);
}

NURL_HOT long long nurl_atomic_i64_fetch_add(void *p, long long d) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)p, (LONG64)d);
#else
    return __atomic_fetch_add((long long*)p, d, __ATOMIC_SEQ_CST);
#endif
}

NURL_HOT long long nurl_atomic_i64_swap(void *p, long long v) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedExchange64((volatile LONG64*)p, (LONG64)v);
#else
    return __atomic_exchange_n((long long*)p, v, __ATOMIC_SEQ_CST);
#endif
}

NURL_HOT long long nurl_atomic_i64_cas(void *p, long long expect, long long desired) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedCompareExchange64((volatile LONG64*)p, (LONG64)desired, (LONG64)expect);
#else
    __atomic_compare_exchange_n((long long*)p, &expect, desired, 0,
                                __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
    return expect;   /* unchanged on success; what was there on failure */
#endif
}

NURL_HOT long long nurl_atomic_i64_fetch_max(void *p, long long v) {
    if (!p) return 0;
#ifdef _WIN32
    LONG64 cur = InterlockedCompareExchange64((volatile LONG64*)p, 0, 0);
    while (cur < v) {
        LONG64 seen = InterlockedCompareExchange64((volatile LONG64*)p, (LONG64)v, cur);
        if (seen == cur) break;
        cur = seen;
    }
    return (long long)cur;
#else
    long long cur = __atomic_load_n((long long*)p, __ATOMIC_SEQ_CST);
    while (cur < v &&
           !__atomic_compare_exchange_n((long long*)p, &cur, v, 0,
                                        __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)) {}
    return cur;
#endif
}

#define NURL_ONCE_SLOTS 64
NURL__SHARED extern long long nurl__once_slots[NURL_ONCE_SLOTS];
/* The value published in slot `id`, 0 while there is none: what a user asks
 * first, on every use. Acquire, so that what the value points at is seen as
 * it was when it was published; a copy of the value kept in a NURL global,
 * whose accesses are relaxed, does not give that on a weakly ordered CPU. */
NURL_HOT long long nurl_once_get(long long id) {
    if (id < 0 || id >= NURL_ONCE_SLOTS) return 0;
    return __atomic_load_n(&nurl__once_slots[id], __ATOMIC_ACQUIRE);
}

/* ── A Vec released ── */
NURL__SHARED void nurl__vec_drop_elems(void *ctl, void (*elem_drop)(void*), long long elem_size);
NURL_HOT void nurl_vec_drop(void *ctl, void (*elem_drop)(void*), long long elem_size) {
    if (!ctl) return;
    if (elem_drop) { nurl__vec_drop_elems(ctl, elem_drop, elem_size); return; }
    long long *c = (long long*)ctl;
    void *data = (void*)(intptr_t)c[0];
    /* The buffer goes unless the handle is a view (cap < 0: it owns only
     * the control block) or a packed String (data at ctl+24, inside it). */
    if (c[2] >= 0 && data && data != (void*)((char*)ctl + 24)) nurl_free(data);
    nurl_free(ctl);
}

NURL_TLS_HOT long long nurl__jrnl_active;
#ifndef __wasi__
NURL__SHARED void nurl__vec_drain_run(void *ctl, char *base, long long from, long long to,
                                      void (*elem_drop)(void*), long long elem_size, void *own, void *blk);
/* nurl_vec_drop for a Vec whose elements may run a destructor of the
 * program's own when they are dropped. */
NURL_HOT NURL_TLS_WRAP void nurl_vec_drop_dtor(void *ctl, void (*elem_drop)(void*), long long elem_size) {
    if (!ctl) return;
    if (__builtin_expect(NURL_TLS_LD(long long, nurl__jrnl_active) != 0, 0) && elem_drop) {
        nurl__vec_drain_run(ctl, NULL, 0, 0, elem_drop, elem_size, NULL, NULL);
        return;
    }
    nurl_vec_drop(ctl, elem_drop, elem_size);
}
#endif

/* ── The CPU ── */
/* 1 when a NURL v128 lowers to real 128-bit vector registers — SSE2 on
 * x86-64, NEON on AArch64, simd128 on wasm — and 0 when it is scalarised,
 * as on a wasm32 module built without simd128. A kernel that only pays
 * off in registers (ChaCha20's four-blocks-a-lane layout keeps sixteen
 * vectors live: sixty-four scalars once scalarised) asks before it runs.
 * A link-time constant, so natively the question folds away. */
NURL_HOT long long nurl_simd128_native(void) {
#if defined(__wasm__) && !defined(__wasm_simd128__)
    return 0;
#else
    return 1;
#endif
}

/* -1 until nurl__cpu_detect has asked. */
NURL__SHARED extern int nurl__cpu_v3, nurl__cpu_v4, nurl__cpu_aes, nurl__cpu_vaes, nurl__cpu_vaes512, nurl__cpu_sha, nurl__cpu_adx;
NURL__SHARED void nurl__cpu_detect(void);
static inline int nurl__cpu_answer(const int *flag) {
    int v = __atomic_load_n(flag, __ATOMIC_RELAXED);
    if (__builtin_expect(v >= 0, 1)) return v;
    nurl__cpu_detect();
    return __atomic_load_n(flag, __ATOMIC_RELAXED);
}

NURL_HOT int nurl_cpu_x86_v3(void) {
    return nurl__cpu_answer(&nurl__cpu_v3);
}

/* Does this CPU have x86-64-v4 — x86-64-v3 plus AVX-512 F/BW/CD/DQ/VL,
 * with the OS saving the opmask and ZMM state? The dispatcher of a
 * `simd v4 @` function asks it before the v3 answer and picks the
 * `.x86v4` clone on 1: Skylake-SP, Ice Lake and later Intel server
 * parts, Zen 4 and later AMD. NURL_CPU_V4=0 takes it away, and so does
 * NURL_CPU_V3=0. */
NURL_HOT int nurl_cpu_x86_v4(void) {
    return nurl__cpu_answer(&nurl__cpu_v4);
}

/* Does this CPU have the crypto tier — x86-64-v2 + AES-NI + PCLMULQDQ?
 *
 * The predicate behind the hardware crypto primitives (nurl_v128_aes*,
 * nurl_v128_clmul_*): nurlc compiles every function that uses one with
 * exactly this feature set, gates each such function's entry on this
 * answer, and lets a `simd` function's dispatcher pick its AES clones
 * with it. nurlc declares it `readnone`: it always returns the same
 * value, so the optimiser may merge and hoist the gate — the cache
 * write on a first, lazy call is invisible to the module. */
NURL_HOT int nurl_cpu_x86_aes(void) {
    return nurl__cpu_answer(&nurl__cpu_aes);
}

/* Does this CPU have the VAES tier — x86-64-v3 + AES-NI + PCLMULQDQ +
 * VAES + VPCLMULQDQ, the feature set nurlc compiles every function that
 * uses a v256 crypto primitive (nurl_v256_aes*, nurl_v256_clmul_*) with?
 * Ice Lake, Tiger Lake, Alder Lake and later Intel, Zen 3 and later AMD.
 * `readnone` to nurlc, like the AES answer. NURL_CPU_VAES=0 takes it
 * away (and NURL_CPU_V3=0 or NURL_CPU_AES=0 does too). */
NURL_HOT int nurl_cpu_x86_vaes(void) {
    return nurl__cpu_answer(&nurl__cpu_vaes);
}

/* Does this CPU have the AVX-512 VAES tier — the VAES tier plus
 * x86-64-v4 (AVX-512 F/BW/CD/DQ/VL, with the OS saving ZMM state) — the
 * feature set of every function that uses a v512 crypto primitive
 * (nurl_v512_aes*, nurl_v512_clmul_*)? Ice Lake server, Sapphire Rapids
 * and later Intel, Zen 4 and later AMD. NURL_CPU_VAES512=0 takes it
 * away, and so does anything that takes the VAES tier away. */
NURL_HOT int nurl_cpu_x86_vaes512(void) {
    return nurl__cpu_answer(&nurl__cpu_vaes512);
}

/* Does this CPU have the SHA tier — x86-64-v2 + the SHA extensions, the
 * feature set nurlc compiles every function that uses a nurl_v128_sha256*
 * primitive with? Goldmont, Ice Lake and later Intel, every Zen. Not on
 * the AES chain (above). `readnone` to nurlc, like the AES answer.
 * NURL_CPU_SHA=0 takes it away. */
NURL_HOT int nurl_cpu_x86_sha(void) {
    return nurl__cpu_answer(&nurl__cpu_sha);
}

/* Does this CPU have the ADX tier — BMI2 (MULX) and ADX (ADCX / ADOX)?
 * Broadwell and later Intel, Zen and later AMD. Unlike the crypto tiers
 * it has no gate: nurl_mac_row asks it itself and takes its portable
 * loop on a CPU without it. `readnone` to nurlc, like the AES answer.
 * NURL_CPU_ADX=0 takes it away. */
NURL_HOT int nurl_cpu_x86_adx(void) {
    return nurl__cpu_answer(&nurl__cpu_adx);
}

#endif
