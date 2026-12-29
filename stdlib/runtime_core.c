/*
 * NURL runtime — stdlib/runtime_core.c   (bootstrap core)
 *
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * The "bootstrap core" half of the runtime (A9 split). This is the
 * irreducible set a self-hosting / `no_std` target must provide: the OOM
 * policy, toolchain version, Win32 portability shims, basic stdio I/O,
 * string ops, file/dir access, the allocator + panic-unwind journal,
 * IEEE-754 bit access + math wrappers, and panic/recover (§20 — a
 * language primitive that depends only on the journal + libc setjmp).
 *
 * It is a self-contained translation unit (all system-header includes
 * and feature macros live here) with ZERO references into the FFI half,
 * so `clang -c stdlib/runtime_core.c` alone yields the core symbol set
 * a bootstrap/`no_std` profile links against (ROADMAP D2).
 *
 * The external-world bridges (HTTP, process, sockets/TLS, DNS, signals,
 * async fibers + reactor) live in stdlib/runtime_ffi.c. The two are
 * stitched into one translation unit — the historical stdlib/runtime.o —
 * by the stdlib/runtime.c aggregator, which #includes this file then the
 * FFI file. The default build path is unchanged: `clang -c
 * stdlib/runtime.c -o stdlib/runtime.o` still produces the same object.
 *
 * All functions use the "nurl_" prefix to avoid colliding with libc.
 */

#ifndef _CRT_SECURE_NO_WARNINGS
#  define _CRT_SECURE_NO_WARNINGS
#endif
#ifdef _MSC_VER
#  define strdup _strdup
#endif
#ifndef _GNU_SOURCE
#  define _GNU_SOURCE   /* memmem() */
#endif
/* MinGW: claim <pthread_time.h>'s include guard so <time.h> below cannot
 * pull its body in. The mingw-w64 that zig 0.16 ships (0.13 predates it)
 * defines clock_gettime and nanosleep there as `static __inline__`
 * forwarders to libwinpthread's clock_gettime64 / nanosleep64. `static`
 * emits no external symbol, and std/time.nu binds both as plain `c`
 * imports, so the runtime still has to export those exact names — which
 * the header's own definitions turn into a redefinition error. Suppress
 * the header and let this file's definitions (search: "UCRT <time.h>
 * defines struct timespec") be the whole story. Nothing here needs the
 * rest of it: the CLOCK_* macros are defined below under #ifndef, and
 * clock_getres / clock_nanosleep / TIMER_ABSTIME are unused. */
#if defined(_WIN32) && !defined(_MSC_VER) && !defined(WIN_PTHREADS_TIME_H)
#  define WIN_PTHREADS_TIME_H
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <stdint.h>
/* offsetof — used by the sockaddr_un layout constants below. glibc drags
 * it in transitively, FreeBSD's headers do not, so the omission compiled
 * on Linux and failed only on the BSD leg. Include it where every
 * platform sees it, not inside the _WIN32 branch further down. */
#include <stddef.h>
#include <sys/stat.h>
#include <errno.h>
#include "nurl_find.h"
/* errno, re-derived on every access. errno is a thread-local, and libc
 * declares its accessor `const` (glibc/musl `__errno_location`, Apple and
 * FreeBSD `__error`), so the compiler may compute its address once per
 * function — hoisted out of a loop, merged across calls. A fiber can
 * suspend on one worker thread and resume on another, and the runtime is
 * LTO bitcode inlined into NURL code that parks (tcp_read_chunk_async:
 * read → EAGAIN → park → read again): the reused address then reads the
 * OLD thread's errno, an EAGAIN misread as a dead socket or the other way
 * round. Every errno access in this translation unit therefore calls
 * through a volatile function pointer — an indirect call the optimiser
 * can neither merge nor hoist, so the address is computed on the thread
 * the access runs on. Error paths only, so the extra load is free;
 * tools/check_errno_fiber_safe.sh checks no direct accessor call is left.
 * Not needed on Windows: the CRT's errno is `(*_errno())` and _errno is
 * declared without `const`, so every access already calls it on the
 * thread it runs on. WASI has no fibers that migrate. */
#if !defined(_WIN32) && !defined(__wasi__)
static int *nurl__errno_addr(void) { return &errno; }
static int *(*volatile nurl__errno_fn)(void) = nurl__errno_addr;
#  undef errno
#  define errno (*nurl__errno_fn())
#endif
#include <math.h>
#include <time.h>
#ifndef __wasi__
/* WASI's libc rejects <setjmp.h> unless built with Wasm EH; the panic
 * model degrades to abort-on-panic there (same as signals/threads). */
#include <setjmp.h>
#endif
#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <winsock2.h>
#  include <ws2tcpip.h>
#  include <windows.h>
#  include <io.h>
#  include <fcntl.h>
#endif
#ifdef _WIN32
#  include <process.h>
/* mingw-w64 ships winpthreads (<pthread.h>, POSIX names). MSVC-target
 * clang (the official LLVM installer) has no pthread.h at all, so we
 * provide a minimal Win32-backed shim with the same exported names —
 * SRWLOCK for mutexes, CONDITION_VARIABLE for condvars, _beginthreadex
 * for threads. The NURL stdlib (thread.nu/channel.nu/cell.nu) calls
 * these symbols via FFI, so they must be real exported functions, not
 * macros. Attr/rwlock types exist only so nurl_native_sizeof can
 * report a size; no attr/rwlock operations are reachable on Win32. */
#  if defined(__has_include)
#    if __has_include(<pthread.h>)
#      define NURL_HAVE_PTHREAD_H 1
#    endif
#  else
#    define NURL_HAVE_PTHREAD_H 1   /* non-clang compilers: assume winpthreads */
#  endif
#  ifdef NURL_HAVE_PTHREAD_H
#    include <pthread.h>  /* winpthreads — same names as POSIX */
#  else
#    define NURL_WIN32_PTHREAD_SHIM 1
#    include <process.h>  /* _beginthreadex */

typedef SRWLOCK            pthread_mutex_t;
typedef CONDITION_VARIABLE pthread_cond_t;
typedef HANDLE             pthread_t;
typedef void              *pthread_attr_t;
typedef void              *pthread_mutexattr_t;
typedef void              *pthread_condattr_t;
typedef SRWLOCK            pthread_rwlock_t;

/* NURL closures compile to void(*)(void*); the void* return is always
 * discarded through a throwaway slot on join, same as the POSIX path. */
typedef struct { void *(*fn)(void *); void *arg; } nurl__thr_boot;

static unsigned __stdcall nurl__thr_tramp(void *p) {
    nurl__thr_boot b = *(nurl__thr_boot *)p;
    free(p);
    b.fn(b.arg);
    return 0;
}

int pthread_create(pthread_t *t, const pthread_attr_t *attr,
                   void *(*fn)(void *), void *arg) {
    (void)attr;
    nurl__thr_boot *b = (nurl__thr_boot *)malloc(sizeof *b);
    if (!b) return EAGAIN;
    b->fn = fn; b->arg = arg;
    uintptr_t h = _beginthreadex(NULL, 0, nurl__thr_tramp, b, 0, NULL);
    if (!h) { free(b); return EAGAIN; }
    *t = (HANDLE)h;
    return 0;
}
int pthread_join(pthread_t t, void **rv) {
    if (rv) *rv = NULL;
    if (!t) return EINVAL;
    WaitForSingleObject(t, INFINITE);
    CloseHandle(t);
    return 0;
}
int pthread_detach(pthread_t t) {
    if (t) CloseHandle(t);
    return 0;
}

int pthread_mutex_init(pthread_mutex_t *m, const pthread_mutexattr_t *a) {
    (void)a; InitializeSRWLock(m); return 0;
}
int pthread_mutex_lock(pthread_mutex_t *m)    { AcquireSRWLockExclusive(m); return 0; }
int pthread_mutex_unlock(pthread_mutex_t *m)  { ReleaseSRWLockExclusive(m); return 0; }
int pthread_mutex_destroy(pthread_mutex_t *m) { (void)m; return 0; }

int pthread_cond_init(pthread_cond_t *c, const pthread_condattr_t *a) {
    (void)a; InitializeConditionVariable(c); return 0;
}
int pthread_cond_wait(pthread_cond_t *c, pthread_mutex_t *m) {
    return SleepConditionVariableSRW(c, m, INFINITE, 0) ? 0 : EINVAL;
}
int pthread_cond_signal(pthread_cond_t *c)    { WakeConditionVariable(c); return 0; }
int pthread_cond_broadcast(pthread_cond_t *c) { WakeAllConditionVariable(c); return 0; }
int pthread_cond_destroy(pthread_cond_t *c)   { (void)c; return 0; }

/* Static initialisers and one-time init, which the fiber runtime and its
 * reactor (runtime_ffi.c §24/§25) use. An SRW lock's static initialiser
 * is the zeroed lock, as PTHREAD_MUTEX_INITIALIZER is for a POSIX mutex;
 * pthread_once is InitOnceExecuteOnce, whose callback takes a context
 * pointer — the init function rides in it. */
#    define PTHREAD_MUTEX_INITIALIZER SRWLOCK_INIT
#    define PTHREAD_COND_INITIALIZER  CONDITION_VARIABLE_INIT
typedef INIT_ONCE pthread_once_t;
#    define PTHREAD_ONCE_INIT INIT_ONCE_STATIC_INIT
static BOOL CALLBACK nurl__once_tramp(PINIT_ONCE o, PVOID fn, PVOID *ctx) {
    (void)o; (void)ctx;
    ((void (*)(void))fn)();
    return TRUE;
}
int pthread_once(pthread_once_t *o, void (*fn)(void)) {
    return InitOnceExecuteOnce(o, nurl__once_tramp, (PVOID)fn, NULL) ? 0 : EINVAL;
}
/* Thread-specific keys, for the two per-thread caches that hand their
 * contents back when a thread exits (the allocator cache, §9a; the
 * recycled control blocks, §9a′). Fiber-local storage is the Win32 hook
 * with a destructor: FlsAlloc's callback runs in the exiting thread for
 * every non-NULL value, as a pthread_key destructor does — threads are
 * Win32 threads here (_beginthreadex), never Win32 fibers, so FLS is
 * per-thread storage. One calling convention on x64: the destructor's
 * type is the callback's. */
typedef DWORD pthread_key_t;
int pthread_key_create(pthread_key_t *k, void (*dtor)(void *)) {
    DWORD i = FlsAlloc((PFLS_CALLBACK_FUNCTION)dtor);
    if (i == FLS_OUT_OF_INDEXES) return EAGAIN;
    *k = i;
    return 0;
}
int pthread_setspecific(pthread_key_t k, const void *v) {
    return FlsSetValue(k, (PVOID)v) ? 0 : EINVAL;
}
void *pthread_getspecific(pthread_key_t k) { return FlsGetValue(k); }
#  endif /* NURL_WIN32_PTHREAD_SHIM */
#endif
#if defined(__SSE2__)
#  include <emmintrin.h>
#endif
/* glibc backtrace — feeds nurl_panic when recover propagates to the top.
 * Source lines need `addr2line` against a --debug binary. */
#if defined(__GLIBC__) && !defined(__wasi__) && !defined(_MSC_VER)
#  include <execinfo.h>
#  define NURL_HAVE_EXECINFO 1
#endif

/* ── strlen, word at a time (wasm32-wasi only) ──────────────────
 * `zig cc --target=wasm32-wasi` resolves `strlen` from its own
 * compiler_rt shim before wasi-libc's, and that shim is a byte loop:
 * `while (s[n] != 0) n += 1;`. NURL's runtime calls strlen on every
 * strdup and every symbol-table key, so a compiled NURL module spends
 * most of its time there — a nurlc.wasm self-compile executed 4.7 of its
 * 7.8 billion wasm instructions inside `compiler_rt.strlen`, 60 % of the
 * whole run, and the same loop is the top frame under the reference JIT.
 *
 * A definition here wins the link: runtime.wasm.o is a plain object on
 * the command line, so the archive member is never pulled and there is
 * no duplicate symbol. This is the musl algorithm — align, then scan a
 * word at a time with the has-zero trick, which wasm32 does in one i32
 * load and three arithmetic ops per four bytes.
 *
 * wasm only. On every native target libc's strlen is a vectorised
 * routine this could not beat, and overriding it would be a pessimisation
 * as well as a surprise. */
#ifdef __wasi__
#include <limits.h>
size_t strlen(const char *s) {
    const char *a = s;
    for (; (uintptr_t)s % sizeof(size_t); s++)
        if (!*s) return (size_t)(s - a);
    const size_t *w = (const size_t *)(const void *)s;
#define NURL__ONES    ((size_t)-1 / UCHAR_MAX)
#define NURL__HIGHS   (NURL__ONES * (UCHAR_MAX / 2 + 1))
#define NURL__HASZERO(x) (((x) - NURL__ONES) & ~(x) & NURL__HIGHS)
    for (; !NURL__HASZERO(*w); w++)
        ;
    for (s = (const char *)w; *s; s++)
        ;
    return (size_t)(s - a);
}

/* strchr and strstr for the same reason and one more: zig's measure the
 * whole string before they look at it, so a hit near the start of a long
 * one costs its length — nurlc.wasm, which asks such questions of the IR it
 * is writing, spent 89 % of a large program's compile in strstr. These stop
 * at the first hit, as every other libc's do. */
char *strchr(const char *s, int c) {
    unsigned char ch = (unsigned char)c;
    for (; (uintptr_t)s % sizeof(size_t); s++) {
        if ((unsigned char)*s == ch) return (char *)s;
        if (!*s) return NULL;
    }
    const size_t *w = (const size_t *)(const void *)s;
    size_t k = NURL__ONES * ch;
    for (; !NURL__HASZERO(*w) && !NURL__HASZERO(*w ^ k); w++)
        ;
    for (s = (const char *)w; (unsigned char)*s != ch; s++)
        if (!*s) return NULL;
    return (char *)s;
}
#undef NURL__HASZERO
#undef NURL__HIGHS
#undef NURL__ONES

char *strstr(const char *hay, const char *needle) {
    const unsigned char *n = (const unsigned char *)needle;
    if (!n[0]) return (char *)hay;
    const unsigned char *h = (const unsigned char *)strchr(hay, n[0]);
    if (!h || !n[1]) return (char *)h;
    /* The needle's first four bytes (fewer when it is shorter) against the
     * last four read, one byte a step. */
    uint32_t want = 0, have = 0, mask = 0;
    size_t first = 0;
    for (; first < 4 && n[first]; first++) {
        want = want << 8 | n[first];
        mask = mask << 8 | 0xff;
        have = have << 8 | h[first];
        if (!h[first]) return NULL;
    }
    size_t tried = 0;
    for (const unsigned char *at = h;; at++) {
        if ((have & mask) == want) {
            size_t k = first;
            while (n[k] && at[k] == n[k]) k++;
            if (!n[k]) return (char *)at;
            if (!at[k]) return NULL;  /* what is left is shorter than the needle */
            /* A string that keeps almost matching: the library's search
             * skips ahead by more than one. */
            tried += k;
            if (tried > 256 && tried > 8 * (size_t)(at - h))
                return (char *)memmem(at + 1, strlen((const char *)at + 1), n, strlen(needle));
        }
        unsigned char c = at[first];
        if (!c) return NULL;
        have = have << 8 | c;
    }
}
#endif

/* ── OOM is fatal, loudly — runtime-wide ────────────────────────
 * Returning NULL into NURL code would be UB-ish on every target, but on
 * wasm32 it is INSIDIOUS: address 0 is ordinary writable linear memory,
 * so a NULL-backed string/vec silently corrupts state instead of
 * faulting — observed as nurlc.wasm "hanging" forever in borrowck once
 * the 4 GiB linear-memory ceiling was hit. Every allocation in this file
 * funnels through these checked wrappers (the macros below rebind the
 * libc names for the rest of the file). A site that genuinely wants to
 * observe OOM calls the libc function parenthesised: `(realloc)(p, n)`.
 * fprintf only on the failure path — no allocation. */
/* State to put back before an out-of-memory exit: nurl_read_password's
 * terminal (or console) mode while its echo is off. The slot's state, read
 * and written atomically: 0 empty; 4 a prompt filling it; 1 armed (the
 * restore and its saved mode are the arming prompt's); 2 the mode being put
 * back (by an exit, or by the prompt itself); 3 put back by an exit; 5 shut
 * by an exit that found it empty.
 *  - A prompt claims the slot (0 -> 4) before its echo goes off, waiting for
 *    another prompt's to be emptied, keeps it while it turns echo off, and
 *    only then arms it (-> 1): exits wait while it is 4, so none acts between
 *    the claim and the arming.
 *  - An exit takes an armed restore (1 -> 2), runs it and marks it done (3);
 *    finding the slot empty it shuts it (0 -> 5), so no prompt claims it and
 *    turns echo off while the exit goes on. Finding the slot being filled or
 *    a restore running (4, 2), or losing a race, it looks again; so no exit
 *    ends the process with echo off.
 *  - The prompt takes its restore back (1 -> 2) before it puts the mode back
 *    itself, and empties the slot (0) after: exits wait meanwhile, and no
 *    exit runs the restore once the prompt has let go of the terminal. If an
 *    exit took it first, the prompt waits for it (the process is ending).
 * The restores make system calls and allocate nothing, so the exit that runs
 * one cannot re-enter here. */
static int nurl__oom_rs_state;
static void (*nurl__oom_restore)(void);
static int nurl__oom_rs_try_claim(void) {
    int want = 0;
    return __atomic_compare_exchange_n(&nurl__oom_rs_state, &want, 4, 0,
                                       __ATOMIC_ACQUIRE, __ATOMIC_RELAXED);
}
static void nurl__oom_rs_arm(void (*restore)(void)) {
    nurl__oom_restore = restore;
    __atomic_store_n(&nurl__oom_rs_state, 1, __ATOMIC_RELEASE);
}
static void nurl__oom_rs_release(void) {
    __atomic_store_n(&nurl__oom_rs_state, 0, __ATOMIC_RELEASE);
}
/* The prompt's: 1 if it holds the restore now (state 2) and must put the
 * mode back itself, then empty the slot; 0 if an exit put it back. */
static int nurl__oom_rs_take(void) {
    int want = 1;
    if (__atomic_compare_exchange_n(&nurl__oom_rs_state, &want, 2, 0,
                                    __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
        return 1;
    while (__atomic_load_n(&nurl__oom_rs_state, __ATOMIC_ACQUIRE) != 3) { }
    return 0;
}
static void nurl__oom(unsigned long long bytes) {
    for (;;) {
        int st = __atomic_load_n(&nurl__oom_rs_state, __ATOMIC_ACQUIRE);
        if (st == 1) {
            int want = 1;
            if (__atomic_compare_exchange_n(&nurl__oom_rs_state, &want, 2, 0,
                                            __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
                nurl__oom_restore();
                __atomic_store_n(&nurl__oom_rs_state, 3, __ATOMIC_RELEASE);
                break;
            }
            continue;
        }
        if (st == 0) {
            int want0 = 0;
            if (__atomic_compare_exchange_n(&nurl__oom_rs_state, &want0, 5, 0,
                                            __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
                break;                      /* shut: no prompt claims it now */
            continue;
        }
        if (st == 4 || st == 2) continue;   /* being filled, or put back: look again */
        break;                              /* put back, or shut, by an exit */
    }
    fprintf(stderr, "nurl: out of memory (requested %llu bytes)\n", bytes);
    fflush(stderr);
    /* abort() skips stdio cleanup — push whatever the program had
     * already printed (stdout is block-buffered when redirected; see
     * nurl_print) before the process dies. */
    fflush(stdout);
    abort();
}
/* (Never null, for a size of 0 either, where C allows it: nurlc says so of
 * nurl_alloc and nurl_zalloc, emit_header.) */
static void *nurl__xmalloc(size_t n) {
    void *p = malloc(n ? n : 1);
    if (!p) nurl__oom((unsigned long long)n);
    return p;
}
static void *nurl__xcalloc(size_t a, size_t b) {
    void *p = a && b ? calloc(a, b) : calloc(1, 1);
    if (!p) nurl__oom((unsigned long long)a * b);
    return p;
}
/* 1 when the program runs under a Valgrind tool, or when this target has no way
 * to ask although there is a Valgrind for it. Valgrind replaces malloc with its
 * own, whose blocks have no glibc header — the word before one is a redzone,
 * and nurl__sc_probe_hdr's read of it was an "Invalid read of size 8" in every
 * program run under memcheck (twelve, one per probed size), noise in front of
 * any real report. The probe then failed and the library query was used, as it
 * should be, so nothing was wrong but the read itself. Ask first: the client
 * request RUNNING_ON_VALGRIND (valgrind.h's own instruction sequence, inlined
 * so the runtime needs no valgrind headers to build) answers non-zero under
 * any valgrind tool and is a no-op rotate sequence on bare metal. */
__attribute__((unused)) static int nurl__on_valgrind(void) {
#if defined(_WIN32) || defined(__wasm__)
    return 0;                                  /* (there is none) */
#elif defined(__x86_64__) || defined(__aarch64__)
    unsigned long args[6] = { 0x1001 /* VG_USERREQ__RUNNING_ON_VALGRIND */, 0, 0, 0, 0, 0 };
    unsigned long res = 0;
#  if defined(__x86_64__)
    __asm__ volatile("rolq $3,  %%rdi ; rolq $13, %%rdi\n\t"
                     "rolq $61, %%rdi ; rolq $51, %%rdi\n\t"
                     "xchgq %%rbx,%%rbx"
                     : "=d"(res) : "a"(&args[0]), "0"(0UL) : "cc", "memory");
#  else
    __asm__ volatile("mov x3, %1\n\t"
                     "mov x4, %2\n\t"
                     "ror x12, x12, #3  ;  ror x12, x12, #13\n\t"
                     "ror x12, x12, #51 ;  ror x12, x12, #61\n\t"
                     "orr x10, x10, x10\n\t"
                     "mov %0, x3"
                     : "=r"(res) : "r"(0UL), "r"(&args[0]) : "cc", "memory", "x3", "x4");
#  endif
    return res != 0;
#else
    return 1;
#endif
}
/* The owned empty string (§9a): nurl_strdup and nurl_strdup_n give every
 * empty copy this one immortal block instead of a fresh allocation, and
 * releasing it does nothing. Declared ahead of the libc wrappers so they
 * pass over it too — an owned NURL string can reach the FFI half's free()
 * (nurl_http_response_free releases what the pure-NURL client built) and
 * realloc(). 64 zero bytes on a line of their own: a wide load past the
 * terminator stays inside, and a store of the terminator (s[len] = 0)
 * leaves it as it was. */
/* The word before it reads as a chunk size no freelist class has, so that a
 * release looks at one word and sends it to the path that tells it apart
 * (nurl_free_nonnull). A module names it too: its nurl_strdup and nurl_free
 * answer for the empty string in place (emit_header in compiler/nurlc.nu). */
_Alignas(64) struct { size_t pad[64 / sizeof(size_t) - 1], size; char text[64]; } nurl_empty_blk = { .size = ~(size_t)0 };
#define nurl__empty_str (nurl_empty_blk.text)
static void *nurl__xrealloc(void *q, size_t n) {
    if (q == (void *)nurl__empty_str) {
        /* Growing it starts a block holding what it held, the terminator;
         * shrinking it to nothing releases it, as realloc(p, 0) does.
         * (NURL code grows strings through nurl_realloc, which counts the
         * new block; this is the runtime's own C, whose frees are libc's.) */
        if (!n) return NULL;
        void *p = malloc(n);
        if (!p) nurl__oom((unsigned long long)n);
        *(char *)p = 0;
        return p;
    }
    void *p = realloc(q, n);
    if (!p && n) nurl__oom((unsigned long long)n);
    return p;
}
static void nurl__xfree(void *p) {
    if (p != (void *)nurl__empty_str) free(p);
}
/* Duplication routes through nurl_strdup (§9a) rather than libc's
 * strdup, so a copy comes off the small-allocation cache like every
 * other NURL allocation. The block is an ordinary libc chunk either
 * way, so a site that frees one of these with plain free() — several
 * in the FFI half do — keeps working. */
void *nurl_alloc(long long bytes);  /* §9a */
void *nurl_closure_clone(void *env);  /* closure envs, see below */
void *nurl_closure_own_copy(void *env);  /* …owning what it only viewed */
void nurl_closure_handover(void *env);  /* …which the next own_copy takes as is */
void  nurl_free(void *ptr);  /* §9a */
void *nurl_realloc(void *ptr, long long bytes);  /* §9a */
void  nurl_free_nonnull(void *ptr);
void  nurl_closure_drop(void *env);  /* closure envs, see nurl_closure_clone */
void  nurl_closure_drop_nonnull(void *env);
char *nurl_strdup(const char *s);   /* §9a */
static char *nurl__xstrdup(const char *s) {
    /* The runtime's own copies stay blocks of their own, never the shared
     * empty string: C code here may write into one or hand it to a
     * library that frees it. */
    if (s && !*s) {
        char *p = (char *)nurl_alloc(1);  /* aborts on OOM, never NULL */
        *p = 0;
        return p;
    }
    char *p = nurl_strdup(s);
    if (!p && s) nurl__oom((unsigned long long)strlen(s) + 1);
    return p;
}
#define malloc(n)     nurl__xmalloc(n)
#define calloc(a, b)  nurl__xcalloc(a, b)
#define realloc(p, n) nurl__xrealloc(p, n)
#define strdup(s)     nurl__xstrdup(s)
#define free(p)       nurl__xfree(p)

/* ── Toolchain version ──────────────────────────────────────────
 * NURL_VERSION is supplied by stdlib/nurl_version_gen.h, which build.sh
 * regenerates from tools/version.sh (git describe / CHANGELOG) on every
 * build. Keeping the string here in runtime.o — not in nurlc.nu's IR —
 * means the self-hosting fixed point and the committed bootstrap snapshot
 * never churn on a version bump. `nurlc --version` / `nurlpkg --version`
 * call nurl_version(). Falls back to "unknown" when the header is absent
 * (e.g. a source checkout that hasn't run build.sh yet). */
#if defined(__has_include)
#  if __has_include("nurl_version_gen.h")
#    include "nurl_version_gen.h"
#  endif
#endif
#ifndef NURL_VERSION
#  define NURL_VERSION "unknown"
#endif
const char *nurl_version(void) { return NURL_VERSION; }

/* ── Win32 portability shims ────────────────────────────────────
 *
 * The stdlib declares POSIX symbols (`memmem`, `mmap`/`munmap`/
 * `madvise`, `setenv`/`unsetenv`, `nurl_dirent_name`) via `& \`c\``
 * FFI. The NURL caller gates the actual call on `posix_const` /
 * platform detection, but the LLVM IR still carries `call` and
 * `declare` lines for these symbols, so the link step needs them
 * resolved. We provide implementations or unreachable stubs here. */
#ifdef _WIN32
#include <stddef.h>

/* memmem polyfill — Windows libc lacks it. */
void *memmem(const void *haystack, size_t hlen,
             const void *needle,  size_t nlen) {
    if (nlen == 0) return (void*)haystack;
    if (!haystack || !needle || hlen < nlen) return NULL;
    long long at = nurl__find((const unsigned char*)haystack, hlen,
                              (const unsigned char*)needle, nlen);
    return at < 0 ? NULL : (void*)((const unsigned char*)haystack + at);
}

/* mmap / munmap / madvise — unreachable on Windows callers; provided
 * so the linker resolves the references. */
void *mmap(void *addr, size_t length, int prot,
           int flags, int fd, long long offset) {
    (void)addr; (void)length; (void)prot;
    (void)flags; (void)fd; (void)offset;
    errno = ENOSYS;
    return (void*)-1;
}
int munmap(void *addr, size_t length) {
    (void)addr; (void)length;
    errno = ENOSYS;
    return -1;
}
int madvise(void *addr, size_t length, int advice) {
    (void)addr; (void)length; (void)advice;
    return 0;
}

/* setenv / unsetenv via Win32 _putenv_s.
 *
 * _putenv_s updates the CRT's copy of the environment, which is what
 * getenv reads back. SetEnvironmentVariableA updates the PROCESS
 * environment block, which is what CreateProcess hands to a child when
 * lpEnvironment is NULL — and that is the half `nurl upgrade` depends
 * on (it exports NURL_NO_MODIFY_PATH so the bundled installer never
 * stops to ask about PATH). Every CRT in use here keeps the two in
 * sync on its own, but the sync is an implementation detail of the CRT
 * and the child's behaviour is not: write both, explicitly. */
int setenv(const char *name, const char *value, int overwrite) {
    (void)overwrite;
    if (!name || !*name || strchr(name, '=')) {
        errno = EINVAL;
        return -1;
    }
    if (_putenv_s(name, value ? value : "") != 0) return -1;
    SetEnvironmentVariableA(name, value ? value : "");
    return 0;
}
int unsetenv(const char *name) {
    if (!name || !*name || strchr(name, '=')) {
        errno = EINVAL;
        return -1;
    }
    if (_putenv_s(name, "") != 0) return -1;
    SetEnvironmentVariableA(name, NULL);
    return 0;
}

/* nurl_dirent_name — Windows dir-list uses `FindFirstFileA` /
 * `FindNextFileA`, not POSIX dirent. The stdlib only reaches this
 * symbol from the POSIX path, so a NULL stub is sufficient to
 * satisfy the linker. */
const char* nurl_dirent_name(const void *de) {
    (void)de;
    return NULL;
}

/* realpath(3) by the name Windows itself gives an open file: absolute,
 * every symbolic link and junction followed, short (8.3) names written
 * out, letters as on the disk. Confinement rests on that (path_within, the
 * compiler's import roots and its trust in the stdlib): a name that is only
 * made absolute says nothing about where a link in it leads. NULL when the
 * file does not exist or the system does not say. A caller's own buffer
 * holds MAX_PATH bytes, as PATH_MAX does elsewhere. */
char *realpath(const char *path, char *resolved) {
    if (!path) { errno = EINVAL; return NULL; }
    HANDLE h = CreateFileA(path, 0,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE) {
        errno = GetLastError() == ERROR_ACCESS_DENIED ? EACCES : ENOENT;
        return NULL;
    }
    /* Some file systems cannot normalise a name and still know the one that
     * was opened, links followed. A name longer than the first buffer says
     * how much room it needs. */
    DWORD how = 0 /* FILE_NAME_NORMALIZED | VOLUME_NAME_DOS */, cap = MAX_PATH + 8, got = 0;
    char *full = (char *)malloc(cap);
    while (full) {
        got = GetFinalPathNameByHandleA(h, full, cap, how);
        if (got == 0 && how == 0) { how = 0x8 /* FILE_NAME_OPENED */; continue; }
        if (got < cap) break;
        free(full);
        cap = got + 1;
        full = (char *)malloc(cap);
    }
    CloseHandle(h);
    if (!full || got == 0) {
        errno = full ? ENOENT : ENOMEM;
        free(full);
        return NULL;
    }
    /* `\\?\C:\x` is C:\x, `\\?\UNC\server\share` is \\server\share. */
    size_t skip = 0;
    if (strncmp(full, "\\\\?\\UNC\\", 8) == 0) { skip = 6; full[6] = '\\'; }
    else if (strncmp(full, "\\\\?\\", 4) == 0) skip = 4;
    size_t n = strlen(full + skip) + 1;
    if (!resolved) { memmove(full, full + skip, n); return full; }
    if (n > MAX_PATH) { free(full); errno = ENAMETOOLONG; return NULL; }
    memcpy(resolved, full + skip, n);
    free(full);
    return resolved;
}
#endif

/* ── §1  Basic I/O ─────────────────────────────────────────────── */

void nurl_print(const char *s);   /* §1, below */

/* Decimal text for `n`, with NO trailing newline — the integer sibling
 * of `nurl_print`, and what `nurl_print_int` now means.
 *
 * It did not used to. `nurl_print_int` printed a newline while the
 * `nurl_print` it reads as a sibling of explicitly does not, and 186 of
 * its 421 call sites used it as if it did not: 60 followed it with an
 * explicit "\n" (emitting a blank line) and 126 followed it with text
 * beginning in a space (splitting one line into two). The printing form
 * is now spelled `nurl_println_int`.
 *
 * Same stack digit loop as `nurl_str_int`, so an inline integer costs no
 * allocation, and routed through `nurl_print` so the output-capture
 * buffer (nurl_print_buf_*) and NURL_IO_LOCK see it. */
/* Decimal digits of `n` written BACKWARDS from `end` (which must point
 * at the last byte of a >= 24-byte buffer), returning the start. Shared
 * by all four `_int` printers so the stdout and stderr halves of the
 * family cannot drift. */
static char *nurl__int_digits(long long n, char *end) {
    char *p = end;
    unsigned long long u = n < 0 ? 0ULL - (unsigned long long)n
                                 : (unsigned long long)n;
    *end = '\0';
    do { *--p = (char)('0' + (u % 10ULL)); u /= 10ULL; } while (u);
    if (n < 0) *--p = '-';
    return p;
}

void nurl_print_int(long long n) {
    char buf[24];
    nurl_print(nurl__int_digits(n, buf + sizeof buf - 1));
}

/* Decimal text for `n` followed by a newline, in one write: a line from
 * another thread cannot land between the number and its newline. */
void nurl_println_int(long long n) {
    char buf[25];
    buf[23] = '\n';
    char *p = nurl__int_digits(n, buf + 23);
    buf[23] = '\n'; buf[24] = '\0';
    nurl_print(p);
}

/* That completes the print family: `print` = no newline, `println` =
 * newline, `_int` = the integer overload, `eprint`/`eprintln` = the same
 * pair on stderr — including `eprint_int` / `eprintln_int`. The claim
 * that the family is one rule everywhere was written a release before it
 * was true: `_int` existed only on stdout, so printing a number to
 * stderr meant `( nurl_eprint ( nurl_str_int n ) )` — an allocation per
 * diagnostic, and a leak unless the caller bound and freed it, which is
 * the footgun nurlc.nu's own comment at those call sites warns about.
 * The stderr definitions are below, next to their string siblings.
 * `nurl_print_str` (a `nurl_println` duplicate) and
 * `nurl_print_bool` (`nurl_println` of `? b "true" "false"`) were
 * removed with the rename — both also wrote straight to stdio, invisible
 * to the capture buffer and NURL_IO_LOCK. Everything else formats with
 * `nurl_str_*` and prints with this family. */

/* __libc_single_threaded: glibc's word, from 2.32 on, that this process
 * has only ever had one thread. The runtime a release ships is compiled
 * against the oldest glibc it supports (build.sh: NURL_GLIBC_FLOOR_BUILD),
 * whose headers do not declare it, so it is declared here: the code is the
 * same as against new headers. Where a program is linked with a glibc
 * that lacks the variable, runtime_glibc_compat.c supplies it. */
#if defined(NURL_GLIBC_FLOOR_BUILD)
extern char __libc_single_threaded;
#  define NURL_HAVE_SINGLE_THREADED 1
#elif defined(__GLIBC__) && (__GLIBC__ > 2 || (__GLIBC__ == 2 && __GLIBC_MINOR__ >= 32)) && \
      defined(__has_include)
#  if __has_include(<sys/single_threaded.h>)
#    include <sys/single_threaded.h>
#    define NURL_HAVE_SINGLE_THREADED 1
#  endif
#endif

/* One print is one critical section: nurl_println writes its text and
 * its newline under one hold, and the capture buffer (g_outbuf) is only
 * touched under it. libc's own stream locks cover one call each, so two
 * threads printing a line apiece could write text, text, newline,
 * newline. Held on stdout's FILE lock — which every stdio call on stdout
 * takes anyway, and which is recursive, so the fputs inside re-enters
 * it — or, on the wasi-threads target, on runtime_wasm_alloc.c's lock:
 * that libc's stdio does no locking of its own, and a torn FILE buffer
 * is heap corruption, not just ugly output. Single-threaded wasi has
 * nothing to serialise; nolibc has no threads, and says so. */
#if defined(__wasi__) && defined(__wasm_atomics__)
void nurl__io_acquire(void);
void nurl__io_release(void);
#  define NURL_IO_LOCK()   nurl__io_acquire()
#  define NURL_IO_UNLOCK() nurl__io_release()
#elif defined(__wasi__)
#  define NURL_IO_LOCK()   ((void)0)
#  define NURL_IO_UNLOCK() ((void)0)
#elif defined(_WIN32)
#  define NURL_IO_LOCK()   _lock_file(stdout)
#  define NURL_IO_UNLOCK() _unlock_file(stdout)
#elif defined(NURL_HAVE_SINGLE_THREADED)
/* glibc says when the process has only ever had one thread, and its own
 * stdio skips the lock then; so does this — a print loop would otherwise
 * pay two atomics a line (+20 % on a println loop). The answer taken at
 * the lock is the one the unlock uses: a thread started in between
 * cannot be, since this thread is the one printing. */
static inline int nurl__io_lock(void) {
    if (__libc_single_threaded) return 0;
    flockfile(stdout);
    return 1;
}
static inline void nurl__io_unlock(int held) { if (held) funlockfile(stdout); }
#  define NURL_IO_LOCK()   int nurl__io_held = nurl__io_lock()
#  define NURL_IO_UNLOCK() nurl__io_unlock(nurl__io_held)
#else
#  define NURL_IO_LOCK()   flockfile(stdout)
#  define NURL_IO_UNLOCK() funlockfile(stdout)
#endif

/* A ThreadSanitizer build: the runtime tells it of the locks and the
 * context switches it cannot see, and keeps the allocator cache off. */
#if defined(__SANITIZE_THREAD__)
#  define NURL_TSAN 1
#elif defined(__has_feature)
#  if __has_feature(thread_sanitizer)
#    define NURL_TSAN 1
#  endif
#endif

#ifdef NURL_TSAN
/* ThreadSanitizer does not know stdout's FILE lock for a lock: tell it what
 * one holder leaves to the next. */
void __tsan_acquire(void *addr);
void __tsan_release(void *addr);
static inline void nurl__io_lock_tsan(void) { flockfile(stdout); __tsan_acquire(stdout); }
static inline void nurl__io_unlock_tsan(void) { __tsan_release(stdout); funlockfile(stdout); }
#  undef NURL_IO_LOCK
#  undef NURL_IO_UNLOCK
#  define NURL_IO_LOCK()   nurl__io_lock_tsan()
#  define NURL_IO_UNLOCK() nurl__io_unlock_tsan()
#endif

#ifdef _WIN32
/* ── A Windows console: text in and out as UTF-8 (AGORA-1134) ───────
 *
 * NURL text is UTF-8. A console reads the bytes a program writes in its
 * output code page, an OEM page (437, 850) unless someone changed it, so
 * "ä" (C3 A4) showed as "├ñ"; and it hands typed text over in its input
 * code page, so a typed ä reached the program as one OEM byte that is no
 * UTF-8 at all. Setting the console's code pages to UTF-8 would outlast
 * the program in the shell that started it, and through ReadFile an
 * older console drops non-ASCII input under a UTF-8 code page. So, as
 * Rust, Go and Python do, text for a console goes to it in UTF-16
 * (WriteConsoleW) and comes from it in UTF-16 (ReadConsoleW), converted
 * here. A pipe, a file or NUL gets and gives the bytes unchanged. */

/* The console behind CRT descriptor fd, or NULL for a pipe, a file, NUL
 * or no handle. Asked on each call, not cached: a program may point a
 * descriptor elsewhere (_dup2) while it runs. */
static HANDLE nurl__console_of(int fd) {
    HANDLE h = (HANDLE)_get_osfhandle(fd);
    DWORD mode;
    if (h == INVALID_HANDLE_VALUE || h == NULL || !GetConsoleMode(h, &mode)) return NULL;
    return h;
}

/* The bytes of a UTF-8 sequence that the end of the last write to stdout
 * ([0]) or stderr ([1]) cut off, held for the next write: a character
 * written in two pieces still shows as itself. */
static char g_con_carry[2][4];
static size_t g_con_carry_n[2];

/* How many bytes the UTF-8 sequence that lead byte c starts takes (1 for
 * a byte that starts none: it converts to U+FFFD on its own). */
static size_t nurl__utf8_seq_len(unsigned char c) {
    if (c >= 0xC2 && c <= 0xDF) return 2;
    if (c >= 0xE0 && c <= 0xEF) return 3;
    if (c >= 0xF0 && c <= 0xF4) return 4;
    return 1;
}

/* How many bytes from s[at] (of s[0..end)) make up the console's first
 * `units` UTF-16 units of them, as MultiByteToWideChar converts them: a
 * whole well-formed sequence at a time, any other byte on its own (it
 * converts to one U+FFFD). A sequence only partly within `units` is not
 * counted. */
static size_t nurl__utf8_bytes_for_units(const char *s, size_t at, size_t end, int units) {
    size_t b = at;
    int got = 0;
    while (b < end) {
        size_t seg = nurl__utf8_seq_len((unsigned char)s[b]);
        if (b + seg > end) seg = 1;
        for (size_t k = 1; k < seg; k++)
            if (((unsigned char)s[b + k] & 0xC0) != 0x80) { seg = 1; break; }
        int u = MultiByteToWideChar(CP_UTF8, 0, s + b, (int)seg, NULL, 0);
        if (u <= 0) u = 1;
        if (got + u > units) break;
        got += u;
        b += seg;
    }
    return b - at;
}

/* n bytes of UTF-8 to console h (slot 0 stdout, 1 stderr), as UTF-16.
 * The caller holds NURL_IO_LOCK and has flushed f (stdout or stderr), so
 * nothing written through that stream earlier lands after this. A byte
 * that is not UTF-8 shows as U+FFFD, as a UTF-8 terminal shows it
 * elsewhere. Should the console stop taking text, what it did not take
 * goes to f as bytes, as it went before there was this path: no byte is
 * lost unreported, and none is written twice. */
static void nurl__console_write(HANDLE h, FILE *f, int slot, const char *p, size_t n) {
    char *own = NULL;
    const char *s = p;
    size_t len = n;
    if (g_con_carry_n[slot]) {
        size_t cn = g_con_carry_n[slot];
        own = (char *)malloc(cn + n);
        if (!own) nurl__oom((unsigned long long)(cn + n));
        memcpy(own, g_con_carry[slot], cn);
        memcpy(own + cn, p, n);
        s = own;
        len = cn + n;
    }
    /* Hold back a sequence the end cuts off: its lead byte is among the
     * last three, and it needs more bytes than follow it. */
    size_t cut = len;
    for (size_t k = 1; k <= 3 && k <= len; k++) {
        unsigned char c = (unsigned char)s[len - k];
        if ((c & 0xC0) == 0x80) continue;
        if (nurl__utf8_seq_len(c) > k) cut = len - k;
        break;
    }
    memcpy(g_con_carry[slot], s + cut, len - cut);
    g_con_carry_n[slot] = len - cut;
    wchar_t w[8192];
    size_t done = 0;
    while (done < cut) {
        /* At most 8192 bytes a piece, ending between two sequences: as
         * many UTF-16 units at most, and no character split. */
        size_t m = cut - done;
        if (m > 8192) {
            m = 8192;
            while (m > 1 && ((unsigned char)s[done + m] & 0xC0) == 0x80) m--;
        }
        int wn = MultiByteToWideChar(CP_UTF8, 0, s + done, (int)m, w, 8192);
        int off = 0;
        while (off < wn) {
            DWORD put = 0;
            if (!WriteConsoleW(h, w + off, (DWORD)(wn - off), &put, NULL) || put == 0) break;
            off += (int)put;
        }
        if (off < wn) {
            /* The console took the first `off` units: the rest, the bytes
             * held back included, goes through the C stream instead. */
            done += nurl__utf8_bytes_for_units(s, done, done + m, off);
            g_con_carry_n[slot] = 0;
            fwrite(s + done, 1, len - done, f);
            fflush(f);
            break;
        }
        done += m;
    }
    free(own);
}

/* n bytes to stdout (fd 1) or stderr (fd 2) through the console, when it
 * is one: 1. 0 when it is not, and the caller writes them as it would
 * have. Called with NURL_IO_LOCK held. */
static int nurl__console_put(int fd, const char *p, size_t n) {
    HANDLE h = nurl__console_of(fd);
    if (!h) return 0;
    FILE *f = fd == 1 ? stdout : stderr;
    fflush(f);
    nurl__console_write(h, f, fd - 1, p, n);
    return 1;
}

/* What the console was typed, as UTF-8: one ReadConsoleW's text,
 * converted, handed out a byte at a time by nurl__con_getc. Its readers
 * take g_con_in_lock: two threads reading stdin each get whole bytes. */
static char  *g_con_in;
static size_t g_con_in_len, g_con_in_pos;
static int    g_con_in_eof;      /* an end of input waits behind the bytes */
static wchar_t g_con_in_held;    /* a '\r' or high surrogate a read ended on */
static SRWLOCK g_con_in_lock = SRWLOCK_INIT;

/* Refills g_con_in from console h: 1, or 0 when the console has nothing
 * more to give (the read failed or was cut short: Ctrl+C). The console
 * hands a typed line over when Enter is pressed, ending it "\r\n"; that
 * is "\n" here, as the C runtime's text mode makes it. Ctrl+Z (then
 * Enter) is the end of input, as it is to the C runtime: what precedes
 * it is read first, and the next read asks the console again. */
static int nurl__con_fill(HANDLE h) {
    wchar_t w[4096];
    DWORD got = 0;
    size_t wn = 0;
    if (g_con_in_held) { w[wn++] = g_con_in_held; g_con_in_held = 0; }
    int ended = !ReadConsoleW(h, w + wn, (DWORD)(4096 - wn), &got, NULL) || got == 0;
    if (ended) {
        if (wn == 0) return 0;
        got = 0;     /* what was held goes through on its own */
    }
    wn += got;
    for (size_t i = 0; i < wn; i++) {
        if (w[i] == 0x1A) { wn = i; g_con_in_eof = 1; break; }
    }
    if (!g_con_in_eof && !ended && wn > 0) {
        wchar_t last = w[wn - 1];
        if (last == L'\r' || (last >= 0xD800 && last <= 0xDBFF)) { g_con_in_held = last; wn--; }
    }
    size_t k = 0;
    for (size_t i = 0; i < wn; i++) {
        if (w[i] == L'\r' && i + 1 < wn && w[i + 1] == L'\n') continue;
        w[k++] = w[i];
    }
    wn = k;
    free(g_con_in);
    g_con_in = NULL;
    g_con_in_len = g_con_in_pos = 0;
    if (wn == 0) return 1;
    int bn = WideCharToMultiByte(CP_UTF8, 0, w, (int)wn, NULL, 0, NULL, NULL);
    if (bn <= 0) return 1;
    g_con_in = (char *)malloc((size_t)bn);
    if (!g_con_in) nurl__oom((unsigned long long)bn);
    WideCharToMultiByte(CP_UTF8, 0, w, (int)wn, g_con_in, bn, NULL, NULL);
    g_con_in_len = (size_t)bn;
    return 1;
}

/* The next byte typed at console h, or EOF; the caller holds
 * g_con_in_lock. */
static int nurl__con_getc(HANDLE h) {
    while (g_con_in_pos == g_con_in_len) {
        if (g_con_in_eof) { g_con_in_eof = 0; return EOF; }
        if (!nurl__con_fill(h)) return EOF;
    }
    return (unsigned char)g_con_in[g_con_in_pos++];
}

/* Gives back the byte nurl__con_getc just returned. */
static void nurl__con_ungetc(void) { if (g_con_in_pos > 0) g_con_in_pos--; }
#endif

/* Read an integer from stdin, equivalent to scanf("%lld") but built from
 * getchar/ungetc so it does not pull in scanf — whose glibc >= 2.38 C23
 * redirect (__isoc23_scanf) is undefined when the LTO runtime bitcode is
 * linked against an older-glibc target (see nurl__parse_ul). Skips leading
 * whitespace, takes an optional sign, accumulates digits, and pushes the
 * first non-digit back so the next read sees it — exactly as scanf leaves it.
 * Returns 0 when no digits are present. */
static int nurl__stdin_getc(void);
#ifdef _WIN32
/* A console's bytes come from nurl__con_getc (UTF-8, see above); any
 * other stdin's from its C stream. */
#  define NURL__IN_GETC(con)   ((con) ? nurl__con_getc(con) : nurl__stdin_getc())
#  define NURL__IN_UNGETC(con, c) \
       do { if (con) nurl__con_ungetc(); else ungetc((c), stdin); } while (0)
#  define NURL__IN_BEGIN(con) \
       HANDLE con = nurl__console_of(0); \
       if (con) AcquireSRWLockExclusive(&g_con_in_lock)
#  define NURL__IN_END(con) \
       do { if (con) ReleaseSRWLockExclusive(&g_con_in_lock); } while (0)
#else
#  define NURL__IN_GETC(con)      nurl__stdin_getc()
#  define NURL__IN_UNGETC(con, c) ungetc((c), stdin)
#  define NURL__IN_BEGIN(con)     int con = 0
#  define NURL__IN_END(con)       ((void)(con))
#endif
long long nurl_read_int(void) {
    NURL__IN_BEGIN(con);
    int c;
    do { c = NURL__IN_GETC(con); } while (c == ' ' || c == '\t' || c == '\n' ||
                                          c == '\r' || c == '\f' || c == '\v');
    int neg = 0;
    if (c == '+' || c == '-') { neg = (c == '-'); c = NURL__IN_GETC(con); }
    long long n = 0;
    int any = 0;
    while (c >= '0' && c <= '9') { n = n * 10 + (c - '0'); c = NURL__IN_GETC(con); any = 1; }
    if (c != EOF) NURL__IN_UNGETC(con, c);
    NURL__IN_END(con);
    if (!any) return 0;
    return neg ? -n : n;
}

/* Read a line from stdin, strip trailing '\n'. Always returns a heap-owned
 * string. On EOF with no bytes read, returns "" and raises the EOF flag. */
static int g_stdin_eof_flag = 0;
/* The line's buffer is the runtime's (nurl_alloc / nurl_realloc), as every
 * owned string is: the caller releases it through nurl_free, and the
 * allocation counters see both ends (B.nurl_read_line_refines models it
 * so). At the end of input it is a block holding only its NUL. */
const char* nurl_read_line(void) {
    size_t cap = 128, len = 0;
    char *buf = (char*)nurl_alloc((long long)cap);
    if (!buf) nurl__oom((unsigned long long)cap);
    int got_any = 0;
    int c;
    NURL__IN_BEGIN(con);
    while ((c = NURL__IN_GETC(con)) != EOF) {
        got_any = 1;
        if (c == '\n') break;
        if (len + 2 > cap) {
            cap *= 2;
            char *nb = (char*)nurl_realloc(buf, (long long)cap);
            if (!nb) { NURL__IN_END(con); nurl__oom((unsigned long long)cap); }
            buf = nb;
        }
        buf[len++] = (char)c;
    }
    NURL__IN_END(con);
    if (c == EOF && !got_any) g_stdin_eof_flag = 1;
    buf[len] = '\0';
    return buf;
}

long long nurl_stdin_eof(void) { return g_stdin_eof_flag ? 1 : 0; }

/* A call a signal interrupted has not answered, and is made again: the
 * runtime never passes EINTR on. The handlers it installs restart a sleeping
 * read or write by themselves (SA_RESTART, nurl__signal_arm); what is left is
 * a file on NFS or FUSE, a handler some C library installed, and the calls
 * that no handler restarts. (close is not one of these: after EINTR the
 * descriptor may be another thread's already.) */
#define NURL__AGAIN(r, call) do { (r) = (call); } while ((r) < 0 && errno == EINTR)

/* The next byte of stdin, or EOF at its end or on an error. */
static int nurl__stdin_getc(void) {
    int c = getchar();
    while (c == EOF && ferror(stdin) && !feof(stdin) && errno == EINTR) {
        clearerr(stdin);
        c = getchar();
    }
    return c;
}

/* A signal may interrupt fread after it has already copied a prefix. Keep
 * those bytes and retry only EINTR; callers inspect ferror for other errors. */
static size_t nurl__fread_retry(void *buf, size_t n, FILE *stream) {
    size_t done = 0;
    while (done < n) {
        done += fread((char *)buf + done, 1, n - done, stream);
        if (ferror(stream) && errno == EINTR) {
            clearerr(stream);
            continue;
        }
        break;
    }
    return done;
}

/* Buffered binary read from stdin that shares nurl_read_line's FILE*
 * buffer. Framed stdio protocols (LSP / DAP / JSON-RPC) read the
 * Content-Length header line with nurl_read_line (fgetc) and then the
 * opaque body with this — both go through stdin's stdio buffer, so the
 * header read can't silently swallow body bytes that a raw read(2) on
 * the descriptor would then miss. Returns the number of bytes read
 * (0 at EOF, -1 on an I/O error; a failed read is not an EOF). */
long long nurl_stream_read(void *stream, void *buf, long long n) {
    if (n <= 0) return 0;
    if (!stream || !buf || (unsigned long long)n > SIZE_MAX) { errno = EINVAL; return -1; }
    FILE *f = (FILE *)stream;
#ifdef _WIN32
    /* stdin at a console: its UTF-8, from the bytes nurl_read_line left
     * on. Up to n bytes, fewer only at the end of input, as fread. */
    if (f == stdin) {
        NURL__IN_BEGIN(con);
        if (con) {
            long long got = 0;
            int c;
            while (got < n && (c = nurl__con_getc(con)) != EOF) ((char *)buf)[got++] = (char)c;
            NURL__IN_END(con);
            return got;
        }
    }
#endif
    size_t got = nurl__fread_retry(buf, (size_t)n, f);
    return ferror(f) ? -1 : (long long)got;
}

long long nurl_stdin_read(void *buf, long long n) {
    return nurl_stream_read(stdin, buf, n);
}

/* On wasi-threads these take the print lock through the helpers that
 * NURL_IO_LOCK (above) expands to there. */
#if defined(__wasi__) && defined(__wasm_atomics__)
void nurl__io_acquire(void);
void nurl__io_release(void);
void nurl_flush_stdout(void) { nurl__io_acquire(); fflush(stdout); nurl__io_release(); }
void nurl_flush_stderr(void) { nurl__io_acquire(); fflush(stderr); nurl__io_release(); }
#else
void nurl_flush_stdout(void) { fflush(stdout); }
void nurl_flush_stderr(void) { fflush(stderr); }
#endif

/* ── Terminal / ANSI colour support ──────────────────────────────
 * Two small helpers so callers can colourise output safely on both
 * platforms: nurl_stdout_isatty reports whether stdout is a real
 * terminal (so colour can default to off when piped), and
 * nurl_enable_vt turns on ANSI escape-sequence processing — required
 * on Windows 10+ consoles, a no-op everywhere else. */
#ifdef _WIN32
#  include <io.h>
/* `<fcntl.h>` for the `_O_*` flags `nurl_native_constant` hands out.
 * It is included again further down for MSVC, but only there — and
 * this file is compiled BOTH ways on Windows (MinGW via zig for
 * `runtime.mingw.o`, and MSVC), so a MinGW-only build would not see
 * the macros at all. Include it where both branches reach it. */
#  include <fcntl.h>
#  ifndef ENABLE_VIRTUAL_TERMINAL_PROCESSING
#    define ENABLE_VIRTUAL_TERMINAL_PROCESSING 0x0004
#  endif
long long nurl_stdout_isatty(void) { return _isatty(_fileno(stdout)) ? 1 : 0; }
void nurl_enable_vt(void) {
    HANDLE h = GetStdHandle(STD_OUTPUT_HANDLE);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD mode = 0;
    if (!GetConsoleMode(h, &mode)) return;
    SetConsoleMode(h, mode | ENABLE_VIRTUAL_TERMINAL_PROCESSING);
}
#else
#  include <unistd.h>
long long nurl_stdout_isatty(void) { return isatty(fileno(stdout)) ? 1 : 0; }
void nurl_enable_vt(void) {}
#endif

/* ── Hidden password prompt ──────────────────────────────────────
 * Write `prompt` to stderr and read one line from stdin with terminal
 * echo disabled, the way psql/sudo do, restoring the prior console
 * state afterwards. The prompt goes to stderr so it never lands in
 * redirected stdout. Returns a heap-owned string with the trailing
 * newline stripped (shares nurl_read_line); falls back to an echoed
 * read when echo cannot be toggled (e.g. stdin is not a console, or the
 * platform has no terminal API — WASI). */
#ifdef _WIN32
#  ifndef ENABLE_ECHO_INPUT
#    define ENABLE_ECHO_INPUT 0x0004
#  endif
static HANDLE nurl__pw_h;
static DWORD nurl__pw_mode;
static void nurl__pw_restore(void) { SetConsoleMode(nurl__pw_h, nurl__pw_mode); }
const char* nurl_read_password(const char *prompt) {
    if (prompt && *prompt) {
        /* Under the print lock: the console write shares stderr's
         * carried bytes with nurl_eprint. Let go before the read, so
         * other threads print while this one waits for the user. */
        NURL_IO_LOCK();
        if (!nurl__console_put(2, prompt, strlen(prompt))) {
            fputs(prompt, stderr); fflush(stderr);
        }
        NURL_IO_UNLOCK();
    }
    HANDLE h = GetStdHandle(STD_INPUT_HANDLE);
    DWORD mode = 0;
    int toggled = 0, armed = 0;
    /* (an out-of-memory exit while echo is off puts the mode back first: the
     * slot is held, and armed, before echo goes off) */
    if (h != INVALID_HANDLE_VALUE) {
        while (!nurl__oom_rs_try_claim()) Sleep(1);
        if (GetConsoleMode(h, &mode)) {
            nurl__pw_h = h; nurl__pw_mode = mode;
            if (SetConsoleMode(h, mode & ~(DWORD)ENABLE_ECHO_INPUT)) toggled = 1;
            /* (armed once echo is off: exits waited while the slot was 4) */
            nurl__oom_rs_arm(nurl__pw_restore);
            armed = 1;
        } else {
            nurl__oom_rs_release();
        }
    }
    const char *line = nurl_read_line();
    if (armed && nurl__oom_rs_take()) {
        if (toggled) SetConsoleMode(h, mode);
        nurl__oom_rs_release();
    }
    fputs("\n", stderr); fflush(stderr);
    return line;
}
#elif defined(__wasi__)
/* WASI has no termios / console API — read with echo on (the prompt is
 * meaningless in the wasm sandbox, but the symbol must exist to link). */
const char* nurl_read_password(const char *prompt) {
    if (prompt && *prompt) { fputs(prompt, stderr); fflush(stderr); }
    const char *line = nurl_read_line();
    fputs("\n", stderr); fflush(stderr);
    return line;
}
#else
#  include <termios.h>
static int nurl__pw_fd;
static struct termios nurl__pw_saved;
static void nurl__pw_restore(void) { tcsetattr(nurl__pw_fd, TCSAFLUSH, &nurl__pw_saved); }
const char* nurl_read_password(const char *prompt) {
    if (prompt && *prompt) { fputs(prompt, stderr); fflush(stderr); }
    int fd = fileno(stdin);
    struct termios oldt, newt;
    int toggled = 0, armed = 0;
    /* (an out-of-memory exit while echo is off puts the mode back first: the
     * slot is held, and armed, before echo goes off) */
    if (isatty(fd)) {
        struct timespec pause = { 0, 1000000 };
        while (!nurl__oom_rs_try_claim()) nanosleep(&pause, NULL);
        if (tcgetattr(fd, &oldt) == 0) {
            nurl__pw_fd = fd; nurl__pw_saved = oldt;
            newt = oldt;
            newt.c_lflag &= ~(tcflag_t)ECHO;
            if (tcsetattr(fd, TCSAFLUSH, &newt) == 0) toggled = 1;
            /* (armed once echo is off: exits waited while the slot was 4) */
            nurl__oom_rs_arm(nurl__pw_restore);
            armed = 1;
        } else {
            nurl__oom_rs_release();
        }
    }
    const char *line = nurl_read_line();
    if (armed && nurl__oom_rs_take()) {
        if (toggled) tcsetattr(fd, TCSAFLUSH, &oldt);
        nurl__oom_rs_release();
    }
    fputs("\n", stderr); fflush(stderr);
    return line;
}
#endif

/* Output-buffer stack for deferred emission.
 *
 * `start` pushes a buffering frame; `stop` hands back everything printed
 * since that push as a strdup'd string and pops to whatever was active
 * before. The stack (not a single slot) is required because
 * gen_closure_expr in nurlc.nu recurses for nested closures — a single
 * slot would let the inner stop switch back to stdout while the outer
 * body was still mid-buffer, spilling IR at module scope.
 *
 * A frame is just an OFFSET into one shared buffer: pushing records
 * where the frame's bytes will begin and never copies, popping strdups
 * the tail and truncates back to that offset. The earlier design
 * snapshotted the whole enclosing buffer on every push and memcpy'd it
 * back on every pop, which is quadratic as soon as an outer frame holds
 * anything substantial — nurlc's module-level dead-code pass keeps the
 * entire module in the outermost frame while pushing one nested frame
 * per function, so at 1,400 functions that design would have memcpy'd
 * gigabytes. Offsets make the same nesting free.
 *
 * The buffer grows on demand. It used to be a fixed 8 MB that
 * `nurl_print` silently DROPPED writes past — a module larger than that
 * would have been truncated into invalid IR with no diagnostic. */
#define OUTBUF_STACK_MAX  32
#define OUTBUF_INIT_CAP   (64*1024)

struct OutbufFrame {
    size_t start;    /* offset in g_outbuf where this frame's bytes begin */
    int    mode;     /* mode to restore on pop */
};

static char  *g_outbuf      = NULL;
static size_t g_outbuf_len  = 0;
static size_t g_outbuf_cap  = 0;
static int    g_outbuf_mode = 0;   /* 0 = stdout, 1 = buffer */
static struct OutbufFrame g_outbuf_stack[OUTBUF_STACK_MAX];
static int    g_outbuf_sp   = 0;   /* 0 = stack empty */

static void outbuf_init(void) {
    if (!g_outbuf) {
        g_outbuf = (char*)malloc(OUTBUF_INIT_CAP);
        g_outbuf_cap = OUTBUF_INIT_CAP;
        g_outbuf[0] = '\0';
    }
}

/* Make room for `extra` more bytes plus the NUL. malloc/realloc here are
 * the checked wrappers (see nurl__oom) — growth failure aborts loudly
 * rather than truncating the module. */
static void outbuf_reserve(size_t extra) {
    outbuf_init();
    size_t need = g_outbuf_len + extra + 1;
    if (need <= g_outbuf_cap) return;
    size_t cap = g_outbuf_cap;
    while (cap < need) cap *= 2;
    g_outbuf = (char*)realloc(g_outbuf, cap);
    g_outbuf_cap = cap;
}

/* Push a buffering frame anchored at the current write position. */
void nurl_print_buf_start(void) {
    NURL_IO_LOCK();
    outbuf_init();
    if (g_outbuf_sp >= OUTBUF_STACK_MAX) {
        fputs("nurl_print_buf_start: stack overflow\n", stderr);
    } else {
        struct OutbufFrame *f = &g_outbuf_stack[g_outbuf_sp++];
        f->mode  = g_outbuf_mode;
        f->start = g_outbuf_len;
        g_outbuf_mode = 1;
    }
    NURL_IO_UNLOCK();
}

static char *nurl__outbuf_adopt(char *p);  /* below the allocation counters */

/* Hand back this frame's bytes as an owned copy; truncate to its start. */
static char *nurl__print_buf_stop_locked(void) {
    outbuf_init();
    size_t start = 0;
    int    mode  = 0;   /* bottom of the stack falls back to stdout mode */
    if (g_outbuf_sp > 0) {
        struct OutbufFrame *f = &g_outbuf_stack[--g_outbuf_sp];
        start = f->start;
        mode  = f->mode;
    }
    /* A frame that holds the whole buffer, and a large one — nurlc's module
     * IR, tens of megabytes — hands the buffer itself back, shrunk to fit,
     * instead of a copy: the copy and the buffer it was made from were
     * both live at the compile's peak. The next write starts a fresh
     * buffer (outbuf_init). A small frame is copied as before, so a
     * capture at the start of the buffer does not cost a new buffer each
     * time. The block is counted as the copy was (nurl__outbuf_adopt): its
     * owner releases it with nurl_free. (realloc here is nurl__xrealloc:
     * it aborts rather than return NULL, so a shrink cannot lose the
     * buffer.) */
    if (start == 0 && g_outbuf_len >= OUTBUF_INIT_CAP) {
        char *whole = nurl__outbuf_adopt((char *)realloc(g_outbuf, g_outbuf_len + 1));
        g_outbuf      = NULL;
        g_outbuf_cap  = 0;
        g_outbuf_len  = 0;
        g_outbuf_mode = mode;
        return whole;
    }
    char *ret = strdup(g_outbuf + start);
    g_outbuf_len  = start;
    g_outbuf[start] = '\0';
    g_outbuf_mode = mode;
    return ret;
}
const char* nurl_print_buf_stop(void) {
    NURL_IO_LOCK();
    char *text = nurl__print_buf_stop_locked();
    NURL_IO_UNLOCK();
    return text;
}

/* The buffered output so far, for a reader that scans it while it grows
 * (nurlc's lazy library functions): its length, and its address — valid
 * until the next write, which may move it. */
long long nurl_print_buf_len(void) { outbuf_init(); return (long long)g_outbuf_len; }
long long nurl_print_buf_at(long long off) {
    outbuf_init();
    return (long long)(intptr_t)(g_outbuf + (off < 0 ? 0 : off));
}

/* How many buffering frames are open: nurlc records the depth of the
 * frame a top-level function's text is captured in. */
long long nurl_print_buf_depth(void) { outbuf_init(); return (long long)g_outbuf_sp; }

/* Insert `s` in front of the open frame at depth `frame` (0 = the
 * outermost): into the frame that encloses it, at the place the frame
 * starts, moving the frame's bytes — and its anchor and every deeper
 * one — along. (Frame 0 has the buffer's base in front of it.) nurlc makes a generic struct's instance where a
 * function body first names it (AGORA-1282): the instance's type
 * definition has to precede the function whose text is still being
 * captured, so it goes in front of that function's frame. The bytes
 * moved are that function's text so far, not the module's. A frame
 * index outside the stack, or no frame, appends as a print would. */
void nurl_print_buf_insert(long long frame, const char *s) {
    outbuf_init();
    if (!s) return;
    size_t n = strlen(s);
    if (n == 0) return;
    if (frame < 0 || frame >= g_outbuf_sp) { nurl_print(s); return; }
    size_t at = g_outbuf_stack[frame].start;
    outbuf_reserve(n);
    memmove(g_outbuf + at + n, g_outbuf + at, g_outbuf_len - at + 1);
    memcpy(g_outbuf + at, s, n);
    g_outbuf_len += n;
    for (int k = (int)frame; k < g_outbuf_sp; k++) g_outbuf_stack[k].start += n;
}

/* Clear ONLY when no buffering frame is active — preserves the parent
 * frame's bytes when called from inside a nested gen_closure_expr. */
void nurl_print_buf_reset(void) {
    NURL_IO_LOCK();
    outbuf_init();
    if (g_outbuf_sp == 0) {
        g_outbuf_len = 0;
        g_outbuf[0] = '\0';
    }
    NURL_IO_UNLOCK();
}

/* Hard-unwind the whole buffering stack back to stdout mode. For
 * panic-recovery paths (nurlc's multi-error resync): a panic can fire
 * while frames pushed by nurl_print_buf_start are still open, and the
 * matching _stop calls will never run — without this, later output would
 * land in an abandoned buffer via stale frames. */
void nurl_print_buf_unwind(void) {
    outbuf_init();
    g_outbuf_sp   = 0;
    g_outbuf_len  = 0;
    g_outbuf[0]   = '\0';
    g_outbuf_mode = 0;
}

/* stdout flush policy, resolved once on the first write (-1 = not yet
 * probed, 1 = terminal, 0 = pipe/file).
 *
 * `nurl_print` used to fflush after EVERY call, which turns each print
 * fragment into its own write(2). NURL code prints in small pieces —
 * nurlc emits an IR line as ~8 separate prints — so compiling
 * examples/static_server.nu cost 188,713 write syscalls, ~20% of the
 * compiler's wall clock, and a program printing 300k lines spent 16.7x
 * longer in the kernel than in its own loop.
 *
 * On a terminal the per-call flush still earns its keep: a prompt with
 * no trailing newline has to appear before the matching read. So keep
 * flushing there, and let stdio's own buffer do its job when stdout is
 * a pipe or a file. That is the same split C and Python make.
 *
 * Buffered bytes must not be lost when the process dies abnormally:
 * `exit()` (nurl_exit) flushes for us, and every `abort()` path in this
 * file — nurl__oom, nurl_panic — flushes stdout first. A NURL program
 * that forks (stdlib/std/process.nu) flushes before the fork so the
 * child does not inherit, and re-emit, the parent's pending bytes.
 * `nurl_flush_stdout` is exported for anything else that needs it. */
static int g_stdout_tty = -1;

/* Print without a trailing newline. */
/* The body of nurl_print, for a caller already holding NURL_IO_LOCK: a
 * line printed in two parts (text, newline) holds the lock across both,
 * so a line from another thread cannot land between them. */
static void nurl__print_locked(const char *s) {
    /* A null `s` is a real NURL value (`# s 0`, an unset getenv): it reads
     * as the empty string, as in every string primitive. */
    if (!s) return;
    if (g_outbuf_mode) {
        size_t n = strlen(s);
        outbuf_reserve(n);
        memcpy(g_outbuf + g_outbuf_len, s, n + 1);
        g_outbuf_len += n;
    } else {
#ifdef _WIN32
        if (nurl__console_put(1, s, strlen(s))) return;
#endif
        if (g_stdout_tty < 0) g_stdout_tty = nurl_stdout_isatty() ? 1 : 0;
        fputs(s, stdout);
        if (g_stdout_tty) fflush(stdout);
    }
}
void nurl_print(const char *s) {
    NURL_IO_LOCK();
    nurl__print_locked(s);
    NURL_IO_UNLOCK();
}
/* Write `n` raw bytes to stdout — NUL bytes included.
 *
 * nurl_print takes a NUL-terminated string, so a program holding binary
 * data (a value read out of a database, a decoded image, a response body
 * being proxied) had no way to emit it: everything from the first zero
 * byte was silently dropped, and stdin's side of that already had
 * read_n_bytes. Routed through the same capture buffer and tty-flush
 * rule as nurl_print, so ordering and output capture are identical. */
void nurl_print_bytes(const char *p, long long n) {
    if (!p || n <= 0) return;
    NURL_IO_LOCK();
    if (g_outbuf_mode) {
        outbuf_reserve((size_t)n);
        memcpy(g_outbuf + g_outbuf_len, p, (size_t)n);
        g_outbuf_len += (size_t)n;
        g_outbuf[g_outbuf_len] = '\0';
    } else {
#ifdef _WIN32
        if (nurl__console_put(1, p, (size_t)n)) { NURL_IO_UNLOCK(); return; }
#endif
        if (g_stdout_tty < 0) g_stdout_tty = nurl_stdout_isatty() ? 1 : 0;
        fwrite(p, 1, (size_t)n, stdout);
        if (g_stdout_tty) fflush(stdout);
    }
    NURL_IO_UNLOCK();
}

/* nurl_print with the length already measured: what the inline nurl_print
 * every module defines calls (emit_header in compiler/nurlc.nu), so that
 * a literal's length is a constant at its call site rather than a strlen
 * at every print (AGORA-1225). `s` is not null and `n` is strlen(s): the
 * body is nurl__print_locked's without the strlen, the NUL copied too. */
void nurl_print_n(const char *s, long long n) {
    NURL_IO_LOCK();
    if (g_outbuf_mode) {
        outbuf_reserve((size_t)n);
        memcpy(g_outbuf + g_outbuf_len, s, (size_t)n + 1);
        g_outbuf_len += (size_t)n;
    } else {
#ifdef _WIN32
        if (nurl__console_put(1, s, (size_t)n)) { NURL_IO_UNLOCK(); return; }
#endif
        if (g_stdout_tty < 0) g_stdout_tty = nurl_stdout_isatty() ? 1 : 0;
        fwrite(s, 1, (size_t)n, stdout);
        if (g_stdout_tty) fflush(stdout);
    }
    NURL_IO_UNLOCK();
}

/* stdout and stderr untranslated from here on: a byte written is the byte
 * that goes out. Windows' C runtime opens both in text mode and writes
 * each '\n' as "\r\n", so output that a program reads byte for byte (a
 * record that gives its own length, a file whose hash is recorded:
 * nurlc's --list-sources and --emit-core, AGORA-1031) would arrive as
 * other bytes. nurl_read_stdin does the same for stdin's side, for one
 * read. Elsewhere nothing is translated, and this does nothing. What is
 * pending is flushed first, so bytes written before it keep their mode. */
void nurl_stdio_binary(void) {
#ifdef _WIN32
    NURL_IO_LOCK();
    fflush(stdout);
    fflush(stderr);
    if (_setmode(_fileno(stdout), _O_BINARY) == -1 || _setmode(_fileno(stderr), _O_BINARY) == -1) {
        NURL_IO_UNLOCK();
        fprintf(stderr, "nurl: cannot put stdout and stderr in binary mode\n");
        exit(1);
    }
    NURL_IO_UNLOCK();
#endif
}

/* Print with a trailing newline. Routed through nurl_print so the
 * output-capture buffer (nurl_print_buf_*) sees it too. */
void nurl_println(const char *s)  { NURL_IO_LOCK(); nurl__print_locked(s); nurl__print_locked("\n"); NURL_IO_UNLOCK(); }
/* stderr is flushed per call, and stdout is block-buffered when it is
 * redirected — so without draining stdout first, a program that
 * interleaves the two would have its stderr lines jump ahead of stdout
 * lines printed earlier. Anything that merges the two streams (a
 * terminal, `2>&1`, a CI log) has to see them in the order the program
 * produced them. The extra fflush is free when nothing is pending, and
 * stderr writes are diagnostics — orders of magnitude rarer than the
 * stdout prints this buffering is here to make cheap. */
/* On Windows a console takes the text through nurl__console_put. */
#ifdef _WIN32
#  define NURL__EPUT(s, n) do { if (!nurl__console_put(2, (s), (n))) fwrite((s), 1, (n), stderr); } while (0)
#else
#  define NURL__EPUT(s, n) fwrite((s), 1, (n), stderr)
#endif
void nurl_eprint(const char *s)   { if (!s) s = ""; NURL_IO_LOCK(); fflush(stdout); NURL__EPUT(s, strlen(s)); fflush(stderr); NURL_IO_UNLOCK(); }
void nurl_eprintln(const char *s) { if (!s) s = ""; NURL_IO_LOCK(); fflush(stdout); NURL__EPUT(s, strlen(s)); NURL__EPUT("\n", 1); fflush(stderr); NURL_IO_UNLOCK(); }

/* The integer overloads on stderr. Same stack digit loop as
 * nurl_print_int — no allocation, so a diagnostic that prints a count
 * cannot leak one — and routed through nurl_eprint so the stdout drain
 * and NURL_IO_LOCK apply to them exactly as to the string forms. */
void nurl_eprint_int(long long n) {
    char buf[24];
    nurl_eprint(nurl__int_digits(n, buf + sizeof buf - 1));
}
void nurl_eprintln_int(long long n) {
    char buf[24];
    nurl_eprintln(nurl__int_digits(n, buf + sizeof buf - 1));
}


/* ── §2  String operations ─────────────────────────────────────── */

/* Decimal representation of n; result is heap-allocated. Kept in C
 * because 72 corpus tests call `nurl_str_int` without importing
 * `stdlib/core/string.nu`; moving it to NURL would force the
 * import on every test. Drop once a prelude / auto-import lands.
 *
 * Digits by hand rather than snprintf("%lld"): this is the runtime's
 * hottest formatter by a distance — nurlc names every SSA register
 * through it, 555 504 calls in one self-compile — and printf pays for a
 * format-string parse, a locale check and an internal output buffer to
 * produce at most twenty digits. glibc's printf machinery measured 3 %
 * of a self-compile on its own. The magnitude is built in an unsigned
 * long long so LLONG_MIN, whose absolute value has no signed
 * representation, formats like any other value.
 *
 * Measured first (a powers-of-ten table: a compare per digit, no
 * division), then written straight into the result two digits at a
 * time from a pair table: half the divisions of a digit-at-a-time loop,
 * and no stack buffer to copy out. nurlc calls it some four million
 * times a self-compile. */
static const char nurl__dig2[201] =
    "00010203040506070809" "10111213141516171819" "20212223242526272829"
    "30313233343536373839" "40414243444546474849" "50515253545556575859"
    "60616263646566676869" "70717273747576777879" "80818283848586878889"
    "90919293949596979899";
static const unsigned long long nurl__pow10[19] = {
    10ULL, 100ULL, 1000ULL, 10000ULL, 100000ULL, 1000000ULL, 10000000ULL,
    100000000ULL, 1000000000ULL, 10000000000ULL, 100000000000ULL,
    1000000000000ULL, 10000000000000ULL, 100000000000000ULL,
    1000000000000000ULL, 10000000000000000ULL, 100000000000000000ULL,
    1000000000000000000ULL, 10000000000000000000ULL };
/* How many decimal digits u has: its bit length gives the count or one more
 * (1233 / 4096 is log10 2), and one compare says which. */
static inline size_t nurl__ndigits(unsigned long long u) {
    unsigned t = (unsigned)(64 - __builtin_clzll(u | 1)) * 1233 >> 12;
    return t + (t == 0 || u >= nurl__pow10[t - 1]);
}
/* u's `digits` digits, ending before `end`. */
static inline void nurl__put_digits(char *end, unsigned long long u) {
    while (u >= 100ULL) {
        unsigned q = (unsigned)(u % 100ULL);
        u /= 100ULL;
        end -= 2;
        memcpy(end, nurl__dig2 + 2 * q, 2);
    }
    if (u >= 10ULL) memcpy(end - 2, nurl__dig2 + 2 * u, 2);
    else end[-1] = (char)('0' + u);
}
const char* nurl_str_int(long long n) {
    unsigned long long u = n < 0 ? 0ULL - (unsigned long long)n
                                 : (unsigned long long)n;
    size_t len = nurl__ndigits(u) + (n < 0);
    char *r = (char *)nurl_alloc((long long)(len + 1));
    r[len] = '\0';
    nurl__put_digits(r + len, u);
    if (n < 0) r[0] = '-';
    return r;
}
/* The same text at p, which has room for 20 bytes, with no NUL: how many
 * bytes it is. What appends a number to a buffer (string_push_int) writes it
 * where it goes. */
long long nurl_put_int(char *p, long long n) {
    unsigned long long u = n < 0 ? 0ULL - (unsigned long long)n
                                 : (unsigned long long)n;
    size_t len = nurl__ndigits(u) + (n < 0);
    nurl__put_digits(p + len, u);
    if (n < 0) p[0] = '-';
    return (long long)len;
}

void nurl_panic(const char *msg);

/* Append the decimal form of n at *pp (no NUL), within [*pp, lim). */
static void nurl__put_dec(char **pp, char *lim, long long n) {
    char d[24];
    char *e = d + sizeof d, *q = e;
    unsigned long long u = n < 0 ? 0ULL - (unsigned long long)n
                                 : (unsigned long long)n;
    do { *--q = (char)('0' + (u % 10ULL)); u /= 10ULL; } while (u);
    if (n < 0) *--q = '-';
    while (q < e && *pp < lim) *(*pp)++ = *q++;
}

static void nurl__put_str(char **pp, char *lim, const char *s) {
    while (*s && *pp < lim) *(*pp)++ = *s++;
}

/* An index past the end, as ONE panic whose message carries the detail:
 * "index out of bounds at main.nu:7:24: the index is 5 but the length is
 * 2". The stdlib used to print the detail itself and then panic with a
 * bare "index out of bounds", so the console showed the failure twice —
 * and a recover frame saw only the bare half. `what` names the bound
 * ("length", "slice length"); `at` is the CALLER's location ("" when not
 * known): nurlc passes it to vec_at_loc / slice_at_loc, which every
 * `vec_at` / `slice_at` call compiles to, so the message names the line
 * that asked — on a unikernel console, the only trace there is. Digits by
 * hand: the no-libc runtime has no snprintf. */
/* The message of nurl_panic_index and nurl_panic_index_u: the index as
 * the caller's type reads it, signed (`neg`: as a negative number when
 * its sign bit is set) or unsigned. */
static void nurl__panic_index(unsigned long long idx, int neg, long long len,
                              const char *what, const char *at) {
    char buf[256];
    char *p = buf, *lim = buf + sizeof buf - 1;
    nurl__put_str(&p, lim, "index out of bounds");
    if (at && *at) {
        nurl__put_str(&p, lim, " at ");
        nurl__put_str(&p, lim, at);
    }
    nurl__put_str(&p, lim, ": the index is ");
    if (neg && (long long)idx < 0) {
        nurl__put_str(&p, lim, "-");
        idx = 0ULL - idx;
    }
    {
        char d[24];
        char *e = d + sizeof d, *q = e;
        do { *--q = (char)('0' + (idx % 10ULL)); idx /= 10ULL; } while (idx);
        while (q < e && p < lim) *p++ = *q++;
    }
    nurl__put_str(&p, lim, " but the ");
    nurl__put_str(&p, lim, what && *what ? what : "length");
    nurl__put_str(&p, lim, " is ");
    nurl__put_dec(&p, lim, len);
    *p = '\0';
    nurl_panic(buf);
}

void nurl_panic_index(long long idx, long long len, const char *what, const char *at) {
    nurl__panic_index((unsigned long long)idx, 1, len, what, at);
}

/* The same for an index of an unsigned type: a u64 index of 2^64 - 1 is
 * that number, not -1 (nurlc's slice index check, AGORA-1189). */
void nurl_panic_index_u(unsigned long long idx, long long len, const char *what, const char *at) {
    nurl__panic_index(idx, 0, len, what, at);
}

/* ── §2b  Shortest round-trip decimal for a double ───────────────
 *
 * `nurl_str_float` must print text that parses back to the same double,
 * in as few digits as that allows. The obvious way to get there is to
 * ASK libc: print with p significant digits, parse it back, and raise p
 * until the value survives. That is what this did, and it works, but it
 * pays 5 (snprintf + strtod) pairs per number — printf parses a format
 * string, consults the locale and runs its own bignum conversion, five
 * times, to answer a question that has a direct answer. It also drags
 * `snprintf` and `strtod` into the runtime's libc surface, and those two
 * are by far the largest things a freestanding target would have to
 * supply (the unikernel plan's A3 item).
 *
 * So compute the digits instead. The generator below is the Ryū
 * algorithm (Ulf Adams, PLDI 2018 — "Ryū: fast float-to-string
 * conversion"); the tables are generated by tools/gen_pow5_table.py and
 * the code is our own. The idea in one paragraph:
 *
 *   A double v = m·2^e stands for every real that rounds to it — the
 *   interval [v−, v+] halfway to its neighbours. The shortest decimal
 *   that round-trips is the one with fewest digits inside that interval.
 *   Scale the three bounds into a common decimal exponent by multiplying
 *   by a 125-bit fixed-point power of five, then strip decimal digits off
 *   all three at once: the moment the low and high bounds stop agreeing
 *   on the leading digits, the digit before that is the last one that
 *   matters. Exactness is what the 125 bits buy — with m < 2^55 the
 *   truncated 128-bit product equals the exact floor, so the comparisons
 *   that decide digit count are decisions about the real value, not about
 *   a rounding of it.
 *
 * The "trailing zeros" bookkeeping tracks whether a bound is exactly on
 * the interval edge (only possible when the edge is itself a decimal),
 * because an edge that is exact is *excluded* for an odd mantissa and
 * *included* for an even one — that is where 5e-324 and 1e23 are decided.
 */

#include "nurl_pow5_table.h"

/* NURL_NO_INT128 forces the portable path on a compiler that has the
 * wide type — the differential sweep builds both ways, so the fallback
 * is proven equal instead of merely written. */
#if defined(__SIZEOF_INT128__) && !defined(NURL_NO_INT128)
#  define NURL_HAVE_U128 1
typedef unsigned __int128 nurl_u128;
#endif

/* floor(m · mul / 2^j) where `mul` is one 125-bit table entry held as
 * { low 64, high 64 } and j−64 ∈ [54, 61] for every input the generator
 * produces. The low 64 bits of m·mul[0] are dropped: they can only
 * contribute a carry into a bit position 64 places below the one the
 * shift keeps, and the table's 125 bits leave more than that much slack.
 */
static uint64_t nurl__mul_shift(uint64_t m, const uint64_t mul[2], int32_t j) {
    const int32_t s = j - 64;
#ifdef NURL_HAVE_U128
    const nurl_u128 b0 = (nurl_u128)m * mul[0];
    const nurl_u128 b2 = (nurl_u128)m * mul[1];
    return (uint64_t)(((b0 >> 64) + b2) >> s);
#else
    /* 64×64→128 by 32-bit halves, for a compiler without __int128
     * (MSVC on the Windows leg). Same value, more instructions. */
    uint64_t hi, lo, carry;
    uint64_t a0 = m & 0xffffffffULL, a1 = m >> 32;
    uint64_t c0, c1, p00, p01, p10, p11, mid, b0hi;

    c0 = mul[0] & 0xffffffffULL; c1 = mul[0] >> 32;
    p00 = a0 * c0; p01 = a0 * c1; p10 = a1 * c0; p11 = a1 * c1;
    mid = (p00 >> 32) + (p01 & 0xffffffffULL) + (p10 & 0xffffffffULL);
    b0hi = p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32);

    c0 = mul[1] & 0xffffffffULL; c1 = mul[1] >> 32;
    p00 = a0 * c0; p01 = a0 * c1; p10 = a1 * c0; p11 = a1 * c1;
    mid = (p00 >> 32) + (p01 & 0xffffffffULL) + (p10 & 0xffffffffULL);
    lo = (mid << 32) | (p00 & 0xffffffffULL);
    hi = p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32);

    carry = lo;                     /* lo + b0hi, tracking the carry out */
    lo += b0hi;
    hi += (lo < carry) ? 1u : 0u;
    return (s == 0) ? lo : (lo >> s) | (hi << (64 - s));
#endif
}

/* floor(log10(2^e)), floor(log10(5^e)) and ceil(log2(5^e)), exact over
 * the exponent range a double can reach (checked by float_shortest). */
static int32_t nurl__log10_pow2(int32_t e) { return (int32_t)(((uint32_t)e * 78913u) >> 18); }
static int32_t nurl__log10_pow5(int32_t e) { return (int32_t)(((uint32_t)e * 732923u) >> 20); }
static int32_t nurl__pow5_bits(int32_t e)  { return (int32_t)((((uint32_t)e * 1217359u) >> 19) + 1); }

/* Does 5^p divide v? Called only when v is already known to be a
 * multiple of 5 (or on the rare exact-bound paths), so the loop runs
 * once or twice; a plain divide reads as what it is. */
static int nurl__multiple_of_pow5(uint64_t v, int32_t p) {
    int32_t count = 0;
    while (v % 5 == 0) { v /= 5; if (++count >= p) return 1; }
    return p <= 0;
}
static int nurl__multiple_of_pow2(uint64_t v, int32_t p) {
    return (v & ((1ULL << p) - 1)) == 0;   /* callers keep p < 64 */
}

/* The generator: value = digits · 10^exp, `digits` carrying the fewest
 * decimal digits that still round-trip to the double whose sign-free
 * fields are (mant, biased_exp). */
typedef struct { uint64_t digits; int32_t exp; } nurl_dec64;

static nurl_dec64 nurl__shortest_decimal(uint64_t mant, uint32_t biased_exp) {
    int32_t e2, e10, i, k, j, q, removed = 0;
    uint64_t m2, mv, vr, vp, vm;
    uint32_t mm_shift;
    int even, accept_bounds, vm_tz = 0, vr_tz = 0;
    uint8_t last_removed = 0;
    nurl_dec64 out;

    if (biased_exp == 0) {          /* subnormal: no implicit leading 1 */
        e2 = 1 - 1023 - 52 - 2;
        m2 = mant;
    } else {
        e2 = (int32_t)biased_exp - 1023 - 52 - 2;
        m2 = (1ULL << 52) | mant;
    }
    even = (m2 & 1) == 0;
    accept_bounds = even;           /* an exact bound is reachable only
                                     * from an even mantissa (ties-even) */

    /* Bounds ×4 so the halfway points are integers: mv = 4m, the upper
     * bound 4m+2, the lower 4m−1 or 4m−2. The short step down is what
     * makes a power of two asymmetric — its predecessor is half an ulp
     * away, not a whole one. */
    mv = 4 * m2;
    mm_shift = (mant != 0 || biased_exp <= 1) ? 1 : 0;

    if (e2 >= 0) {
        q = nurl__log10_pow2(e2) - (e2 > 3);
        e10 = q;
        k = NURL_POW5_INV_BITCOUNT + nurl__pow5_bits(q) - 1;
        i = -e2 + q + k;
        vr = nurl__mul_shift(mv,                 NURL_POW5_INV[q], i);
        vp = nurl__mul_shift(mv + 2,             NURL_POW5_INV[q], i);
        vm = nurl__mul_shift(mv - 1 - mm_shift,  NURL_POW5_INV[q], i);
        /* 21 is the reference algorithm's cutoff for asking the
         * exact-bound questions at all. It is not the largest q whose
         * power of five still divides a 55-bit value — 5^22 does — so
         * it was mutation-tested in BOTH directions: lowered to 20 and
         * raised to 24, neither changed a single output across the
         * sweep, including inputs constructed so that 5^q divides mv,
         * mv-1-mmShift or mv+2. Up here the flags need a coincidence
         * (the removed tail exactly zero AND the loop ending on the
         * bound) that no reachable double produces. Left at 21 with the
         * evidence recorded, rather than "tightened" on a guess. */
        if (q <= 21) {
            if (mv % 5 == 0) {
                vr_tz = nurl__multiple_of_pow5(mv, q);
            } else if (accept_bounds) {
                vm_tz = nurl__multiple_of_pow5(mv - 1 - mm_shift, q);
            } else if (nurl__multiple_of_pow5(mv + 2, q)) {
                vp--;               /* upper bound exact but excluded */
            }
        }
    } else {
        q = nurl__log10_pow5(-e2) - (-e2 > 1);
        e10 = q + e2;
        i = -e2 - q;
        k = nurl__pow5_bits(i) - NURL_POW5_BITCOUNT;
        j = q - k;
        vr = nurl__mul_shift(mv,                 NURL_POW5[i], j);
        vp = nurl__mul_shift(mv + 2,             NURL_POW5[i], j);
        vm = nurl__mul_shift(mv - 1 - mm_shift,  NURL_POW5[i], j);
        if (q <= 1) {
            vr_tz = 1;              /* mv·2^-e2 ends in zeros trivially */
            if (accept_bounds) vm_tz = (mm_shift == 1);
            else vp--;
        } else if (q < 63) {
            vr_tz = nurl__multiple_of_pow2(mv, q);
        }
    }

    if (vm_tz || vr_tz) {
        /* Rare (~0.7 %): a bound sits exactly on a decimal, so whether it
         * counts as inside depends on the mantissa's parity. */
        for (;;) {
            uint64_t vp10 = vp / 10, vm10 = vm / 10, vr10 = vr / 10;
            if (vp10 <= vm10) break;
            vm_tz &= (vm - 10 * vm10) == 0;
            vr_tz &= last_removed == 0;
            last_removed = (uint8_t)(vr - 10 * vr10);
            vr = vr10; vp = vp10; vm = vm10;
            removed++;
        }
        if (vm_tz) {
            for (;;) {
                uint64_t vm10 = vm / 10, vr10;
                if (vm - 10 * vm10 != 0) break;
                vr10 = vr / 10;
                vr_tz &= last_removed == 0;
                last_removed = (uint8_t)(vr - 10 * vr10);
                vr = vr10; vp = vp / 10; vm = vm10;
                removed++;
            }
        }
        /* Exactly halfway with everything below it zero: ties to even,
         * the same rule the parser will apply reading the text back. */
        if (vr_tz && last_removed == 5 && vr % 2 == 0) last_removed = 4;
        out.digits = vr + ((vr == vm && (!accept_bounds || !vm_tz))
                           || last_removed >= 5);
    } else {
        int round_up = 0;
        uint64_t vp100 = vp / 100, vm100 = vm / 100;
        if (vp100 > vm100) {        /* two digits at a time while it pays */
            uint64_t vr100 = vr / 100;
            round_up = (vr - 100 * vr100) >= 50;
            vr = vr100; vp = vp100; vm = vm100;
            removed += 2;
        }
        for (;;) {
            uint64_t vp10 = vp / 10, vm10 = vm / 10, vr10;
            if (vp10 <= vm10) break;
            vr10 = vr / 10;
            round_up = (vr - 10 * vr10) >= 5;
            vr = vr10; vp = vp10; vm = vm10;
            removed++;
        }
        out.digits = vr + (vr == vm || round_up);
    }
    out.exp = e10 + removed;
    /* No trailing-zero normalization here, and none is needed: the digit
     * loop already removed every digit the interval allowed, so a result
     * ending in 0 would contradict its own stopping rule. If `output`
     * were 10·K it would sit inside [vm, vp], making K a legal shorter
     * representation, and the loop only stops when the next level down
     * has no legal value. (A stripping loop was written here first; the
     * mutation test showed removing it changed nothing over the whole
     * sweep, which is what dead code looks like from the outside.) */
    return out;
}

/* Decimal text for a double, in the spelling C's "%g" would use at the
 * shortest round-tripping precision:
 *   - integer-valued doubles inside the exactly-representable range print
 *     as a plain integer ("41943040") — readable and exact;
 *   - everything else prints the shortest digit string that parses back to
 *     the same double, in %g's style-f/style-e split (style e when the
 *     decimal exponent is < -4 or >= the digit count).
 * "%g" on its own would be 6 significant digits, which SILENTLY truncates
 * anything needing more — 41943040 -> "4.1943e+07" = 41943000 — which is
 * the bug this replaced (PR #563) and the reason the goldens are pinned.
 * Non-finite values get stable spellings. */
static int nurl__put_float(char *buf, double d);
const char* nurl_str_float(double d) {
    char buf[32];
    int n = nurl__put_float(buf, d);
    /* (through nurl_alloc as every other spelling here: the block the
     * caller releases with nurl_free, and the one formal/B's model of this
     * call allocates, B.nurl_str_float_refines) */
    char *r = (char *)nurl_alloc(n + 1);
    memcpy(r, buf, (size_t)n);
    r[n] = '\0';
    return r;
}
/* The same text at p, which has room for 32 bytes, with no NUL: how many
 * bytes it is (nurl_put_int's kind). */
long long nurl_put_float(char *p, double d) { return nurl__put_float(p, d); }
static int nurl__put_float(char *buf, double d) {
    uint64_t bits, mant, umag;
    uint32_t biased_exp;
    int neg, len, digit_count, sci_exp, style_e, ei;
    int32_t e2;
    nurl_dec64 dec;
    char digits[24];

    memcpy(&bits, &d, 8);
    neg = (int)(bits >> 63);
    biased_exp = (uint32_t)((bits >> 52) & 0x7ff);
    mant = bits & 0xfffffffffffffULL;

    if (biased_exp == 0x7ff) {
        const char *w = mant ? "nan" : (neg ? "-inf" : "inf");
        len = (int)strlen(w);
        memcpy(buf, w, (size_t)len);
        return len;
    }

    /* Integer fast path, decided on the bits rather than on floor()/fabs().
     * The value is m·2^e2 with m < 2^53; it is integral exactly when its
     * low -e2 bits are zero, and it is below 2^53 exactly when e2 <= 0 —
     * at e2 > 0 even the smallest mantissa already reaches 2^53. A shift
     * of 64 or more is undefined, and every such value is a subnormal, so
     * only zero can be integral there. -0.0 prints as "-0": the text reads
     * back as the value it was. */
    e2 = biased_exp == 0 ? (1 - 1023 - 52)
                         : ((int32_t)biased_exp - 1023 - 52);
    if (biased_exp != 0) mant |= 1ULL << 52;
    if (e2 <= 0 && (-e2 >= 64 ? mant == 0
                              : (mant & ((1ULL << -e2) - 1)) == 0)) {
        umag = -e2 >= 64 ? 0 : (mant >> -e2);
        len = (int)nurl__ndigits(umag) + neg;
        nurl__put_digits(buf + len, umag);
        if (neg) buf[0] = '-';
        return len;
    }

    dec = nurl__shortest_decimal(bits & 0xfffffffffffffULL, biased_exp);
    umag = dec.digits;
    digit_count = (int)nurl__ndigits(umag);
    nurl__put_digits(digits + digit_count, umag);   /* most significant first */
    sci_exp = dec.exp + digit_count - 1;       /* value = d.ddd · 10^sci_exp */
    style_e = (sci_exp < -4 || sci_exp >= digit_count);

    ei = 0;
    if (neg) buf[ei++] = '-';
    if (style_e) {
        int aexp = sci_exp < 0 ? -sci_exp : sci_exp;
        buf[ei++] = digits[0];
        if (digit_count > 1) {
            buf[ei++] = '.';
            memcpy(buf + ei, digits + 1, (size_t)digit_count - 1);
            ei += digit_count - 1;
        }
        buf[ei++] = 'e';
        buf[ei++] = sci_exp < 0 ? '-' : '+';
        if (aexp >= 100) buf[ei++] = (char)('0' + aexp / 100);
        buf[ei++] = (char)('0' + (aexp / 10) % 10);   /* %g pads to 2 */
        buf[ei++] = (char)('0' + aexp % 10);
    } else if (sci_exp >= 0) {
        int ip = sci_exp + 1;                   /* digits before the point */
        memcpy(buf + ei, digits, (size_t)ip);
        ei += ip;
        if (digit_count > ip) {
            buf[ei++] = '.';
            memcpy(buf + ei, digits + ip, (size_t)(digit_count - ip));
            ei += digit_count - ip;
        }
    } else {
        int zeros = -sci_exp - 1;
        buf[ei++] = '0';
        buf[ei++] = '.';
        while (zeros-- > 0) buf[ei++] = '0';
        memcpy(buf + ei, digits, (size_t)digit_count);
        ei += digit_count;
    }
    return ei;
}

/* IEEE-754 bit reinterpretation (memcpy = strict-aliasing-safe, zero-alloc).
 * Exposed to NURL via stdlib/std/floatbits.nu. f32 patterns are returned
 * zero-extended into the low 32 bits so they serialise as a plain u32. */
long long nurl_f64_to_bits(double x) { long long b; memcpy(&b, &x, 8); return b; }
double    nurl_bits_to_f64(long long b) { double x; memcpy(&x, &b, 8); return x; }
long long nurl_f32_to_bits(float x) { unsigned int b; memcpy(&b, &x, 4); return (long long)b; }
float     nurl_bits_to_f32(long long b) { unsigned int u = (unsigned int)b; float x; memcpy(&x, &u, 4); return x; }

/* e^x and ln x with the same bits on every host (AGORA-568), behind
 * std/float.nu's float_exp / float_log. glibc, UCRT, MinGW and macOS round
 * these differently, so a grad tape (and anything built on it) gave other
 * numbers on another OS, and could not equal a CPU-backend gpu kernel,
 * which computes them with the same header. */
#include "nurl_detmath.h"
double nurl_det_exp(double x) { return __nd_exp(x); }
double nurl_det_log(double x) { return __nd_log(x); }

/* ── §2c  Decimal text -> double, correctly rounded ───────────────
 *
 * `nurl_fast_atof` is the parser behind CSV column typing and every
 * other byte-range float parse in the stdlib. It used to accumulate the
 * digits in a double — `r = r*10 + d`, then `r += d * scale` with
 * `scale *= 0.1` — and apply the exponent by binary powering of 10.0.
 * Fast, and wrong in three ways, all silent:
 *
 *   - 0.1 is not representable, so `scale` drifts: a third of ordinary
 *     six-to-nine-digit values came back one or more ulp off;
 *   - the multiplier overflows to +inf past 1e308, and `r / inf` is 0,
 *     so EVERY value below ~1e-308 parsed as zero;
 *   - the largest finite double parsed as +inf.
 *
 * A formatter that guarantees round-trip text (§2b) is worth nothing if
 * reading it back lands on a different double, so this is now correctly
 * rounded — the same value libc's `strtod` returns, ties to even — and
 * 4.5-8.4x faster than `strtod` anyway (12 ns vs 101 ns per plain
 * decimal; the inexact loop it replaces took 26 ns), because the paths
 * are ordered by how much work the answer actually needs:
 *
 *   A  exact in double arithmetic: <= 19 digits, |exponent| <= 22, and a
 *      mantissa under 2^53. One multiply or divide by an exactly
 *      representable power of ten is correctly rounded by IEEE-754 —
 *      no error to analyse. This is where ordinary data lands.
 *   B  one 128-bit product against the §2b power-of-five table, taken
 *      ONLY when the answer is provably the same for every value the
 *      product could stand for. It is not a heuristic that is usually
 *      right: it either proves the rounding or declines to answer.
 *   C  exact integer comparison, for what B declined and for anything
 *      with more digits than a u64 holds. Compares the decimal against
 *      candidate doubles as scaled integers — multiply and shift only,
 *      no division — and binary-searches the bit pattern, which is
 *      monotone in the value. Rare: measured at 0 of 900 000 values on
 *      realistic mixes, and it is the only path that costs a bignum.
 *
 * Correctness rests on A and C being exact by construction and on B
 * refusing every case it cannot decide — including exact ties, where
 * "decide" would require knowing the product's dropped bits.
 *
 * Five things below are load-bearing by DERIVATION and cannot be shown
 * so by sampling; mutating them survives the differential, and that is
 * expected rather than a gap. Marked [derived] where they appear:
 *   - the "+ 1" in the uncertainty window (the product's dropped bits
 *     add up to one unit on top of the table's own error);
 *   - the tie arm of `nurl__pack128` (path B never returns a value
 *     whose window straddles a tie, so nothing sampled can reach it —
 *     but pack128 is a general routine and must still be right);
 *   - the seed-bracket containment check (today's seed is always within
 *     one ulp, so the check never fires; it is what keeps the search
 *     correct if that ever stops being true);
 *   - the trailing-zero strip, which is speed only: it keeps `nsig`
 *     small enough for the fast paths and changes no value;
 *   - `>=` rather than `>` in the search: with `>` the search lands one
 *     pattern low whenever the value is exactly representable, and the
 *     midpoint test that follows puts it back, so the answer is the
 *     same. Kept as `>=` because "largest double <= v" is the invariant
 *     the midpoint test is written against, not because a test says so.
 */

#define NURL_ATOF_MAXSIG 800    /* digits kept; the rest only set `truncated`,
                                 * which breaks an otherwise-exact tie upward */
#define NURL_BIG_W       232    /* u32 limbs: 800 digits + 5^350 + 2^1080 */

/* Path-coverage counters for the differential harness, compiled out by
 * default — the shipped parser carries no instrumentation. A sweep that
 * cannot see which path answered cannot claim it exercised any, and the
 * exact path in particular is rare enough to go untested by accident. */
#ifdef NURL_ATOF_STATS
unsigned long long nurl_atof_path[4];
#  define NURL_ATOF_HIT(i) (nurl_atof_path[i]++)
#else
#  define NURL_ATOF_HIT(i) ((void)0)
#endif

/* Full 64x128 -> 192-bit product, as three 64-bit words. */
static void nurl__mul_wide(uint64_t w, const uint64_t mul[2],
                           uint64_t *hi, uint64_t *mid, uint64_t *lo) {
    uint64_t ah, al, bh, bl, m;
#ifdef NURL_HAVE_U128
    nurl_u128 a = (nurl_u128)w * mul[1];
    nurl_u128 b = (nurl_u128)w * mul[0];
    ah = (uint64_t)(a >> 64); al = (uint64_t)a;
    bh = (uint64_t)(b >> 64); bl = (uint64_t)b;
#else
    {
        uint64_t a0 = w & 0xffffffffULL, a1 = w >> 32, c0, c1, p00, p01, p10, p11, t;
        c0 = mul[1] & 0xffffffffULL; c1 = mul[1] >> 32;
        p00 = a0 * c0; p01 = a0 * c1; p10 = a1 * c0; p11 = a1 * c1;
        t = (p00 >> 32) + (p01 & 0xffffffffULL) + (p10 & 0xffffffffULL);
        al = (t << 32) | (p00 & 0xffffffffULL);
        ah = p11 + (p01 >> 32) + (p10 >> 32) + (t >> 32);
        c0 = mul[0] & 0xffffffffULL; c1 = mul[0] >> 32;
        p00 = a0 * c0; p01 = a0 * c1; p10 = a1 * c0; p11 = a1 * c1;
        t = (p00 >> 32) + (p01 & 0xffffffffULL) + (p10 & 0xffffffffULL);
        bl = (t << 32) | (p00 & 0xffffffffULL);
        bh = p11 + (p01 >> 32) + (p10 >> 32) + (t >> 32);
    }
#endif
    m = al + bh;
    *hi = ah + (m < al ? 1u : 0u);
    *mid = m;
    *lo = bl;
}

static int nurl__clz64(uint64_t x) { return __builtin_clzll(x); }

/* Round V*2^e2 (V a normalized 128-bit significand, bit 127 set) to a
 * double, nearest-even, and return the bit pattern of the magnitude.
 * Monotone in V — which is what lets the caller prove a rounding by
 * evaluating only the ends of the uncertainty window. */
static uint64_t nurl__pack128(uint64_t vhi, uint64_t vlo, int e2) {
    int ex = 127 + e2, sh;
    uint64_t m, half, rest;

    if (ex > 1024) return 0x7ff0000000000000ULL;
    sh = 127 - 52;
    if (ex < -1022) sh += (-1022 - ex);
    if (sh > 128) return 0;

    if (sh < 64) {
        m = (vhi << (64 - sh)) | (vlo >> sh);
        half = (vlo >> (sh - 1)) & 1;
        rest = (sh >= 2) ? ((vlo & (((uint64_t)1 << (sh - 1)) - 1)) != 0) : 0;
    } else if (sh < 128) {
        int s2 = sh - 64;
        m = s2 ? (vhi >> s2) : vhi;
        half = s2 ? ((vhi >> (s2 - 1)) & 1) : (vlo >> 63);
        rest = (vlo != 0);
        if (s2 >= 2) rest |= ((vhi & (((uint64_t)1 << (s2 - 1)) - 1)) != 0);
    } else {
        m = 0;
        half = vhi >> 63;
        rest = ((vhi & 0x7fffffffffffffffULL) != 0) | (vlo != 0);
    }
    if (half && (rest || (m & 1))) m++;   /* [derived] the tie arm */

    if (ex < -1022)                      /* subnormal; a carry out of the
                                          * mantissa lands on 2^-1022 and
                                          * the bit pattern is continuous */
        return m;
    if (m >= (1ULL << 53)) { m >>= 1; ex++; }
    if (ex > 1023) return 0x7ff0000000000000ULL;
    return ((uint64_t)(ex + 1023) << 52) | (m & 0xfffffffffffffULL);
}

/* w * 10^q, as a double, plus whether the rounding is certain.
 * `w` must be nonzero and exact (all the value's digits). */
static uint64_t nurl__approx_pow10(uint64_t w, int q, int *certain) {
    const uint64_t *T;
    uint64_t hi, mid, lo, vhi, vlo, delta, uhi, ulo, dhi, dlo, up, down;
    int lz = nurl__clz64(w), e2, k;

    *certain = 0;
    if (q >= 0) {
        if (q >= NURL_POW5_N) return 0;
        T = NURL_POW5[q];                       /* 5^q = (T+f)*2^(b-125) */
        e2 = nurl__pow5_bits(q) - 125 + q - lz;
    } else {
        if (-q >= NURL_POW5_INV_N) return 0;
        T = NURL_POW5_INV[-q];                  /* 5^q = (T-f)*2^-(124+b) */
        e2 = -(124 + nurl__pow5_bits(-q)) + q - lz;
    }
    nurl__mul_wide(w << lz, T, &hi, &mid, &lo);
    k = 64 - nurl__clz64(hi);                   /* bits of the product above
                                                 * the 128-bit window */
    vhi = (hi << (64 - k)) | (mid >> k);
    vlo = (mid << (64 - k)) | (lo >> k);
    /* The table entry is off by less than one unit of its own last bit,
     * which the multiply scales to less than w < 2^64 product units =
     * 2^(64-k) units of the window; the bits shifted out add one more. */
    delta = ((uint64_t)1 << (64 - k)) + 1;        /* [derived] the +1 */
    uhi = vhi; ulo = vlo + delta; if (ulo < vlo) uhi++;
    dhi = vhi; dlo = vlo - delta; if (dlo > vlo) dhi--;
    up   = nurl__pack128(uhi, ulo, e2 + k);
    down = nurl__pack128(dhi, dlo, e2 + k);
    *certain = (up == down);
    return up;
}

/* ── exact path: compare the decimal against a candidate double ─── */

typedef struct { uint32_t w[NURL_BIG_W]; int n; } nurl_big;

static void nurl__big_u64(nurl_big *b, uint64_t v) {
    b->w[0] = (uint32_t)v; b->w[1] = (uint32_t)(v >> 32);
    b->n = b->w[1] ? 2 : (b->w[0] ? 1 : 0);
}
static void nurl__big_mul_add(nurl_big *b, uint32_t m, uint32_t add) {
    uint64_t carry = add;
    int i;
    for (i = 0; i < b->n; i++) {
        uint64_t t = (uint64_t)b->w[i] * m + carry;
        b->w[i] = (uint32_t)t; carry = t >> 32;
    }
    while (carry && b->n < NURL_BIG_W) { b->w[b->n++] = (uint32_t)carry; carry >>= 32; }
}
static void nurl__big_mul_pow5(nurl_big *b, int k) {
    static const uint32_t p5[14] = { 1u, 5u, 25u, 125u, 625u, 3125u, 15625u,
        78125u, 390625u, 1953125u, 9765625u, 48828125u, 244140625u, 1220703125u };
    while (k >= 13) { nurl__big_mul_add(b, p5[13], 0); k -= 13; }
    if (k > 0) nurl__big_mul_add(b, p5[k], 0);
}
static void nurl__big_shl(nurl_big *b, int bits) {
    int words = bits >> 5, sh = bits & 31, i;
    if (b->n == 0) return;
    if (sh) {
        uint32_t carry = 0;
        for (i = 0; i < b->n; i++) {
            uint32_t nv = (b->w[i] << sh) | carry;
            carry = (uint32_t)((uint64_t)b->w[i] >> (32 - sh));
            b->w[i] = nv;
        }
        if (carry && b->n < NURL_BIG_W) b->w[b->n++] = carry;
    }
    if (words) {
        if (b->n + words > NURL_BIG_W) words = NURL_BIG_W - b->n;
        for (i = b->n - 1; i >= 0; i--) b->w[i + words] = b->w[i];
        for (i = 0; i < words; i++) b->w[i] = 0;
        b->n += words;
    }
}
static int nurl__big_cmp(const nurl_big *a, const nurl_big *b) {
    int i;
    if (a->n != b->n) return a->n < b->n ? -1 : 1;
    for (i = a->n - 1; i >= 0; i--)
        if (a->w[i] != b->w[i]) return a->w[i] < b->w[i] ? -1 : 1;
    return 0;
}

/* sign(SIG*10^E - M*2^F), exactly. Both sides are scaled by 10^max(0,-E)
 * and by the smaller power of two, so every operation is a multiply or a
 * shift — no division anywhere. */
static int nurl__cmp_decimal(const unsigned char *sig, int nsig, int truncated,
                             long long E, uint64_t M, long long F) {
    nurl_big L, R;
    long long sE = E < 0 ? -E : 0;
    long long lsh = E > 0 ? E : 0;
    long long rsh = F + sE;
    long long t = lsh < rsh ? lsh : rsh;
    int i, c;

    nurl__big_u64(&L, 0);
    for (i = 0; i < nsig; i++) nurl__big_mul_add(&L, 10u, sig[i]);
    if (lsh > 0) nurl__big_mul_pow5(&L, (int)lsh);
    nurl__big_u64(&R, M);
    if (sE > 0) nurl__big_mul_pow5(&R, (int)sE);
    if (lsh > t) nurl__big_shl(&L, (int)(lsh - t));
    if (rsh > t) nurl__big_shl(&R, (int)(rsh - t));

    c = nurl__big_cmp(&L, &R);
    if (c == 0 && truncated) c = 1;     /* the digits we dropped were nonzero */
    return c;
}

static void nurl__unpack(uint64_t bits, uint64_t *M, long long *F) {
    uint32_t be = (uint32_t)((bits >> 52) & 0x7ff);
    uint64_t mant = bits & 0xfffffffffffffULL;
    if (be == 0) { *M = mant; *F = -1074; }
    else { *M = mant | (1ULL << 52); *F = (long long)be - 1075; }
}

/* The largest double <= v, then one comparison against the midpoint to
 * pick between it and its successor. Bit patterns of non-negative
 * doubles increase with the value, so this is an ordinary binary search;
 * `seed` (a within-one-ulp guess) usually collapses it to two steps. */
static uint64_t nurl__parse_exact(const unsigned char *sig, int nsig,
                                  int truncated, long long E, uint64_t seed) {
    uint64_t lo = 0, hi = 0x7ff0000000000000ULL, mid, M;
    long long F;
    int c;

    if (seed) {
        uint64_t a = seed > 4 ? seed - 4 : 0;
        uint64_t b = seed + 4 < hi ? seed + 4 : hi;
        nurl__unpack(a, &M, &F);
        /* [derived] containment check: with today's within-one-ulp seed
         * it never rejects, and without it a worse seed would silently
         * break the search invariant instead of just slowing it down. */
        if (a == 0 || nurl__cmp_decimal(sig, nsig, truncated, E, M, F) >= 0) {
            nurl__unpack(b, &M, &F);
            if (nurl__cmp_decimal(sig, nsig, truncated, E, M, F) < 0) { lo = a; hi = b; }
        }
    }
    while (hi - lo > 1) {
        mid = lo + (hi - lo) / 2;
        nurl__unpack(mid, &M, &F);
        if (nurl__cmp_decimal(sig, nsig, truncated, E, M, F) >= 0) lo = mid;   /* [derived] >= */
        else hi = mid;
    }
    nurl__unpack(lo, &M, &F);
    c = nurl__cmp_decimal(sig, nsig, truncated, E, 2 * M + 1, F - 1);
    if (c > 0) return lo + 1;
    if (c < 0) return lo;
    return (M & 1) ? lo + 1 : lo;       /* exactly halfway: to even */
}

/* ±inf and a quiet NaN without <math.h> — the freestanding target has
 * none, and building them from bits also avoids raising FE_OVERFLOW the
 * way `1e308 * 10.0` does. */
static double nurl__inf(void) {
    uint64_t b = 0x7ff0000000000000ULL; double d; memcpy(&d, &b, 8); return d;
}
static double nurl__qnan(void) {
    uint64_t b = 0x7ff8000000000000ULL; double d; memcpy(&d, &b, 8); return d;
}

/* Case-insensitive ASCII prefix test over a byte range. */
static int nurl__ci_prefix(const char *p, long long len, const char *word,
                           long long wlen) {
    if (len < wlen) return 0;
    for (long long k = 0; k < wlen; k++) {
        unsigned char a = (unsigned char)p[k];
        if (a >= 'A' && a <= 'Z') a = (unsigned char)(a + 32);
        if (a != (unsigned char)word[k]) return 0;
    }
    return 1;
}

#ifdef NURL_HAVE_U128
/* w * 10^q from one 64x64 multiply, w nonzero: 1 and the bits of the double,
 * or 0 where the product's upper word does not settle the rounding (one text
 * in some fifty) or the answer is not a normal double.
 *
 * With W = w << lz and T1 the upper word of the 125-bit power, W * T1 is short
 * of the true product by less than W * (T0 + 1) < 2^128, one unit of its upper
 * word `h`, and past it by less than one (the inverse powers are rounded up):
 * the true value lies in (h - 1, h + 2). `h` has 60 bits or 61, 53 of them the
 * mantissa, so what is cut off is far from the halfway point nearly always. */
static inline int nurl__pow10_once(uint64_t w, long long q, uint64_t *bits) {
    int lz, e2;
    unsigned past;
    uint64_t t1, h, m, top;
    if (q >= 0) {
        if (q >= NURL_POW5_N) return 0;
        t1 = NURL_POW5[q][1];
        e2 = nurl__pow5_bits((int32_t)q) - 125 + (int)q;
    } else {
        if (-q >= NURL_POW5_INV_N) return 0;
        t1 = NURL_POW5_INV[-q][1];
        e2 = -(124 + nurl__pow5_bits((int32_t)-q)) + (int)q;
    }
    lz = __builtin_clzll(w);
    h = (uint64_t)(((nurl_u128)(w << lz) * t1) >> 64);
    top = h >> 60;
    h <<= top ^ 1;                                /* 61 bits */
    past = (unsigned)h & 255;                     /* those behind the 53rd */
    if (past - 126 <= 2) return 0;                /* half, or half less one unit */
    m = (h >> 8) + (past >> 7);
    e2 += (int)top + 7 - lz + 128 + 52 + 1023;    /* the biased exponent */
    if (e2 < 1 || e2 > 2045) return 0;
    *bits = ((uint64_t)e2 << 52) + (m - ((uint64_t)1 << 52));  /* a carry goes on into the exponent */
    return 1;
}

/* The eight bytes at `p` as a word, the first of them lowest; past `end` they
 * are zero, no byte of which is read. `lo` is where the text starts: near its
 * end the last eight bytes are read and moved down. */
static inline uint64_t nurl__word8_in(const char *p, const char *end, const char *lo) {
    uint64_t v = 0;
    long long left = end - p;
#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
    if (left >= 8) { memcpy(&v, p, 8); return v; }
    if (left <= 0) return 0;
    if (end - lo >= 8) { memcpy(&v, end - 8, 8); return v >> (64 - 8 * left); }
#endif
    (void)lo;
    for (long long k = 0; k < left && k < 8; k++) v |= (uint64_t)(unsigned char)p[k] << (8 * k);
    return v;
}
/* How many of them, from the first on, are digits. */
static inline int nurl__digits_in(uint64_t v) {
    uint64_t t = ((v & 0xf0f0f0f0f0f0f0f0ULL) |
                  (((v + 0x0606060606060606ULL) & 0xf0f0f0f0f0f0f0f0ULL) >> 4)) ^ 0x3333333333333333ULL;
    return t ? __builtin_ctzll(t) >> 3 : 8;
}
/* The number eight digits spell. */
static inline uint64_t nurl__number8(uint64_t v) {
    v = (v & 0x0f0f0f0f0f0f0f0fULL) * 2561 >> 8;
    v = (v & 0x00ff00ff00ff00ffULL) * 6553601 >> 16;
    return (v & 0x0000ffff0000ffffULL) * 42949672960001ULL >> 32;
}
static const uint64_t nurl__ten[9] = { 1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000 };

/* Past the digits at [p, end). */
static inline const char *nurl__skip_digits(const char *p, const char *end, const char *lo) {
    for (;;) {
        int k = nurl__digits_in(nurl__word8_in(p, end, lo));
        p += k;
        if (k < 8) return p;
    }
}
/* The `n` digits at p onto *w. */
static inline void nurl__take_digits(const char *p, long long n, const char *end, const char *lo, uint64_t *w) {
    for (; n >= 8; n -= 8, p += 8) *w = *w * 100000000 + nurl__number8(nurl__word8_in(p, end, lo));
    if (n > 0) *w = *w * nurl__ten[n] + nurl__number8(nurl__word8_in(p, end, lo) << (64 - 8 * n));
}

#if defined(__SSE2__)
/* The `n` bytes at p, 1 to 16 of them, against the end of a register, with
 * '0' before them. No byte outside is read. */
static inline __m128i nurl__right16(const char *p, long long n) {
    static const unsigned char fill[32] = "0000000000000000\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0";
    __m128i x;
    uint64_t v = 0;
    if (n >= 8) {
        x = _mm_sll_epi64(_mm_loadl_epi64((const __m128i *)p), _mm_cvtsi32_si128((int)(8 * (16 - n))));
        x = _mm_unpacklo_epi64(x, _mm_loadl_epi64((const __m128i *)(p + n - 8)));
    } else {
        if (n >= 4) {
            uint32_t a, b;
            memcpy(&a, p, 4);
            memcpy(&b, p + n - 4, 4);
            v = a | (uint64_t)b << (8 * (n - 4));
        } else {
            v = (uint64_t)(unsigned char)p[0] | (uint64_t)(unsigned char)p[n >> 1] << (8 * (n >> 1)) |
                (uint64_t)(unsigned char)p[n - 1] << (8 * (n - 1));
        }
        x = _mm_slli_si128(_mm_cvtsi64_si128((long long)(v << (8 * (8 - n)))), 8);
    }
    return _mm_or_si128(x, _mm_loadu_si128((const __m128i *)(fill + n)));
}
/* 1/10^r for r up to 35: the upper word of NURL_POW5_INV[r], and the double's
 * exponent as nurl__pow10_once has it, for a w with no zero in front of it and
 * the mantissa's own highest bit taken off. */
static const uint64_t nurl__tenth[36][2] = {
    { 0x2000000000000000ULL, 1084ULL << 52 },    { 0x1999999999999999ULL, 1081ULL << 52 },
    { 0x147ae147ae147ae1ULL, 1078ULL << 52 },    { 0x10624dd2f1a9fbe7ULL, 1075ULL << 52 },
    { 0x1a36e2eb1c432ca5ULL, 1071ULL << 52 },    { 0x14f8b588e368f084ULL, 1068ULL << 52 },
    { 0x10c6f7a0b5ed8d36ULL, 1065ULL << 52 },    { 0x1ad7f29abcaf4857ULL, 1061ULL << 52 },
    { 0x15798ee2308c39dfULL, 1058ULL << 52 },    { 0x112e0be826d694b2ULL, 1055ULL << 52 },
    { 0x1b7cdfd9d7bdbab7ULL, 1051ULL << 52 },    { 0x15fd7fe17964955fULL, 1048ULL << 52 },
    { 0x119799812dea1119ULL, 1045ULL << 52 },    { 0x1c25c268497681c2ULL, 1041ULL << 52 },
    { 0x16849b86a12b9b01ULL, 1038ULL << 52 },    { 0x1203af9ee756159bULL, 1035ULL << 52 },
    { 0x1cd2b297d889bc2bULL, 1031ULL << 52 },    { 0x170ef54646d49689ULL, 1028ULL << 52 },
    { 0x12725dd1d243aba0ULL, 1025ULL << 52 },    { 0x1d83c94fb6d2ac34ULL, 1021ULL << 52 },
    { 0x179ca10c9242235dULL, 1018ULL << 52 },    { 0x12e3b40a0e9b4f7dULL, 1015ULL << 52 },
    { 0x1e392010175ee596ULL, 1011ULL << 52 },    { 0x182db34012b25144ULL, 1008ULL << 52 },
    { 0x1357c299a88ea76aULL, 1005ULL << 52 },    { 0x1ef2d0f5da7dd8aaULL, 1001ULL << 52 },
    { 0x18c240c4aecb13bbULL, 998ULL << 52 },    { 0x13ce9a36f23c0fc9ULL, 995ULL << 52 },
    { 0x1fb0f6be50601941ULL, 991ULL << 52 },    { 0x195a5efea6b34767ULL, 988ULL << 52 },
    { 0x14484bfeebc29f86ULL, 985ULL << 52 },    { 0x1039d66589687f9eULL, 982ULL << 52 },
    { 0x19f623d5a8a73297ULL, 978ULL << 52 },    { 0x14c4e977ba1f5bacULL, 975ULL << 52 },
    { 0x109d8792fb4c4956ULL, 972ULL << 52 },    { 0x1a95a5b7f87a0ef0ULL, 968ULL << 52 }
};
/* w / 10^r, w nonzero, as nurl__pow10_once. Its answer is a normal double. */
static inline __attribute__((always_inline)) int nurl__tenth_once(uint64_t w, int r, uint64_t *bits) {
    int lz = __builtin_clzll(w);
    uint64_t h = (uint64_t)(((nurl_u128)(w << lz) * nurl__tenth[r][0]) >> 64), top = h >> 60;
    unsigned past;
    h <<= top ^ 1;
    past = (unsigned)h & 255;
    if (past - 126 <= 2) return 0;
    *bits = nurl__tenth[r][1] + ((top - (uint64_t)lz) << 52) + (h >> 8) + (past >> 7);
    return 1;
}
/* The number that sixteen digits, less '0' each, spell. */
static inline __attribute__((always_inline)) uint64_t nurl__number16(__m128i z) {
    uint64_t v;
    z = _mm_srli_epi16(_mm_mullo_epi16(z, _mm_set1_epi16(2561)), 8);
    z = _mm_madd_epi16(z, _mm_set1_epi32(65636));       /* 100 and 1 */
    z = _mm_packs_epi32(z, z);
    z = _mm_madd_epi16(z, _mm_set1_epi32(75536));       /* 10000 and 1 */
    v = (uint64_t)_mm_cvtsi128_si64(z);
    return (v & 0xffffffffU) * 100000000U + (v >> 32);
}
/* The bytes at p, less '0' each, and in *bad which of them were no digits. */
static inline __attribute__((always_inline)) __m128i nurl__digits16(const char *p, int *bad) {
    __m128i z = _mm_sub_epi8(_mm_loadu_si128((const __m128i *)p), _mm_set1_epi8('0'));
    *bad |= _mm_movemask_epi8(_mm_cmpeq_epi8(_mm_max_epu8(z, _mm_set1_epi8(10)), z));
    return z;
}
/* A decimal longer than a double can tell apart, 20 bytes or more behind its
 * sign: up to three digits, a point, digits to the end. The first nineteen
 * digits that count make w, and the value lies between w and w + 1; where the
 * multiply shows both to round alike, that is the answer. 0 for any other
 * text or answer. */
static __attribute__((noinline))
int nurl__atof_long(const char *at, long long n, double *out) {
    static const uint64_t ten[4] = { 1, 10, 100, 1000 };
    const uint64_t neg = *at == '-';
    const char *part;
    uint64_t whole = 0, w, h, top, bits;
    long long m, j;
    int k = 0, bad = 0, lz, r;
    unsigned past;
    __m128i z;
    at += neg;
    n -= (long long)neg;
    if (n < 20) return 0;
    for (; at[k] != '.'; k++) {
        if (k == 3 || (unsigned char)(at[k] - '0') > 9) return 0;
        whole = whole * 10 + (uint64_t)(at[k] - '0');
    }
    part = at + k + 1;
    m = n - k - 1;                               /* 16 or more */
    z = nurl__digits16(part, &bad);
    for (j = 16; j + 16 <= m; j += 16) nurl__digits16(part + j, &bad);
    nurl__digits16(part + m - 16, &bad);
    if (bad) return 0;
    if (whole == 0) {
        /* The digits that count begin behind the zeros. */
        int zeros = _mm_movemask_epi8(_mm_cmpeq_epi8(z, _mm_setzero_si128())) ^ 0xffff;
        if (zeros == 0) return 0;
        k = 0;
        lz = __builtin_ctz((unsigned)zeros);
        r = lz + 19;
        if (r > m) return 0;
        if (lz) z = nurl__digits16(part + lz, &bad);
        w = nurl__number16(z) * 1000;
        part += lz + 16;
        w += (uint64_t)((part[0] - '0') * 100 + (part[1] - '0') * 10 + (part[2] - '0'));
    } else {
        r = 19 - k;
        if (r > m) return 0;
        w = (whole * 10000000000000000U + nurl__number16(z)) * ten[3 - k];
        for (j = 16; j < r; j++) w += (uint64_t)(part[j] - '0') * ten[r - 1 - j];
    }
    lz = __builtin_clzll(w);
    if (lz > 4) return 0;
    h = (uint64_t)(((nurl_u128)(w << lz) * nurl__tenth[r][0]) >> 64);
    top = h >> 60;
    h <<= top ^ 1;
    past = (unsigned)h & 255;
    /* (h - 1 to h + 2 for w, and 3 more for w + 1, of which this may be
     * twice) */
    if (past - 116 <= 14) return 0;
    bits = nurl__tenth[r][1] + ((top - (uint64_t)lz) << 52) + (h >> 8) + (past >> 7);
    bits |= neg << 63;
    memcpy(out, &bits, 8);
    return 1;
}
/* The usual shape of a measured number, whole in at most nineteen bytes
 * behind its sign: digits, and a point somewhere or none. 1 and the double, or
 * 0 for any other text. The last sixteen bytes are read at once, the point is
 * closed up, and all their digits become a number in five steps; up to three
 * bytes before them, one. */
static inline __attribute__((always_inline))
int nurl__atof_plain(const char *at, long long n, double *out) {
    static const unsigned char upto[32] = {
        255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255 };
    uint64_t neg = *at == '-', v, bits, unit = 10000000000000000U;
    __m128i x, z;
    int c = 0, r = 0, dots;
    uint32_t lead = 0;
    n -= (long long)neg;
    at += neg;
    if ((unsigned long long)n - 1 > 18) return 0;
    if (n >= 16) {
        x = _mm_loadu_si128((const __m128i *)(at + n - 16));
        c = (int)n - 16;
    } else x = nurl__right16(at, n);
    dots = _mm_movemask_epi8(_mm_cmpeq_epi8(x, _mm_set1_epi8('.')));
    if (dots) {
        /* (a second point stays, and is no digit) */
        __m128i m;
        r = 15 - __builtin_ctz((unsigned)dots);
        m = _mm_loadu_si128((const __m128i *)(upto + r));
        x = _mm_or_si128(_mm_andnot_si128(m, x),
                         _mm_and_si128(m, _mm_or_si128(_mm_slli_si128(x, 1), _mm_cvtsi32_si128('0'))));
        unit = 1000000000000000U;
        if (n == 1) return 0;
    }
    z = _mm_sub_epi8(x, _mm_set1_epi8('0'));
    if (_mm_movemask_epi8(_mm_cmpeq_epi8(_mm_max_epu8(z, _mm_set1_epi8(10)), z))) return 0;
    if (c) {
        uint32_t u;
        memcpy(&u, at, 4);
        if (!dots) {
            /* The point is among these, or nowhere. */
            int k = 0;
            while (k < c && at[k] != '.') k++;
            if (k < c) {
                r = 15 + c - k;
                u = (u & ((1U << (8 * k)) - 1)) << 8 | (u & ~((2U << (8 * k + 7)) - 1)) | '0';
            }
        }
        /* (a byte that is no digit borrows from the next one, but shows itself) */
        u = (u - 0x30303030U) << (8 * (4 - c));
        if (((u + 0x76767676U) | u) & 0x80808080U) return 0;
        u = (u * 10 + (u >> 8)) & 0x00ff00ffU;
        lead = (u * 100 + (u >> 16)) & 0xffffU;
    }
    v = nurl__number16(z) + lead * unit;
    if (__builtin_expect(v == 0 || !nurl__tenth_once(v, r, &bits), 0)) return 0;
    bits |= neg << 63;
    memcpy(out, &bits, 8);
    return 1;
}
#elif defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
/* Zero where the eight bytes are all digits. */
static inline uint64_t nurl__not_digits(uint64_t v) {
    return ((v & 0xf0f0f0f0f0f0f0f0ULL) |
            (((v + 0x0606060606060606ULL) & 0xf0f0f0f0f0f0f0f0ULL) >> 4)) ^ 0x3333333333333333ULL;
}
/* The usual shape of a measured number, whole in nine to twenty bytes with no
 * sign: digits, a point among the first eight bytes, digits. *w and *E as
 * nurl__atof_fast has them; 0 for any other text. The point is closed up in
 * the first word, and the last word is read back from the end. */
static inline int nurl__atof_plain(const char *at, long long n, uint64_t *w, long long *E) {
    uint64_t a, b, m, gap, bad;
    int d, r;
    if ((unsigned long long)n - 9 > 11) return 0;
    memcpy(&a, at, 8);
    gap = nurl__not_digits(a);
    if (!gap) return 0;
    d = __builtin_ctzll(gap) & 56;                 /* the point's place, in bits */
    if ((unsigned char)(a >> d) != '.') return 0;
    m = ((uint64_t)1 << d) - 1;
    a = (a & m) | ((a >> 8) & ~m) | (uint64_t)'0' << 56;
    *E = (d >> 3) + 1 - n;
    r = (int)n - 8;                                /* digits behind the first word: 1 to 12 */
    bad = nurl__not_digits(a);
    a = nurl__number8(a << 8);
    memcpy(&b, at + n - 8, 8);
    if (r > 8) {
        memcpy(&m, at + 8, 8);
        bad |= nurl__not_digits(m);
        a = a * 100000000 + nurl__number8(m);
        r -= 8;
    }
    /* (its first 8 - r bytes were read before: made zeros) */
    m = ~(uint64_t)0 << (64 - 8 * r);
    b = (b & m) | (0x3030303030303030ULL & ~m);
    if (bad | nurl__not_digits(b)) return 0;
    *w = a * nurl__ten[r] + nurl__number8(b);
    return 1;
}
#endif

/* w * 10^E, `more` where the value lies between w and w + 1 of them: 1 and
 * the double, or 0. */
static inline int nurl__atof_scaled(uint64_t w, long long E, int more, uint64_t neg, double *out) {
    uint64_t bits, above;
    if (w == 0) { *out = neg ? -0.0 : 0.0; return 1; }
    if (nurl__pow10_once(w, E, &bits)) {
        if (more && (!nurl__pow10_once(w + 1, E, &above) || above != bits)) return 0;
        bits |= neg << 63;
        memcpy(out, &bits, 8);
        return 1;
    }
    /* Too near halfway, or on it: a short number's product or quotient is
     * rounded once by the machine. */
    if (!more && w <= (1ULL << 53) && E >= -22 && E <= 22) {
        static const double p10[23] = { 1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6,
            1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17,
            1e18, 1e19, 1e20, 1e21, 1e22 };
        double d = E >= 0 ? (double)w * p10[E] : (double)w / p10[-E];
        *out = neg ? -d : d;
        return 1;
    }
    return 0;
}

/* A plain decimal answered without collecting its digits: 1, the double and
 * the bytes it took. 0 for everything the caller has to look at more closely:
 * no digit, an exponent of many digits, a value that is not a normal double or
 * whose rounding one multiply does not settle.
 *
 * Of a text of more than 19 significant digits the first 19 make `w`, and the
 * value lies between w and w + 1 (times the power): where both round to one
 * double, so does it. */
__attribute__((noinline))
static int nurl__atof_any(const char *p, long long len, double *out, long long *used) {
    const char *end = p + len, *at = p, *from, *dot = 0, *stop;
    int more = 0;
    uint64_t w = 0, neg = *at == '-';
    long long E = 0, nd, whole;

    at += neg | (*at == '+');
    from = at;
    at = nurl__skip_digits(at, end, p);
    nd = whole = at - from;
    if (at < end && *at == '.') {
        dot = at;
        at = nurl__skip_digits(at + 1, end, p);
        E = -(at - dot - 1);
        nd -= E;
    }
    if (nd == 0) return 0;
    stop = at;
    if (at < end && (*at | 32) == 'e') {
        const char *j = at + 1;
        int eneg = 0, ev = 0, n = 0;
        if (j < end && (*j == '-' || *j == '+')) eneg = *j++ == '-';
        for (; j < end && (unsigned char)(*j - '0') < 10; j++, n++) {
            if (n == 4) return 0;
            ev = ev * 10 + (*j - '0');
        }
        if (n) { E += eneg ? -ev : ev; stop = j; }
    }
    if (nd > 19) {
        /* Zeros in front are no part of the number: the first nineteen
         * digits from the first that is not one. */
        while (from < at && (*from == '0' || *from == '.')) {
            if (from != dot) { nd--; whole--; }
            from++;
        }
        if (nd > 19) { E += nd - 19; nd = 19; more = 1; }
    }
    /* (whole < 0: they began behind the point) */
    if (whole > nd) whole = nd;
    if (whole > 0) { nurl__take_digits(from, whole, end, p, &w); nd -= whole; from += whole + 1; }
    else if (from == dot) from++;
    nurl__take_digits(from, nd, end, p, &w);
    *used = stop - p;
    return nurl__atof_scaled(w, E, more, neg, out);
}

static inline int nurl__atof_fast(const char *p, long long len, double *out, long long *used) {
#if defined(__SSE2__)
    if (nurl__atof_plain(p, len, out) || nurl__atof_long(p, len, out)) { *used = len; return 1; }
#elif defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
    uint64_t w, neg = *p == '-', sign = neg | (*p == '+');
    long long E;
    if (nurl__atof_plain(p + sign, len - (long long)sign, &w, &E)) {
        *used = len;
        return nurl__atof_scaled(w, E, 0, neg, out);
    }
#endif
    return nurl__atof_any(p, len, out, used);
}
#endif

/* The parser proper. `consumed` (optional) receives the number of bytes
 * that belong to the number — 0 when there was no number at all, which
 * is how a caller tells "0.0" from "banana". `range` (optional) is set
 * when a decimal with digits in it overflowed to ±inf or underflowed to
 * ±0, i.e. exactly the condition strtod reports as ERANGE.
 *
 * Recognises `[+-]?digits[.digits][(e|E)[+-]?digits]` and, since the
 * matching formatter emits them, `[+-]?(inf|infinity|nan)`
 * case-insensitively. No locale, no leading space, no hex, no
 * `nan(chars)` payload syntax. Correctly rounded, ties to even. */
static __attribute__((noinline))
double nurl__atof_exact(const char *p, long long len,
                        long long *consumed, int *range) {
    unsigned char sig[NURL_ATOF_MAXSIG];
    int nsig = 0, truncated = 0, sawdot = 0, neg = 0, certain = 0, nw;
    int sawdigit = 0, nonzero = 0;
    long long i = 0, E = 0, endpos = 0;
    uint64_t w = 0, bits, seed = 0;
    double out;

    if (p[0] == '-')      { neg = 1; i = 1; }
    else if (p[0] == '+') {          i = 1; }

    /* Non-finite spellings: `nurl_str_float` prints "inf", "-inf" and
     * "nan", so a parser that cannot read them back leaves a hole in
     * the round-trip guarantee the formatter exists to provide — the
     * CSV column that held an infinity would come back as zero.
     *
     * Behind one test on the first byte, so the path that matters —
     * digits, millions of them, from a CSV loader — pays a single
     * comparison for this rather than three prefix scans. */
    {
        unsigned char c0 = (i < len) ? (unsigned char)p[i] : 0;
        if (!((c0 >= '0' && c0 <= '9') || c0 == '.')) {
            if (nurl__ci_prefix(p + i, len - i, "infinity", 8)) {
                if (consumed) *consumed = i + 8;
                return neg ? -nurl__inf() : nurl__inf();
            }
            if (nurl__ci_prefix(p + i, len - i, "inf", 3)) {
                if (consumed) *consumed = i + 3;
                return neg ? -nurl__inf() : nurl__inf();
            }
            if (nurl__ci_prefix(p + i, len - i, "nan", 3)) {
                if (consumed) *consumed = i + 3;
                return neg ? -nurl__qnan() : nurl__qnan();
            }
        }
    }

    for (; i < len; i++) {
        unsigned char c = (unsigned char)p[i];
        if (c == '.') { if (sawdot) break; sawdot = 1; continue; }
        if (c < '0' || c > '9') break;
        sawdigit = 1;
        c -= '0';
        if (c) nonzero = 1;
        if (nsig == 0 && c == 0) { if (sawdot) E--; continue; }   /* leading 0s */
        if (nsig < NURL_ATOF_MAXSIG) { sig[nsig++] = c; if (sawdot) E--; }
        else { if (!sawdot) E++; if (c) truncated = 1; }
    }
    /* A lone sign, or a lone dot, is not a number: nothing was consumed,
     * and `endpos` stays 0 so the caller sees that. */
    endpos = sawdigit ? i : 0;
    if (i < len && sawdigit && (p[i] == 'e' || p[i] == 'E')) {
        long long j = i + 1, ev = 0;
        int eneg = 0, any = 0;
        if (j < len && (p[j] == '-' || p[j] == '+')) { eneg = p[j] == '-'; j++; }
        for (; j < len; j++) {
            unsigned char c = (unsigned char)p[j];
            if (c < '0' || c > '9') break;
            if (ev < 1000000) ev = ev * 10 + (c - '0');   /* saturates; the
                                                           * range test below
                                                           * settles it */
            any = 1;
        }
        /* An `e` with no digits after it is not part of the number:
         * "5e" is the number 5 followed by the letter e, and endpos
         * must say so or a strict caller accepts it as well-formed. */
        if (any) { E += eneg ? -ev : ev; endpos = j; }
    }
    if (consumed) *consumed = endpos;
    if (nsig == 0) { out = 0.0; goto done; }
    /* [derived] speed, not value: keeps nsig inside the fast paths' 19. */
    while (nsig > 1 && sig[nsig - 1] == 0) { nsig--; E++; }

    /* Decided on magnitude alone: 10^320 is past +inf's threshold and
     * 10^-350 is below half the smallest subnormal. */
    if (E + nsig > 320)  { NURL_ATOF_HIT(0); out = nurl__inf(); goto done; }
    if (E + nsig < -350) { NURL_ATOF_HIT(0); out = 0.0;         goto done; }

    for (nw = 0; nw < nsig && nw < 19; nw++) w = w * 10 + sig[nw];

    if (nsig <= 19 && !truncated) {
        if (w <= (1ULL << 53) && E >= -22 && E <= 22) {   /* path A */
            static const double p10[23] = { 1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6,
                1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17,
                1e18, 1e19, 1e20, 1e21, 1e22 };
            NURL_ATOF_HIT(1);
            out = E >= 0 ? (double)w * p10[E] : (double)w / p10[-E];
            goto done;
        }
        seed = nurl__approx_pow10(w, (int)E, &certain);    /* path B */
        if (certain) {
            NURL_ATOF_HIT(2);
            memcpy(&out, &seed, 8);
            goto done;
        }
    } else if (E + nsig - 19 > -400 && E + nsig - 19 < 400) {
        /* a within-one-ulp starting point for the search below */
        int dummy;
        seed = nurl__approx_pow10(w, (int)(E + nsig - nw), &dummy);
    }

    NURL_ATOF_HIT(3);
    bits = nurl__parse_exact(sig, nsig, truncated, E, seed);   /* path C */
    memcpy(&out, &bits, 8);

done:
    /* Nothing was consumed — "-", "+", "." and the like. The sign is
     * then not part of any number, so it must not reach the result:
     * strtod answers +0.0 for all of them, and `-0.0` here would be a
     * value the input never contained. */
    if (!endpos) return 0.0;

    /* Out of range is read off the ANSWER, not off the branch that
     * produced it, so every path — including the exact big-integer
     * search — reports it without a second place to keep in step.
     *
     * A decimal with a nonzero digit that lands on ±inf overflowed, and
     * one that lands on zero underflowed. (strtod sets ERANGE for a
     * subnormal too; but nurl_str_float writes them, and what it writes
     * is read back.) */
    if (range && nonzero) {
        uint64_t ob;
        memcpy(&ob, &out, 8);
        if (ob >= 0x7ff0000000000000ULL || ob == 0)
            *range = 1;
    }
    return neg ? -out : out;
}

static inline double nurl__atof_core(const char *p, long long len,
                                     long long *consumed, int *range) {
    if (consumed) *consumed = 0;
    if (range)    *range    = 0;
    if (!p || len <= 0) return 0.0;
#ifdef NURL_HAVE_U128
    {
        double out;
        long long used;
        if (nurl__atof_fast(p, len, &out, &used)) {
            if (consumed) *consumed = used;
            return out;
        }
    }
#endif
    return nurl__atof_exact(p, len, consumed, range);
}

/* The value of a text that is a plain decimal and nothing else, or a NaN: the
 * same code twice, once for the processors that have shorter ways to say it. */
int nurl_cpu_x86_v3(void);
#if defined(NURL_HAVE_U128) && defined(__SSE2__)
__attribute__((noinline, target("avx2,bmi,bmi2,lzcnt")))
static double nurl__float_plain_v3(const char *p, long long n) {
    double v;
    return p && n > 0 && nurl__atof_plain(p, n, &v) ? v : nurl__qnan();
}
__attribute__((noinline))
static double nurl__float_plain_v1(const char *p, long long n) {
    double v;
    return p && n > 0 && nurl__atof_plain(p, n, &v) ? v : nurl__qnan();
}
static inline double nurl__float_plain(const char *p, long long n) {
    return nurl_cpu_x86_v3() > 0 ? nurl__float_plain_v3(p, n) : nurl__float_plain_v1(p, n);
}
#else
static inline double nurl__float_plain(const char *p, long long n) {
    (void)p; (void)n;
    return nurl__qnan();
}
#endif

double nurl_fast_atof(const char *p, long long len) {
    double v = nurl__float_plain(p, len);
    return v == v ? v : nurl__atof_core(p, len, NULL, NULL);
}

/* Same parser, with the two answers a strict caller needs:
 * out[0] = bytes consumed (0 = there was no number here),
 * out[1] = 1 when the value is out of range (strtod's ERANGE).
 * One out-parameter block rather than two pointers because the NURL
 * caller allocates it once and reads both slots with nurl_peek. */
double nurl_fast_atof_ex(const char *p, long long len, long long *out) {
    long long used = 0;
    int range = 0;
    double v = nurl__atof_core(p, len, &used, &range);
    if (out) { out[0] = used; out[1] = range; }
    return v;
}

/* `float_parse` (std/float.nu), strict, in one pass over a text up to its
 * NUL: 0 when the whole text is a number, with spaces or tabs around it
 * allowed; 1 when it is empty or only spaces and tabs; 2 when anything
 * else is there, or nothing parses as a number, or its value is out of
 * range (overflow to ±inf, or an underflow below the smallest normal:
 * strtod's ERANGE). The value read waits in this thread's slot for
 * `nurl_float_scanned`, which the caller asks next with no code of its own
 * between: no out-pointer, so the NURL side hands C no memory to write,
 * and nothing is read past the NUL (nurl-cert: a foreign function of a
 * text and numbers alone, an `assumed` row of B.summaryTable). */
static __thread double nurl__float_scanned = 0.0;

static long long nurl__float_strict(const char *p, long long n, double *out) {
    long long pre = 0, used = 0;
    int range = 0;
    if (!p) return 1;
    while (pre < n && (p[pre] == ' ' || p[pre] == '\t')) pre++;
    if (pre >= n) return 1;
    *out = nurl__atof_core(p + pre, n - pre, &used, &range);
    if (used <= 0 || range) return 2;
    for (pre += used; pre < n; pre++)
        if (p[pre] != ' ' && p[pre] != '\t') return 2;
    return 0;
}

long long nurl_float_parse_strict(const char *p) {
    double v = 0.0;
    long long st = nurl__float_strict(p, p ? (long long)strlen(p) : 0, &v);
    nurl__float_scanned = st ? 0.0 : v;
    return st;
}

/* The same of the `n` bytes at p: the value, a NaN where there is none; and
 * what `nurl_float_parse_strict` would answer, for who got a NaN (which may
 * be the value). */
static __attribute__((noinline)) double nurl__float_read_any(const char *p, long long n) {
    double v = 0.0;
    return nurl__float_strict(p, n, &v) ? nurl__qnan() : v;
}
double nurl_float_read(const char *p, long long n) {
    double v = nurl__float_plain(p, n);
    return v == v ? v : nurl__float_read_any(p, n);
}
long long nurl_float_read_state(const char *p, long long n) {
    double v = 0.0;
    return nurl__float_strict(p, n, &v);
}

double nurl_float_scanned(void) { return nurl__float_scanned; }

/* First-occurrence offset of needle in hay[0..hlen), or -1 if absent.
 * Empty needle returns 0. Beats glibc memmem on short inputs, whose
 * preprocessing it needs only for a needle that nearly fits everywhere. */
long long nurl_byte_substr(const char *hay, long long hlen,
                           const char *needle, long long nlen) {
    if (nlen <= 0) return 0;
    if (!hay || hlen < nlen || !needle) return -1;
    return nurl__find((const unsigned char*)hay, (nurl_find_size)hlen,
                      (const unsigned char*)needle, (nurl_find_size)nlen);
}

/* Eight bytes as one word, for the byte scans of a target without SSE2:
 * wasm without simd128, AArch64, RISC-V. */
#define NURL_BYTES(b) (0x0101010101010101ull * (unsigned char)(b))

static inline unsigned long long nurl__word8(const char *p) {
    unsigned long long w;
    memcpy(&w, p, 8);
    return w;
}

/* The high bit of every byte of w that is zero, exactly. */
static inline unsigned long long nurl__zero_bytes(unsigned long long w) {
    unsigned long long low7 = NURL_BYTES(0x7f);
    return ~(((w & low7) + low7) | w | low7);
}

/* The same in fewer steps, but a byte above a zero one may be marked as
 * well: enough to find the first. */
static inline unsigned long long nurl__zero_bytes_from_first(unsigned long long w) {
    return (w - NURL_BYTES(1)) & ~w & NURL_BYTES(0x80);
}

/* Count occurrences of `target` in p[0..len). A libc has a vector memchr,
 * or, on wasm, one that reads a byte at a time. */
long long nurl_count_byte(const char *p, long long len, long long target) {
    if (!p || len <= 0) return 0;
    unsigned char t = (unsigned char)target;
    long long n = 0;
    const char *end = p + len;
#if defined(__wasm__)
    for (; end - p >= 8; p += 8) {
        n += __builtin_popcountll(nurl__zero_bytes(nurl__word8(p) ^ NURL_BYTES(t)));
    }
    for (; p < end; p++) n += (unsigned char)*p == t;
#endif
    while (p < end) {
        const void *q = memchr(p, (int)t, (size_t)(end - p));
        if (!q) break;
        n++;
        p = (const char*)q + 1;
    }
    return n;
}

/* Offset of first byte in p[0..len) matching any of b0/b1/b2, else `len`:
 * sixteen bytes a step with SSE2, eight without. Used by CSV cell scanners
 * (delim/'\n'/'\r'); duplicate a byte to scan for fewer targets. */
long long nurl_scan_byte3(const char *p, long long len,
                          long long b0, long long b1, long long b2) {
    if (!p || len <= 0) return 0;
    unsigned char d0 = (unsigned char)b0;
    unsigned char d1 = (unsigned char)b1;
    unsigned char d2 = (unsigned char)b2;
    long long i = 0;
#if defined(__SSE2__)
    __m128i v_0 = _mm_set1_epi8((char)d0);
    __m128i v_1 = _mm_set1_epi8((char)d1);
    __m128i v_2 = _mm_set1_epi8((char)d2);
    while (i + 16 <= len) {
        __m128i chunk = _mm_loadu_si128((const __m128i*)(p + i));
        __m128i m = _mm_or_si128(
            _mm_cmpeq_epi8(chunk, v_0),
            _mm_or_si128(_mm_cmpeq_epi8(chunk, v_1),
                         _mm_cmpeq_epi8(chunk, v_2)));
        int mask = _mm_movemask_epi8(m);
        if (mask) return i + __builtin_ctz(mask);
        i += 16;
    }
#elif __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
    for (; i + 8 <= len; i += 8) {
        unsigned long long w = nurl__word8(p + i);
        unsigned long long m = nurl__zero_bytes_from_first(w ^ NURL_BYTES(d0))
                             | nurl__zero_bytes_from_first(w ^ NURL_BYTES(d1))
                             | nurl__zero_bytes_from_first(w ^ NURL_BYTES(d2));
        if (m) return i + (__builtin_ctzll(m) >> 3);
    }
#endif
    while (i < len) {
        unsigned char c = (unsigned char)p[i];
        if (c == d0 || c == d1 || c == d2) return i;
        i++;
    }
    return len;
}

/* ── §4  File & process ────────────────────────────────────────── */

static int   g_argc = 0;
static char **g_argv = NULL;

/* Called from the generated C main() to stash argv. On Windows it also
 * puts a redirected stdout and stderr in binary mode: a `\n` goes out as
 * one byte instead of the C runtime's text-mode two, so a program's
 * output is the same bytes on every platform — a tool's redirected
 * stdout and its `--out` file agree (nurl-cert's report, AGORA-1012),
 * and nurlc's records need no per-tool mode switch. A console keeps
 * text mode, where `\n` still displays as a new line. The console test
 * is GetConsoleMode (nurl__console_of), not _isatty: the CRT treats
 * character devices such as serial ports as terminals, and a stream
 * redirected to one must still go out byte for byte. The switch fails
 * silently: a program whose stdout is closed must not stop at init.
 * One case stays binary: a console screen-buffer handle opened
 * write-only (GENERIC_WRITE without GENERIC_READ) fails GetConsoleMode,
 * and no API distinguishes it from a serial port without read access —
 * a rare embedding case, documented rather than guessed at (review of
 * #3118). */
#ifdef _WIN32
/* _get_osfhandle (inside nurl__console_of) invokes the invalid-parameter
 * handler on a closed or invalid descriptor, and the CRT's default handler
 * ends the process — so a program whose stdout was closed before nurl_init
 * would stop at startup, which the comment above promises it must not.
 * This no-op lets the call fail through to the INVALID_HANDLE_VALUE check
 * instead. Used only around the two console tests in nurl_init: startup is
 * single-threaded, so swapping the process-global handler there is safe
 * (review of #3118). */
static void __cdecl nurl__invalid_parameter_noop(const wchar_t *expression, const wchar_t *function,
                                                 const wchar_t *file, unsigned int line, uintptr_t pReserved) {
    (void)expression; (void)function; (void)file; (void)line; (void)pReserved;
}
#endif

/* Has all that was printed reached standard output? Flushes it. A write that
 * failed before is known by the stream's mark alone: libc dropped its bytes,
 * and the last flush may have nothing left to fail on. */
long long nurl_stdout_ok(void) {
    NURL_IO_LOCK();
    int ok = fflush(stdout) == 0 && !ferror(stdout);
    NURL_IO_UNLOCK();
    return ok;
}

/* The end of every program that ends by itself: one whose output is not all
 * there says so and does not end with 0. Not when standard output is closed,
 * or a pipe or a socket: there the reader has left, as `prog | head` does. */
static void nurl__stdout_at_exit(void) {
#if defined(__GLIBC__) || defined(__APPLE__) || defined(__FreeBSD__)
    /* (A detached thread may hold the stream for good, asleep in a write.) */
    if (ftrylockfile(stdout) != 0) return;
    int ok = (int)nurl_stdout_ok();
    funlockfile(stdout);
#else
    int ok = (int)nurl_stdout_ok();
#endif
    if (ok) return;
#if !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
    struct stat st;
    if (fstat(1, &st) != 0) return;
#  ifdef _WIN32
    if ((st.st_mode & _S_IFMT) == _S_IFIFO) return;
#  else
    if (S_ISFIFO(st.st_mode) || S_ISSOCK(st.st_mode)) return;
#  endif
#endif
    fputs("nurl: what was printed did not all reach standard output: a write to it failed (is the disk full?)\n", stderr);
    fflush(stderr);
    _exit(1);
}

void nurl_init(int argc, char **argv) {
    g_argc = argc; g_argv = argv;
    /* (Registered before anything of the program's, so it runs after it.) */
    atexit(nurl__stdout_at_exit);
#ifdef _WIN32
    {
        _invalid_parameter_handler old_handler = _set_invalid_parameter_handler(nurl__invalid_parameter_noop);
        if (!nurl__console_of(_fileno(stdout))) { (void)_setmode(_fileno(stdout), _O_BINARY); }
        if (!nurl__console_of(_fileno(stderr))) { (void)_setmode(_fileno(stderr), _O_BINARY); }
        (void)_set_invalid_parameter_handler(old_handler);
    }
#endif
}

/* argv accessors return heap copies — the process-owned argv pointers
 * must never be freed by NURL code's auto-drop. Each copy is a fresh
 * block of nurl_alloc (the empty one too), as formal/B's model of the call
 * allocates (B.nurl_argv_get_refines). */
static const char *nurl__argv_copy(long long i) {
    const char *src = (i < 0 || i >= g_argc) ? "" : g_argv[(int)i];
    size_t n = strlen(src) + 1;
    char *p = (char *)nurl_alloc((long long)n);
    memcpy(p, src, n);
    return p;
}
long long   nurl_argc(void)           { return (long long)g_argc; }
const char* nurl_argv(long long i)    { return nurl__argv_copy(i); }
long long   nurl_argv_count(void)     { return (long long)g_argc; }
const char* nurl_argv_get(long long i){ return nurl__argv_copy(i); }

/* What runs before the program is ended by nurl_exit or by a panic nobody
 * caught (runtime_end.c sets it); NULL: nothing. */
void (*nurl__at_end)(void);

/* (Before exit() and not from it alone: code that runs there and calls this
 * again would leave the rest of itself undone.) */
void nurl_exit(long long code) {
    void (*at_end)(void) = __atomic_load_n(&nurl__at_end, __ATOMIC_ACQUIRE);
    if (at_end) at_end();
    exit((int)code);
}

/* Read a complete stream, preserving every byte. The initial capacity is
 * a file-size hint when available; streams grow geometrically. Look ahead
 * before growing a full buffer so an exact-size regular file needs only
 * one allocation. Short reads and errors never expose uninitialised bytes.
 * The buffer is the runtime's (nurl_alloc / nurl_realloc), as every owned
 * string is: the caller releases it through nurl_free, and the allocation
 * counters see both ends (B.nurl_read_file_refines models it so). */
static char *nurl__read_all(FILE *f, const char *name, size_t cap, size_t *out_len) {
    if (!cap) cap = 4096;
    if (cap == SIZE_MAX) nurl__oom((unsigned long long)cap);
    char *buf = (char*)nurl_alloc((long long)cap + 1);
    size_t len = 0;
    for (;;) {
        len += nurl__fread_retry(buf + len, cap - len, f);
        if (ferror(f)) {
            int error = errno;
            nurl_free(buf);
            fprintf(stderr, "nurlc: cannot read '%s' (I/O error, errno %d)\n", name, error);
            exit(1);
        }
        if (feof(f)) break;
        if (len == cap) {
            unsigned char next;
            if (nurl__fread_retry(&next, 1, f) == 0) {
                if (ferror(f)) {
                    int error = errno;
                    nurl_free(buf);
                    fprintf(stderr, "nurlc: cannot read '%s' (I/O error, errno %d)\n", name, error);
                    exit(1);
                }
                break;
            }
            if (cap > (SIZE_MAX - 1) / 2) nurl__oom((unsigned long long)SIZE_MAX);
            cap *= 2;
            buf = (char*)nurl_realloc(buf, (long long)cap + 1);
            buf[len++] = (char)next;
        }
    }
    buf[len] = '\0';
    *out_len = len;
    return buf;
}

/* Owned source text from stdin, without newline translation or a temporary
 * file. Its logical filename is supplied separately by the compiler caller.
 * `*out_len` is the byte count (the text may hold a NUL before it). */
static char *nurl__read_stdin_n(size_t *out_len) {
#ifdef _WIN32
    {
        /* Typed at a console: its UTF-8, up to the end of input. */
        NURL__IN_BEGIN(con);
        if (con) {
            size_t cap = 4096, len = 0;
            char *buf = (char *)malloc(cap + 1);
            if (!buf) nurl__oom((unsigned long long)cap + 1);
            int c;
            while ((c = nurl__con_getc(con)) != EOF) {
                if (len == cap) {
                    cap *= 2;
                    buf = (char *)realloc(buf, cap + 1);
                    if (!buf) nurl__oom((unsigned long long)cap + 1);
                }
                buf[len++] = (char)c;
            }
            NURL__IN_END(con);
            buf[len] = '\0';
            *out_len = len;
            return buf;
        }
    }
    int old_mode = _setmode(_fileno(stdin), _O_BINARY);
    if (old_mode == -1) {
        fprintf(stderr, "nurlc: cannot read stdin in binary mode\n");
        exit(1);
    }
#endif
    char *buf = nurl__read_all(stdin, "<stdin>", 4096, out_len);
#ifdef _WIN32
    _setmode(_fileno(stdin), old_mode);
#endif
    return buf;
}

const char* nurl_read_stdin(void) {
    size_t len;
    return nurl__read_stdin_n(&len);
}

/* Read entire file into an owned, NUL-terminated string; exit on error.
 * Seekable files keep the single-allocation path; pipes are read to EOF.
 * `*out_len` is the byte count (the text may hold a NUL before it). */
static char *nurl__read_file_n(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "nurlc: cannot open '%s'\n", path);
        exit(1);
    }
    /* Only regular-file sizes are allocation hints. Seeking a directory
     * to END can report LONG_MAX; seekable devices also need stream reads.
     * fstat uses the opened handle and leaves its read position untouched. */
    size_t cap = 0;
    struct stat st;
    if (fstat(fileno(f), &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG && st.st_size > 0) {
        if ((uintmax_t)st.st_size >= SIZE_MAX) nurl__oom((unsigned long long)st.st_size);
        cap = (size_t)st.st_size;
    }
    char *buf = nurl__read_all(f, path, cap, out_len);
    fclose(f);
    return buf;
}

const char* nurl_read_file(const char *path) {
    size_t len;
    return nurl__read_file_n(path, &len);
}

/* A program's source is text read as a C string, so a NUL byte in it would
 * end the file there without a word. It is refused at its line and column,
 * written as the compiler's diagnostics are (`name` is the path the
 * compiler reports the file under). */
static const char *nurl__source_text(char *buf, size_t len, const char *name) {
    const char *nul = (const char *)memchr(buf, 0, len);
    if (!nul) return buf;
    size_t at = (size_t)(nul - buf), line = 1, ls = 0;
    for (size_t k = 0; k < at; k++)
        if (buf[k] == '\n') { line++; ls = k + 1; }
    size_t col = at - ls;
    /* The name as given, a control byte in it shown as `?`: written raw,
     * an escape sequence in a file name would reach the terminal. */
    for (const char *p = name; *p; p++) {
        unsigned char b = (unsigned char)*p;
        fputc(b < 0x20 || b == 0x7F ? '?' : b, stderr);
    }
    fprintf(stderr, ":%llu:%llu: error: a NUL byte (0x00) in the source — "
            "source is text, and nothing after this byte would be read. Remove "
            "it; a string that needs a NUL builds it at run time "
            "(string_push_char s 0).\n",
            (unsigned long long)line, (unsigned long long)(col + 1));
    /* The line up to the NUL, every control byte shown as one space: a
     * tab as the compiler quotes a line, and a carriage return, an escape
     * or a backspace, which on a terminal would move the cursor or start
     * a sequence. The caret stands under the NUL after one space per
     * character shown, a UTF-8 sequence one (its continuation bytes,
     * 10xxxxxx, add none), while the column reported counts bytes. */
    size_t cells = 0;
    for (size_t k = ls; k < at; k++) {
        unsigned char b = (unsigned char)buf[k];
        fputc(b < 0x20 || b == 0x7F ? ' ' : b, stderr);
        if ((b & 0xC0) != 0x80) cells++;
    }
    fprintf(stderr, "\n%*s^\n", (int)cells, "");
    exit(1);
}

/* A program's source text, read whole: the file at `path`, or stdin read
 * under the name `name` (stdlib/std/source.nu). */
const char* nurl_read_source(const char *path) {
    size_t len;
    char *buf = nurl__read_file_n(path, &len);
    return nurl__source_text(buf, len, path);
}

const char* nurl_read_source_stdin(const char *name) {
    size_t len;
    char *buf = nurl__read_stdin_n(&len);
    return nurl__source_text(buf, len, name);
}

#if defined(__unix__) || defined(__APPLE__)
#  include <sys/mman.h>
#  include <fcntl.h>
#  include <unistd.h>
#  include <sys/ioctl.h>
/* The user database and the timestamp setter, for nurl_user_name /
 * nurl_group_name / nurl_utimes_set below. The freestanding target has
 * neither a passwd file nor a utimensat: unikernel/nolibc/misc.c answers
 * both, saying "no such user" and ENOSYS out loud rather than letting
 * the link fail. */
#  include <pwd.h>
#  include <grp.h>
#  include <sys/time.h>
#  include <sys/utsname.h>
#  include <sys/statvfs.h>
#endif
#ifdef _WIN32
#  include <sys/utime.h>
#endif

/* Classify entry at `path` WITHOUT following a final symlink (lstat).
 * Return: 0 missing / 1 file / 2 dir / 3 symlink / 4 other. lstat (not
 * stat) is required so dir_remove_all unlinks links instead of
 * recursing through them. On Windows a junction is a link like a symbolic
 * one (nurl__open_link). */
#ifndef S_ISDIR
#  define S_ISDIR(m) (((m) & S_IFMT) == S_IFDIR)
#endif
#ifndef S_ISREG
#  define S_ISREG(m) (((m) & S_IFMT) == S_IFREG)
#endif

#ifdef _WIN32
/* The link at `path` itself, opened: a symbolic link, a junction or another
 * reparse point that stands for a name elsewhere (the tag's surrogate bit,
 * IsReparseTagNameSurrogate). INVALID_HANDLE_VALUE when `path` is no link;
 * a file kept in the cloud has a reparse point too and is a file. */
static HANDLE nurl__open_link(const char *path) {
    HANDLE h = CreateFileA(path, FILE_READ_ATTRIBUTES,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING,
                           FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE) return h;
    FILE_ATTRIBUTE_TAG_INFO t;
    if (GetFileInformationByHandleEx(h, FileAttributeTagInfo, &t, sizeof t) &&
        (t.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) && (t.ReparseTag & 0x20000000UL))
        return h;
    CloseHandle(h);
    return INVALID_HANDLE_VALUE;
}
#endif

long long nurl_path_type(const char *path) {
    if (!path) return 0;
    struct stat st;
#ifdef _WIN32
    HANDLE link = nurl__open_link(path);
    if (link != INVALID_HANDLE_VALUE) { CloseHandle(link); return 3; }
    if (stat(path, &st) != 0) return 0;
#else
    if (lstat(path, &st) != 0) return 0;
    if (S_ISLNK(st.st_mode)) return 3;
#endif
    if (S_ISDIR(st.st_mode)) return 2;
    if (S_ISREG(st.st_mode)) return 1;
    return 4;
}

/* Same classification, following symlinks — stat(2) rather than lstat(2),
 * so a link to a directory answers 2 and the caller can descend it. Never
 * returns 3: stat resolves the link, and a dangling one is 0.
 *
 * The lstat spelling above is deliberate and must stay: dir_remove_all
 * classifies with it precisely so an `rm -rf` can never follow a link out
 * of the tree it was handed. But glob(3) has the opposite rule — an
 * intermediate path component follows links — and using the unlinked
 * answer there makes a symlinked directory undescendable.
 *
 * That was invisible on Linux and total on macOS, because /tmp there is a
 * symlink to private/tmp: the fs_glob corpus test rooted its tree under
 * /tmp, so the FIRST segment of every absolute pattern classified as 3,
 * failed the `== 2` descend test, and emptied the frontier. All nine
 * patterns returned zero matches, including the literal one with no
 * metacharacter in it. */
long long nurl_path_type_follow(const char *path) {
    struct stat st;
    if (!path) return 0;
    if (stat(path, &st) != 0) return 0;
    if (S_ISDIR(st.st_mode)) return 2;
    if (S_ISREG(st.st_mode)) return 1;
    return 4;
}

/* ── stat(2), as a fixed-layout answer ──────────────────────────────
 *
 * `struct stat` is the least portable struct in POSIX: the field order,
 * the widths and the timestamp spelling differ per platform, and on
 * Windows it is a different struct under a different name. Reading it
 * from NURL through `nurl_native_sizeof`/offset arithmetic would bake a
 * per-platform offset table into the stdlib, which is exactly the kind
 * of thing that compiles everywhere and is wrong somewhere.
 *
 * So the runtime does the reading, and hands back ONE layout the whole
 * toolchain agrees on: sixteen int64 slots, documented here and mirrored
 * by `FileStat` in stdlib/std/fs.nu.
 *
 *    0  mode        11  blksize
 *    1  size        12  atime (seconds)
 *    2  mtime       13  atime nanoseconds
 *    3  mtime ns    14  ctime (seconds)
 *    4  uid         15  ctime nanoseconds
 *    5  gid
 *    6  nlink
 *    7  ino
 *    8  dev
 *    9  rdev
 *   10  blocks (512-byte units)
 *
 * A field the platform does not have reads 0 — never a fabricated value.
 * Returns 0 on success and -1 with errno set on failure, the same
 * contract stat(2) itself has.
 *
 * `mode` carries the raw st_mode: the permission bits AND the file-type
 * bits. The type bits are NOT portable constants either, so the classify
 * helpers below answer the question rather than exporting S_IFMT. */
#define NURL_STAT_SLOTS 16

#ifndef _WIN32
static void nurl__stat_fill(const struct stat *st, long long *out) {
    int i;
    for (i = 0; i < NURL_STAT_SLOTS; i++) out[i] = 0;
    out[0]  = (long long)st->st_mode;
    out[1]  = (long long)st->st_size;
    out[2]  = (long long)st->st_mtime;
    out[4]  = (long long)st->st_uid;
    out[5]  = (long long)st->st_gid;
    out[6]  = (long long)st->st_nlink;
    out[7]  = (long long)st->st_ino;
    out[8]  = (long long)st->st_dev;
    out[9]  = (long long)st->st_rdev;
    out[10] = (long long)st->st_blocks;
    out[11] = (long long)st->st_blksize;
    out[12] = (long long)st->st_atime;
    out[14] = (long long)st->st_ctime;
#if defined(__linux__) || defined(__unix__)
#  if defined(st_mtime) || defined(__USE_XOPEN2K8) || defined(_BSD_SOURCE) || defined(__linux__)
    out[3]  = (long long)st->st_mtim.tv_nsec;
    out[13] = (long long)st->st_atim.tv_nsec;
    out[15] = (long long)st->st_ctim.tv_nsec;
#  endif
#elif defined(__APPLE__)
    out[3]  = (long long)st->st_mtimespec.tv_nsec;
    out[13] = (long long)st->st_atimespec.tv_nsec;
    out[15] = (long long)st->st_ctimespec.tv_nsec;
#endif
}

#else
static int nurl__fs_windows_error(DWORD error);

/* A FILETIME (100 ns since 1601) as seconds and nanoseconds since 1970. */
static void nurl__stat_time(FILETIME t, long long *s, long long *ns) {
    const unsigned long long epoch = 116444736000000000ULL;
    unsigned long long v = ((unsigned long long)t.dwHighDateTime << 32) | t.dwLowDateTime;
    *s = v >= epoch ? (long long)((v - epoch) / 10000000) : 0;
    *ns = v >= epoch ? (long long)((v - epoch) % 10000000) * 100 : 0;
}

/* Windows: every field from ONE open handle, so the record is of one file
 * whatever its path names a moment before or after. The C runtime's own
 * stat is not asked: its plain struct has 32 bits of the size, it knows no
 * file index (st_ino 0) and calls the drive number st_dev — `ino` and `dev`
 * are the file's index and its volume here, which tell one file from
 * another. `ctime` is the creation time, as in the C runtime. `path`, when
 * there is one, tells a program by its extension (the execute bits). On a
 * failure -1 with errno, and `out` is as it was. */
static int nurl__stat_handle(HANDLE h, const char *path, long long *out) {
    BY_HANDLE_FILE_INFORMATION f;
    long long mode;
    int i;
    SetLastError(NO_ERROR);
    DWORD type = GetFileType(h) & ~(DWORD)FILE_TYPE_REMOTE;
    if (type == FILE_TYPE_CHAR || type == FILE_TYPE_PIPE) {
        DWORD waiting = 0;
        if (type == FILE_TYPE_PIPE && !PeekNamedPipe(h, NULL, 0, NULL, &waiting, NULL)) waiting = 0;
        for (i = 0; i < NURL_STAT_SLOTS; i++) out[i] = 0;
        out[0] = type == FILE_TYPE_CHAR ? _S_IFCHR : _S_IFIFO;
        out[1] = (long long)waiting;
        out[6] = 1;
        return 0;
    }
    if (type != FILE_TYPE_DISK) {
        DWORD e = GetLastError();
        if (e == NO_ERROR || e == ERROR_INVALID_HANDLE) { errno = EBADF; return -1; }
        return nurl__fs_windows_error(e);
    }
    if (!GetFileInformationByHandle(h, &f)) return nurl__fs_windows_error(GetLastError());
    mode = (f.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ? _S_IFDIR | _S_IEXEC : _S_IFREG;
    mode |= (f.dwFileAttributes & FILE_ATTRIBUTE_READONLY) ? _S_IREAD : _S_IREAD | _S_IWRITE;
    if (path) {
        size_t n = strlen(path);
        const char *x = n > 4 ? path + n - 4 : "";
        if (!_stricmp(x, ".exe") || !_stricmp(x, ".com") || !_stricmp(x, ".bat") || !_stricmp(x, ".cmd"))
            mode |= _S_IEXEC;
    }
    mode |= (mode & 0700) >> 3 | (mode & 0700) >> 6;
    for (i = 0; i < NURL_STAT_SLOTS; i++) out[i] = 0;
    out[0] = mode;
    out[1] = (long long)(((unsigned long long)f.nFileSizeHigh << 32) | f.nFileSizeLow);
    nurl__stat_time(f.ftLastWriteTime, &out[2], &out[3]);
    out[6] = (long long)f.nNumberOfLinks;
    out[7] = (long long)(((unsigned long long)f.nFileIndexHigh << 32) | f.nFileIndexLow);
    out[8] = (long long)f.dwVolumeSerialNumber;
    nurl__stat_time(f.ftLastAccessTime, &out[12], &out[13]);
    nurl__stat_time(f.ftCreationTime, &out[14], &out[15]);
    return 0;
}

static int nurl__stat_named(const char *path, long long *out) {
    int r;
    HANDLE h = CreateFileA(path, FILE_READ_ATTRIBUTES,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE) return nurl__fs_windows_error(GetLastError());
    r = nurl__stat_handle(h, path, out);
    CloseHandle(h);
    return r;
}
#endif

long long nurl_stat_into(const char *path, long long *out) {
    if (!path || !out) return -1;
#ifdef _WIN32
    return nurl__stat_named(path, out);
#else
    struct stat st;
    if (stat(path, &st) != 0) return -1;
    nurl__stat_fill(&st, out);
    return 0;
#endif
}

/* The link itself, never what it points at. */
long long nurl_lstat_into(const char *path, long long *out) {
    if (!path || !out) return -1;
#ifdef _WIN32
    HANDLE link = nurl__open_link(path);
    if (link != INVALID_HANDLE_VALUE) {
        int r = nurl__stat_handle(link, path, out);
        CloseHandle(link);
        if (r == 0) out[0] = 0120777; /* S_IFLNK, and a link's own bits */
        return r;
    }
    return nurl__stat_named(path, out);
#else
    struct stat st;
    if (lstat(path, &st) != 0) return -1;
    nurl__stat_fill(&st, out);
    return 0;
#endif
}

long long nurl_fstat_into(long long fd, long long *out) {
    if (!out) return -1;
#ifdef _WIN32
    return nurl__stat_handle((HANDLE)_get_osfhandle((int)fd), NULL, out);
#else
    struct stat st;
    if (fstat((int)fd, &st) != 0) return -1;
    nurl__stat_fill(&st, out);
    return 0;
#endif
}

/* Classify a raw st_mode. The S_IF* constants are not values NURL can
 * portably name, so the question is asked here instead of the bits being
 * exported: 1 file / 2 dir / 3 symlink / 4 chardev / 5 blockdev /
 * 6 fifo / 7 socket / 0 unknown. */
long long nurl_stat_kind(long long mode) {
    unsigned m = (unsigned)mode;
    if (S_ISREG(m))  return 1;
    if (S_ISDIR(m))  return 2;
#ifdef S_ISLNK
    if (S_ISLNK(m))  return 3;
#elif defined(_WIN32)
    /* No S_IFLNK in the Windows headers: nurl_lstat_into's mode of a link. */
    if ((m & 0170000) == 0120000) return 3;
#endif
#ifdef S_ISCHR
    if (S_ISCHR(m))  return 4;
#endif
#ifdef S_ISBLK
    if (S_ISBLK(m))  return 5;
#endif
#ifdef S_ISFIFO
    if (S_ISFIFO(m)) return 6;
#endif
#ifdef S_ISSOCK
    if (S_ISSOCK(m)) return 7;
#endif
    return 0;
}

/* Set a file's access + modification times. Nanoseconds are honoured
 * where the platform has utimensat(2) and rounded to microseconds where
 * only utimes(2) exists. `follow` = 0 acts on a symlink itself.
 * Returns 0 / -1 with errno, like the syscall. */
long long nurl_utimes_set(const char *path, long long atime, long long ansec,
                          long long mtime, long long mnsec, long long follow) {
    if (!path) return -1;
#if defined(__linux__) || (defined(__unix__) && defined(AT_FDCWD))
    {
        struct timespec ts[2];
        ts[0].tv_sec = (time_t)atime; ts[0].tv_nsec = (long)ansec;
        ts[1].tv_sec = (time_t)mtime; ts[1].tv_nsec = (long)mnsec;
        return utimensat(AT_FDCWD, path, ts, follow ? 0 : AT_SYMLINK_NOFOLLOW) == 0 ? 0 : -1;
    }
#elif defined(_WIN32)
    {
        struct _utimbuf tb;
        tb.actime  = (time_t)atime;
        tb.modtime = (time_t)mtime;
        (void)ansec; (void)mnsec; (void)follow;
        return _utime(path, &tb) == 0 ? 0 : -1;
    }
#else
    (void)atime; (void)ansec; (void)mtime; (void)mnsec; (void)follow;
    errno = ENOSYS;
    return -1;
#endif
}

/* The name behind a uid / gid, or NULL when the platform has no user
 * database (Windows, the unikernel) or the id is unknown. The caller
 * owns the returned string. `ls -l` is the reason this exists: printing
 * a bare number where every other `ls` prints a name is a difference
 * people notice immediately. */
char *nurl_user_name(long long uid) {
#if defined(__unix__) || defined(__APPLE__)
    struct passwd *pw = getpwuid((uid_t)uid);
    if (pw && pw->pw_name) return strdup(pw->pw_name);
#else
    (void)uid;
#endif
    return NULL;
}

/* The calling process's ids, for whoami / id / groups: kind 0 uid, 1 euid,
 * 2 gid, 3 egid. 0 (root's) where there is no such notion (Windows, the
 * unikernel), which is what those report. */
long long nurl_self_id(long long kind) {
#if defined(__unix__) || defined(__APPLE__)
    switch (kind) {
    case 0: return (long long)getuid();
    case 1: return (long long)geteuid();
    case 2: return (long long)getgid();
    case 3: return (long long)getegid();
    }
#else
    (void)kind;
#endif
    return 0;
}

/* The supplementary group ids into `out` (room for `cap` int64s); returns
 * how many there are — more than `cap` when `out` was too small, -1 on
 * failure, 0 where there are none to report. */
long long nurl_self_groups(long long *out, long long cap) {
#if defined(__unix__) || defined(__APPLE__)
    int n = getgroups(0, NULL);
    if (n < 0) return -1;
    if (n == 0) return 0;
    gid_t *tmp = (gid_t *)malloc(sizeof(gid_t) * (size_t)n);
    if (!tmp) return -1;
    int got = getgroups(n, tmp);
    if (got < 0) { free(tmp); return -1; }
    for (int k = 0; k < got && k < cap; k++) out[k] = (long long)tmp[k];
    free(tmp);
    return (long long)got;
#else
    (void)out; (void)cap;
    return 0;
#endif
}

/* Every live process's command line that this process may read, one per
 * line ('\n' inside a command line becomes a blank), as a heap string the
 * caller frees; NULL where the platform does not say (stdlib/std/
 * process.nu's proc_command_lines). Linux: /proc/<pid>/cmdline, its
 * argument NULs read as blanks. Windows: a Toolhelp32 snapshot of the
 * processes, each one's command line from NtQueryInformationProcess
 * (ProcessCommandLineInformation, Windows 8.1+), which needs only
 * PROCESS_QUERY_LIMITED_INFORMATION. That is the text another local user
 * sees, read in milliseconds where a PowerShell/WMI query took seconds
 * (Agora #508). */
static void nurl__cmdlines_push(char **buf, size_t *len, size_t *cap,
                                const char *s, size_t n) {
    if (!*buf) return;
    if (*len + n + 2 > *cap) {
        size_t nc = (*cap ? *cap : 4096);
        while (*len + n + 2 > nc) nc *= 2;
        char *nb = (char *)realloc(*buf, nc);
        if (!nb) { free(*buf); *buf = NULL; return; }
        *buf = nb; *cap = nc;
    }
    for (size_t k = 0; k < n; k++)
        (*buf)[(*len)++] = (s[k] == '\n' || s[k] == '\r' || s[k] == 0) ? ' ' : s[k];
    (*buf)[(*len)++] = '\n';
    (*buf)[*len] = 0;
}
#if defined(__linux__) && !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
#  include <dirent.h>
#endif
#if defined(_WIN32)
#  include <tlhelp32.h>
typedef LONG (NTAPI *nurl__ntqip_fn)(HANDLE, ULONG, PVOID, ULONG, PULONG);
/* winternl.h's UNICODE_STRING, which windows.h does not bring in. */
typedef struct { USHORT Length; USHORT MaximumLength; PWSTR Buffer; } nurl__ustr;
#endif
char *nurl_proc_cmdlines(void) {
    size_t len = 0, cap = 4096;
    char *buf = (char *)malloc(cap);
    if (!buf) return NULL;
    buf[0] = 0;
#if defined(_WIN32)
    static nurl__ntqip_fn ntqip = NULL;
    if (!ntqip) {
        HMODULE nt = GetModuleHandleW(L"ntdll.dll");
        if (nt) ntqip = (nurl__ntqip_fn)(void (*)(void))
                        GetProcAddress(nt, "NtQueryInformationProcess");
    }
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (!ntqip || snap == INVALID_HANDLE_VALUE) { free(buf); return NULL; }
    PROCESSENTRY32W pe;
    pe.dwSize = sizeof pe;
    ULONG room = 0;
    unsigned char *info = NULL;
    for (BOOL more = Process32FirstW(snap, &pe); more && buf; more = Process32NextW(snap, &pe)) {
        HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pe.th32ProcessID);
        if (!h) continue;
        /* ProcessCommandLineInformation (60): a UNICODE_STRING whose
         * buffer follows it in the same block. */
        ULONG need = 0;
        LONG st = ntqip(h, 60, info, room, &need);
        if (st == (LONG)0xC0000004L || st == (LONG)0x80000005L || st == (LONG)0xC0000023L) {
            unsigned char *ni = (unsigned char *)realloc(info, need);
            if (ni) { info = ni; room = need; st = ntqip(h, 60, info, room, &need); }
        }
        CloseHandle(h);
        if (st < 0 || !info) continue;
        nurl__ustr *us = (nurl__ustr *)info;
        int wn = (int)(us->Length / sizeof(WCHAR));
        if (wn <= 0 || !us->Buffer) continue;
        int un = WideCharToMultiByte(CP_UTF8, 0, us->Buffer, wn, NULL, 0, NULL, NULL);
        if (un <= 0) continue;
        char *u = (char *)malloc((size_t)un);
        if (!u) continue;
        WideCharToMultiByte(CP_UTF8, 0, us->Buffer, wn, u, un, NULL, NULL);
        nurl__cmdlines_push(&buf, &len, &cap, u, (size_t)un);
        free(u);
    }
    free(info);
    CloseHandle(snap);
    return buf;
#elif defined(__linux__) && !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
    DIR *d = opendir("/proc");
    if (!d) { free(buf); return NULL; }
    char path[64];
    char *line = (char *)malloc(65536);
    if (!line) { closedir(d); free(buf); return NULL; }
    for (struct dirent *de = readdir(d); de && buf; de = readdir(d)) {
        const char *nm = de->d_name;
        int digits = nm[0] != 0;
        for (const char *p = nm; *p; p++) if (*p < '0' || *p > '9') { digits = 0; break; }
        if (!digits || strlen(nm) > 20) continue;
        size_t nl = strlen(nm);
        memcpy(path, "/proc/", 6);
        memcpy(path + 6, nm, nl);
        memcpy(path + 6 + nl, "/cmdline", 9);
        int fd = open(path, O_RDONLY);  /* raw: /proc does not sleep */
        if (fd < 0) continue;
        size_t got = 0;
        for (;;) {
            long long r = (long long)read(fd, line + got, 65536 - got);  /* raw: /proc */
            if (r <= 0) break;
            got += (size_t)r;
            if (got == 65536) break;
        }
        close(fd);
        while (got > 0 && line[got - 1] == 0) got--;   /* the last argument's NUL */
        if (got > 0) nurl__cmdlines_push(&buf, &len, &cap, line, got);
    }
    free(line);
    closedir(d);
    return buf;
#else
    free(buf);
    return NULL;
#endif
}

/* A hard link: 0 or -1 with errno, as link(2). Windows: CreateHardLinkA. */
int nurl_hard_link(const char *target, const char *linkpath) {
    if (!target || !linkpath) { errno = EINVAL; return -1; }
#ifdef _WIN32
    if (CreateHardLinkA(linkpath, target, NULL)) return 0;
    DWORD e = GetLastError();
    if      (e == ERROR_ALREADY_EXISTS)  errno = EEXIST;
    else if (e == ERROR_ACCESS_DENIED)   errno = EACCES;
    else if (e == ERROR_PATH_NOT_FOUND ||
             e == ERROR_FILE_NOT_FOUND)  errno = ENOENT;
    else                                  errno = EIO;
    return -1;
#else
    return link(target, linkpath);
#endif
}

char *nurl_group_name(long long gid) {
#if defined(__unix__) || defined(__APPLE__)
    struct group *gr = getgrgid((gid_t)gid);
    if (gr && gr->gr_name) return strdup(gr->gr_name);
#else
    (void)gid;
#endif
    return NULL;
}

/* ── filesystem statistics ──────────────────────────────────────────
 *
 * `df`'s question — how big is the filesystem holding this path, and how
 * much of it is free — through statvfs(3), whose struct is POSIX but
 * whose field ORDER is not something NURL can rely on. Same treatment as
 * stat: the runtime reads it and hands back a fixed slot layout.
 *
 *   0 bsize     3 bfree     6 ffree      9 namemax
 *   1 frsize    4 bavail    7 favail
 *   2 blocks    5 files     8 flag
 *
 * Returns 0 / -1 with errno. A platform with no statvfs (Windows, the
 * freestanding target) answers -1 rather than zeroes, so `df` reports
 * "not supported" instead of an empty disk. */
long long nurl_statfs_into(const char *path, long long *out) {
#if defined(__unix__) || defined(__APPLE__)
    struct statvfs vfs;
    int i;
    if (!path || !out) return -1;
    if (statvfs(path, &vfs) != 0) return -1;
    for (i = 0; i < 10; i++) out[i] = 0;
    out[0] = (long long)vfs.f_bsize;
    out[1] = (long long)vfs.f_frsize;
    out[2] = (long long)vfs.f_blocks;
    out[3] = (long long)vfs.f_bfree;
    out[4] = (long long)vfs.f_bavail;
    out[5] = (long long)vfs.f_files;
    out[6] = (long long)vfs.f_ffree;
    out[7] = (long long)vfs.f_favail;
    out[8] = (long long)vfs.f_flag;
    out[9] = (long long)vfs.f_namemax;
    return 0;
#else
    (void)path; (void)out;
    errno = ENOSYS;
    return -1;
#endif
}

/* ── the machine, and the environment it handed us ──────────────────
 *
 * Three things every `env` / `uname` / `nproc` needs and NURL cannot
 * spell portably: the environment VECTOR (a variable, not a function,
 * and named `_environ` on Windows), utsname (a struct whose field width
 * is a per-kernel constant), and the processor count (a sysconf key on
 * POSIX, a struct field on Windows).
 *
 * Each answers with a heap copy the caller frees, or NULL / 0 when the
 * platform genuinely cannot say — never an invented value. */
#if defined(_WIN32)
extern char **_environ;
#  define NURL_ENVIRON _environ
#elif defined(__APPLE__)
#  include <crt_externs.h>
#  define NURL_ENVIRON (*_NSGetEnviron())
#else
extern char **environ;
#  define NURL_ENVIRON environ
#endif

long long nurl_env_count(void) {
    char **e = NURL_ENVIRON;
    long long n = 0;
    if (!e) return 0;
    while (e[n]) n++;
    return n;
}

/* Borrowed `NAME=value` at index `i`, or NULL past the end. Borrowed
 * because the vector is live for the process's whole life and a copy at
 * every step would make listing the environment allocate once per
 * entry for nothing. */
const char *nurl_env_at(long long i) {
    char **e = NURL_ENVIRON;
    long long n = 0;
    if (!e || i < 0) return NULL;
    while (e[n]) n++;
    if (i >= n) return NULL;
    return e[i];
}

/* One field of utsname, as a heap copy the caller frees:
 * 0 sysname, 1 nodename, 2 release, 3 version, 4 machine.
 * NULL where the platform has no answer. */
char *nurl_uname_field(long long which) {
#if defined(__unix__) || defined(__APPLE__)
    struct utsname u;
    const char *p = NULL;
    if (uname(&u) != 0) return NULL;
    switch (which) {
        case 0: p = u.sysname;  break;
        case 1: p = u.nodename; break;
        case 2: p = u.release;  break;
        case 3: p = u.version;  break;
        case 4: p = u.machine;  break;
        default: return NULL;
    }
    return p ? strdup(p) : NULL;
#else
    (void)which;
    return NULL;
#endif
}

/* ── local time ─────────────────────────────────────────────────────
 *
 * stdlib/std/time.nu does its own calendar arithmetic and is therefore
 * pure and deterministic — but the offset between UTC and the machine's
 * local time is not arithmetic, it is a database ($TZ, /etc/localtime)
 * that changes twice a year per zone. Reimplementing tzdata in NURL
 * would be a large, quietly-wrong thing to own; asking the platform for
 * the offset at one instant is exact and costs a call.
 *
 * Returns seconds EAST of UTC at `secs` (so CET is 3600, CEST 7200,
 * and a machine with no zone database answers 0 — which is UTC, the
 * truthful answer for a unikernel rather than a guess). */
long long nurl_tz_offset(long long secs) {
#if defined(_WIN32)
    /* Win32, not the CRT. `_get_timezone` was the obvious call and it is
     * wrong twice over: it is a UCRT export, so a mingw-w64 toolchain
     * targeting the older msvcrt.dll cannot link the whole runtime object
     * ("undefined reference to `__imp__get_timezone'"), which took every
     * Windows cross build down regardless of what the program did; and it
     * reports the zone's STANDARD bias, ignoring `secs`, so it answered
     * 3600 for a Helsinki summer instant where the Unix path answers 7200.
     *
     * Converting the instant to a SYSTEMTIME, asking Windows for the local
     * wall clock at THAT instant, and taking the difference is DST-aware
     * per-instant like `tm_gmtoff`, and lives entirely in kernel32 — which
     * every Windows toolchain links. */
    {
        /* 100-ns ticks between 1601-01-01 and 1970-01-01. */
        const long long EPOCH_DELTA = 116444736000000000LL;
        long long ticks = secs * 10000000LL + EPOCH_DELTA;
        FILETIME    ftu, ftl;
        SYSTEMTIME  stu, stl;
        ULARGE_INTEGER u;
        if (ticks < 0) return 0;            /* before 1601: no zone answer */
        u.QuadPart = (unsigned long long)ticks;
        ftu.dwLowDateTime  = u.LowPart;
        ftu.dwHighDateTime = u.HighPart;
        if (!FileTimeToSystemTime(&ftu, &stu)) return 0;
        if (!SystemTimeToTzSpecificLocalTime(NULL, &stu, &stl)) return 0;
        if (!SystemTimeToFileTime(&stl, &ftl)) return 0;
        u.LowPart  = ftl.dwLowDateTime;
        u.HighPart = ftl.dwHighDateTime;
        return ((long long)u.QuadPart - ticks) / 10000000LL;
    }
#elif defined(__unix__) || defined(__APPLE__)
    {
        time_t t = (time_t)secs;
        struct tm lt;
        if (!localtime_r(&t, &lt)) return 0;
#  if defined(__USE_MISC) || defined(__APPLE__) || defined(BSD) || defined(__linux__)
        return (long long)lt.tm_gmtoff;
#  else
        return 0;
#  endif
    }
#else
    (void)secs;
    return 0;
#endif
}

/* The zone's abbreviation at `secs` (`CET`, `EEST`, `UTC`), as a heap
 * copy the caller frees, or NULL where there is no zone database. */
char *nurl_tz_name(long long secs) {
#if defined(__unix__) || defined(__APPLE__)
    {
        time_t t = (time_t)secs;
        struct tm lt;
        if (!localtime_r(&t, &lt)) return NULL;
#  if defined(__USE_MISC) || defined(__APPLE__) || defined(BSD) || defined(__linux__)
        return lt.tm_zone ? strdup(lt.tm_zone) : NULL;
#  else
        return NULL;
#  endif
    }
#else
    (void)secs;
    return NULL;
#endif
}

/* This process's number (std/sysinfo.nu: sys_pid). */
long long nurl_pid(void) {
#if defined(_WIN32)
    return (long long)GetCurrentProcessId();
#elif defined(__wasi__)
    return 1;
#else
    return (long long)getpid();
#endif
}

long long nurl_cpu_count(void) {
#if defined(_SC_NPROCESSORS_ONLN)
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    return n > 0 ? (long long)n : 1;
#elif defined(_WIN32)
    SYSTEM_INFO si;
    GetSystemInfo(&si);
    return si.dwNumberOfProcessors > 0 ? (long long)si.dwNumberOfProcessors : 1;
#else
    return 1;
#endif
}

/* The operating system this program was compiled for (stdlib/std/
 * sysinfo.nu's SYS_OS_*): 1 Linux, 2 macOS, 3 Windows, 4 FreeBSD,
 * 5 wasm, 6 a freestanding guest (the unikernel), 0 anything else.
 * A link-time constant: a caller that builds a host command line or
 * picks a file suffix asks this, not $OS. */
long long nurl_host_os(void) {
#if defined(__wasm__) || defined(__wasi__)
    return 5;
#elif defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0
    return 6;
#elif defined(_WIN32)
    return 3;
#elif defined(__APPLE__)
    return 2;
#elif defined(__FreeBSD__)
    return 4;
#elif defined(__linux__)
    return 1;
#else
    return 0;
#endif
}

#if defined(__linux__) && !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
/* A small file read whole (cut at n - 1 bytes) into buf, ended with a NUL;
 * its length, -1 when it cannot be opened. open/read only: every Linux
 * runtime this file is linked into supplies them. */
static long long nurl__read_small(const char *path, char *buf, size_t n) {
    int fd = open(path, O_RDONLY);  /* raw: /proc, /sys */
    if (fd < 0) return -1;
    size_t got = 0;
    while (got < n - 1) {
        long long r = (long long)read(fd, buf + got, n - 1 - got);  /* raw: /proc, /sys */
        if (r <= 0) break;
        got += (size_t)r;
    }
    close(fd);
    buf[got] = 0;
    return (long long)got;
}

/* The decimal at p past blanks; -1 when there is none ("max") or it does
 * not fit ("no limit" in cgroup v1 is close to 2^63). */
static long long nurl__dec_at(const char *p) {
    while (*p == ' ' || *p == '\t') p++;
    if (*p < '0' || *p > '9') return -1;
    long long v = 0;
    while (*p >= '0' && *p <= '9') {
        if (v > (0x7fffffffffffffffLL - 9) / 10) return -1;
        v = v * 10 + (*p++ - '0');
    }
    return v;
}

/* The decimal after `key` at the start of a line of buf, -1 without one. */
static long long nurl__line_dec(const char *buf, const char *key) {
    size_t kl = strlen(key);
    for (const char *p = buf; *p; ) {
        if (strncmp(p, key, kl) == 0) return nurl__dec_at(p + kl);
        while (*p && *p != '\n') p++;
        if (*p) p++;
    }
    return -1;
}

/* The path (n bytes long) of the line of /proc/self/cgroup, "<id>:<list>:
 * <path>", whose comma-separated list has the controller `name`; v2's one
 * line has an empty list. NULL without such a line. */
static const char *nurl__cgroup_path(const char *cg, const char *name, size_t *n) {
    size_t nl = strlen(name);
    for (const char *p = cg; *p; ) {
        while (*p && *p != ':' && *p != '\n') p++;
        int has = 0;
        while (*p == ':' || *p == ',') {
            const char *w = ++p;
            while (*p && *p != ':' && *p != ',' && *p != '\n') p++;
            if ((size_t)(p - w) == nl && strncmp(w, name, nl) == 0) has = 1;
            if (*p == ':') { p++; break; }
        }
        const char *at = p;
        while (*p && *p != '\n') p++;
        if (has) { *n = (size_t)(p - at); return at; }
        if (*p) p++;
    }
    return NULL;
}

/* Is `name` in the comma-separated `list`? */
static int nurl__list_has(const char *list, const char *name) {
    size_t nl = strlen(name);
    for (const char *p = list; *p; ) {
        const char *w = p;
        while (*p && *p != ',') p++;
        if ((size_t)(p - w) == nl && strncmp(w, name, nl) == 0) return 1;
        if (*p) p++;
    }
    return 0;
}

/* A field of mountinfo as the path it stands for: a blank, a tab, a newline
 * and a backslash are written \ooo there. */
static void nurl__mount_unescape(char *f) {
    char *o = f;
    for (char *p = f; *p; ) {
        if (p[0] == '\\' && p[1] >= '0' && p[1] <= '3' && p[2] >= '0' && p[2] <= '7' && p[3] >= '0' && p[3] <= '7') {
            *o++ = (char)(((p[1] - '0') << 6) | ((p[2] - '0') << 3) | (p[3] - '0'));
            p += 4;
        } else {
            *o++ = *p++;
        }
    }
    *o = 0;
}

/* One line of mountinfo, "<id> <parent> <dev> <root> <mount point>
 * <options> [<tag> …] - <type> <source> <super options>", cut in place:
 * is it where the memory controller is (v1), or the one hierarchy of v2? */
static int nurl__cgroup_mount_line(char *p, int v2, char **root, char **mnt) {
    char *f[6], *type, *opts;
    for (int i = 0; i < 6; i++) {
        f[i] = p;
        if (!(p = strchr(p, ' '))) return 0;
        *p++ = 0;
    }
    while (strncmp(p, "- ", 2) != 0) {
        if (!(p = strchr(p, ' '))) return 0;
        p++;
    }
    type = p + 2;
    if (!(p = strchr(type, ' '))) return 0;
    *p++ = 0;
    if (!(opts = strchr(p, ' '))) return 0;
    if (strcmp(type, v2 ? "cgroup2" : "cgroup") != 0) return 0;
    if (!v2 && !nurl__list_has(opts + 1, "memory")) return 0;
    nurl__mount_unescape(f[3]);
    nurl__mount_unescape(f[4]);
    *root = f[3];
    *mnt = f[4];
    return 1;
}

/* Where to look for the limits on the cgroup `at` (n bytes): its directory
 * into path (cap bytes), its length returned and the mount point's in *bl.
 * The mount whose root the cgroup is under, the one that shows the most
 * groups around it where there are several — or, of a container that sees
 * its own cgroup as the root whatever /proc/self/cgroup names, the first
 * mount there is; the usual place where mountinfo names none. */
static size_t nurl__cgroup_dir(const char *mounts, int v2, const char *at, size_t n,
                               char *path, size_t cap, size_t *bl) {
    char line[4096], buf[4096];
    size_t ll = 0, end = 0, above = 0; /* (`above`: the taken mount's root, when `at` is under it) */
    int over = 0, found = 0, fd = open(mounts, O_RDONLY);  /* raw: /proc */
    long long got;
    *bl = 0;
    while (fd >= 0 && (got = (long long)read(fd, buf, sizeof buf)) > 0) {  /* raw: /proc */
        for (long long i = 0; i < got; i++) {
            char *root, *mnt;
            if (buf[i] != '\n') {
                /* (no cgroup's line is this long: another mount's) */
                if (ll < sizeof line - 1) line[ll++] = buf[i]; else over = 1;
                continue;
            }
            line[ll] = 0;
            ll = 0;
            if (over) { over = 0; continue; }
            if (!nurl__cgroup_mount_line(line, v2, &root, &mnt)) continue;
            size_t rl = strlen(root), ml = strlen(mnt);
            while (rl > 0 && root[rl - 1] == '/') rl--;
            while (ml > 0 && mnt[ml - 1] == '/') ml--;
            int under = n >= rl && strncmp(at, root, rl) == 0 && (n == rl || at[rl] == '/');
            if (!under) rl = 0;
            if (under ? found && rl >= above : *bl != 0) continue;
            if (ml == 0 || ml + (n - rl) >= cap) continue;
            memcpy(path, mnt, ml);
            memcpy(path + ml, at + rl, n - rl);
            *bl = ml;
            end = ml + (n - rl);
            found = under;
            above = rl;
        }
    }
    if (fd >= 0) close(fd);
    if (*bl) return end;
    const char *base = v2 ? "/sys/fs/cgroup" : "/sys/fs/cgroup/memory";
    *bl = strlen(base);
    if (*bl + n >= cap) n = 0;
    memcpy(path, base, *bl);
    memcpy(path + *bl, at, n);
    return *bl + n;
}

/* What the memory limits on this process's cgroup and those around it
 * leave it: the least, over the levels that have a limit, of the limit
 * less what is in use, the file cache (which the kernel drops first)
 * counted as free. -1 when nothing limits it. The walk goes up to the
 * mount itself and skips what is not there. */
static long long nurl__cgroup_mem_left(const char *cgroups, const char *mounts) {
    char cg[4096], path[4400], buf[4096];
    if (nurl__read_small(cgroups, cg, sizeof cg) < 0) return -1;
    long long left = -1;
    for (int v2 = 0; v2 < 2; v2++) {
        size_t bl = 0, n = 0;
        const char *at = nurl__cgroup_path(cg, v2 ? "" : "memory", &n);
        /* (room left for the longest file name below) */
        size_t end = nurl__cgroup_dir(mounts, v2, at ? at : "", n, path, sizeof path - 64, &bl);
        for (;;) {
            while (end > bl && path[end - 1] == '/') end--;
            const char *lim = v2 ? "/memory.max" : "/memory.limit_in_bytes";
            const char *cur = v2 ? "/memory.current" : "/memory.usage_in_bytes";
            memcpy(path + end, lim, strlen(lim) + 1);
            long long max = nurl__read_small(path, buf, sizeof buf) > 0 ? nurl__dec_at(buf) : -1;
            if (max >= 0) {
                memcpy(path + end, cur, strlen(cur) + 1);
                long long used = nurl__read_small(path, buf, sizeof buf) > 0 ? nurl__dec_at(buf) : -1;
                if (used >= 0) {
                    memcpy(path + end, "/memory.stat", sizeof "/memory.stat");
                    if (nurl__read_small(path, buf, sizeof buf) > 0) {
                        long long a = nurl__line_dec(buf, v2 ? "active_file " : "total_active_file ");
                        long long i = nurl__line_dec(buf, v2 ? "inactive_file " : "total_inactive_file ");
                        if (a > 0) used -= a;
                        if (i > 0) used -= i;
                        if (used < 0) used = 0;
                    }
                    long long l = max > used ? max - used : 0;
                    if (left < 0 || l < left) left = l;
                }
            }
            if (end == bl) break;
            while (end > bl && path[end - 1] != '/') end--;
        }
    }
    return left;
}
#endif

/* The host's physical memory in bytes: which 0 is what this process can
 * have now (Linux MemAvailable, or what a cgroup's memory limit leaves
 * where that is less; Windows ullAvailPhys; the free + inactive (+
 * purgeable) pages on macOS and FreeBSD, the ones the kernel hands out
 * without swapping), which 1 the machine's total. -1 where the platform
 * cannot say (wasm, a freestanding guest). */
#if defined(__APPLE__)
#  include <mach/mach_init.h>
#  include <mach/mach_host.h>
#  include <mach/host_info.h>
#  include <mach/vm_statistics.h>
#endif
#if (defined(__APPLE__) || defined(__FreeBSD__)) && !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
#  include <sys/types.h>
#  include <sys/sysctl.h>
#endif
long long nurl_host_mem(long long which) {
    if (which != 0 && which != 1) return -1;
#if defined(__wasm__) || defined(__wasi__) || (defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
    return -1;
#elif defined(_WIN32)
    MEMORYSTATUSEX ms;
    ms.dwLength = sizeof ms;
    if (!GlobalMemoryStatusEx(&ms)) return -1;
    return (long long)(which == 0 ? ms.ullAvailPhys : ms.ullTotalPhys);
#elif defined(__APPLE__)
    if (which == 1) {
        uint64_t total = 0;
        size_t len = sizeof total;
        if (sysctlbyname("hw.memsize", &total, &len, NULL, 0) != 0) return -1;
        return (long long)total;
    }
    static mach_port_t host = MACH_PORT_NULL;
    if (host == MACH_PORT_NULL) host = mach_host_self();
    vm_statistics64_data_t vs;
    mach_msg_type_number_t cnt = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vs, &cnt) != KERN_SUCCESS)
        return -1;
    vm_size_t page = 0;
    if (host_page_size(host, &page) != KERN_SUCCESS) return -1;
    return ((long long)vs.free_count + (long long)vs.inactive_count +
            (long long)vs.purgeable_count) * (long long)page;
#elif defined(__FreeBSD__)
    if (which == 1) {
        unsigned long total = 0;
        size_t len = sizeof total;
        if (sysctlbyname("hw.physmem", &total, &len, NULL, 0) != 0) return -1;
        return (long long)total;
    }
    unsigned int free_pages = 0, inactive = 0;
    size_t len = sizeof free_pages;
    if (sysctlbyname("vm.stats.vm.v_free_count", &free_pages, &len, NULL, 0) != 0) return -1;
    len = sizeof inactive;
    if (sysctlbyname("vm.stats.vm.v_inactive_count", &inactive, &len, NULL, 0) != 0) return -1;
    return ((long long)free_pages + (long long)inactive) * (long long)getpagesize();
#elif defined(__linux__)
    char buf[4096];
    if (nurl__read_small("/proc/meminfo", buf, sizeof buf) < 0) return -1;
    long long kb = nurl__line_dec(buf, which == 0 ? "MemAvailable:" : "MemTotal:");
    if (kb < 0) return -1;
    long long n = kb * 1024;
    if (which == 0) {
        long long l = nurl__cgroup_mem_left("/proc/self/cgroup", "/proc/self/mountinfo");
        if (l >= 0 && l < n) n = l;
    }
    return n;
#else
    return -1;
#endif
}

/* How many descriptors this process may hold open: the soft
 * RLIMIT_NOFILE, after raising it to the hard limit when `raise` is set —
 * the ceiling a server reaches for when every connection is a descriptor
 * (the soft limit is commonly 1024 where the hard one is a thousand times
 * that). macOS refuses a soft limit above kern.maxfilesperproc, so that
 * caps the raise there. A failed raise leaves the old limit and reports
 * it. -1 where there is no such limit to tell (Windows, wasm, a
 * freestanding guest). */
#if !defined(_WIN32) && !defined(__wasm__) && !defined(__wasi__) && !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
#  include <sys/resource.h>
#endif
long long nurl_host_fd_limit(long long raise) {
#if defined(_WIN32) || defined(__wasm__) || defined(__wasi__) || (defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
    (void)raise;
    return -1;
#else
    struct rlimit rl;
    if (getrlimit(RLIMIT_NOFILE, &rl) != 0) return -1;
    if (raise && rl.rlim_cur < rl.rlim_max) {
        struct rlimit want = rl;
        want.rlim_cur = rl.rlim_max;
#  if defined(__APPLE__)
        int maxf = 0;
        size_t len = sizeof maxf;
        if (sysctlbyname("kern.maxfilesperproc", &maxf, &len, NULL, 0) == 0 && maxf > 0 &&
            (want.rlim_cur == RLIM_INFINITY || want.rlim_cur > (rlim_t)maxf))
            want.rlim_cur = (rlim_t)maxf;
#  endif
        /* A raise never lowers: the cap above can sit below a soft
         * limit set earlier (kern.maxfilesperproc lowered since). */
        if (want.rlim_cur > rl.rlim_cur && setrlimit(RLIMIT_NOFILE, &want) == 0) rl = want;
    }
    if (rl.rlim_cur == RLIM_INFINITY || rl.rlim_cur > (rlim_t)0x7fffffffffffffffLL)
        return 0x7fffffffffffffffLL;
    return (long long)rl.rlim_cur;
#endif
}

#ifdef _WIN32
#  include <bcrypt.h>
#  ifndef __MINGW32__
#    pragma comment(lib, "bcrypt.lib")
#    pragma comment(lib, "advapi32.lib")
#  endif
static int nurl__fs_windows_error(DWORD error) {
    switch (error) {
    case ERROR_FILE_NOT_FOUND: case ERROR_PATH_NOT_FOUND: errno = ENOENT; break;
    case ERROR_ACCESS_DENIED: case ERROR_SHARING_VIOLATION:
    case ERROR_LOCK_VIOLATION: errno = EACCES; break;
    case ERROR_ALREADY_EXISTS: case ERROR_FILE_EXISTS: errno = EEXIST; break;
    case ERROR_NOT_SAME_DEVICE: errno = EXDEV; break;
    case ERROR_DIR_NOT_EMPTY: errno = ENOTEMPTY; break;
    case ERROR_INVALID_PARAMETER: case ERROR_INVALID_NAME: errno = EINVAL; break;
    default: errno = EIO; break;
    }
    return -1;
}

/* What mode 0700 is on Windows: a directory made with this descriptor, and
 * what is made in it, admits the user it is made for and SYSTEM, and takes
 * nothing over from its parent (SE_DACL_PROTECTED). The descriptor points
 * into its own struct, so it is filled in place and not copied. */
typedef struct {
    SECURITY_ATTRIBUTES attributes;
    SECURITY_DESCRIPTOR descriptor;
    union { TOKEN_USER user; BYTE bytes[sizeof(TOKEN_USER) + SECURITY_MAX_SID_SIZE]; } owner;
    union { SID sid; BYTE bytes[SECURITY_MAX_SID_SIZE]; } system;
    union { ACL acl; BYTE bytes[sizeof(ACL) + 2 * (sizeof(ACCESS_ALLOWED_ACE) + SECURITY_MAX_SID_SIZE)]; } dacl;
} nurl__private_security;

static int nurl__private_security_fill(nurl__private_security *p) {
    const DWORD inherit = OBJECT_INHERIT_ACE | CONTAINER_INHERIT_ACE;
    HANDLE token;
    DWORD size = sizeof p->system.bytes, used;
    BOOL ok;
    /* A thread that acts for another user makes the directory as that one. */
    if (!OpenThreadToken(GetCurrentThread(), TOKEN_QUERY, TRUE, &token) &&
        !OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return 0;
    ok = GetTokenInformation(token, TokenUser, &p->owner, sizeof p->owner, &used);
    CloseHandle(token);
    if (!ok ||
        !CreateWellKnownSid(WinLocalSystemSid, NULL, &p->system.sid, &size) ||
        !InitializeAcl(&p->dacl.acl, sizeof p->dacl.bytes, ACL_REVISION) ||
        !AddAccessAllowedAceEx(&p->dacl.acl, ACL_REVISION, inherit, FILE_ALL_ACCESS, p->owner.user.User.Sid) ||
        !AddAccessAllowedAceEx(&p->dacl.acl, ACL_REVISION, inherit, FILE_ALL_ACCESS, &p->system.sid) ||
        !InitializeSecurityDescriptor(&p->descriptor, SECURITY_DESCRIPTOR_REVISION) ||
        !SetSecurityDescriptorDacl(&p->descriptor, TRUE, &p->dacl.acl, FALSE) ||
        !SetSecurityDescriptorControl(&p->descriptor, SE_DACL_PROTECTED, SE_DACL_PROTECTED)) return 0;
    p->attributes.nLength = sizeof p->attributes;
    p->attributes.lpSecurityDescriptor = &p->descriptor;
    p->attributes.bInheritHandle = FALSE;
    return 1;
}
#endif

/* Atomic publication never deletes the old destination before replacement.
 * Without MOVEFILE_COPY_ALLOWED, cross-volume moves fail just like POSIX. */
int nurl_fs_rename(const char *from, const char *to) {
    if (!from || !to) { errno = EINVAL; return -1; }
#ifdef _WIN32
    if (MoveFileExA(from, to, MOVEFILE_REPLACE_EXISTING)) return 0;
    return nurl__fs_windows_error(GetLastError());
#else
    return rename(from, to);
#endif
}

/* Allocate the directory itself exclusively; an unlink/mkdir sequence after
 * mkstemp would leave a race in the primitive intended to provide isolation.
 * It is its owner's alone from the start on every host that has owners. */
int nurl_fs_tempdir(char *tmpl) {
    if (!tmpl) { errno = EINVAL; return -1; }
    size_t len = strlen(tmpl);
    if (len < 6 || strcmp(tmpl + len - 6, "XXXXXX") != 0) {
        errno = EINVAL;
        return -1;
    }
#ifdef _WIN32
    static const char alphabet[] =
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-";
    nurl__private_security security;
    if (!nurl__private_security_fill(&security))
        return nurl__fs_windows_error(GetLastError());
    for (int attempt = 0; attempt < 128; attempt++) {
        unsigned char random[6];
        if (BCryptGenRandom(NULL, random, sizeof random,
                           BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
            errno = EIO;
            return -1;
        }
        for (int k = 0; k < 6; k++) tmpl[len - 6 + k] = alphabet[random[k] & 63];
        if (CreateDirectoryA(tmpl, &security.attributes)) return 0;
        DWORD error = GetLastError();
        if (error != ERROR_ALREADY_EXISTS && error != ERROR_FILE_EXISTS)
            return nurl__fs_windows_error(error);
    }
    errno = EEXIST;
    return -1;
#elif defined(__wasi__)
    /* wasi-libc has mkdir and random_get-backed getentropy, but no mkdtemp.
     * Preopened-directory capabilities still govern where creation succeeds. */
    static const char alphabet[] =
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-";
    for (int attempt = 0; attempt < 128; attempt++) {
        unsigned char random[6];
        if (getentropy(random, sizeof random) != 0) return -1;
        for (int k = 0; k < 6; k++) tmpl[len - 6 + k] = alphabet[random[k] & 63];
        if (mkdir(tmpl, 0700) == 0) return 0;
        if (errno != EEXIST) return -1;
    }
    errno = EEXIST;
    return -1;
#else
    return mkdtemp(tmpl) ? 0 : -1;
#endif
}

/* Force a file's bytes out of the kernel's page cache onto the storage
 * device. fflush() only pushes libc's userspace buffer into the kernel —
 * a crash between that and writeback still loses the data, which is
 * exactly the difference between "written" and "durable" for anything
 * keeping a write-ahead log. Returns 0 on success, -1 on failure.
 *
 * macOS note: fsync(2) there hands the data to the drive but does not
 * force the drive's own cache (F_FULLFSYNC does). That matches what
 * every mainstream database ships by default, and is what "durable
 * against process crash and OS crash" means here. */
long long nurl_file_sync(void *h) {
    if (!h) return -1;
    FILE *f = (FILE *)h;
    if (fflush(f) != 0) return -1;
#ifdef _WIN32
    return _commit(_fileno(f)) == 0 ? 0 : -1;
#elif defined(__wasi__)
    return 0;   /* no durability barrier to reach for */
#else
    int rc;
    NURL__AGAIN(rc, fsync(fileno(f)));
    return rc == 0 ? 0 : -1;
#endif
}

/* Positional read/write and a durability barrier, on a raw descriptor.
 *
 * `pread`/`pwrite`/`fsync` are POSIX and the MSVC CRT has none of the
 * three, so a NURL caller spelling them directly links everywhere
 * except Windows — which is how `stdlib/fs/blkdev_file.nu` passed on
 * this machine and failed in CI with three unresolved externals. Same
 * shim reasoning as `nurl_file_sync` above: one C function per
 * operation, the platform difference resolved here rather than at every
 * call site.
 *
 * POSITIONAL, not seek-then-read, because the offset belongs to the
 * call: a block device served by two interleaved requests has no file
 * position anyone can reason about. On Windows that has to be emulated
 * with a seek, which is why `_lseeki64` appears in a function whose
 * whole point is not seeking — the emulation is confined to the branch
 * that needs it. */
#ifdef _WIN32
/* Windows has no pread/pwrite, and seek-then-read is not positional: two
 * threads sharing a descriptor would move one file pointer under each
 * other. ReadFile / WriteFile with an OVERLAPPED offset read and write at
 * that offset in one call, on a handle opened for synchronous I/O as the
 * CRT's are, so threads sharing the descriptor never see each other's
 * position. One call moves at most 2 GiB; the callers loop. */
static OVERLAPPED nurl__ov_at(long long off) {
    OVERLAPPED ov;
    memset(&ov, 0, sizeof ov);
    ov.Offset = (DWORD)((unsigned long long)off & 0xffffffffULL);
    ov.OffsetHigh = (DWORD)((unsigned long long)off >> 32);
    return ov;
}
#endif

/* open(2) for std/pfile.nu: `flags` are the open flags posix_const
 * answers (O_RDONLY / O_RDWR, O_CREAT, O_TRUNC, O_EXCL, O_BINARY,
 * O_CLOEXEC), `mode` the permission bits of a file it creates. Returns
 * the descriptor, or -1 with errno set.
 *
 * On Windows the CRT's _open shares the file for reading and writing but
 * not for DELETE, so while the descriptor is open nobody — the holder
 * included — can rename or delete the file: a download staged in a file
 * the downloader holds (and locks) could not be moved into place when
 * done, where POSIX renames an open file without a second thought. Here
 * the file is opened with CreateFileA sharing read, write AND delete, and
 * the handle wrapped in a CRT descriptor (_open_osfhandle), so close(),
 * the positional I/O above and nurl_fd_try_lock work on it unchanged.
 * The path is read in the ANSI code page, as _open, fopen (read_file,
 * file_open) and MoveFileExA (fs_rename) read it: one name, one file,
 * whichever of them reaches it. A path built from getenv (a home
 * directory) comes in that code page too, so a UTF-8 reading would
 * refuse a user directory whose name is not ASCII.
 * O_CLOEXEC is the CRT's _O_NOINHERIT there (posix_const): the handle is
 * not inherited. Elsewhere it is open(2) itself. */
#ifdef __wasi__
#  include <fcntl.h>
#endif
int nurl_fd_open(const char *path, int flags, int mode) {
    if (!path || !*path) { errno = EINVAL; return -1; }
#ifdef _WIN32
    int acc = flags & (_O_RDONLY | _O_WRONLY | _O_RDWR);
    DWORD access = acc == _O_RDWR ? GENERIC_READ | GENERIC_WRITE
                 : acc == _O_WRONLY ? GENERIC_WRITE : GENERIC_READ;
    DWORD disp;
    if ((flags & _O_CREAT) && (flags & _O_EXCL)) disp = CREATE_NEW;
    else if ((flags & _O_CREAT) && (flags & _O_TRUNC)) disp = CREATE_ALWAYS;
    else if (flags & _O_CREAT) disp = OPEN_ALWAYS;
    else if (flags & _O_TRUNC) disp = TRUNCATE_EXISTING;
    else disp = OPEN_EXISTING;
    SECURITY_ATTRIBUTES sa;
    memset(&sa, 0, sizeof sa);
    sa.nLength = sizeof sa;
    sa.bInheritHandle = (flags & _O_NOINHERIT) ? FALSE : TRUE;
    DWORD attrs = (flags & _O_CREAT) && !(mode & 0200) ? FILE_ATTRIBUTE_READONLY
                                                        : FILE_ATTRIBUTE_NORMAL;
    HANDLE h = CreateFileA(path, access,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           &sa, disp, attrs, NULL);
    if (h == INVALID_HANDLE_VALUE) return nurl__fs_windows_error(GetLastError());
    int fd = _open_osfhandle((intptr_t)h,
                             flags & (_O_RDONLY | _O_APPEND | _O_NOINHERIT));
    if (fd < 0) { CloseHandle(h); errno = EMFILE; return -1; }
    return fd;
#else
    int fd;
    NURL__AGAIN(fd, open(path, flags, (mode_t)mode));
    return fd;
#endif
}

/* read(2) and write(2), as they are but for EINTR: a write may take fewer
 * bytes than it was given. */
long long nurl_fd_read(int fd, void *buf, long long n) {
    if (!buf || n < 0) { errno = EINVAL; return -1; }
#ifdef _WIN32
    return (long long)_read(fd, buf, n > 0x7fffffffLL ? 0x7fffffffu : (unsigned)n);
#else
    long long r;
    NURL__AGAIN(r, (long long)read(fd, buf, (size_t)n));
    return r;
#endif
}

long long nurl_fd_write(int fd, const void *buf, long long n) {
    if (!buf || n < 0) { errno = EINVAL; return -1; }
#ifdef _WIN32
    return (long long)_write(fd, buf, n > 0x7fffffffLL ? 0x7fffffffu : (unsigned)n);
#else
    long long r;
    NURL__AGAIN(r, (long long)write(fd, buf, (size_t)n));
    return r;
#endif
}

long long nurl_pread(int fd, void *buf, long long n, long long off) {
    if (!buf || n < 0 || off < 0) return -1;
#ifdef _WIN32
    HANDLE h = (HANDLE)_get_osfhandle(fd);
    if (h == INVALID_HANDLE_VALUE) return -1;
    OVERLAPPED ov = nurl__ov_at(off);
    DWORD want = n > 0x7fffffffLL ? 0x7fffffff : (DWORD)n;
    DWORD got = 0;
    if (!ReadFile(h, buf, want, &got, &ov)) {
        return GetLastError() == ERROR_HANDLE_EOF ? 0 : -1;
    }
    return (long long)got;
#elif defined(__wasi__)
    if (lseek(fd, (off_t)off, SEEK_SET) < 0) return -1;
    return (long long)read(fd, buf, (size_t)n);  /* raw: WASI has no signals */
#else
    long long r;
    NURL__AGAIN(r, (long long)pread(fd, buf, (size_t)n, (off_t)off));
    return r;
#endif
}

long long nurl_pwrite(int fd, const void *buf, long long n, long long off) {
    if (!buf || n < 0 || off < 0) return -1;
#ifdef _WIN32
    HANDLE h = (HANDLE)_get_osfhandle(fd);
    if (h == INVALID_HANDLE_VALUE) return -1;
    OVERLAPPED ov = nurl__ov_at(off);
    DWORD want = n > 0x7fffffffLL ? 0x7fffffff : (DWORD)n;
    DWORD put = 0;
    if (!WriteFile(h, buf, want, &put, &ov)) return -1;
    return (long long)put;
#elif defined(__wasi__)
    if (lseek(fd, (off_t)off, SEEK_SET) < 0) return -1;
    return (long long)write(fd, buf, (size_t)n);  /* raw: WASI has no signals */
#else
    long long r;
    NURL__AGAIN(r, (long long)pwrite(fd, buf, (size_t)n, (off_t)off));
    return r;
#endif
}

/* `fsync` for a descriptor. WASI answers 0 because there is no
 * durability barrier to reach for — not because the bytes are safe. */
long long nurl_fd_sync(int fd) {
#ifdef _WIN32
    return _commit(fd) == 0 ? 0 : -1;
#elif defined(__wasi__)
    (void)fd;
    return 0;
#else
    int rc;
    NURL__AGAIN(rc, fsync(fd));
    return rc == 0 ? 0 : -1;
#endif
}

/* fsync without the metadata a reader does not need to find the data
 * again (the modification time): fdatasync where the platform has it —
 * one device round trip instead of two for a file whose size did not
 * change, which is what a write-ahead log's commit waits on. Elsewhere it
 * is nurl_fd_sync. */
long long nurl_fd_datasync(int fd) {
#if defined(__linux__) && !defined(__wasi__)
    int rc;
    NURL__AGAIN(rc, fdatasync(fd));
    return rc == 0 ? 0 : -1;
#else
    return nurl_fd_sync(fd);
#endif
}

/* Cut the file behind `fd` to `len` bytes (or extend it with zeros):
 * nurl_file_truncate for an open descriptor. */
long long nurl_fd_truncate(int fd, long long len) {
    if (len < 0) return -1;
#ifdef _WIN32
    /* (Win32 for the reason nurl_file_truncate gives; by handle
     * information rather than SetFilePointerEx + SetEndOfFile, which would
     * move the file pointer threads sharing the descriptor rely on.) */
    HANDLE h = (HANDLE)_get_osfhandle(fd);
    if (h == INVALID_HANDLE_VALUE) return -1;
    FILE_END_OF_FILE_INFO eof;
    eof.EndOfFile.QuadPart = (LONGLONG)len;
    return SetFileInformationByHandle(h, FileEndOfFileInfo, &eof, sizeof eof) ? 0 : -1;
#else
    int rc;
    NURL__AGAIN(rc, ftruncate(fd, (off_t)len));
    return rc == 0 ? 0 : -1;
#endif
}

/* Take an exclusive lock on the file behind `fd` without waiting: 0 when
 * this descriptor now holds it, 1 when another holder has it, -1 on an
 * error (errno says which). The lock belongs to the open descriptor: it
 * goes when the descriptor is closed, and the kernel lets go of it when
 * the process dies, killed or not — so a crash never leaves a stale lock
 * behind, as a lock FILE (created, then deleted at exit) would. Two
 * opens of one file are two holders, even inside one process (not on the
 * unikernel, whose flock grants every lock: unikernel/boot/vfs.c).
 *   POSIX: flock(2), whole file, LOCK_EX | LOCK_NB. (Not fcntl(F_SETLK):
 *          its locks belong to the process, so a second open in the same
 *          process takes it too, and closing ANY descriptor of the file
 *          drops it.)
 *   Windows: LockFileEx on ONE byte at the top of the offset space
 *          (NURL__LOCK_BYTE), exclusive, fail immediately. Windows byte-
 *          range locks are MANDATORY: another handle's ReadFile or
 *          WriteFile over a locked byte fails with ERROR_LOCK_VIOLATION,
 *          so a lock on byte 0 made the locked file unreadable through
 *          any other open (hub's sha256 pass over its own staging file
 *          answered "cannot read"). No file reaches that offset, so this
 *          lock only meets other locks, as flock(2)'s does. Locking past
 *          the end of a file is allowed.
 *   WASI: no locks; 0, for the reason nurl_fd_sync gives for its 0. */
#if !defined(_WIN32) && !defined(__wasi__)
#include <sys/file.h>
#endif
#ifdef _WIN32
#define NURL__LOCK_BYTE 0x7ffffffffffffffeLL
#endif
long long nurl_fd_try_lock(int fd) {
#ifdef _WIN32
    HANDLE h = (HANDLE)_get_osfhandle(fd);
    if (h == INVALID_HANDLE_VALUE) { errno = EBADF; return -1; }
    OVERLAPPED ov = nurl__ov_at(NURL__LOCK_BYTE);
    if (LockFileEx(h, LOCKFILE_EXCLUSIVE_LOCK | LOCKFILE_FAIL_IMMEDIATELY, 0, 1, 0, &ov)) return 0;
    if (GetLastError() == ERROR_LOCK_VIOLATION) return 1;
    errno = EIO;
    return -1;
#elif defined(__wasi__)
    (void)fd;
    return 0;
#else
    int rc;
    NURL__AGAIN(rc, flock(fd, LOCK_EX | LOCK_NB));
    if (rc == 0) return 0;
    return errno == EWOULDBLOCK ? 1 : -1;
#endif
}

/* pfile_try_hold's open on Windows (std/pfile.nu): the file at `path`,
 * made if missing, opened sharing nothing, so no other open of it
 * succeeds while any handle to this open lives: in this process, or in a
 * child that inherited it (nurl_fd_inherit). A LockFileEx lock
 * (nurl_fd_try_lock) goes with the process that took it, so a child
 * cannot keep one; this hold is the open file itself, and lasts as long as
 * its last handle, as flock(2)'s lock does on POSIX. A file this process
 * may not write is opened to read. Returns the descriptor (its handle not
 * inherited), -2 when another open of the file is there (a sharing
 * violation), or -1 with errno set. Elsewhere -3: the hold there is
 * flock(2) on an open (nurl_fd_try_lock), which a child already keeps. */
int nurl_fd_open_sole(const char *path) {
#ifdef _WIN32
    if (!path || !*path) { errno = EINVAL; return -1; }
    SECURITY_ATTRIBUTES sa;
    memset(&sa, 0, sizeof sa);
    sa.nLength = sizeof sa;
    sa.bInheritHandle = FALSE;
    int crt = 0;
    HANDLE h = CreateFileA(path, GENERIC_READ | GENERIC_WRITE, 0, &sa, OPEN_ALWAYS,
                           FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE && GetLastError() == ERROR_ACCESS_DENIED) {
        h = CreateFileA(path, GENERIC_READ, 0, &sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
        crt = _O_RDONLY;
    }
    if (h == INVALID_HANDLE_VALUE) {
        DWORD e = GetLastError();
        if (e == ERROR_SHARING_VIOLATION) return -2;
        return nurl__fs_windows_error(e);
    }
    int fd = _open_osfhandle((intptr_t)h, crt | _O_NOINHERIT);
    if (fd < 0) { CloseHandle(h); errno = EMFILE; return -1; }
    return fd;
#else
    (void)path;
    errno = ENOSYS;
    return -3;
#endif
}

/* pfile_keep_in_children on Windows: the descriptor's handle inherited
 * by every child started from now on (the runtime's CreateProcess passes
 * a child every inheritable handle). 0, or -1 with errno set; elsewhere
 * -3 (there it is FD_CLOEXEC, cleared through fcntl). */
long long nurl_fd_inherit(int fd) {
#ifdef _WIN32
    HANDLE h = (HANDLE)_get_osfhandle(fd);
    if (h == INVALID_HANDLE_VALUE) { errno = EBADF; return -1; }
    if (!SetHandleInformation(h, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT)) { errno = EIO; return -1; }
    return 0;
#else
    (void)fd;
    return -3;
#endif
}

/* Cut a file down to `len` bytes (or extend it with zeros). Returns 0 on
 * success, -1 on failure.
 *
 * The operation an append-only log cannot do without: after a crash,
 * recovery keeps the records up to the last intact one and has to make
 * the file END there. Rewriting the good prefix would work for a small
 * log and not at all for a large one, and leaving the torn bytes in
 * place makes every later append unreachable behind them. */
long long nurl_file_truncate(const char *path, long long len) {
    if (!path || len < 0) return -1;
#ifdef _WIN32
    {
        /* Win32 rather than the CRT's _chsize_s: this file is built for
         * both the MSVC and the MinGW runtime, and the CRT spelling of
         * truncation differs between them. SetEndOfFile does not. */
        HANDLE h = CreateFileA(path, GENERIC_WRITE,
                               FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
                               OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
        if (h == INVALID_HANDLE_VALUE) return -1;
        LARGE_INTEGER li;
        li.QuadPart = (LONGLONG)len;
        int ok = SetFilePointerEx(h, li, NULL, FILE_BEGIN) && SetEndOfFile(h);
        CloseHandle(h);
        return ok ? 0 : -1;
    }
#elif defined(__wasi__)
    (void)len;
    return -1;
#else
    int rc;
    NURL__AGAIN(rc, truncate(path, (off_t)len));
    return rc == 0 ? 0 : -1;
#endif
}

/* fsync a DIRECTORY — what makes a rename durable. A file's bytes and
 * the directory entry naming them are two separate writes, so syncing
 * the file alone can leave a crash-recovered tree where the data is on
 * disk and the name that reaches it is not. Anything that publishes by
 * rename (a manifest, an atomically-replaced config) needs this after
 * the rename. Returns 0 on success, -1 on failure. */
long long nurl_dir_sync(const char *path) {
#if defined(_WIN32) || defined(__wasi__)
    (void)path;
    return 0;   /* no directory handle to sync through the CRT */
#else
    if (!path) return -1;
    int fd, rc;
    NURL__AGAIN(fd, open(path, O_RDONLY));
    if (fd < 0) return -1;
    NURL__AGAIN(rc, fsync(fd));
    close(fd);
    return rc == 0 ? 0 : -1;
#endif
}

#if defined(_WIN32)
typedef struct { void *addr; SIZE_T bytes; } nurl__win_range;
typedef BOOL (WINAPI *nurl__prefetch_fn)(HANDLE, ULONG_PTR, nurl__win_range *, ULONG);
/* An open file, mapped; the handle stays the caller's to close. */
static void *nurl__map_handle(HANDLE f, long long stream, long long *len) {
    LARGE_INTEGER sz;
    if (!GetFileSizeEx(f, &sz)) { nurl__fs_windows_error(GetLastError()); return NULL; }
    if (sz.QuadPart <= 0) { *len = 0; return NULL; }
    if ((unsigned long long)sz.QuadPart > (unsigned long long)SIZE_MAX) { errno = EFBIG; return NULL; }
    HANDLE sec = CreateFileMappingW(f, NULL, PAGE_READONLY, 0, 0, NULL);
    if (!sec) { nurl__fs_windows_error(GetLastError()); return NULL; }
    void *m = MapViewOfFile(sec, FILE_MAP_READ, 0, 0, 0);
    DWORD map_err = GetLastError();
    CloseHandle(sec);
    if (!m) {
        if (map_err == ERROR_NOT_ENOUGH_MEMORY) errno = ENOMEM;
        else nurl__fs_windows_error(map_err);
        return NULL;
    }
    if (stream) {
        /* Windows 8+; looked up so the runtime still loads on older
         * kernels, where the hint is simply skipped. */
        static nurl__prefetch_fn prefetch = NULL;
        static int looked = 0;
        if (!looked) {
            HMODULE k32 = GetModuleHandleW(L"kernel32.dll");
            if (k32) prefetch = (nurl__prefetch_fn)(void (*)(void))
                                GetProcAddress(k32, "PrefetchVirtualMemory");
            looked = 1;
        }
        if (prefetch) {
            nurl__win_range r = { m, (SIZE_T)sz.QuadPart };
            (void)prefetch(GetCurrentProcess(), 1, &r, 0);
        }
    }
    *len = (long long)sz.QuadPart;
    return m;
}
#elif !defined(__wasm__) && !defined(__wasi__)
/* `sz` bytes of an open file, mapped; the descriptor stays the caller's. */
static void *nurl__map_fd(int fd, long long sz, long long stream, long long *len) {
    if (sz == 0) { *len = 0; return NULL; }
    int flags = MAP_PRIVATE;
#  ifdef MAP_POPULATE
    if (stream) flags |= MAP_POPULATE;
#  endif
    void *m = mmap(NULL, (size_t)sz, PROT_READ, flags, fd, 0);
    if (m == MAP_FAILED) return NULL;
#  ifdef MADV_SEQUENTIAL
    if (stream) (void)madvise(m, (size_t)sz, MADV_SEQUENTIAL);
#  endif
    *len = sz;
    return m;
}
#endif

/* A whole file, mapped read-only (stdlib/std/mmap.nu's file_map).
 *
 * Returns the mapping and writes its length to *len. On failure it
 * returns NULL with *len = -1 and errno set; an empty file is NULL with
 * *len = 0 (there is nothing to map, and mmap refuses length 0); a
 * platform that maps no files (wasm) is NULL with *len = -2, and the
 * caller reads the file instead. `stream` asks for the whole file to be
 * paged in ahead of one front-to-back sweep (a model's weights onto a
 * device): MAP_POPULATE + MADV_SEQUENTIAL on Linux, PrefetchVirtualMemory
 * on Windows; a hint the platform lacks is skipped.
 *
 * Windows maps with CreateFileMappingW / MapViewOfFile over a UTF-8 path
 * widened to UTF-16: the view keeps its section and file open, so both
 * handles close before returning and nurl_file_unmap needs only the
 * address. Sizes are 64-bit everywhere — the CRT's lseek is 32-bit on
 * Windows, which is why the open/lseek/mmap sequence lives here and not
 * in NURL. */
void *nurl_file_map_stat(const char *path, long long stream, long long *len, long long *st);
void *nurl_file_map(const char *path, long long stream, long long *len) {
    return nurl_file_map_stat(path, stream, len, NULL);
}

/* The same, and into `st` (16 words, nurl_fstat_into's) what the file was:
 * asked of the handle the bytes are mapped from, so it is about them,
 * whatever the path names a moment before or after. Written only when
 * *len ends >= 0. The open waits for no writer of a pipe: a pipe has no
 * length and is refused. */
void *nurl_file_map_stat(const char *path, long long stream, long long *len, long long *st) {
    if (!len) { errno = EINVAL; return NULL; }
    *len = -1;
    if (!path || !*path) { errno = EINVAL; return NULL; }
#if defined(_WIN32)
    int wn = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
    if (wn <= 0) { errno = EINVAL; return NULL; }
    wchar_t *wpath = (wchar_t *)malloc((size_t)wn * sizeof(wchar_t));
    if (!wpath) { errno = ENOMEM; return NULL; }
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wpath, wn);
    HANDLE f = CreateFileW(wpath, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING,
                           FILE_ATTRIBUTE_NORMAL | (stream ? FILE_FLAG_SEQUENTIAL_SCAN : 0),
                           NULL);
    DWORD open_err = GetLastError();
    free(wpath);
    if (f == INVALID_HANDLE_VALUE) { nurl__fs_windows_error(open_err); return NULL; }
    long long was[NURL_STAT_SLOTS];
    void *m = NULL;
    if (!st || nurl__stat_handle(f, path, was) == 0) m = nurl__map_handle(f, stream, len);
    int e = errno;
    if (st && *len >= 0) memcpy(st, was, sizeof was);
    CloseHandle(f);
    errno = e;
    return m;
#elif defined(__wasm__) || defined(__wasi__)
    (void)stream;
    (void)st;
    *len = -2;
    return NULL;
#else
    int fd;
    NURL__AGAIN(fd, open(path, O_RDONLY | O_NONBLOCK));
    if (fd < 0) return NULL;
    long long sz = (long long)lseek(fd, 0, SEEK_END);
    long long was[NURL_STAT_SLOTS];
    void *m = NULL;
    if (sz >= 0 && (!st || nurl_fstat_into(fd, was) == 0)) m = nurl__map_fd(fd, sz, stream, len);
    int e = errno;
    if (st && *len >= 0) memcpy(st, was, sizeof was);
    close(fd);
    errno = e;
    return m;
#endif
}

/* Releases a mapping nurl_file_map or nurl_file_map_stat made. */
void nurl_file_unmap(void *p, long long n) {
    if (!p) return;
#if defined(_WIN32)
    (void)n;
    UnmapViewOfFile(p);
#elif defined(__wasm__) || defined(__wasi__)
    (void)n;
#else
    munmap(p, (size_t)n);
#endif
}

/* ── §9  Memory allocation ─────────────────────────────────────── */

/* Count of NURL-level allocations (every nurl_alloc / nurl_zalloc —
 * which is what stdlib vec/string/struct ctl blocks route through) and
 * the symmetric count of nurl_free calls on a non-NULL pointer.
 * nurl_alloc_count() feeds std/bench.nu's per-op allocation metric;
 * together the two let a test bracket a scope and assert leak-freedom
 * deterministically without a sanitizer — see
 * compiler/tests/trait_owned_ret_no_leak.nu.
 *
 * These were one global each, bumped with a RELAXED atomic on the
 * grounds that it "costs nothing measurable next to the malloc itself".
 * It is not free: on x86 a relaxed read-modify-write is still a `lock
 * xadd`, ~20 cycles plus a store-buffer stall, and every NURL program
 * pays it twice per allocate/free pair whether or not anything ever
 * reads the counter. Parsing bench/data.json makes 9 004 nurl_alloc
 * calls per pass, and those two increments were 6.5 % of the parse.
 *
 * Instead every thread counts into a block of its own with plain
 * arithmetic, and a reader sums the blocks. The blocks are heap
 * allocated rather than __thread objects because a thread's counts must
 * outlive it: the list is only ever pushed to, so a node freed at thread
 * exit would leave the reader walking into freed memory. One 24-byte
 * block per thread that ever allocates is the whole cost.
 *
 * Only the owning thread writes a block, so its updates are a relaxed
 * load/store pair (no lock prefix); readers load relaxed as well. A
 * reader racing a live thread may therefore observe a count one behind,
 * which is exactly the latitude the RELAXED atomic already gave it. */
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
#if defined(__wasi__) && !defined(__wasm_atomics__)
#  define NURL_TLS_HOT static
#else
#  define NURL_TLS_HOT __thread __attribute__((visibility("hidden"), used))
#endif

struct nurl__actr {
    unsigned long long alloc;
    unsigned long long freed;
    struct nurl__actr *next;
};
static struct nurl__actr        *nurl__actr_list = NULL;  /* push-only */
static __thread struct nurl__actr *nurl__actr_self = NULL;

/* First allocation on this thread: publish a block for it. Kept out of
 * line and marked cold so nurl_alloc / nurl_free stay small enough for
 * the inliner — folding this once-per-thread path into them costs more
 * at every call site than the atomic it replaces. */
__attribute__((noinline, cold))
static struct nurl__actr *nurl__actr_join(void) {
    struct nurl__actr *self = (struct nurl__actr *)calloc(1, sizeof *self);
    struct nurl__actr *head = __atomic_load_n(&nurl__actr_list, __ATOMIC_RELAXED);
    do { self->next = head; }
    while (!__atomic_compare_exchange_n(&nurl__actr_list, &head, self, 1,
                                        __ATOMIC_RELEASE, __ATOMIC_RELAXED));
    nurl__actr_self = self;
    return self;
}
static inline struct nurl__actr *nurl__actr_slot(void) {
    struct nurl__actr *c = nurl__actr_self;
    return __builtin_expect(c != NULL, 1) ? c : nurl__actr_join();
}
static inline void nurl__actr_bump(unsigned long long *slot) {
    __atomic_store_n(slot, __atomic_load_n(slot, __ATOMIC_RELAXED) + 1, __ATOMIC_RELAXED);
}
/* A libc block the runtime hands to NURL code as its own (the print
 * buffer, nurl_print_buf_stop): counted as an allocation, as a copy from
 * nurl_alloc would be, since its owner's nurl_free counts the release. */
static char *nurl__outbuf_adopt(char *p) {
    nurl__actr_bump(&nurl__actr_slot()->alloc);
    return p;
}
/* Sum over every thread that has ever allocated, live or exited. */
static unsigned long long nurl__actr_total(int freed) {
    unsigned long long t = 0;
    for (struct nurl__actr *c = __atomic_load_n(&nurl__actr_list, __ATOMIC_ACQUIRE);
         c; c = c->next)
        t += __atomic_load_n(freed ? &c->freed : &c->alloc, __ATOMIC_RELAXED);
    return t;
}

/* ── §9a  Small-allocation cache ────────────────────────────────
 *
 * Allocation-heavy NURL code (every String and Vec buffer routes
 * through nurl_alloc / nurl_free) spends most of its allocator time in
 * libc's malloc/free slow paths: parsing bench/data.json is ~9 000
 * nurl_alloc calls per pass and _int_malloc + _int_free alone were
 * ~45 % of the whole parse. Nearly all of those blocks are small and
 * short-lived, so freed blocks are recycled here instead of returned to
 * libc: per-thread singly-linked freelists in six power-of-two size
 * classes, 16..512 bytes. A freed block still carries its libc chunk
 * (we never touch the malloc header), so the class is recovered from
 * malloc_usable_size at free time and a cached block can always be
 * handed back to libc later — realloc on a recycled block also keeps
 * working unchanged.
 *
 *   - alloc: try the floor class of the request first (its head block
 *     might be big enough — glibc's minimum 24-byte-usable chunk serves
 *     most string buffers this way), else the next class up, whose
 *     blocks are all guaranteed to fit. Miss → plain malloc.
 *   - free: push into the floor class of the block's usable size,
 *     unless that class already holds 1 MB — then give it to libc.
 *   - the panic-unwind journal drains with raw free() and is unaffected;
 *     nurl_free removes journal entries before recycling, same as
 *     before.
 *
 * Per-thread heads mean no locking; a block may migrate threads through
 * the cache, which is fine — it stays an ordinary libc chunk. The cache
 * is compiled out under AddressSanitizer (recycling would blind ASan's
 * use-after-free and leak checks) and ThreadSanitizer (whose allocator
 * starts a block at the start of a mapping, so there is no header word to
 * probe, and which would take a block's next user for its last one), and
 * on libcs with no usable-size query; NURL_ALLOC_CACHE=0 disables it at
 * run time. */
#if defined(__SANITIZE_ADDRESS__)
#  define NURL__SC_ASAN 1
#elif defined(__has_feature)
#  if __has_feature(address_sanitizer)
#    define NURL__SC_ASAN 1
#  endif
#endif
#if !defined(NURL__SC_ASAN) && !defined(NURL_TSAN) && !defined(__wasi__) && \
    (defined(__GLIBC__) || defined(__APPLE__) || defined(_WIN32) || defined(__linux__))
#  define NURL__SC_ENABLED 1
#  if defined(__APPLE__)
#    include <malloc/malloc.h>
#    define nurl__sc_usable(p) malloc_size(p)
#  elif defined(_WIN32)
#    include <malloc.h>
#    define nurl__sc_usable(p) _msize(p)
#  else
#    include <malloc.h>
#    define nurl__sc_usable(p) malloc_usable_size(p)
#  endif
/* A thread's cached blocks must go back to libc when the thread exits,
 * or a thread-churning server strands up to the class budgets per
 * exited thread. pthread_key destructors run in the exiting thread with
 * its TLS intact, which is exactly the hook needed. Windows has it in
 * both builds: winpthreads under MinGW, and under MSVC-target clang the
 * shim at the top of this file, whose keys are fiber-local storage —
 * FlsAlloc's callback is that destructor. */
#  ifndef _WIN32
#    include <pthread.h>
#  endif
#endif
/* A wasm32-wasi module without threads has one thread for its whole life,
 * and its libc (zig's) answers malloc_usable_size: the cache works as it
 * does natively, minus the exit hook — no thread ever exits before the
 * process. Without it every String and Vec buffer of a NURL module went
 * through the libc allocator, which put a NURL JSON parse at 2.9x the C
 * module's guest time on the same runtime (natively the two are equal).
 * The wasi-threads build keeps its own locked allocator and no cache. */
#if !defined(NURL__SC_ASAN) && defined(__wasi__) && !defined(__wasm_atomics__)
#  define NURL__SC_ENABLED 1
#  define NURL__SC_ONE_THREAD 1
#  include <malloc.h>
#  define nurl__sc_usable(p) malloc_usable_size(p)
#endif

/* The cache's finer form, on glibc's own chunks (see §9a″). */
#if defined(NURL__SC_ENABLED) && !defined(NURL__SC_ONE_THREAD) && defined(__GLIBC__) && NURL_TLS_ASM
#  define NURL__TILED 1
#endif

#ifdef NURL__SC_ENABLED
#  ifdef NURL__SC_ONE_THREAD
#    define NURL__SC_TLS
#  else
#    define NURL__SC_TLS __thread
#  endif
enum {
#  ifdef NURL__SC_ONE_THREAD
    NURL__SC_MIN_SHIFT = 5,                    /* 32 B with what libc keeps */
#  else
    NURL__SC_MIN_SHIFT = 4,                    /* smallest class: 16 B  */
#  endif
    NURL__SC_MAX_SHIFT = 9,                    /* largest class:  512 B */
    NURL__SC_CLASSES   = NURL__SC_MAX_SHIFT - NURL__SC_MIN_SHIFT + 1,
    NURL__SC_CLASS_BUDGET_SHIFT = 20,          /* 1 MB cached per class */
};
static NURL__SC_TLS void     *nurl__sc_head [NURL__SC_CLASSES];
static NURL__SC_TLS unsigned  nurl__sc_count[NURL__SC_CLASSES];
static NURL__SC_TLS int       nurl__sc_registered;
/* -1 unknown, 0 off, 1 on. Any thread may be the first to ask, and each
 * finds the same answer, so the accesses are relaxed atomics: a plain load
 * on every target. (nurl__sc_hdr too: a thread that does not see it set yet
 * asks the library, which gives the same size.) */
static int nurl__sc_on = -1;

#ifdef NURL__SC_ONE_THREAD
static void nurl__sc_register(void) { nurl__sc_registered = 1; }
#else
static pthread_key_t  nurl__sc_key;
static pthread_once_t nurl__sc_once = PTHREAD_ONCE_INIT;
#ifdef NURL__TILED
static void nurl__tl_flush(void);
#endif
static void nurl__sc_thread_flush(void *unused) {
    (void)unused;
#ifdef NURL__TILED
    nurl__tl_flush();
#endif
    for (int c = 0; c < NURL__SC_CLASSES; c++) {
        void *p = nurl__sc_head[c];
        while (p) { void *n = *(void**)p; free(p); p = n; }
        nurl__sc_head[c]  = NULL;
        nurl__sc_count[c] = 0;
    }
}
static void nurl__sc_make_key(void) {
    pthread_key_create(&nurl__sc_key, nurl__sc_thread_flush);
}
__attribute__((noinline, cold))
static void nurl__sc_register(void) {
    nurl__sc_registered = 1;
    pthread_once(&nurl__sc_once, nurl__sc_make_key);
    /* Any non-NULL value: the destructor only needs to fire. If the
     * key failed to create this is a no-op and thread exit strands the
     * cache — best effort, bounded by the class budgets. */
    pthread_setspecific(nurl__sc_key, (void*)1);
}
#endif

/* glibc keeps a chunk's size in the word before it, so the usable size a
 * free needs is one load away — no PLT call into malloc_usable_size, which
 * was ~4 % of an allocation-heavy compile. Only trusted after a probe at
 * start-up agrees with the library for a spread of sizes: an interposed
 * allocator (LD_PRELOAD), memory tagging or any other layout fails it and
 * keeps the library query. */
#if defined(__GLIBC__) && (defined(__x86_64__) || defined(__aarch64__)) && !defined(__APPLE__)
#  define NURL__SC_HDR_FAST 1
/* An mmapped chunk's size counts from elsewhere: not one to read. */
#  define NURL__SC_HDR_ODD(h)  (((h) & 2) != 0)
#  define NURL__SC_HDR_SIZE(h) (((h) & ~(size_t)7) - sizeof(size_t))
typedef size_t nurl__sc_word;
#elif defined(NURL__SC_ONE_THREAD)
/* The same on wasm, whose libc is zig's: the word before a block holds the
 * size asked for above five bits of alignment (lib/c/malloc.zig, `Header`).
 * malloc_usable_size there is a call that reads just that. */
#  define NURL__SC_HDR_FAST 1
#  define NURL__SC_HDR_ODD(h)  0
#  define NURL__SC_HDR_SIZE(h) ((size_t)((h) >> 5))
typedef unsigned long long nurl__sc_word;
#endif
#ifdef NURL__SC_HDR_FAST
static int nurl__sc_hdr = 0;
/* volatile: the word lies before the object malloc returned, and an
 * optimiser may fold an ordinary read of it away. */
static inline nurl__sc_word nurl__sc_hdr_word(void *p) {
    return *(volatile nurl__sc_word *)((char *)p - sizeof(nurl__sc_word));
}
static inline size_t nurl__sc_usable_fast(void *p) {
    if (__builtin_expect(__atomic_load_n(&nurl__sc_hdr, __ATOMIC_RELAXED), 1)) {
        nurl__sc_word h = nurl__sc_hdr_word(p);
        if (!NURL__SC_HDR_ODD(h)) return NURL__SC_HDR_SIZE(h);
    }
    return malloc_usable_size(p);
}
static void nurl__sc_probe_hdr(void) {
    static const size_t sizes[] = { 1, 8, 16, 24, 25, 40, 64, 100, 200, 500, 1000, 4000 };
    int ok = 1;
    if (nurl__on_valgrind()) return;
    for (size_t i = 0; i < sizeof sizes / sizeof sizes[0]; i++) {
        void *p = malloc(sizes[i]);
        if (!p) { ok = 0; break; }
        nurl__sc_word h = nurl__sc_hdr_word(p);
        if (NURL__SC_HDR_ODD(h) || NURL__SC_HDR_SIZE(h) != malloc_usable_size(p)) ok = 0;
        free(p);
    }
    __atomic_store_n(&nurl__sc_hdr, ok, __ATOMIC_RELAXED);
}
#  undef nurl__sc_usable
#  define nurl__sc_usable(p) nurl__sc_usable_fast(p)
#else
static void nurl__sc_probe_hdr(void) {}
#endif

__attribute__((noinline, cold))
static int nurl__sc_init(void) {
    const char *e = getenv("NURL_ALLOC_CACHE");
    int on = !(e && e[0] == '0' && e[1] == '\0');
    if (on) nurl__sc_probe_hdr();
    __atomic_store_n(&nurl__sc_on, on, __ATOMIC_RELAXED);
    return on;
}
static inline int nurl__sc_live(void) {
    int on = __atomic_load_n(&nurl__sc_on, __ATOMIC_RELAXED);
    return __builtin_expect(on >= 0, 1) ? on : nurl__sc_init();
}
#ifdef NURL__SC_ONE_THREAD
/* zig's libc takes 20 bytes of a block for itself and rounds the whole to a
 * power of two, so the block of a 13-byte request is the block of a 44-byte
 * one. The cache asks for all of it (nurl__sc_ask): then every block it gets
 * back from class c has room for any request of class c, and taking one is
 * two loads and a store with no size to compare. A block from elsewhere (a
 * libc string) goes to the class it fills. Should a later zig keep more or
 * less for itself, the sizes asked for are off and nothing else. */
#  define NURL__SC_AROUND 20u
static inline int nurl__sc_floor_class(size_t n) {          /* a request's class */
    if (n > (1u << NURL__SC_MAX_SHIFT) - NURL__SC_AROUND) return -1;
    return 32 - __builtin_clz((unsigned)n + NURL__SC_AROUND - 1) - NURL__SC_MIN_SHIFT;
}
static inline int nurl__sc_block_class(size_t u) {          /* a block's class */
    if (u - 12 > (1u << NURL__SC_MAX_SHIFT) - NURL__SC_AROUND - 12) return -1;
    return 31 - __builtin_clz((unsigned)u + NURL__SC_AROUND) - NURL__SC_MIN_SHIFT;
}
static inline size_t nurl__sc_ask(size_t n) {
    int c = nurl__sc_floor_class(n);
    return c < 0 ? n : ((size_t)1 << (c + NURL__SC_MIN_SHIFT)) - NURL__SC_AROUND;
}
static inline void *nurl__sc_take(int c, size_t n) {
    (void)n;
    void *p = nurl__sc_head[c];
    if (p) {
        nurl__sc_head[c] = *(void**)p;
        nurl__sc_count[c]--;
    }
    return p;
}
#else
static inline size_t nurl__sc_ask(size_t n) { return n; }
/* Floor size class of n (clamped to class 0 below 16), or -1 above the
 * largest class. */
static inline int nurl__sc_floor_class(size_t n) {
    if (n < (1u << (NURL__SC_MIN_SHIFT + 1))) return 0;
    if (n > (1u << NURL__SC_MAX_SHIFT))       return -1;
    return (63 - __builtin_clzll((unsigned long long)n)) - NURL__SC_MIN_SHIFT;
}
static inline int nurl__sc_block_class(size_t u) {
    return u < (1u << NURL__SC_MIN_SHIFT) ? -1 : nurl__sc_floor_class(u);
}
/* A cached block holds its freelist link in bytes [0,8) and its libc
 * usable size in bytes [8,16) — every class block is ≥ 16 bytes, and
 * caching the size means the alloc path never calls into libc's
 * usable-size query (a PLT call that showed up at ~7 % of an
 * allocation-heavy parse). A block of at least n bytes, whose floor class
 * is c; NULL when neither that class nor the next holds one. */
static inline void *nurl__sc_take(int c, size_t n) {
    void *p = nurl__sc_head[c];
    /* The floor class holds blocks of usable size [2^k, 2^(k+1)) with
     * n in the same range, so the head merely MIGHT fit — check its
     * stored size. One class up every block fits by construction. */
    if (p && ((size_t*)p)[1] >= n) {
        nurl__sc_head[c] = *(void**)p;
        nurl__sc_count[c]--;
        return p;
    }
    if (++c < NURL__SC_CLASSES && (p = nurl__sc_head[c]) != NULL) {
        nurl__sc_head[c] = *(void**)p;
        nurl__sc_count[c]--;
        return p;
    }
    return NULL;
}
#endif
static inline void *nurl__sc_pop(size_t n) {
    int c = nurl__sc_floor_class(n);
    return c < 0 || !nurl__sc_live() ? NULL : nurl__sc_take(c, n);
}
static inline int nurl__sc_push(void *p) {
    if (!nurl__sc_live()) return 0;
    size_t u = nurl__sc_usable(p);
    int c = nurl__sc_block_class(u);
    if (c < 0) return 0;
    if (nurl__sc_count[c] >=
        (1u << (NURL__SC_CLASS_BUDGET_SHIFT - (c + NURL__SC_MIN_SHIFT)))) return 0;
    if (__builtin_expect(!nurl__sc_registered, 0)) nurl__sc_register();
    *(void**)p = nurl__sc_head[c];
#ifndef NURL__SC_ONE_THREAD
    ((size_t*)p)[1] = u;
#endif
    nurl__sc_head[c] = p;
    nurl__sc_count[c]++;
    return 1;
}
#else
static inline void *nurl__sc_pop(size_t n)  { (void)n; return NULL; }
static inline int   nurl__sc_push(void *p)  { (void)p; return 0; }
#endif
/* A block given up, back to the freelists the thread allocates from; 0 when
 * it is libc's to take. */
static int nurl__cache_push(void *p);

/* ── §9a″  Tiled classes ────────────────────────────────────────
 *
 * Where the size word before a block is glibc's (nurl__sc_probe_hdr has
 * compared it with the library), the cache above has a finer and cheaper
 * form. Its classes are glibc's own chunk sizes, sixteen bytes apart: every
 * block of a class holds every request of that class, so taking one is a
 * load and a store with no size to compare, and a class's blocks waste no
 * more than malloc's do.
 *
 * And a miss does not ask malloc for one block. It cuts the next one off a
 * region the class got with a single malloc: writes the size word of the
 * block and the size word of what is left, which is what malloc itself does
 * when it splits a free chunk. The region stays a run of valid chunks in
 * use after every cut, each with its own size, the arena bit of the region
 * and "the chunk before is in use" set. So each block is still an ordinary
 * libc block, by itself: free(), realloc() and malloc_usable_size() take it,
 * and libc merges it with a freed neighbour as it does any other. Blocks
 * made one after another lie one after another, too.
 *
 * Only while the process has one thread. A chunk given to libc has the bit
 * "the chunk before is in use" cleared in the size word after it, under a lock
 * no one else can take. Were that word the start of what is left of a region,
 * and another thread the one that frees, a cut at that moment wrote back the bit
 * it had read, and libc found its chunks at odds with each other and ended the
 * program. So once there is a second thread (or where glibc cannot say) a
 * region is given back as it is and a miss asks malloc for its block.
 *
 *   nurl__tl_head[c]  the class's free blocks, linked through their first word
 *   nurl__tl_room[c]  how many more it may hold before a release goes to libc
 *                     (NURL__TL_BUDGET bytes of them, and up to NURL__TL_KEEP
 *                     more as blocks are cut for the class: its own peak, for
 *                     a program that stays below that);
 *                     0 in a thread that has not opened its cache, so that its
 *                     first release takes the path that opens it
 *   nurl__tl_ctr      the thread's counters (set before any head can be)
 *   nurl__tl_rest[c]  what is left of the class's region
 *
 * The three the inlined paths touch go through one-instruction accesses
 * (NURL_TLS_LD / _ST), so a fiber that moved to another thread between two
 * allocations uses that thread's. */
/* A large buffer - a file read whole, a table, the text of a document - is
 * written from end to end, and asked for in huge pages: a fault then brings
 * in 2 MiB where it brought 4 KiB, and one translation serves the 512 pages
 * that took one each. Most systems hand them only to memory that asks
 * (`madvise` in /sys/kernel/mm/transparent_hugepage/enabled); where there are
 * none the call fails and nothing changes. Not for a buffer that grows: its
 * end is not written yet, and a copy of it in the next size soon is (measured:
 * 4 to 7 % slower on a text built by appending). And zeroed memory may be a
 * table written here and there: past 256 MiB it stays in the pages the system
 * hands out unasked. */
#if defined(__linux__) && !defined(__wasi__)
#  include <sys/mman.h>
#endif
#if defined(__linux__) && defined(MADV_HUGEPAGE)
#  define NURL__HUGE        ((size_t)1 << 22)
#  define NURL__HUGE_ZEROED ((size_t)1 << 28)
/* The system's page size less one (aarch64 has systems with 64 KiB pages). */
static uintptr_t nurl__page_mask(void) {
    static uintptr_t mask;
    uintptr_t m = __atomic_load_n(&mask, __ATOMIC_RELAXED);
    if (!m) {
        long pg = sysconf(_SC_PAGESIZE);
        m = (uintptr_t)(pg > 0 ? pg : 4096) - 1;
        __atomic_store_n(&mask, m, __ATOMIC_RELAXED);
    }
    return m;
}
__attribute__((noinline))
static void *nurl__huge(void *p, size_t n) {
    uintptr_t m = nurl__page_mask(), from = ((uintptr_t)p + m) & ~m, to = ((uintptr_t)p + n) & ~m;
    int e = errno;
    madvise((void *)from, to - from, MADV_HUGEPAGE);
    errno = e;
    return p;
}
#else
#  define NURL__HUGE        (~(size_t)0)
#  define NURL__HUGE_ZEROED (~(size_t)0)
static inline void *nurl__huge(void *p, size_t n) { (void)n; return p; }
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
static __thread struct { char *at; size_t left; unsigned next, kept; } nurl__tl_rest[NURL__TL_CLASSES];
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
/* The class a chunk of size word h is of (its low four bits are flags). */
static inline size_t nurl__tl_of(size_t h) { return (h >> 4) - 2; }
static inline size_t *nurl__tl_word(void *p) { return (size_t *)p - 1; }

/* Has the process one thread, so that no one frees while a size word is
 * written? */
static inline int nurl__tl_alone(void) {
#ifdef NURL_HAVE_SINGLE_THREADED
    return __libc_single_threaded;
#else
    return 0;
#endif
}
/* Blocks cut off the class's region: one for the caller and up to fifteen
 * more for its freelist, which was empty, the next address at its head. (One
 * at a time, each block of a program that builds and does not release paid
 * for the way here: 39 instructions where this is six and a pop.) What the
 * list gets counts against its room, as a release does. The size words are
 * written as volatile: they lie before the object malloc returned. */
static void *nurl__tl_cut(size_t c) {
    size_t size = 32 + 16 * c, left = nurl__tl_rest[c].left;
    char *p = nurl__tl_rest[c].at, *q = p;
    size_t h = *(volatile size_t *)nurl__tl_word(p), arena = h & 4;
    size_t k = left / size;                    /* the last one takes the rest */
    if (k > 16) k = 16;
    void **link = NULL;
    for (size_t i = 1; i < k; i++) {
        *(volatile size_t *)nurl__tl_word(q) = size | (i == 1 ? h & 7 : arena | 1);
        q += size;
        left -= size;
        if (link) *link = q; else nurl__tl_head[c] = q;
        link = (void **)q;
    }
    if (left >= 2 * size) {                    /* there is more: the next cut's */
        *(volatile size_t *)nurl__tl_word(q) = size | (k == 1 ? h & 7 : arena | 1);
        q += size;
        left -= size;
        *(volatile size_t *)nurl__tl_word(q) = left | arena | 1;
        nurl__tl_rest[c].at = q;
        nurl__tl_rest[c].left = left;
    } else {
        *(volatile size_t *)nurl__tl_word(q) = left | (k == 1 ? h & 7 : arena | 1);
        nurl__tl_rest[c].left = 0;
    }
    if (link) { *link = NULL; nurl__tl_room[c] -= (unsigned)(k - 1); }
    return p;
}
/* The pages of a region of full size, asked for at once: it is cut from its
 * first byte to its last, so each of its sixteen pages is about to be written
 * and would be a fault of its own (a program that builds a large document
 * spent two fifths of its time in them). Pages that are there already cost the
 * look; a kernel without the request (Linux 5.14 has it) is asked once. */
static void nurl__tl_populate(char *p, size_t n) {
#if defined(__linux__)
    static int no = 0;
    uintptr_t m = nurl__page_mask(), from = ((uintptr_t)p + m) & ~m, to = ((uintptr_t)p + n) & ~m;
    if (to <= from || __atomic_load_n(&no, __ATOMIC_RELAXED)) return;
    int e = errno;
    if (madvise((void *)from, to - from, 23 /* MADV_POPULATE_WRITE */) != 0) __atomic_store_n(&no, 1, __ATOMIC_RELAXED);
    errno = e;
#else
    (void)p; (void)n;
#endif
}
/* The thread's cache opened: its exit hook put in place, then its budgets
 * handed out. (The caller has asked whether the cache is on and the size
 * word vouched for.) */
__attribute__((noinline, cold))
static void nurl__tl_open(void) {
    if (!nurl__sc_registered) nurl__sc_register();
    nurl__tl_ctr = nurl__actr_slot();
    for (size_t c = 0; c < NURL__TL_CLASSES; c++) nurl__tl_room[c] = (unsigned)(NURL__TL_BUDGET / (32 + 16 * c));
}
/* A miss, uncounted. Regions double from eight blocks to 64 KiB, so a class
 * asked for once costs next to nothing. */
__attribute__((noinline))
static void *nurl__tl_miss(size_t n) {
    size_t c = nurl__tl_class(n);
    if (c >= NURL__TL_CLASSES || !nurl__sc_live() || !__atomic_load_n(&nurl__sc_hdr, __ATOMIC_RELAXED)) {
        void *p = malloc(n);
        return n < NURL__HUGE ? p : nurl__huge(p, n);
    }
    if (!nurl__tl_ctr) nurl__tl_open();
    if (__builtin_expect(!nurl__tl_alone(), 0)) {
        if (nurl__tl_rest[c].left) {
            nurl__tl_rest[c].left = 0;
            free(nurl__tl_rest[c].at);
        }
        return malloc(n);
    }
    if (!nurl__tl_rest[c].left) {
        size_t size = 32 + 16 * c;
        size_t want = (size_t)8 * size << nurl__tl_rest[c].next;
        if (want < NURL__TL_REGION) nurl__tl_rest[c].next++; else want = NURL__TL_REGION / size * size;
        char *p = (char *)malloc(want - sizeof(size_t));
        size_t h = *(volatile size_t *)nurl__tl_word(p);
        if (NURL__SC_HDR_ODD(h)) return p;     /* a mapping of its own: one block */
        nurl__tl_rest[c].at = p;
        nurl__tl_rest[c].left = h & ~(size_t)15;
        if (nurl__tl_rest[c].left >= NURL__TL_REGION - size) nurl__tl_populate(p, nurl__tl_rest[c].left);
        /* What is cut for a class the class may keep: a program that builds
         * and drops the same things again and again finds them all in its
         * freelists. Up to a bound, past which a release is libc's to merge
         * for blocks of other sizes. */
        if (nurl__tl_rest[c].kept < NURL__TL_KEEP) {
            nurl__tl_rest[c].kept += (unsigned)h;
            nurl__tl_room[c] += (unsigned)(h / size);
        }
    }
    return nurl__tl_cut(c);
}
static inline void *nurl__tl_take(size_t c) {
    void *p = NURL__TL_LDX(void *, nurl__tl_head, c, 8);
    if (p) {
        NURL__TL_STX(nurl__tl_head, c, *(void **)p, 8);
        NURL__TL_INCX(nurl__tl_room, c);
    }
    return p;
}
/* A block of n bytes, uncounted: for a buffer that moves. */
static inline void *nurl__tl_get(size_t n) {
    size_t c = nurl__tl_class(n);
    void *p = c < NURL__TL_CLASSES ? nurl__tl_take(c) : NULL;
    return p ? p : nurl__tl_miss(n);
}
/* Everything the thread holds back to libc: its free blocks, and the uncut
 * part of each region, which is a block like any other. The thread goes on
 * without a cache. */
static void nurl__tl_flush(void) {
    nurl__tl_ctr = NULL;
    for (size_t c = 0; c < NURL__TL_CLASSES; c++) {
        void *p = nurl__tl_head[c];
        nurl__tl_head[c] = NULL;
        nurl__tl_room[c] = 0;
        while (p) { void *n = *(void **)p; free(p); p = n; }
        if (nurl__tl_rest[c].left) free(nurl__tl_rest[c].at);
        nurl__tl_rest[c].left = nurl__tl_rest[c].kept = nurl__tl_rest[c].next = 0;
    }
    nurl__sc_registered = 0;                   /* a later destructor's blocks: flushed again */
}
#endif

/* OOM aborts inside the checked wrappers at the top of this file (see
 * "OOM is fatal, loudly") — malloc/calloc here are already the checked
 * forms via the file-wide macros. */
/* nurl_alloc, the block cleared. LLVM turns an allocation the program
 * clears itself into this call ("alloc-variant-zeroed", emit_header in
 * compiler/nurlc.nu), and may do so while it links, when a runtime function
 * nothing names is already gone: `used` keeps this one. And it is never
 * inlined at the link, as nurl_alloc is: LLVM (21 on) refuses a module where
 * the function that attribute names does not say which family it is of. The
 * program's declaration says so; a definition brought in to be inlined, which
 * takes the declaration's place, cannot. */
__attribute__((used)) void *nurl_zalloc(long long bytes);
#ifdef NURL__TILED
/* A miss in the tiled classes, counted. A class with a region goes straight
 * to the cut, in a process of one thread: that there is one says that the cache
 * is on and open. */
__attribute__((noinline))
static void *nurl__alloc_miss(long long bytes) {
    size_t c = nurl__tl_class((size_t)bytes);
    if (__builtin_expect(c < NURL__TL_CLASSES && nurl__tl_rest[c].left && nurl__tl_alone(), 1)) {
        nurl__actr_bump(&nurl__tl_ctr->alloc);
        return nurl__tl_cut(c);
    }
    nurl__actr_bump(&nurl__actr_slot()->alloc);
    return nurl__tl_miss((size_t)bytes);
}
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
NURL_TLS_WRAP void* nurl_alloc(long long bytes) {
    size_t c = nurl__tl_class((size_t)bytes);
    void *p = __builtin_expect(c < NURL__TL_CLASSES, 1) ? nurl__tl_hit(c) : NULL;
    return __builtin_expect(p != NULL, 1) ? p : nurl__alloc_miss(bytes);
}
__attribute__((noinline))
static void *nurl__zalloc_miss(long long bytes) {
    /* (A size the classes have none for: libc's calloc, whose fresh pages
     * need no clearing.) */
    if (nurl__tl_class((size_t)bytes) >= NURL__TL_CLASSES) {
        nurl__actr_bump(&nurl__actr_slot()->alloc);
        void *p = calloc(1, (size_t)bytes);
        return (size_t)bytes < NURL__HUGE || (size_t)bytes > NURL__HUGE_ZEROED ? p : nurl__huge(p, (size_t)bytes);
    }
    return memset(nurl__alloc_miss(bytes), 0, (size_t)bytes);
}
NURL_TLS_FN void* nurl_zalloc(long long bytes) {
    size_t c = nurl__tl_class((size_t)bytes);
    void *p = __builtin_expect(c < NURL__TL_CLASSES, 1) ? nurl__tl_hit(c) : NULL;
    return __builtin_expect(p != NULL, 1) ? memset(p, 0, (size_t)bytes) : nurl__zalloc_miss(bytes);
}
#elif defined(NURL__SC_ENABLED) && defined(NURL__SC_HDR_FAST)
/* The general allocation — the first of a thread, a size past the
 * classes — and a miss in the classes: out of line, so the hit below makes
 * no call that would need its registers saved. The hit does not ask
 * whether the cache is on: off, nothing was ever parked and every class
 * is empty. */
__attribute__((noinline))
static void *nurl__alloc_general(long long bytes) {
    nurl__actr_bump(&nurl__actr_slot()->alloc);
    void *p = nurl__sc_pop((size_t)bytes);
    return p ? p : malloc(nurl__sc_ask((size_t)bytes));
}
__attribute__((noinline))
static void *nurl__alloc_miss(long long bytes) { return malloc(nurl__sc_ask((size_t)bytes)); }
NURL_TLS_FN void* nurl_alloc(long long bytes) {
    struct nurl__actr *a = nurl__actr_self;
    size_t n = (size_t)bytes;
    int c = nurl__sc_floor_class(n);
    if (__builtin_expect((a == NULL) | (c < 0), 0)) return nurl__alloc_general(bytes);
    nurl__actr_bump(&a->alloc);
    void *p = nurl__sc_take(c, n);
    return p ? p : nurl__alloc_miss(bytes);
}
__attribute__((noinline))
static void *nurl__zalloc_general(long long bytes) {
    nurl__actr_bump(&nurl__actr_slot()->alloc);
    void *p = nurl__sc_pop((size_t)bytes);
    if (p) { memset(p, 0, (size_t)bytes); return p; }
    return calloc(1, nurl__sc_ask((size_t)bytes));
}
__attribute__((noinline))
static void *nurl__zalloc_miss(long long bytes) { return calloc(1, nurl__sc_ask((size_t)bytes)); }
NURL_TLS_FN void* nurl_zalloc(long long bytes) {
    struct nurl__actr *a = nurl__actr_self;
    size_t n = (size_t)bytes;
    int c = nurl__sc_floor_class(n);
    if (__builtin_expect((a == NULL) | (c < 0), 0)) return nurl__zalloc_general(bytes);
    nurl__actr_bump(&a->alloc);
    void *p = nurl__sc_take(c, n);
    return p ? memset(p, 0, n) : nurl__zalloc_miss(bytes);
}
#else
NURL_TLS_FN void* nurl_alloc(long long bytes) {
    nurl__actr_bump(&nurl__actr_slot()->alloc);
    void *p = nurl__sc_pop((size_t)bytes);
    return p ? p : malloc((size_t)bytes);
}
NURL_TLS_FN void* nurl_zalloc(long long bytes) {
    nurl__actr_bump(&nurl__actr_slot()->alloc);
    void *p = nurl__sc_pop((size_t)bytes);
    if (p) { memset(p, 0, (size_t)bytes); return p; }
    return calloc(1, (size_t)bytes);
}
#endif
/* strdup on the cache. The copy is the runtime's — and the compiler's —
 * most common allocation by a wide margin, and every one of them is
 * released through nurl_free, which parks the block in the freelists
 * above. Taking the copy from libc instead left that loop open at one
 * end: the classes filled to their budget once and then every free paid
 * a usable-size query only to hand the block straight back to libc.
 * Same block, same lifetime, a freelist pop instead of a malloc.
 *
 * An empty copy is no allocation at all but the shared nurl__empty_str,
 * as an empty Rust String allocates nothing. Empty copies were a third
 * of a self-compile's allocations (9.8M of 29.4M — every lookup miss
 * returning ``, every empty slice) and their journal registrations and
 * frees came with them. An owned string's obligations are to read as a
 * NUL-terminated string and to be released through nurl_free (grown
 * through nurl_realloc): the shared block meets both, and nurl_free,
 * nurl_realloc, the libc wrappers and the panic journal pass over it. */
char *nurl_strdup_nonempty(const char *s) {
    size_t n = strlen(s) + 1;
    char *p = (char *)nurl_alloc((long long)n);
    memcpy(p, s, n);
    return p;
}
char *nurl_strdup(const char *s) {
    if (!s) return NULL;
    if (!*s) return nurl__empty_str;
    return nurl_strdup_nonempty(s);
}
/* nurl_strdup for a source whose length the caller already holds: no
 * strlen. A symbol table caches every value's length, and its reads copy
 * values out by the million in a compile. The first n bytes of src are
 * copied and a NUL appended; src must have at least n readable bytes. */
char *nurl_strdup_n(const char *s, long long n) {
    if (!s) return NULL;
    if (n <= 0) return nurl__empty_str;
    char *p = (char *)nurl_alloc(n + 1);
    memcpy(p, s, (size_t)n);
    p[n] = 0;
    return p;
}
long long nurl_alloc_count(void)               { return (long long)nurl__actr_total(0); }
long long nurl_free_count(void)                { return (long long)nurl__actr_total(1); }
#ifdef NURL__TILED
/* A block of a class that grows: it stays where it is while it has the room,
 * else its bytes go to a block of the class that has, and it to its own
 * freelist, where libc would split and merge chunks. Any larger one is
 * libc's to grow. Not counted, as a realloc is not. */
static int nurl__tl_park(void *ptr);
NURL_TLS_FN static void *nurl__tl_realloc(void *ptr, size_t n) {
    if (nurl__tl_ctr && n) {
        size_t h = *(volatile size_t *)nurl__tl_word(ptr);
        if (nurl__tl_of(h) < NURL__TL_CLASSES) {
            size_t u = NURL__SC_HDR_SIZE(h);
            if (n <= u) return ptr;
            void *q = nurl__tl_get(n);
            memcpy(q, ptr, u);
            if (!nurl__tl_park(ptr)) free(ptr);
            return q;
        }
    }
    return realloc(ptr, n);
}
#endif
void* nurl_realloc(void *ptr, long long bytes) {
    /* A block grown from nothing is an allocation: off the freelists its
     * release fills, and counted as that release is. */
    if (!ptr) return nurl_alloc(bytes);
    /* Growing the shared empty string starts a block of its own holding
     * its terminator — counted, as the nurl_free that releases it is. */
    if (ptr == (void *)nurl__empty_str) {
        if (bytes <= 0) return NULL;
        char *p = (char *)nurl_alloc(bytes);
        *p = 0;
        return p;
    }
#ifdef NURL__TILED
    return nurl__tl_realloc(ptr, (size_t)bytes);
#else
    return realloc(ptr, (size_t)bytes);
#endif
}

/* Dynamic string-return proof belongs to the executing thread. The compiler
 * captures it immediately after a call, before any destructor or defer can
 * publish another result. WASI without threads has one execution context. */
NURL_TLS_HOT long long nurl__ret_owned;
NURL_TLS_WRAP long long nurl_ret_owned_get(void) { return NURL_TLS_LD(long long, nurl__ret_owned); }
NURL_TLS_WRAP void nurl_ret_owned_set(long long proof) { NURL_TLS_ST(nurl__ret_owned, proof); }

/* Per-call ownership of a returned handle (String / Vec / owning struct or
 * enum, or an option of one), published by a callee whose paths differ
 * (docs/MEMORY.md §7.6). Kept apart from the string proof above: a caller
 * reads that one for callees that never publish it. */
NURL_TLS_HOT long long nurl__ret_hown;
NURL_TLS_WRAP long long nurl_ret_hown_get(void) { return NURL_TLS_LD(long long, nurl__ret_hown); }
NURL_TLS_WRAP void nurl_ret_hown_set(long long own) { NURL_TLS_ST(nurl__ret_hown, own); }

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

void nurl_closure_handover(void *env) {
    if (env) *(uintptr_t *)env |= NURL__CENV_HANDED;
}

/* nurl_closure_drop past its NULL test. A module carries
 * nurl_closure_drop as an inline NULL test that calls this (emit_header in
 * compiler/nurlc.nu), as it does nurl_free: the most common release is of
 * NULL, a closure binding lent its value (a closure read out of a
 * container and only called) whose owner slot stays empty, and as a call
 * each such release reached the runtime's test (bench/
 * captured_closure_queue: 10M calls, 13 % of its instructions). */
void nurl_closure_drop_nonnull(void *env) {
    NurlCenvVt *vt = nurl__cenv_vt(env);
    if (vt && vt->drop) vt->drop(env);
    nurl_free((char *)env);
}

void nurl_closure_drop(void *env) {
    if (!env) return;
    nurl_closure_drop_nonnull(env);
}

void *nurl_closure_clone(void *env) {
    if (!env) return NULL;
    NurlCenvVt *vt = nurl__cenv_vt(env);
    void *copy = nurl_alloc(vt->size);
    memcpy(copy, env, (size_t)vt->size);
    *(uintptr_t *)copy &= ~NURL__CENV_HANDED;
    if (vt->clone) vt->clone(copy);
    return copy;
}

/* A closure stored into an owning place — a struct field, a slice, a
 * value that may outlive the frame it was made in — owns its captures
 * (docs/MEMORY.md §7.5): the env copies in what it only viewed and becomes
 * the owning descriptor's. In place for an env nothing else holds (a
 * literal stored straight there); nurl_closure_own_copy for one a binding
 * keeps. */
void nurl_closure_adopt(void *env) {
    if (!env) return;
    NurlCenvVt *vt = nurl__cenv_vt(env);
    if (!vt || !vt->own) return;
    if (vt->adopt) vt->adopt(env);
    *(const NurlCenvVt **)env = vt->own;
}

/* The thread crossing's check (docs/MEMORY.md §6.5): `( mem_send_check [T]
 * x what )` compiles to begin, a walk of x, and end. The walk names each
 * counted block a handle whose copies are one state holds (visit), once per
 * place in x that holds it; end then asks every block it saw whether it has
 * more owners than x holds, which would be a copy left on this side. Owners
 * x carries several of — a node's transport and the job node beside it
 * holding a share of it — cross together. Nested begins (a container's
 * S_sendck hook checking its elements) add to the outermost walk. One walk
 * at a time per thread: it runs no code but the walk, so nothing yields
 * inside it. The three entries are NURL_TLS_FN: inlined into a NURL
 * function, the table's address would be taken once at its entry — before
 * an accept or a read that moved the fiber to another worker — and the
 * walk would count into another thread's table. */
typedef struct { void *blk; const char *name; long long seen; } NurlSendSeen;
/* Fibonacci hashing, the journal's: the top bits, which every input bit
 * reaches (a block's low bits are its alignment's zeros). cap: a power of
 * two >= 32. */
static inline size_t nurl__sk_slot(void *blk, size_t cap) {
    return (size_t)(((uint64_t)(uintptr_t)blk * UINT64_C(0x9e3779b97f4a7c15)) >> (64 - __builtin_ctzll((unsigned long long)cap)));
}
/* The table lives in the thread, 32 entries; a walk that meets more blocks
 * (a big container of handles) grows it on the heap and frees that when it
 * ends, so a thread that exits — a server's worker — leaves nothing. */
#define NURL__SK_SMALL 32
static __thread NurlSendSeen nurl__sk_small[NURL__SK_SMALL];
static __thread NurlSendSeen *nurl__sk_tab = NULL;
static __thread size_t nurl__sk_cap = 0, nurl__sk_len = 0;
static __thread int nurl__sk_depth = 0;

NURL_TLS_FN void nurl_sendck_begin(void) { nurl__sk_depth++; }

static void nurl__sk_grow(void) {
    size_t ncap = nurl__sk_cap * 2;
    NurlSendSeen *nt = (NurlSendSeen *)calloc(ncap, sizeof *nt);
    if (!nt) nurl__oom(ncap * sizeof *nt);
    for (size_t i = 0; i < nurl__sk_cap; i++) {
        if (!nurl__sk_tab[i].blk) continue;
        size_t h = nurl__sk_slot(nurl__sk_tab[i].blk, ncap);
        while (nt[h].blk) h = (h + 1) & (ncap - 1);
        nt[h] = nurl__sk_tab[i];
    }
    if (nurl__sk_tab == nurl__sk_small) memset(nurl__sk_small, 0, sizeof nurl__sk_small);
    else free(nurl__sk_tab);
    nurl__sk_tab = nt;
    nurl__sk_cap = ncap;
}

/* One more place in the value holding block `blk` (`name`: its handle's
 * type). 1 the first time: the walk goes on into the block's state then,
 * and only then, so what the state holds is counted once. */
NURL_TLS_FN int nurl_sendck_visit(void *blk, const char *name) {
    if (!blk) return 0;
    if (!nurl__sk_tab) { nurl__sk_tab = nurl__sk_small; nurl__sk_cap = NURL__SK_SMALL; }
    if (2 * (nurl__sk_len + 1) > nurl__sk_cap) nurl__sk_grow();
    size_t h = nurl__sk_slot(blk, nurl__sk_cap);
    while (nurl__sk_tab[h].blk && nurl__sk_tab[h].blk != blk) h = (h + 1) & (nurl__sk_cap - 1);
    if (nurl__sk_tab[h].blk) { nurl__sk_tab[h].seen++; return 0; }
    nurl__sk_tab[h].blk = blk;
    nurl__sk_tab[h].name = name;
    nurl__sk_tab[h].seen = 1;
    nurl__sk_len++;
    return 1;
}

static void nurl_send_check_fail(const char *what, const char *ty);

/* The end of a walk: a block with more owners than the value holds has an
 * owner left on this side — the crossing panics, naming the handle. The
 * table is cleared before. */
NURL_TLS_FN void nurl_sendck_end(const char *what) {
    if (--nurl__sk_depth > 0) return;
    nurl__sk_depth = 0;
    const char *bad = NULL;
    for (size_t i = 0; i < nurl__sk_cap; i++) {
        NurlSendSeen *e = &nurl__sk_tab[i];
        if (!e->blk) continue;
        if (!bad && __atomic_load_n((long long *)e->blk, __ATOMIC_ACQUIRE) > e->seen) bad = e->name;
        e->blk = NULL;
    }
    nurl__sk_len = 0;
    if (nurl__sk_tab && nurl__sk_tab != nurl__sk_small) {
        free(nurl__sk_tab);
        nurl__sk_tab = nurl__sk_small;
        nurl__sk_cap = NURL__SK_SMALL;
    }
    if (bad) nurl_send_check_fail(what, bad);
}

/* A closure about to run on another thread or fiber, or to be handed to
 * one: its env's part of the walk (the descriptor's sendck slot). */
void nurl_closure_send_check(void *env, const char *what) {
    if (!env) return;
    NurlCenvVt *vt = nurl__cenv_vt(env);
    if (vt && vt->sendck) vt->sendck(env, what);
}

/* A handle whose copies are one state, changed in place with no lock (a
 * PNCounter, a TcpConn, a Cell), reached another thread while another
 * owner of that state stayed behind: two threads would change it together.
 * `what` names the crossing ("thread_spawn", "chan_send", "locked_restore"),
 * `ty` the handle. */
static void nurl_send_check_fail(const char *what, const char *ty) {
    char buf[640];
    char *p = buf, *lim = buf + sizeof buf - 1;
    nurl__put_str(&p, lim, what && *what ? what : "a thread crossing");
    nurl__put_str(&p, lim, ": a '");
    nurl__put_str(&p, lim, ty && *ty ? ty : "handle");
    nurl__put_str(&p, lim, "' crosses between threads with another owner of the same state left on "
                           "this side (a share, a struct, Vec or closure holding one, a copy taken out "
                           "of a Locked), and two threads would change one state in place with no "
                           "lock. Hand over the only owner, or keep the state behind a Locked and "
                           "share that (docs/MEMORY.md 6.5)");
    *p = '\0';
    nurl_panic(buf);
}

void *nurl_closure_own_copy(void *env) {
    /* Handed over: this owner takes the env itself (owning, in place). */
    if (env && (*(uintptr_t *)env & NURL__CENV_HANDED)) {
        *(uintptr_t *)env &= ~NURL__CENV_HANDED;
        nurl_closure_adopt(env);
        return env;
    }
    void *copy = nurl_closure_clone(env);
    nurl_closure_adopt(copy);
    return copy;
}

/* An owned slice of closures `[( @ … ) | …]` owns each element's env: drop
 * them all before its buffer is freed. The element layout is the closure
 * value itself, { fn, env }. */
typedef struct { void *fn; void *env; } NurlClosureVal;
/* (An env's drop runs its captures' destructors, which may panic: the
 * elements go as nurl_slice_drop_dtor drops them, below.) */
static void nurl__clo_elem_drop(void *e) { nurl_closure_drop(((NurlClosureVal *)e)->env); }
void nurl_slice_drop_dtor(void *data, long long n, void (*elem_drop)(void*), long long elem_size);
void nurl_closure_slice_drop(void *data, long long len) {
    nurl_slice_drop_dtor(data, len, nurl__clo_elem_drop, (long long)sizeof(NurlClosureVal));
}

/* The env a new owner holds: `env` itself when `owner` says it already
 * belongs to the caller, a clone otherwise. */
void *nurl_closure_own(void *env, void *owner) {
    return owner ? env : nurl_closure_clone(env);
}

/* ── §9b  Panic-unwind allocation journal ──────────────────────────
 *
 * A `recover` frame establishes a setjmp landing pad; a `panic` inside
 * its dynamic extent longjmps straight back, skipping every C frame in
 * between and therefore every scope-exit `nurl_free` the compiler had
 * queued. Historically that leaked any owned allocation made inside the
 * extent. The journal closes that leak WITHOUT exception tables:
 *
 *   - while a recover frame is active (`nurl__jrnl_active > 0`) the
 *     compiler emits a `nurl_journal_push` for every owned heap value it
 *     registers for auto-drop (owned string, owned slice, owned struct
 *     field). The journal records the raw POINTER.
 *   - `nurl_free` — the single choke point through which EVERY auto-drop
 *     releases an owned value — removes the pointer again. So a value
 *     freed normally before the panic leaves no entry behind: there is
 *     no stale-slot hazard.
 *   - on a panic, `nurl_panic` drains the entries recorded since the
 *     target recover frame's mark (the allocations still live: neither
 *     freed nor escaped) and frees them BEFORE the longjmp, while the
 *     owning stack frames are still valid.
 *   - on normal completion `nurl_recover` truncates the journal back to
 *     its mark, which silently forgets any value that legitimately
 *     escaped the extent (e.g. written into a by-ref-captured caller
 *     binding) — the caller's own auto-drop owns it now.
 *
 * Keyed by pointer + auto-removed in nurl_free ⇒ a value dropped inside
 * the extent can never be double-freed on unwind, and the drain dedups
 * aliased co-owners. Thread-local: each thread carries its own recover
 * stack and journal. */
/* Each entry is a (pointer, dropper) pair. A NULL dropper means the
 * pointer is a raw heap buffer reclaimed with free() — an owned string /
 * slice / struct-field buffer, auto-removed when its nurl_free fires. A
 * non-NULL dropper means the pointer is the ALLOCA of an owned value with
 * a typed destructor (a user `% Drop`); the dropper loads + drops it on
 * the unwind path. A typed entry is not a heap pointer, so nurl_free
 * never matches it — the compiler forgets it explicitly at the value's
 * normal drop site instead. */
/* Ordered registrations with a pointer index. Removal is proportional to
 * registrations in one hash bucket, not all live allocations. Sequence marks
 * belong to recovery extents, not array positions: deleting an outer owner or
 * compacting holes cannot move a new inner owner before its frame's mark. */
typedef struct {
    void *ptr;
    void (*drop)(void*);
    /* An owned handle's drop flag (an `i1` alloca beside its slot): the
     * binding may have moved its value on since it registered, and the
     * flag — read when a panic drains the entry — says whether it still
     * owns one. NULL: always drop. */
    const unsigned char *flag;
    uint64_t sequence;
    size_t next;                 /* index + 1 in this pointer's hash bucket */
    /* An owned slice's buffer (nurl_journal_push_slice): its element count,
     * and `drop` is then `void (*)(void *data, long long n)`, which drops
     * the elements; the buffer itself goes as a raw one's does. -1 for
     * every other entry. */
    long long n;
} NurlJournalEntry;
static void nurl__cc_batch_end(void);
NURL_TLS_HOT size_t nurl__jrnl_len = 0;
NURL_TLS_HOT size_t nurl__jrnl_live = 0;
NURL_TLS_HOT long long nurl__jrnl_active = 0;
/* Handle-binding slot registrations (see nurl_journal_push_drop2). */
typedef struct {
    void *slot;
    void (*drop)(void*);
    const unsigned char *flag;
    uint64_t sequence;
} NurlSlotEntry;
/* (A hidden name, not `static`: nurl_journal_forget_slot's inline top-of-
 * stack test reads it through NURL_TLS_LD.) */
NURL_TLS_HOT NurlSlotEntry *nurl__jslot = NULL;
NURL_TLS_HOT size_t nurl__jslot_len = 0;

/* What a panic's drain has freed (nurl__drain_seen): an open-addressing
 * set of block addresses, allocated by the first free a drain records and
 * released with the last drain of its context. */
typedef struct {
    size_t n, cap;
    void  *slot[];
} NurlDrainSet;

/* ── A context's recovery state, in two blocks ──────────────────────
 * The state a recover extent, a panic and the collectors keep is the
 * running context's: the thread's outside fibers, the fiber's inside one
 * (see NurlRecoverCtx, §20). The scheduler exchanges it with the fiber's
 * own copy around every switch, so it is laid out as two blocks the
 * exchange moves sixteen bytes at a time (nurl__rctx_swap), and the
 * names the rest of the runtime uses are their fields. The few hot ones
 * the inline wrappers read with one instruction (NURL_TLS_HOT, above)
 * keep variables of their own.
 *
 * NurlCtxAny: what a context carries outside any recover extent too —
 * the message its last caught panic left, its cycle collector, the
 * RwLocked locks it holds, a release in progress (a destructor may yield
 * in one), and a panic's drain in progress. */
typedef struct {
    char                 *last_msg;     /* nurl__panic_last_msg */
    void                 *cc;           /* nurl__cc */
    struct NurlRwHolder  *rwh;          /* nurl__rw_holder */
    int                   cc_batch;     /* nurl__cc_batch */
    int                   drain_depth;  /* nurl__drain_depth */
} NurlCtxAny;
/* NurlCtxFrame: what says something only while the context has a frame
 * on its recover chain — the journal's and the slot stack's storage, the
 * sequence they are numbered by, the chain, and the record of a drain. */
typedef struct {
    NurlJournalEntry      *jrnl;        /* nurl__jrnl */
    size_t                *buckets;     /* nurl__jrnl_buckets */
    size_t                 cap;         /* nurl__jrnl_cap */
    uint64_t               sequence;    /* nurl__jrnl_sequence */
    size_t                 jslot_cap;   /* nurl__jslot_cap */
    struct NurlPanicFrame *panic_top;   /* nurl__panic_top */
    NurlDrainSet          *dset;        /* nurl__dset */
} NurlCtxFrame;
static __thread NurlCtxAny   nurl__ctx_any   __attribute__((aligned(16)));
static __thread NurlCtxFrame nurl__ctx_frame __attribute__((aligned(16)));
/* The running context's reference-count cycle collector (see "cycle
 * collector" below). */
#define nurl__cc             (nurl__ctx_any.cc)
/* > 0 while a container releases its elements (nurl_vec_drop): a block
 * that asks to be collected now waits for the end of that release, so a
 * Vec of handles into one resource graph is collected once, not once per
 * handle (nurl_cc_collect_now). */
#define nurl__cc_batch       (nurl__ctx_any.cc_batch)
/* Captured message from the most-recent panic; ownership transferred
 * out on nurl_panic_last_msg read, freed by the next recover. */
#define nurl__panic_last_msg (nurl__ctx_any.last_msg)
/* The RwLocked locks the context holds (runtime_ffi.c §19b). */
#define nurl__rw_holder      (nurl__ctx_any.rwh)
/* Drains running in this context, nested (see nurl__drain_seen). */
#define nurl__drain_depth    (nurl__ctx_any.drain_depth)
#define nurl__jrnl           (nurl__ctx_frame.jrnl)
#define nurl__jrnl_buckets   (nurl__ctx_frame.buckets)
#define nurl__jrnl_cap       (nurl__ctx_frame.cap)
#define nurl__jrnl_sequence  (nurl__ctx_frame.sequence)
#define nurl__jslot_cap      (nurl__ctx_frame.jslot_cap)
/* The innermost recover frame of the context (§20). */
#define nurl__panic_top      (nurl__ctx_frame.panic_top)
#define nurl__dset           (nurl__ctx_frame.dset)

/* Fibonacci hashing: one multiply, then the TOP log2(2*cap) bits, which
 * every input bit reaches (the low bits of an allocator's pointers are
 * constant). Every registration and every free inside a recover extent
 * hashes, so the full 64-bit mixer this replaced was a fifth of the
 * journal's cost. cap is a power of two >= 32 whenever buckets exist, and
 * 64 - log2(2*cap) == clz(cap). */
static inline size_t nurl__jrnl_bucket(void *p) {
    uint64_t h = (uint64_t)(uintptr_t)p * UINT64_C(0x9e3779b97f4a7c15);
    return (size_t)(h >> __builtin_clzll((unsigned long long)nurl__jrnl_cap));
}

static void nurl__jrnl_reindex(void) {
    memset(nurl__jrnl_buckets, 0, nurl__jrnl_cap * 2 * sizeof(size_t));
    for (size_t i = 0; i < nurl__jrnl_len; ++i) {
        if (!nurl__jrnl[i].ptr) continue;
        size_t bucket = nurl__jrnl_bucket(nurl__jrnl[i].ptr);
        nurl__jrnl[i].next = nurl__jrnl_buckets[bucket];
        nurl__jrnl_buckets[bucket] = i + 1;
    }
}

/* The journal's 64-bit sequence has run out: 2^64 registrations, a
 * resource exhausted like memory. One function, so the capability check
 * (tools/check_caps_stops.py) knows this stop as exhaustion, not as an
 * error a program's input can cause. */
__attribute__((noinline, cold, noreturn))
static void nurl__jrnl_exhausted(void) {
    fputs("nurl: panic journal sequence exhausted\n", stderr);
    fflush(stderr);
    fflush(stdout);
    abort();
}

/* Out of line and cold: inlined into the registration it made every
 * registration save and restore six callee-saved registers for a branch
 * taken once per doubling. */
__attribute__((noinline, cold))
static void nurl__jrnl_grow(void) {
    if (nurl__jrnl_cap && nurl__jrnl_live <= nurl__jrnl_cap / 2) {
        /* FIFO churn leaves holes below live entries. Compact only after at
         * least half the capacity was removed; this amortizes the copy and
         * keeps space proportional to the live high-water mark. */
        size_t dst = 0;
        for (size_t i = 0; i < nurl__jrnl_len; ++i)
            if (nurl__jrnl[i].ptr) nurl__jrnl[dst++] = nurl__jrnl[i];
        nurl__jrnl_len = dst;
    } else {
        if (nurl__jrnl_cap > SIZE_MAX / (2 * sizeof(NurlJournalEntry)))
            nurl__oom(SIZE_MAX);
        size_t cap = nurl__jrnl_cap ? nurl__jrnl_cap * 2 : 32;
        nurl__jrnl = realloc(nurl__jrnl, cap * sizeof(NurlJournalEntry));
        nurl__jrnl_buckets = realloc(nurl__jrnl_buckets, cap * 2 * sizeof(size_t));
        nurl__jrnl_cap = cap;
    }
    nurl__jrnl_reindex();
}

/* A thread that ends releases its journal: the buffers are thread-local,
 * so nothing else can reach them afterwards. */
static void nurl__journal_thread_exit(void) {
    if (nurl__jrnl_active) return;
    free(nurl__jrnl); free(nurl__jrnl_buckets);
    nurl__jrnl = NULL; nurl__jrnl_buckets = NULL;
    nurl__jrnl_len = nurl__jrnl_cap = nurl__jrnl_live = 0;
    free(nurl__jslot); nurl__jslot = NULL;
    nurl__jslot_len = nurl__jslot_cap = 0;
}

/* The registration itself, out of line: outside a recover extent (nearly
 * every call) the wrappers below return before touching a callee-saved
 * register, instead of paying this body's prologue to learn that. */
__attribute__((noinline))
static void nurl__jrnl_push2_slow(void *p, void (*drop)(void*), const unsigned char *flag) {
    /* The shared empty string (§9a) owes no release: nothing to reclaim. */
    if (p == (void *)nurl__empty_str) return;
    if (__builtin_expect(nurl__jrnl_len >= nurl__jrnl_cap, 0)) nurl__jrnl_grow();
    if (nurl__jrnl_sequence == UINT64_MAX) nurl__jrnl_exhausted();
    size_t bucket = nurl__jrnl_bucket(p);
    NurlJournalEntry *entry = &nurl__jrnl[nurl__jrnl_len];
    entry->ptr = p; entry->drop = drop; entry->flag = flag; entry->n = -1;
    entry->sequence = ++nurl__jrnl_sequence;
    entry->next = nurl__jrnl_buckets[bucket];
    nurl__jrnl_buckets[bucket] = ++nurl__jrnl_len;
    ++nurl__jrnl_live;
}
static inline void nurl__jrnl_push2(void *p, void (*drop)(void*), const unsigned char *flag) {
    if (!p || __builtin_expect(!NURL_TLS_LD(long long, nurl__jrnl_active), 1)) return;
    nurl__jrnl_push2_slow(p, drop, flag);
}

static void nurl__jrnl_push(void *p, void (*drop)(void*)) { nurl__jrnl_push2(p, drop, NULL); }
NURL_TLS_WRAP void nurl_journal_push(void *p) { nurl__jrnl_push(p, NULL); }
/* An owned slice's buffer `p` holding `n` elements that own something:
 * keyed by the buffer, as nurl_journal_push(p) is — so nurl_free of it, on
 * whichever path releases it, ends the registration — and a panic's drain
 * drops the elements (`drop(p, n)`, the slice's __slice_drop__<T> or
 * nurl_closure_slice_drop) before it releases the buffer (Agora #509).
 * The count is the slice's own: a slice's length never changes. */
NURL_TLS_WRAP void nurl_journal_push_slice(void *p, void (*drop)(void*, long long), long long n) {
    if (!p || __builtin_expect(!NURL_TLS_LD(long long, nurl__jrnl_active), 1)) return;
    nurl__jrnl_push2_slow(p, (void (*)(void*))drop, NULL);
    if (nurl__jrnl_len && nurl__jrnl[nurl__jrnl_len - 1].ptr == p) nurl__jrnl[nurl__jrnl_len - 1].n = n;
}
NURL_TLS_WRAP void nurl_journal_push_drop(void *slot, void (*fn)(void*)) {
    if (fn) nurl__jrnl_push(slot, fn);
}
/* Handle-binding slots (nurl_journal_push_drop2 / _forget_slot) live on a
 * stack of their own. A slot is a stack address — nurl_free never sees
 * one, and only forget_slot ends its registration — and bindings end in
 * the reverse of their start, so the owner is found at (or next to) the
 * top: no hashing, no bucket chain. The sequence numbers are the pointer
 * journal's, so a drain or truncate still walks both newest-first. */

/* The stack full, or the sequence exhausted: grow it (or stop), then
 * push. Out of line and tail-called, so the registration every owned
 * binding makes inside a recover extent stays a leaf: with the realloc in
 * its body it saved and restored six callee-saved registers on every
 * push, a third of its instructions (agora #283). */
__attribute__((noinline, cold))
static void nurl__jslot_push_grow(void *slot, void (*drop)(void*), const unsigned char *flag) {
    if (nurl__jrnl_sequence == UINT64_MAX) nurl__jrnl_exhausted();
    if (nurl__jslot_len == nurl__jslot_cap) {
        size_t cap = nurl__jslot_cap ? nurl__jslot_cap * 2 : 64;
        nurl__jslot = realloc(nurl__jslot, cap * sizeof(NurlSlotEntry));
        nurl__jslot_cap = cap;
    }
    NurlSlotEntry *e = &nurl__jslot[nurl__jslot_len++];
    e->slot = slot; e->drop = drop; e->flag = flag;
    e->sequence = ++nurl__jrnl_sequence;
}

__attribute__((noinline))
static void nurl__jslot_push_slow(void *slot, void (*drop)(void*), const unsigned char *flag) {
    size_t len = nurl__jslot_len;
    if (__builtin_expect(len == nurl__jslot_cap || nurl__jrnl_sequence == UINT64_MAX, 0)) {
        nurl__jslot_push_grow(slot, drop, flag);
        return;
    }
    NurlSlotEntry *e = &nurl__jslot[len];
    nurl__jslot_len = len + 1;
    e->slot = slot; e->drop = drop; e->flag = flag;
    e->sequence = ++nurl__jrnl_sequence;
}
/* An owned String / Vec / struct / container binding: `fn` drops the value
 * in `slot` on a panic if the binding's drop flag still says it owns one. */
NURL_TLS_WRAP void nurl_journal_push_drop2(void *slot, void *flag, void (*fn)(void*)) {
    if (!fn || !slot || __builtin_expect(!NURL_TLS_LD(long long, nurl__jrnl_active), 1)) return;
    nurl__jslot_push_slow(slot, fn, (const unsigned char *)flag);
}
static void nurl__jslot_pop_nulls(void) {
    while (nurl__jslot_len && !nurl__jslot[nurl__jslot_len - 1].slot) --nurl__jslot_len;
}

static void nurl__jrnl_pop_nulls(void) {
    while (nurl__jrnl_len && !nurl__jrnl[nurl__jrnl_len - 1].ptr)
        --nurl__jrnl_len;
}

/* While a panic drains the journal, every buffer it frees is recorded, and
 * a second free of the same address in that drain is skipped. Owned
 * string bindings are registered per frame by SLOT (nurl_jframe_drop),
 * not by pointer, and a slot can hold an address some other registration
 * also reaches (a value placed in a struct the drain also drops): the
 * pointer journal removes every alias of an address in one step, a slot
 * cannot — the drain's own record does it instead. The drain marks the
 * journal live for its duration so every nurl_free reaches the check.
 *
 * An address stands for one block only while that block cannot be handed
 * out again, so the record KEEPS what it holds: a buffer freed during a
 * drain goes back to the allocator when the drain ends
 * (nurl__drain_release), not before. Released at once, its address came
 * back from malloc for the next allocation a destructor made — the
 * message a `% Drop` builds — and that allocation's own free found the
 * address in the record and was skipped: a leak for each destructor that
 * allocated after the first, ninety-nine for a Vec of a hundred (agora
 * #622). By the address alone the two cannot be told apart: the stale
 * second free of a block the drain released, and the first free of the
 * block that took its place. */
/*
 * The drain is the panicking FIBER's, not the thread's (agora #623): a
 * destructor it runs may yield, and the fiber then waits while other
 * fibers run on its worker, or resumes on another worker. So the depth
 * and the record below travel with the fiber in its NurlRecoverCtx,
 * exchanged around every switch with the journal they describe
 * (nurl__rctx_swap). Kept per thread, a drain parked in a destructor left
 * the thread `draining` for the fibers that ran next, whose recover
 * frames then counted the parked drain as their own and ended it — its
 * fiber came back to a journal whose live count had gone under zero (a
 * bucket hash of an empty journal: UBSan's clz(0)) — and a fiber resumed
 * on another worker found no drain there, so the frees its destructors
 * went on making were neither recorded nor deduplicated (a double free).
 *
 * nurl__drain_depth counts the drains running in this context, nested (a
 * drop inside one panics again, or enters a recover of its own that
 * panics); 0 when none runs. A panic raised by a drop whose recover frame
 * is OUTSIDE the drain longjmps past the drain's epilogue; the frame it
 * lands in ends those drains (nurl__drain_unwind). nurl__dset is the
 * record of what they freed: NULL until a drain frees something, and again
 * once the last drain ends. */
static inline size_t nurl__dset_hash(void *p, size_t cap) {
    return (size_t)(((uint64_t)(uintptr_t)p * UINT64_C(0x9e3779b97f4a7c15)) >> 32) & (cap - 1);
}
/* Record `p` as freed by this context's drain; 1 when it already was. */
static int nurl__drain_seen(void *p) {
    NurlDrainSet *d = nurl__dset;
    if (!d || d->n * 2 >= d->cap) {
        size_t cap = d ? d->cap * 2 : 64;
        NurlDrainSet *t = (NurlDrainSet *)calloc(1, sizeof *t + cap * sizeof t->slot[0]);
        if (!t) nurl__oom(sizeof *t + cap * sizeof t->slot[0]);
        t->cap = cap;
        if (d) {
            for (size_t i = 0; i < d->cap; i++) {
                void *q = d->slot[i];
                if (!q) continue;
                size_t h = nurl__dset_hash(q, cap);
                while (t->slot[h]) h = (h + 1) & (cap - 1);
                t->slot[h] = q;
            }
            t->n = d->n;
            free(d);
        }
        nurl__dset = d = t;
    }
    size_t h = nurl__dset_hash(p, d->cap);
    while (d->slot[h]) {
        if (d->slot[h] == p) return 1;
        h = (h + 1) & (d->cap - 1);
    }
    d->slot[h] = p;
    d->n++;
    return 0;
}
/* The last drain of the context is over: what it freed, each block once
 * (counted where it was recorded), goes back to the allocator. */
__attribute__((noinline, cold))
static void nurl__drain_release(void) {
    NurlDrainSet *d = nurl__dset;
    nurl__dset = NULL;
    if (!d) return;
    for (size_t i = 0; i < d->cap; i++)
        if (d->slot[i] && !nurl__cache_push(d->slot[i])) free(d->slot[i]);
    free(d);
}

/* Remove all aliases; normal frees and explicit ownership transfers share
 * this operation. Bucket links are stable until growth or compaction.
 * Inline into nurl_free (which already knows the journal is non-empty);
 * out of line behind nurl_journal_forget's early return. */
static inline void nurl__jrnl_forget_body(void *p) {
    size_t *link = &nurl__jrnl_buckets[nurl__jrnl_bucket(p)];
    int removed = 0;
    while (*link) {
        NurlJournalEntry *entry = &nurl__jrnl[*link - 1];
        if (entry->ptr == p) {
            *link = entry->next;
            entry->ptr = NULL;
            --nurl__jrnl_live;
            removed = 1;
        } else link = &entry->next;
    }
    /* Only a removal can leave a hole at the tail. Most frees inside a
     * recover extent are of buffers the journal never held (a free with
     * nothing registered at its address), and re-checking the tail for
     * each of them was a tenth of the journal's whole cost. */
    if (removed) nurl__jrnl_pop_nulls();
}
__attribute__((noinline))
static void nurl__jrnl_forget_slow(void *p) { if (nurl__jrnl_cap) nurl__jrnl_forget_body(p); }
NURL_TLS_WRAP void nurl_journal_forget(void *p) {
    if (!p || __builtin_expect(!NURL_TLS_LD(size_t, nurl__jrnl_live), 1)) return;
    nurl__jrnl_forget_slow(p);
}

/* The registration of a binding's slot (nurl_journal_push_drop2) ends with
 * its scope; a separate name so the compiler can tell it from a temporary's
 * forget and drop both where no panic can reach. The newest registration of
 * the slot is the one ending. */
__attribute__((noinline))
static void nurl__jslot_forget_slow(void *slot) {
    for (size_t i = nurl__jslot_len; i-- > 0; )
        if (nurl__jslot[i].slot == slot) { nurl__jslot[i].slot = NULL; break; }
    nurl__jslot_pop_nulls();
}
NURL_TLS_WRAP void nurl_journal_forget_slot(void *slot) {
    size_t n;
    if (!slot || __builtin_expect(!(n = NURL_TLS_LD(size_t, nurl__jslot_len)), 1)) return;
    /* Bindings end in the reverse of their start, so the registration
     * ending is the newest: popped here, inline, when nothing below it
     * was ended out of order (a null the slow path would pop too). A call
     * per binding exit was a tenth of a handler's instructions (#283). */
    NurlSlotEntry *s = NURL_TLS_LD(NurlSlotEntry *, nurl__jslot);
    if (s[n - 1].slot == slot && (n == 1 || s[n - 2].slot)) {
        NURL_TLS_ST(nurl__jslot_len, n - 1);
        return;
    }
    nurl__jslot_forget_slow(slot);
}
static uint64_t nurl__jrnl_mark(void) { return nurl__jrnl_sequence; }

/* A function's owned string bindings, registered as ONE slot entry.
 *
 * The compiler gives every function that owns string bindings a frame
 * table `[n+1 x ptr]`: word 0 holds n, word k the address of binding k's
 * slot once it holds an owned value (null before). The table is registered
 * at entry with nurl_journal_push_drop2(table, NULL, nurl_jframe_drop) and
 * forgotten before every `ret`. A binding's slot holds exactly what its
 * scope exit will free — a hand-off to a callee nulls it, a release nulls
 * it — so a panic frees each registered slot's current value, which is
 * what the scope exits would have freed. Registering a binding is then one
 * store into the table instead of a hashed pointer registration per value
 * (and a hashed removal at its free): a self-compile spent most of its
 * journal time there. */
NURL_TLS_FN void nurl_jframe_drop(void *table) {
    void **f = (void **)table;
    size_t n = (size_t)(uintptr_t)f[0];
    for (size_t k = 1; k <= n; k++) {
        void **sp = (void **)f[k];
        if (!sp) continue;
        void *p = *sp;
        if (!p) continue;
        *sp = NULL;
        nurl_free(p);
    }
}

/* A function's closure bindings, registered as ONE slot entry the same way
 * (agora #131): word 0 holds n, then a pair of words per binding — the
 * address of its value `{ fn, env }` and of its owner slot. The slot holds
 * an env exactly while the binding owns its value's env: null before the
 * binding is made (every `i8*` alloca starts null), and again once the env
 * is moved on or dropped. A panic drops the VALUE's env under a set slot,
 * as the binding's scope exit would (h297: an `inout` callee may have
 * replaced the value), clearing the slot first. */
NURL_TLS_FN void nurl_jframe_clo_drop(void *table) {
    void **f = (void **)table;
    size_t n = (size_t)(uintptr_t)f[0];
    for (size_t k = 0; k < n; k++) {
        void **val = (void **)f[1 + 2 * k];
        void **own = (void **)f[2 + 2 * k];
        if (!val || !own || !*own) continue;
        *own = NULL;
        nurl_closure_drop(val[1]);
    }
}

/* A temporary closure's env, journaled for the call it is an argument of:
 * the slot holds the env. */
NURL_TLS_FN void nurl_jdrop_cloenv(void *slot) {
    void **sp = (void **)slot;
    void *env = *sp;
    *sp = NULL;
    nurl_closure_drop(env);
}

/* An owned value leaves through a struct (stored into a longer-lived
 * owner, returned): forget its pointer registration, and unregister every
 * frame slot that currently holds it — the binding's slot keeps the
 * address (it may still be read), but a panic must not free it. The
 * pointer journal removed every alias in one step; a frame slot is found
 * by its value. */
NURL_TLS_FN void nurl_journal_disown(void *p) {
    if (!p || p == (void *)nurl__empty_str) return;
    nurl_journal_forget(p);
    for (size_t i = nurl__jslot_len; i-- > 0; ) {
        NurlSlotEntry *e = &nurl__jslot[i];
        if (!e->slot || e->drop != nurl_jframe_drop) continue;
        void **f = (void **)e->slot;
        size_t n = (size_t)(uintptr_t)f[0];
        for (size_t k = 1; k <= n; k++)
            if (f[k] && *(void **)f[k] == p) f[k] = NULL;
    }
}

/* Normal completion forgets only registrations made in this extent: an
 * outer registration for the same address retains its own obligation. */
static void nurl__jrnl_truncate(uint64_t mark) {
    nurl__jslot_pop_nulls();
    while (nurl__jslot_len && nurl__jslot[nurl__jslot_len - 1].sequence > mark) {
        --nurl__jslot_len;
        nurl__jslot_pop_nulls();
    }
    nurl__jrnl_pop_nulls();
    while (nurl__jrnl_len && nurl__jrnl[nurl__jrnl_len - 1].sequence > mark) {
        size_t index = nurl__jrnl_len - 1;
        NurlJournalEntry *entry = &nurl__jrnl[index];
        size_t *link = &nurl__jrnl_buckets[nurl__jrnl_bucket(entry->ptr)];
        while (*link != index + 1) link = &nurl__jrnl[*link - 1].next;
        *link = entry->next;
        entry->ptr = NULL;
        --nurl__jrnl_live;
        nurl__jrnl_pop_nulls();
    }
}

/* Re-read the tail after every drop: destructors may forget other owners,
 * register scratch storage, or enter nested recovery. No index/pointer into
 * the journal survives the call. Raw frees forget aliases in outer extents
 * too, so an outer panic cannot reclaim already-freed storage a second time.
 *
 * A destructor may also yield, and its fiber may come back on another
 * worker thread (agora #623). The compiler takes a function's thread to be
 * fixed, so a thread-local's address computed before the call would be
 * reused after it: the drain would go on in the journal of the thread it
 * left. So the loop itself touches no thread-local. Each step is taken by
 * nurl__drain_next, out of line, which computes every address on the
 * thread it runs on, and the loop only makes the call it hands back. */
typedef struct {
    void      (*drop)(void *);
    void       *arg;
    long long   n;                  /* >= 0: a slice's elements, drop(arg, n) */
} NurlDrainStep;
/* The newest registration above `mark`, taken off the journal: 1 with the
 * drop to run in `*st`; 0 when none is left. A raw buffer is recorded and
 * counted here (its block goes when the drain ends) and needs no call. */
__attribute__((noinline))
static int nurl__drain_next(uint64_t mark, NurlDrainStep *st) {
    for (;;) {
        nurl__jrnl_pop_nulls();
        nurl__jslot_pop_nulls();
        uint64_t ps = nurl__jrnl_len ? nurl__jrnl[nurl__jrnl_len - 1].sequence : 0;
        uint64_t ss = nurl__jslot_len ? nurl__jslot[nurl__jslot_len - 1].sequence : 0;
        if (ps <= mark && ss <= mark) return 0;
        if (ss > ps) {
            NurlSlotEntry se = nurl__jslot[--nurl__jslot_len];
            if (se.flag && !(*(volatile const unsigned char *)se.flag & 1)) continue;
            st->drop = se.drop; st->arg = se.slot; st->n = -1;
            return 1;
        }
        NurlJournalEntry entry = nurl__jrnl[nurl__jrnl_len - 1];
        nurl_journal_forget(entry.ptr);
        /* A slice's buffer: the buffer is recorded as a raw one is, and
         * its elements are the step. Its block is kept to the drain's end
         * either way, so the order of the two is not observable. */
        if (entry.n >= 0 && entry.drop) {
            if (!nurl__drain_seen(entry.ptr))
                nurl__actr_bump(&nurl__actr_slot()->freed);
            if (entry.n == 0) continue;
            st->drop = entry.drop; st->arg = entry.ptr; st->n = entry.n;
            return 1;
        }
        if (entry.drop) {
            if (entry.flag && !(*(volatile const unsigned char *)entry.flag & 1)) continue;
            st->drop = entry.drop; st->arg = entry.ptr; st->n = -1;
            return 1;
        }
        /* A raw buffer nurl_alloc handed out: count its release as
         * nurl_free would, so nurl_alloc_count − nurl_free_count stays the
         * live total across a panic. The block itself goes when the drain
         * ends (nurl__drain_release). */
        if (!nurl__drain_seen(entry.ptr))
            nurl__actr_bump(&nurl__actr_slot()->freed);
    }
}
/* A drain begins: the journal is marked live for its duration, so every
 * nurl_free reaches the record. A drain inside a drop of an outer drain
 * shares the outer record. */
__attribute__((noinline))
static void nurl__drain_begin(void) {
    ++nurl__drain_depth;
    ++nurl__jrnl_live;
}
/* A drain ran to its end; the last one of the context releases the
 * record. */
__attribute__((noinline))
static void nurl__drain_end(void) {
    --nurl__jrnl_live;
    if (--nurl__drain_depth == 0) nurl__drain_release();
}
static void nurl__jrnl_drain(uint64_t mark) {
    NurlDrainStep st;
    nurl__drain_begin();
    while (nurl__drain_next(mark, &st)) {
        if (st.n >= 0) ((void (*)(void *, long long))st.drop)(st.arg, st.n);
        else st.drop(st.arg);
    }
    nurl__drain_end();
}
/* A recover frame entered with `depth` drains running catches a panic:
 * the drains begun since were left by the longjmp, mid-loop (a drop that
 * panicked — a double panic — or one inside a drop's own recover). End
 * them as their epilogue would have: the journal no longer live for them,
 * and once no drain is left, the record of what they freed released.
 * Without this the context stayed `draining` for good: every later free
 * was recorded in a set that only grew, and one of an address the drain
 * had freed and malloc had handed out again was skipped (a leak). The
 * depth and the frame's count are both the context's own, so the frame
 * ends only drains its own fiber began. */
static void nurl__drain_unwind(int depth) {
    if (nurl__drain_depth <= depth) return;
    nurl__jrnl_live -= (size_t)(nurl__drain_depth - depth);
    nurl__drain_depth = depth;
    if (depth == 0) nurl__drain_release();
}

/* Freeing NULL is the common case — a slot released at scope exit after
 * its value moved on, or a slot's free-old before its first store; a
 * self-compile makes ~20M such calls against ~15M real frees. The body
 * saves five callee-saved registers before it could test the pointer, so
 * the NULL test lives in a wrapper of its own that touches no thread-local
 * and tail-calls the body. The shared empty string (§9a) is tested first:
 * it is never journaled and never counted, so releasing it is the test
 * alone. */
/* A free during a drain: recorded and counted, once per block; the block
 * is kept until the drain ends, so that its address names it throughout
 * (see nurl__drain_depth). */
__attribute__((noinline, cold))
static void nurl__free_draining(void *ptr) {
    if (nurl__jrnl_cap) nurl__jrnl_forget_body(ptr);
    if (!nurl__drain_seen(ptr)) nurl__actr_bump(&nurl__actr_slot()->freed);
}
#ifdef NURL__TILED
static inline int nurl__tl_push(void *ptr, size_t c) {
    unsigned room = nurl__tl_room[c];
    if (!room) return 0;
    nurl__tl_room[c] = room - 1;
    *(void **)ptr = nurl__tl_head[c];
    nurl__tl_head[c] = ptr;
    return 1;
}
static int nurl__tl_park(void *ptr) {
    size_t c = nurl__tl_of(*(volatile size_t *)nurl__tl_word(ptr));
    return c < NURL__TL_CLASSES && nurl__tl_push(ptr, c);
}
/* (Its word is a size only where the cache is open: the probe vouched for
 * it.) */
static int nurl__cache_push(void *p) { return nurl__tl_ctr && nurl__tl_park(p); }
/* The general free: the first of a thread, which opens its cache, and every
 * one where the word before a block is not known to be its size. */
__attribute__((noinline))
static void nurl__free_general(void *ptr) {
    if (ptr == (void *)nurl__empty_str) return;
    nurl__actr_bump(&nurl__actr_slot()->freed);
    if (nurl__sc_live() && __atomic_load_n(&nurl__sc_hdr, __ATOMIC_RELAXED) && !nurl__tl_ctr) nurl__tl_open();
    if (!nurl__cache_push(ptr)) free(ptr);
}
/* A block of no class (the shared empty string among them), or one its
 * class has no room for. */
__attribute__((noinline))
static void nurl__free_big(void *ptr) {
    if (ptr == (void *)nurl__empty_str) return;
    nurl__actr_bump(&nurl__tl_ctr->freed);
    free(ptr);
}
/* The common free: the class from the size word, a push, a count. */
static inline int nurl__free_fast(void *ptr) {
    struct nurl__actr *a = nurl__tl_ctr;
    if (__builtin_expect(a == NULL, 0)) return 0;
    size_t c = nurl__tl_of(*(volatile size_t *)nurl__tl_word(ptr));
    if (__builtin_expect(c >= NURL__TL_CLASSES || !nurl__tl_push(ptr, c), 0)) { nurl__free_big(ptr); return 1; }
    nurl__actr_bump(&a->freed);
    return 1;
}
static inline void nurl__free_slot_open(void) {}
#else
static int nurl__cache_push(void *p) { return nurl__sc_push(p); }
#if defined(NURL__SC_ENABLED) && defined(NURL__SC_HDR_FAST)
/* The thread's counter slot, once the common free below may serve it: the
 * thread counted, the cache on, the chunk header vouched for, the exit
 * hook in place. None of the four is ever undone while the thread runs,
 * so the common free asks this one pointer. */
static __thread struct nurl__actr *nurl__free_slot = NULL;
/* A push registers the thread, and it pushes only with the cache on. */
static inline void nurl__free_slot_open(void) {
    if (nurl__sc_registered && __atomic_load_n(&nurl__sc_hdr, __ATOMIC_RELAXED)) nurl__free_slot = nurl__actr_self;
}
#else
static inline void nurl__free_slot_open(void) {}
#endif
/* The general free: the first of a thread, the cache off or not yet
 * probed, a chunk header the probe did not vouch for. Out of line, so the
 * common free below saves no register for it. */
__attribute__((noinline))
static void nurl__free_general(void *ptr) {
    nurl__actr_bump(&nurl__actr_slot()->freed);
    if (!nurl__sc_push(ptr)) free(ptr);
    nurl__free_slot_open();
}
#if defined(NURL__SC_ENABLED) && defined(NURL__SC_HDR_FAST)
/* The common free is a freelist push that calls nothing: its class from the
 * size word before the block, and a block too big for the classes, or one
 * past its class budget, handed straight to libc. 0 hands it to the
 * general path. (The cache's invariants are sc_push's: this is that
 * function with the usable-size query known to be the header read.) */
static inline int nurl__free_fast(void *ptr) {
    struct nurl__actr *a = nurl__free_slot;
    if (__builtin_expect(a == NULL, 0)) return 0;
    nurl__actr_bump(&a->freed);
    nurl__sc_word h = nurl__sc_hdr_word(ptr);
    size_t u = NURL__SC_HDR_SIZE(h);
    int c = nurl__sc_block_class(u);
    if (NURL__SC_HDR_ODD(h) | (c < 0)
        || nurl__sc_count[c] >= (1u << (NURL__SC_CLASS_BUDGET_SHIFT - (c + NURL__SC_MIN_SHIFT)))) {
        free(ptr);
        return 1;
    }
    *(void**)ptr = nurl__sc_head[c];
#ifndef NURL__SC_ONE_THREAD
    ((size_t*)ptr)[1] = u;
#endif
    nurl__sc_head[c] = ptr;
    nurl__sc_count[c]++;
    return 1;
}
#else
static inline int nurl__free_fast(void *ptr) { (void)ptr; return 0; }
#endif
#endif /* NURL__TILED */
/* A free with journal entries live (inside a recover extent): the
 * journal's registration of `ptr` ends first. Out of line so the free with
 * nothing journaled — every free of a program that never recovers — keeps
 * the bucket walk, and the registers it needs, off its path. */
NURL_TLS_FN static void nurl__free_journaled(void *ptr) {
    if (ptr == (void *)nurl__empty_str) return;
    if (__builtin_expect(nurl__drain_depth, 0)) { nurl__free_draining(ptr); return; }
    nurl__jrnl_forget_body(ptr);
    if (!nurl__free_fast(ptr)) nurl__free_general(ptr);
}
void nurl_free(void *ptr) {
    if (ptr) nurl_free_nonnull(ptr);
}
/* nurl_free past its NULL test. A module carries nurl_free as an inline
 * NULL test that calls this (emit_header in compiler/nurlc.nu), so the
 * most common release — of NULL, a slot whose value moved on — is a
 * branch predicted at its own call site instead of a call into one
 * shared, unpredictable one: ~8% of a self-compile's time, with or
 * without link-time optimisation. Out of line itself: the module describes
 * nurl_alloc's blocks to LLVM with their size (emit_header), and the
 * release reads the word before one. */
NURL_TLS_FN void nurl_free_nonnull(void *ptr) {
#ifndef NURL__TILED                             /* (there its size word says so) */
    if (ptr == (void *)nurl__empty_str) return;
#endif
    if (nurl__jrnl_live) { nurl__free_journaled(ptr); return; }
    if (!nurl__free_fast(ptr)) nurl__free_general(ptr);
}

/* ── §9a′  Recycled control blocks ────────────────────────────────
 *
 * A keep-alive HTTP server builds and drops the same objects for every
 * response: the header Vec, a String per header name and value, the body
 * Vec, the router's Params. The allocator cache above makes each of those
 * blocks cheap, but not free — an allocate/free pair per block, a regrow
 * of every buffer from empty, and inside the server's `recover` extent the
 * journal's bookkeeping on top — and a response is built by the handler
 * (`response_text …`), which has no connection to borrow storage from.
 *
 * This is where it borrows it from: a per-thread LIFO of EMPTY Vec / String
 * control blocks that keep their buffers, in a few kinds (ext/http_response
 * and ext/http_router name them). Whoever finishes with such an object
 * empties it and parks its control block here; the next constructor of the
 * same kind takes it back with its capacity. The stash only ever holds
 * blocks nothing else references, so it is a cache with no ownership
 * questions: a fiber that takes a block on one worker and parks it on
 * another just moves it between two threads' stashes. Each kind holds at
 * most NURL__STASH_DEPTH blocks; a full kind refuses (push returns 0) and
 * the caller releases the block as usual. A thread's leftovers go back to
 * libc when it exits.
 *
 * A parked block is {data, len = 0, cap >= 0}; data may be null, or — for
 * a packed String (string_from_bytes_packed) — the bytes after the block
 * itself. NURL_STASH=0 turns the stash off at run time (every pop misses,
 * every push refuses), for A/B measurement. */
#define NURL__STASH_KINDS 8
#define NURL__STASH_DEPTH 32
#if defined(__wasi__) && !defined(__wasm_atomics__)
#  define NURL__STASH_ENABLED 1
#  define NURL__STASH_TLS
#else
/* Every hosted target has the thread-exit hook (pthread_key; on Windows
 * winpthreads or the FLS-backed shim at the top of this file). */
#  define NURL__STASH_ENABLED 1
#  define NURL__STASH_PTHREAD 1
#  define NURL__STASH_TLS __thread
#  ifndef _WIN32
#    include <pthread.h>
#  endif
#endif
#ifdef NURL__STASH_ENABLED
static NURL__STASH_TLS void *nurl__stash[NURL__STASH_KINDS][NURL__STASH_DEPTH];
static NURL__STASH_TLS int   nurl__stash_n[NURL__STASH_KINDS];
static NURL__STASH_TLS int   nurl__stash_registered;
static int nurl__stash_on = -1;   /* -1 unknown, 0 off, 1 on (atomic: threads that ask first find the same) */
/* A parked block back to libc. free, not nurl_free: this runs from a
 * thread-exit destructor, after which the allocator cache's own flush may
 * already have run (destructor order is unspecified), and nothing parked is
 * in the panic journal. Every block came from nurl_alloc / nurl_zalloc,
 * which hand out ordinary libc chunks. */
static void nurl__stash_release(void *ctl) {
    long long *c = (long long *)ctl;
    void *data = (void *)(intptr_t)c[0];
    if (data && data != (void *)((char *)ctl + 24)) free(data);
    free(ctl);
}
#  ifdef NURL__STASH_PTHREAD
static pthread_key_t  nurl__stash_key;
static pthread_once_t nurl__stash_once = PTHREAD_ONCE_INIT;
static void nurl__stash_thread_flush(void *unused) {
    (void)unused;
    for (int k = 0; k < NURL__STASH_KINDS; k++) {
        while (nurl__stash_n[k] > 0) nurl__stash_release(nurl__stash[k][--nurl__stash_n[k]]);
    }
}
static void nurl__stash_make_key(void) {
    pthread_key_create(&nurl__stash_key, nurl__stash_thread_flush);
}
#  endif
__attribute__((noinline, cold))
static int nurl__stash_init(void) {
    const char *e = getenv("NURL_STASH");
    int on = !(e && e[0] == '0' && e[1] == '\0');
    __atomic_store_n(&nurl__stash_on, on, __ATOMIC_RELAXED);
    return on;
}
__attribute__((noinline, cold))
static void nurl__stash_register(void) {
    nurl__stash_registered = 1;
#  ifdef NURL__STASH_PTHREAD
    pthread_once(&nurl__stash_once, nurl__stash_make_key);
    pthread_setspecific(nurl__stash_key, (void *)1);
#  endif
}
/* An empty control block of `kind` with its buffer, or NULL. */
NURL_TLS_FN void *nurl_stash_pop(long long kind) {
    if ((unsigned long long)kind >= NURL__STASH_KINDS) return NULL;
    int n = nurl__stash_n[kind];
    if (n == 0) return NULL;
    nurl__stash_n[kind] = n - 1;
    return nurl__stash[kind][n - 1];
}
/* Park the empty control block `ctl` (len 0) under `kind`: 1 when the
 * stash took it, 0 when the caller keeps it (kind full, stash off). */
NURL_TLS_FN long long nurl_stash_push(long long kind, void *ctl) {
    if (!ctl || (unsigned long long)kind >= NURL__STASH_KINDS) return 0;
    int on = __atomic_load_n(&nurl__stash_on, __ATOMIC_RELAXED);
    if (__builtin_expect(on < 0, 0)) on = nurl__stash_init();
    if (!on) return 0;
    int n = nurl__stash_n[kind];
    if (n >= NURL__STASH_DEPTH) return 0;
    if (__builtin_expect(!nurl__stash_registered, 0)) nurl__stash_register();
    nurl__stash[kind][n] = ctl;
    nurl__stash_n[kind] = n + 1;
    return 1;
}
#else
void *nurl_stash_pop(long long kind) { (void)kind; return NULL; }
long long nurl_stash_push(long long kind, void *ctl) { (void)kind; (void)ctl; return 0; }
#endif
void  nurl_memcpy(void *dst, const void *src, long long bytes) {
    /* Zero bytes touch nothing — not even a null source (an empty or
     * null string's bytes), which C's memcpy may not be handed. */
    if (bytes <= 0) return;
    memcpy(dst, src, (size_t)bytes);
}
/* Overlap-safe sibling of nurl_memcpy — use when dst/src can alias
 * (e.g. shifting the tail of a buffer over its head after consuming a
 * prefix). nurl_memcpy stays strict so ASan keeps flagging accidents. */
void  nurl_memmove(void *dst, const void *src, long long bytes) {
    if (bytes <= 0) return;
    memmove(dst, src, (size_t)bytes);
}
void  nurl_memset(void *dst, long long byte, long long bytes) {
    memset(dst, (int)byte, (size_t)bytes);
}

/* Read/write i64 at slot idx in a raw byte buffer (8-byte stride).
 * NULL base returns 0 / no-ops — F-arm payload-undef from `?T` patterns
 * can hand callers a NULL that would otherwise UBSan-trip on
 * "zero offset to null pointer". */
long long nurl_peek(const void *base, long long idx) {
    if (!base) return 0;
    return ((const long long*)base)[(size_t)idx];
}
void nurl_poke(void *base, long long idx, long long val) {
    if (!base) return;
    ((long long*)base)[(size_t)idx] = val;
}

/* 4-byte-stride typed accessors for packed binary buffers (e.g. the
 * float32 / int32 arrays that GPU kernels, image data, and wire formats
 * use). The 8-byte nurl_peek/poke above can't address a 4-byte array at
 * its natural stride; these can. Pure, dependency-free — they ship to
 * every target (no GPU required). i32 reads sign-extend; f32 round-trips
 * through the platform float so NURL's `f` (double) sees the widened
 * value and stores narrow it back. NULL base is a safe no-op / 0. */
int  nurl_peek_i32(const void *base, long long idx) {
    if (!base) return 0;
    return ((const int*)base)[(size_t)idx];
}
void nurl_poke_i32(void *base, long long idx, int val) {
    if (!base) return;
    ((int*)base)[(size_t)idx] = val;
}
double nurl_peek_f32(const void *base, long long idx) {
    if (!base) return 0.0;
    return (double)((const float*)base)[(size_t)idx];
}
void nurl_poke_f32(void *base, long long idx, double val) {
    if (!base) return;
    ((float*)base)[(size_t)idx] = (float)val;
}

/* High 64 bits of the unsigned 128-bit product a·b. The low half is
 * what NURL's own `*` already computes (wrapping i64 multiply), so this
 * one function completes the 64×64→128 multiply the language cannot
 * spell — the primitive every big-number hot path (Poly1305, curve25519,
 * P-256: the arithmetic under each TLS connection) is built from.
 * Without it those stacks are forced into small-radix limbs to keep
 * partial products inside 63 bits, at 2-4× the multiply count. LTO
 * inlines this to one `mul`/`umulh` instruction; the no-__int128
 * fallback is the same 32-bit-halves schoolbook nurl__mul_shift's
 * differential sweep already proves out. */
long long nurl_umulhi(long long a, long long b) {
#ifdef NURL_HAVE_U128
    return (long long)(uint64_t)(((nurl_u128)(uint64_t)a * (uint64_t)b) >> 64);
#else
    uint64_t a0 = (uint64_t)a & 0xffffffffULL, a1 = (uint64_t)a >> 32;
    uint64_t b0 = (uint64_t)b & 0xffffffffULL, b1 = (uint64_t)b >> 32;
    uint64_t p00 = a0 * b0, p01 = a0 * b1, p10 = a1 * b0, p11 = a1 * b1;
    uint64_t mid = (p00 >> 32) + (p01 & 0xffffffffULL) + (p10 & 0xffffffffULL);
    return (long long)(p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32));
#endif
}

/* Does this CPU have the x86-64-v3 feature set — AVX2, BMI2, FMA?
 *
 * This is the predicate behind the language's `simd` prefix: nurlc emits
 * a marked function twice, once for the baseline ISA and once with
 * x86-64-v3 target features, and the dispatcher it generates calls this
 * to pick between them. A load, a test and a perfectly-predicted branch
 * per call, against binaries that stay runnable everywhere — the reason
 * this exists instead of handing clang -march=native.
 *
 * Resolved once from a constructor so the common path never re-runs
 * cpuid. The lazy re-check covers the targets where constructors do not
 * run (freestanding, the unikernel): -1 means "never resolved", and the
 * first caller resolves it. Reads and writes of an int are atomic enough
 * for this — two threads racing both compute the same answer.
 *
 * Non-x86 answers 0, so a marked function's wide clone is simply never
 * reached; those targets are also expected to pass --no-cpu-dispatch, so
 * the clone is not emitted in the first place.
 *
 * The cpuid is written out by hand rather than via
 * __builtin_cpu_supports, which looks like a compiler builtin and is
 * not: it expands to a call into libgcc/compiler-rt for `__cpu_model`
 * and `__cpu_indicator_init`. runtime_core.c is the half of the runtime
 * that links against nolibc on a freestanding target, which has neither
 * — and the MSVC linker has neither either, so the first version of
 * this broke the unikernel symbol gate and the Windows build at once.
 * Four instructions inline owe nobody anything.
 *
 * The same probe answers the crypto tier (nurl_cpu_x86_aes below):
 * x86-64-v2 plus AES-NI and PCLMULQDQ, the feature set nurlc compiles
 * every function that uses a hardware crypto primitive with.
 *
 * And the VAES tier (nurl_cpu_x86_vaes): v3 plus the AES tier plus VAES
 * and VPCLMULQDQ, for the v256 crypto primitives; and the AVX-512 VAES
 * tier (nurl_cpu_x86_vaes512): that plus x86-64-v4, for the v512 ones.
 *
 * And the SHA tier (nurl_cpu_x86_sha): x86-64-v2 plus the SHA extensions
 * (SHA256RNDS2 / SHA256MSG1 / SHA256MSG2), for the nurl_v128_sha256*
 * primitives. It is NOT on the AES chain: Haswell to Cascade Lake have
 * AES-NI without SHA, and some Atoms SHA without AVX2.
 *
 * And the ADX tier (nurl_cpu_x86_adx): BMI2's MULX and ADX's ADCX / ADOX,
 * the flag-free widening multiply and the two add-with-carry instructions
 * that each carry through a flag of its own (CF / OF). nurl_mac_row runs
 * a row of a multi-precision multiply on them: two carry chains in
 * flight instead of one. General-purpose registers only, so there is no
 * OS state to check; Broadwell and later Intel, Zen and later AMD.
 *
 * And the IFMA tier (nurl_cpu_x86_ifma): x86-64-v4 plus AVX-512 IFMA
 * (VPMADD52LUQ / VPMADD52HUQ), for the nurl_v256_madd52* primitives —
 * a radix-2^52 multiply-accumulate, four limbs per instruction, that
 * std/rsa_mont's Montgomery multiply runs on. Not on the AES chain
 * either: Cannon Lake has IFMA without VAES.
 *
 * Eight environment variables can only ever take an answer AWAY, never
 * grant one the CPU lacks: NURL_CPU_V3=0 makes nurl_cpu_x86_v3 answer 0,
 * NURL_CPU_V4=0 does the same for nurl_cpu_x86_v4,
 * NURL_CPU_AES=0 does the same for nurl_cpu_x86_aes, NURL_CPU_VAES=0 for
 * nurl_cpu_x86_vaes, NURL_CPU_VAES512=0 for nurl_cpu_x86_vaes512 and
 * NURL_CPU_SHA=0 for nurl_cpu_x86_sha, NURL_CPU_ADX=0 for
 * nurl_cpu_x86_adx, NURL_CPU_IFMA=0 for nurl_cpu_x86_ifma (and each
 * tier goes with any it
 * contains). They exist so
 * one machine can run every clone and every fallback a marked function
 * has — the baseline clone, the AES clone without AVX2, the software
 * path a program takes on a CPU with no AES-NI at all — rather than
 * only the one its own CPUID picks. */
static int nurl__cpu_v3 = -1;
static int nurl__cpu_aes = -1;
static int nurl__cpu_vaes = -1;
static int nurl__cpu_vaes512 = -1;
static int nurl__cpu_sha = -1;
static int nurl__cpu_adx = -1;
static int nurl__cpu_ifma = -1;
static int nurl__cpu_v4 = -1;

#if (defined(__x86_64__) || defined(_M_X64)) && \
    (defined(__GNUC__) || defined(__clang__))

static void nurl__cpuid(unsigned leaf, unsigned sub, unsigned out[4]) {
    __asm__ __volatile__("cpuid"
                         : "=a"(out[0]), "=b"(out[1]), "=c"(out[2]),
                           "=d"(out[3])
                         : "a"(leaf), "c"(sub));
}

/* xgetbv(0). Spelled as its bytes because some assemblers this has to
 * pass through predate the mnemonic. */
static unsigned long long nurl__xcr0(void) {
    unsigned lo, hi;
    __asm__ __volatile__(".byte 0x0f, 0x01, 0xd0" : "=a"(lo), "=d"(hi) : "c"(0));
    return ((unsigned long long)hi << 32) | lo;
}

/* x86-64-v2 (SSE3, SSSE3, SSE4.1, SSE4.2, POPCNT, CMPXCHG16B — the
 * leaf-1 ECX bits 0, 9, 19, 20, 23, 13) plus AES-NI (25) and PCLMULQDQ
 * (1). All of it is SSE-state, which every x86-64 OS saves, so unlike
 * the v3 answer there is no XCR0 promise to check. */
static int nurl__cpu_aes_detect(void) {
    unsigned r[4];
    nurl__cpuid(0, 0, r);
    if (r[0] < 1) return 0;
    nurl__cpuid(1, 0, r);
    const unsigned need = (1u << 0) | (1u << 1) | (1u << 9) | (1u << 13) |
                          (1u << 19) | (1u << 20) | (1u << 23) | (1u << 25);
    return (r[2] & need) == need;
}

static void nurl__cpu_v3_detect(void) {
    unsigned r[4];
    nurl__cpuid(0, 0, r);
    if (r[0] < 7) { nurl__cpu_v3 = 0; return; }

    nurl__cpuid(1, 0, r);
    const unsigned ecx1 = r[2];
    /* OSXSAVE (bit 27) gates xgetbv itself — reading XCR0 without it is
     * a #UD, not a zero. All else that x86-64-v3 is, the wide clones are
     * compiled for: AVX (28), FMA (12), MOVBE (22) and F16C (29) from the
     * same word, and POPCNT (23) and SSE4.2 (20) of what comes before it. */
    const unsigned need1 = (1u << 12) | (1u << 20) | (1u << 22) | (1u << 23) |
                           (1u << 27) | (1u << 28) | (1u << 29);
    if ((ecx1 & need1) != need1) { nurl__cpu_v3 = 0; return; }

    /* The CPU having AVX2 is not enough: the OS must also be saving the
     * upper halves of the YMM registers across a context switch, or the
     * wide clone corrupts state instead of running faster. XCR0 bits 1
     * (SSE) and 2 (AVX) are that promise. This is the check
     * __builtin_cpu_supports was doing for us. */
    if ((nurl__xcr0() & 0x6) != 0x6) { nurl__cpu_v3 = 0; return; }

    /* LZCNT, which a CPU without it runs as BSR and answers wrongly instead
     * of trapping: a virtual machine may leave it out of what it shows. */
    nurl__cpuid(0x80000000u, 0, r);
    if (r[0] < 0x80000001u) { nurl__cpu_v3 = 0; return; }
    nurl__cpuid(0x80000001u, 0, r);
    if (!(r[2] & (1u << 5))) { nurl__cpu_v3 = 0; return; }

    /* BMI1 (3), AVX2 (5), BMI2 (8). */
    nurl__cpuid(7, 0, r);
    const unsigned need7 = (1u << 3) | (1u << 5) | (1u << 8);
    nurl__cpu_v3 = (r[1] & need7) == need7;
}

/* The VAES tier's own bits: leaf-7 ECX VAES (9) and VPCLMULQDQ (10).
 * Their 256-bit forms are VEX-encoded and need nothing past AVX2 — the
 * ZMM forms would need AVX-512 and its XCR0 bits, which this tier does
 * not use — so the rest of the tier is the v3 answer (YMM state saved
 * by the OS included) and the AES tier's. */
static int nurl__cpu_vaes_bits(void) {
    unsigned r[4];
    nurl__cpuid(0, 0, r);
    if (r[0] < 7) return 0;
    nurl__cpuid(7, 0, r);
    const unsigned need = (1u << 9) | (1u << 10);
    return (r[2] & need) == need;
}

/* The AVX-512 VAES tier: x86-64-v4 — leaf-7 EBX AVX512F (16), DQ (17),
 * CD (28), BW (30), VL (31) — on top of the VAES tier, and the OS saving
 * the opmask and the full ZMM state: XCR0 bits 5, 6, 7 beside SSE (1)
 * and AVX (2). The XCR0 read is safe here: the caller only asks after
 * the v3 answer, which checked OSXSAVE. */
static int nurl__cpu_avx512_bits(void) {
    unsigned r[4];
    nurl__cpuid(0, 0, r);
    if (r[0] < 7) return 0;
    nurl__cpuid(7, 0, r);
    const unsigned need = (1u << 16) | (1u << 17) | (1u << 28) | (1u << 30) | (1u << 31);
    if ((r[1] & need) != need) return 0;
    return (nurl__xcr0() & 0xe6) == 0xe6;
}

static int nurl__cpu_env_off(const char *name) {
    const char *e = getenv(name);
    return e && e[0] == '0' && e[1] == '\0';
}

/* The SHA tier: x86-64-v2 (the leaf-1 ECX bits the AES tier also needs,
 * minus AES-NI and PCLMULQDQ) and leaf-7 EBX SHA (29). SSE state only,
 * so there is no XCR0 promise to check. */
static int nurl__cpu_sha_detect(void) {
    unsigned r[4];
    nurl__cpuid(0, 0, r);
    if (r[0] < 7) return 0;
    nurl__cpuid(1, 0, r);
    const unsigned v2 = (1u << 0) | (1u << 9) | (1u << 13) | (1u << 19) |
                        (1u << 20) | (1u << 23);
    if ((r[2] & v2) != v2) return 0;
    nurl__cpuid(7, 0, r);
    return (r[1] & (1u << 29)) != 0;
}

/* The ADX tier: leaf-7 EBX BMI2 (8) and ADX (19). */
static int nurl__cpu_adx_detect(void) {
    unsigned r[4];
    nurl__cpuid(0, 0, r);
    if (r[0] < 7) return 0;
    nurl__cpuid(7, 0, r);
    const unsigned need = (1u << 8) | (1u << 19);
    return (r[1] & need) == need;
}

static void nurl__cpu_detect(void) {
    nurl__cpu_sha = nurl__cpu_sha_detect() && !nurl__cpu_env_off("NURL_CPU_SHA");
    nurl__cpu_adx = nurl__cpu_adx_detect() && !nurl__cpu_env_off("NURL_CPU_ADX");
    nurl__cpu_v3_detect();
    int aes = nurl__cpu_aes_detect();
    if (nurl__cpu_env_off("NURL_CPU_V3")) nurl__cpu_v3 = 0;
    if (nurl__cpu_env_off("NURL_CPU_AES")) aes = 0;
    /* After the two above: taking v3 or AES away takes the VAES tier
     * with it, since it contains both. */
    int vaes = nurl__cpu_v3 && aes && nurl__cpu_vaes_bits();
    if (nurl__cpu_env_off("NURL_CPU_VAES")) vaes = 0;
    int vaes512 = vaes && nurl__cpu_avx512_bits();
    if (nurl__cpu_env_off("NURL_CPU_VAES512")) vaes512 = 0;
    /* IFMA: x86-64-v4 (the same AVX-512 and XCR0 bits, asked only
     * after v3 — as above) plus leaf-7 EBX AVX512_IFMA (21). */
    int ifma = 0;
    if (nurl__cpu_v3 && nurl__cpu_avx512_bits()) {
        unsigned r[4];
        nurl__cpuid(7, 0, r);
        ifma = (r[1] & (1u << 21)) != 0;
    }
    if (nurl__cpu_env_off("NURL_CPU_IFMA")) ifma = 0;
    nurl__cpu_ifma = ifma;
    /* x86-64-v4 for `simd v4` clones: the AVX-512 bits and their XCR0
     * state on top of v3 (asked only after it, as above), so taking v3
     * away takes v4 with it. */
    int v4 = nurl__cpu_v3 && nurl__cpu_avx512_bits();
    if (nurl__cpu_env_off("NURL_CPU_V4")) v4 = 0;
    nurl__cpu_v4 = v4;
    nurl__cpu_aes = aes;
    nurl__cpu_vaes = vaes;
    nurl__cpu_vaes512 = vaes512;
}

#elif defined(__aarch64__) || defined(_M_ARM64)

/* AArch64: the crypto tier is the ARMv8 Cryptographic Extension's AES
 * half — AESE / AESD / AESMC / AESIMC and PMULL / PMULL2 (FEAT_AES +
 * FEAT_PMULL) — which nurlc lowers the same nurl_v128_aes* /
 * nurl_v128_clmul_* primitives to. Optional in the architecture (a
 * Cortex-A72 without the crypto licence lacks it: the Raspberry Pi 4),
 * present on every Apple Silicon and Graviton CPU. Asked of the OS where
 * there is one — user code may not read the ID registers itself on
 * macOS — and of ID_AA64ISAR0_EL1 directly on a freestanding target
 * (EL1 may read it; Linux also emulates the read at EL0). The x86 tiers
 * answer 0. */
#if defined(__APPLE__)
#include <sys/sysctl.h>
#elif defined(_WIN32)
/* kernel32's, declared rather than <windows.h> pulled in mid-file. */
__declspec(dllimport) int __stdcall IsProcessorFeaturePresent(unsigned long feature);
#elif defined(__linux__) && !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
#include <sys/auxv.h>
#elif defined(__FreeBSD__)
#include <sys/auxv.h>
#endif

static int nurl__cpu_arm_aes_detect(void) {
#if defined(__APPLE__)
    int aes = 0, pmull = 0;
    size_t n = sizeof aes;
    /* macOS 12 and later name the features; before that the keys are
     * absent, and every Apple Silicon CPU has both. */
    if (sysctlbyname("hw.optional.arm.FEAT_AES", &aes, &n, 0, 0) != 0) return 1;
    n = sizeof pmull;
    if (sysctlbyname("hw.optional.arm.FEAT_PMULL", &pmull, &n, 0, 0) != 0) return aes != 0;
    return aes != 0 && pmull != 0;
#elif defined(_WIN32)
    /* PF_ARM_V8_CRYPTO_INSTRUCTIONS_AVAILABLE: AES, PMULL, SHA1, SHA2. */
    return IsProcessorFeaturePresent(30) != 0;
#elif defined(__linux__) && !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
    /* HWCAP_AES (bit 3) and HWCAP_PMULL (bit 4). */
    unsigned long hw = getauxval(AT_HWCAP);
    return (hw & (1ul << 3)) && (hw & (1ul << 4));
#elif defined(__FreeBSD__)
    unsigned long hw = 0;
    if (elf_aux_info(AT_HWCAP, &hw, sizeof hw) != 0) return 0;
    return (hw & (1ul << 3)) && (hw & (1ul << 4));
#elif defined(__GNUC__) || defined(__clang__)
    /* ID_AA64ISAR0_EL1.AES, bits 7:4: 1 = AES, 2 = AES and PMULL. */
    unsigned long long isar0;
    __asm__ __volatile__("mrs %0, ID_AA64ISAR0_EL1" : "=r"(isar0));
    return ((isar0 >> 4) & 0xf) >= 2;
#else
    return 0;
#endif
}

/* FEAT_SHA256: SHA256H / SHA256H2 / SHA256SU0 / SHA256SU1. */
static int nurl__cpu_arm_sha2_detect(void) {
#if defined(__APPLE__)
    int sha = 0;
    size_t n = sizeof sha;
    /* Absent before macOS 12; every Apple Silicon CPU has it. */
    if (sysctlbyname("hw.optional.arm.FEAT_SHA256", &sha, &n, 0, 0) != 0) return 1;
    return sha != 0;
#elif defined(_WIN32)
    /* PF_ARM_V8_CRYPTO_INSTRUCTIONS_AVAILABLE: AES, PMULL, SHA1, SHA2. */
    return IsProcessorFeaturePresent(30) != 0;
#elif defined(__linux__) && !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
    /* HWCAP_SHA2 (bit 6). */
    return (getauxval(AT_HWCAP) & (1ul << 6)) != 0;
#elif defined(__FreeBSD__)
    unsigned long hw = 0;
    if (elf_aux_info(AT_HWCAP, &hw, sizeof hw) != 0) return 0;
    return (hw & (1ul << 6)) != 0;
#elif defined(__GNUC__) || defined(__clang__)
    /* ID_AA64ISAR0_EL1.SHA2, bits 15:12: 1 = SHA-256, 2 = and SHA-512. */
    unsigned long long isar0;
    __asm__ __volatile__("mrs %0, ID_AA64ISAR0_EL1" : "=r"(isar0));
    return ((isar0 >> 12) & 0xf) >= 1;
#else
    return 0;
#endif
}

static int nurl__cpu_env_off(const char *name) {
    const char *e = getenv(name);
    return e && e[0] == '0' && e[1] == '\0';
}

static void nurl__cpu_detect(void) {
    nurl__cpu_v3 = 0;
    nurl__cpu_vaes = 0;
    nurl__cpu_vaes512 = 0;
    nurl__cpu_aes = nurl__cpu_arm_aes_detect() && !nurl__cpu_env_off("NURL_CPU_AES");
    nurl__cpu_sha = nurl__cpu_arm_sha2_detect() && !nurl__cpu_env_off("NURL_CPU_SHA");
    nurl__cpu_adx = 0;
    nurl__cpu_ifma = 0;
    nurl__cpu_v4 = 0;
}

#else

static void nurl__cpu_detect(void) { nurl__cpu_v3 = 0; nurl__cpu_aes = 0; nurl__cpu_vaes = 0; nurl__cpu_vaes512 = 0; nurl__cpu_sha = 0; nurl__cpu_adx = 0; nurl__cpu_ifma = 0; nurl__cpu_v4 = 0; }

#endif

#if defined(__GNUC__) || defined(__clang__)
__attribute__((constructor)) static void nurl__cpu_ctor(void) {
    nurl__cpu_detect();
}
#endif

int nurl_cpu_x86_v3(void) {
    if (nurl__cpu_v3 < 0) nurl__cpu_detect();
    return nurl__cpu_v3;
}

/* Does this CPU have x86-64-v4 — x86-64-v3 plus AVX-512 F/BW/CD/DQ/VL,
 * with the OS saving the opmask and ZMM state? The dispatcher of a
 * `simd v4 @` function asks it before the v3 answer and picks the
 * `.x86v4` clone on 1: Skylake-SP, Ice Lake and later Intel server
 * parts, Zen 4 and later AMD. NURL_CPU_V4=0 takes it away, and so does
 * NURL_CPU_V3=0. */
int nurl_cpu_x86_v4(void) {
    if (nurl__cpu_v4 < 0) nurl__cpu_detect();
    return nurl__cpu_v4;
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
int nurl_cpu_x86_aes(void) {
    if (nurl__cpu_aes < 0) nurl__cpu_detect();
    return nurl__cpu_aes;
}

/* Does this CPU have the AArch64 crypto tier — FEAT_AES and FEAT_PMULL
 * (above)? The gate and nurl_cpu_has_aes of a module nurlc built for
 * AArch64 ask this, as an x86-64 module's ask nurl_cpu_x86_aes; the
 * same cache answers both, so NURL_CPU_AES=0 takes either away. */
int nurl_cpu_arm_aes(void) {
    if (nurl__cpu_aes < 0) nurl__cpu_detect();
    return nurl__cpu_aes;
}

/* Does this CPU have the AArch64 SHA tier — FEAT_SHA256 (above)? The
 * gate and nurl_cpu_has_sha_arm of a module nurlc built for AArch64 ask
 * this, as an x86-64 module's nurl_cpu_has_sha asks nurl_cpu_x86_sha;
 * the same cache answers both, so NURL_CPU_SHA=0 takes either away. */
int nurl_cpu_arm_sha2(void) {
    if (nurl__cpu_sha < 0) nurl__cpu_detect();
    return nurl__cpu_sha;
}

/* Does this CPU have the VAES tier — x86-64-v3 + AES-NI + PCLMULQDQ +
 * VAES + VPCLMULQDQ, the feature set nurlc compiles every function that
 * uses a v256 crypto primitive (nurl_v256_aes*, nurl_v256_clmul_*) with?
 * Ice Lake, Tiger Lake, Alder Lake and later Intel, Zen 3 and later AMD.
 * `readnone` to nurlc, like the AES answer. NURL_CPU_VAES=0 takes it
 * away (and NURL_CPU_V3=0 or NURL_CPU_AES=0 does too). */
int nurl_cpu_x86_vaes(void) {
    if (nurl__cpu_vaes < 0) nurl__cpu_detect();
    return nurl__cpu_vaes;
}

/* Does this CPU have the AVX-512 VAES tier — the VAES tier plus
 * x86-64-v4 (AVX-512 F/BW/CD/DQ/VL, with the OS saving ZMM state) — the
 * feature set of every function that uses a v512 crypto primitive
 * (nurl_v512_aes*, nurl_v512_clmul_*)? Ice Lake server, Sapphire Rapids
 * and later Intel, Zen 4 and later AMD. NURL_CPU_VAES512=0 takes it
 * away, and so does anything that takes the VAES tier away. */
int nurl_cpu_x86_vaes512(void) {
    if (nurl__cpu_vaes512 < 0) nurl__cpu_detect();
    return nurl__cpu_vaes512;
}

/* Does this CPU have the SHA tier — x86-64-v2 + the SHA extensions, the
 * feature set nurlc compiles every function that uses a nurl_v128_sha256*
 * primitive with? Goldmont, Ice Lake and later Intel, every Zen. Not on
 * the AES chain (above). `readnone` to nurlc, like the AES answer.
 * NURL_CPU_SHA=0 takes it away. */
int nurl_cpu_x86_sha(void) {
    if (nurl__cpu_sha < 0) nurl__cpu_detect();
    return nurl__cpu_sha;
}

/* Does this CPU have the ADX tier — BMI2 (MULX) and ADX (ADCX / ADOX)?
 * Broadwell and later Intel, Zen and later AMD. Unlike the crypto tiers
 * it has no gate: nurl_mac_row asks it itself and takes its portable
 * loop on a CPU without it. `readnone` to nurlc, like the AES answer.
 * NURL_CPU_ADX=0 takes it away. */
int nurl_cpu_x86_adx(void) {
    if (nurl__cpu_adx < 0) nurl__cpu_detect();
    return nurl__cpu_adx;
}

/* ── generated by tools/gen_rsa_adx16.py — do not edit by hand ── */
/* RSA-2048's 16-limb CRT halves on the ADX tier: a Montgomery square and
 * multiply as one straight-line block each (tools/gen_rsa_adx16.py says
 * how they are built). t holds 33 words: on return t[16..32) plus t[32]
 * as the bit above is x·y·R^-1 before the final conditional subtract —
 * exactly what std/rsa_mont.nu's rows leave for __rm_final. 1 when the
 * kernel ran; 0 on a CPU without BMI2 + ADX (or NURL_CPU_ADX=0) and on
 * every other target, where the caller keeps its rows. Constant time: no
 * branch, and every address depends on the indices alone. */
#if (defined(__x86_64__) || defined(_M_X64)) && (defined(__GNUC__) || defined(__clang__))
int nurl_rsa16_sqrm_adx(unsigned long long *t, const unsigned long long *a,
                        const unsigned long long *m, unsigned long long n0) {
    if (!nurl_cpu_x86_adx()) return 0;
    const unsigned long long *aslot = a, *mslot = m;
    unsigned long long w0, w1, w2, w3, w4, w5, w6, w7, lo, hi, cb;
    const unsigned long long *src;
    __asm__ volatile(
        "mov %13, %11\n\t"
        "mov 0(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 8(%11), %8, %0\n\t"
        "mov %8, 8(%12)\n\t"
        "mulx 16(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 16(%12)\n\t"
        "mulx 24(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 24(%12)\n\t"
        "mulx 32(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 32(%12)\n\t"
        "mulx 40(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 48(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 56(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 64(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "adcx %10, %0\n\t"
        "adox %10, %0\n\t"
        "mov %0, 128(%12)\n\t"
        "mov 8(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 24(%12), %8\n\t"
        "mov %8, 24(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 32(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 32(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 40(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 48(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 56(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 136(%12)\n\t"
        "mov 16(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 24(%11), %8, %0\n\t"
        "adcx 40(%12), %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 32(%11), %8, %1\n\t"
        "adcx 48(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 40(%11), %8, %0\n\t"
        "adcx 56(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 48(%11), %8, %1\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 56(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 64(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "adcx %10, %0\n\t"
        "adox %10, %0\n\t"
        "mov %0, 144(%12)\n\t"
        "mov 24(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 56(%12), %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 152(%12)\n\t"
        "mov 32(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 40(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 48(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 56(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 64(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "adcx %10, %0\n\t"
        "adox %10, %0\n\t"
        "mov %0, 160(%12)\n\t"
        "mov 40(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 168(%12)\n\t"
        "mov 48(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 56(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 64(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "adcx %10, %0\n\t"
        "adox %10, %0\n\t"
        "mov %0, 176(%12)\n\t"
        "mov 56(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 184(%12)\n\t"
        "mov 64(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "adcx %10, %0\n\t"
        "adox %10, %0\n\t"
        "mov %0, 192(%12)\n\t"
        "mov 72(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 200(%12)\n\t"
        "mov 80(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx 200(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 200(%12)\n\t"
        "adcx %10, %0\n\t"
        "adox %10, %0\n\t"
        "mov %0, 208(%12)\n\t"
        "mov 88(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 184(%12), %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 200(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 200(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 208(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 208(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 216(%12)\n\t"
        "mov 96(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx 200(%12), %8\n\t"
        "mov %8, 200(%12)\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx 208(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 208(%12)\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx 216(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 216(%12)\n\t"
        "adcx %10, %0\n\t"
        "adox %10, %0\n\t"
        "mov %0, 224(%12)\n\t"
        "mov 104(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 216(%12), %8\n\t"
        "mov %8, 216(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 224(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 224(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 232(%12)\n\t"
        "mov 112(%11), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx 232(%12), %8\n\t"
        "mov %8, 232(%12)\n\t"
        "adcx %10, %0\n\t"
        "adox %10, %0\n\t"
        "mov %0, 240(%12)\n\t"
        "movq $0, 0(%12)\n\t"
        "movq $0, 248(%12)\n\t"
        "xor %10, %10\n\t"
        "xor %5, %5\n\t"
        "mov 0(%12), %2\n\t"
        "mov 8(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 0(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 0(%12)\n\t"
        "mov %3, 8(%12)\n\t"
        "mov 16(%12), %2\n\t"
        "mov 24(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 8(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 16(%12)\n\t"
        "mov %3, 24(%12)\n\t"
        "mov 32(%12), %2\n\t"
        "mov 40(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 16(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 32(%12)\n\t"
        "mov %3, 40(%12)\n\t"
        "mov 48(%12), %2\n\t"
        "mov 56(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 24(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 48(%12)\n\t"
        "mov %3, 56(%12)\n\t"
        "mov 64(%12), %2\n\t"
        "mov 72(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 32(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 64(%12)\n\t"
        "mov %3, 72(%12)\n\t"
        "mov 80(%12), %2\n\t"
        "mov 88(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 40(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 80(%12)\n\t"
        "mov %3, 88(%12)\n\t"
        "mov 96(%12), %2\n\t"
        "mov 104(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 48(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 96(%12)\n\t"
        "mov %3, 104(%12)\n\t"
        "mov 112(%12), %2\n\t"
        "mov 120(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 56(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 112(%12)\n\t"
        "mov %3, 120(%12)\n\t"
        "mov 128(%12), %2\n\t"
        "mov 136(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 64(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 128(%12)\n\t"
        "mov %3, 136(%12)\n\t"
        "mov 144(%12), %2\n\t"
        "mov 152(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 72(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 144(%12)\n\t"
        "mov %3, 152(%12)\n\t"
        "mov 160(%12), %2\n\t"
        "mov 168(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 80(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 160(%12)\n\t"
        "mov %3, 168(%12)\n\t"
        "mov 176(%12), %2\n\t"
        "mov 184(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 88(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 176(%12)\n\t"
        "mov %3, 184(%12)\n\t"
        "mov 192(%12), %2\n\t"
        "mov 200(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 96(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 192(%12)\n\t"
        "mov %3, 200(%12)\n\t"
        "mov 208(%12), %2\n\t"
        "mov 216(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 104(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 208(%12)\n\t"
        "mov %3, 216(%12)\n\t"
        "mov 224(%12), %2\n\t"
        "mov 232(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 112(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 224(%12)\n\t"
        "mov %3, 232(%12)\n\t"
        "mov 240(%12), %2\n\t"
        "mov 248(%12), %3\n\t"
        "mov %3, %4\n\t"
        "shld $1, %2, %3\n\t"
        "shld $1, %10, %2\n\t"
        "mov %4, %10\n\t"
        "mov 120(%11), %%rdx\n\t"
        "mulx %%rdx, %8, %9\n\t"
        "add %8, %2\n\t"
        "adc %9, %3\n\t"
        "mov $0, %6\n\t"
        "adc $0, %6\n\t"
        "add %5, %2\n\t"
        "adc $0, %3\n\t"
        "adc $0, %6\n\t"
        "mov %6, %5\n\t"
        "mov %2, 240(%12)\n\t"
        "mov %3, 248(%12)\n\t"
        "mov %14, %11\n\t"
        "movq $0, 256(%12)\n\t"
        "mov 0(%12), %0\n\t"
        "mov 8(%12), %1\n\t"
        "mov 16(%12), %2\n\t"
        "mov 24(%12), %3\n\t"
        "mov 32(%12), %4\n\t"
        "mov 40(%12), %5\n\t"
        "mov 48(%12), %6\n\t"
        "mov 56(%12), %7\n\t"
        "xor %10, %10\n\t"
        "mov %0, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 0(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %9\n\t"
        "adcx %8, %0\n\t"
        "adox %9, %1\n\t"
        "mulx 8(%11), %8, %9\n\t"
        "adcx %8, %1\n\t"
        "adox %9, %2\n\t"
        "mulx 16(%11), %8, %9\n\t"
        "adcx %8, %2\n\t"
        "adox %9, %3\n\t"
        "mulx 24(%11), %8, %9\n\t"
        "adcx %8, %3\n\t"
        "adox %9, %4\n\t"
        "mulx 32(%11), %8, %9\n\t"
        "adcx %8, %4\n\t"
        "adox %9, %5\n\t"
        "mulx 40(%11), %8, %9\n\t"
        "adcx %8, %5\n\t"
        "adox %9, %6\n\t"
        "mulx 48(%11), %8, %9\n\t"
        "adcx %8, %6\n\t"
        "adox %9, %7\n\t"
        "mulx 56(%11), %8, %9\n\t"
        "adcx %8, %7\n\t"
        "mov $0, %8\n\t"
        "adox %8, %9\n\t"
        "adcx %8, %9\n\t"
        "xor %8, %8\n\t"
        "adcx 64(%12), %9\n\t"
        "adox %10, %9\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %1, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 8(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx %8, %1\n\t"
        "adox %0, %2\n\t"
        "mulx 8(%11), %8, %0\n\t"
        "adcx %8, %2\n\t"
        "adox %0, %3\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx %8, %3\n\t"
        "adox %0, %4\n\t"
        "mulx 24(%11), %8, %0\n\t"
        "adcx %8, %4\n\t"
        "adox %0, %5\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx %8, %5\n\t"
        "adox %0, %6\n\t"
        "mulx 40(%11), %8, %0\n\t"
        "adcx %8, %6\n\t"
        "adox %0, %7\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx %8, %7\n\t"
        "adox %0, %9\n\t"
        "mulx 56(%11), %8, %0\n\t"
        "adcx %8, %9\n\t"
        "mov $0, %8\n\t"
        "adox %8, %0\n\t"
        "adcx %8, %0\n\t"
        "xor %8, %8\n\t"
        "adcx 72(%12), %0\n\t"
        "adox %10, %0\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %2, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 16(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %1\n\t"
        "adcx %8, %2\n\t"
        "adox %1, %3\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx %8, %3\n\t"
        "adox %1, %4\n\t"
        "mulx 16(%11), %8, %1\n\t"
        "adcx %8, %4\n\t"
        "adox %1, %5\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx %8, %5\n\t"
        "adox %1, %6\n\t"
        "mulx 32(%11), %8, %1\n\t"
        "adcx %8, %6\n\t"
        "adox %1, %7\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx %8, %7\n\t"
        "adox %1, %9\n\t"
        "mulx 48(%11), %8, %1\n\t"
        "adcx %8, %9\n\t"
        "adox %1, %0\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx %8, %0\n\t"
        "mov $0, %8\n\t"
        "adox %8, %1\n\t"
        "adcx %8, %1\n\t"
        "xor %8, %8\n\t"
        "adcx 80(%12), %1\n\t"
        "adox %10, %1\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %3, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 24(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %2\n\t"
        "adcx %8, %3\n\t"
        "adox %2, %4\n\t"
        "mulx 8(%11), %8, %2\n\t"
        "adcx %8, %4\n\t"
        "adox %2, %5\n\t"
        "mulx 16(%11), %8, %2\n\t"
        "adcx %8, %5\n\t"
        "adox %2, %6\n\t"
        "mulx 24(%11), %8, %2\n\t"
        "adcx %8, %6\n\t"
        "adox %2, %7\n\t"
        "mulx 32(%11), %8, %2\n\t"
        "adcx %8, %7\n\t"
        "adox %2, %9\n\t"
        "mulx 40(%11), %8, %2\n\t"
        "adcx %8, %9\n\t"
        "adox %2, %0\n\t"
        "mulx 48(%11), %8, %2\n\t"
        "adcx %8, %0\n\t"
        "adox %2, %1\n\t"
        "mulx 56(%11), %8, %2\n\t"
        "adcx %8, %1\n\t"
        "mov $0, %8\n\t"
        "adox %8, %2\n\t"
        "adcx %8, %2\n\t"
        "xor %8, %8\n\t"
        "adcx 88(%12), %2\n\t"
        "adox %10, %2\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %4, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 32(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %3\n\t"
        "adcx %8, %4\n\t"
        "adox %3, %5\n\t"
        "mulx 8(%11), %8, %3\n\t"
        "adcx %8, %5\n\t"
        "adox %3, %6\n\t"
        "mulx 16(%11), %8, %3\n\t"
        "adcx %8, %6\n\t"
        "adox %3, %7\n\t"
        "mulx 24(%11), %8, %3\n\t"
        "adcx %8, %7\n\t"
        "adox %3, %9\n\t"
        "mulx 32(%11), %8, %3\n\t"
        "adcx %8, %9\n\t"
        "adox %3, %0\n\t"
        "mulx 40(%11), %8, %3\n\t"
        "adcx %8, %0\n\t"
        "adox %3, %1\n\t"
        "mulx 48(%11), %8, %3\n\t"
        "adcx %8, %1\n\t"
        "adox %3, %2\n\t"
        "mulx 56(%11), %8, %3\n\t"
        "adcx %8, %2\n\t"
        "mov $0, %8\n\t"
        "adox %8, %3\n\t"
        "adcx %8, %3\n\t"
        "xor %8, %8\n\t"
        "adcx 96(%12), %3\n\t"
        "adox %10, %3\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %5, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 40(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %4\n\t"
        "adcx %8, %5\n\t"
        "adox %4, %6\n\t"
        "mulx 8(%11), %8, %4\n\t"
        "adcx %8, %6\n\t"
        "adox %4, %7\n\t"
        "mulx 16(%11), %8, %4\n\t"
        "adcx %8, %7\n\t"
        "adox %4, %9\n\t"
        "mulx 24(%11), %8, %4\n\t"
        "adcx %8, %9\n\t"
        "adox %4, %0\n\t"
        "mulx 32(%11), %8, %4\n\t"
        "adcx %8, %0\n\t"
        "adox %4, %1\n\t"
        "mulx 40(%11), %8, %4\n\t"
        "adcx %8, %1\n\t"
        "adox %4, %2\n\t"
        "mulx 48(%11), %8, %4\n\t"
        "adcx %8, %2\n\t"
        "adox %4, %3\n\t"
        "mulx 56(%11), %8, %4\n\t"
        "adcx %8, %3\n\t"
        "mov $0, %8\n\t"
        "adox %8, %4\n\t"
        "adcx %8, %4\n\t"
        "xor %8, %8\n\t"
        "adcx 104(%12), %4\n\t"
        "adox %10, %4\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %6, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 48(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %5\n\t"
        "adcx %8, %6\n\t"
        "adox %5, %7\n\t"
        "mulx 8(%11), %8, %5\n\t"
        "adcx %8, %7\n\t"
        "adox %5, %9\n\t"
        "mulx 16(%11), %8, %5\n\t"
        "adcx %8, %9\n\t"
        "adox %5, %0\n\t"
        "mulx 24(%11), %8, %5\n\t"
        "adcx %8, %0\n\t"
        "adox %5, %1\n\t"
        "mulx 32(%11), %8, %5\n\t"
        "adcx %8, %1\n\t"
        "adox %5, %2\n\t"
        "mulx 40(%11), %8, %5\n\t"
        "adcx %8, %2\n\t"
        "adox %5, %3\n\t"
        "mulx 48(%11), %8, %5\n\t"
        "adcx %8, %3\n\t"
        "adox %5, %4\n\t"
        "mulx 56(%11), %8, %5\n\t"
        "adcx %8, %4\n\t"
        "mov $0, %8\n\t"
        "adox %8, %5\n\t"
        "adcx %8, %5\n\t"
        "xor %8, %8\n\t"
        "adcx 112(%12), %5\n\t"
        "adox %10, %5\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %7, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 56(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %6\n\t"
        "adcx %8, %7\n\t"
        "adox %6, %9\n\t"
        "mulx 8(%11), %8, %6\n\t"
        "adcx %8, %9\n\t"
        "adox %6, %0\n\t"
        "mulx 16(%11), %8, %6\n\t"
        "adcx %8, %0\n\t"
        "adox %6, %1\n\t"
        "mulx 24(%11), %8, %6\n\t"
        "adcx %8, %1\n\t"
        "adox %6, %2\n\t"
        "mulx 32(%11), %8, %6\n\t"
        "adcx %8, %2\n\t"
        "adox %6, %3\n\t"
        "mulx 40(%11), %8, %6\n\t"
        "adcx %8, %3\n\t"
        "adox %6, %4\n\t"
        "mulx 48(%11), %8, %6\n\t"
        "adcx %8, %4\n\t"
        "adox %6, %5\n\t"
        "mulx 56(%11), %8, %6\n\t"
        "adcx %8, %5\n\t"
        "mov $0, %8\n\t"
        "adox %8, %6\n\t"
        "adcx %8, %6\n\t"
        "xor %8, %8\n\t"
        "adcx 120(%12), %6\n\t"
        "adox %10, %6\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 0(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %7\n\t"
        "adcx %8, %9\n\t"
        "adox %7, %0\n\t"
        "mulx 72(%11), %8, %7\n\t"
        "adcx %8, %0\n\t"
        "adox %7, %1\n\t"
        "mulx 80(%11), %8, %7\n\t"
        "adcx %8, %1\n\t"
        "adox %7, %2\n\t"
        "mulx 88(%11), %8, %7\n\t"
        "adcx %8, %2\n\t"
        "adox %7, %3\n\t"
        "mulx 96(%11), %8, %7\n\t"
        "adcx %8, %3\n\t"
        "adox %7, %4\n\t"
        "mulx 104(%11), %8, %7\n\t"
        "adcx %8, %4\n\t"
        "adox %7, %5\n\t"
        "mulx 112(%11), %8, %7\n\t"
        "adcx %8, %5\n\t"
        "adox %7, %6\n\t"
        "mulx 120(%11), %8, %7\n\t"
        "adcx %8, %6\n\t"
        "mov $0, %8\n\t"
        "adox %8, %7\n\t"
        "adcx %8, %7\n\t"
        "mov %9, 64(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 128(%12), %7\n\t"
        "adox %10, %7\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 8(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %9\n\t"
        "adcx %8, %0\n\t"
        "adox %9, %1\n\t"
        "mulx 72(%11), %8, %9\n\t"
        "adcx %8, %1\n\t"
        "adox %9, %2\n\t"
        "mulx 80(%11), %8, %9\n\t"
        "adcx %8, %2\n\t"
        "adox %9, %3\n\t"
        "mulx 88(%11), %8, %9\n\t"
        "adcx %8, %3\n\t"
        "adox %9, %4\n\t"
        "mulx 96(%11), %8, %9\n\t"
        "adcx %8, %4\n\t"
        "adox %9, %5\n\t"
        "mulx 104(%11), %8, %9\n\t"
        "adcx %8, %5\n\t"
        "adox %9, %6\n\t"
        "mulx 112(%11), %8, %9\n\t"
        "adcx %8, %6\n\t"
        "adox %9, %7\n\t"
        "mulx 120(%11), %8, %9\n\t"
        "adcx %8, %7\n\t"
        "mov $0, %8\n\t"
        "adox %8, %9\n\t"
        "adcx %8, %9\n\t"
        "mov %0, 72(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 136(%12), %9\n\t"
        "adox %10, %9\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 16(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx %8, %1\n\t"
        "adox %0, %2\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx %8, %2\n\t"
        "adox %0, %3\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx %8, %3\n\t"
        "adox %0, %4\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx %8, %4\n\t"
        "adox %0, %5\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx %8, %5\n\t"
        "adox %0, %6\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx %8, %6\n\t"
        "adox %0, %7\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx %8, %7\n\t"
        "adox %0, %9\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx %8, %9\n\t"
        "mov $0, %8\n\t"
        "adox %8, %0\n\t"
        "adcx %8, %0\n\t"
        "mov %1, 80(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 144(%12), %0\n\t"
        "adox %10, %0\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 24(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %1\n\t"
        "adcx %8, %2\n\t"
        "adox %1, %3\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx %8, %3\n\t"
        "adox %1, %4\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx %8, %4\n\t"
        "adox %1, %5\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx %8, %5\n\t"
        "adox %1, %6\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx %8, %6\n\t"
        "adox %1, %7\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx %8, %7\n\t"
        "adox %1, %9\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx %8, %9\n\t"
        "adox %1, %0\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx %8, %0\n\t"
        "mov $0, %8\n\t"
        "adox %8, %1\n\t"
        "adcx %8, %1\n\t"
        "mov %2, 88(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 152(%12), %1\n\t"
        "adox %10, %1\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 32(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %2\n\t"
        "adcx %8, %3\n\t"
        "adox %2, %4\n\t"
        "mulx 72(%11), %8, %2\n\t"
        "adcx %8, %4\n\t"
        "adox %2, %5\n\t"
        "mulx 80(%11), %8, %2\n\t"
        "adcx %8, %5\n\t"
        "adox %2, %6\n\t"
        "mulx 88(%11), %8, %2\n\t"
        "adcx %8, %6\n\t"
        "adox %2, %7\n\t"
        "mulx 96(%11), %8, %2\n\t"
        "adcx %8, %7\n\t"
        "adox %2, %9\n\t"
        "mulx 104(%11), %8, %2\n\t"
        "adcx %8, %9\n\t"
        "adox %2, %0\n\t"
        "mulx 112(%11), %8, %2\n\t"
        "adcx %8, %0\n\t"
        "adox %2, %1\n\t"
        "mulx 120(%11), %8, %2\n\t"
        "adcx %8, %1\n\t"
        "mov $0, %8\n\t"
        "adox %8, %2\n\t"
        "adcx %8, %2\n\t"
        "mov %3, 96(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 160(%12), %2\n\t"
        "adox %10, %2\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 40(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %3\n\t"
        "adcx %8, %4\n\t"
        "adox %3, %5\n\t"
        "mulx 72(%11), %8, %3\n\t"
        "adcx %8, %5\n\t"
        "adox %3, %6\n\t"
        "mulx 80(%11), %8, %3\n\t"
        "adcx %8, %6\n\t"
        "adox %3, %7\n\t"
        "mulx 88(%11), %8, %3\n\t"
        "adcx %8, %7\n\t"
        "adox %3, %9\n\t"
        "mulx 96(%11), %8, %3\n\t"
        "adcx %8, %9\n\t"
        "adox %3, %0\n\t"
        "mulx 104(%11), %8, %3\n\t"
        "adcx %8, %0\n\t"
        "adox %3, %1\n\t"
        "mulx 112(%11), %8, %3\n\t"
        "adcx %8, %1\n\t"
        "adox %3, %2\n\t"
        "mulx 120(%11), %8, %3\n\t"
        "adcx %8, %2\n\t"
        "mov $0, %8\n\t"
        "adox %8, %3\n\t"
        "adcx %8, %3\n\t"
        "mov %4, 104(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 168(%12), %3\n\t"
        "adox %10, %3\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 48(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %4\n\t"
        "adcx %8, %5\n\t"
        "adox %4, %6\n\t"
        "mulx 72(%11), %8, %4\n\t"
        "adcx %8, %6\n\t"
        "adox %4, %7\n\t"
        "mulx 80(%11), %8, %4\n\t"
        "adcx %8, %7\n\t"
        "adox %4, %9\n\t"
        "mulx 88(%11), %8, %4\n\t"
        "adcx %8, %9\n\t"
        "adox %4, %0\n\t"
        "mulx 96(%11), %8, %4\n\t"
        "adcx %8, %0\n\t"
        "adox %4, %1\n\t"
        "mulx 104(%11), %8, %4\n\t"
        "adcx %8, %1\n\t"
        "adox %4, %2\n\t"
        "mulx 112(%11), %8, %4\n\t"
        "adcx %8, %2\n\t"
        "adox %4, %3\n\t"
        "mulx 120(%11), %8, %4\n\t"
        "adcx %8, %3\n\t"
        "mov $0, %8\n\t"
        "adox %8, %4\n\t"
        "adcx %8, %4\n\t"
        "mov %5, 112(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 176(%12), %4\n\t"
        "adox %10, %4\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 56(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %5\n\t"
        "adcx %8, %6\n\t"
        "adox %5, %7\n\t"
        "mulx 72(%11), %8, %5\n\t"
        "adcx %8, %7\n\t"
        "adox %5, %9\n\t"
        "mulx 80(%11), %8, %5\n\t"
        "adcx %8, %9\n\t"
        "adox %5, %0\n\t"
        "mulx 88(%11), %8, %5\n\t"
        "adcx %8, %0\n\t"
        "adox %5, %1\n\t"
        "mulx 96(%11), %8, %5\n\t"
        "adcx %8, %1\n\t"
        "adox %5, %2\n\t"
        "mulx 104(%11), %8, %5\n\t"
        "adcx %8, %2\n\t"
        "adox %5, %3\n\t"
        "mulx 112(%11), %8, %5\n\t"
        "adcx %8, %3\n\t"
        "adox %5, %4\n\t"
        "mulx 120(%11), %8, %5\n\t"
        "adcx %8, %4\n\t"
        "mov $0, %8\n\t"
        "adox %8, %5\n\t"
        "adcx %8, %5\n\t"
        "mov %6, 120(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 184(%12), %5\n\t"
        "adox %10, %5\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %7, 128(%12)\n\t"
        "mov %9, 136(%12)\n\t"
        "mov %0, 144(%12)\n\t"
        "mov %1, 152(%12)\n\t"
        "mov %2, 160(%12)\n\t"
        "mov %3, 168(%12)\n\t"
        "mov %4, 176(%12)\n\t"
        "mov %5, 184(%12)\n\t"
        "add %10, 192(%12)\n\t"
        "adcq $0, 200(%12)\n\t"
        "adcq $0, 208(%12)\n\t"
        "adcq $0, 216(%12)\n\t"
        "adcq $0, 224(%12)\n\t"
        "adcq $0, 232(%12)\n\t"
        "adcq $0, 240(%12)\n\t"
        "adcq $0, 248(%12)\n\t"
        "adcq $0, 256(%12)\n\t"
        "mov 64(%12), %7\n\t"
        "mov 72(%12), %9\n\t"
        "mov 80(%12), %0\n\t"
        "mov 88(%12), %1\n\t"
        "mov 96(%12), %2\n\t"
        "mov 104(%12), %3\n\t"
        "mov 112(%12), %4\n\t"
        "mov 120(%12), %5\n\t"
        "xor %10, %10\n\t"
        "mov %7, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 64(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %6\n\t"
        "adcx %8, %7\n\t"
        "adox %6, %9\n\t"
        "mulx 8(%11), %8, %6\n\t"
        "adcx %8, %9\n\t"
        "adox %6, %0\n\t"
        "mulx 16(%11), %8, %6\n\t"
        "adcx %8, %0\n\t"
        "adox %6, %1\n\t"
        "mulx 24(%11), %8, %6\n\t"
        "adcx %8, %1\n\t"
        "adox %6, %2\n\t"
        "mulx 32(%11), %8, %6\n\t"
        "adcx %8, %2\n\t"
        "adox %6, %3\n\t"
        "mulx 40(%11), %8, %6\n\t"
        "adcx %8, %3\n\t"
        "adox %6, %4\n\t"
        "mulx 48(%11), %8, %6\n\t"
        "adcx %8, %4\n\t"
        "adox %6, %5\n\t"
        "mulx 56(%11), %8, %6\n\t"
        "adcx %8, %5\n\t"
        "mov $0, %8\n\t"
        "adox %8, %6\n\t"
        "adcx %8, %6\n\t"
        "xor %8, %8\n\t"
        "adcx 128(%12), %6\n\t"
        "adox %10, %6\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %9, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 72(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %7\n\t"
        "adcx %8, %9\n\t"
        "adox %7, %0\n\t"
        "mulx 8(%11), %8, %7\n\t"
        "adcx %8, %0\n\t"
        "adox %7, %1\n\t"
        "mulx 16(%11), %8, %7\n\t"
        "adcx %8, %1\n\t"
        "adox %7, %2\n\t"
        "mulx 24(%11), %8, %7\n\t"
        "adcx %8, %2\n\t"
        "adox %7, %3\n\t"
        "mulx 32(%11), %8, %7\n\t"
        "adcx %8, %3\n\t"
        "adox %7, %4\n\t"
        "mulx 40(%11), %8, %7\n\t"
        "adcx %8, %4\n\t"
        "adox %7, %5\n\t"
        "mulx 48(%11), %8, %7\n\t"
        "adcx %8, %5\n\t"
        "adox %7, %6\n\t"
        "mulx 56(%11), %8, %7\n\t"
        "adcx %8, %6\n\t"
        "mov $0, %8\n\t"
        "adox %8, %7\n\t"
        "adcx %8, %7\n\t"
        "xor %8, %8\n\t"
        "adcx 136(%12), %7\n\t"
        "adox %10, %7\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %0, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 80(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %9\n\t"
        "adcx %8, %0\n\t"
        "adox %9, %1\n\t"
        "mulx 8(%11), %8, %9\n\t"
        "adcx %8, %1\n\t"
        "adox %9, %2\n\t"
        "mulx 16(%11), %8, %9\n\t"
        "adcx %8, %2\n\t"
        "adox %9, %3\n\t"
        "mulx 24(%11), %8, %9\n\t"
        "adcx %8, %3\n\t"
        "adox %9, %4\n\t"
        "mulx 32(%11), %8, %9\n\t"
        "adcx %8, %4\n\t"
        "adox %9, %5\n\t"
        "mulx 40(%11), %8, %9\n\t"
        "adcx %8, %5\n\t"
        "adox %9, %6\n\t"
        "mulx 48(%11), %8, %9\n\t"
        "adcx %8, %6\n\t"
        "adox %9, %7\n\t"
        "mulx 56(%11), %8, %9\n\t"
        "adcx %8, %7\n\t"
        "mov $0, %8\n\t"
        "adox %8, %9\n\t"
        "adcx %8, %9\n\t"
        "xor %8, %8\n\t"
        "adcx 144(%12), %9\n\t"
        "adox %10, %9\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %1, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 88(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx %8, %1\n\t"
        "adox %0, %2\n\t"
        "mulx 8(%11), %8, %0\n\t"
        "adcx %8, %2\n\t"
        "adox %0, %3\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx %8, %3\n\t"
        "adox %0, %4\n\t"
        "mulx 24(%11), %8, %0\n\t"
        "adcx %8, %4\n\t"
        "adox %0, %5\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx %8, %5\n\t"
        "adox %0, %6\n\t"
        "mulx 40(%11), %8, %0\n\t"
        "adcx %8, %6\n\t"
        "adox %0, %7\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx %8, %7\n\t"
        "adox %0, %9\n\t"
        "mulx 56(%11), %8, %0\n\t"
        "adcx %8, %9\n\t"
        "mov $0, %8\n\t"
        "adox %8, %0\n\t"
        "adcx %8, %0\n\t"
        "xor %8, %8\n\t"
        "adcx 152(%12), %0\n\t"
        "adox %10, %0\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %2, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 96(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %1\n\t"
        "adcx %8, %2\n\t"
        "adox %1, %3\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx %8, %3\n\t"
        "adox %1, %4\n\t"
        "mulx 16(%11), %8, %1\n\t"
        "adcx %8, %4\n\t"
        "adox %1, %5\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx %8, %5\n\t"
        "adox %1, %6\n\t"
        "mulx 32(%11), %8, %1\n\t"
        "adcx %8, %6\n\t"
        "adox %1, %7\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx %8, %7\n\t"
        "adox %1, %9\n\t"
        "mulx 48(%11), %8, %1\n\t"
        "adcx %8, %9\n\t"
        "adox %1, %0\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx %8, %0\n\t"
        "mov $0, %8\n\t"
        "adox %8, %1\n\t"
        "adcx %8, %1\n\t"
        "xor %8, %8\n\t"
        "adcx 160(%12), %1\n\t"
        "adox %10, %1\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %3, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 104(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %2\n\t"
        "adcx %8, %3\n\t"
        "adox %2, %4\n\t"
        "mulx 8(%11), %8, %2\n\t"
        "adcx %8, %4\n\t"
        "adox %2, %5\n\t"
        "mulx 16(%11), %8, %2\n\t"
        "adcx %8, %5\n\t"
        "adox %2, %6\n\t"
        "mulx 24(%11), %8, %2\n\t"
        "adcx %8, %6\n\t"
        "adox %2, %7\n\t"
        "mulx 32(%11), %8, %2\n\t"
        "adcx %8, %7\n\t"
        "adox %2, %9\n\t"
        "mulx 40(%11), %8, %2\n\t"
        "adcx %8, %9\n\t"
        "adox %2, %0\n\t"
        "mulx 48(%11), %8, %2\n\t"
        "adcx %8, %0\n\t"
        "adox %2, %1\n\t"
        "mulx 56(%11), %8, %2\n\t"
        "adcx %8, %1\n\t"
        "mov $0, %8\n\t"
        "adox %8, %2\n\t"
        "adcx %8, %2\n\t"
        "xor %8, %8\n\t"
        "adcx 168(%12), %2\n\t"
        "adox %10, %2\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %4, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 112(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %3\n\t"
        "adcx %8, %4\n\t"
        "adox %3, %5\n\t"
        "mulx 8(%11), %8, %3\n\t"
        "adcx %8, %5\n\t"
        "adox %3, %6\n\t"
        "mulx 16(%11), %8, %3\n\t"
        "adcx %8, %6\n\t"
        "adox %3, %7\n\t"
        "mulx 24(%11), %8, %3\n\t"
        "adcx %8, %7\n\t"
        "adox %3, %9\n\t"
        "mulx 32(%11), %8, %3\n\t"
        "adcx %8, %9\n\t"
        "adox %3, %0\n\t"
        "mulx 40(%11), %8, %3\n\t"
        "adcx %8, %0\n\t"
        "adox %3, %1\n\t"
        "mulx 48(%11), %8, %3\n\t"
        "adcx %8, %1\n\t"
        "adox %3, %2\n\t"
        "mulx 56(%11), %8, %3\n\t"
        "adcx %8, %2\n\t"
        "mov $0, %8\n\t"
        "adox %8, %3\n\t"
        "adcx %8, %3\n\t"
        "xor %8, %8\n\t"
        "adcx 176(%12), %3\n\t"
        "adox %10, %3\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %5, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 120(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %4\n\t"
        "adcx %8, %5\n\t"
        "adox %4, %6\n\t"
        "mulx 8(%11), %8, %4\n\t"
        "adcx %8, %6\n\t"
        "adox %4, %7\n\t"
        "mulx 16(%11), %8, %4\n\t"
        "adcx %8, %7\n\t"
        "adox %4, %9\n\t"
        "mulx 24(%11), %8, %4\n\t"
        "adcx %8, %9\n\t"
        "adox %4, %0\n\t"
        "mulx 32(%11), %8, %4\n\t"
        "adcx %8, %0\n\t"
        "adox %4, %1\n\t"
        "mulx 40(%11), %8, %4\n\t"
        "adcx %8, %1\n\t"
        "adox %4, %2\n\t"
        "mulx 48(%11), %8, %4\n\t"
        "adcx %8, %2\n\t"
        "adox %4, %3\n\t"
        "mulx 56(%11), %8, %4\n\t"
        "adcx %8, %3\n\t"
        "mov $0, %8\n\t"
        "adox %8, %4\n\t"
        "adcx %8, %4\n\t"
        "xor %8, %8\n\t"
        "adcx 184(%12), %4\n\t"
        "adox %10, %4\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 64(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %5\n\t"
        "adcx %8, %6\n\t"
        "adox %5, %7\n\t"
        "mulx 72(%11), %8, %5\n\t"
        "adcx %8, %7\n\t"
        "adox %5, %9\n\t"
        "mulx 80(%11), %8, %5\n\t"
        "adcx %8, %9\n\t"
        "adox %5, %0\n\t"
        "mulx 88(%11), %8, %5\n\t"
        "adcx %8, %0\n\t"
        "adox %5, %1\n\t"
        "mulx 96(%11), %8, %5\n\t"
        "adcx %8, %1\n\t"
        "adox %5, %2\n\t"
        "mulx 104(%11), %8, %5\n\t"
        "adcx %8, %2\n\t"
        "adox %5, %3\n\t"
        "mulx 112(%11), %8, %5\n\t"
        "adcx %8, %3\n\t"
        "adox %5, %4\n\t"
        "mulx 120(%11), %8, %5\n\t"
        "adcx %8, %4\n\t"
        "mov $0, %8\n\t"
        "adox %8, %5\n\t"
        "adcx %8, %5\n\t"
        "mov %6, 128(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 192(%12), %5\n\t"
        "adox %10, %5\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 72(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %6\n\t"
        "adcx %8, %7\n\t"
        "adox %6, %9\n\t"
        "mulx 72(%11), %8, %6\n\t"
        "adcx %8, %9\n\t"
        "adox %6, %0\n\t"
        "mulx 80(%11), %8, %6\n\t"
        "adcx %8, %0\n\t"
        "adox %6, %1\n\t"
        "mulx 88(%11), %8, %6\n\t"
        "adcx %8, %1\n\t"
        "adox %6, %2\n\t"
        "mulx 96(%11), %8, %6\n\t"
        "adcx %8, %2\n\t"
        "adox %6, %3\n\t"
        "mulx 104(%11), %8, %6\n\t"
        "adcx %8, %3\n\t"
        "adox %6, %4\n\t"
        "mulx 112(%11), %8, %6\n\t"
        "adcx %8, %4\n\t"
        "adox %6, %5\n\t"
        "mulx 120(%11), %8, %6\n\t"
        "adcx %8, %5\n\t"
        "mov $0, %8\n\t"
        "adox %8, %6\n\t"
        "adcx %8, %6\n\t"
        "mov %7, 136(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 200(%12), %6\n\t"
        "adox %10, %6\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 80(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %7\n\t"
        "adcx %8, %9\n\t"
        "adox %7, %0\n\t"
        "mulx 72(%11), %8, %7\n\t"
        "adcx %8, %0\n\t"
        "adox %7, %1\n\t"
        "mulx 80(%11), %8, %7\n\t"
        "adcx %8, %1\n\t"
        "adox %7, %2\n\t"
        "mulx 88(%11), %8, %7\n\t"
        "adcx %8, %2\n\t"
        "adox %7, %3\n\t"
        "mulx 96(%11), %8, %7\n\t"
        "adcx %8, %3\n\t"
        "adox %7, %4\n\t"
        "mulx 104(%11), %8, %7\n\t"
        "adcx %8, %4\n\t"
        "adox %7, %5\n\t"
        "mulx 112(%11), %8, %7\n\t"
        "adcx %8, %5\n\t"
        "adox %7, %6\n\t"
        "mulx 120(%11), %8, %7\n\t"
        "adcx %8, %6\n\t"
        "mov $0, %8\n\t"
        "adox %8, %7\n\t"
        "adcx %8, %7\n\t"
        "mov %9, 144(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 208(%12), %7\n\t"
        "adox %10, %7\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 88(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %9\n\t"
        "adcx %8, %0\n\t"
        "adox %9, %1\n\t"
        "mulx 72(%11), %8, %9\n\t"
        "adcx %8, %1\n\t"
        "adox %9, %2\n\t"
        "mulx 80(%11), %8, %9\n\t"
        "adcx %8, %2\n\t"
        "adox %9, %3\n\t"
        "mulx 88(%11), %8, %9\n\t"
        "adcx %8, %3\n\t"
        "adox %9, %4\n\t"
        "mulx 96(%11), %8, %9\n\t"
        "adcx %8, %4\n\t"
        "adox %9, %5\n\t"
        "mulx 104(%11), %8, %9\n\t"
        "adcx %8, %5\n\t"
        "adox %9, %6\n\t"
        "mulx 112(%11), %8, %9\n\t"
        "adcx %8, %6\n\t"
        "adox %9, %7\n\t"
        "mulx 120(%11), %8, %9\n\t"
        "adcx %8, %7\n\t"
        "mov $0, %8\n\t"
        "adox %8, %9\n\t"
        "adcx %8, %9\n\t"
        "mov %0, 152(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 216(%12), %9\n\t"
        "adox %10, %9\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 96(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx %8, %1\n\t"
        "adox %0, %2\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx %8, %2\n\t"
        "adox %0, %3\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx %8, %3\n\t"
        "adox %0, %4\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx %8, %4\n\t"
        "adox %0, %5\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx %8, %5\n\t"
        "adox %0, %6\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx %8, %6\n\t"
        "adox %0, %7\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx %8, %7\n\t"
        "adox %0, %9\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx %8, %9\n\t"
        "mov $0, %8\n\t"
        "adox %8, %0\n\t"
        "adcx %8, %0\n\t"
        "mov %1, 160(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 224(%12), %0\n\t"
        "adox %10, %0\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 104(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %1\n\t"
        "adcx %8, %2\n\t"
        "adox %1, %3\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx %8, %3\n\t"
        "adox %1, %4\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx %8, %4\n\t"
        "adox %1, %5\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx %8, %5\n\t"
        "adox %1, %6\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx %8, %6\n\t"
        "adox %1, %7\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx %8, %7\n\t"
        "adox %1, %9\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx %8, %9\n\t"
        "adox %1, %0\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx %8, %0\n\t"
        "mov $0, %8\n\t"
        "adox %8, %1\n\t"
        "adcx %8, %1\n\t"
        "mov %2, 168(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 232(%12), %1\n\t"
        "adox %10, %1\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 112(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %2\n\t"
        "adcx %8, %3\n\t"
        "adox %2, %4\n\t"
        "mulx 72(%11), %8, %2\n\t"
        "adcx %8, %4\n\t"
        "adox %2, %5\n\t"
        "mulx 80(%11), %8, %2\n\t"
        "adcx %8, %5\n\t"
        "adox %2, %6\n\t"
        "mulx 88(%11), %8, %2\n\t"
        "adcx %8, %6\n\t"
        "adox %2, %7\n\t"
        "mulx 96(%11), %8, %2\n\t"
        "adcx %8, %7\n\t"
        "adox %2, %9\n\t"
        "mulx 104(%11), %8, %2\n\t"
        "adcx %8, %9\n\t"
        "adox %2, %0\n\t"
        "mulx 112(%11), %8, %2\n\t"
        "adcx %8, %0\n\t"
        "adox %2, %1\n\t"
        "mulx 120(%11), %8, %2\n\t"
        "adcx %8, %1\n\t"
        "mov $0, %8\n\t"
        "adox %8, %2\n\t"
        "adcx %8, %2\n\t"
        "mov %3, 176(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 240(%12), %2\n\t"
        "adox %10, %2\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 120(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %3\n\t"
        "adcx %8, %4\n\t"
        "adox %3, %5\n\t"
        "mulx 72(%11), %8, %3\n\t"
        "adcx %8, %5\n\t"
        "adox %3, %6\n\t"
        "mulx 80(%11), %8, %3\n\t"
        "adcx %8, %6\n\t"
        "adox %3, %7\n\t"
        "mulx 88(%11), %8, %3\n\t"
        "adcx %8, %7\n\t"
        "adox %3, %9\n\t"
        "mulx 96(%11), %8, %3\n\t"
        "adcx %8, %9\n\t"
        "adox %3, %0\n\t"
        "mulx 104(%11), %8, %3\n\t"
        "adcx %8, %0\n\t"
        "adox %3, %1\n\t"
        "mulx 112(%11), %8, %3\n\t"
        "adcx %8, %1\n\t"
        "adox %3, %2\n\t"
        "mulx 120(%11), %8, %3\n\t"
        "adcx %8, %2\n\t"
        "mov $0, %8\n\t"
        "adox %8, %3\n\t"
        "adcx %8, %3\n\t"
        "mov %4, 184(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 248(%12), %3\n\t"
        "adox %10, %3\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %5, 192(%12)\n\t"
        "mov %6, 200(%12)\n\t"
        "mov %7, 208(%12)\n\t"
        "mov %9, 216(%12)\n\t"
        "mov %0, 224(%12)\n\t"
        "mov %1, 232(%12)\n\t"
        "mov %2, 240(%12)\n\t"
        "mov %3, 248(%12)\n\t"
        "add %10, 256(%12)\n\t"
        : "=&r"(w0), "=&r"(w1), "=&r"(w2), "=&r"(w3), "=&r"(w4), "=&r"(w5), "=&r"(w6), "=&r"(w7),
          "=&r"(lo), "=&r"(hi), "=&r"(cb), "=&r"(src)
        : "r"(t), "m"(aslot), "m"(mslot), "m"(n0)
        : "rdx", "cc", "memory");
    return 1;
}

int nurl_rsa16_mulm_adx(unsigned long long *t, const unsigned long long *a,
                        const unsigned long long *b, const unsigned long long *m,
                        unsigned long long n0) {
    if (!nurl_cpu_x86_adx()) return 0;
    const unsigned long long *aslot = a, *mslot = m, *bslot = b;
    unsigned long long w0, w1, w2, w3, w4, w5, w6, w7, lo, hi, cb;
    const unsigned long long *src;
    __asm__ volatile(
        "mov %13, %11\n\t"
        "mov %16, %2\n\t"
        "mov 0(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "mov %8, 0(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 8(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 16(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 24(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 32(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx %1, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx %0, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 128(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 8(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 8(%12), %8\n\t"
        "mov %8, 8(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 16(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 16(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 24(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 24(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 32(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 32(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 40(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 48(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 56(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 136(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 16(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 16(%12), %8\n\t"
        "mov %8, 16(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 24(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 24(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 32(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 32(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 40(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 48(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 56(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 144(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 24(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 24(%12), %8\n\t"
        "mov %8, 24(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 32(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 32(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 40(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 48(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 56(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 152(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 32(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 32(%12), %8\n\t"
        "mov %8, 32(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 40(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 48(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 56(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 160(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 40(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 40(%12), %8\n\t"
        "mov %8, 40(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 48(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 56(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 168(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 48(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 48(%12), %8\n\t"
        "mov %8, 48(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 56(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 176(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 56(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 56(%12), %8\n\t"
        "mov %8, 56(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 64(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 184(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 64(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 64(%12), %8\n\t"
        "mov %8, 64(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 72(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 192(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 72(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 72(%12), %8\n\t"
        "mov %8, 72(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 80(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 200(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 80(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 80(%12), %8\n\t"
        "mov %8, 80(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 88(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 200(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 200(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 208(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 88(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 88(%12), %8\n\t"
        "mov %8, 88(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 96(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 200(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 200(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 208(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 208(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 216(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 96(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 96(%12), %8\n\t"
        "mov %8, 96(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 104(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 200(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 200(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 208(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 208(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 216(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 216(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 224(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 104(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 104(%12), %8\n\t"
        "mov %8, 104(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 112(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 200(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 200(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 208(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 208(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 216(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 216(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 224(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 224(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 232(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 112(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 112(%12), %8\n\t"
        "mov %8, 112(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 120(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 200(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 200(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 208(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 208(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 216(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 216(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 224(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 224(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 232(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 232(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 240(%12)\n\t"
        "mov %16, %2\n\t"
        "mov 120(%2), %%rdx\n\t"
        "xor %10, %10\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx 120(%12), %8\n\t"
        "mov %8, 120(%12)\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx 128(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 128(%12)\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx 136(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 136(%12)\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx 144(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 144(%12)\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx 152(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 152(%12)\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx 160(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 160(%12)\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx 168(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 168(%12)\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx 176(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 176(%12)\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx 184(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 184(%12)\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx 192(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 192(%12)\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx 200(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 200(%12)\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx 208(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 208(%12)\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx 216(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 216(%12)\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx 224(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 224(%12)\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx 232(%12), %8\n\t"
        "adox %1, %8\n\t"
        "mov %8, 232(%12)\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx 240(%12), %8\n\t"
        "adox %0, %8\n\t"
        "mov %8, 240(%12)\n\t"
        "adcx %10, %1\n\t"
        "adox %10, %1\n\t"
        "mov %1, 248(%12)\n\t"
        "mov %14, %11\n\t"
        "movq $0, 256(%12)\n\t"
        "mov 0(%12), %0\n\t"
        "mov 8(%12), %1\n\t"
        "mov 16(%12), %2\n\t"
        "mov 24(%12), %3\n\t"
        "mov 32(%12), %4\n\t"
        "mov 40(%12), %5\n\t"
        "mov 48(%12), %6\n\t"
        "mov 56(%12), %7\n\t"
        "xor %10, %10\n\t"
        "mov %0, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 0(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %9\n\t"
        "adcx %8, %0\n\t"
        "adox %9, %1\n\t"
        "mulx 8(%11), %8, %9\n\t"
        "adcx %8, %1\n\t"
        "adox %9, %2\n\t"
        "mulx 16(%11), %8, %9\n\t"
        "adcx %8, %2\n\t"
        "adox %9, %3\n\t"
        "mulx 24(%11), %8, %9\n\t"
        "adcx %8, %3\n\t"
        "adox %9, %4\n\t"
        "mulx 32(%11), %8, %9\n\t"
        "adcx %8, %4\n\t"
        "adox %9, %5\n\t"
        "mulx 40(%11), %8, %9\n\t"
        "adcx %8, %5\n\t"
        "adox %9, %6\n\t"
        "mulx 48(%11), %8, %9\n\t"
        "adcx %8, %6\n\t"
        "adox %9, %7\n\t"
        "mulx 56(%11), %8, %9\n\t"
        "adcx %8, %7\n\t"
        "mov $0, %8\n\t"
        "adox %8, %9\n\t"
        "adcx %8, %9\n\t"
        "xor %8, %8\n\t"
        "adcx 64(%12), %9\n\t"
        "adox %10, %9\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %1, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 8(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx %8, %1\n\t"
        "adox %0, %2\n\t"
        "mulx 8(%11), %8, %0\n\t"
        "adcx %8, %2\n\t"
        "adox %0, %3\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx %8, %3\n\t"
        "adox %0, %4\n\t"
        "mulx 24(%11), %8, %0\n\t"
        "adcx %8, %4\n\t"
        "adox %0, %5\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx %8, %5\n\t"
        "adox %0, %6\n\t"
        "mulx 40(%11), %8, %0\n\t"
        "adcx %8, %6\n\t"
        "adox %0, %7\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx %8, %7\n\t"
        "adox %0, %9\n\t"
        "mulx 56(%11), %8, %0\n\t"
        "adcx %8, %9\n\t"
        "mov $0, %8\n\t"
        "adox %8, %0\n\t"
        "adcx %8, %0\n\t"
        "xor %8, %8\n\t"
        "adcx 72(%12), %0\n\t"
        "adox %10, %0\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %2, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 16(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %1\n\t"
        "adcx %8, %2\n\t"
        "adox %1, %3\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx %8, %3\n\t"
        "adox %1, %4\n\t"
        "mulx 16(%11), %8, %1\n\t"
        "adcx %8, %4\n\t"
        "adox %1, %5\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx %8, %5\n\t"
        "adox %1, %6\n\t"
        "mulx 32(%11), %8, %1\n\t"
        "adcx %8, %6\n\t"
        "adox %1, %7\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx %8, %7\n\t"
        "adox %1, %9\n\t"
        "mulx 48(%11), %8, %1\n\t"
        "adcx %8, %9\n\t"
        "adox %1, %0\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx %8, %0\n\t"
        "mov $0, %8\n\t"
        "adox %8, %1\n\t"
        "adcx %8, %1\n\t"
        "xor %8, %8\n\t"
        "adcx 80(%12), %1\n\t"
        "adox %10, %1\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %3, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 24(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %2\n\t"
        "adcx %8, %3\n\t"
        "adox %2, %4\n\t"
        "mulx 8(%11), %8, %2\n\t"
        "adcx %8, %4\n\t"
        "adox %2, %5\n\t"
        "mulx 16(%11), %8, %2\n\t"
        "adcx %8, %5\n\t"
        "adox %2, %6\n\t"
        "mulx 24(%11), %8, %2\n\t"
        "adcx %8, %6\n\t"
        "adox %2, %7\n\t"
        "mulx 32(%11), %8, %2\n\t"
        "adcx %8, %7\n\t"
        "adox %2, %9\n\t"
        "mulx 40(%11), %8, %2\n\t"
        "adcx %8, %9\n\t"
        "adox %2, %0\n\t"
        "mulx 48(%11), %8, %2\n\t"
        "adcx %8, %0\n\t"
        "adox %2, %1\n\t"
        "mulx 56(%11), %8, %2\n\t"
        "adcx %8, %1\n\t"
        "mov $0, %8\n\t"
        "adox %8, %2\n\t"
        "adcx %8, %2\n\t"
        "xor %8, %8\n\t"
        "adcx 88(%12), %2\n\t"
        "adox %10, %2\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %4, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 32(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %3\n\t"
        "adcx %8, %4\n\t"
        "adox %3, %5\n\t"
        "mulx 8(%11), %8, %3\n\t"
        "adcx %8, %5\n\t"
        "adox %3, %6\n\t"
        "mulx 16(%11), %8, %3\n\t"
        "adcx %8, %6\n\t"
        "adox %3, %7\n\t"
        "mulx 24(%11), %8, %3\n\t"
        "adcx %8, %7\n\t"
        "adox %3, %9\n\t"
        "mulx 32(%11), %8, %3\n\t"
        "adcx %8, %9\n\t"
        "adox %3, %0\n\t"
        "mulx 40(%11), %8, %3\n\t"
        "adcx %8, %0\n\t"
        "adox %3, %1\n\t"
        "mulx 48(%11), %8, %3\n\t"
        "adcx %8, %1\n\t"
        "adox %3, %2\n\t"
        "mulx 56(%11), %8, %3\n\t"
        "adcx %8, %2\n\t"
        "mov $0, %8\n\t"
        "adox %8, %3\n\t"
        "adcx %8, %3\n\t"
        "xor %8, %8\n\t"
        "adcx 96(%12), %3\n\t"
        "adox %10, %3\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %5, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 40(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %4\n\t"
        "adcx %8, %5\n\t"
        "adox %4, %6\n\t"
        "mulx 8(%11), %8, %4\n\t"
        "adcx %8, %6\n\t"
        "adox %4, %7\n\t"
        "mulx 16(%11), %8, %4\n\t"
        "adcx %8, %7\n\t"
        "adox %4, %9\n\t"
        "mulx 24(%11), %8, %4\n\t"
        "adcx %8, %9\n\t"
        "adox %4, %0\n\t"
        "mulx 32(%11), %8, %4\n\t"
        "adcx %8, %0\n\t"
        "adox %4, %1\n\t"
        "mulx 40(%11), %8, %4\n\t"
        "adcx %8, %1\n\t"
        "adox %4, %2\n\t"
        "mulx 48(%11), %8, %4\n\t"
        "adcx %8, %2\n\t"
        "adox %4, %3\n\t"
        "mulx 56(%11), %8, %4\n\t"
        "adcx %8, %3\n\t"
        "mov $0, %8\n\t"
        "adox %8, %4\n\t"
        "adcx %8, %4\n\t"
        "xor %8, %8\n\t"
        "adcx 104(%12), %4\n\t"
        "adox %10, %4\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %6, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 48(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %5\n\t"
        "adcx %8, %6\n\t"
        "adox %5, %7\n\t"
        "mulx 8(%11), %8, %5\n\t"
        "adcx %8, %7\n\t"
        "adox %5, %9\n\t"
        "mulx 16(%11), %8, %5\n\t"
        "adcx %8, %9\n\t"
        "adox %5, %0\n\t"
        "mulx 24(%11), %8, %5\n\t"
        "adcx %8, %0\n\t"
        "adox %5, %1\n\t"
        "mulx 32(%11), %8, %5\n\t"
        "adcx %8, %1\n\t"
        "adox %5, %2\n\t"
        "mulx 40(%11), %8, %5\n\t"
        "adcx %8, %2\n\t"
        "adox %5, %3\n\t"
        "mulx 48(%11), %8, %5\n\t"
        "adcx %8, %3\n\t"
        "adox %5, %4\n\t"
        "mulx 56(%11), %8, %5\n\t"
        "adcx %8, %4\n\t"
        "mov $0, %8\n\t"
        "adox %8, %5\n\t"
        "adcx %8, %5\n\t"
        "xor %8, %8\n\t"
        "adcx 112(%12), %5\n\t"
        "adox %10, %5\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %7, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 56(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %6\n\t"
        "adcx %8, %7\n\t"
        "adox %6, %9\n\t"
        "mulx 8(%11), %8, %6\n\t"
        "adcx %8, %9\n\t"
        "adox %6, %0\n\t"
        "mulx 16(%11), %8, %6\n\t"
        "adcx %8, %0\n\t"
        "adox %6, %1\n\t"
        "mulx 24(%11), %8, %6\n\t"
        "adcx %8, %1\n\t"
        "adox %6, %2\n\t"
        "mulx 32(%11), %8, %6\n\t"
        "adcx %8, %2\n\t"
        "adox %6, %3\n\t"
        "mulx 40(%11), %8, %6\n\t"
        "adcx %8, %3\n\t"
        "adox %6, %4\n\t"
        "mulx 48(%11), %8, %6\n\t"
        "adcx %8, %4\n\t"
        "adox %6, %5\n\t"
        "mulx 56(%11), %8, %6\n\t"
        "adcx %8, %5\n\t"
        "mov $0, %8\n\t"
        "adox %8, %6\n\t"
        "adcx %8, %6\n\t"
        "xor %8, %8\n\t"
        "adcx 120(%12), %6\n\t"
        "adox %10, %6\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 0(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %7\n\t"
        "adcx %8, %9\n\t"
        "adox %7, %0\n\t"
        "mulx 72(%11), %8, %7\n\t"
        "adcx %8, %0\n\t"
        "adox %7, %1\n\t"
        "mulx 80(%11), %8, %7\n\t"
        "adcx %8, %1\n\t"
        "adox %7, %2\n\t"
        "mulx 88(%11), %8, %7\n\t"
        "adcx %8, %2\n\t"
        "adox %7, %3\n\t"
        "mulx 96(%11), %8, %7\n\t"
        "adcx %8, %3\n\t"
        "adox %7, %4\n\t"
        "mulx 104(%11), %8, %7\n\t"
        "adcx %8, %4\n\t"
        "adox %7, %5\n\t"
        "mulx 112(%11), %8, %7\n\t"
        "adcx %8, %5\n\t"
        "adox %7, %6\n\t"
        "mulx 120(%11), %8, %7\n\t"
        "adcx %8, %6\n\t"
        "mov $0, %8\n\t"
        "adox %8, %7\n\t"
        "adcx %8, %7\n\t"
        "mov %9, 64(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 128(%12), %7\n\t"
        "adox %10, %7\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 8(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %9\n\t"
        "adcx %8, %0\n\t"
        "adox %9, %1\n\t"
        "mulx 72(%11), %8, %9\n\t"
        "adcx %8, %1\n\t"
        "adox %9, %2\n\t"
        "mulx 80(%11), %8, %9\n\t"
        "adcx %8, %2\n\t"
        "adox %9, %3\n\t"
        "mulx 88(%11), %8, %9\n\t"
        "adcx %8, %3\n\t"
        "adox %9, %4\n\t"
        "mulx 96(%11), %8, %9\n\t"
        "adcx %8, %4\n\t"
        "adox %9, %5\n\t"
        "mulx 104(%11), %8, %9\n\t"
        "adcx %8, %5\n\t"
        "adox %9, %6\n\t"
        "mulx 112(%11), %8, %9\n\t"
        "adcx %8, %6\n\t"
        "adox %9, %7\n\t"
        "mulx 120(%11), %8, %9\n\t"
        "adcx %8, %7\n\t"
        "mov $0, %8\n\t"
        "adox %8, %9\n\t"
        "adcx %8, %9\n\t"
        "mov %0, 72(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 136(%12), %9\n\t"
        "adox %10, %9\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 16(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx %8, %1\n\t"
        "adox %0, %2\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx %8, %2\n\t"
        "adox %0, %3\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx %8, %3\n\t"
        "adox %0, %4\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx %8, %4\n\t"
        "adox %0, %5\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx %8, %5\n\t"
        "adox %0, %6\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx %8, %6\n\t"
        "adox %0, %7\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx %8, %7\n\t"
        "adox %0, %9\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx %8, %9\n\t"
        "mov $0, %8\n\t"
        "adox %8, %0\n\t"
        "adcx %8, %0\n\t"
        "mov %1, 80(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 144(%12), %0\n\t"
        "adox %10, %0\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 24(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %1\n\t"
        "adcx %8, %2\n\t"
        "adox %1, %3\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx %8, %3\n\t"
        "adox %1, %4\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx %8, %4\n\t"
        "adox %1, %5\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx %8, %5\n\t"
        "adox %1, %6\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx %8, %6\n\t"
        "adox %1, %7\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx %8, %7\n\t"
        "adox %1, %9\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx %8, %9\n\t"
        "adox %1, %0\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx %8, %0\n\t"
        "mov $0, %8\n\t"
        "adox %8, %1\n\t"
        "adcx %8, %1\n\t"
        "mov %2, 88(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 152(%12), %1\n\t"
        "adox %10, %1\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 32(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %2\n\t"
        "adcx %8, %3\n\t"
        "adox %2, %4\n\t"
        "mulx 72(%11), %8, %2\n\t"
        "adcx %8, %4\n\t"
        "adox %2, %5\n\t"
        "mulx 80(%11), %8, %2\n\t"
        "adcx %8, %5\n\t"
        "adox %2, %6\n\t"
        "mulx 88(%11), %8, %2\n\t"
        "adcx %8, %6\n\t"
        "adox %2, %7\n\t"
        "mulx 96(%11), %8, %2\n\t"
        "adcx %8, %7\n\t"
        "adox %2, %9\n\t"
        "mulx 104(%11), %8, %2\n\t"
        "adcx %8, %9\n\t"
        "adox %2, %0\n\t"
        "mulx 112(%11), %8, %2\n\t"
        "adcx %8, %0\n\t"
        "adox %2, %1\n\t"
        "mulx 120(%11), %8, %2\n\t"
        "adcx %8, %1\n\t"
        "mov $0, %8\n\t"
        "adox %8, %2\n\t"
        "adcx %8, %2\n\t"
        "mov %3, 96(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 160(%12), %2\n\t"
        "adox %10, %2\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 40(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %3\n\t"
        "adcx %8, %4\n\t"
        "adox %3, %5\n\t"
        "mulx 72(%11), %8, %3\n\t"
        "adcx %8, %5\n\t"
        "adox %3, %6\n\t"
        "mulx 80(%11), %8, %3\n\t"
        "adcx %8, %6\n\t"
        "adox %3, %7\n\t"
        "mulx 88(%11), %8, %3\n\t"
        "adcx %8, %7\n\t"
        "adox %3, %9\n\t"
        "mulx 96(%11), %8, %3\n\t"
        "adcx %8, %9\n\t"
        "adox %3, %0\n\t"
        "mulx 104(%11), %8, %3\n\t"
        "adcx %8, %0\n\t"
        "adox %3, %1\n\t"
        "mulx 112(%11), %8, %3\n\t"
        "adcx %8, %1\n\t"
        "adox %3, %2\n\t"
        "mulx 120(%11), %8, %3\n\t"
        "adcx %8, %2\n\t"
        "mov $0, %8\n\t"
        "adox %8, %3\n\t"
        "adcx %8, %3\n\t"
        "mov %4, 104(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 168(%12), %3\n\t"
        "adox %10, %3\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 48(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %4\n\t"
        "adcx %8, %5\n\t"
        "adox %4, %6\n\t"
        "mulx 72(%11), %8, %4\n\t"
        "adcx %8, %6\n\t"
        "adox %4, %7\n\t"
        "mulx 80(%11), %8, %4\n\t"
        "adcx %8, %7\n\t"
        "adox %4, %9\n\t"
        "mulx 88(%11), %8, %4\n\t"
        "adcx %8, %9\n\t"
        "adox %4, %0\n\t"
        "mulx 96(%11), %8, %4\n\t"
        "adcx %8, %0\n\t"
        "adox %4, %1\n\t"
        "mulx 104(%11), %8, %4\n\t"
        "adcx %8, %1\n\t"
        "adox %4, %2\n\t"
        "mulx 112(%11), %8, %4\n\t"
        "adcx %8, %2\n\t"
        "adox %4, %3\n\t"
        "mulx 120(%11), %8, %4\n\t"
        "adcx %8, %3\n\t"
        "mov $0, %8\n\t"
        "adox %8, %4\n\t"
        "adcx %8, %4\n\t"
        "mov %5, 112(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 176(%12), %4\n\t"
        "adox %10, %4\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 56(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %5\n\t"
        "adcx %8, %6\n\t"
        "adox %5, %7\n\t"
        "mulx 72(%11), %8, %5\n\t"
        "adcx %8, %7\n\t"
        "adox %5, %9\n\t"
        "mulx 80(%11), %8, %5\n\t"
        "adcx %8, %9\n\t"
        "adox %5, %0\n\t"
        "mulx 88(%11), %8, %5\n\t"
        "adcx %8, %0\n\t"
        "adox %5, %1\n\t"
        "mulx 96(%11), %8, %5\n\t"
        "adcx %8, %1\n\t"
        "adox %5, %2\n\t"
        "mulx 104(%11), %8, %5\n\t"
        "adcx %8, %2\n\t"
        "adox %5, %3\n\t"
        "mulx 112(%11), %8, %5\n\t"
        "adcx %8, %3\n\t"
        "adox %5, %4\n\t"
        "mulx 120(%11), %8, %5\n\t"
        "adcx %8, %4\n\t"
        "mov $0, %8\n\t"
        "adox %8, %5\n\t"
        "adcx %8, %5\n\t"
        "mov %6, 120(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 184(%12), %5\n\t"
        "adox %10, %5\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %7, 128(%12)\n\t"
        "mov %9, 136(%12)\n\t"
        "mov %0, 144(%12)\n\t"
        "mov %1, 152(%12)\n\t"
        "mov %2, 160(%12)\n\t"
        "mov %3, 168(%12)\n\t"
        "mov %4, 176(%12)\n\t"
        "mov %5, 184(%12)\n\t"
        "add %10, 192(%12)\n\t"
        "adcq $0, 200(%12)\n\t"
        "adcq $0, 208(%12)\n\t"
        "adcq $0, 216(%12)\n\t"
        "adcq $0, 224(%12)\n\t"
        "adcq $0, 232(%12)\n\t"
        "adcq $0, 240(%12)\n\t"
        "adcq $0, 248(%12)\n\t"
        "adcq $0, 256(%12)\n\t"
        "mov 64(%12), %7\n\t"
        "mov 72(%12), %9\n\t"
        "mov 80(%12), %0\n\t"
        "mov 88(%12), %1\n\t"
        "mov 96(%12), %2\n\t"
        "mov 104(%12), %3\n\t"
        "mov 112(%12), %4\n\t"
        "mov 120(%12), %5\n\t"
        "xor %10, %10\n\t"
        "mov %7, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 64(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %6\n\t"
        "adcx %8, %7\n\t"
        "adox %6, %9\n\t"
        "mulx 8(%11), %8, %6\n\t"
        "adcx %8, %9\n\t"
        "adox %6, %0\n\t"
        "mulx 16(%11), %8, %6\n\t"
        "adcx %8, %0\n\t"
        "adox %6, %1\n\t"
        "mulx 24(%11), %8, %6\n\t"
        "adcx %8, %1\n\t"
        "adox %6, %2\n\t"
        "mulx 32(%11), %8, %6\n\t"
        "adcx %8, %2\n\t"
        "adox %6, %3\n\t"
        "mulx 40(%11), %8, %6\n\t"
        "adcx %8, %3\n\t"
        "adox %6, %4\n\t"
        "mulx 48(%11), %8, %6\n\t"
        "adcx %8, %4\n\t"
        "adox %6, %5\n\t"
        "mulx 56(%11), %8, %6\n\t"
        "adcx %8, %5\n\t"
        "mov $0, %8\n\t"
        "adox %8, %6\n\t"
        "adcx %8, %6\n\t"
        "xor %8, %8\n\t"
        "adcx 128(%12), %6\n\t"
        "adox %10, %6\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %9, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 72(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %7\n\t"
        "adcx %8, %9\n\t"
        "adox %7, %0\n\t"
        "mulx 8(%11), %8, %7\n\t"
        "adcx %8, %0\n\t"
        "adox %7, %1\n\t"
        "mulx 16(%11), %8, %7\n\t"
        "adcx %8, %1\n\t"
        "adox %7, %2\n\t"
        "mulx 24(%11), %8, %7\n\t"
        "adcx %8, %2\n\t"
        "adox %7, %3\n\t"
        "mulx 32(%11), %8, %7\n\t"
        "adcx %8, %3\n\t"
        "adox %7, %4\n\t"
        "mulx 40(%11), %8, %7\n\t"
        "adcx %8, %4\n\t"
        "adox %7, %5\n\t"
        "mulx 48(%11), %8, %7\n\t"
        "adcx %8, %5\n\t"
        "adox %7, %6\n\t"
        "mulx 56(%11), %8, %7\n\t"
        "adcx %8, %6\n\t"
        "mov $0, %8\n\t"
        "adox %8, %7\n\t"
        "adcx %8, %7\n\t"
        "xor %8, %8\n\t"
        "adcx 136(%12), %7\n\t"
        "adox %10, %7\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %0, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 80(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %9\n\t"
        "adcx %8, %0\n\t"
        "adox %9, %1\n\t"
        "mulx 8(%11), %8, %9\n\t"
        "adcx %8, %1\n\t"
        "adox %9, %2\n\t"
        "mulx 16(%11), %8, %9\n\t"
        "adcx %8, %2\n\t"
        "adox %9, %3\n\t"
        "mulx 24(%11), %8, %9\n\t"
        "adcx %8, %3\n\t"
        "adox %9, %4\n\t"
        "mulx 32(%11), %8, %9\n\t"
        "adcx %8, %4\n\t"
        "adox %9, %5\n\t"
        "mulx 40(%11), %8, %9\n\t"
        "adcx %8, %5\n\t"
        "adox %9, %6\n\t"
        "mulx 48(%11), %8, %9\n\t"
        "adcx %8, %6\n\t"
        "adox %9, %7\n\t"
        "mulx 56(%11), %8, %9\n\t"
        "adcx %8, %7\n\t"
        "mov $0, %8\n\t"
        "adox %8, %9\n\t"
        "adcx %8, %9\n\t"
        "xor %8, %8\n\t"
        "adcx 144(%12), %9\n\t"
        "adox %10, %9\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %1, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 88(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %0\n\t"
        "adcx %8, %1\n\t"
        "adox %0, %2\n\t"
        "mulx 8(%11), %8, %0\n\t"
        "adcx %8, %2\n\t"
        "adox %0, %3\n\t"
        "mulx 16(%11), %8, %0\n\t"
        "adcx %8, %3\n\t"
        "adox %0, %4\n\t"
        "mulx 24(%11), %8, %0\n\t"
        "adcx %8, %4\n\t"
        "adox %0, %5\n\t"
        "mulx 32(%11), %8, %0\n\t"
        "adcx %8, %5\n\t"
        "adox %0, %6\n\t"
        "mulx 40(%11), %8, %0\n\t"
        "adcx %8, %6\n\t"
        "adox %0, %7\n\t"
        "mulx 48(%11), %8, %0\n\t"
        "adcx %8, %7\n\t"
        "adox %0, %9\n\t"
        "mulx 56(%11), %8, %0\n\t"
        "adcx %8, %9\n\t"
        "mov $0, %8\n\t"
        "adox %8, %0\n\t"
        "adcx %8, %0\n\t"
        "xor %8, %8\n\t"
        "adcx 152(%12), %0\n\t"
        "adox %10, %0\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %2, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 96(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %1\n\t"
        "adcx %8, %2\n\t"
        "adox %1, %3\n\t"
        "mulx 8(%11), %8, %1\n\t"
        "adcx %8, %3\n\t"
        "adox %1, %4\n\t"
        "mulx 16(%11), %8, %1\n\t"
        "adcx %8, %4\n\t"
        "adox %1, %5\n\t"
        "mulx 24(%11), %8, %1\n\t"
        "adcx %8, %5\n\t"
        "adox %1, %6\n\t"
        "mulx 32(%11), %8, %1\n\t"
        "adcx %8, %6\n\t"
        "adox %1, %7\n\t"
        "mulx 40(%11), %8, %1\n\t"
        "adcx %8, %7\n\t"
        "adox %1, %9\n\t"
        "mulx 48(%11), %8, %1\n\t"
        "adcx %8, %9\n\t"
        "adox %1, %0\n\t"
        "mulx 56(%11), %8, %1\n\t"
        "adcx %8, %0\n\t"
        "mov $0, %8\n\t"
        "adox %8, %1\n\t"
        "adcx %8, %1\n\t"
        "xor %8, %8\n\t"
        "adcx 160(%12), %1\n\t"
        "adox %10, %1\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %3, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 104(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %2\n\t"
        "adcx %8, %3\n\t"
        "adox %2, %4\n\t"
        "mulx 8(%11), %8, %2\n\t"
        "adcx %8, %4\n\t"
        "adox %2, %5\n\t"
        "mulx 16(%11), %8, %2\n\t"
        "adcx %8, %5\n\t"
        "adox %2, %6\n\t"
        "mulx 24(%11), %8, %2\n\t"
        "adcx %8, %6\n\t"
        "adox %2, %7\n\t"
        "mulx 32(%11), %8, %2\n\t"
        "adcx %8, %7\n\t"
        "adox %2, %9\n\t"
        "mulx 40(%11), %8, %2\n\t"
        "adcx %8, %9\n\t"
        "adox %2, %0\n\t"
        "mulx 48(%11), %8, %2\n\t"
        "adcx %8, %0\n\t"
        "adox %2, %1\n\t"
        "mulx 56(%11), %8, %2\n\t"
        "adcx %8, %1\n\t"
        "mov $0, %8\n\t"
        "adox %8, %2\n\t"
        "adcx %8, %2\n\t"
        "xor %8, %8\n\t"
        "adcx 168(%12), %2\n\t"
        "adox %10, %2\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %4, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 112(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %3\n\t"
        "adcx %8, %4\n\t"
        "adox %3, %5\n\t"
        "mulx 8(%11), %8, %3\n\t"
        "adcx %8, %5\n\t"
        "adox %3, %6\n\t"
        "mulx 16(%11), %8, %3\n\t"
        "adcx %8, %6\n\t"
        "adox %3, %7\n\t"
        "mulx 24(%11), %8, %3\n\t"
        "adcx %8, %7\n\t"
        "adox %3, %9\n\t"
        "mulx 32(%11), %8, %3\n\t"
        "adcx %8, %9\n\t"
        "adox %3, %0\n\t"
        "mulx 40(%11), %8, %3\n\t"
        "adcx %8, %0\n\t"
        "adox %3, %1\n\t"
        "mulx 48(%11), %8, %3\n\t"
        "adcx %8, %1\n\t"
        "adox %3, %2\n\t"
        "mulx 56(%11), %8, %3\n\t"
        "adcx %8, %2\n\t"
        "mov $0, %8\n\t"
        "adox %8, %3\n\t"
        "adcx %8, %3\n\t"
        "xor %8, %8\n\t"
        "adcx 176(%12), %3\n\t"
        "adox %10, %3\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %5, %%rdx\n\t"
        "imul %15, %%rdx\n\t"
        "mov %%rdx, 120(%12)\n\t"
        "xor %8, %8\n\t"
        "mulx 0(%11), %8, %4\n\t"
        "adcx %8, %5\n\t"
        "adox %4, %6\n\t"
        "mulx 8(%11), %8, %4\n\t"
        "adcx %8, %6\n\t"
        "adox %4, %7\n\t"
        "mulx 16(%11), %8, %4\n\t"
        "adcx %8, %7\n\t"
        "adox %4, %9\n\t"
        "mulx 24(%11), %8, %4\n\t"
        "adcx %8, %9\n\t"
        "adox %4, %0\n\t"
        "mulx 32(%11), %8, %4\n\t"
        "adcx %8, %0\n\t"
        "adox %4, %1\n\t"
        "mulx 40(%11), %8, %4\n\t"
        "adcx %8, %1\n\t"
        "adox %4, %2\n\t"
        "mulx 48(%11), %8, %4\n\t"
        "adcx %8, %2\n\t"
        "adox %4, %3\n\t"
        "mulx 56(%11), %8, %4\n\t"
        "adcx %8, %3\n\t"
        "mov $0, %8\n\t"
        "adox %8, %4\n\t"
        "adcx %8, %4\n\t"
        "xor %8, %8\n\t"
        "adcx 184(%12), %4\n\t"
        "adox %10, %4\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 64(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %5\n\t"
        "adcx %8, %6\n\t"
        "adox %5, %7\n\t"
        "mulx 72(%11), %8, %5\n\t"
        "adcx %8, %7\n\t"
        "adox %5, %9\n\t"
        "mulx 80(%11), %8, %5\n\t"
        "adcx %8, %9\n\t"
        "adox %5, %0\n\t"
        "mulx 88(%11), %8, %5\n\t"
        "adcx %8, %0\n\t"
        "adox %5, %1\n\t"
        "mulx 96(%11), %8, %5\n\t"
        "adcx %8, %1\n\t"
        "adox %5, %2\n\t"
        "mulx 104(%11), %8, %5\n\t"
        "adcx %8, %2\n\t"
        "adox %5, %3\n\t"
        "mulx 112(%11), %8, %5\n\t"
        "adcx %8, %3\n\t"
        "adox %5, %4\n\t"
        "mulx 120(%11), %8, %5\n\t"
        "adcx %8, %4\n\t"
        "mov $0, %8\n\t"
        "adox %8, %5\n\t"
        "adcx %8, %5\n\t"
        "mov %6, 128(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 192(%12), %5\n\t"
        "adox %10, %5\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 72(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %6\n\t"
        "adcx %8, %7\n\t"
        "adox %6, %9\n\t"
        "mulx 72(%11), %8, %6\n\t"
        "adcx %8, %9\n\t"
        "adox %6, %0\n\t"
        "mulx 80(%11), %8, %6\n\t"
        "adcx %8, %0\n\t"
        "adox %6, %1\n\t"
        "mulx 88(%11), %8, %6\n\t"
        "adcx %8, %1\n\t"
        "adox %6, %2\n\t"
        "mulx 96(%11), %8, %6\n\t"
        "adcx %8, %2\n\t"
        "adox %6, %3\n\t"
        "mulx 104(%11), %8, %6\n\t"
        "adcx %8, %3\n\t"
        "adox %6, %4\n\t"
        "mulx 112(%11), %8, %6\n\t"
        "adcx %8, %4\n\t"
        "adox %6, %5\n\t"
        "mulx 120(%11), %8, %6\n\t"
        "adcx %8, %5\n\t"
        "mov $0, %8\n\t"
        "adox %8, %6\n\t"
        "adcx %8, %6\n\t"
        "mov %7, 136(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 200(%12), %6\n\t"
        "adox %10, %6\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 80(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %7\n\t"
        "adcx %8, %9\n\t"
        "adox %7, %0\n\t"
        "mulx 72(%11), %8, %7\n\t"
        "adcx %8, %0\n\t"
        "adox %7, %1\n\t"
        "mulx 80(%11), %8, %7\n\t"
        "adcx %8, %1\n\t"
        "adox %7, %2\n\t"
        "mulx 88(%11), %8, %7\n\t"
        "adcx %8, %2\n\t"
        "adox %7, %3\n\t"
        "mulx 96(%11), %8, %7\n\t"
        "adcx %8, %3\n\t"
        "adox %7, %4\n\t"
        "mulx 104(%11), %8, %7\n\t"
        "adcx %8, %4\n\t"
        "adox %7, %5\n\t"
        "mulx 112(%11), %8, %7\n\t"
        "adcx %8, %5\n\t"
        "adox %7, %6\n\t"
        "mulx 120(%11), %8, %7\n\t"
        "adcx %8, %6\n\t"
        "mov $0, %8\n\t"
        "adox %8, %7\n\t"
        "adcx %8, %7\n\t"
        "mov %9, 144(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 208(%12), %7\n\t"
        "adox %10, %7\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 88(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %9\n\t"
        "adcx %8, %0\n\t"
        "adox %9, %1\n\t"
        "mulx 72(%11), %8, %9\n\t"
        "adcx %8, %1\n\t"
        "adox %9, %2\n\t"
        "mulx 80(%11), %8, %9\n\t"
        "adcx %8, %2\n\t"
        "adox %9, %3\n\t"
        "mulx 88(%11), %8, %9\n\t"
        "adcx %8, %3\n\t"
        "adox %9, %4\n\t"
        "mulx 96(%11), %8, %9\n\t"
        "adcx %8, %4\n\t"
        "adox %9, %5\n\t"
        "mulx 104(%11), %8, %9\n\t"
        "adcx %8, %5\n\t"
        "adox %9, %6\n\t"
        "mulx 112(%11), %8, %9\n\t"
        "adcx %8, %6\n\t"
        "adox %9, %7\n\t"
        "mulx 120(%11), %8, %9\n\t"
        "adcx %8, %7\n\t"
        "mov $0, %8\n\t"
        "adox %8, %9\n\t"
        "adcx %8, %9\n\t"
        "mov %0, 152(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 216(%12), %9\n\t"
        "adox %10, %9\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 96(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %0\n\t"
        "adcx %8, %1\n\t"
        "adox %0, %2\n\t"
        "mulx 72(%11), %8, %0\n\t"
        "adcx %8, %2\n\t"
        "adox %0, %3\n\t"
        "mulx 80(%11), %8, %0\n\t"
        "adcx %8, %3\n\t"
        "adox %0, %4\n\t"
        "mulx 88(%11), %8, %0\n\t"
        "adcx %8, %4\n\t"
        "adox %0, %5\n\t"
        "mulx 96(%11), %8, %0\n\t"
        "adcx %8, %5\n\t"
        "adox %0, %6\n\t"
        "mulx 104(%11), %8, %0\n\t"
        "adcx %8, %6\n\t"
        "adox %0, %7\n\t"
        "mulx 112(%11), %8, %0\n\t"
        "adcx %8, %7\n\t"
        "adox %0, %9\n\t"
        "mulx 120(%11), %8, %0\n\t"
        "adcx %8, %9\n\t"
        "mov $0, %8\n\t"
        "adox %8, %0\n\t"
        "adcx %8, %0\n\t"
        "mov %1, 160(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 224(%12), %0\n\t"
        "adox %10, %0\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 104(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %1\n\t"
        "adcx %8, %2\n\t"
        "adox %1, %3\n\t"
        "mulx 72(%11), %8, %1\n\t"
        "adcx %8, %3\n\t"
        "adox %1, %4\n\t"
        "mulx 80(%11), %8, %1\n\t"
        "adcx %8, %4\n\t"
        "adox %1, %5\n\t"
        "mulx 88(%11), %8, %1\n\t"
        "adcx %8, %5\n\t"
        "adox %1, %6\n\t"
        "mulx 96(%11), %8, %1\n\t"
        "adcx %8, %6\n\t"
        "adox %1, %7\n\t"
        "mulx 104(%11), %8, %1\n\t"
        "adcx %8, %7\n\t"
        "adox %1, %9\n\t"
        "mulx 112(%11), %8, %1\n\t"
        "adcx %8, %9\n\t"
        "adox %1, %0\n\t"
        "mulx 120(%11), %8, %1\n\t"
        "adcx %8, %0\n\t"
        "mov $0, %8\n\t"
        "adox %8, %1\n\t"
        "adcx %8, %1\n\t"
        "mov %2, 168(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 232(%12), %1\n\t"
        "adox %10, %1\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 112(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %2\n\t"
        "adcx %8, %3\n\t"
        "adox %2, %4\n\t"
        "mulx 72(%11), %8, %2\n\t"
        "adcx %8, %4\n\t"
        "adox %2, %5\n\t"
        "mulx 80(%11), %8, %2\n\t"
        "adcx %8, %5\n\t"
        "adox %2, %6\n\t"
        "mulx 88(%11), %8, %2\n\t"
        "adcx %8, %6\n\t"
        "adox %2, %7\n\t"
        "mulx 96(%11), %8, %2\n\t"
        "adcx %8, %7\n\t"
        "adox %2, %9\n\t"
        "mulx 104(%11), %8, %2\n\t"
        "adcx %8, %9\n\t"
        "adox %2, %0\n\t"
        "mulx 112(%11), %8, %2\n\t"
        "adcx %8, %0\n\t"
        "adox %2, %1\n\t"
        "mulx 120(%11), %8, %2\n\t"
        "adcx %8, %1\n\t"
        "mov $0, %8\n\t"
        "adox %8, %2\n\t"
        "adcx %8, %2\n\t"
        "mov %3, 176(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 240(%12), %2\n\t"
        "adox %10, %2\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov 120(%12), %%rdx\n\t"
        "xor %8, %8\n\t"
        "mulx 64(%11), %8, %3\n\t"
        "adcx %8, %4\n\t"
        "adox %3, %5\n\t"
        "mulx 72(%11), %8, %3\n\t"
        "adcx %8, %5\n\t"
        "adox %3, %6\n\t"
        "mulx 80(%11), %8, %3\n\t"
        "adcx %8, %6\n\t"
        "adox %3, %7\n\t"
        "mulx 88(%11), %8, %3\n\t"
        "adcx %8, %7\n\t"
        "adox %3, %9\n\t"
        "mulx 96(%11), %8, %3\n\t"
        "adcx %8, %9\n\t"
        "adox %3, %0\n\t"
        "mulx 104(%11), %8, %3\n\t"
        "adcx %8, %0\n\t"
        "adox %3, %1\n\t"
        "mulx 112(%11), %8, %3\n\t"
        "adcx %8, %1\n\t"
        "adox %3, %2\n\t"
        "mulx 120(%11), %8, %3\n\t"
        "adcx %8, %2\n\t"
        "mov $0, %8\n\t"
        "adox %8, %3\n\t"
        "adcx %8, %3\n\t"
        "mov %4, 184(%12)\n\t"
        "xor %8, %8\n\t"
        "adcx 248(%12), %3\n\t"
        "adox %10, %3\n\t"
        "mov $0, %10\n\t"
        "adcx %8, %10\n\t"
        "adox %8, %10\n\t"
        "mov %5, 192(%12)\n\t"
        "mov %6, 200(%12)\n\t"
        "mov %7, 208(%12)\n\t"
        "mov %9, 216(%12)\n\t"
        "mov %0, 224(%12)\n\t"
        "mov %1, 232(%12)\n\t"
        "mov %2, 240(%12)\n\t"
        "mov %3, 248(%12)\n\t"
        "add %10, 256(%12)\n\t"
        : "=&r"(w0), "=&r"(w1), "=&r"(w2), "=&r"(w3), "=&r"(w4), "=&r"(w5), "=&r"(w6), "=&r"(w7),
          "=&r"(lo), "=&r"(hi), "=&r"(cb), "=&r"(src)
        : "r"(t), "m"(aslot), "m"(mslot), "m"(n0), "m"(bslot)
        : "rdx", "cc", "memory");
    return 1;
}
#else
int nurl_rsa16_sqrm_adx(unsigned long long *t, const unsigned long long *a,
                        const unsigned long long *m, unsigned long long n0) {
    (void)t; (void)a; (void)m; (void)n0;
    return 0;
}

int nurl_rsa16_mulm_adx(unsigned long long *t, const unsigned long long *a,
                        const unsigned long long *b, const unsigned long long *m,
                        unsigned long long n0) {
    (void)t; (void)a; (void)b; (void)m; (void)n0;
    return 0;
}
#endif
/* ── end of tools/gen_rsa_adx16.py ── */

/* Does this CPU have the IFMA tier — x86-64-v4 (AVX-512 F/BW/CD/DQ/VL,
 * with the OS saving ZMM state) + AVX-512 IFMA, the feature set of every
 * function that uses a nurl_v256_madd52* primitive? Cannon Lake, Ice
 * Lake and later Intel with AVX-512, Zen 4 and later AMD. `readnone` to
 * nurlc, like the AES answer. NURL_CPU_IFMA=0 takes it away, and so does
 * NURL_CPU_V3=0. */
int nurl_cpu_x86_ifma(void) {
    if (nurl__cpu_ifma < 0) nurl__cpu_detect();
    return nurl__cpu_ifma;
}

/* The IFMA tier's gate failure. */
void nurl_cpu_ifma_missing(void) {
    nurl_panic("this function needs AVX-512 IFMA (x86-64-v4 + AVX512_IFMA), "
               "which this CPU lacks; check nurl_cpu_has_ifma before calling it");
    abort();
}

/* The SHA tier's gate failure, as nurl_cpu_aes_missing is the AES
 * tier's. */
void nurl_cpu_sha_missing(void) {
    nurl_panic("this function needs the SHA extensions (x86-64-v2 + SHA), "
               "which this CPU lacks; check nurl_cpu_has_sha before calling it");
    abort();
}

void nurl_cpu_vaes512_missing(void) {
    nurl_panic("this function needs AVX-512 with VAES and VPCLMULQDQ (x86-64-v4 + AES + VAES), "
               "which this CPU lacks; check nurl_cpu_has_vaes512 before calling it");
    abort();
}

/* The VAES tier's gate failure, as nurl_cpu_aes_missing is the AES
 * tier's. */
void nurl_cpu_vaes_missing(void) {
    nurl_panic("this function needs VAES and VPCLMULQDQ (x86-64-v3 + AES + VAES), "
               "which this CPU lacks; check nurl_cpu_has_vaes before calling it");
    abort();
}

/* The gate's failure path: a function compiled for the crypto tier was
 * entered on a CPU without it. A panic rather than the SIGILL the first
 * AES instruction would raise — and recoverable like any other. A
 * program that wants a software path asks nurl_cpu_has_aes first. */
void nurl_cpu_aes_missing(void) {
#if defined(__aarch64__) || defined(_M_ARM64)
    nurl_panic("this function needs the ARMv8 Cryptographic Extension (AES and PMULL), "
               "which this CPU lacks; check nurl_cpu_has_aes before calling it");
#else
    nurl_panic("this function needs AES-NI and PCLMULQDQ (x86-64-v2 + AES), "
               "which this CPU lacks; check nurl_cpu_has_aes before calling it");
#endif
    abort();
}

/* Should nurlc start with CPU dispatch on? nurlc asks it of itself: it
 * emits no target triple, so the IR a NATIVE nurlc writes is compiled
 * for the host clang runs on — in practice its own — and both the `simd`
 * clones and the hardware crypto tier are x86-64 feature sets, which on
 * an AArch64 or RISC-V host must start switched off (an x86 intrinsic in
 * an AArch64 module is a codegen error). A wasm nurlc is not compiling
 * for the machine it runs on at all — its output goes wherever the
 * native compiler's would, and must match it byte for byte
 * (unikernel/tests/wasmc_gate.sh) — so it keeps the native default. */
long long nurl_cpu_dispatch_default(void) {
#if defined(__x86_64__) || defined(_M_X64) || defined(__wasm__)
    return 1;
#else
    return 0;
#endif
}

/* The architecture a NATIVE nurlc's output is compiled for by default —
 * its own (nurlc emits no target triple, so clang picks the host): 1
 * x86-64, 2 AArch64, 0 anything else. It decides which CPU-specific code
 * nurlc may emit without being told (`--target=` overrides): the `simd`
 * clones and the x86 crypto tiers on 1, the AArch64 crypto tier on 2,
 * neither on 0. A wasm nurlc answers 1, the native default, for the
 * reason nurl_cpu_dispatch_default gives. (That one is what nurlc asked
 * before it knew AArch64 had a tier; the committed bootstrap snapshot of
 * an older compiler still calls it.) */
long long nurl_host_arch(void) {
#if defined(__x86_64__) || defined(_M_X64) || defined(__wasm__)
    return 1;
#elif defined(__aarch64__) || defined(_M_ARM64)
    return 2;
#else
    return 0;
#endif
}

/* 1 when a NURL v128 lowers to real 128-bit vector registers — SSE2 on
 * x86-64, NEON on AArch64, simd128 on wasm — and 0 when it is scalarised,
 * as on a wasm32 module built without simd128. A kernel that only pays
 * off in registers (ChaCha20's four-blocks-a-lane layout keeps sixteen
 * vectors live: sixty-four scalars once scalarised) asks before it runs.
 * A link-time constant, so natively the question folds away. */
long long nurl_simd128_native(void) {
#if defined(__wasm__) && !defined(__wasm_simd128__)
    return 0;
#else
    return 1;
#endif
}

/* Indirect-call trampoline for the packages/gpu CPU backend. A CUDA-C kernel
 * compiled for the host (by cpu.nu, via the system C++ compiler) exposes a
 * fixed entry `void __cpu_launch(void** params, long long grid, long long
 * block)`; cpu.nu dlopen/dlsym's it into `fn` and calls it here — NURL's FFI
 * binds symbols by name and can't call an arbitrary function pointer, so this
 * tiny generic thunk (1 pointer + params + two i64 dims) bridges the gap. No
 * CUDA/GPU dependency; pure and always available. */
void nurl_cpu_launch(void *fn, void *params, long long grid, long long block) {
    /* params is an array of 8-byte cells (i64 addresses/values) — the
     * launcher reads it as long long* so the stride survives wasm32,
     * where void** would walk 4-byte slots. */
    if (fn) ((void (*)(long long *, long long, long long))fn)((long long *)params, grid, block);
}

/* Static-kernel registry hook. A build that links a generated
 * kernels_static.c (see packages/gpu tools) provides the strong
 * definition, mapping a kernel entry name to its precompiled serial
 * launcher — the no-compiler backend used by wasm builds (no dlopen, no
 * system C++ compiler in a browser) and by static native binaries. This
 * weak default keeps every other link working: the static backend then
 * reports "no kernels linked" and gpu_open falls through. */
__attribute__((weak)) void *nurl_static_kernel(const char *name) {
    (void)name;
    return 0;
}

/* WebGPU backend (gpu.nu backend 3) host imports. In a wasm build these
 * stay UNDEFINED so wasm-ld turns each into an `env` import the JS
 * embedder (packages/gpu/web/webgpu.js) provides — hence the __wasi__
 * guard. A native link never selects backend 3, but gpu.nu's dead
 * webgpu branches still reference the symbols; these no-op weak stubs
 * let those links resolve. */
#if !defined(__wasi__)
__attribute__((weak)) long long wgpu_pipeline(const char *name) { (void)name; return 0; }
__attribute__((weak)) long long wgpu_alloc(long long bytes) { (void)bytes; return 0; }
__attribute__((weak)) void wgpu_free(long long id) { (void)id; }
__attribute__((weak)) long long wgpu_upload(long long id, void *host, long long bytes) { (void)id; (void)host; (void)bytes; return -1; }
__attribute__((weak)) long long wgpu_download(void *host, long long id, long long bytes) { (void)host; (void)id; (void)bytes; return -1; }
__attribute__((weak)) long long wgpu_dtod(long long dst, long long src, long long bytes) { (void)dst; (void)src; (void)bytes; return -1; }
__attribute__((weak)) long long wgpu_launch(long long pipeline, long long total, void *args, long long nargs) { (void)pipeline; (void)total; (void)args; (void)nargs; return -1; }
#endif

/* Recursively reclaim a Vec/String backing store. `ctl` is the Vec
 * control block (slot 0 = data ptr, slot 1 = len, slot 2 = cap). When
 * `elem_drop` is non-NULL it is invoked on a POINTER to each live
 * element (`data + i*elem_size`) before the buffer is freed — the
 * compiler passes a generated `drop_ptr__T` thunk for element types
 * that own resources, or NULL for trivial elements. Mirrors vec.nu's
 * free, including the packed-string layout (data sits at ctl+24) where
 * the data buffer must NOT be freed separately. NULL ctl is a no-op so
 * an empty/None-derived handle is safe. Used by the auto-generated
 * Drop functions for boxed-payload enum trees.
 *
 * Two halves (Agora #296). The element loop holds six values across its
 * calls, so a body that contains it saves six callee-saved registers on
 * entry, before it has looked at `elem_drop`. Most drops have no element
 * to drop: a String, a ( Vec u ), a Json leaf. So nurl_vec_drop handles
 * that case itself, keeping only `ctl` across one call, and tail-calls
 * nurl__vec_drop_elems, the general body, when there is an `elem_drop`. */
/* The elements' loop. The batch ends last, the Vec's storage already
 * freed: the collection its end may start runs destructors, and one that
 * panics leaves this function for good (AGORA-1064: the buffer and the
 * control block leaked). */
__attribute__((noinline)) static void nurl__vec_drop_run(void *ctl, char *base, long long len,
                                                         void (*elem_drop)(void*), long long elem_size) {
    nurl__cc_batch++;
    for (long long i = 0; i < len; i++) elem_drop(base + i*elem_size);
    if (base != (char*)ctl + 24) nurl_free(base);
    nurl_free(ctl);
    if (--nurl__cc_batch == 0) nurl__cc_batch_end();
}
/* The drops `main` ends with that release memory and do nothing else come
 * between these two calls (nurlc: "The drops main ends with"). The process
 * gives all of it back when it ends, a moment later: a container's elements
 * are not gone through. Under a sanitizer, or on Valgrind, they are. */
static __thread int nurl__exit_drops;
NURL_TLS_FN void nurl_exit_begin(void) {
#if !defined(NURL__SC_ASAN) && !defined(NURL_TSAN)
    if (nurl__on_valgrind()) return;
    nurl__exit_drops = 1;
#endif
}
NURL_TLS_FN void nurl_exit_end(void) { nurl__exit_drops = 0; }
__attribute__((noinline)) static void nurl__vec_drop_elems(void *ctl, void (*elem_drop)(void*), long long elem_size) {
    if (nurl__exit_drops) return;
    long long *c = (long long*)ctl;
    void *data = (void*)(intptr_t)c[0];
    long long len = c[1];
    /* A borrowed view (vec_borrow_raw: cap < 0) owns neither its elements
     * nor its buffer — only the control block, exactly as vec_free treats
     * it. nurl_free, not free: an owned handle may sit in the panic
     * journal, and only nurl_free takes it out. */
    if (c[2] < 0) { nurl_free(ctl); return; }
    if (data && elem_size > 0 && len > 0) { nurl__vec_drop_run(ctl, (char*)data, len, elem_drop, elem_size); return; }
    if (data && data != (void*)((char*)ctl + 24)) nurl_free(data);
    nurl_free(ctl);
}
void nurl_vec_drop(void *ctl, void (*elem_drop)(void*), long long elem_size) {
    if (!ctl) return;
    if (elem_drop) { nurl__vec_drop_elems(ctl, elem_drop, elem_size); return; }
    long long *c = (long long*)ctl;
    void *data = (void*)(intptr_t)c[0];
    /* The buffer goes unless the handle is a view (cap < 0: it owns only
     * the control block) or a packed String (data at ctl+24, inside it). */
    if (c[2] >= 0 && data && data != (void*)((char*)ctl + 24)) nurl_free(data);
    nurl_free(ctl);
}

/* `( mem_drop_range [A] data from to )`: drop the elements [from, to) of
 * the buffer at `data`, which their Vec has given up (vec_truncate,
 * vec_clear: the length is already short). The Vec lives on, so only the
 * elements go. The compiler emits no call for elements that own nothing,
 * and calls nurl_vec_drop_range_dtor (below, after the panic frames) for
 * elements that may run a destructor of the program's own. */
void nurl_vec_drop_range(void *data, long long from, long long to,
                         void (*elem_drop)(void*), long long elem_size) {
    if (!data || !elem_drop || elem_size <= 0) return;
    char *base = (char*)data;
    for (long long i = from; i < to; i++) elem_drop(base + i*elem_size);
}

/* Empty slot `idx` of a Vec whose element was handed to a consumer while
 * the Vec still held it (a `vec_get` payload freed by hand): the Vec's own
 * drop then skips it. Looked up through the control block at this moment,
 * so a buffer that moved since the read is still addressed correctly.
 * [off, off+n) is the part emptied: the element, or one field of it.
 * `cond` is a `_Bool`, as nurlc passes it (`i1 zeroext`, which defines its
 * low byte alone): read as an `int`, the bytes above it were whatever the
 * register held, and a slot the code was told to keep was emptied. */
void nurl_vec_slot_clear_if(_Bool cond, void *ctl, long long idx, long long esize,
                            long long off, long long n) {
    if (!cond || !ctl || idx < 0 || esize <= 0 || off < 0 || n <= 0 || off + n > esize) return;
    long long *c = (long long*)ctl;
    if (idx >= c[1]) return;
    memset((char*)(intptr_t)c[0] + idx * esize + off, 0, (size_t)n);
}

/* The same, for a value taken out whole by its payload binding (`^ e` out
 * of a `vec_get`): empty the slot that holds THAT value, compared byte for
 * byte over [off, off+n) with `val`, the binding's copy. Slot `idx`, where it
 * was read, first; a call that moved the elements between slots since
 * (vec_swap, vec_insert, vec_reverse, a sort) has put it in another, which is
 * then found by the same compare. Emptied by index alone, the slot held
 * another element after a swap: that one leaked, and the Vec still dropped
 * the value handed on (agora #373). A handle's bytes name the buffer it
 * owns, so two live slots never hold the same owning value. */
void nurl_vec_slot_take_if(_Bool cond, void *ctl, long long idx, long long esize,
                           long long off, long long n, const void *val) {
    if (!cond || !ctl || !val || esize <= 0 || off < 0 || n <= 0 || off + n > esize) return;
    long long *c = (long long*)ctl;
    char *base = (char*)(intptr_t)c[0];
    long long len = c[1];
    if (idx >= 0 && idx < len && memcmp(base + idx * esize + off, val, (size_t)n) == 0) {
        memset(base + idx * esize + off, 0, (size_t)n);
        return;
    }
    for (long long i = 0; i < len; i++) {
        char *p = base + i * esize + off;
        if (i != idx && memcmp(p, val, (size_t)n) == 0) { memset(p, 0, (size_t)n); return; }
    }
}

/* …for a value with padding, whose padding bytes say nothing (`{ i1, ptr }`
 * as an option of a handle has seven of them): compared part by part. `parts`
 * holds the offset, within [off, off+n), and the size of each, a pair of
 * zeroes behind the last. */
static int nurl__same_parts(const char *p, const char *v, const long long *parts) {
    for (; parts[1] > 0; parts += 2)
        if (memcmp(p + parts[0], v + parts[0], (size_t)parts[1]) != 0) return 0;
    return 1;
}
void nurl_vec_slot_take_parts_if(_Bool cond, void *ctl, long long idx, long long esize,
                                 long long off, long long n, const void *val,
                                 const long long *parts) {
    if (!cond || !ctl || !val || !parts || esize <= 0 || off < 0 || n <= 0 || off + n > esize) return;
    long long *c = (long long*)ctl;
    char *base = (char*)(intptr_t)c[0];
    long long len = c[1];
    if (idx >= 0 && idx < len && nurl__same_parts(base + idx * esize + off, val, parts)) {
        memset(base + idx * esize + off, 0, (size_t)n);
        return;
    }
    for (long long i = 0; i < len; i++) {
        char *p = base + i * esize + off;
        if (i != idx && nurl__same_parts(p, val, parts)) { memset(p, 0, (size_t)n); return; }
    }
}

/* Deep copy of a Vec / String control block (docs/MEMORY.md §7.6): the
 * compiler stores a COPY when a borrowed handle is put somewhere that owns
 * it (a struct field, a container element), so the new owner and the old
 * one never free the same buffer. `elem_clone`, when non-NULL, replaces
 * each copied element in place with its own deep copy. One spare zero byte
 * keeps a String's data NUL-terminated. A borrowed view (cap < 0) copies
 * into an ordinary owned Vec. */
void *nurl_vec_clone(void *ctl, void (*elem_clone)(void*), long long elem_size) {
    if (!ctl) return NULL;
    long long *c = (long long*)ctl;
    long long len = c[1] > 0 ? c[1] : 0;
    long long bytes = len * elem_size;
    long long *n;
    char *data;
    /* A short copy lies in its handle's own block, the packed layout
     * (core/string.nu, __sbuf_with_room: a buffer up to 488 bytes there,
     * and here). An element of 16 bytes or more may ask for more than the
     * 8-byte alignment of that place, and has a buffer of its own. */
    if (elem_size < 16 && bytes < 488) {
        n = (long long*)nurl_alloc(24 + bytes + 1);
        data = (char*)(n + 3);
    } else {
        n = (long long*)nurl_alloc(24);
        data = (char*)nurl_alloc(bytes + 1);
    }
    if (bytes > 0) memcpy(data, (void*)(intptr_t)c[0], (size_t)bytes);
    data[bytes] = 0;
    n[0] = (long long)(intptr_t)data;
    n[1] = len;
    n[2] = len;
    if (elem_clone && elem_size > 0)
        for (long long i = 0; i < len; i++) elem_clone(data + i*elem_size);
    return n;
}

/* Back-compat alias. */
void* nurl_malloc(long long bytes) { return nurl_alloc(bytes); }

/* Platform-opaque sizeof bridge.
 *
 * POSIX/Win32 expose many types whose layout varies per platform
 * (pthread_mutex_t is 40 / 48 / 64 bytes on glibc-x86_64 / glibc-aarch64
 * / macOS, plus a different shape via winpthreads on Win32). NURL's
 * cell_for_native allocates `nurl_native_sizeof(name)` bytes via this
 * table. Returns -1 for unknown names — treated as a portability bug. */

#include <sys/types.h>
#include <sys/stat.h>
#include <time.h>
#ifndef __wasi__
#  include <signal.h>
#endif
#ifdef _WIN32
#  include <winsock2.h>
#  include <ws2tcpip.h>
#  include <windows.h>
/* pthreads: winpthreads, or the Win32 shim near the top of this file. */

/* ── The application manifest every NURL image carries ──────────────
 *
 * NURL strings are UTF-8, and a Windows process speaks its ANSI code page
 * (cp1252 on most western machines) wherever a narrow API is used: argv,
 * getenv, fopen and _open, CreateFileA, MoveFileExA, FindFirstFileA. So
 * `ncode -p "äiti"` handed the program byte 0xE4 for ä, a file name with
 * a non-ASCII character came in as ANSI bytes, and nurl_file_map, which
 * alone converts its path as UTF-8, disagreed with the rest of the file
 * layer (AGORA-1135). A manifest whose activeCodePage is UTF-8 makes the
 * process's ANSI code page 65001 (Windows 10 1903 and later), and every
 * one of those APIs then speaks UTF-8. The console's code page is the
 * console's own (AGORA-1134).
 *
 * It lives here, in the runtime object, because every Windows image links
 * that object and nothing else is common to all of them: nurl.bat with
 * clang (link.exe or lld-link) and with the bundled zig (lld, MinGW), the
 * Linux-hosted cross link with mingw-w64's GNU ld, and the toolchain's
 * own nurlc, nurlpkg and nurlfmt. Each of those linkers merges the
 * .rsrc$01 / .rsrc$02 sections of its objects into the image's resource
 * section, the shape a resource compiler (cvtres, windres) writes; the
 * three were each checked to load the manifest (GetACP() == 65001). No
 * resource compiler takes part in any build, and no link line changes.
 *
 * The tree is the one llvm-rc writes for `1 24 "file"`: RT_MANIFEST (24)
 * → id 1 → language 0x0409 → a data entry. Offsets in the tree count from
 * the start of .rsrc ($01 comes first, and this is the image's only
 * resource object); the data entry holds the manifest's RVA (`.rva`, an
 * image-relative relocation). asInvoker keeps Windows' installer
 * detection away from a program named like an installer. */
__asm__(
    ".section .rsrc$01,\"dr\"\n"
    ".p2align 2\n"
    "nurl__rsrc_root:\n"
    "  .long 0, 0\n  .short 0, 0, 0, 1\n"
    "  .long 24, 0x80000000 + (nurl__rsrc_name - nurl__rsrc_root)\n"
    "nurl__rsrc_name:\n"
    "  .long 0, 0\n  .short 0, 0, 0, 1\n"
    "  .long 1, 0x80000000 + (nurl__rsrc_lang - nurl__rsrc_root)\n"
    "nurl__rsrc_lang:\n"
    "  .long 0, 0\n  .short 0, 0, 0, 1\n"
    "  .long 0x0409, nurl__rsrc_entry - nurl__rsrc_root\n"
    "nurl__rsrc_entry:\n"
    "  .rva nurl__rsrc_manifest\n"
    "  .long nurl__rsrc_manifest_end - nurl__rsrc_manifest, 0, 0\n"
    ".section .rsrc$02,\"dr\"\n"
    ".p2align 3\n"
    "nurl__rsrc_manifest:\n"
    "  .ascii \"<?xml version=\\\"1.0\\\" encoding=\\\"UTF-8\\\" standalone=\\\"yes\\\"?>\\n\"\n"
    "  .ascii \"<assembly xmlns=\\\"urn:schemas-microsoft-com:asm.v1\\\" manifestVersion=\\\"1.0\\\">\\n\"\n"
    "  .ascii \"<trustInfo xmlns=\\\"urn:schemas-microsoft-com:asm.v3\\\"><security><requestedPrivileges>\"\n"
    "  .ascii \"<requestedExecutionLevel level=\\\"asInvoker\\\" uiAccess=\\\"false\\\"/>\"\n"
    "  .ascii \"</requestedPrivileges></security></trustInfo>\\n\"\n"
    "  .ascii \"<application xmlns=\\\"urn:schemas-microsoft-com:asm.v3\\\"><windowsSettings>\"\n"
    "  .ascii \"<activeCodePage xmlns=\\\"http://schemas.microsoft.com/SMI/2019/WindowsSettings\\\">UTF-8</activeCodePage>\"\n"
    "  .ascii \"</windowsSettings></application>\\n</assembly>\\n\"\n"
    "nurl__rsrc_manifest_end:\n"
    ".text\n");

/* ── MSVC-target libc compat (mingw-w64 ships these, UCRT doesn't) ──
 *
 * Three tiers:
 *   (a) Real implementations for functions the stdlib calls on the
 *       Windows path too: clock_gettime / nanosleep (std/time.nu) and
 *       mkstemp (std/fs.nu fs_tempfile).
 *   (b) CLOCK_* macros so nurl_native_constant's #ifdef blocks below
 *       report the values our clock_gettime understands.
 *   (c) Unreachable link-time stubs for POSIX symbols the IR declares
 *       but only calls on the runtime-gated POSIX path (same pattern
 *       as the mmap/setenv stubs at the top of this file). */
#  ifndef __MINGW32__
#    include <io.h>
#    include <direct.h>   /* _chdir */
#    include <fcntl.h>
#    include <share.h>
#    include <bcrypt.h>
#    pragma comment(lib, "bcrypt.lib")

#    ifndef CLOCK_REALTIME
#      define CLOCK_REALTIME  0
#    endif
#    ifndef CLOCK_MONOTONIC
#      define CLOCK_MONOTONIC 1
#    endif

int mkstemp(char *tmpl) {
    static const char alpha[] =
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    if (!tmpl) { errno = EINVAL; return -1; }
    size_t len = strlen(tmpl);
    if (len < 6 || strcmp(tmpl + len - 6, "XXXXXX") != 0) {
        errno = EINVAL;
        return -1;
    }
    char *x = tmpl + len - 6;
    for (int attempt = 0; attempt < 128; attempt++) {
        unsigned char rnd[6];
        if (BCryptGenRandom(NULL, rnd, sizeof rnd,
                            BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
            /* RNG failure fallback — _O_EXCL still guarantees no
             * silent collision, this only affects unpredictability. */
            unsigned seed = (unsigned)(GetTickCount64()
                          ^ GetCurrentProcessId()
                          ^ (uintptr_t)tmpl ^ (unsigned)attempt * 2654435761u);
            for (int i = 0; i < 6; i++) {
                seed = seed * 1103515245u + 12345u;
                rnd[i] = (unsigned char)(seed >> 16);
            }
        }
        for (int i = 0; i < 6; i++) x[i] = alpha[rnd[i] % 62];
        int fd = -1;
        if (_sopen_s(&fd, tmpl, _O_CREAT | _O_EXCL | _O_RDWR | _O_BINARY,
                     _SH_DENYNO, _S_IREAD | _S_IWRITE) == 0)
            return fd;
        if (errno != EEXIST) return -1;
    }
    errno = EEXIST;
    return -1;
}

/* (c) Unreachable on the Windows path (dir listing goes through
 * FindFirstFileA, process/signal/net through Win32) — these exist so
 * lld-link resolves the IR's declare lines. */
/* Terminal size — the ONE ioctl the stdlib issues (term.nu, TIOCGWINSZ).
 * 0x5413 is Linux's request value, reused here purely as the sentinel
 * nurl_native_constant hands out below: the pair only has to agree with
 * itself. Fills the POSIX `struct winsize` shape (four u16: row, col,
 * xpixel, ypixel) from the console's real geometry, so term_width /
 * term_height WORK in a Windows console rather than merely linking and
 * falling back to $COLUMNS. Every other request is ENOSYS. */
/* POSIX names the IR declares that UCRT spells with an underscore (or
 * lacks). The real ones forward; the termios trio are runtime-gated
 * link stubs — term.nu's raw mode reports failure cleanly on a console
 * that has no termios, and the symbols exist so ANY program importing
 * term.nu links (term_progress only wanted a progress bar and died with
 * LNK1120 for raw-mode functions it never calls). */
/* Signatures mirror UCRT's own NONSTDC declarations exactly — when those
 * are in scope, a mismatched definition is a compile error. The IR calls
 * `i64 @write`; a 32-bit C return lands zero-extended in RAX on x64, the
 * same contract every other narrow extern already rides. */
int write(int fd, const void *buf, unsigned int n) {
    return _write(fd, buf, n);
}
int chdir(const char *path)                { return _chdir(path); }
void *opendir(const char *path)            { (void)path; errno = ENOSYS; return NULL; }
void *readdir(void *d)                     { (void)d; errno = ENOSYS; return NULL; }
int   closedir(void *d)                    { (void)d; errno = ENOSYS; return -1; }
#  endif /* !__MINGW32__ */

/* ── Windows POSIX-compat shared by BOTH ABIs (MSVC and MinGW) ──────
 *
 * These lived in the MSVC-only tier above on the theory that mingw-w64
 * ships them. Its HEADERS do; the functions live in libwinpthread
 * (clock_gettime / nanosleep) or nowhere at all (readlink, fork, poll,
 * termios), and the bundled zig's MinGW link carries neither — so
 * stdlib\runtime.mingw.o lacked them and anything importing std/net or
 * ext/http failed to link on Windows (reported in the field on
 * v0.27.0). One definition for both ABIs; the MSVC pragma tier keeps
 * only what mingw genuinely provides (the _write forward, mkstemp, the
 * dirent trio). */
#  include <io.h>     /* _get_osfhandle — both ABIs spell it this way */

/* POSIX's isatty answers 1 for a terminal. The C runtime's, UCRT's
 * _isatty and the msvcrt isatty a MinGW link binds alike, answers 64
 * (which a caller testing `== 1` read as "not a terminal": ncode --wizard
 * refused every Windows console), and answers it for ANY character
 * device: NUL, a printer, a serial port. A terminal here is a console,
 * the one device GetConsoleMode accepts: 1 for it, else 0 with ENOTTY.
 * Defined for both ABIs: this object comes before the CRT in the link,
 * so the MinGW image takes this one over msvcrt's. */
int isatty(int fd) {
    DWORD mode;
    HANDLE h = (HANDLE)_get_osfhandle(fd);
    if (h != INVALID_HANDLE_VALUE && _isatty(fd) && GetConsoleMode(h, &mode)) return 1;
    errno = ENOTTY;
    return 0;
}
#  ifndef CLOCK_REALTIME
#    define CLOCK_REALTIME  0
#  endif
#  ifndef CLOCK_MONOTONIC
#    define CLOCK_MONOTONIC 1
#  endif

/* UCRT <time.h> defines struct timespec (time_t tv_sec; long tv_nsec)
 * but no clock_gettime — only timespec_get. NURL allocates 16 zeroed
 * bytes and peeks slot 1 as i64, so the 4 pad bytes after the 32-bit
 * tv_nsec must stay zero — we only ever store through the long. */
int clock_gettime(int clk, struct timespec *ts) {
    if (!ts) { errno = EINVAL; return -1; }
    if (clk == CLOCK_MONOTONIC) {
        static LARGE_INTEGER freq;  /* benign race: same value either way */
        if (!freq.QuadPart) QueryPerformanceFrequency(&freq);
        LARGE_INTEGER c;
        QueryPerformanceCounter(&c);
        ts->tv_sec  = (time_t)(c.QuadPart / freq.QuadPart);
        ts->tv_nsec = (long)((c.QuadPart % freq.QuadPart) * 1000000000LL
                             / freq.QuadPart);
        return 0;
    }
    if (clk != CLOCK_REALTIME) { errno = EINVAL; return -1; }
    FILETIME ft;
    GetSystemTimePreciseAsFileTime(&ft);
    ULARGE_INTEGER u;
    u.LowPart  = ft.dwLowDateTime;
    u.HighPart = ft.dwHighDateTime;
    /* 100 ns ticks, 1601 epoch → Unix epoch. */
    unsigned long long t = u.QuadPart - 116444736000000000ULL;
    ts->tv_sec  = (time_t)(t / 10000000ULL);
    ts->tv_nsec = (long)(t % 10000000ULL) * 100;
    return 0;
}

/* Sleep() can't be interrupted by POSIX signals on Windows, so this
 * never reports EINTR / a remainder. req may alias rem (time.nu passes
 * the same buffer twice) — read req fully before touching rem. */
int nanosleep(const struct timespec *req, struct timespec *rem) {
    if (!req) { errno = EINVAL; return -1; }
    long long ms = (long long)req->tv_sec * 1000
                 + (req->tv_nsec + 999999L) / 1000000L;
    if (rem) { rem->tv_sec = 0; rem->tv_nsec = 0; }
    if (ms <= 0) return 0;
    Sleep(ms > 0xFFFFFFFELL ? 0xFFFFFFFEUL : (DWORD)ms);
    return 0;
}

int  tcgetattr(int fd, char *buf)          { (void)fd; (void)buf; errno = ENOSYS; return -1; }
int  tcsetattr(int fd, int act, const char *buf) {
    (void)fd; (void)act; (void)buf; errno = ENOSYS; return -1;
}
void cfmakeraw(char *buf)                  { (void)buf; }

#define NURL_WIN_TIOCGWINSZ 0x5413
int ioctl(int fd, long long req, void *argp) {
    if (req == NURL_WIN_TIOCGWINSZ && argp) {
        HANDLE h = (HANDLE)_get_osfhandle(fd);
        CONSOLE_SCREEN_BUFFER_INFO bi;
        if (h != INVALID_HANDLE_VALUE && GetConsoleScreenBufferInfo(h, &bi)) {
            unsigned short *ws = (unsigned short *)argp;
            ws[0] = (unsigned short)(bi.srWindow.Bottom - bi.srWindow.Top + 1);
            ws[1] = (unsigned short)(bi.srWindow.Right - bi.srWindow.Left + 1);
            ws[2] = 0;
            ws[3] = 0;
            return 0;
        }
        errno = ENOTTY;
        return -1;
    }
    (void)fd; (void)argp;
    errno = ENOSYS;
    return -1;
}
/* POSIX readlink(2): a symbolic link's target, or a junction's (the
 * directory link Windows makes without Developer Mode), in the code page
 * the rest of this file layer speaks (CreateSymbolicLinkA, GetFileAttributesA
 * …), so what symlink() was given comes back byte for byte. Like POSIX it
 * writes no NUL and truncates at n; EINVAL for anything that is not a link
 * — a plain file or directory, or another kind of reparse point.
 *
 * The link is opened itself (OPEN_REPARSE_POINT; BACKUP_SEMANTICS lets a
 * directory open) and its reparse data read. The print name is the target
 * as it was written (`..\gpu`, `C:\x`); the substitute name, used only when
 * a link has no print name, carries the NT prefix `\??\` an absolute target
 * is stored with. The data's layout is the SDK's REPARSE_DATA_BUFFER, which
 * lives in the driver kit's ntifs.h — so it is spelled out here. */
#  include <winioctl.h>
#  ifndef IO_REPARSE_TAG_SYMLINK
#    define IO_REPARSE_TAG_SYMLINK     0xA000000CUL
#  endif
#  ifndef IO_REPARSE_TAG_MOUNT_POINT
#    define IO_REPARSE_TAG_MOUNT_POINT 0xA0000003UL
#  endif
#  ifndef MAXIMUM_REPARSE_DATA_BUFFER_SIZE
#    define MAXIMUM_REPARSE_DATA_BUFFER_SIZE (16 * 1024)
#  endif
typedef struct {
    ULONG  tag;
    USHORT data_len, reserved;
    USHORT sub_off, sub_len, print_off, print_len;
    /* A symbolic link has a ULONG of flags here; a junction does not. */
} NurlReparseHead;

long long readlink(const char *p, char *buf, unsigned long long n) {
    if (!p || (!buf && n)) { errno = EINVAL; return -1; }
    HANDLE h = CreateFileA(p, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING,
                           FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE) {
        DWORD e = GetLastError();
        errno = (e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND) ? ENOENT
              : (e == ERROR_ACCESS_DENIED) ? EACCES : EIO;
        return -1;
    }
    /* On the heap: 16 KB is too much to put on a fiber's stack. ULONG
     * elements keep it aligned for the reads below. */
    ULONG *rd = (ULONG *)malloc(MAXIMUM_REPARSE_DATA_BUFFER_SIZE);
    if (!rd) { CloseHandle(h); errno = ENOMEM; return -1; }
    DWORD got = 0;
    BOOL ok = DeviceIoControl(h, FSCTL_GET_REPARSE_POINT, NULL, 0,
                              rd, MAXIMUM_REPARSE_DATA_BUFFER_SIZE, &got, NULL);
    DWORD e = ok ? 0 : GetLastError();
    CloseHandle(h);
    long long r = -1;
    const NurlReparseHead *hd = (const NurlReparseHead *)rd;
    size_t path_at = 0;
    if (!ok)
        errno = (e == ERROR_NOT_A_REPARSE_POINT) ? EINVAL : EIO;
    else if (got >= sizeof *hd + sizeof(ULONG) && hd->tag == IO_REPARSE_TAG_SYMLINK)
        path_at = sizeof *hd + sizeof(ULONG);
    else if (got >= sizeof *hd && hd->tag == IO_REPARSE_TAG_MOUNT_POINT)
        path_at = sizeof *hd;
    else
        errno = EINVAL;
    if (path_at) {
        USHORT off = hd->print_len ? hd->print_off : hd->sub_off;
        USHORT len = hd->print_len ? hd->print_len : hd->sub_len;
        if (path_at + (size_t)off + len > got) { errno = EIO; goto done; }
        const WCHAR *w = (const WCHAR *)((const char *)rd + path_at + off);
        int wn = (int)(len / sizeof(WCHAR));
        if (!hd->print_len && wn >= 4 && w[0] == L'\\' && w[1] == L'?' &&
            w[2] == L'?' && w[3] == L'\\') {
            w += 4; wn -= 4;
            /* `\??\UNC\server\share` is `\\server\share`: two characters
             * on, the C of UNC becomes the second backslash (the buffer
             * is this call's own). */
            if (wn >= 4 && w[0] == L'U' && w[1] == L'N' && w[2] == L'C' && w[3] == L'\\') {
                w += 2; wn -= 2;
                ((WCHAR *)w)[0] = L'\\';
            }
        }
        int mb = wn ? WideCharToMultiByte(CP_ACP, 0, w, wn, NULL, 0, NULL, NULL) : 0;
        if (wn && mb <= 0) { errno = EIO; goto done; }
        if ((unsigned long long)mb <= n) {
            if (mb) WideCharToMultiByte(CP_ACP, 0, w, wn, buf, mb, NULL, NULL);
            r = mb;
        } else {
            /* POSIX truncates at n; WideCharToMultiByte would rather fail
             * than cut a name short, so the whole name goes through a
             * scratch buffer. */
            char *tmp = (char *)malloc((size_t)mb);
            if (!tmp) { errno = ENOMEM; goto done; }
            WideCharToMultiByte(CP_ACP, 0, w, wn, tmp, mb, NULL, NULL);
            memcpy(buf, tmp, (size_t)n);
            free(tmp);
            r = (long long)n;
        }
    }
done:
    free(rd);
    return r;
}
int  fork(void)                            { errno = ENOSYS; return -1; }
int  waitpid(int pid, int *st, int flags)  { (void)pid; (void)st; (void)flags; errno = ENOSYS; return -1; }
int  pipe(int fds[2])                      { (void)fds; errno = ENOSYS; return -1; }
int  kill(int pid, int sig)                { (void)pid; (void)sig; errno = ENOSYS; return -1; }
int  setpgid(int pid, int pgid)            { (void)pid; (void)pgid; errno = ENOSYS; return -1; }
int  fcntl(int fd, int cmd, ...)           { (void)fd; (void)cmd; errno = ENOSYS; return -1; }
int  poll(void *fds, unsigned long n, int timeout) {
    (void)fds; (void)n; (void)timeout; errno = ENOSYS; return -1;
}


#elif !defined(__wasi__)
#  include <pthread.h>
#  include <sys/socket.h>
#  include <sys/un.h>
#  include <netinet/in.h>
#  ifdef __linux__
#    include <netinet/udp.h>   /* UDP_SEGMENT / UDP_GRO for posix_const */
#  endif
#  include <fcntl.h>
#  include <poll.h>
#  include <sys/wait.h>
#  include <unistd.h>
#  include <sys/mman.h>
#  include <termios.h>
#endif

/* std/thread.nu's Cond: a condition variable a FIBER can wait on. The
 * pthread one is for threads; a fiber that waited on it would stop its
 * worker thread, and with it every fiber on that worker — the one that
 * would signal included (agora #255). So the runtime keeps the fibers
 * waiting on it in a list of its own, under a lock of its own (a waker
 * need not hold the caller's mutex), and parks them instead
 * (runtime_ffi.c §19, nurl_fcond_*). Laid out here because the NURL side
 * sizes the block by name (nurl_native_sizeof "nurl_fcond_t"); the
 * unikernel's pthread_cond_t, which parks its coroutines already, takes
 * the front of the same block (runtime_bare.c §9). */
typedef struct NurlFCond {
    pthread_cond_t cv;        /* threads */
    int            lk;        /* __atomic spinlock over head/tail */
    void          *head;      /* parked fibers, oldest first */
    void          *tail;
} NurlFCond;

long long nurl_native_sizeof(const char *name) {
    if (!name) return -1;
    /* pthread family — same names on every platform now that Win32
     * uses winpthreads. Returns sizeof of the platform's actual
     * pthread_*_t struct so a Cell can hold it. */
    if (strcmp(name, "pthread_mutex_t")     == 0) return (long long)sizeof(pthread_mutex_t);
    if (strcmp(name, "pthread_cond_t")      == 0) return (long long)sizeof(pthread_cond_t);
    if (strcmp(name, "nurl_fcond_t")        == 0) return (long long)sizeof(NurlFCond);
    if (strcmp(name, "pthread_t")           == 0) return (long long)sizeof(pthread_t);
    if (strcmp(name, "pthread_attr_t")      == 0) return (long long)sizeof(pthread_attr_t);
    if (strcmp(name, "pthread_mutexattr_t") == 0) return (long long)sizeof(pthread_mutexattr_t);
    if (strcmp(name, "pthread_condattr_t")  == 0) return (long long)sizeof(pthread_condattr_t);
    if (strcmp(name, "pthread_rwlock_t")    == 0) return (long long)sizeof(pthread_rwlock_t);
#if defined(_WIN32) || defined(__wasi__)
    if (strcmp(name, "sigset_t")            == 0) return 8;
#else
    if (strcmp(name, "sigset_t")            == 0) return (long long)sizeof(sigset_t);
#endif
    if (strcmp(name, "struct stat")         == 0) return (long long)sizeof(struct stat);
    if (strcmp(name, "struct timespec")     == 0) return (long long)sizeof(struct timespec);
#ifndef __wasi__
    if (strcmp(name, "struct sockaddr_in")  == 0) return (long long)sizeof(struct sockaddr_in);
    if (strcmp(name, "struct sockaddr_in6") == 0) return (long long)sizeof(struct sockaddr_in6);
    if (strcmp(name, "struct sockaddr_storage") == 0) return (long long)sizeof(struct sockaddr_storage);
#endif
#if !defined(_WIN32) && !defined(__wasi__)
    if (strcmp(name, "struct pollfd")       == 0) return (long long)sizeof(struct pollfd);
    if (strcmp(name, "pid_t")               == 0) return (long long)sizeof(pid_t);
    if (strcmp(name, "struct termios")      == 0) return (long long)sizeof(struct termios);
#endif
    if (strcmp(name, "int")                 == 0) return (long long)sizeof(int);
    if (strcmp(name, "long")                == 0) return (long long)sizeof(long);
    if (strcmp(name, "size_t")              == 0) return (long long)sizeof(size_t);
    if (strcmp(name, "off_t")               == 0) return (long long)sizeof(off_t);
    if (strcmp(name, "time_t")              == 0) return (long long)sizeof(time_t);
    return -1;
}

/* Integer-constant counterpart to nurl_native_sizeof — used by
 * stdlib/core/posix.nu when a constant's value varies per platform
 * (O_NONBLOCK is 2048 on glibc, 4 on macOS; signal numbers differ
 * between Linux and macOS; etc.). Win32/WASI return -1 for POSIX-only
 * names — NURL callers gate the whole code path on a target check. */
static long long nurl__native_constant_scan(const char *name) {
    if (strcmp(name, "PATH_LIST_SEPARATOR") == 0) {
#ifdef _WIN32
        return ';';
#else
        return ':';
#endif
    }
#if !defined(_WIN32) && !defined(__wasi__)
    if (strcmp(name, "F_GETFL")     == 0) return F_GETFL;
    if (strcmp(name, "F_SETFL")     == 0) return F_SETFL;
    if (strcmp(name, "F_GETFD")     == 0) return F_GETFD;
    if (strcmp(name, "F_SETFD")     == 0) return F_SETFD;
    if (strcmp(name, "FD_CLOEXEC")  == 0) return FD_CLOEXEC;
    if (strcmp(name, "F_DUPFD_CLOEXEC") == 0) return F_DUPFD_CLOEXEC;
    if (strcmp(name, "O_NONBLOCK")  == 0) return O_NONBLOCK;
    /* Reads and writes past the page cache; not everywhere (macOS, the
     * unikernel), and only under _GNU_SOURCE on Linux: the unknown name's
     * -1 then. */
#ifdef O_DIRECT
    if (strcmp(name, "O_DIRECT")    == 0) return O_DIRECT;
#endif
    /* The open(2) mode and creation flags. They are NOT the same numbers
     * on every platform this compiles for — O_CREAT is 0100 on Linux and
     * 0x0200 on macOS — so a caller that spelled them as literals would
     * open the wrong thing on one of them. */
    if (strcmp(name, "O_RDONLY")    == 0) return O_RDONLY;
    if (strcmp(name, "O_WRONLY")    == 0) return O_WRONLY;
    if (strcmp(name, "O_RDWR")      == 0) return O_RDWR;
    if (strcmp(name, "O_CREAT")     == 0) return O_CREAT;
    if (strcmp(name, "O_EXCL")      == 0) return O_EXCL;
    if (strcmp(name, "O_TRUNC")     == 0) return O_TRUNC;
    if (strcmp(name, "O_APPEND")    == 0) return O_APPEND;
    if (strcmp(name, "POLLIN")      == 0) return POLLIN;
    if (strcmp(name, "POLLOUT")     == 0) return POLLOUT;
    if (strcmp(name, "POLLHUP")     == 0) return POLLHUP;
    if (strcmp(name, "POLLERR")     == 0) return POLLERR;
    if (strcmp(name, "POLLNVAL")    == 0) return POLLNVAL;
    if (strcmp(name, "SIGPIPE")     == 0) return SIGPIPE;
    if (strcmp(name, "SIGTERM")     == 0) return SIGTERM;
    if (strcmp(name, "SIGKILL")     == 0) return SIGKILL;
    if (strcmp(name, "SIGINT")      == 0) return SIGINT;
    if (strcmp(name, "SIGHUP")      == 0) return SIGHUP;
    if (strcmp(name, "SIGCHLD")     == 0) return SIGCHLD;
    if (strcmp(name, "SIGUSR1")     == 0) return SIGUSR1;
    if (strcmp(name, "SIGUSR2")     == 0) return SIGUSR2;
    if (strcmp(name, "SIGQUIT")     == 0) return SIGQUIT;
    if (strcmp(name, "SIGALRM")     == 0) return SIGALRM;
    if (strcmp(name, "SIGABRT")     == 0) return SIGABRT;
    if (strcmp(name, "SIGFPE")      == 0) return SIGFPE;
    if (strcmp(name, "SIGILL")      == 0) return SIGILL;
    if (strcmp(name, "SIGSEGV")     == 0) return SIGSEGV;
    if (strcmp(name, "SIGBUS")      == 0) return SIGBUS;
    if (strcmp(name, "SIGCONT")     == 0) return SIGCONT;
    if (strcmp(name, "SIGSTOP")     == 0) return SIGSTOP;
    if (strcmp(name, "SIGTSTP")     == 0) return SIGTSTP;
    if (strcmp(name, "SIGWINCH")    == 0) return SIGWINCH;
    /* SIG_IGN / SIG_DFL are pointer-cast macros; cast through uintptr_t
     * so the lookup returns a stable i64 the caller hands back unchanged. */
    if (strcmp(name, "SIG_IGN")     == 0) return (long long)(uintptr_t)SIG_IGN;
    if (strcmp(name, "SIG_DFL")     == 0) return (long long)(uintptr_t)SIG_DFL;
    if (strcmp(name, "WNOHANG")     == 0) return WNOHANG;
#endif
#ifdef _WIN32
    /* Win32 CRT supports a small set of signal numbers via signal()/raise().
     * Expose them so portable NURL code can still resolve SIGINT/SIGTERM
     * etc. on Windows; POSIX-only signums (SIGUSR1/2, SIGHUP, …) keep
     * returning -1 here and NURL callers branch on target. */
    if (strcmp(name, "SIGINT")      == 0) return SIGINT;
    if (strcmp(name, "SIGTERM")     == 0) return SIGTERM;
    if (strcmp(name, "SIGABRT")     == 0) return SIGABRT;
    if (strcmp(name, "SIGFPE")      == 0) return SIGFPE;
    if (strcmp(name, "SIGILL")      == 0) return SIGILL;
    if (strcmp(name, "SIGSEGV")     == 0) return SIGSEGV;
    /* The open(2) flags. The CRT spells them with a leading underscore
     * and the numbers are NOT the POSIX ones — O_CREAT is 0100 on Linux
     * and 0x0100 here — which is exactly why they are asked for by name
     * rather than written as literals. */
    if (strcmp(name, "O_RDONLY")    == 0) return _O_RDONLY;
    if (strcmp(name, "O_WRONLY")    == 0) return _O_WRONLY;
    if (strcmp(name, "O_RDWR")      == 0) return _O_RDWR;
    if (strcmp(name, "O_CREAT")     == 0) return _O_CREAT;
    if (strcmp(name, "O_EXCL")      == 0) return _O_EXCL;
    if (strcmp(name, "O_TRUNC")     == 0) return _O_TRUNC;
    if (strcmp(name, "O_APPEND")    == 0) return _O_APPEND;
    if (strcmp(name, "O_BINARY")    == 0) return _O_BINARY;
    /* A handle a child process does not inherit (CreateProcess with
     * bInheritHandles, as std/process does): the CRT's O_CLOEXEC. */
    if (strcmp(name, "O_CLOEXEC")   == 0) return _O_NOINHERIT;
#endif
#if !defined(_WIN32)
    /* Zero everywhere else: only the Windows CRT has a text mode to opt
     * out of. A caller ORs it in unconditionally, which is what makes
     * the caller portable rather than conditional. */
    if (strcmp(name, "O_BINARY")    == 0) return 0;
    /* A descriptor exec(2) closes, so a child process never holds it (an
     * flock on it included). Zero where there is no exec to survive. */
#  ifdef O_CLOEXEC
    if (strcmp(name, "O_CLOEXEC")   == 0) return O_CLOEXEC;
#  else
    if (strcmp(name, "O_CLOEXEC")   == 0) return 0;
#  endif
#endif
    if (strcmp(name, "ENOENT")      == 0) return ENOENT;
    if (strcmp(name, "EACCES")      == 0) return EACCES;
    if (strcmp(name, "EPERM")       == 0) return EPERM;
    if (strcmp(name, "ESRCH")       == 0) return ESRCH;
    if (strcmp(name, "EEXIST")      == 0) return EEXIST;
    if (strcmp(name, "EINTR")       == 0) return EINTR;
#ifdef EISCONN
    if (strcmp(name, "EISCONN")     == 0) return EISCONN;
#endif
    if (strcmp(name, "EAGAIN")      == 0) return EAGAIN;
    if (strcmp(name, "EWOULDBLOCK") == 0) return EWOULDBLOCK;
    if (strcmp(name, "EPIPE")       == 0) return EPIPE;
    if (strcmp(name, "ERANGE")      == 0) return ERANGE;
    if (strcmp(name, "EADDRINUSE")  == 0) return EADDRINUSE;
#if !defined(_WIN32) && !defined(__wasi__)
    /* AF_UNIX / SOCK_STREAM for stdlib/std/unixsock.nu (local IPC). */
    if (strcmp(name, "AF_UNIX")     == 0) return AF_UNIX;
    if (strcmp(name, "SOCK_STREAM") == 0) return SOCK_STREAM;
    /* `struct sockaddr_un` is laid out differently by the two families
     * this toolchain targets, and getting it wrong fails silently:
     * Linux/musl put a 2-byte sun_family at offset 0, BSD and macOS put
     * a 1-byte sun_len there and sun_family at offset 1. Writing the
     * Linux encoding on a BSD lands AF_UNIX in sun_len and leaves
     * sun_family as AF_UNSPEC, so every bind and connect fails — which
     * is exactly what FreeBSD CI showed the first time unixsock's live
     * section was allowed to run.
     *
     * Surfaced as offsets the compiler reads out of the real header,
     * not as an OS-macro enumeration: a platform this list has never
     * heard of gets the right answer without a change here. sun_path's
     * offset is 2 on both today, but it is derived rather than assumed
     * for the same reason. */
    if (strcmp(name, "SOCKADDR_UN_FAMILY_OFF")  == 0)
        return (long long)offsetof(struct sockaddr_un, sun_family);
    if (strcmp(name, "SOCKADDR_UN_FAMILY_SIZE") == 0)
        return (long long)sizeof(((struct sockaddr_un*)0)->sun_family);
    if (strcmp(name, "SOCKADDR_UN_PATH_OFF")    == 0)
        return (long long)offsetof(struct sockaddr_un, sun_path);
    if (strcmp(name, "SOCKADDR_UN_PATH_MAX")    == 0)
        return (long long)sizeof(((struct sockaddr_un*)0)->sun_path);
    /* termios actions for stdlib/std/term.nu (raw mode). */
    if (strcmp(name, "TCSANOW")     == 0) return TCSANOW;
    if (strcmp(name, "TCSAFLUSH")   == 0) return TCSAFLUSH;
    /* Socket option levels / names for stdlib/std/udp.nu's
     * udp_setsockopt_int (the reuseport / GSO / GRO / ECN knobs a
     * datagram transport tunes). Numbers differ per platform (IP_TOS
     * is 1 on Linux, 3 on BSD; UDP_SEGMENT exists only on Linux), so
     * they are asked for by name; a name this platform lacks answers
     * -1 and the runtime refuses to pass -1 to setsockopt. */
    if (strcmp(name, "SOL_SOCKET")   == 0) return SOL_SOCKET;
    if (strcmp(name, "SO_REUSEADDR") == 0) return SO_REUSEADDR;
#  ifdef SO_REUSEPORT
    if (strcmp(name, "SO_REUSEPORT") == 0) return SO_REUSEPORT;
#  endif
    if (strcmp(name, "SO_RCVBUF")    == 0) return SO_RCVBUF;
    if (strcmp(name, "SO_SNDBUF")    == 0) return SO_SNDBUF;
    if (strcmp(name, "SOCK_DGRAM")   == 0) return SOCK_DGRAM;
    if (strcmp(name, "IPPROTO_IP")   == 0) return IPPROTO_IP;
    if (strcmp(name, "IPPROTO_IPV6") == 0) return IPPROTO_IPV6;
    if (strcmp(name, "IPPROTO_UDP")  == 0) return IPPROTO_UDP;
    if (strcmp(name, "IP_TOS")       == 0) return IP_TOS;
#  ifdef IPV6_TCLASS
    if (strcmp(name, "IPV6_TCLASS")  == 0) return IPV6_TCLASS;
#  endif
#  ifdef IP_RECVTOS
    if (strcmp(name, "IP_RECVTOS")   == 0) return IP_RECVTOS;
#  endif
#  ifdef IPV6_RECVTCLASS
    if (strcmp(name, "IPV6_RECVTCLASS") == 0) return IPV6_RECVTCLASS;
#  endif
#  ifdef IP_PKTINFO
    if (strcmp(name, "IP_PKTINFO")   == 0) return IP_PKTINFO;
#  endif
#  ifdef IPV6_RECVPKTINFO
    if (strcmp(name, "IPV6_RECVPKTINFO") == 0) return IPV6_RECVPKTINFO;
#  endif
#  ifdef UDP_SEGMENT
    if (strcmp(name, "UDP_SEGMENT")  == 0) return UDP_SEGMENT;
#  endif
#  ifdef UDP_GRO
    if (strcmp(name, "UDP_GRO")      == 0) return UDP_GRO;
#  endif
#endif
#if defined(_WIN32)
    /* The Winsock spellings of the portable subset. */
    if (strcmp(name, "SOL_SOCKET")   == 0) return SOL_SOCKET;
    if (strcmp(name, "SO_REUSEADDR") == 0) return SO_REUSEADDR;
    if (strcmp(name, "SO_RCVBUF")    == 0) return SO_RCVBUF;
    if (strcmp(name, "SO_SNDBUF")    == 0) return SO_SNDBUF;
    if (strcmp(name, "SOCK_DGRAM")   == 0) return SOCK_DGRAM;
    if (strcmp(name, "IPPROTO_IP")   == 0) return IPPROTO_IP;
    if (strcmp(name, "IPPROTO_IPV6") == 0) return IPPROTO_IPV6;
    if (strcmp(name, "IPPROTO_UDP")  == 0) return IPPROTO_UDP;
    if (strcmp(name, "IP_TOS")       == 0) return IP_TOS;
#endif
    /* CLOCK_* values differ per platform (CLOCK_MONOTONIC is 6 on
     * macOS, 1 elsewhere); wasi-libc spells them as pointer macros. */
#ifdef CLOCK_REALTIME
    if (strcmp(name, "CLOCK_REALTIME")  == 0) return (long long)(uintptr_t)CLOCK_REALTIME;
#endif
#ifdef CLOCK_MONOTONIC
    if (strcmp(name, "CLOCK_MONOTONIC") == 0) return (long long)(uintptr_t)CLOCK_MONOTONIC;
#endif
#if !defined(_WIN32) && !defined(__wasi__)
    if (strcmp(name, "O_RDONLY")        == 0) return O_RDONLY;
    if (strcmp(name, "PROT_READ")       == 0) return PROT_READ;
    if (strcmp(name, "MAP_PRIVATE")     == 0) return MAP_PRIVATE;
    /* the running machine's: 4 KiB on x86, 16 KiB on Apple's ARM, up to
     * 64 KiB on Linux's */
#  ifdef _SC_PAGESIZE
    if (strcmp(name, "PAGESIZE")        == 0) return (long long)sysconf(_SC_PAGESIZE);
#  endif
#  ifdef MADV_SEQUENTIAL
    if (strcmp(name, "MADV_SEQUENTIAL") == 0) return MADV_SEQUENTIAL;
#  endif
#  ifdef MADV_WILLNEED
    if (strcmp(name, "MADV_WILLNEED")   == 0) return MADV_WILLNEED;
#  endif
#  ifdef MADV_DONTNEED
    if (strcmp(name, "MADV_DONTNEED")   == 0) return MADV_DONTNEED;
#  endif
    /* Linux-only: pre-fault a file mapping in one kernel pass rather than
     * one page fault at a time. Absent (-1) elsewhere; callers OR it in
     * only when it is known. */
#  ifdef MAP_POPULATE
    if (strcmp(name, "MAP_POPULATE")    == 0) return MAP_POPULATE;
#  endif
#  ifdef TIOCGWINSZ
    /* terminal window size ioctl — value differs per platform
     * (0x5413 Linux, 0x40087468 BSD/macOS), so surface the real one. */
    if (strcmp(name, "TIOCGWINSZ")      == 0) return (long long)TIOCGWINSZ;
#  endif
#endif
#if defined(_WIN32)
    /* The Windows ioctl shim (above, both ABIs) answers this request
     * with GetConsoleScreenBufferInfo — surface its sentinel. */
    if (strcmp(name, "TIOCGWINSZ")      == 0) return 0x5413;
#endif
    (void)name;
    return -1;
}

/* nurl_native_constant is asked on hot paths — every pfile_open asks for
 * O_RDONLY, O_RDWR, O_CREAT, O_TRUNC, O_NONBLOCK, O_BINARY and O_CLOEXEC,
 * so a static file server asked seven times per request — and the scan
 * above compares the name with up to a hundred others each time. Each
 * name's answer is kept here after its first scan: an open-addressed
 * table, a slot claimed by one CAS and published by a release store, so
 * a lookup is a hash and one compare. A slot being written by another
 * thread, or a full table, just means the scan answers this time. The
 * answers never change while the process runs. */
#define NURL__NC_SLOTS 256
typedef struct {
    int          state;   /* 0 free, 1 being written, 2 ready */
    unsigned int hash;
    long long    value;
    char         name[40];
} NurlNcSlot;
static NurlNcSlot nurl__nc_cache[NURL__NC_SLOTS];

long long nurl_native_constant(const char *name) {
    if (!name) return -1;
    unsigned int h = 2166136261u;
    size_t n = 0;
    for (const unsigned char *p = (const unsigned char *)name; *p; p++, n++) {
        h ^= *p;
        h *= 16777619u;
    }
    /* a name too long to keep is only ever scanned */
    if (n >= sizeof nurl__nc_cache[0].name) return nurl__native_constant_scan(name);
    for (unsigned int k = 0; k < NURL__NC_SLOTS; k++) {
        NurlNcSlot *s = &nurl__nc_cache[(h + k) & (NURL__NC_SLOTS - 1)];
        int st = __atomic_load_n(&s->state, __ATOMIC_ACQUIRE);
        if (st == 2) {
            if (s->hash == h && strcmp(s->name, name) == 0) return s->value;
            continue;
        }
        if (st == 1) return nurl__native_constant_scan(name);
        int want = 0;
        if (!__atomic_compare_exchange_n(&s->state, &want, 1, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
            /* claimed meanwhile: look at it again */
            k--;
            continue;
        }
        long long v = nurl__native_constant_scan(name);
        memcpy(s->name, name, n + 1);
        s->hash = h;
        s->value = v;
        __atomic_store_n(&s->state, 2, __ATOMIC_RELEASE);
        return v;
    }
    return nurl__native_constant_scan(name);
}

/* errno bridge — the per-platform __errno_location / __error / _errno
 * accessor isn't NURL-FFI-friendly, so hand the current value back as
 * i64. Return type widened from int because wasm-ld's strict signature
 * check rejected the narrow shape. */
long long nurl_errno_get(void) { return errno; }
void nurl_errno_set(long long e) { errno = (int)e; }

/* CLOCK_MONOTONIC in nanoseconds, straight from the runtime: the
 * `clock_gettime` FFI route in std/time.nu needs a 16-byte heap
 * timespec per call (NURL has no stack byte buffers), which is a
 * malloc+free per clock read — fine for a benchmark harness, not for a
 * transport that timestamps every packet. 0 if the clock is missing.
 * Every target this runtime builds for has clock_gettime: libc, the
 * Win32 shim above, wasi-libc, and unikernel/nolibc. */
long long nurl_monotonic_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0;
    return (long long)ts.tv_sec * 1000000000LL + (long long)ts.tv_nsec;
}

/* CLOCK_REALTIME in nanoseconds since the Unix epoch, straight from the
 * runtime, as nurl_monotonic_ns: `now_ms` / `now_seconds` read it on
 * every call, and the clock_gettime FFI route looked CLOCK_REALTIME up by
 * name first — a chain of strcmp calls per clock read. 0 if the clock is
 * missing. */
long long nurl_realtime_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_REALTIME, &ts) != 0) return 0;
    return (long long)ts.tv_sec * 1000000000LL + (long long)ts.tv_nsec;
}

/* waitpid(2), as it is but for EINTR (NURL__AGAIN). */
int nurl_waitpid(int pid, void *status, int options) {
#ifdef __wasi__
    (void)pid; (void)status; (void)options;
    errno = ENOSYS;
    return -1;
#else
    int r;
    NURL__AGAIN(r, (int)waitpid(pid, (int *)status, options));
    return r;
#endif
}

/* waitpid status decoders — the W* macros are preprocessor bit-twiddles
 * and macOS expands them against an int lvalue, so bind locally first. */
long long nurl_wait_is_exited (long long status) {
#if defined(_WIN32) || defined(__wasi__)
    (void)status; return 0;
#else
    int s = (int)status;
    return WIFEXITED(s) ? 1 : 0;
#endif
}
long long nurl_wait_exit_status(long long status) {
#if defined(_WIN32) || defined(__wasi__)
    (void)status; return -1;
#else
    int s = (int)status;
    return WIFEXITED(s) ? WEXITSTATUS(s) : -1;
#endif
}
long long nurl_wait_is_signaled(long long status) {
#if defined(_WIN32) || defined(__wasi__)
    (void)status; return 0;
#else
    int s = (int)status;
    return WIFSIGNALED(s) ? 1 : 0;
#endif
}
long long nurl_wait_term_sig(long long status) {
#if defined(_WIN32) || defined(__wasi__)
    (void)status; return 0;
#else
    int s = (int)status;
    return WIFSIGNALED(s) ? WTERMSIG(s) : 0;
#endif
}

/* Atomic refcount primitives over a heap-resident i64 for Arc[T].
 *   _inc returns the OLD value; _dec_fetch returns the NEW value
 *   (Arc's free path needs post-decrement == 0). All SEQ_CST. */
long long nurl_atomic_i64_inc(void *p) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)p, 1);
#else
    return __atomic_fetch_add((long long*)p, 1, __ATOMIC_SEQ_CST);
#endif
}

long long nurl_atomic_i64_dec_fetch(void *p) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)p, -1) - 1;
#else
    return __atomic_sub_fetch((long long*)p, 1, __ATOMIC_SEQ_CST);
#endif
}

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
long long nurl_rc_share(void *p) {
    if (!p) return 0;
    long long *c = (long long *)p;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)c, 1);
#else
    return __atomic_fetch_add(c, 1, __ATOMIC_SEQ_CST);
#endif
}

long long nurl_rc_release(void *p) {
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

long long nurl_arc_share(void *p) {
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
long long nurl_arc_release(void *p) {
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

/* arc_downgrade: one more in `weak`, and the bit, in one compare-and-swap
 * (a round that loses to another thread's change of the word tries again
 * on what it found). */
void nurl_arc_downgrade(void *p) {
    if (!p) return;
    long long *w = (long long *)p + 1;
#ifdef _WIN32
    LONG64 cur = InterlockedCompareExchange64((volatile LONG64*)w, 0, 0);
    for (;;) {
        LONG64 seen = InterlockedCompareExchange64((volatile LONG64*)w, (cur | NURL_ARC_MADE) + 1, cur);
        if (seen == cur) return;
        cur = seen;
    }
#else
    long long cur = __atomic_load_n(w, __ATOMIC_SEQ_CST);
    while (!__atomic_compare_exchange_n(w, &cur, (cur | NURL_ARC_MADE) + 1, 0,
                                        __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)) {}
#endif
}

/* The strong handles' share of `weak`, or a Weak handle, goes: 1 for the
 * last holder of the block, which frees it. A holder that reads the
 * number as 1 is the only one left — no strong handle is (their share is
 * the one it holds, or is gone), so nobody can make another. */
long long nurl_arc_weak_release(void *p) {
    if (!p) return 0;
    long long *w = (long long *)p + 1;
    if ((nurl__arc_load(w) & ~NURL_ARC_MADE) == 1) return 1;
#ifdef _WIN32
    return ((long long)InterlockedExchangeAdd64((volatile LONG64*)w, -1) & ~NURL_ARC_MADE) == 1;
#else
    return (__atomic_sub_fetch(w, 1, __ATOMIC_SEQ_CST) & ~NURL_ARC_MADE) <= 0;
#endif
}

/* Publish-once slots for stdlib singletons (a TLS ticket master, a
 * session cache): the first caller to publish a non-zero value into
 * slot `id` wins and every caller gets the winner's value back, so a
 * lazily created singleton needs no lock to bootstrap — build a
 * candidate, publish, and if the returned value is not yours, free
 * yours and use the winner's. NURL cannot take the address of one of
 * its globals for a compare-and-swap, which is why the slots live here.
 * SEQ_CST CAS; `id` is a small stable constant chosen by the module
 * (see stdlib/std/tls_server.nu for the registry of ids in use). */
#define NURL_ONCE_SLOTS 64
static long long nurl__once_slots[NURL_ONCE_SLOTS];
long long nurl_once_slot(long long id, long long candidate) {
    if (id < 0 || id >= NURL_ONCE_SLOTS) return 0;
    long long *p = &nurl__once_slots[id];
    long long expect = 0;
#ifdef _WIN32
    long long prev = (long long)InterlockedCompareExchange64((volatile LONG64*)p, candidate, 0);
    return prev == 0 ? candidate : prev;
#else
    if (__atomic_compare_exchange_n(p, &expect, candidate, 0,
                                    __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)) return candidate;
    return expect;   /* the value already published */
#endif
}
/* The value published in slot `id`, 0 while there is none: what a user asks
 * first, on every use. Acquire, so that what the value points at is seen as
 * it was when it was published; a copy of the value kept in a NURL global,
 * whose accesses are relaxed, does not give that on a weakly ordered CPU. */
long long nurl_once_get(long long id) {
    if (id < 0 || id >= NURL_ONCE_SLOTS) return 0;
    return __atomic_load_n(&nurl__once_slots[id], __ATOMIC_ACQUIRE);
}

/* A Weak's upgrade (stdlib/std/arc.nu): one more strong owner, but only
 * while there is still one — 1 when the count went up, 0 when it was zero. */
long long nurl_atomic_i64_inc_if_live(void *p) {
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

long long nurl_atomic_i64_load(void *p) {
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
void nurl_atomic_i64_store(void *p, long long v) {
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
static double nurl__f64_of(long long w) { double x; memcpy(&x, &w, sizeof x); return x; }
static long long nurl__word_of(double x) { long long w; memcpy(&w, &x, sizeof w); return w; }
void nurl_atomic_f64_add(void *p, double x) {
    long long was = __atomic_load_n((long long*)p, __ATOMIC_RELAXED);
    while (!__atomic_compare_exchange_n((long long*)p, &was, nurl__word_of(nurl__f64_of(was) + x), 1,
                                        __ATOMIC_RELAXED, __ATOMIC_RELAXED)) {}
}
void nurl_atomic_f64_min(void *p, double x) {
    long long was = __atomic_load_n((long long*)p, __ATOMIC_RELAXED);
    while (x < nurl__f64_of(was) &&
           !__atomic_compare_exchange_n((long long*)p, &was, nurl__word_of(x), 1, __ATOMIC_RELAXED, __ATOMIC_RELAXED)) {}
}
void nurl_atomic_f64_max(void *p, double x) {
    long long was = __atomic_load_n((long long*)p, __ATOMIC_RELAXED);
    while (x > nurl__f64_of(was) &&
           !__atomic_compare_exchange_n((long long*)p, &was, nurl__word_of(x), 1, __ATOMIC_RELAXED, __ATOMIC_RELAXED)) {}
}

/* a[0..n) == b[0..n)? What two Strings, keys or slices of one length ask:
 * most are short, and those are two overlapping loads of each side with no
 * call. */
long long nurl_bytes_same(const void *a, const void *b, long long n) {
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

/* The `bytes` bytes at `p` will be written soon (core/vec.nu:
 * _vec_prefetch_end). */
void nurl_prefetch_write(void *p, long long bytes) {
    for (long long k = 0; k < bytes; k += 64) __builtin_prefetch((char *)p + k, 1, 3);
}

/* A small number for the running thread, 0 for the first that asks, 1 for the
 * next: which of several copies of a thing it uses (std/thread.nu:
 * thread_ordinal). */
NURL_TLS_FN long long nurl_thread_ordinal(void) {
    static long long next;
#if defined(__wasi__) && !defined(__wasm_atomics__)
    return next;
#else
    static __thread long long mine = -1;
    if (__builtin_expect(mine < 0, 0)) mine = __atomic_fetch_add(&next, 1, __ATOMIC_RELAXED);
    return mine;
#endif
}

/* The store that lets a word's lock go (stdlib/std/span_data.nu): what was
 * written before it is seen by whoever then reads `v` there. It says no more,
 * so on x86-64 it is a plain store and not a locked exchange. */
void nurl_atomic_i64_store_release(void *p, long long v) {
    if (p) __atomic_store_n((long long*)p, v, __ATOMIC_RELEASE);
}

long long nurl_atomic_i64_fetch_add(void *p, long long d) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedExchangeAdd64((volatile LONG64*)p, (LONG64)d);
#else
    return __atomic_fetch_add((long long*)p, d, __ATOMIC_SEQ_CST);
#endif
}

long long nurl_atomic_i64_swap(void *p, long long v) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedExchange64((volatile LONG64*)p, (LONG64)v);
#else
    return __atomic_exchange_n((long long*)p, v, __ATOMIC_SEQ_CST);
#endif
}

long long nurl_atomic_i64_cas(void *p, long long expect, long long desired) {
    if (!p) return 0;
#ifdef _WIN32
    return (long long)InterlockedCompareExchange64((volatile LONG64*)p, (LONG64)desired, (LONG64)expect);
#else
    __atomic_compare_exchange_n((long long*)p, &expect, desired, 0,
                                __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
    return expect;   /* unchanged on success; what was there on failure */
#endif
}

long long nurl_atomic_i64_fetch_max(void *p, long long v) {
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


/* ── §11  Math — IEEE-754 bit access + macro wrappers ──────────── */

/* IEEE-754 bit-pun helpers for stdlib/ext/msgpack.nu's float wire codec.
 * NURL's `#` cast does numeric conversion (fptosi/sitofp); these
 * reinterpret bits via memcpy — strict-aliasing-safe. */
long long nurl_f64_bits(double x) {
    long long bits;
    memcpy(&bits, &x, 8);
    return bits;
}

double nurl_f64_from_bits(long long bits) {
    double x;
    memcpy(&x, &bits, 8);
    return x;
}

double nurl_f32_from_bits(long long bits) {
    unsigned int u = (unsigned int)bits;
    float f;
    memcpy(&f, &u, 4);
    return (double)f;
}

/* isnan/isinf are libm macros, not symbols — wrap for FFI. NURL's
 * `!=` lowers to `fcmp one` (ordered) so `x != x` is false for NaN. */
long long nurl_is_nan(double x) { return isnan(x) ? 1 : 0; }
long long nurl_is_inf(double x) { return isinf(x) ? 1 : 0; }

/* ── §13  Directory iterator (opaque DIR* / WIN32_FIND_DATAA) ──── */

#ifdef _WIN32
#  include <io.h>          /* _getcwd */
#  include <direct.h>      /* _chdir, _getcwd */
#else
#  include <unistd.h>      /* getcwd, chdir, setenv, unsetenv */
#  include <dirent.h>      /* opendir, readdir, closedir */
#endif

/* The file of the running program, absolute, with its symbolic links
 * followed where the system does that (env_exe_path in stdlib/ext/env.nu).
 * On Windows in the code page the rest of the file layer speaks. "" where
 * there is no such file (wasm, the unikernel) or the system does not say.
 * Owned. */
#if defined(__APPLE__)
#  include <mach-o/dyld.h>  /* _NSGetExecutablePath */
#elif defined(__FreeBSD__)
#  include <sys/types.h>
#  include <sys/sysctl.h>
#endif
char *nurl_exe_path(void) {
    char *r = NULL;
#if defined(__wasm__) || (defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
#elif defined(__APPLE__)
    uint32_t n = 0;
    _NSGetExecutablePath(NULL, &n);  /* says how much room it needs */
    char *b = (char *)malloc((size_t)n + 1);
    char *real = b && _NSGetExecutablePath(b, &n) == 0 ? realpath(b, NULL) : NULL;
    if (real) r = nurl_strdup(real);
    free(real);
    free(b);
#elif defined(__FreeBSD__)
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, -1 };
    size_t n = 0;
    if (sysctl(mib, 4, NULL, &n, NULL, 0) == 0 && n > 0) {
        char *b = (char *)calloc(n + 1, 1);
        if (b && sysctl(mib, 4, b, &n, NULL, 0) == 0) r = nurl_strdup(b);
        free(b);
    }
#elif defined(_WIN32) || defined(__linux__)
    /* Neither says how long the path is, only that it did not fit. */
    for (size_t cap = 512; !r && cap <= 65536; cap *= 2) {
        char *b = (char *)malloc(cap);
        if (!b) break;
#  ifdef _WIN32
        long long n = (long long)GetModuleFileNameA(NULL, b, (DWORD)cap);
#  else
        long long n = (long long)readlink("/proc/self/exe", b, cap);
#  endif
        if (n > 0 && (size_t)n < cap) {
            b[n] = 0;
            r = nurl_strdup(b);
        }
        free(b);
        if (n <= 0) break;
    }
#endif
    return r ? r : nurl_strdup("");
}

/* ── Idle SQLite connections (stdlib/ext/sqlite.nu, sqlite_open_pooled) ──
 *
 * The pool of a process's idle connections, as opaque pointers: the
 * runtime does not link sqlite and never calls it, so a connection
 * evicted to make room is handed back for the library to close. Here
 * rather than in NURL because the library would otherwise import the
 * thread, file and environment modules into every program that uses
 * sqlite (+77 % front-end instructions on a small one).
 *
 * A connection is kept under the file it has open: "<absolute path>\n
 * <dev>:<ino>" (nurl_dbpool_key). An absolute path, because SQLite
 * resolves a relative name against the current directory; the device and
 * inode, because a file renamed over the path (or a symlink retargeted)
 * is another file under the same name. Windows' stat has no inode (0):
 * there a file a connection holds open cannot be replaced.
 *
 * One spin guard over the table: every operation is a scan of at most
 * NURL_DBPOOL_MAX entries, with no call made while it is held. */
#define NURL_DBPOOL_MAX 256
static struct { char *key; void *db; } nurl__dbpool[NURL_DBPOOL_MAX];
static int nurl__dbpool_n;
static volatile int nurl__dbpool_spin;
static void nurl__dbpool_lock(void) {
    while (__sync_lock_test_and_set(&nurl__dbpool_spin, 1)) { /* spin */ }
}
static void nurl__dbpool_unlock(void) { __sync_lock_release(&nurl__dbpool_spin); }

static int nurl__dbpool_abs_path(const char *p) {
    if (!p || !*p) return 0;
    if (p[0] == '/') return 1;
#ifdef _WIN32
    if (p[0] == '\\') return 1;
    if (((p[0] >= 'A' && p[0] <= 'Z') || (p[0] >= 'a' && p[0] <= 'z')) && p[1] == ':') return 1;
#endif
    return 0;
}

/* `path` made absolute against the current directory now: the
 * directory's bytes as they are, a '/' unless it ends in one, the name.
 * "" when the directory cannot be read. Owned. */
char *nurl_dbpool_abs(const char *path) {
    if (!path) return nurl_strdup("");
    if (nurl__dbpool_abs_path(path)) return nurl_strdup(path);
    char cwd[4096];
#ifdef _WIN32
    if (!_getcwd(cwd, (int)sizeof cwd)) return nurl_strdup("");
#else
    if (!getcwd(cwd, sizeof cwd)) return nurl_strdup("");
#endif
    size_t a = strlen(cwd), b = strlen(path);
    int sep = (a == 0 || cwd[a - 1] != '/');
    char *out = (char *)malloc(a + (size_t)sep + b + 1);
    memcpy(out, cwd, a);
    if (sep) out[a] = '/';
    memcpy(out + a + (size_t)sep, path, b + 1);
    char *r = nurl_strdup(out);
    free(out);
    return r;
}

/* `v` in decimal at `out` (room for 21 bytes); its length. (No
 * snprintf: the unikernel's libc has none.) */
static int nurl__dbpool_dec(char *out, long long v) {
    char t[24];
    int n = 0, k = 0;
    unsigned long long u = v < 0 ? 0ULL - (unsigned long long)v : (unsigned long long)v;
    do { t[n++] = (char)('0' + (int)(u % 10)); u /= 10; } while (u);
    if (v < 0) out[k++] = '-';
    while (n) out[k++] = t[--n];
    return k;
}

/* The key of the file at absolute path `abs` now: the path, a newline,
 * its device and inode. "" when it cannot be stat'ed. Owned. */
char *nurl_dbpool_key(const char *abs) {
    struct stat st;
    if (!abs || !*abs || stat(abs, &st) != 0) return nurl_strdup("");
    char id[64];
    int n = 0;
    id[n++] = '\n';
    n += nurl__dbpool_dec(id + n, (long long)st.st_dev);
    id[n++] = ':';
    n += nurl__dbpool_dec(id + n, (long long)st.st_ino);
    id[n] = 0;
    size_t a = strlen(abs);
    char *out = (char *)malloc(a + (size_t)n + 1);
    memcpy(out, abs, a);
    memcpy(out + a, id, (size_t)n + 1);
    char *r = nurl_strdup(out);
    free(out);
    return r;
}

/* An idle connection kept under `key`, taken out; NULL when none. */
void *nurl_dbpool_take(const char *key) {
    void *db = NULL;
    if (!key || !*key) return NULL;
    nurl__dbpool_lock();
    for (int i = nurl__dbpool_n - 1; i >= 0; i--) {
        if (strcmp(nurl__dbpool[i].key, key) == 0) {
            db = nurl__dbpool[i].db;
            free(nurl__dbpool[i].key);
            for (int j = i; j + 1 < nurl__dbpool_n; j++) nurl__dbpool[j] = nurl__dbpool[j + 1];
            nurl__dbpool_n--;
            break;
        }
    }
    nurl__dbpool_unlock();
    return db;
}

/* Keep `db` under `key`: 1 kept, 0 not (the file has `per_file` idle
 * already, or the key is ''). When the pool holds `total`, its oldest
 * connection makes room and comes back in `*evicted` for the caller to
 * close (NULL otherwise). */
long long nurl_dbpool_put(const char *key, void *db, long long per_file, long long total, void **evicted) {
    if (evicted) *evicted = NULL;
    if (!key || !*key || !db) return 0;
    if (total > NURL_DBPOOL_MAX) total = NURL_DBPOOL_MAX;
    size_t kl = strlen(key);
    char *k = (char *)malloc(kl + 1);
    if (!k) return 0;
    memcpy(k, key, kl + 1);
    nurl__dbpool_lock();
    long long have = 0;
    for (int i = 0; i < nurl__dbpool_n; i++) if (strcmp(nurl__dbpool[i].key, key) == 0) have++;
    if (have >= per_file || total <= 0) { nurl__dbpool_unlock(); free(k); return 0; }
    char *old_key = NULL;
    if (nurl__dbpool_n >= total) {
        old_key = nurl__dbpool[0].key;
        if (evicted) *evicted = nurl__dbpool[0].db;
        for (int j = 0; j + 1 < nurl__dbpool_n; j++) nurl__dbpool[j] = nurl__dbpool[j + 1];
        nurl__dbpool_n--;
    }
    nurl__dbpool[nurl__dbpool_n].key = k;
    nurl__dbpool[nurl__dbpool_n].db = db;
    nurl__dbpool_n++;
    nurl__dbpool_unlock();
    free(old_key);
    return 1;
}

/* One idle connection out of the pool, whatever its file (the library
 * closes them all with it); NULL when none is left. */
void *nurl_dbpool_pop(void) {
    void *db = NULL;
    nurl__dbpool_lock();
    if (nurl__dbpool_n > 0) {
        nurl__dbpool_n--;
        db = nurl__dbpool[nurl__dbpool_n].db;
        free(nurl__dbpool[nurl__dbpool_n].key);
    }
    nurl__dbpool_unlock();
    return db;
}

/* Is `opendir`/`readdir`/`closedir` REAL on this build?
 *
 * `stdlib/std/fs.nu`'s `dir_list` has two implementations — the POSIX
 * one drives the dirent trio directly from NURL, and Win32/WASI route
 * through the `nurl_dir_list_*` handle trio below — and it has to pick.
 * It used to pick by asking whether `nurl_native_constant` knew
 * `O_RDONLY`, which is a question about a CONSTANT standing in for a
 * question about a CAPABILITY. The two agreed until the day the
 * constant was added for Windows (it is needed there: the flags differ
 * from POSIX, so a caller cannot spell them as literals) — and then
 * every directory listing on Windows went down the POSIX path, into
 * this file's own ENOSYS stubs, and came back as "i/o error".
 *
 * So: ask the real question. This cannot be broken by adding a
 * constant, because it is not about constants. */
#if defined(_WIN32) || defined(__wasi__)
long long nurl_have_posix_dirent(void) { return 0; }
#else
long long nurl_have_posix_dirent(void) { return 1; }
#endif

/* Directory listing — opaque handle (i64) + skip-dots iteration.
 * The "." and ".." entries are filtered so callers don't have to. */

#ifdef _WIN32
typedef struct {
    HANDLE          h;
    WIN32_FIND_DATAA fd;
    int             primed;     /* 1 = fd holds the next entry */
    int             closed;
} NurlDirIter;

long long nurl_dir_list_open(const char *path) {
    if (!path) { errno = EINVAL; return 0; }
    /* FindFirstFileA needs a wildcard pattern. Append "\\*" if missing. */
    size_t n = strlen(path);
    char *pat = (char*)malloc(n + 3);
    if (!pat) return 0;
    memcpy(pat, path, n);
    if (n == 0 || (path[n-1] != '\\' && path[n-1] != '/')) {
        pat[n] = '\\'; pat[n+1] = '*'; pat[n+2] = '\0';
    } else {
        pat[n] = '*'; pat[n+1] = '\0';
    }
    NurlDirIter *it = (NurlDirIter*)calloc(1, sizeof(NurlDirIter));
    if (!it) { free(pat); return 0; }
    it->h = FindFirstFileA(pat, &it->fd);
    free(pat);
    if (it->h == INVALID_HANDLE_VALUE) {
        /* Map "no files" to "open with no entries" rather than failure. */
        if (GetLastError() == ERROR_FILE_NOT_FOUND) {
            it->h = INVALID_HANDLE_VALUE;
            it->closed = 1;
            return (long long)(uintptr_t)it;
        }
        free(it);
        errno = ENOENT;
        return 0;
    }
    it->primed = 1;
    return (long long)(uintptr_t)it;
}

const char* nurl_dir_list_next(long long handle) {
    NurlDirIter *it = (NurlDirIter*)(uintptr_t)handle;
    if (!it || it->closed) return NULL;
    for (;;) {
        if (!it->primed) {
            if (!FindNextFileA(it->h, &it->fd)) return NULL;
        }
        it->primed = 0;
        const char *name = it->fd.cFileName;
        if (name[0] == '.' && (name[1] == '\0' ||
            (name[1] == '.' && name[2] == '\0'))) continue;
        return strdup(name);
    }
}

void nurl_dir_list_close(long long handle) {
    NurlDirIter *it = (NurlDirIter*)(uintptr_t)handle;
    if (!it) return;
    if (!it->closed && it->h != INVALID_HANDLE_VALUE) FindClose(it->h);
    free(it);
}

/* POSIX symlink() shim — MSVCRT has no such symbol, so every program
 * importing stdlib/std/fs.nu would fail to link on Windows without
 * this. CreateSymbolicLinkA needs Developer Mode (the 0x2 flag) or
 * SeCreateSymbolicLinkPrivilege; unprivileged failure maps back to a
 * POSIX-shaped -1/errno return. A link is made for a file or for a
 * directory here, and a relative target is relative to the directory the
 * link lies in, not to the process's own: it is looked at from there. */
int symlink(const char *target, const char *linkpath) {
    if (!target || !linkpath) { errno = EINVAL; return -1; }
    DWORD flags = 0x2;  /* SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE */
    size_t dir = 0;
    if (target[0] != '/' && target[0] != '\\' && !(target[0] && target[1] == ':'))
        for (size_t k = 0; linkpath[k]; k++)
            if (linkpath[k] == '/' || linkpath[k] == '\\' || (k == 1 && linkpath[k] == ':'))
                dir = k + 1;
    size_t tlen = strlen(target);
    char *at = (char *)malloc(dir + tlen + 1);
    if (!at) { errno = ENOMEM; return -1; }
    memcpy(at, linkpath, dir);
    memcpy(at + dir, target, tlen + 1);
    DWORD attrs = GetFileAttributesA(at);
    free(at);
    if (attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY))
        flags |= 0x1;
    if (CreateSymbolicLinkA(linkpath, target, flags)) return 0;
    DWORD e = GetLastError();
    if      (e == ERROR_ALREADY_EXISTS)  errno = EEXIST;
    else if (e == ERROR_ACCESS_DENIED ||
             e == ERROR_PRIVILEGE_NOT_HELD) errno = EACCES;
    else if (e == ERROR_PATH_NOT_FOUND ||
             e == ERROR_FILE_NOT_FOUND)  errno = ENOENT;
    else                                  errno = EIO;
    return -1;
}

#else  /* POSIX */

/* POSIX dir-list trio: unreachable on the hot path (stdlib/std/fs.nu
 * drives opendir/readdir/closedir via FFI) but kept observationally
 * equivalent because sanitizer builds disable LTO and still link
 * against these symbols. */
typedef struct {
    DIR *d;
} NurlDirIterPosix;

long long nurl_dir_list_open(const char *path) {
    if (!path) { errno = EINVAL; return 0; }
    DIR *d = opendir(path);
    if (!d) return 0;                              /* errno set by opendir */
    NurlDirIterPosix *it = (NurlDirIterPosix*)calloc(1, sizeof(*it));
    if (!it) { closedir(d); errno = ENOMEM; return 0; }
    it->d = d;
    return (long long)(uintptr_t)it;
}

const char* nurl_dir_list_next(long long handle) {
    NurlDirIterPosix *it = (NurlDirIterPosix*)(uintptr_t)handle;
    if (!it || !it->d) return NULL;
    for (;;) {
        struct dirent *de = readdir(it->d);
        if (!de) return NULL;
        const char *name = de->d_name;
        if (name[0] == '.' && (name[1] == '\0' ||
            (name[1] == '.' && name[2] == '\0'))) continue;
        return strdup(name);
    }
}

void nurl_dir_list_close(long long handle) {
    NurlDirIterPosix *it = (NurlDirIterPosix*)(uintptr_t)handle;
    if (!it) return;
    if (it->d) closedir(it->d);
    free(it);
}

const char* nurl_dirent_name(const void *de) {
    return de ? ((const struct dirent *)de)->d_name : NULL;
}

#endif


/* ── §20  Panic / recover — relocated here from the file tail by the
 *   A9 core/FFI split: panic/recover is a language primitive that
 *   depends only on the journal (§9b) + libc setjmp, so it belongs to
 *   the bootstrap core, not the FFI shims. ─────────────────────────── */
/* ── §20  Panic / recover (setjmp/longjmp) ────────────────────── */
/*
 * NURL's panic is a narrow setjmp/longjmp unwind to the nearest recover
 * frame. Before jumping, the ownership journal releases registered raw
 * buffers and invokes registered typed destructors while their stack
 * slots are still valid. Values not registered by the compiler remain
 * the explicit owner's responsibility. Signal faults (SIGSEGV etc.) are
 * NOT bridged in —
 * async-signal-safety would force the whole runtime into an unsafe
 * "may run during panic" contract.
 *
 * Frames live on the recover() caller's C stack so jmp_buf stays valid.
 * A panic with no frame on top falls through to fprintf+abort. */

/* ── Who holds an RwLocked (runtime_ffi.c §19b) ──────────────────────
 * The locks a holder has for reading, and its identity: the address of
 * this record. A holder is a thread, or a fiber — which may resume on
 * another worker, so its record travels with it (NurlRecoverCtx.rwh,
 * swapped around every switch like the journal). A thread's record is a
 * thread-local of its own, with no heap behind it unless it holds more
 * than NURL_RW_INLINE locks at once; a fiber's is allocated on its first
 * lock and freed when it ends. */
#define NURL_RW_INLINE 8
typedef struct { void *l; long long c; } NurlRwHeldEnt;
typedef struct NurlRwHolder {
    int            n, cap;               /* entries held; capacity of `more` */
    NurlRwHeldEnt  in[NURL_RW_INLINE];
    NurlRwHeldEnt *more;                 /* entries past the inline ones */
} NurlRwHolder;
static __thread NurlRwHolder nurl__rw_thread_rec;
/* (nurl__rw_holder is a field of the context's state, §9b.) */
static int nurl__rw_in_fiber(void);      /* runtime_ffi.c, after the scheduler */
static void nurl__rw_holder_free(void *p) {
    NurlRwHolder *h = (NurlRwHolder *)p;
    if (!h) return;
    free(h->more);
    if (h != &nurl__rw_thread_rec) free(h);
    else memset(h, 0, sizeof *h);
}

#ifndef __wasi__

typedef struct NurlPanicFrame {
    jmp_buf                  jb;
    char                    *msg;   /* owned panic message or NULL */
    uint64_t                 jmark; /* registration sequence at recover entry */
    int                      drains; /* journal drains running at recover entry */
    struct NurlPanicFrame   *prev;
} NurlPanicFrame;

/* (nurl__panic_top and nurl__panic_last_msg are fields of the context's
 * state, §9b.) */

/* A thread that ends lets go of the message its last panic left: nothing
 * can read it any more (nurl_panic_last_msg reads this thread's). */
static void nurl__panic_thread_exit(void) {
    if (nurl__panic_top) return;
    nurl_free(nurl__panic_last_msg);
    nurl__panic_last_msg = NULL;
    nurl__rw_holder_free(&nurl__rw_thread_rec);
    nurl__rw_holder = NULL;
}

/* ── Recovery state belongs to the fiber, not the thread ─────────────
 * The recover-frame chain and the panic journal are thread-locals, but a
 * recover extent is entered by a fiber, and fibers interleave on a
 * worker thread (and migrate between workers). A fiber that parked
 * inside its extent left its frame on the chain and its registrations in
 * the journal; a second fiber's extent then stacked on top, and a panic
 * in the first longjmp'd into the SECOND fiber's frame from the wrong
 * stack after draining the second fiber's live values (a segfault; an
 * HTTP handler that panics while another connection's handler waits on
 * the same worker). The scheduler therefore exchanges this state with
 * the fiber's own copy around every switch (nurl__rctx_swap, from the
 * worker loop in runtime_ffi.c), so each fiber carries its chain and its
 * journal. The fast paths keep reading plain thread-locals. */
typedef struct NurlRecoverCtx {
    NurlCtxAny        any;         /* nurl__ctx_any's copy */
    NurlCtxFrame      frame;       /* nurl__ctx_frame's copy */
    NurlSlotEntry    *jslot;       /* the hot variables (NURL_TLS_HOT) */
    size_t            len, live, jslot_len;
    int               active;
} NurlRecoverCtx;
/* Every scheduler reserves NURL_RCTX_WORDS pointers per fiber for it
 * (nurl_rctx.h: the one definition runtime_ffi.c and runtime_bare.c share). */
#include "nurl_rctx.h"
_Static_assert(sizeof(NurlRecoverCtx) <= NURL_RCTX_WORDS * sizeof(void *),
               "NurlRecoverCtx outgrew the per-fiber slot (NURL_RCTX_WORDS, nurl_rctx.h)");
/* …and its size, for a scheduler compiled apart from this file to check
 * its slot against at start (runtime_bare.c): a slot that is too small is
 * then a stop at the first coroutine, not a heap overrun at a switch. */
const unsigned long nurl__rctx_bytes = sizeof(NurlRecoverCtx);

/* Exchange a block of the running context's state (`t`, a thread-local)
 * with the fiber's copy (`c`, 8-byte aligned in the fiber): sixteen bytes
 * at a time, every load before the stores, in registers. */
typedef long long nurl__x16 __attribute__((vector_size(16), aligned(8), __may_alias__));
typedef long long nurl__x8 __attribute__((aligned(8), __may_alias__));
static inline __attribute__((always_inline))
void nurl__xchg_any(NurlCtxAny *restrict t, NurlCtxAny *restrict c) {
    nurl__x16 *tp = (nurl__x16 *)t, *cp = (nurl__x16 *)c;
    nurl__x16 a0 = tp[0], a1 = tp[1], b0 = cp[0], b1 = cp[1];
    tp[0] = b0; tp[1] = b1; cp[0] = a0; cp[1] = a1;
}
static inline __attribute__((always_inline))
void nurl__xchg_frame(NurlCtxFrame *restrict t, NurlCtxFrame *restrict c) {
    nurl__x16 *tp = (nurl__x16 *)t, *cp = (nurl__x16 *)c;
    nurl__x8 *tq = (nurl__x8 *)(tp + 3), *cq = (nurl__x8 *)(cp + 3);
    nurl__x16 a0 = tp[0], a1 = tp[1], a2 = tp[2], b0 = cp[0], b1 = cp[1], b2 = cp[2];
    nurl__x8 a3 = *tq, b3 = *cq;
    tp[0] = b0; tp[1] = b1; tp[2] = b2; *tq = b3;
    cp[0] = a0; cp[1] = a1; cp[2] = a2; *cq = a3;
}
_Static_assert(sizeof(NurlCtxAny) == 32 && sizeof(NurlCtxFrame) == 56,
               "nurl__xchg_any / nurl__xchg_frame move 32 and 56 bytes");
#define NURL__RCTX_XCHG(field, var) do { __typeof__(var) t_ = (var); (var) = c->field; c->field = t_; } while (0)
NURL_TLS_FN void nurl__rctx_swap(void *ctx) {
    NurlRecoverCtx *c = (NurlRecoverCtx *)ctx;
    nurl__xchg_any(&nurl__ctx_any, &c->any);
    /* The rest says something only while the context has a frame on its
     * chain: a registration needs an open extent (nurl__jrnl_active), the
     * last extent to close leaves the journal and the slot stack empty,
     * and a drain runs only under the frame it jumps to, so its record is
     * NULL without one. With no frame on either side, both hold storage
     * alone (an idle journal's buffers, the sequence they are numbered
     * by), and exchanging storage nobody reads changes nothing: it is
     * skipped. A block moves whole, so the buffers and their sequence stay
     * together whichever context ends up with them, and whichever frees
     * them (nurl__rctx_release or the thread's exit). Most fibers never
     * open an extent; for them a switch is the block above. */
    if (!(nurl__panic_top || c->frame.panic_top)) return;
    nurl__xchg_frame(&nurl__ctx_frame, &c->frame);
    NURL__RCTX_XCHG(jslot, nurl__jslot);
    NURL__RCTX_XCHG(len, nurl__jrnl_len);
    NURL__RCTX_XCHG(live, nurl__jrnl_live);
    NURL__RCTX_XCHG(jslot_len, nurl__jslot_len);
    NURL__RCTX_XCHG(active, nurl__jrnl_active);
}
#undef NURL__RCTX_XCHG

/* A finished fiber's state: its extents are all closed, so only the
 * storage is left. */
void nurl__rctx_release(void *ctx) {
    NurlRecoverCtx *c = (NurlRecoverCtx *)ctx;
    free(c->frame.jrnl); free(c->frame.buckets); free(c->jslot);
    if (c->any.last_msg) nurl_free(c->any.last_msg);
    nurl__rw_holder_free(c->any.rwh);
    memset(c, 0, sizeof *c);
}


/* Leaving an extent. A fiber can come back from the closure — or from the
 * longjmp of its panic — on a different worker thread than it entered on,
 * and the compiler assumes a function's thread never changes: an address
 * of a thread-local computed before the call may be reused after it. So
 * every thread-local touched after the call is reached through these
 * out-of-line helpers, which compute it on the thread they run on. */
__attribute__((noinline))
static void nurl__recover_leave(NurlPanicFrame *frame) {
    nurl__panic_top = frame->prev;
    nurl__jrnl_active--;
    nurl__jrnl_truncate(frame->jmark);
}
__attribute__((noinline))
static void nurl__recover_caught(NurlPanicFrame *frame) {
    nurl__drain_unwind(frame->drains);
    nurl__recover_leave(frame);
    nurl_free(nurl__panic_last_msg);  /* strdup here is nurl__xstrdup: counted */
    nurl__panic_last_msg = frame->msg ? frame->msg : strdup("(no panic message)");
}
__attribute__((noinline))
static void nurl__recover_enter(NurlPanicFrame *frame) {
    frame->jmark = nurl__jrnl_mark();
    frame->drains = nurl__drain_depth;
    frame->prev  = nurl__panic_top;
    nurl__panic_top = frame;
    nurl__jrnl_active++;
}

/* `recover closure` entry. fn_ptr is `void(*)(void *env)`; returns 0 if
 * the closure completed, 1 if it panicked (message via _last_msg). */
NURL_TLS_FN long long nurl_recover(void *fn_ptr, void *env_ptr) {
    if (!fn_ptr) return 0;
    NurlPanicFrame frame;
    frame.msg = NULL;
    nurl__recover_enter(&frame);
    if (setjmp(frame.jb) == 0) {
        ((void (*)(void *))fn_ptr)(env_ptr);
        /* Normal completion: forget anything that escaped the extent
         * (the caller's auto-drop owns it now). Values that did not
         * escape were already freed and removed by nurl_free. */
        nurl__recover_leave(&frame);
        return 0;
    }
    /* nurl_panic already drained + freed the live entries before the
     * longjmp; the truncate in leave is defensive. */
    nurl__recover_caught(&frame);
    return 1;
}

/* `nurl_recover` for a process that reports a panic and ends soon after —
 * the compiler, whose per-declaration error recovery is one of these: the
 * extent journals nothing, so a panic inside it skips its frames without
 * dropping what they owned, and the journal's bookkeeping (a registration
 * per owned binding and temporary, a hash walk per free) is spared on every
 * allocation of a run that never panics. Under AddressSanitizer — whose leak
 * check sees the failing run too — it reclaims exactly as nurl_recover
 * does. (An enclosing nurl_recover extent still journals and drains as
 * before: this frame starts no journal of its own.) */
#if defined(NURL__SC_ASAN)
NURL_TLS_FN long long nurl_recover_lean(void *fn_ptr, void *env_ptr) {
    return nurl_recover(fn_ptr, env_ptr);
}
#else
__attribute__((noinline))
static void nurl__recover_lean_leave(NurlPanicFrame *frame) {
    nurl__panic_top = frame->prev;
    nurl__jrnl_truncate(frame->jmark);
}
__attribute__((noinline))
static void nurl__recover_lean_enter(NurlPanicFrame *frame) {
    frame->jmark = nurl__jrnl_mark();
    frame->drains = nurl__drain_depth;
    frame->prev  = nurl__panic_top;
    nurl__panic_top = frame;
}
__attribute__((noinline))
static void nurl__recover_lean_caught(NurlPanicFrame *frame) {
    nurl__drain_unwind(frame->drains);
    nurl__recover_lean_leave(frame);
    nurl_free(nurl__panic_last_msg);
    nurl__panic_last_msg = frame->msg ? frame->msg : strdup("(no panic message)");
}
NURL_TLS_FN long long nurl_recover_lean(void *fn_ptr, void *env_ptr) {
    if (!fn_ptr) return 0;
    NurlPanicFrame frame;
    frame.msg = NULL;
    nurl__recover_lean_enter(&frame);
    if (setjmp(frame.jb) == 0) {
        ((void (*)(void *))fn_ptr)(env_ptr);
        nurl__recover_lean_leave(&frame);
        return 0;
    }
    nurl__recover_lean_caught(&frame);
    return 1;
}
#endif

/* Captured panic message from the most recent recover-with-panic on
 * this thread. BORROWED — overwritten by the next panic. */
NURL_TLS_FN const char *nurl_panic_last_msg(void) {
    return nurl__panic_last_msg ? nurl__panic_last_msg : "";
}

/* The message of the panic that is unwinding this context, for a destructor
 * it runs to tell why it runs; empty outside one. BORROWED until the
 * recover that catches it returns. (The frame it goes to is not the top one
 * where a release has put one of its own above.) */
NURL_TLS_FN const char *nurl_panic_unwinding(void) {
    if (nurl__drain_depth == 0) return "";
    for (NurlPanicFrame *f = nurl__panic_top; f; f = f->prev) if (f->msg) return f->msg;
    return "";
}

/* Trigger a panic. If a recover frame is active on this thread,
 * longjmp to it; the caller will observe a return of 1 from
 * nurl_recover, plus the captured message via nurl_panic_last_msg.
 * Otherwise this is a hard-failure: print to stderr and abort, which
 * is the v0.3.0 status-quo for any unrecoverable condition. */
NURL_TLS_FN void nurl_panic(const char *msg) {
    if (!nurl__panic_top) {
        fprintf(stderr, "nurl panic: %s\n",
                msg && *msg ? msg : "(no message)");
#if NURL_HAVE_EXECINFO
        /* Drop a stack trace before aborting. With --debug, every frame
         * line ends in `+0xNNN`; pipe the binary path + offsets through
         * `addr2line` to recover `.nu:LINE` source locations. The
         * skip-first-frame heuristic (i=1) hides this helper itself
         * from the dump; the panic-call frame still appears at top. */
        void *bt[64];
        int n = backtrace(bt, 64);
        if (n > 1) {
            fprintf(stderr, "stack backtrace:\n");
            fflush(stderr);
            backtrace_symbols_fd(bt + 1, n - 1, fileno(stderr));
        }
#endif
        fflush(stderr);
        void (*at_end)(void) = __atomic_load_n(&nurl__at_end, __ATOMIC_ACQUIRE);
        if (at_end) at_end();
        /* abort() skips stdio cleanup — see nurl__oom. */
        fflush(stdout);
        abort();
    }
    /* A panic raised by a drop while this frame's journal drains (a double
     * panic) is caught by the same frame: the nested drain below releases
     * what is left, and the first panic — the cause — keeps its message
     * (overwriting it leaked the first). */
    NurlPanicFrame *top = nurl__panic_top;
    if (!top->msg)
        top->msg = (msg && *msg) ? strdup(msg) : strdup("(no message)");
    /* Run the scope-exit drops the longjmp is about to skip: free every
     * owned allocation recorded since this recover frame's mark while
     * the owning C frames are still valid. Closes the panic-unwind leak
     * (docs/MEMORY.md §7).
     *
     * The jump goes to `top`, read before the drain: a destructor the
     * drain runs may yield, and this fiber may come back on another
     * worker, where a thread-local address computed before the call names
     * another thread's chain (agora #623: a null NurlPanicFrame read here
     * with four workers). The frame itself lies on this fiber's stack, and
     * the drain leaves the chain as it found it — a drop's own recover
     * pops what it pushed, and a drop's panic leaves by its own jump. */
    nurl__jrnl_drain(top->jmark);
    longjmp(top->jb, 1);
}

#else  /* __wasi__: setjmp/longjmp unavailable until the wasm
        * Exception Handling proposal is standardised. Stub the panic
        * model to run-and-abort:
        *   - nurl_recover runs fn(env) inline and returns 0 (no
        *     unwind on panic — process aborts).
        *   - nurl_panic prints to stderr and aborts unconditionally,
        *     identical to the no-frame path on native targets.
        *   - nurl_panic_last_msg always returns "". */

NURL_TLS_FN long long nurl_recover(void *fn_ptr, void *env_ptr) {
    if (!fn_ptr) return 0;
    ((void (*)(void *))fn_ptr)(env_ptr);
    return 0;
}

NURL_TLS_FN long long nurl_recover_lean(void *fn_ptr, void *env_ptr) {
    return nurl_recover(fn_ptr, env_ptr);
}

NURL_TLS_FN const char *nurl_panic_last_msg(void) { return ""; }
NURL_TLS_FN const char *nurl_panic_unwinding(void) { return ""; }

static void nurl__panic_thread_exit(void) { nurl__rw_holder_free(&nurl__rw_thread_rec); nurl__rw_holder = NULL; }

NURL_TLS_FN void nurl_panic(const char *msg) {
    fprintf(stderr, "nurl panic (wasi: no recover): %s\n",
            msg && *msg ? msg : "(no message)");
    fflush(stderr);
    /* abort() skips stdio cleanup — see nurl__oom. */
    fflush(stdout);
    abort();
}

#endif  /* __wasi__ panic stubs */

/* ── A release of elements a panic can go on with (Agora #608) ──────────
 *
 * An element's destructor may panic, when dropping the element runs code
 * of the program's own (a `% Drop`; the compiler knows which element
 * types can, and calls the `_dtor` entries below for those alone). The
 * panic drains the journal and jumps to its `recover` frame, past the
 * loop that was releasing the elements: the ones after it ran no
 * destructor, and they, the buffer and the control block leaked. The
 * value being dropped had left the journal before its drop began (so that
 * a panic inside the drop does not run it again), and nothing stood for
 * what was left of it.
 *
 * So, inside a recover extent, the release itself is journaled: a record
 * of the elements still to go, on the slot stack. The cursor moves past an
 * element BEFORE its destructor runs — that element is the destructor's
 * from there on, as a binding's value is (docs/MEMORY.md §7.6) — and a
 * panic's drain finds the record and goes on from the cursor
 * (nurl__vec_drain_resume): the elements after it in index order, each
 * destructor once, then the buffer and the control block, and only then
 * the jump.
 *
 * Outside a recover extent a panic ends the process, nothing is journaled,
 * and the loop is the plain one. Elements that run no code of the
 * program's own (a String, a Vec of them, a struct of those) never come
 * here: nurl_vec_drop is what it was. */
#ifndef __wasi__
typedef struct {
    void *ctl;                    /* freed with its buffer at the end; NULL:
                                   * a range of a Vec that lives on */
    char *base;
    void (*elem_drop)(void*);
    long long elem_size;
    long long next, end;          /* [next, end): the elements still to drop */
    void *own;                    /* a heap buffer of the release's own,
                                   * freed at the end (nurl_vec_move_drop_dtor;
                                   * NULL for its stack buffer) */
    void *blk;                    /* an owned slice's block, freed at the end
                                   * only where a panic's drain resumed the
                                   * release: after a normal return the
                                   * slice's own release frees it
                                   * (nurl_slice_drop_dtor) */
} NurlVecDrain;

/* The end of a release. A whole Vec's release raised the collector's
 * batch (nurl__cc_batch) once, where it began; it is lowered here,
 * whichever function reaches the end. Left raised by a panic, as it was,
 * no cycle was ever collected on the thread again. */
NURL_TLS_FN static void nurl__vec_drain_end(NurlVecDrain *d) {
    if (d->own) nurl_free(d->own);
    if (!d->ctl) return;
    if (d->base != (char*)d->ctl + 24) nurl_free(d->base);
    nurl_free(d->ctl);
    /* (Last, with nothing of the Vec left to free: the collection the end
     * of the batch may start runs destructors, and one that panics does
     * not come back here — AGORA-1064.) */
    if (--nurl__cc_batch == 0) nurl__cc_batch_end();
}

/* An element's destructor panicked while nurl__vec_drain_resume was
 * releasing the rest: that panic's own drain has released what the
 * destructor had registered and jumped to resume's frame. End that drain
 * as a recover frame does (nurl__recover_caught), and let its message go:
 * the panic already on its way — the cause — keeps its own. */
__attribute__((noinline))
static void nurl__vec_drain_caught(NurlPanicFrame *frame) {
    nurl__drain_unwind(frame->drains);
    nurl__jrnl_truncate(frame->jmark);
    nurl_free(frame->msg);
    frame->msg = NULL;
}

/* Called by a panic's drain, which took the record off the slot stack: go
 * on with the release `rec` describes. Every panic of a later element is
 * caught HERE, by a frame of this function's own, and the loop goes on
 * with the element after it: however many destructors panic, the stack is
 * no deeper than one drain. (Left to nurl_panic, each would have started
 * a drain nested in the one before: ten thousand panicking elements
 * overflowed the stack.) */
static void nurl__vec_drain_resume(void *rec) {
    NurlVecDrain *d = (NurlVecDrain *)rec;
    NurlPanicFrame frame;
    frame.msg = NULL;
    nurl__recover_enter(&frame);
    while (setjmp(frame.jb) != 0) nurl__vec_drain_caught(&frame);
    while (d->next < d->end) {
        /* (Zero-size elements share one address, and their buffer may be
         * NULL: no offset is applied to it — NULL + 0 is undefined in C,
         * review of github#2697.) */
        char *e = d->elem_size ? d->base + d->next * d->elem_size : d->base;
        d->next++;
        d->elem_drop(e);
    }
    nurl__recover_leave(&frame);
    if (d->blk) nurl_free(d->blk);
    nurl__vec_drain_end(d);
}

/* The release, journaled. The record is this frame's, and the loop reads
 * it where it lies instead of holding its fields in registers: the frame
 * is the record and a return address, as deep as the plain loop's six
 * saved registers, so a value that owns values of its own type (a tree of
 * `% Drop` nodes) nests as deep inside a recover extent as outside one.
 * (Not instrumented by the sanitizers for the same reason: redzones
 * around the record and the checks' spills enlarge the frame, and a
 * sanitized build nested half as deep as it had. The record is read and
 * written only here and in nurl__vec_drain_resume.) */
#if defined(__has_attribute) && __has_attribute(no_sanitize)
__attribute__((no_sanitize("address", "undefined")))
#endif
NURL_TLS_FN static void nurl__vec_drain_run(void *ctl, char *base, long long from, long long to,
                                            void (*elem_drop)(void*), long long elem_size, void *own,
                                            void *blk) {
    /* (The record first: nothing is then held in a register across the
     * calls below — a thread-local access is one, in a position-
     * independent build.) */
    NurlVecDrain d = { ctl, base, elem_drop, elem_size, from, to, own, blk };
    if (d.ctl) {
        /* A whole Vec (nurl_vec_drop_dtor): its buffer and length, read
         * here so that the entry itself keeps no frame. A borrowed view
         * (cap < 0) and an empty handle own no elements: the plain drop. */
        long long *c = (long long*)d.ctl;
        d.base = (char*)(intptr_t)c[0];
        d.end = c[1];
        if (c[2] < 0 || !d.base || d.elem_size <= 0) { nurl_vec_drop(d.ctl, d.elem_drop, d.elem_size); return; }
        nurl__cc_batch++;
    }
    nurl__jslot_push_slow(&d, nurl__vec_drain_resume, NULL);
    while (d.next < d.end) {
        char *e = d.elem_size ? d.base + d.next * d.elem_size : d.base;
        d.next++;
        d.elem_drop(e);
    }
    nurl_journal_forget_slot(&d);
    nurl__vec_drain_end(&d);
}

/* nurl_vec_drop for a Vec whose elements may run a destructor of the
 * program's own when they are dropped. */
NURL_TLS_WRAP void nurl_vec_drop_dtor(void *ctl, void (*elem_drop)(void*), long long elem_size) {
    if (!ctl) return;
    if (__builtin_expect(NURL_TLS_LD(long long, nurl__jrnl_active) != 0, 0) && elem_drop) {
        nurl__vec_drain_run(ctl, NULL, 0, 0, elem_drop, elem_size, NULL, NULL);
        return;
    }
    nurl_vec_drop(ctl, elem_drop, elem_size);
}

/* nurl_vec_drop_range for such elements: a panic in one goes on with the
 * rest, as above. */
NURL_TLS_WRAP void nurl_vec_drop_range_dtor(void *data, long long from, long long to,
                                            void (*elem_drop)(void*), long long elem_size) {
    if (!data || !elem_drop || elem_size <= 0 || from >= to) return;
    if (__builtin_expect(NURL_TLS_LD(long long, nurl__jrnl_active) != 0, 0)) {
        nurl__vec_drain_run(NULL, (char*)data, from, to, elem_drop, elem_size, NULL, NULL);
        return;
    }
    nurl_vec_drop_range(data, from, to, elem_drop, elem_size);
}

/* An owned slice's elements whose drops may run code of the program's own
 * (a `% Drop` inside them, a library handle, a closure's env): the slice's
 * `__slice_drop__<T>` and nurl_closure_slice_drop release them here. The
 * buffer's journal registration (nurl_journal_push_slice) named its
 * elements, and a drain that met it dropped every one: left so, a panic in
 * the second element's destructor dropped the first again (review of
 * github#2697). So the release owns the block and its elements from here
 * on: the registration ends, and the elements go as a Vec range's do — each
 * is passed before its destructor runs, and a panic in one goes on with the
 * rest, once each. The block is the release record's (`blk`): where a panic
 * resumes the release, the record frees it after the last element; on a
 * normal return the nurl_free the slice's release makes after this frees
 * it. (A block no registration named — a slice field of a struct held in
 * another slice — leaked when its element panicked, review of github#2697.) */
NURL_TLS_WRAP void nurl_slice_drop_dtor(void *data, long long n,
                                        void (*elem_drop)(void*), long long elem_size) {
    /* (A zero-size element's drop runs too, once per element, at the one
     * address they share — as the loop this replaced ran it; returning on
     * size 0 skipped a fieldless type's `% Drop`, review of github#2697.
     * Its buffer may be NULL: nothing is read through it.) */
    if (n <= 0 || !elem_drop || elem_size < 0 || (!data && elem_size > 0)) return;
    if (__builtin_expect(NURL_TLS_LD(long long, nurl__jrnl_active) != 0, 0)) {
        nurl__jrnl_forget_slow(data);
        nurl__vec_drain_run(NULL, (char*)data, 0, n, elem_drop, elem_size, NULL, data);
        return;
    }
    if (elem_size == 0) {
        for (long long i = 0; i < n; i++) elem_drop(data);
        return;
    }
    nurl_vec_drop_range(data, 0, n, elem_drop, elem_size);
}

/* `( mem_move_drop [A] a na b nb w v )`: the elements a container's
 * release drops leave its storage before the first of their destructors
 * runs (Agora #709). The `na` elements at `a`, then the `nb` at `b` (a
 * ring's second run), are moved into a buffer of the release's own; `v` is
 * written to the count word `*w`; then they are dropped from the buffer.
 * A container that dropped its elements out of its own storage, its count
 * already short, left them in slots it counts free: a destructor that
 * reached the container and pushed wrote over the next element to go
 * (never dropped), the release then dropped the element pushed (twice:
 * the container held it too), and a push that grew the buffer freed the
 * storage the release was walking. Moved out first, the elements share no
 * slot with the container: what a destructor does to it is its own
 * business. Index order, and a panic in one goes on with the rest, as for
 * a range.
 *
 * The buffer is this frame's own stack when the elements fit in
 * NURL_MOVE_DROP_STACK bytes, the heap past that (Agora #748): a heap
 * buffer cost an allocation and a free per release. Every destructor runs
 * inside this frame — a panic's drain too (nurl__vec_drain_run's record
 * names no buffer to free for the stack case, and the drain resumes the
 * release before the panic's jump leaves this frame) — so the stack buffer
 * outlives every use. The extra stack is on this path only: a whole Vec's
 * drop (nurl_vec_drop_dtor), which a `% Drop` tree nests through, never
 * comes here. The buffer is taken before the count is written: a failed
 * allocation leaves the container as it was. */
#define NURL_MOVE_DROP_STACK 512
NURL_TLS_WRAP void nurl_vec_move_drop_dtor(const void *a, long long na, const void *b, long long nb,
                                           long long *w, long long v,
                                           void (*elem_drop)(void*), long long elem_size) {
    long long n = na + nb;
    if (n <= 0 || !elem_drop || elem_size <= 0) { *w = v; return; }
    _Alignas(16) char sbuf[NURL_MOVE_DROP_STACK];
    size_t bytes = (size_t)n * (size_t)elem_size;
    char *buf = bytes <= sizeof sbuf ? sbuf : (char *)nurl_alloc((long long)bytes);
    memcpy(buf, a, (size_t)na * (size_t)elem_size);
    if (nb > 0) memcpy(buf + (size_t)na * (size_t)elem_size, b, (size_t)nb * (size_t)elem_size);
    *w = v;
    void *own = buf == sbuf ? NULL : buf;
    if (__builtin_expect(NURL_TLS_LD(long long, nurl__jrnl_active) != 0, 0)) {
        nurl__vec_drain_run(NULL, buf, 0, n, elem_drop, elem_size, own, NULL);
        return;
    }
    nurl_vec_drop_range(buf, 0, n, elem_drop, elem_size);
    if (own) nurl_free(own);
}
#else  /* __wasi__: a panic ends the process (no recover), so nothing is journaled. */
void nurl_vec_drop_dtor(void *ctl, void (*elem_drop)(void*), long long elem_size) {
    nurl_vec_drop(ctl, elem_drop, elem_size);
}
void nurl_vec_drop_range_dtor(void *data, long long from, long long to,
                              void (*elem_drop)(void*), long long elem_size) {
    nurl_vec_drop_range(data, from, to, elem_drop, elem_size);
}
void nurl_slice_drop_dtor(void *data, long long n,
                          void (*elem_drop)(void*), long long elem_size) {
    if (n <= 0 || !elem_drop || elem_size < 0 || (!data && elem_size > 0)) return;
    if (elem_size == 0) {
        for (long long i = 0; i < n; i++) elem_drop(data);
        return;
    }
    nurl_vec_drop_range(data, 0, n, elem_drop, elem_size);
}
void nurl_vec_move_drop_dtor(const void *a, long long na, const void *b, long long nb,
                             long long *w, long long v,
                             void (*elem_drop)(void*), long long elem_size) {
    long long n = na + nb;
    if (n <= 0 || !elem_drop || elem_size <= 0) { *w = v; return; }
    _Alignas(16) char sbuf[512];
    size_t bytes = (size_t)n * (size_t)elem_size;
    char *buf = bytes <= sizeof sbuf ? sbuf : (char *)nurl_alloc((long long)bytes);
    memcpy(buf, a, (size_t)na * (size_t)elem_size);
    if (nb > 0) memcpy(buf + (size_t)na * (size_t)elem_size, b, (size_t)nb * (size_t)elem_size);
    *w = v;
    nurl_vec_drop_range(buf, 0, n, elem_drop, elem_size);
    if (buf != sbuf) nurl_free(buf);
}
#endif

/* ── Reference-count cycle collector (docs/MEMORY.md §7.7) ──────────────
 *
 * Reference counting frees a value when its last handle goes — except a
 * value that, through its own contents, holds a handle to itself: a cycle
 * keeps every count in it above zero forever. Only types whose ownership
 * graph can close (an Rc payload that reaches an Rc, a closure that may
 * capture one) can form such a cycle; the compiler decides which
 * (`mem_cyclic`) and gives each of those a table — trace (hand every
 * collectable handle the value holds to nurl_cc_visit), drop_value (drop
 * the value in place), and whether that drop runs code of the program's
 * own. Every other type never reaches this code.
 *
 * A collectable block is [ i64 strong ][ i64 weak ][ u64 cc ][ value ].
 * When a strong count goes down without reaching zero, the block may have
 * just become garbage held only by a cycle: it is buffered as a possible
 * root. The buffer is collected (Bacon & Rajan's synchronous cycle
 * collection: trial deletion) when it grows past a threshold and when the
 * context ends — a fiber, a thread, the program — so nothing is left for
 * LeakSanitizer to find. The handles are not Send: every block belongs to
 * one context, the buffer is that context's (swapped with the fiber, like
 * the panic journal), and collection needs no lock. Every walk is
 * iterative: a long chain cannot overflow the stack. */
typedef struct NurlCcOps {
    void (*trace)(void *impl, void *vis);
    void (*drop_value)(void *impl);
    /* 1: dropping the value runs code of the program's own (a `% Drop`, a
     * closure's captures, …) before it reaches another block: the order
     * the collector drops a garbage set in can be seen (nurl__cc_order). */
    long long drop_code;
} NurlCcOps;
typedef struct NurlCcHdr { int64_t strong, weak; uint64_t cc; } NurlCcHdr;
enum { NURL_CC_BLACK = 0, NURL_CC_GRAY = 1, NURL_CC_WHITE = 2, NURL_CC_PURPLE = 3,
       NURL_CC_COLOR = 3, NURL_CC_BUFFERED = 4, NURL_CC_DEAD = 8, NURL_CC_FREED = 16,
       /* std/rc.nu's RC_TAKEN: the value is checked out (rc_take) and is
        * its taker's — the slot holds zero bytes nobody owns. */
       NURL_CC_TAKEN = 32,
       /* A member of the garbage set being ordered (nurl__cc_order). */
       NURL_CC_INSET = 64 };
/* Drop a block's value in place — unless there is none: it is checked out
 * (zero bytes run through a `% Drop` type's glue ran its destructor a
 * second time, agora #795), or the collector released it (below: the slot
 * holds what the drop left). */
static void nurl__cc_drop_value(const NurlCcOps *o, NurlCcHdr *h) {
    if (!(h->cc & NURL_CC_TAKEN)) o->drop_value(h);
}
/* A block's edges. A slot rc_take emptied holds zero bytes, which trace as
 * nothing. A block the collector emptied (DEAD) is never traced: it is no
 * root (nurl_cc_possible_root), and a walk that reaches it through a
 * handle kept elsewhere counts the edge and goes no further
 * (nurl_cc_visit, MARKGRAY: it is never painted gray, so no later mode
 * of the walk pushes it). */
static inline void nurl__cc_trace(NurlCcHdr *h, const NurlCcOps *o, void *vis) {
    o->trace(h, vis);
}
/* A buffered block's position in the roots buffer rides in the upper bits
 * of its cc word: a block whose count reaches zero leaves the buffer at
 * once (swap with the last entry) and is freed there and then. */
#define NURL_CC_IDX_SHIFT 8
#define NURL_CC_FLAGS ((uint64_t)((1u << NURL_CC_IDX_SHIFT) - 1))
typedef struct { NurlCcHdr *h; const NurlCcOps *ops; } NurlCcRef;
typedef struct NurlCcState {
    NurlCcRef *roots; size_t len, cap;
    size_t threshold;
    int collecting;
    /* Releases nested deeper than NURL_RC_DROP_DEPTH wait here (see
     * nurl_rc_drop_value): a long chain of handles goes iteratively. */
    NurlCcRef *deferred; size_t dlen, dcap;
    int depth;
    /* A resource-holding block asked for an immediate collection while
     * one was running (or mid-release): run again when that ends. */
    int urgent;
} NurlCcState;
typedef struct NurlCcVec { NurlCcRef *v; size_t len, cap; size_t taken; } NurlCcVec;
enum { NURL_CC_MARKGRAY, NURL_CC_SCAN, NURL_CC_SCANBLACK, NURL_CC_COLLECT, NURL_CC_RESTORE, NURL_CC_EDGES };
typedef struct NurlCcVis {
    int mode; NurlCcVec *stack;
    /* NURL_CC_EDGES: the targets, by index in the garbage set. */
    size_t *edge; size_t elen, ecap;
} NurlCcVis;

#define NURL_CC_MIN_THRESHOLD 4096

static void nurl__cc_push(NurlCcVec *s, NurlCcHdr *h, const NurlCcOps *ops) {
    if (s->len == s->cap) {
        size_t nc = s->cap ? s->cap * 2 : 64;
        NurlCcRef *nv = (NurlCcRef *)realloc(s->v, nc * sizeof *nv);
        if (!nv) nurl__oom((unsigned long long)(nc * sizeof *nv));
        s->v = nv; s->cap = nc;
    }
    s->v[s->len].h = h; s->v[s->len].ops = ops; s->len++;
}
static inline unsigned nurl__cc_color(NurlCcHdr *h) { return (unsigned)(h->cc & NURL_CC_COLOR); }
static inline void nurl__cc_paint(NurlCcHdr *h, unsigned c) { h->cc = (h->cc & ~(uint64_t)NURL_CC_COLOR) | c; }

/* Called by a value's trace function for each collectable handle it holds. */
void nurl_cc_visit(void *vis, void *impl, const void *ops) {
    if (!impl) return;
    NurlCcVis *v = (NurlCcVis *)vis;
    NurlCcHdr *t = (NurlCcHdr *)impl;
    const NurlCcOps *o = (const NurlCcOps *)ops;
    switch (v->mode) {
    case NURL_CC_MARKGRAY:          /* trial deletion: the edge is internal */
        t->strong--;
        if (nurl__cc_color(t) != NURL_CC_GRAY && !(t->cc & NURL_CC_DEAD)) nurl__cc_push(v->stack, t, o);
        break;
    case NURL_CC_SCAN:
        nurl__cc_push(v->stack, t, o);
        break;
    case NURL_CC_SCANBLACK:         /* live after all: the edge counts again */
        t->strong++;
        if (nurl__cc_color(t) != NURL_CC_BLACK) { nurl__cc_paint(t, NURL_CC_BLACK); nurl__cc_push(v->stack, t, o); }
        break;
    case NURL_CC_COLLECT:
        if (nurl__cc_color(t) == NURL_CC_WHITE && !(t->cc & NURL_CC_BUFFERED)) nurl__cc_push(v->stack, t, o);
        break;
    case NURL_CC_RESTORE:           /* an edge out of a garbage value: give it back */
        t->strong++;
        break;
    case NURL_CC_EDGES:             /* …given back, and noted when it is inside the set */
        t->strong++;
        if (t->cc & NURL_CC_INSET) {
            if (v->elen == v->ecap) {
                size_t nc = v->ecap ? v->ecap * 2 : 64;
                size_t *ne = (size_t *)realloc(v->edge, nc * sizeof *ne);
                if (!ne) nurl__oom((unsigned long long)(nc * sizeof *ne));
                v->edge = ne; v->ecap = nc;
            }
            v->edge[v->elen++] = (size_t)(t->cc >> NURL_CC_IDX_SHIFT);
        }
        break;
    }
}

static void nurl__cc_markgray(NurlCcVec *st, NurlCcHdr *h, const NurlCcOps *o) {
    NurlCcVis vis = { NURL_CC_MARKGRAY, st };
    nurl__cc_push(st, h, o);
    while (st->len) {
        NurlCcRef r = st->v[--st->len];
        if (nurl__cc_color(r.h) == NURL_CC_GRAY) continue;
        nurl__cc_paint(r.h, NURL_CC_GRAY);
        nurl__cc_trace(r.h, r.ops, &vis);
    }
}
static void nurl__cc_scanblack(NurlCcVec *st, NurlCcHdr *h, const NurlCcOps *o) {
    NurlCcVis vis = { NURL_CC_SCANBLACK, st };
    size_t base = st->len;
    nurl__cc_paint(h, NURL_CC_BLACK);
    nurl__cc_push(st, h, o);
    while (st->len > base) {
        NurlCcRef r = st->v[--st->len];
        st->taken++;   /* a handle in what lives on: see nurl__cc_release_end */
        nurl__cc_trace(r.h, r.ops, &vis);
    }
}
static void nurl__cc_scan(NurlCcVec *st, NurlCcVec *aux, NurlCcHdr *h, const NurlCcOps *o) {
    NurlCcVis vis = { NURL_CC_SCAN, st };
    nurl__cc_push(st, h, o);
    while (st->len) {
        NurlCcRef r = st->v[--st->len];
        if (nurl__cc_color(r.h) != NURL_CC_GRAY) continue;
        if (r.h->strong > 0) { nurl__cc_scanblack(aux, r.h, r.ops); continue; }
        nurl__cc_paint(r.h, NURL_CC_WHITE);
        nurl__cc_trace(r.h, r.ops, &vis);
    }
}
static void nurl__cc_collectwhite(NurlCcVec *st, NurlCcVec *garbage, NurlCcHdr *h, const NurlCcOps *o,
                                  long long *drop_code) {
    NurlCcVis vis = { NURL_CC_COLLECT, st };
    nurl__cc_push(st, h, o);
    while (st->len) {
        NurlCcRef r = st->v[--st->len];
        if (nurl__cc_color(r.h) != NURL_CC_WHITE || (r.h->cc & NURL_CC_BUFFERED)) continue;
        nurl__cc_paint(r.h, NURL_CC_BLACK);
        r.h->cc |= NURL_CC_DEAD;
        *drop_code |= r.ops->drop_code;
        nurl__cc_push(garbage, r.h, r.ops);
        nurl__cc_trace(r.h, r.ops, &vis);
    }
}

/* `weak` is the Weak handles plus one held by the strong handles together
 * (stdlib/std/rc.nu). The last strong handle gives that one up AFTER the
 * value is dropped, so a Weak the value itself holds on its own block
 * lets go with the block still allocated (AGORA-1064: released first, the
 * block was freed under the drop that was still reading it).
 * A block whose share went while the collector still listed it: freed
 * here once no Weak is left. */
static void nurl__cc_free_block(NurlCcHdr *h) {
    if (h->weak == 0) nurl_free(h);
}
/* The strong handles' share of `weak` goes: the last holder frees. */
static void nurl__cc_release_share(NurlCcHdr *h) {
    if (--h->weak == 0) nurl_free(h);
}

void nurl_cc_context_end(void);

static NurlCcState *nurl__cc_state(void) {
    NurlCcState *s = (NurlCcState *)nurl__cc;
    if (!s) {
        s = (NurlCcState *)calloc(1, sizeof *s);
        if (!s) nurl__oom((unsigned long long)sizeof *s);
        s->threshold = NURL_CC_MIN_THRESHOLD;
        nurl__cc = s;
        /* The program's main context collects at exit; a thread or a fiber
         * when its body returns (runtime_ffi.c). */
        static int registered;
        if (!__atomic_exchange_n(&registered, 1, __ATOMIC_SEQ_CST)) atexit(nurl_cc_context_end);
    }
    return s;
}

/* ── The release of a collection's garbage (AGORA-1064) ─────────────────
 *
 * The values of a garbage set hold handles on each other's blocks, and
 * dropping one runs code of the program's own (a `% Drop`), which reaches
 * the others through those handles. So the release is not a walk that
 * frees: it is ordinary reference counting, with the collector as one more
 * owner.
 *
 *   - every block of the set is DEAD, for good: its value is not the
 *     program's any more. Access through a handle (rc_get, rc_set,
 *     rc_replace, rc_take, rc_restore) panics, an upgrade answers "gone",
 *     and the block is never a possible root again;
 *   - the counts are the handles (the edges trial deletion took are handed
 *     back), plus one the collector holds on each block (the pin): nothing
 *     reaches zero while values are being dropped, whatever a destructor
 *     releases, clones or stores elsewhere;
 *   - each value is dropped once, in place, TAKEN set first: from there the
 *     slot holds nothing, and no trace and no later release looks at it;
 *   - then the pins go. A block no handle is left on gives up the strong
 *     handles' share of `weak` and is freed once no Weak names it. One a
 *     destructor kept a handle on lives on as an empty block, dead to every
 *     access, until that handle goes: the ordinary last drop frees it.
 *
 * A destructor that panics inside a recover extent leaves the rest to the
 * panic's drain (nurl__cc_release_resume): the values after it, each once,
 * then the pins, and the collector is usable again. */
/* The order the values of a garbage set are dropped in, when dropping one
 * runs code of the program's own: the one reference counting would have
 * used, had the cycles not been there.
 *
 * Reference counting drops a value when the last handle on it goes, so a
 * destructor finds everything its value holds a handle on still whole. A
 * garbage set is cycles and what hangs off them. Its strongly connected
 * components, taken with everything that holds a component before the
 * component itself (a topological order of the condensation), give every
 * value outside a cycle exactly that: it is dropped after each value that
 * holds a handle on it. Inside a component — a cycle proper — no order
 * does: there the collector takes one member's value after the other, as a
 * program breaking the cycle by hand would (rc_take), and a destructor
 * that reads a member taken before it panics.
 *
 * Tarjan's algorithm over the edges noted by one more trace of the set,
 * iteratively (a chain of a million blocks is a path a million long). It
 * finds a component after every component it leads to, so the components
 * are written from the end of the order backwards. The cc word of a
 * garbage block is free above the flags (it is in no buffer): it carries
 * the block's index for the trace. */
/* (A scratch array of the order's; out of memory ends the process, as the
 * collector's other lists do.) */
static void *nurl__cc_xmalloc(size_t n, size_t size) {
    void *p = malloc((n ? n : 1) * size);
    if (!p) nurl__oom((unsigned long long)((n ? n : 1) * size));
    return p;
}
/* The edges of the set, noted while they are handed back: block i's are
 * edge[off[i] .. off[i+1]). Each block carries its index (and INSET) in
 * its cc word for the trace, cleared again here. */
static void nurl__cc_order(NurlCcRef *g, size_t n, const size_t *off, const size_t *edge) {
    for (size_t i = 0; i < n; i++) g[i].h->cc &= NURL_CC_FLAGS & ~(uint64_t)NURL_CC_INSET;
    if (n < 2) return;
    /* num: 0 unvisited, else the visit number + 1; SIZE_MAX once the
     * vertex's component is written. low: the lowest number reached. cur:
     * the next edge to look at. path: the walk's own stack; open:
     * Tarjan's. One allocation, and only num is cleared. */
    size_t *num = (size_t *)nurl__cc_xmalloc(5 * n, sizeof *num);
    size_t *low = num + n, *cur = low + n, *path = cur + n, *open = path + n;
    memset(num, 0, n * sizeof *num);
    NurlCcRef *out = (NurlCcRef *)nurl__cc_xmalloc(n, sizeof *out);
    size_t next = 1, plen = 0, olen = 0, at = n;
    for (size_t r = 0; r < n; r++) {
        if (num[r]) continue;
        num[r] = low[r] = next++; cur[r] = off[r];
        path[plen++] = r; open[olen++] = r;
        while (plen) {
            size_t v = path[plen - 1];
            if (cur[v] < off[v + 1]) {
                size_t w = edge[cur[v]++];
                if (!num[w]) {
                    num[w] = low[w] = next++; cur[w] = off[w];
                    path[plen++] = w; open[olen++] = w;
                } else if (num[w] != SIZE_MAX && num[w] < low[v]) {
                    low[v] = num[w];
                }
                continue;
            }
            plen--;
            if (plen && low[v] < low[path[plen - 1]]) low[path[plen - 1]] = low[v];
            if (low[v] == num[v]) {
                /* v roots a component: the vertices opened since it. */
                size_t w;
                do {
                    w = open[--olen];
                    num[w] = SIZE_MAX;
                    out[--at] = g[w];
                } while (w != v);
            }
        }
    }
    memcpy(g, out, n * sizeof *g);
    free(out); free(num);
}

typedef struct NurlCcRelease {
    NurlCcState *s;
    NurlCcRef *g; size_t n;       /* the garbage */
    size_t next;                  /* [next, n): the values still to drop */
    int whole; size_t alive, kept;
    int unpinned;                 /* the pins are gone and g is freed */
} NurlCcRelease;
static void nurl__cc_run(NurlCcState *s);

/* The cursor moves past a block BEFORE its value's drop begins: that value
 * is its destructor's from there on. */
static void nurl__cc_release_values(NurlCcRelease *r) {
    /* (Only the cursor lives in the record: a panic's drain reads it.) */
    NurlCcRef *g = r->g;
    size_t n = r->n;
    for (size_t i = r->next; i < n; i = r->next) {
        r->next = i + 1;
        NurlCcHdr *h = g[i].h;
        if (h->cc & NURL_CC_TAKEN) continue;
        h->cc |= NURL_CC_TAKEN;
        g[i].ops->drop_value(h);
    }
}
/* Every value is dropped: the pins go (no code of the program's runs
 * here), and the collection is over. Runs again after a panic inside the
 * collection it may start below, so each half is done once. */
NURL_TLS_FN static void nurl__cc_release_end(NurlCcRelease *r) {
    NurlCcState *s = r->s;
    if (!r->unpinned) {
        r->unpinned = 1;
        /* (A garbage block is in no buffer: DEAD is never filed again.) */
        NurlCcRef *g = r->g;
        size_t n = r->n;
        for (size_t i = 0; i < n; i++) {
            NurlCcHdr *h = g[i].h;
            if (--h->strong == 0 && --h->weak == 0) nurl_free(h);
        }
        free(g);
        /* The next collection when the buffer has doubled past what
         * survived this one, and not before as many roots are filed as
         * this run walked handles to values that live on: a few roots can
         * reach a graph of any size, and a run every so many roots walked
         * all of it each time (quadratic in a graph that grows). So the
         * drops that file roots pay for the walks, and what waits in the
         * buffer is no more than what is alive. The garbage's own handles
         * do not count: they are gone. */
        if (r->whole) {
            size_t t = r->alive * 2 > r->kept ? r->alive * 2 : r->kept;
            s->threshold = t > NURL_CC_MIN_THRESHOLD ? t : NURL_CC_MIN_THRESHOLD;
        }
        s->collecting = 0;
        /* Roots the destructors filed meanwhile skipped the threshold (a
         * collection was running): one that filled the buffer is served
         * now, not at the next root filed. */
        if (s->len >= s->threshold) s->urgent = 1;
    }
    /* Releasing the garbage let go of a resource-holding block that may be
     * garbage now too, or filled the buffer: it is not left waiting. */
    if (s->urgent && s->depth == 0 && !nurl__cc_batch) { s->urgent = 0; nurl__cc_run(s); }
}
#ifndef __wasi__
/* Called by a panic's drain, which took the record off the slot stack: go
 * on with the release. A panic of a later destructor is caught here, by a
 * frame of this function's own, and the loop goes on with the value after
 * it (as nurl__vec_drain_resume does for a Vec's elements). */
static void nurl__cc_release_resume(void *rec) {
    NurlPanicFrame frame;
    frame.msg = NULL;
    nurl__recover_enter(&frame);
    while (setjmp(frame.jb) != 0) nurl__vec_drain_caught(&frame);
    nurl__cc_release_values((NurlCcRelease *)rec);
    nurl__cc_release_end((NurlCcRelease *)rec);
    nurl__recover_leave(&frame);
}
#endif

static void nurl__cc_run_roots(NurlCcState *s, NurlCcRef *roots, size_t n, int whole);
static void nurl__cc_run(NurlCcState *s) {
    if (s->collecting || s->len == 0) return;
    /* The roots as they stand; drops during the collection buffer anew. */
    NurlCcRef *roots = s->roots; size_t n = s->len;
    s->roots = NULL; s->len = s->cap = 0;
    nurl__cc_run_roots(s, roots, n, 1);
}

/* Trial deletion over `roots` (n of them, the array is the run's and is
 * freed): the whole buffer (`whole`, which also sets the next threshold)
 * or one block that must not wait (nurl_cc_collect_now). */
static void nurl__cc_run_roots(NurlCcState *s, NurlCcRef *roots, size_t n, int whole) {
    s->collecting = 1;
    NurlCcVec st = {0}, aux = {0}, garbage = {0};
    size_t live = 0;
    for (size_t i = 0; i < n; i++) {               /* MarkRoots */
        NurlCcHdr *h = roots[i].h;
        if (nurl__cc_color(h) == NURL_CC_PURPLE && h->strong > 0) {
            nurl__cc_markgray(&st, h, roots[i].ops);
            roots[live++] = roots[i];
        } else {
            h->cc &= ~(uint64_t)NURL_CC_BUFFERED;
            if (nurl__cc_color(h) == NURL_CC_PURPLE) nurl__cc_paint(h, NURL_CC_BLACK);
            if (h->strong <= 0 && (h->cc & NURL_CC_FREED)) nurl__cc_free_block(h);
        }
    }
    for (size_t i = 0; i < live; i++)               /* ScanRoots */
        nurl__cc_scan(&st, &aux, roots[i].h, roots[i].ops);
    size_t alive = 0;
    long long drop_code = 0;
    for (size_t i = 0; i < live; i++) {             /* CollectRoots */
        roots[i].h->cc &= ~(uint64_t)NURL_CC_BUFFERED;
        nurl__cc_collectwhite(&st, &garbage, roots[i].h, roots[i].ops, &drop_code);
        if (!(roots[i].h->cc & NURL_CC_DEAD)) alive++;
    }
    free(roots);
    /* The garbage set is final and every block of it is DEAD. Trial
     * deletion took away the edges its values hold: hand them all back,
     * into live blocks and into garbage alike. From here on every count is
     * the handles that name the block, as it is everywhere else. */
    /* In the same pass the collector pins each garbage block (holds it
     * itself until every value is dropped: no count reaches zero under the
     * release). Where dropping a value runs code of the program's own,
     * the edges inside the set are noted too, for the order. */
    NurlCcRef *g = garbage.v;
    size_t gn = garbage.len;
    NurlCcVis restore = { drop_code ? NURL_CC_EDGES : NURL_CC_RESTORE, &st, NULL, 0, 0 };
    size_t *off = NULL;
    if (drop_code) {
        off = (size_t *)nurl__cc_xmalloc(gn + 1, sizeof *off);
        for (size_t i = 0; i < gn; i++)
            g[i].h->cc = (g[i].h->cc & NURL_CC_FLAGS) | NURL_CC_INSET | ((uint64_t)i << NURL_CC_IDX_SHIFT);
    }
    for (size_t i = 0; i < gn; i++) {
        g[i].h->strong++;
        if (off) off[i] = restore.elen;
        nurl__cc_trace(g[i].h, g[i].ops, &restore);
    }
    free(st.v); free(aux.v);
    if (off) {
        off[gn] = restore.elen;
        nurl__cc_order(g, gn, off, restore.edge);
        free(off); free(restore.edge);
    }
    NurlCcRelease rel = { s, garbage.v, garbage.len, 0, whole, alive, aux.taken, 0 };
#ifndef __wasi__
    /* Inside a recover extent the release is journaled, as a Vec's is
     * (nurl__vec_drain_run): a destructor that panics leaves the record
     * to the panic's drain, which goes on from the cursor. */
    int journaled = NURL_TLS_LD(long long, nurl__jrnl_active) != 0;
    if (journaled) nurl__jslot_push_slow(&rel, nurl__cc_release_resume, NULL);
#endif
    nurl__cc_release_values(&rel);
#ifndef __wasi__
    if (journaled) nurl_journal_forget_slot(&rel);
#endif
    nurl__cc_release_end(&rel);
}

/* A strong count went down and is still above zero: the block may now be
 * held only by a cycle. */
NURL_TLS_FN void nurl_cc_possible_root(void *impl, const void *ops) {
    NurlCcHdr *h = (NurlCcHdr *)impl;
    /* (A block the collector released: an empty block holds no cycle.) */
    if ((h->cc & NURL_CC_DEAD) || nurl__cc_color(h) == NURL_CC_PURPLE) return;
    nurl__cc_paint(h, NURL_CC_PURPLE);
    if (h->cc & NURL_CC_BUFFERED) return;
    h->cc |= NURL_CC_BUFFERED;
    NurlCcState *s = nurl__cc_state();
    if (s->len == s->cap) {
        size_t nc = s->cap ? s->cap * 2 : 256;
        NurlCcRef *nv = (NurlCcRef *)realloc(s->roots, nc * sizeof *nv);
        if (!nv) nurl__oom((unsigned long long)(nc * sizeof *nv));
        s->roots = nv; s->cap = nc;
    }
    h->cc = (h->cc & NURL_CC_FLAGS) | ((uint64_t)s->len << NURL_CC_IDX_SHIFT);
    s->roots[s->len].h = h; s->roots[s->len].ops = (const NurlCcOps *)ops; s->len++;
    /* Not inside a release (a value's drop by the runtime, a container's
     * elements): the handle that was just dropped lies in a value whose
     * drop has begun, and the walk would read what is left of it. It runs
     * where that release ends, as a block that must not wait does. */
    if (s->len >= s->threshold && !s->collecting) {
        if (s->depth || nurl__cc_batch) s->urgent = 1;
        else nurl__cc_run(s);
    }
}

/* A strong count went down on a block whose cycle can hold a resource (a
 * file, a socket, a child process — `% Resource`, mem_resource): if that
 * made it garbage, it is released now, not when the collector next runs —
 * its files close where the last outside handle went. Trial deletion from
 * this one block costs the part of the graph reachable from it. Inside a
 * collection or a nested release the block waits for that to finish. */
NURL_TLS_FN void nurl_cc_collect_now(void *impl, const void *ops) {
    NurlCcHdr *h = (NurlCcHdr *)impl;
    nurl_cc_possible_root(impl, ops);
    NurlCcState *s = (NurlCcState *)nurl__cc;
    if (!s || !(h->cc & NURL_CC_BUFFERED)) return;   /* a threshold run took it */
    if (s->collecting || s->depth || nurl__cc_batch) { s->urgent = 1; return; }
    /* Out of the shared buffer, into a run of its own. */
    size_t i = (size_t)(h->cc >> NURL_CC_IDX_SHIFT);
    NurlCcRef r = s->roots[i];
    NurlCcRef last = s->roots[--s->len];
    if (last.h != h) {
        s->roots[i] = last;
        last.h->cc = (last.h->cc & NURL_CC_FLAGS) | ((uint64_t)i << NURL_CC_IDX_SHIFT);
    }
    NurlCcRef *one = (NurlCcRef *)malloc(sizeof *one);
    if (!one) nurl__oom((unsigned long long)sizeof *one);
    *one = r;
    nurl__cc_run_roots(s, one, 1, 0);
}

/* The end of a container's release: what asked to be collected now
 * during it is collected, in one pass. */
static void nurl__cc_batch_end(void) {
    NurlCcState *s = (NurlCcState *)nurl__cc;
    if (s && s->urgent && !s->collecting && !s->depth) { s->urgent = 0; nurl__cc_run(s); }
}

/* A closure held inside a collectable value: the handles its env owns
 * (the descriptor's trace; null when it owns none that matter). */
void nurl_closure_cc_trace(void *env, void *vis) {
    if (!env) return;
    NurlCenvVt *vt = nurl__cenv_vt(env);
    if (vt && vt->trace) vt->trace(env, vis);
}

/* A strong count reached zero on a block whose value can hold further
 * handles: drop the value and release the block (once no Weak and no
 * buffer entry names it). Dropping the value releases the handles it held,
 * which may reach zero in turn — a chain of a million nodes would recurse a
 * million frames deep. Past NURL_RC_DROP_DEPTH nested releases the block
 * waits in the context's deferred list instead, and the outermost release
 * drains that list in a loop: the stack stays shallow whatever the shape. */
#define NURL_RC_DROP_DEPTH 64
static void nurl__rc_finish(NurlCcState *s, NurlCcHdr *h) {
    if (h->cc & NURL_CC_BUFFERED) {
        /* Mid-collection the buffer it is in is the collector's: it frees
         * the block when it gets there (the strong share goes now).
         * Otherwise it leaves the buffer now. */
        if (s->collecting) { h->cc |= NURL_CC_FREED; h->weak--; return; }
        size_t i = (size_t)(h->cc >> NURL_CC_IDX_SHIFT);
        NurlCcRef last = s->roots[--s->len];
        if (last.h != h) {
            s->roots[i] = last;
            last.h->cc = (last.h->cc & NURL_CC_FLAGS) | ((uint64_t)i << NURL_CC_IDX_SHIFT);
        }
        h->cc &= ~(uint64_t)NURL_CC_BUFFERED;
    }
    nurl__cc_release_share(h);
}
/* The end of an outermost release: a collection asked for while it ran. */
static void nurl__rc_release_after(NurlCcState *s) {
    if (s->depth == 0 && s->urgent && !s->collecting && !nurl__cc_batch) { s->urgent = 0; nurl__cc_run(s); }
}
#ifndef __wasi__
/* A value's drop may panic (a `% Drop` of the program's). Outside a
 * recover extent that ends the process. Inside one the panic jumps past
 * nurl_rc_drop_value: the block kept the strong handles' share of `weak`
 * and was never freed, `depth` stayed raised (no cycle that holds a
 * resource was collected at once again, and the context's state leaked at
 * its end), and what waited in the deferred list was dropped by nobody
 * (AGORA-1064). So there the release is journaled, as a Vec's is: the
 * record names the block whose value is being dropped, and the panic's
 * drain finishes that block, puts `depth` back, and — for the outermost
 * release — goes on with the deferred list. */
typedef struct NurlRcRelease {
    NurlCcState *s;
    NurlCcHdr *cur;               /* its value's drop has begun; not finished */
    int depth0;                   /* `depth` where this release began */
} NurlRcRelease;
/* Finish the block in hand; the outermost release then takes the deferred
 * ones, each named in the record BEFORE its value's drop begins. */
static void nurl__rc_release_go(NurlRcRelease *r) {
    NurlCcState *s = r->s;
    for (;;) {
        if (r->cur) { NurlCcHdr *h = r->cur; r->cur = NULL; nurl__rc_finish(s, h); }
        if (r->depth0 != 0 || !s->dlen) return;
        NurlCcRef d = s->deferred[--s->dlen];
        r->cur = d.h;
        nurl__cc_drop_value(d.ops, d.h);
    }
}
static void nurl__rc_release_resume(void *rec) {
    NurlRcRelease *r = (NurlRcRelease *)rec;
    NurlPanicFrame frame;
    frame.msg = NULL;
    /* (The releases nested in this one were on the stack the panic left.) */
    r->s->depth = r->depth0 + 1;
    nurl__recover_enter(&frame);
    while (setjmp(frame.jb) != 0) nurl__vec_drain_caught(&frame);
    nurl__rc_release_go((NurlRcRelease *)rec);
    ((NurlRcRelease *)rec)->s->depth = ((NurlRcRelease *)rec)->depth0;
    /* …and what the release left for its end: a collection a destructor
     * asked for (a resource-holding cycle, a full buffer), as the release
     * that returns runs it (nurl__rc_release_after). Inside this frame: a
     * destructor that collection runs and that panics is caught here as
     * well, the collection's own release finishing from its record. */
    nurl__rc_release_after(((NurlRcRelease *)rec)->s);
    nurl__recover_leave(&frame);
}
NURL_TLS_FN static void nurl__rc_drop_value_journaled(NurlCcState *s, NurlCcHdr *h, const NurlCcOps *o) {
    NurlRcRelease r = { s, h, s->depth };
    s->depth++;
    nurl__jslot_push_slow(&r, nurl__rc_release_resume, NULL);
    nurl__cc_drop_value(o, h);
    nurl__rc_release_go(&r);
    nurl_journal_forget_slot(&r);
    s->depth--;
}
#endif
NURL_TLS_FN void nurl_rc_drop_value(void *impl, const void *ops) {
    NurlCcHdr *h = (NurlCcHdr *)impl;
    const NurlCcOps *o = (const NurlCcOps *)ops;
    NurlCcState *s = nurl__cc_state();
    if (s->depth >= NURL_RC_DROP_DEPTH) {
        if (s->dlen == s->dcap) {
            size_t nc = s->dcap ? s->dcap * 2 : 64;
            NurlCcRef *nv = (NurlCcRef *)realloc(s->deferred, nc * sizeof *nv);
            if (!nv) nurl__oom((unsigned long long)(nc * sizeof *nv));
            s->deferred = nv; s->dcap = nc;
        }
        s->deferred[s->dlen].h = h; s->deferred[s->dlen].ops = o; s->dlen++;
        return;
    }
#ifndef __wasi__
    if (__builtin_expect(NURL_TLS_LD(long long, nurl__jrnl_active) != 0, 0)) {
        nurl__rc_drop_value_journaled(s, h, o);
    } else
#endif
    {
        s->depth++;
        nurl__cc_drop_value(o, h);
        nurl__rc_finish(s, h);
        if (s->depth == 1) {
            while (s->dlen) {
                NurlCcRef r = s->deferred[--s->dlen];
                nurl__cc_drop_value(r.ops, r.h);
                nurl__rc_finish(s, r.h);
            }
        }
        s->depth--;
    }
    nurl__rc_release_after(s);
}

/* Is the block still listed with the collector (which frees it then)? */
int nurl_cc_buffered(void *impl) { return (((NurlCcHdr *)impl)->cc & NURL_CC_BUFFERED) != 0; }

/* Collect now (also what a long-running context can call between phases). */
NURL_TLS_FN void nurl_cc_collect(void) {
    NurlCcState *s = (NurlCcState *)nurl__cc;
    if (s) nurl__cc_run(s);
}

/* The process ran out of file descriptors (EMFILE / ENFILE in errno): a
 * cycle of Rc handles nobody can reach may be holding some. Collect this
 * context's cycles; 1 when a collection ran, so the caller retries the
 * open once (a resource-holding cycle closes its files at once — this is
 * the net under everything else: a file inside a closure in a cycle, a
 * cycle held by another fiber's collector is not reached). errno is
 * kept. Costs nothing on a successful open. */
int nurl_cc_collect_for_fds(void) {
    NurlCcState *s = (NurlCcState *)nurl__cc;
    if (!s || s->len == 0 || s->collecting || s->depth || nurl__cc_batch) return 0;
    nurl__cc_run(s);
    return 1;
}
int nurl_cc_reclaim_fds(void) {
    int e = errno;
    if (e != EMFILE && e != ENFILE) return 0;
    int r = nurl_cc_collect_for_fds();
    errno = e;
    return r;
}

/* The context ends (a fiber, a thread, the program): whatever cycles are
 * left are garbage now; collect until nothing more can be found. */
NURL_TLS_FN void nurl_cc_context_end(void) {
    NurlCcState *s = (NurlCcState *)nurl__cc;
    if (!s) return;
    while (s->len && !s->collecting) nurl__cc_run(s);
    if (s->collecting || s->depth) return;
    free(s->roots);
    free(s->deferred);
    free(s);
    nurl__cc = NULL;
}


/* ── executable code pages ──────────────────────────────────────────
 * The primitives a runtime-code generator (packages/nwasm's jit
 * tier) needs and the language cannot spell: a page the CPU may
 * execute, and a call through a raw address. W^X discipline: the page
 * is writable until sealed, executable after, never both. On targets
 * with no executable memory (wasm32) alloc reports failure and the
 * caller stays on its interpreter — a capability probe, not an error.
 */
/* The JIT emits x86-64, and its executable pages need a hosted mmap/
 * mprotect. Everywhere else — wasm32 (no executable memory), Windows
 * (its mmap shim is file-backed), any non-x86-64 host, and every
 * freestanding target (the unikernel/nolibc guests, __STDC_HOSTED__ == 0,
 * whose bare runtime supplies no executable-page allocator) — the
 * primitives are stubs: alloc reports failure and the runtime stays on
 * the interpreter. This keeps runtime_core.c's freestanding half from
 * pulling mmap/mprotect on targets that do not link them. */
#if defined(__wasm__) || defined(_WIN32) || !defined(__x86_64__) || (defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
void *nurl_code_alloc(long long n) { (void)n; return 0; }
long long nurl_code_seal(void *p, long long n) { (void)p; (void)n; return -1; }
long long nurl_code_open(void *p, long long n) { (void)p; (void)n; return -1; }
void nurl_code_free(void *p, long long n) { (void)p; (void)n; }
#else
#include <sys/mman.h>
void *nurl_code_alloc(long long n) {
    void *p = mmap(0, (size_t)n, PROT_READ | PROT_WRITE,
                   MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    return p == MAP_FAILED ? 0 : p;
}
long long nurl_code_seal(void *p, long long n) {
    if (mprotect(p, (size_t)n, PROT_READ | PROT_EXEC) != 0) return -1;
#if defined(__GNUC__) || defined(__clang__)
    __builtin___clear_cache((char *)p, (char *)p + n);
#endif
    return 0;
}
/* The way back: sealed pages are writable again, and not executable. */
long long nurl_code_open(void *p, long long n) {
    return mprotect(p, (size_t)n, PROT_READ | PROT_WRITE) == 0 ? 0 : -1;
}
void nurl_code_free(void *p, long long n) { if (p) munmap(p, (size_t)n); }
#endif

/* A code arena that changes while it is in use: the same n bytes mapped
 * twice, writable at the returned address and executable at *rx, so a
 * generator can add code and patch a jump without a page ever being both,
 * and without a system call per change. x86-64 keeps the instruction cache
 * coherent with stores made through another mapping. Only where memfd is
 * at hand; elsewhere 0, and the caller stays without generated code. */
#if defined(__linux__) && defined(__x86_64__) && !defined(__wasm__) && \
    !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)
#include <sys/syscall.h>
#include <unistd.h>
void *nurl_code_arena(long long n, long long *rx) {
    *rx = 0;
    if (n <= 0) return 0;
    int fd = (int)syscall(SYS_memfd_create, "nurl-code", 1L /* MFD_CLOEXEC */);
    if (fd < 0) return 0;
    void *w = MAP_FAILED, *x = MAP_FAILED;
    int rc;
    NURL__AGAIN(rc, ftruncate(fd, (off_t)n));
    if (rc == 0) {
        w = mmap(0, (size_t)n, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        x = mmap(0, (size_t)n, PROT_READ | PROT_EXEC, MAP_SHARED, fd, 0);
    }
    close(fd);
    if (w == MAP_FAILED || x == MAP_FAILED) {
        if (w != MAP_FAILED) munmap(w, (size_t)n);
        if (x != MAP_FAILED) munmap(x, (size_t)n);
        return 0;
    }
    *rx = (long long)x;
    return w;
}
void nurl_code_arena_free(void *w, long long rx, long long n) {
    if (w) munmap(w, (size_t)n);
    if (rx) munmap((void *)rx, (size_t)n);
}
#else
void *nurl_code_arena(long long n, long long *rx) { (void)n; *rx = 0; return 0; }
void nurl_code_arena_free(void *w, long long rx, long long n) { (void)w; (void)rx; (void)n; }
#endif

/* Call generated code: one pointer argument in, one word out — the
 * whole jit calling convention, so the templates stay trivial.
 *
 * UBSan's function sanitizer verifies an indirect call by reading the
 * callee's clang-emitted type hash at fn-4. A JIT entry is the first
 * byte of an mmap page — the read falls off the front of the mapping
 * and SEGVs — and generated code will never carry that hash anyway, so
 * the check can only ever fault or false-positive here. These five
 * wrappers are the only indirect calls into generated code; exempting
 * exactly them keeps the sanitizer armed everywhere else. */
#if defined(__clang__)  /* the function sanitizer is clang's alone */
#define NURL__CALL_JIT __attribute__((no_sanitize("function")))
#else
#define NURL__CALL_JIT
#endif
NURL__CALL_JIT
long long nurl_call_code(void *fn, void *a0) {
    if (!fn) return 0;
    return ((long long (*)(void *))fn)(a0);
}

/* Re-enter generated code at a byte offset from its base — the JIT's
 * resume path: a call-out returns to the interpreter, which performs the
 * guest call and re-enters the sealed code just past the call site. */
NURL__CALL_JIT
long long nurl_call_code_at(void *fn, void *a0, long long off) {
    if (!fn) return 0;
    return ((long long (*)(void *))((char *)fn + off))(a0);
}

/* The two-argument spellings: rdi = context, rsi = the caller's argument
 * slots. The self-allocating JIT entry (tier 6) reads its parameters
 * through rsi and writes its results back there, so both the first call
 * and every resume re-entry must carry the pointer. */
NURL__CALL_JIT
long long nurl_call_code2(void *fn, void *a0, void *a1) {
    if (!fn) return 0;
    return ((long long (*)(void *, void *))fn)(a0, a1);
}

NURL__CALL_JIT
long long nurl_call_code_at2(void *fn, long long off, void *a0, void *a1) {
    if (!fn) return 0;
    return ((long long (*)(void *, void *))((char *)fn + off))(a0, a1);
}

/* setjmp-guarded entry: generated code raises a trap by CALLING the
 * address from nurl_code_trap_addr with the status in the first
 * argument — the whole native call chain unwinds in one longjmp instead
 * of every frame returning and checking a status. Nested entries stack
 * through the thread-local buffer pointer. On targets with no JIT the
 * entry never runs generated code, so the stubs only have to link. */
#if defined(__wasm__)
NURL_TLS_FN long long nurl_call_code2_sj(void *fn, void *a0, void *a1) {
    (void)fn; (void)a0; (void)a1;
    return 0;
}
void *nurl_code_trap_addr(void) { return 0; }
#else
#include <setjmp.h>
static __thread jmp_buf *nurl__code_jb = NULL;

static void nurl__code_trap(long long st) {
    longjmp(*nurl__code_jb, (int)st);
}

NURL__CALL_JIT
NURL_TLS_FN long long nurl_call_code2_sj(void *fn, void *a0, void *a1) {
    if (!fn) return 0;
    jmp_buf jb;
    jmp_buf *old = nurl__code_jb;
    nurl__code_jb = &jb;
    long long rc;
    int j = setjmp(jb);
    if (j == 0) {
        ((void (*)(void *, void *))fn)(a0, a1);
        rc = 0;
    } else {
        rc = j;
    }
    nurl__code_jb = old;
    return rc;
}

void *nurl_code_trap_addr(void) { return (void *)&nurl__code_trap; }
#endif

/* ── guard-page linear memory ───────────────────────────────────────
 * A wasm32 effective address is a 32-bit index plus a 32-bit constant
 * offset: with the base of an 8 GiB PROT_NONE reservation, every
 * possible address the guest can form lands inside the reservation, so
 * generated code needs no bounds check at all — an out-of-bounds access
 * faults on a PROT_NONE page and the SIGSEGV handler converts it into
 * the same trap the explicit check would have raised, by steering the
 * faulting frame to its function's out-of-bounds stub. Growing commits
 * pages in place; the base never moves.
 *
 * Platform gate: the fault-to-trap conversion is Linux/x86-64 signal
 * plumbing, and under ASan the runtime's own SEGV reporting owns the
 * handler — everywhere else nurl_vmem_reserve reports failure and the
 * caller keeps its bounds-checked path (a capability probe, like
 * nurl_code_alloc above). */
#if defined(__SANITIZE_ADDRESS__)
#define NURL__GUARD_ASAN 1
#elif defined(__has_feature)
#if __has_feature(address_sanitizer)
#define NURL__GUARD_ASAN 1
#endif
#endif
#if defined(__linux__) && defined(__x86_64__) && !defined(_WIN32) && \
    !defined(__wasm__) && !defined(NURL__GUARD_ASAN) && \
    defined(__GLIBC__) && \
    !(defined(__STDC_HOSTED__) && __STDC_HOSTED__ == 0)

#include <signal.h>
#include <ucontext.h>
#ifndef REG_RIP /* glibc/musl expose them only under _GNU_SOURCE */
#define REG_RSP 15
#define REG_RIP 16
#define REG_ERR 19
#endif

typedef struct { unsigned long long base, end; } nurl__gmem_t;
/* `ctx`: the stub finds on its stack, from the top, the faulting
 * instruction's address, the address it could not reach, and 1 when it was
 * writing — every register is as the fault left it. Code that keeps no red
 * zone and a stack with room for a signal frame can so say exactly where it
 * was. */
typedef struct { unsigned long long base, end, stub; int ctx; } nurl__gcode_t;
#define NURL__GMEM_CAP 64
#define NURL__GCODE_CAP 65536
static nurl__gmem_t *nurl__gmems;
static nurl__gcode_t *nurl__gcodes;
static int nurl__gmem_n, nurl__gcode_n;
static volatile int nurl__guard_spin;
static int nurl__guard_installed;
static struct sigaction nurl__guard_prev;

/* A spinlock, not a mutex: the SEGV handler takes it too, and the only
 * writers (register/unregister) never fault while holding it. */
static void nurl__guard_lock(void) {
    while (__sync_lock_test_and_set(&nurl__guard_spin, 1)) {}
}
static void nurl__guard_unlock(void) { __sync_lock_release(&nurl__guard_spin); }

static void nurl__guard_handler(int sig, siginfo_t *si, void *uctx) {
    (void)sig;
    unsigned long long addr = (unsigned long long)si->si_addr;
    ucontext_t *uc = (ucontext_t *)uctx;
    unsigned long long rip = (unsigned long long)uc->uc_mcontext.gregs[REG_RIP];
    nurl__guard_lock();
    int inmem = 0;
    for (int i = 0; i < nurl__gmem_n; i++)
        if (addr >= nurl__gmems[i].base && addr < nurl__gmems[i].end) { inmem = 1; break; }
    if (inmem)
        for (int i = 0; i < nurl__gcode_n; i++)
            if (rip >= nurl__gcodes[i].base && rip < nurl__gcodes[i].end) {
                if (nurl__gcodes[i].ctx) {
                    unsigned long long *sp = (unsigned long long *)uc->uc_mcontext.gregs[REG_RSP];
                    *--sp = (unsigned long long)(uc->uc_mcontext.gregs[REG_ERR] >> 1) & 1;
                    *--sp = addr;
                    *--sp = rip;
                    uc->uc_mcontext.gregs[REG_RSP] = (long long)sp;
                }
                uc->uc_mcontext.gregs[REG_RIP] = (long long)nurl__gcodes[i].stub;
                nurl__guard_unlock();
                return;
            }
    nurl__guard_unlock();
    /* Not a guest access: put the previous handler back and return, so
     * the instruction re-faults into it — a real crash stays a crash. */
    sigaction(SIGSEGV, &nurl__guard_prev, 0);
}

void *nurl_vmem_reserve(long long span) {
    void *p = mmap(0, (size_t)span, PROT_NONE,
                   MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    return p == MAP_FAILED ? 0 : p;
}
long long nurl_vmem_commit(void *base, long long old_bytes, long long new_bytes) {
    if (new_bytes <= old_bytes) return 0;
    return mprotect((char *)base + old_bytes, (size_t)(new_bytes - old_bytes),
                    PROT_READ | PROT_WRITE) == 0 ? 0 : -1;
}
void nurl_vmem_release(void *base, long long span) {
    if (base) munmap(base, (size_t)span);
}
/* What may be done with [base + off, + len) of a reservation, whole pages:
 * 0 nothing, 1 read, 3 read and write. */
long long nurl_vmem_protect(void *base, long long off, long long len, long long how) {
    int prot = how == 0 ? PROT_NONE : how == 1 ? PROT_READ : PROT_READ | PROT_WRITE;
    if (len <= 0) return 0;
    return mprotect((char *)base + off, (size_t)len, prot) == 0 ? 0 : -1;
}
/* Give the memory behind [base + off, base + off + len) back to the host.
 * The range stays reserved with the access it had and reads as zeros. -1
 * where the host cannot promise that; nothing has changed then. */
long long nurl_vmem_discard(void *base, long long off, long long len) {
#ifdef __linux__
    return madvise((char *)base + off, (size_t)len, MADV_DONTNEED) == 0 ? 0 : -1;
#else
    (void)base; (void)off; (void)len;
    return -1;
#endif
}

/* Memory that can be seen in several places: n zero bytes behind a
 * descriptor, taken from the host page by page as they are used. -1 where
 * the host has none to give. */
long long nurl_vmem_shared(long long n) {
    int fd = (int)syscall(SYS_memfd_create, "nurl-vmem", 1L /* MFD_CLOEXEC */);
    if (fd < 0) return -1;
    int rc = -1;
    if (n > 0) NURL__AGAIN(rc, ftruncate(fd, (off_t)n));
    if (rc != 0) { close(fd); return -1; }
    return fd;
}
void nurl_vmem_shared_free(long long fd) {
    if (fd >= 0) close((int)fd);
}
/* Show [from, from + len) of such memory at [base + off, + len) of a
 * reservation, whole pages, with the access `how` of nurl_vmem_protect; with
 * fd -1 the range is a bare reservation again. */
long long nurl_vmem_map(void *base, long long off, long long len, long long fd,
                        long long from, long long how) {
    int prot = how == 0 ? PROT_NONE : how == 1 ? PROT_READ : PROT_READ | PROT_WRITE;
    if (len <= 0) return 0;
    void *at = (char *)base + off;
    void *p = fd < 0 ? mmap(at, (size_t)len, PROT_NONE,
                            MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | MAP_FIXED, -1, 0)
                     : mmap(at, (size_t)len, prot, MAP_SHARED | MAP_NORESERVE | MAP_FIXED,
                            (int)fd, (off_t)from);
    return p == at ? 0 : -1;
}

long long nurl_guard_mem_add(void *base, long long span) {
    nurl__guard_lock();
    if (!nurl__gmems) {
        nurl__gmems = malloc(NURL__GMEM_CAP * sizeof *nurl__gmems);
        nurl__gcodes = malloc(NURL__GCODE_CAP * sizeof *nurl__gcodes);
        if (!nurl__gmems || !nurl__gcodes) {
            free(nurl__gmems); free(nurl__gcodes);
            nurl__gmems = 0; nurl__gcodes = 0;
            nurl__guard_unlock();
            return -1;
        }
    }
    if (nurl__gmem_n >= NURL__GMEM_CAP) { nurl__guard_unlock(); return -1; }
    if (!nurl__guard_installed) {
        struct sigaction sa;
        memset(&sa, 0, sizeof sa);  /* zeroes sa_mask too — the empty set */
        sa.sa_sigaction = nurl__guard_handler;
        sa.sa_flags = SA_SIGINFO;
        if (sigaction(SIGSEGV, &sa, &nurl__guard_prev) != 0) {
            nurl__guard_unlock();
            return -1;
        }
        nurl__guard_installed = 1;
    }
    nurl__gmems[nurl__gmem_n].base = (unsigned long long)base;
    nurl__gmems[nurl__gmem_n].end = (unsigned long long)base + (unsigned long long)span;
    nurl__gmem_n++;
    nurl__guard_unlock();
    return 0;
}
void nurl_guard_mem_del(void *base) {
    nurl__guard_lock();
    for (int i = 0; i < nurl__gmem_n; i++)
        if (nurl__gmems[i].base == (unsigned long long)base) {
            nurl__gmems[i] = nurl__gmems[--nurl__gmem_n];
            break;
        }
    nurl__guard_unlock();
}
long long nurl_guard_code_room(void) {
    return nurl__gcode_n < NURL__GCODE_CAP ? 1 : 0;
}
static long long nurl__guard_code_add(void *code, long long len, void *stub, int ctx) {
    nurl__guard_lock();
    if (!nurl__gcodes || nurl__gcode_n >= NURL__GCODE_CAP) {
        nurl__guard_unlock();
        return -1;
    }
    nurl__gcodes[nurl__gcode_n].base = (unsigned long long)code;
    nurl__gcodes[nurl__gcode_n].end = (unsigned long long)code + (unsigned long long)len;
    nurl__gcodes[nurl__gcode_n].stub = (unsigned long long)stub;
    nurl__gcodes[nurl__gcode_n].ctx = ctx;
    nurl__gcode_n++;
    nurl__guard_unlock();
    return 0;
}
long long nurl_guard_code_add(void *code, long long len, void *stub) {
    return nurl__guard_code_add(code, len, stub, 0);
}
long long nurl_guard_code_add_ctx(void *code, long long len, void *stub) {
    return nurl__guard_code_add(code, len, stub, 1);
}
void nurl_guard_code_del(void *code) {
    nurl__guard_lock();
    for (int i = 0; i < nurl__gcode_n; i++)
        if (nurl__gcodes[i].base == (unsigned long long)code) {
            nurl__gcodes[i] = nurl__gcodes[--nurl__gcode_n];
            break;
        }
    nurl__guard_unlock();
}

#else /* no guard-page support: capability probe reports failure */

void *nurl_vmem_reserve(long long span) { (void)span; return 0; }
long long nurl_vmem_commit(void *base, long long old_bytes, long long new_bytes) {
    (void)base; (void)old_bytes; (void)new_bytes; return -1;
}
void nurl_vmem_release(void *base, long long span) { (void)base; (void)span; }
long long nurl_vmem_protect(void *base, long long off, long long len, long long how) {
    (void)base; (void)off; (void)len; (void)how; return -1;
}
long long nurl_vmem_discard(void *base, long long off, long long len) {
    (void)base; (void)off; (void)len; return -1;
}
long long nurl_vmem_shared(long long n) { (void)n; return -1; }
void nurl_vmem_shared_free(long long fd) { (void)fd; }
long long nurl_vmem_map(void *base, long long off, long long len, long long fd,
                        long long from, long long how) {
    (void)base; (void)off; (void)len; (void)fd; (void)from; (void)how; return -1;
}
long long nurl_guard_mem_add(void *base, long long span) {
    (void)base; (void)span; return -1;
}
void nurl_guard_mem_del(void *base) { (void)base; }
long long nurl_guard_code_room(void) { return 0; }
long long nurl_guard_code_add(void *code, long long len, void *stub) {
    (void)code; (void)len; (void)stub; return -1;
}
long long nurl_guard_code_add_ctx(void *code, long long len, void *stub) {
    (void)code; (void)len; (void)stub; return -1;
}
void nurl_guard_code_del(void *code) { (void)code; }

#endif /* guard-page linear memory */
