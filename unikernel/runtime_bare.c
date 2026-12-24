/*
 * NURL runtime — unikernel/runtime_bare.c   (the freestanding twin of
 * stdlib/runtime_ffi.c)
 *
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * WHAT THIS IS
 *
 * runtime_ffi.c is the half of the runtime that reaches outside the
 * process: threads, sockets, processes, signals, entropy, and the M:N
 * fiber runtime with its poll(2) reactor. All of it assumes an
 * operating system with preemptive threads. A unikernel has one vCPU
 * and no scheduler under it, so that file gets a twin rather than a
 * port — this one.
 *
 * The plan's line for this phase is short: "mutex = flag + yield loop,
 * cond = fiber wait queue, pthread_create → spawn fiber". This file is
 * that sentence made precise.
 *
 * ONE EXECUTION CONTEXT
 *
 * There is exactly one hardware context. Everything that looks
 * concurrent — NURL threads, NURL fibers — is a stackful coroutine
 * switched through stdlib/runtime_ctx.c, and a switch happens only at
 * an explicit point: yield, park, a blocking mutex/cond/join, or a
 * sleep. Nothing is preemptive, so:
 *
 *   - a critical section that never yields needs no lock at all, and
 *     `pthread_mutex_lock` on an uncontended mutex is one store;
 *   - the park/unpark race the M:N runtime spends a page of comments
 *     closing cannot occur here: nobody else is running to observe a
 *     half-suspended fiber;
 *   - and, the part worth having: **deadlock is decidable**. When no
 *     coroutine is runnable and no timer is pending and the waiter's
 *     predicate is still false, nothing in the machine can ever make
 *     it true. A hosted runtime can only hang there. This one prints
 *     what it was waiting for and dies (nurl__bare_deadlock).
 *
 * THE TWO SIDES OF EVERY BLOCKING CALL
 *
 * A blocking primitive is reached either from a fiber or from the main
 * context, and those need different mechanisms:
 *
 *   from a fiber — enqueue on the object's wait queue, mark PARKED and
 *     switch to the scheduler loop. Whoever satisfies the condition
 *     moves the fiber back to the run queue.
 *
 *   from main — main *is* the scheduler loop, so it cannot park inside
 *     itself. It drives the loop one step at a time and re-tests its
 *     predicate. No wakeup can be lost, because between the test and
 *     the step nothing else can run.
 *
 * Both appear in every blocking function below. That is deliberate
 * duplication of shape, not of logic: the alternative (queue main as a
 * pseudo-fiber) needs a context to switch to that does not exist until
 * main is already inside a switch.
 *
 * BOTTOM EDGE
 *
 * Same rule as unikernel/nolibc: everything here is portable C over a
 * handful of names that one platform file supplies — mmap/mprotect/
 * munmap for stacks, clock_gettime and nanosleep for time, getrandom
 * for entropy. On Linux those come from nolibc/syscall_linux.c; the
 * unikernel target replaces that file (stacks from the boot allocator,
 * time from the TSC, entropy from RDRAND) and keeps this one verbatim.
 *
 * WHAT IS DELIBERATELY ABSENT
 *
 * Sockets, DNS, the I/O reactor, processes and signals. They are not
 * stubbed: a program that needs them fails to LINK, and the nolibc
 * corpus runner prints the missing names. A stub that silently answers
 * "no bytes, no error" is how a missing driver becomes a bug report
 * from someone else six months later — the same rule nolibc/misc.c is
 * built on. Sockets arrive in phase A4, over the sans-IO stack in
 * stdlib/net/, not over a second syscall layer here.
 */

/* ── the platform bottom edge ─────────────────────────────────────
 * Declared rather than #included: this file compiles with
 * -ffreestanding and no system headers, which is the point. The
 * signatures match nolibc/syscall_linux.c, and the unikernel's
 * replacement for that file must match them too. */
typedef unsigned long nb_size_t;

void *mmap(void *addr, unsigned long len, int prot, int flags, int fd, long off);
int   munmap(void *p, unsigned long len);
int   mprotect(void *p, unsigned long len, int prot);
int   clock_gettime(int clk, void *ts);
int   nanosleep(const void *req, void *rem);
long long getrandom(void *buf, unsigned long len, unsigned int flags);
int  *__errno_location(void);

/* nolibc (and any hosted libc) supplies these. `struct nl_file` stays
 * incomplete on purpose — this file never looks inside a stream, and an
 * incomplete type is how you say that in C rather than spelling `void *`
 * and hoping the two declarations of `stderr` agree. */
struct nl_file;
void *calloc(nb_size_t n, nb_size_t sz);
void *realloc(void *p, nb_size_t n);
void  free(void *p);
void  nurl_panic(const char *msg);       /* runtime_core.c */
int   fprintf(struct nl_file *stream, const char *fmt, ...);
void  abort(void);
void  exit(int code);
extern struct nl_file *stderr;

/* stdlib/runtime_ctx.c — the stackful switch, shared verbatim with the
 * hosted runtime. */
typedef struct { void *sp; } nurl_ctx_t;
void nurl_ctx_init(nurl_ctx_t *ctx, void *stack, unsigned long size,
                   void (*entry)(void *), void *arg);
void nurl_ctx_switch(nurl_ctx_t *save, nurl_ctx_t *restore);
void nurl_ctx_asan_start_switch(void **fake_save, const void *bottom,
                                unsigned long size);
void nurl_ctx_asan_finish_switch(void *fake_save, const void **bottom_old,
                                 unsigned long *size_old);

/* Sanitized freestanding builds are not a thing today (ASan needs a
 * libc), but the annotation calls are no-ops when the build is not
 * sanitized, so the pairing lives here rather than being remembered
 * later — the hosted runtime learned that the hard way. */
#if defined(__has_feature)
#  if __has_feature(address_sanitizer)
#    define NURL_BARE_ASAN 1
#  endif
#endif
#if defined(__SANITIZE_ADDRESS__)
#  define NURL_BARE_ASAN 1
#endif

#define NB_PROT_READ   0x1
#define NB_PROT_WRITE  0x2
#define NB_PROT_NONE   0x0
#define NB_MAP_PRIVATE   0x02
#define NB_MAP_ANONYMOUS 0x20
#define NB_CLOCK_MONOTONIC 1

#define NB_PAGE          4096u
/* As the hosted runtime's NURL_FIBER_STACK_BYTES (agora #319): a sanitized
 * frame is several times a normal one, so a sanitized build gets four
 * times the stack. */
#ifdef NURL_BARE_ASAN
#  define NB_STACK_BYTES   (4 * 64 * 1024)
#else
#  define NB_STACK_BYTES   (64 * 1024)
#endif
#define NB_GUARD_BYTES   4096

/* ── §1  Coroutines ───────────────────────────────────────────────
 *
 * One structure serves both surfaces the corpus uses. A NURL *thread*
 * (std/thread.nu → pthread_create) and a NURL *fiber* (std/async.nu →
 * nurl_fiber_spawn) are the same object here, differing only in which
 * API created it — which is the whole point of a cooperative target:
 * there is no second kind of concurrency to implement. */

typedef enum {
    NB_RUNNABLE = 0,
    NB_RUNNING,
    NB_PARKED,
    NB_DONE
} NbState;

/* Per-coroutine recovery state — the recover-frame chain and the panic
 * journal, which runtime_core.c keeps in thread-locals. Coroutines
 * interleave on the one context, so each carries its own and the step
 * exchanges it around every switch, as runtime_ffi.c's worker loop does
 * (runtime_core.c: NurlRecoverCtx, which static-asserts the size). */
#include "../stdlib/nurl_rctx.h"  /* NURL_RCTX_WORDS: the one definition */
void nurl__rctx_swap(void *ctx);
void nurl__rctx_release(void *ctx);

typedef struct NbCoro NbCoro;
typedef struct NbRwHolder NbRwHolder;
struct NbCoro {
    nurl_ctx_t   ctx;
    void        *stack_base;      /* mmap origin: guard page + usable  */
    unsigned long stack_total;
    void        *stack_lo;        /* usable region                     */
    unsigned long stack_usable;
    void        *fake_stack;      /* ASan, parked across a switch      */
    void       (*fn)(void *);
    void        *env;
    NbState      state;
    NbCoro      *next;            /* run queue OR one wait queue       */
    NbCoro      *tnext;           /* timer list — a distinct list, so a
                                   * sleeping coroutine is never on two
                                   * lists through the same pointer    */
    long long    wake_at_ms;
    NbCoro     **cond_head;       /* in a condvar's wait queue: which,  */
    NbCoro     **cond_tail;       /* so that a deadline takes it off    */
    int          joinable;        /* survives DONE until joined        */
    int          finished;        /* body returned                     */
    NbCoro      *joiners;         /* coroutines blocked in join, via
                                   * ->next; a coroutine is on exactly
                                   * one such list at a time           */
    void        *pending_unlock;  /* NbMutex* released after swap-out  */
    int          last_park_result;
#ifdef NURL_SIM
    unsigned long long sim_id;    /* creation number: the trace's name for it */
#endif
    /* nurl_fiber_park_io_with_mutex_ms: a socket wait that a
     * nurl_fiber_wake ends too (io_woken, set only while io_wakeable). */
    int          io_wakeable;
    int          io_woken;
    int          wake_pending;    /* an unpark that arrived before the
                                   * park — consumed by the next park   */
    int          owns_env;        /* free env after the body returns    */
    int          is_fiber;        /* spawned through the fiber API: what
                                   * runtime_run waits for (threads are
                                   * not — as in the hosted runtime)    */
    int          started;         /* it has run: something may name it  */
    unsigned long long run;       /* a fiber's run of the runtime (nb_over) */
    NbCoro      *joined_prev;     /* among the fibers somebody joins    */
    NbCoro      *joined_next;     /* (nb_joined)                        */
    int          rw_want;         /* in an rwlock's queue: what for (§9b);
                                   * 0 once an unlock has granted it    */
    NbRwHolder  *rwh;             /* the RwLocked locks it reads (§9b),
                                   * allocated on its first             */
    void        *locals;          /* the context-local values it carries
                                   * (runtime_context.c), NULL: none  */
    void        *rctx[NURL_RCTX_WORDS];  /* recover chain + journal    */
};

/* An owned closure environment is a copy the spawn made with
 * nurl_closure_own_copy — one that owns what the spawner's env only
 * viewed (a String copied, a handle shared: h204) — and
 * nurl_closure_drop releases it with everything it captured
 * (runtime_core.c, docs/MEMORY.md §7.4). Declared rather than included
 * because this file has no libc to include it from. */
extern void *nurl_closure_own_copy(void *env);
extern void  nurl_closure_drop(void *env);

/* What each coroutine carries for the library. */
#include "../stdlib/runtime_context.c"
#include "../stdlib/runtime_end.c"

/* Defined in §8 — named here because §7's scheduler step performs the
 * parked-with-mutex handoff. A forward declaration, not an `extern`
 * buried inside a function body: the latter hides a file-scope
 * dependency in a place no reader looks. */
void nurl__bare_mutex_release(void *m);

/* Scheduler state. One global set, because there is one scheduler. */
static NbCoro   *nb_rq_head, *nb_rq_tail;
static NbCoro   *nb_timers;            /* sorted ascending by wake_at   */
static nurl_ctx_t nb_loop_ctx;         /* the main context, mid-step    */
static NbCoro   *nb_current;           /* NULL ⇒ running on main        */
static long long nb_live;              /* spawned and not yet reaped    */
static long long nb_fibers_live;       /* …of which spawned as fibers   */
static NbCoro   *nb_drain_waiters;     /* coroutines in runtime_run, via
                                        * ->next, until no fiber is live */
static int       nb_initialized;
static NbCoro   *nb_joined;            /* fibers coroutines join, via
                                        * ->joined_next                 */
static int       nb_stopped;           /* a stop, and no spawn since    */

/* A fiber belongs to the run of the runtime it was spawned in. A stop ends
 * the run, and with it every fiber that has not ended, where it stands:
 * whatever finds one of them later — a wait queue, a timer, a waker, a join
 * — passes it by, as the hosted runtime does (nurl__fiber_over). A thread is
 * a coroutine here too, and no stop of the fiber runtime ends one. */
static unsigned long long nb_run;
static int nb_over(const NbCoro *c) { return c->is_fiber && c->run != nb_run; }

/* Coroutines allocated minus coroutines freed. There is no LSan in a
 * world with no libc, so the runtime keeps the one number a leak would
 * move: a program that has shut its runtime down and still shows a
 * non-zero count has stranded a 64 KB stack somewhere. sched_gate
 * asserts it returns to zero, which is what turns "detach forgot to
 * reclaim an already-finished thread" from an invisible leak into a
 * failing test. */
long long nurl__bare_live_coros;

#ifdef NURL_BARE_ASAN
static const void   *nb_loop_lo;
static unsigned long nb_loop_size;
#endif

/* ── §2  Time ─────────────────────────────────────────────────────── */

struct nb_timespec { long tv_sec; long tv_nsec; };

static long long nb_now_ms(void) {
    struct nb_timespec ts = { 0, 0 };
    clock_gettime(NB_CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000LL + (long long)ts.tv_nsec / 1000000LL;
}

static void nb_sleep_ms(long long ms) {
    if (ms <= 0) return;
    struct nb_timespec req;
    req.tv_sec  = (long)(ms / 1000);
    req.tv_nsec = (long)((ms % 1000) * 1000000L);
    nanosleep(&req, 0);
}

/* ── §3  Diagnosis ────────────────────────────────────────────────
 *
 * The one thing a cooperative runtime can say that a preemptive one
 * cannot. Reached only when the run queue is empty, no timer is armed,
 * and somebody is still waiting — a state from which no sequence of
 * events leads anywhere. Naming the primitive is most of the debugging:
 * "deadlock: mutex_lock" and "deadlock: cond_wait" are different bugs.
 */
static void nurl__bare_deadlock(const char *what) {
    fprintf(stderr,
            "nurl: deadlock in %s — no coroutine is runnable, no timer is "
            "pending, and the waited-for condition is still false\n", what);
    abort();
}

/* ── §4  Run queue and timers ─────────────────────────────────────── */

static void nb_rq_push(NbCoro *c) {
    c->next = 0;
    if (nb_rq_tail) nb_rq_tail->next = c;
    else            nb_rq_head = c;
    nb_rq_tail = c;
}

/* At the head: an admitted waiter (nurl_bare_unpark_admit) runs next. */
static void nb_rq_push_front(NbCoro *c) {
    c->next = nb_rq_head;
    nb_rq_head = c;
    if (!nb_rq_tail) nb_rq_tail = c;
}

#ifdef NURL_SIM
/* A simulation (build_nolibc.sh --sim, unikernel/nolibc/sim.c) picks the
 * next coroutine with the seed's stream instead of taking the head: FIFO
 * is one order the program must survive, not the only one, and a seed
 * names the order it ran in so a failure replays exactly (agora #260).
 * Admission's front-of-queue push is an ordering preference, so under a
 * seed it is one more candidate. */
unsigned long nurl__sim_pick(unsigned long n);
void          nurl__sim_note(unsigned long long id);

static NbCoro *nb_rq_pop(void) {
    if (!nb_rq_head) return 0;
    unsigned long n = 0;
    for (NbCoro *q = nb_rq_head; q; q = q->next) n++;
    unsigned long k = nurl__sim_pick(n);
    NbCoro *prev = 0, *c = nb_rq_head;
    while (k-- > 0) { prev = c; c = c->next; }
    if (prev) prev->next = c->next;
    else      nb_rq_head = c->next;
    if (nb_rq_tail == c) nb_rq_tail = prev;
    c->next = 0;
    nurl__sim_note(c->sim_id);
    return c;
}
#else
static NbCoro *nb_rq_pop(void) {
    NbCoro *c = nb_rq_head;
    if (!c) return 0;
    nb_rq_head = c->next;
    if (!nb_rq_head) nb_rq_tail = 0;
    c->next = 0;
    return c;
}
#endif

static void nb_timer_add(NbCoro *c, long long at) {
    c->wake_at_ms = at;
    NbCoro **pp = &nb_timers;
    while (*pp && (*pp)->wake_at_ms <= at) pp = &(*pp)->tnext;
    c->tnext = *pp;
    *pp = c;
}

/* Move every expired timer back to the run queue. Returns how many. */
/* Take `c` off the timer list, if it is on it. Needed the moment a
 * coroutine can be woken by something OTHER than its own deadline: a
 * wake that only pushed it to the run queue would leave it on the timer
 * list too, and the later expiry would push it a SECOND time — one
 * coroutine on the run queue twice, which is the same object running in
 * two places as far as the scheduler is concerned. */
static void nb_timer_remove(NbCoro *c) {
    NbCoro **pp = &nb_timers;
    while (*pp) {
        if (*pp == c) { *pp = c->tnext; c->tnext = 0; return; }
        pp = &(*pp)->tnext;
    }
}

/* Take `c` out of the condvar's queue it waits in, if it waits in one.
 * Whatever wakes it but a signal, its deadline or an unpark, has to: the run
 * queue it goes on next uses the same link. */
static void nb_cond_leave(NbCoro *c) {
    if (!c->cond_head) return;
    NbCoro *prev = 0;
    for (NbCoro *q = *c->cond_head; q; prev = q, q = q->next) {
        if (q != c) continue;
        if (prev) prev->next = c->next;
        else      *c->cond_head = c->next;
        if (*c->cond_tail == c) *c->cond_tail = prev;
        break;
    }
    c->next = 0;
    c->cond_head = c->cond_tail = 0;
}

static int nb_timers_expire(long long now) {
    int n = 0;
    while (nb_timers && nb_timers->wake_at_ms <= now) {
        NbCoro *c = nb_timers;
        nb_timers = c->tnext;
        c->tnext = 0;
        nb_cond_leave(c);
        c->last_park_result = 0;      /* timeout, per the reactor ABI */
        c->state = NB_RUNNABLE;
        nb_rq_push(c);
        n++;
    }
    return n;
}

/* ── §5  Switching ────────────────────────────────────────────────── */

static void nb_swap_to_loop(NbCoro *c) {
#ifdef NURL_BARE_ASAN
    nurl_ctx_asan_start_switch(&c->fake_stack, nb_loop_lo, nb_loop_size);
#endif
    nurl_ctx_switch(&c->ctx, &nb_loop_ctx);
#ifdef NURL_BARE_ASAN
    nurl_ctx_asan_finish_switch(c->fake_stack, &nb_loop_lo, &nb_loop_size);
#endif
}

#ifdef NURL_BARE_ASAN
static void *nb_loop_fake;      /* the main context's fake stack */
#endif

static void nb_swap_to_coro(NbCoro *c) {
#ifdef NURL_BARE_ASAN
    nurl_ctx_asan_start_switch(&nb_loop_fake, c->stack_lo, c->stack_usable);
#endif
    nurl_ctx_switch(&nb_loop_ctx, &c->ctx);
#ifdef NURL_BARE_ASAN
    nurl_ctx_asan_finish_switch(nb_loop_fake, 0, 0);
#endif
}

/* Park the running coroutine. Callers have already put it on whatever
 * queue will wake it (or on none, for a join whose target wakes it). */
static void nb_park(void) {
    NbCoro *c = nb_current;
    c->state = NB_PARKED;
    nb_swap_to_loop(c);
}

/* ── §6  Coroutine lifecycle ──────────────────────────────────────── */

/* No signal ends a program here (runtime_end.c). */
void nurl__end_watch(void) {}

/* The running context's local values: the coroutine's, or the main
 * context's. */
void **nurl__locals_home(void) {
    static void *on_main;
    return nb_current ? &nb_current->locals : &on_main;
}

static void nb_entry(void *arg) {
    NbCoro *c = (NbCoro *)arg;
#ifdef NURL_BARE_ASAN
    nurl_ctx_asan_finish_switch(0, &nb_loop_lo, &nb_loop_size);
#endif
    if (c->fn) c->fn(c->env);
    /* Same point in the lifecycle as runtime_ffi.c's fiber body: after
     * the body returns and before anything can observe the coroutine as
     * done. A fiber spawned per connection captures its connection in a
     * heap environment nobody else holds, so "nobody frees it" is one
     * leak per request. */
    if (c->owns_env && c->env) { nurl_closure_drop(c->env); c->env = 0; }
    nurl__context_ended();
    c->finished = 1;
    c->state = NB_DONE;
#ifdef NURL_BARE_ASAN
    nurl_ctx_asan_start_switch(0, nb_loop_lo, nb_loop_size);
#endif
    nurl_ctx_switch(&c->ctx, &nb_loop_ctx);   /* never resumed */
    abort();                                  /* unreachable  */
}

/* The real size of what nurl__rctx_swap exchanges with c->rctx, from
 * runtime_core.c, which this file is compiled apart from. */
extern const unsigned long nurl__rctx_bytes;

/* A coroutine of `fn` on `env`, 0 when there is no room for one. One that
 * owns `env` (`owns`: a closure's environment) drops it then, and begins with
 * a copy of the local values the running context carries, made first: a panic
 * in a copy hook of the program's then leaves nothing else behind. */
static NbCoro *nb_coro_new(void *fn, void *env, int owns, int joinable) {
    void *locals = owns ? nurl__locals_for_new(env) : 0;
    /* A slot smaller than the state is a heap overrun at every switch
     * inside a recover extent, seen only now and then (agora #880): stop
     * at the first coroutine instead, every run. */
    if (nurl__rctx_bytes > sizeof(((NbCoro *)0)->rctx)) {
        fprintf(stderr, "nurl: the coroutine's recovery slot (%lu bytes) is smaller than "
                        "runtime_core.c's NurlRecoverCtx (%lu bytes): NURL_RCTX_WORDS, nurl_rctx.h\n",
                (unsigned long)sizeof(((NbCoro *)0)->rctx), nurl__rctx_bytes);
        abort();
    }
    NbCoro *c = (NbCoro *)calloc(1, sizeof(NbCoro));
    if (!c) { nurl__unstarted_drop(locals, owns ? env : 0); return 0; }
#ifdef NURL_SIM
    static unsigned long long sim_next_id;
    c->sim_id = ++sim_next_id;
#endif

    unsigned long guard  = (NB_GUARD_BYTES + NB_PAGE - 1) / NB_PAGE * NB_PAGE;
    unsigned long usable = (NB_STACK_BYTES + NB_PAGE - 1) / NB_PAGE * NB_PAGE;
    unsigned long total  = guard + usable;

    void *base = mmap(0, total, NB_PROT_READ | NB_PROT_WRITE,
                      NB_MAP_PRIVATE | NB_MAP_ANONYMOUS, -1, 0);
    if (!base || base == (void *)-1) { free(c); nurl__unstarted_drop(locals, owns ? env : 0); return 0; }
    /* A guard page costs one syscall and turns the most common fiber
     * bug — stack overflow — from silent heap corruption into a fault
     * at the instruction that did it. Worth it even here, where a
     * SIGSEGV is all the diagnosis available. */
    if (mprotect(base, guard, NB_PROT_NONE) != 0) {
        /* Not "no coroutine, quietly". A caller that gets 0 back from
         * `nurl_fiber_spawn` runs nothing, reports success and prints
         * zeroes — the exact silent-wrong-answer shape the async docs
         * once promised as a graceful degradation and this project has
         * now hit twice. A platform that cannot arm a guard page says
         * so, once, and stops. */
        fprintf(stderr, "nurl: cannot arm a coroutine guard page — this "
                        "target has no page protection, and a fiber "
                        "without one corrupts its neighbour on overflow\n");
        abort();
    }

    c->stack_base   = base;
    c->stack_total  = total;
    c->stack_lo     = (char *)base + guard;
    c->stack_usable = usable;
    c->fn           = (void (*)(void *))fn;
    c->env          = env;
    c->state        = NB_RUNNABLE;
    c->joinable     = joinable;
    c->owns_env     = owns;
    c->locals       = locals;
    nurl_ctx_init(&c->ctx, c->stack_lo, usable, nb_entry, c);
    nurl__bare_live_coros++;
    return c;
}

static void nb_rw_holder_free(NbRwHolder *h);

static void nb_coro_free(NbCoro *c) {
    if (!c) return;
    nurl__rctx_release(c->rctx);
    nb_rw_holder_free(c->rwh);
    if (c->stack_base) munmap(c->stack_base, c->stack_total);
    free(c);
    nurl__bare_live_coros--;
}

/* A fiber a stop abandoned, with no handle left to it. One that never ran
 * is known to nobody, and goes back with what its closure holds. One that
 * did stays where it stands: what it waits for may name it, and what its
 * frames own cannot be dropped from here. (A destructor that panics leaves
 * the rest to the panic's drain.) */
static void nb_abandoned_slot(void *slot);
static void nb_abandoned_free(NbCoro *c) {
    if (c->started) return;
    nurl_journal_push_drop2(&c, 0, nb_abandoned_slot);
    void *env = c->owns_env ? c->env : 0;
    c->env = 0;
    nurl_closure_drop(env);
    void *locals = c->locals;
    c->locals = 0;
    nurl_locals_drop(locals);
    nurl_journal_forget_slot(&c);
    nb_coro_free(c);
}
static void nb_abandoned_slot(void *slot) { nb_abandoned_free(*(NbCoro **)slot); }

/* …and a list of them. */
static void nb_abandoned_free_all(void *list) {
    NbCoro **over = (NbCoro **)list;
    nurl_journal_push_drop2(over, 0, nb_abandoned_free_all);
    while (*over) {
        NbCoro *c = *over;
        *over = c->next;
        c->next = 0;
        nb_abandoned_free(c);
    }
    nurl_journal_forget_slot(over);
}

/* The running coroutine's usable stack, or 0 on the main context.
 * Exported for unikernel/tests/sched_gate.c, which needs an address it
 * can prove is below the stack in order to show the guard page is
 * armed. Without it the "no guard page" mutation is unobservable: the
 * overflow runs off the bottom of the mapping and faults anyway, so the
 * test cannot tell a guarded stack from an unguarded one that happened
 * to have nothing below it. */
void *nurl__bare_stack_lo(void) {
    return nb_current ? nb_current->stack_lo : 0;
}

/* A fiber ended: runtime_run's waiters go on once none is left. */
static void nb_wake_drainers(void);
static void nb_fiber_ended(void) {
    if (--nb_fibers_live > 0) return;
    nb_wake_drainers();
}

/* (Threads, all of them: runtime_run in a fiber panics.) */
static void nb_wake_drainers(void) {
    NbCoro *w = nb_drain_waiters;
    nb_drain_waiters = 0;
    while (w) {
        NbCoro *n = w->next;
        w->next = 0;
        w->state = NB_RUNNABLE;
        nb_rq_push(w);
        w = n;
    }
}

/* Wake everything blocked in join() on `c`. */
static void nb_wake_joiners(NbCoro *c) {
    NbCoro *j = c->joiners;
    if (!j) return;
    c->joiners = 0;
    if (c->joined_prev) c->joined_prev->joined_next = c->joined_next;
    else                nb_joined = c->joined_next;
    if (c->joined_next) c->joined_next->joined_prev = c->joined_prev;
    while (j) {
        NbCoro *n = j->next;
        j->next = 0;
        if (!nb_over(j)) { j->state = NB_RUNNABLE; nb_rq_push(j); }
        j = n;
    }
}

/* ── §7  The scheduler step ───────────────────────────────────────
 *
 * The whole scheduler. Returns 1 if it made progress (ran a coroutine
 * or expired a timer), 0 if there is nothing left that could ever
 * happen — which is what makes deadlock detectable rather than a hang.
 *
 * Only the main context may call this: it switches through
 * nb_loop_ctx, and a coroutine calling it would overwrite the very
 * context it must return through. Everything that could block from
 * inside a coroutine parks instead. */
/* `budget_ms` bounds the IDLE SLEEP: -1 = sleep until the next timer,
 * 0 = do not sleep at all, N = sleep at most N ms.
 *
 * The bound exists because the machine's idle branch used to sleep until
 * the next COROUTINE timer, whoever was asking. A caller with a sooner
 * deadline of its own — the main context waiting 300 ms, or a socket
 * wait that has readiness to re-check — was put to sleep for as long as
 * some other coroutine's park lasted. Measured: a reader parked for a
 * second, and main's 300 ms sleep returned a second later, so the write
 * it was about to make arrived after the reader had already timed out.
 * The whole exchange then failed by the reader's own deadline, which is
 * how a timed park could break what an infinite one did not. */
static int nb_step_bounded(long long budget_ms) {
    /* A DUE timer is work, whether or not anything else is runnable.
     *
     * Expiring timers only in the idle branch below made `sleep_ms(50)`
     * mean "50 ms, or until the machine goes idle, whichever is LATER"
     * — and a coroutine that polls (`while (!ready) yield;`) keeps the
     * run queue non-empty forever, so every sleeping coroutine sleeps
     * forever with it. The hosted runtime cannot have this bug: its
     * timers are checked by the reactor thread, which the OS schedules
     * whatever the workers are doing. Here the schedule is the whole
     * runtime, so the check has to be here.
     *
     * Found through the socket layer — a fiber blocked in accept polls
     * while the client fiber sleeps 50 ms before connecting, and the
     * two starved each other into a hang that looked like a socket
     * deadlock and was not. */
    if (nb_timers) {
        long long tnow = nb_now_ms();
        if (nb_timers->wake_at_ms <= tnow && nb_timers_expire(tnow) > 0) return 1;
    }
    NbCoro *c = nb_rq_pop();
    if (!c) {
        if (!nb_timers) return 0;
        long long now = nb_now_ms();
        if (nb_timers->wake_at_ms > now) {
            /* Nothing runnable and the earliest wake-up is in the
             * future: this is the only place the machine is allowed to
             * be idle, and the only place a real sleep is correct — for
             * no longer than the caller's own budget. */
            long long wait = nb_timers->wake_at_ms - now;
            if (budget_ms >= 0 && wait > budget_ms) wait = budget_ms;
            if (wait > 0) nb_sleep_ms(wait);
            now = nb_now_ms();
        }
        return nb_timers_expire(now) > 0;
    }

    c->state = NB_RUNNING;
    c->started = 1;
    nb_current = c;
    nurl__rctx_swap(c->rctx);
    nb_swap_to_coro(c);
    nurl__rctx_swap(c->rctx);
    nb_current = 0;

    if (c->state == NB_DONE) {
        nb_wake_joiners(c);
        nb_live--;
        if (c->is_fiber) nb_fiber_ended();
        if (!c->joinable) nb_coro_free(c);
        /* joinable: the joiner frees it, so the handle stays valid */
    } else if (c->state == NB_PARKED) {
        /* The cond_wait handoff: release the caller's mutex only after
         * the switch has completed. Under one context nothing can
         * observe the gap, but doing it here keeps the shape identical
         * to the hosted runtime, where it is load-bearing — and keeps
         * the two files readable side by side. */
        void *pm = c->pending_unlock;
        c->pending_unlock = 0;
        if (pm) nurl__bare_mutex_release(pm);
    } else {
        c->state = NB_RUNNABLE;
        nb_rq_push(c);
    }
    return 1;
}

/* The unbounded step: sleep until the next timer if there is nothing to
 * do. What `runtime_run`, `join` and `chan_recv` want — they have no
 * deadline of their own. */
static int nurl__bare_step(void) { return nb_step_bounded(-1); }

/* Depth of nb_drive_until: non-zero means the MAIN context is parked
 * inside the scheduler waiting for a predicate, and will do no further
 * application work until a coroutine or a timer satisfies it. A
 * coroutine that is itself waiting needs this to tell "yielding lets
 * main get on with its work" from "yielding hands control to a context
 * that is only going to hand it straight back" — see nurl_bare_blocked. */
static int nb_drive_depth;

/* Drive the scheduler until `pred(arg)` holds. Main context only. */
static void nb_drive_until(int (*pred)(void *), void *arg, const char *what) {
    nb_drive_depth++;
    while (!pred(arg)) {
        if (!nurl__bare_step()) { nb_drive_depth--; nurl__bare_deadlock(what); return; }
    }
    nb_drive_depth--;
}

/* ── §8  Mutexes ──────────────────────────────────────────────────
 *
 * Laid out to fit inside whatever `nurl_native_sizeof("pthread_mutex_t")`
 * reported to the NURL side (cell.nu allocates that many bytes), and to
 * be VALID WHEN ZEROED, because PTHREAD_MUTEX_INITIALIZER is a zeroed
 * struct and code that uses it never calls pthread_mutex_init. Zero =
 * unlocked, empty wait queue, which is exactly the initial state. */
typedef struct NbMutex {
    int      locked;
    int      pad;
    NbCoro  *wq_head;
    NbCoro  *wq_tail;
} NbMutex;

/* The NURL side sizes its Cell from nurl_native_sizeof("pthread_mutex_t"),
 * which runtime_core.c answers from the C compiler's own <pthread.h> —
 * 40 bytes for glibc/x86_64, 48 for pthread_cond_t, 8 for pthread_t.
 * These bounds are what makes overwriting the caller's allocation
 * impossible; unikernel/tests/pthread_layout.c is the gate that checks
 * them against the real header rather than against this comment. */
_Static_assert(sizeof(NbMutex) <= 40, "NbMutex must fit a pthread_mutex_t");

static void nb_wq_push(NbCoro **head, NbCoro **tail, NbCoro *c) {
    c->next = 0;
    if (*tail) (*tail)->next = c;
    else       *head = c;
    *tail = c;
}

/* The first of a wait queue that can still be woken; the fibers a stop
 * abandoned in it go off its front. */
static NbCoro *nb_wq_head(NbCoro **head, NbCoro **tail) {
    while (*head && nb_over(*head)) {
        NbCoro *c = *head;
        *head = c->next;
        if (!*head) *tail = 0;
        c->next = 0;
    }
    return *head;
}

static NbCoro *nb_wq_pop(NbCoro **head, NbCoro **tail) {
    NbCoro *c = nb_wq_head(head, tail);
    if (!c) return 0;
    *head = c->next;
    if (!*head) *tail = 0;
    c->next = 0;
    return c;
}

/* Hand the mutex to the next waiter, or leave it free. Shared by
 * pthread_mutex_unlock and the parked-with-mutex handoff in §7. */
void nurl__bare_mutex_release(void *mp) {
    NbMutex *m = (NbMutex *)mp;
    if (!m) return;
    m->locked = 0;
    NbCoro *w = nb_wq_pop(&m->wq_head, &m->wq_tail);
    if (w) { w->state = NB_RUNNABLE; nb_rq_push(w); }
}

static int nb_mutex_free_pred(void *mp) { return !((NbMutex *)mp)->locked; }

int pthread_mutex_init(void *mp, void *attr) {
    (void)attr;
    NbMutex *m = (NbMutex *)mp;
    if (!m) return 22;                       /* EINVAL */
    m->locked = 0; m->pad = 0;
    m->wq_head = m->wq_tail = 0;
    return 0;
}

int pthread_mutex_lock(void *mp) {
    NbMutex *m = (NbMutex *)mp;
    if (!m) return 22;
    if (nb_current) {
        while (m->locked) {
            nb_wq_push(&m->wq_head, &m->wq_tail, nb_current);
            nb_park();
            /* Woken by a release — but re-test, because main may have
             * taken the mutex in between. */
        }
    } else {
        nb_drive_until(nb_mutex_free_pred, m, "mutex_lock");
    }
    m->locked = 1;
    return 0;
}

int pthread_mutex_trylock(void *mp) {
    NbMutex *m = (NbMutex *)mp;
    if (!m) return 22;
    if (m->locked) return 16;                /* EBUSY */
    m->locked = 1;
    return 0;
}

int pthread_mutex_unlock(void *mp) {
    if (!mp) return 22;
    nurl__bare_mutex_release(mp);
    return 0;
}

int pthread_mutex_destroy(void *mp) {
    NbMutex *m = (NbMutex *)mp;
    if (!m) return 22;
    if (nb_wq_head(&m->wq_head, &m->wq_tail)) return 16;   /* EBUSY — waiters remain */
    m->locked = 0;
    return 0;
}

/* ── §9  Condition variables ──────────────────────────────────────
 *
 * Fiber waiters queue; the main context cannot queue (§ header), so it
 * watches a sequence number instead. Snapshot-then-drive is race-free
 * for the same reason everything else here is: between the snapshot and
 * the first scheduler step, nothing runs. */
typedef struct NbCond {
    NbCoro            *wq_head;
    NbCoro            *wq_tail;
    unsigned long long seq;          /* bumped for a waiting main only */
    int                main_waiters;
    int                pad;
} NbCond;

_Static_assert(sizeof(NbCond)  <= 48, "NbCond must fit a pthread_cond_t");
_Static_assert(sizeof(NbCoro *) <= 8, "pthread_t must hold a coroutine handle");

/* Published so unikernel/tests/pthread_layout.c can compare them with
 * the real <pthread.h> instead of with the numbers in the comment
 * above. A build that cannot include pthread.h cannot check itself —
 * which is exactly the position the unikernel target will be in, so the
 * check has to happen on the host, from the outside. */
const unsigned long nurl__bare_sizeof_mutex = sizeof(NbMutex);
const unsigned long nurl__bare_sizeof_cond  = sizeof(NbCond);
const unsigned long nurl__bare_sizeof_coro  = sizeof(NbCoro *);

int pthread_cond_init(void *cp, void *attr) {
    (void)attr;
    NbCond *c = (NbCond *)cp;
    if (!c) return 22;
    c->wq_head = c->wq_tail = 0;
    c->seq = 0;
    c->main_waiters = 0;
    c->pad = 0;
    return 0;
}

int pthread_cond_destroy(void *cp) {
    NbCond *c = (NbCond *)cp;
    if (!c) return 22;
    if (nb_wq_head(&c->wq_head, &c->wq_tail) || c->main_waiters) return 16;   /* EBUSY */
    return 0;
}

typedef struct { NbCond *c; unsigned long long seq; } NbCondWatch;
static int nb_cond_fired(void *wp) {
    NbCondWatch *w = (NbCondWatch *)wp;
    return w->c->seq != w->seq;
}

/* The running coroutine waits for a signal, `ms` milliseconds at most (< 0:
 * no bound), with `m` released on the far side of the switch — see §7.
 * 1 signalled, 0 the deadline passed. */
static int nb_cond_park(NbCond *c, NbMutex *m, long long ms) {
    NbCoro *self = nb_current;
    nb_wq_push(&c->wq_head, &c->wq_tail, self);
    self->cond_head = &c->wq_head;
    self->cond_tail = &c->wq_tail;
    self->last_park_result = 0;
    if (ms >= 0) nb_timer_add(self, nb_now_ms() + ms);
    self->pending_unlock = m;
    nb_park();
    return self->last_park_result;
}

/* A signal's half: off the timers too, and to run. */
static void nb_cond_wake(NbCoro *w) {
    w->cond_head = w->cond_tail = 0;
    nb_timer_remove(w);
    w->last_park_result = 1;
    w->state = NB_RUNNABLE;
    nb_rq_push(w);
}

int pthread_cond_wait(void *cp, void *mp) {
    NbCond  *c = (NbCond *)cp;
    NbMutex *m = (NbMutex *)mp;
    if (!c || !m) return 22;

    if (nb_current) {
        nb_cond_park(c, m, -1);
        return pthread_mutex_lock(m);
    }
    NbCondWatch w;
    w.c = c;
    w.seq = c->seq;
    c->main_waiters++;
    nurl__bare_mutex_release(m);
    nb_drive_until(nb_cond_fired, &w, "cond_wait");
    c->main_waiters--;
    return pthread_mutex_lock(m);
}

int pthread_cond_signal(void *cp) {
    NbCond *c = (NbCond *)cp;
    if (!c) return 22;
    NbCoro *w = nb_wq_pop(&c->wq_head, &c->wq_tail);
    if (w) {
        nb_cond_wake(w);
    } else if (c->main_waiters) {
        c->seq++;
    }
    return 0;
}

int pthread_cond_broadcast(void *cp) {
    NbCond *c = (NbCond *)cp;
    if (!c) return 22;
    NbCoro *w;
    while ((w = nb_wq_pop(&c->wq_head, &c->wq_tail)) != 0) nb_cond_wake(w);
    if (c->main_waiters) c->seq++;
    return 0;
}

/* cond_wait_ms (stdlib/std/thread.nu): 1 signalled, 0 timed out. A
 * coroutine is on the condvar's queue and on the timer list, and leaves
 * both with whichever wakes it. Main runs whatever is runnable until the
 * signal or the deadline, sleeping only when nothing is, as
 * nurl_fiber_sleep_ms does. */
int nurl_cond_wait_ms(void *cp, void *mp, long long ms) {
    NbCond  *c = (NbCond *)cp;
    NbMutex *m = (NbMutex *)mp;
    if (!c || !m) return 0;
    if (ms < 0) return pthread_cond_wait(cp, mp) == 0;
    if (nb_current) {
        int woken = nb_cond_park(c, m, ms);
        pthread_mutex_lock(m);
        return woken;
    }
    unsigned long long seq = c->seq;
    long long deadline = nb_now_ms() + ms;
    int fired = 0;
    c->main_waiters++;
    nurl__bare_mutex_release(m);
    for (;;) {
        if (c->seq != seq) { fired = 1; break; }
        long long now = nb_now_ms();
        if (now >= deadline) break;
        if (!nb_step_bounded(deadline - now)) {
            long long left = deadline - nb_now_ms();
            if (left > 0) nb_sleep_ms(left);
        }
    }
    c->main_waiters--;
    pthread_mutex_lock(m);
    return fired;
}

/* std/thread.nu's Cond. On the hosted runtime it is a condvar a fiber
 * can wait on without stopping its worker (runtime_ffi.c §19,
 * nurl_fcond_*); here every condvar already is — a coroutine parks on
 * its queue — so the Cond is one, at the front of the larger block the
 * NURL side sizes from nurl_native_sizeof("nurl_fcond_t"). */
int nurl_fcond_init(void *cp)                            { return pthread_cond_init(cp, 0); }
int nurl_fcond_destroy(void *cp)                         { return pthread_cond_destroy(cp); }
int nurl_fcond_wait_ms(void *cp, void *mp, long long ms) { return nurl_cond_wait_ms(cp, mp, ms); }
int nurl_fcond_signal(void *cp)                          { return pthread_cond_signal(cp); }
int nurl_fcond_broadcast(void *cp)                       { return pthread_cond_broadcast(cp); }

/* ── §9b  Reader-writer locks (stdlib/std/rwlock.nu) ──────────────
 *
 * runtime_ffi.c §19b's nurl_rwlock_* on the cooperative scheduler, with
 * its semantics: many readers or one writer; a second read guard of a
 * lock its holder already reads is counted, not taken again; asking for
 * a lock its holder already has (for writing, or for reading and then
 * for writing) panics with the hosted message instead of waiting for
 * itself; the try forms take the lock only when that needs no waiting.
 *
 * A holder is the running coroutine or the main context. Waiters queue
 * in arrival order, and an unlock lets in what the head of the queue can
 * have: one writer, or the run of readers up to the next writer. It
 * grants for them: a waiter wakes holding the lock, so nothing that runs
 * first can take it from under it. A reader that arrives while anyone
 * waits queues too, so a stream of readers cannot starve a writer. That
 * is why the counted re-read above matters: a holder that queued for a
 * lock it already reads would wait behind a writer that waits for it.
 * The main context cannot park, so its place in a queue is a node of its
 * own (nb_rw_main) and it drives the scheduler until an unlock grants
 * it, the shape §8 and §9 give it.
 *
 * The lock is a block of nurl_rwlock_size() zeroed bytes the NURL side
 * allocates; zeroed is free, with nobody waiting. */
#define NB_RW_READ   1
#define NB_RW_WRITE  2
#define NB_RW_INLINE 4

typedef struct { void *l; long long c; } NbRwEnt;
struct NbRwHolder {
    int      n, cap;              /* entries held; capacity of `more`  */
    NbRwEnt  in[NB_RW_INLINE];
    NbRwEnt *more;                /* entries past the inline ones      */
};

typedef struct NbRw {
    int         readers;          /* holders reading                   */
    int         writing;          /* a writer has it                   */
    NbRwHolder *writer;           /* who: the self-deadlock check      */
    NbCoro     *wq_head;          /* waiters in arrival order, ->next  */
    NbCoro     *wq_tail;
} NbRw;

static NbRwHolder nb_rw_main_rec;     /* the main context's read locks  */
static NbCoro     nb_rw_main;         /* its place in a queue           */

static void nb_rw_holder_free(NbRwHolder *h) {
    if (!h) return;
    free(h->more);
    free(h);
}

__attribute__((noinline, cold)) static void nb_rw_oom(void) {
    fprintf(stderr, "nurl: out of memory for an RwLocked holder record\n");
    abort();
}

/* The running holder's record (a coroutine's, allocated on its first
 * lock and freed with it). Its address is the holder's identity. */
static NbRwHolder *nb_rw_me(void) {
    NbCoro *c = nb_current;
    if (!c) return &nb_rw_main_rec;
    if (!c->rwh) {
        c->rwh = (NbRwHolder *)calloc(1, sizeof(NbRwHolder));
        if (!c->rwh) nb_rw_oom();
    }
    return c->rwh;
}

static NbRwEnt *nb_rw_ent(NbRwHolder *h, int k) {
    return k < NB_RW_INLINE ? &h->in[k] : &h->more[k - NB_RW_INLINE];
}

/* Newest first: guards go in reverse order, so a release and a re-read
 * find the lock taken last at once. */
static NbRwEnt *nb_rw_find(NbRwHolder *h, void *l) {
    for (int k = h->n - 1; k >= 0; k--) {
        NbRwEnt *e = nb_rw_ent(h, k);
        if (e->l == l) return e;
    }
    return 0;
}

static void nb_rw_add(NbRwHolder *h, void *l) {
    if (h->n >= NB_RW_INLINE + h->cap) {
        int cap = h->cap ? h->cap * 2 : NB_RW_INLINE;
        NbRwEnt *more = (NbRwEnt *)realloc(h->more, (nb_size_t)cap * sizeof *more);
        if (!more) nb_rw_oom();
        h->more = more;
        h->cap = cap;
    }
    NbRwEnt *e = nb_rw_ent(h, h->n++);
    e->l = l;
    e->c = 1;
}

static void nb_rw_drop(NbRwHolder *h, NbRwEnt *e) {
    *e = *nb_rw_ent(h, --h->n);
    if (h->n <= NB_RW_INLINE && h->more) { free(h->more); h->more = 0; h->cap = 0; }
}

__attribute__((noinline, cold)) static void nb_rw_failed(const char *msg) { nurl_panic(msg); }
#define NB_RW_RD_HAS_W "nurl: cannot take an RwLocked for reading: this thread already holds it for writing (it would wait for itself)"
#define NB_RW_WR_HAS_W "nurl: cannot take an RwLocked for writing: this thread already holds it for writing (it would wait for itself)"
#define NB_RW_WR_HAS_R "nurl: cannot take an RwLocked for writing: this thread already holds it for reading (it would wait for itself)"

/* Let in what the head of the queue can have. */
static void nb_rw_grant(NbRw *r) {
    NbCoro *c;
    while ((c = nb_wq_head(&r->wq_head, &r->wq_tail)) != 0) {
        int write = c->rw_want == NB_RW_WRITE;
        if (r->writing || (write && r->readers)) return;
        nb_wq_pop(&r->wq_head, &r->wq_tail);
        if (write) r->writing = 1;
        else       r->readers++;
        c->rw_want = 0;
        if (c != &nb_rw_main) { c->state = NB_RUNNABLE; nb_rq_push(c); }
        if (write) return;
    }
}

/* Does anyone wait who still can? */
static int nb_rw_queued(NbRw *r) { return nb_wq_head(&r->wq_head, &r->wq_tail) != 0; }

static int nb_rw_main_granted(void *u) { (void)u; return nb_rw_main.rw_want == 0; }

/* Queue for `want` and return holding it. A coroutine re-parks until
 * the grant, whatever else wakes it. */
static void nb_rw_wait(NbRw *r, int want) {
    NbCoro *c = nb_current ? nb_current : &nb_rw_main;
    c->rw_want = want;
    nb_wq_push(&r->wq_head, &r->wq_tail, c);
    if (nb_current) {
        while (c->rw_want) nb_park();
    } else {
        nb_drive_until(nb_rw_main_granted, 0,
                       want == NB_RW_WRITE ? "rwlock_wrlock" : "rwlock_rdlock");
    }
}

long long nurl_rwlock_size(void) { return (long long)sizeof(NbRw); }

void nurl_rwlock_init(void *l) {
    NbRw *r = (NbRw *)l;
    r->readers = 0;
    r->writing = 0;
    r->writer = 0;
    r->wq_head = r->wq_tail = 0;
}

void nurl_rwlock_destroy(void *l) { (void)l; }

void nurl_rwlock_rdlock(void *l) {
    NbRw *r = (NbRw *)l;
    NbRwHolder *me = nb_rw_me();
    NbRwEnt *e = nb_rw_find(me, l);
    if (e) { e->c++; return; }
    if (r->writer == me) nb_rw_failed(NB_RW_RD_HAS_W);
    if (!r->writing && !nb_rw_queued(r)) r->readers++;
    else                                 nb_rw_wait(r, NB_RW_READ);
    nb_rw_add(me, l);
}

void nurl_rwlock_rdunlock(void *l) {
    NbRw *r = (NbRw *)l;
    NbRwHolder *me = nb_rw_me();
    NbRwEnt *e = nb_rw_find(me, l);
    if (e) {
        if (--e->c > 0) return;
        nb_rw_drop(me, e);
    }
    if (r->readers > 0 && --r->readers == 0) nb_rw_grant(r);
}

void nurl_rwlock_wrlock(void *l) {
    NbRw *r = (NbRw *)l;
    NbRwHolder *me = nb_rw_me();
    if (r->writer == me) nb_rw_failed(NB_RW_WR_HAS_W);
    if (nb_rw_find(me, l)) nb_rw_failed(NB_RW_WR_HAS_R);
    if (!r->writing && !r->readers && !nb_rw_queued(r)) r->writing = 1;
    else                                                nb_rw_wait(r, NB_RW_WRITE);
    r->writer = me;
}

void nurl_rwlock_wrunlock(void *l) {
    NbRw *r = (NbRw *)l;
    r->writer = 0;
    r->writing = 0;
    nb_rw_grant(r);
}

/* Take it when that needs no waiting: 1 taken, 0 not. */
long long nurl_rwlock_tryrdlock(void *l) {
    NbRw *r = (NbRw *)l;
    NbRwHolder *me = nb_rw_me();
    NbRwEnt *e = nb_rw_find(me, l);
    if (e) { e->c++; return 1; }
    if (r->writing || nb_rw_queued(r)) return 0;
    r->readers++;
    nb_rw_add(me, l);
    return 1;
}

long long nurl_rwlock_trywrlock(void *l) {
    NbRw *r = (NbRw *)l;
    NbRwHolder *me = nb_rw_me();
    if (r->writing || r->readers || nb_rw_queued(r) || nb_rw_find(me, l)) return 0;
    r->writing = 1;
    r->writer = me;
    return 1;
}

/* ── §10  Threads ─────────────────────────────────────────────────
 *
 * A NURL thread is a coroutine that nobody runs until someone blocks.
 * That is the honest cooperative meaning of "spawn": the work happens,
 * in full, at the first join or blocking call. Programs whose goldens
 * depend on a particular interleaving were already non-deterministic
 * under real threads, so nothing that passes hosted can depend on it.
 *
 * pthread_t is a pointer here; runtime_core.c reports
 * sizeof(pthread_t) to the NURL side, and every platform this targets
 * has it at least pointer-sized. */

int pthread_create(void *tp, void *attr, void *start, void *arg) {
    (void)attr;
    if (!tp || !start) return 22;
    NbCoro *c = nb_coro_new(start, arg, 0, 1);
    if (!c) return 11;                       /* EAGAIN */
    nb_live++;
    nb_rq_push(c);
    *(void **)tp = c;
    return 0;
}

/* The thread runs on its OWN copy of the closure env and drops it when
 * the body returns; the spawner's env stays the spawner's — the same
 * contract as runtime_ffi.c's nurl_pthread_create_owned. */
int nurl_pthread_create_owned(void *tp, void *fn, void *env) {
    if (!tp || !fn) return 22;
    NbCoro *c = nb_coro_new(fn, nurl_closure_own_copy(env), 1, 1);
    if (!c) return 11;                       /* EAGAIN */
    nb_live++;
    nb_rq_push(c);
    *(void **)tp = c;
    return 0;
}

static int nb_coro_finished(void *cp) { return ((NbCoro *)cp)->finished || nb_over((NbCoro *)cp); }

static int nb_join(NbCoro *c) {
    if (!c) return 22;
    if (!nb_coro_finished(c)) {
        if (nb_current) {
            /* Head push: POSIX leaves the order among joiners
             * unspecified, and joining one thread from two places is
             * already undefined, so a tail pointer would buy nothing. */
            if (!c->joiners) {
                c->joined_prev = 0;
                c->joined_next = nb_joined;
                if (nb_joined) nb_joined->joined_prev = c;
                nb_joined = c;
            }
            nb_current->next = c->joiners;
            c->joiners = nb_current;
            nb_park();
        } else {
            nb_drive_until(nb_coro_finished, c, "thread_join");
        }
    }
    if (c->finished) nb_coro_free(c);
    else             nb_abandoned_free(c);
    return 0;
}

int pthread_join(void *t, void **retval) {
    if (retval) *retval = 0;
    return nb_join((NbCoro *)t);
}

int nurl_pthread_join_ptr(void *tp) {
    if (!tp) return -1;
    return nb_join(*(NbCoro **)tp);
}

/* Detach: the coroutine reaps itself when its body returns. It may
 * already have finished (nothing runs it before a blocking call, but a
 * program can yield between spawn and detach), in which case it is
 * sitting DONE and joinable, waiting for exactly this. */
static void nb_detach(NbCoro *c) {
    if (!c) return;
    if (c->finished)     nb_coro_free(c);
    else if (nb_over(c)) nb_abandoned_free(c);
    else                 c->joinable = 0;
}

int pthread_detach(void *t) { nb_detach((NbCoro *)t); return 0; }

void nurl_pthread_detach_ptr(void *tp) {
    if (tp) nb_detach(*(NbCoro **)tp);
}

void *pthread_self(void) {
    /* Main is not a coroutine and has no NbCoro. It still needs an
     * identity distinct from every real one, and distinct from NULL,
     * which callers read as "no thread". */
    return nb_current ? (void *)nb_current : (void *)(unsigned long)1;
}

int pthread_equal(void *a, void *b) { return a == b; }

void pthread_exit(void *retval) {
    (void)retval;
    NbCoro *c = nb_current;
    if (!c) exit(0);      /* POSIX: exiting the last thread ends the process */
    c->finished = 1;
    c->state = NB_DONE;
    nurl_ctx_switch(&c->ctx, &nb_loop_ctx);
    abort();                                 /* unreachable */
}

/* ── §11  The fiber API (stdlib/std/async.nu) ─────────────────────
 *
 * Same contracts as the M:N runtime in runtime_ffi.c §24, so the NURL
 * side is unchanged. What differs is only what "concurrently" means. */

/* One cooperative worker. */
long long nurl_runtime_worker_count(void) { return 1; }

void nurl_runtime_init(long long worker_count) {
    /* One vCPU: the worker count is not a tuning knob here, it is a
     * fact. Accepted and ignored rather than rejected, so the same NURL
     * program runs on both targets. */
    (void)worker_count;
    nb_initialized = 1;
    nb_stopped = 0;
}

/* From the main context: until every coroutine has ended, detached
 * threads included — on one thread they run only while main is parked,
 * so a runtime_run that returned before them would let the program
 * exit with them never run (unikernel/tests/sched_gate.c pins it).
 *
 * From a coroutine — a thread that runs a fiber server: http_app_async
 * inside thread_spawn — until every spawned FIBER has ended, what the
 * hosted runtime's runtime_run waits for (its pending count). The
 * coroutine parks, and the last fiber to end wakes it. It used to drive
 * the scheduler from there as main does: the scheduler nested inside a
 * coroutine, waiting for a count that included the caller itself, and
 * the server never finished (agora #273). */
void nurl_runtime_run(void) {
    if (nb_current && nb_current->is_fiber)
        nurl_panic("runtime_run called inside a fiber: it waits until every fiber has ended, the caller too");
    unsigned long long run = nb_run;
    if (nb_current) {
        while (nb_fibers_live > 0 && nb_run == run) {
            nb_current->next = nb_drain_waiters;
            nb_drain_waiters = nb_current;
            nb_park();
        }
        return;
    }
    /* (After a stop, what is left are threads, and those that wait for good
     * are not waited for: no deadlock, as it is none for the hosted
     * runtime's runtime_run, which returns at the stop.) */
    int stopped = nb_stopped;
    nb_drive_depth++;
    while (nb_live > 0) {
        if (nurl__bare_step()) continue;
        if (stopped || nb_run != run) break;
        nurl__bare_deadlock("runtime_run");
        break;
    }
    nb_drive_depth--;
}

/* Stop the runtime: this run of it is over, and the fibers that have not
 * ended with it (nb_over). They come off the run queue and the timers here;
 * a wait queue passes them by when it reaches them. The fiber that asks goes
 * on until it ends, in the run that comes next. */
void nurl_runtime_shutdown(void) {
    nb_run++;
    long long own = nb_current && nb_current->is_fiber ? 1 : 0;
    if (own) nb_current->run = nb_run;
    nb_live -= nb_fibers_live - own;
    nb_fibers_live = own;
    nb_initialized = 0;
    nb_stopped = 1;
    NbCoro *c = nb_rq_head, *over = 0;
    nb_rq_head = nb_rq_tail = 0;
    while (c) {
        NbCoro *n = c->next;
        c->next = 0;
        if (!nb_over(c))       nb_rq_push(c);
        else if (!c->joinable) { c->next = over; over = c; }
        /* (One with a handle goes with the handle, nb_detach or nb_join -
         * which a closure dropped below may own.) */
        c = n;
    }
    for (NbCoro **pp = &nb_timers; *pp; ) {
        NbCoro *t = *pp;
        if (nb_over(t)) { *pp = t->tnext; t->tnext = 0; }
        else            pp = &t->tnext;
    }
    /* Whoever waits for one of them goes on: a runtime_run, a join. */
    nb_wake_drainers();
    for (c = nb_joined; c; ) {
        NbCoro *n = c->joined_next;
        if (nb_over(c)) nb_wake_joiners(c);
        c = n;
    }
    /* Last, for the closures they go with may run a destructor of the
     * program's own. */
    nb_abandoned_free_all(&over);
}

/* A fiber that could not be created is not a fiber the caller can be
 * handed. `spawn` in stdlib/std/async.nu has nowhere to put a failure —
 * it returns a Fiber, not a Result — so a zero here becomes a handle to
 * nothing, the body never runs, and the program reports whatever a
 * missing worker's absence looks like. MEASURED, on a 4 MiB guest:
 * async_mn asks for 200 fibers, gets 11, prints `counter=11` and exits
 * 0. That is the silent-wrong-answer shape this file's own guard-page
 * comment argues against, arrived at by a different road.
 *
 * So it aborts, the way the runtime already aborts when malloc fails:
 * a fiber stack is an allocation like any other, and "the machine is
 * too small for this program" is a thing to say, not to hide. */
static void nb_spawn_failed(void) {
    fprintf(stderr,
            "nurl: cannot create a fiber — out of memory for its stack "
            "(%lld live)\n", nurl__bare_live_coros);
    abort();
}

/* Every spawn runs on its OWN copy of the closure env, dropped after the
 * body returns: the spawner's env stays the spawner's (runtime_ffi.c's
 * nurl_fiber_spawn, docs/MEMORY.md §7.4). */
long long nurl_fiber_spawn(void *fn, void *env) {
    if (!fn) return 0;
    if (!nb_initialized) nurl_runtime_init(0);
    NbCoro *c = nb_coro_new(fn, nurl_closure_own_copy(env), 1, 0);
    if (!c) nb_spawn_failed();
    c->is_fiber = 1;
    c->run = nb_run;
    nb_live++;
    nb_fibers_live++;
    nb_rq_push(c);
    return (long long)(unsigned long)c;
}

/* Spawn a fiber that owns its closure environment. `server_run_async`
 * and every other per-item `spawn` in std/async.nu builds a closure
 * whose env exists only for that fiber; without this entry point a
 * freestanding program links against the hosted runtime's name and
 * fails, which is how it was found — the guest simply could not run
 * the async server at all. */
long long nurl_fiber_spawn_owned(void *fn, void *env) {
    if (!fn) return 0;
    if (!nb_initialized) nurl_runtime_init(0);
    NbCoro *c = nb_coro_new(fn, nurl_closure_own_copy(env), 1, 0);
    if (!c) nb_spawn_failed();
    c->is_fiber = 1;
    c->run = nb_run;
    nb_live++;
    nb_fibers_live++;
    nb_rq_push(c);
    return (long long)(unsigned long)c;
}

long long nurl_fiber_spawn_joinable(void *fn, void *env) {
    if (!fn) return 0;
    if (!nb_initialized) nurl_runtime_init(0);
    NbCoro *c = nb_coro_new(fn, nurl_closure_own_copy(env), 1, 1);
    if (!c) nb_spawn_failed();
    c->is_fiber = 1;
    c->run = nb_run;
    nb_live++;
    nb_fibers_live++;
    nb_rq_push(c);
    return (long long)(unsigned long)c;
}

/* No code is generated here, and nobody asks (stdlib/runtime_ffi.c). */
long long nurl_stack_left(void) { return 0; }

void nurl_fiber_yield(void) {
    if (nb_current) {
        nb_current->state = NB_RUNNABLE;
        nb_swap_to_loop(nb_current);
        return;
    }
    /* From main, "yield" means the same thing it means anywhere else:
     * let something else run. The hosted runtime returns immediately
     * because other OS threads are already running; here nothing is,
     * so a step IS the yield. Nothing can rely on the no-op — the
     * hosted contract is "may return without doing anything". */
    nurl__bare_step();
}

long long nurl_fiber_current(void) { return (long long)(unsigned long)nb_current; }

long long nurl_fiber_worker_id(void) { return nb_current ? 0 : -1; }

void nurl_fiber_park_with_mutex(long long mutex_h) {
    if (!nb_current) return;             /* same as hosted: no-op off-fiber */
    if (nb_current->wake_pending) {
        /* Already woken. Do not park — but the mutex still has to be
         * released, because the caller handed it over expecting the
         * scheduler to drop it on the way out. */
        nb_current->wake_pending = 0;
        if (mutex_h) nurl__bare_mutex_release((void *)(unsigned long)mutex_h);
        return;
    }
    nb_current->pending_unlock = (void *)(unsigned long)mutex_h;
    nb_park();
}

/* 1 when the coroutine runs again (or, awake already, will not park), 0
 * when it never will: a stop abandoned it (nb_over). */
static long long nb_unpark(long long h, int front) {
    NbCoro *c = (NbCoro *)(unsigned long)h;
    if (!c || nb_over(c)) return 0;
    /* Only a PARKED coroutine goes back on the run queue. Unparking one
     * that is already runnable (or running) would enqueue it twice — the
     * same object running in two places as far as the scheduler is
     * concerned — and a waiter that several parties may wake gets
     * exactly that unless the state is checked here, once, rather than
     * at every call site.
     *
     * An unpark that arrives BEFORE the park is not lost, it is banked:
     * the coroutine that is about to park consumes the permit and does
     * not park at all. Without that, "decide to wait" and "wait" are two
     * steps with a window between them, which is the lost-wakeup hang
     * every park/unpark pair has to answer for. */
    if (c->state != NB_PARKED) { c->wake_pending = 1; return 1; }
    nb_timer_remove(c);               /* it may have parked with a deadline */
    nb_cond_leave(c);
    c->last_park_result = 1;          /* woken, not timed out */
    c->state = NB_RUNNABLE;
    if (front) nb_rq_push_front(c);
    else       nb_rq_push(c);
    return 1;
}

long long nurl_fiber_unpark(long long h) { return nb_unpark(h, 0); }

/* Unpark a coroutine parked in an accept: it runs next, ahead of
 * everything queued (Admission, stdlib/runtime_ffi.c under "Service
 * order"). Accepting and spawning is cheap, and it is how a connection
 * enters the run queue; queued at the tail, the accept waited a whole
 * pass of the queue first and every connection it then spawned went
 * behind whatever had become runnable meanwhile. net/sockets.nu wakes
 * a waiter registered by nurl_reactor_wait_accept through this. */
void nurl_bare_unpark_admit(long long h) { nb_unpark(h, 1); }

/* Park until someone unparks this coroutine, or until `ms` have passed
 * (ms < 0 = no deadline). 1 = woken by an unpark, 0 = the deadline
 * passed — the reactor ABI, which is what the socket layer above needs:
 * a wait on an fd is woken by whoever makes it ready, and by the
 * protocol's own retransmit timer when nobody does.
 *
 * This is what a socket wait uses INSTEAD of polling, and the
 * difference is not efficiency. A polling waiter is RUNNABLE, so the
 * scheduler can never say "nothing can run" — the one statement this
 * runtime exists to be able to make. Parked, it is invisible to the run
 * queue, and a machine whose every waiter is parked with no timer armed
 * is provably stuck rather than merely quiet. */
long long nurl_bare_park_ms(long long ms) {
    NbCoro *c = nb_current;
    if (!c) return -1;                /* main cannot park inside itself */
    if (c->wake_pending) { c->wake_pending = 0; return 1; }
    c->last_park_result = 0;
    if (ms >= 0) nb_timer_add(c, nb_now_ms() + ms);
    nb_park();
    if (ms >= 0) nb_timer_remove(c);  /* no-op unless the wake beat it */
    return c->last_park_result;
}

/* nurl_fiber_park_with_mutex with a deadline (ms < 0 = none), released
 * mutex and all: 1 woken by nurl_fiber_wake, 0 the deadline passed, -1
 * not on a coroutine. The hosted runtime's contract (runtime_ffi.c). */
long long nurl_fiber_park_with_mutex_ms(long long mutex_h, long long ms) {
    NbCoro *c = nb_current;
    if (!c) return -1;
    if (c->wake_pending) {
        c->wake_pending = 0;
        if (mutex_h) nurl__bare_mutex_release((void *)(unsigned long)mutex_h);
        return 1;
    }
    c->last_park_result = 0;
    if (ms >= 0) nb_timer_add(c, nb_now_ms() + ms);
    c->pending_unlock = (void *)(unsigned long)mutex_h;
    nb_park();
    if (ms >= 0) nb_timer_remove(c);
    return c->last_park_result;
}

/* Wake a coroutine parked in nurl_fiber_park_with_mutex_ms: 1 woken, 0
 * no longer parked — its deadline made it runnable first (one vCPU:
 * nothing else can have). Unlike nurl_fiber_unpark it banks nothing, so
 * a lost race leaves no permit behind to cut short an unrelated park. */
long long nurl_fiber_wake(long long h) {
    NbCoro *c = (NbCoro *)(unsigned long)h;
    /* a wakeable socket wait sees the wake whether or not it is parked
     * at this moment (net/sockets.nu __wait_k looks before each park) */
    if (c && c->io_wakeable) c->io_woken = 1;
    if (!c || c->state != NB_PARKED) return 0;
    return nurl_fiber_unpark(h);
}

/* The socket wait's half of nurl_fiber_park_io_with_mutex_ms: has a
 * nurl_fiber_wake come for the waiting coroutine? (net/sockets.nu) */
long long nurl_bare_io_woken(void) { return nb_current ? nb_current->io_woken : 0; }

/* net/sockets.nu's, in an image with the network stack; weak, so an
 * image without one (the nolibc test runner's) still links and has no
 * socket to wait on. */
extern long long nurl_reactor_wait_io(long long fd, long long events, long long timeout_ms)
    __attribute__((weak));

/* nurl_fiber_park_with_mutex_ms that also ends when `fd` is ready for
 * `events` — the hosted runtime's contract: 1 ready, 2 woken by
 * nurl_fiber_wake, 0 the deadline passed, the mutex released; -1 not on
 * a coroutine. One vCPU and cooperative scheduling: nothing runs between
 * the release and the socket wait's first look at io_woken, so the
 * mutex can go first. */
long long nurl_fiber_park_io_with_mutex_ms(long long mutex_h, long long fd,
                                           long long events, long long ms) {
    if (fd < 0) return nurl_fiber_park_with_mutex_ms(mutex_h, ms);
    NbCoro *c = nb_current;
    if (!c || !nurl_reactor_wait_io) return -1;
    c->io_woken = 0;
    c->io_wakeable = 1;
    if (mutex_h) nurl__bare_mutex_release((void *)(unsigned long)mutex_h);
    long long r = nurl_reactor_wait_io(fd, events, ms);
    c->io_wakeable = 0;
    if (c->io_woken) { c->io_woken = 0; return 2; }
    return r < 0 ? 1 : r;
}

void nurl_fiber_join(long long h) {
    NbCoro *c = (NbCoro *)(unsigned long)h;
    if (!c || !c->joinable) return;
    nb_join(c);
}

/* A joinable fiber nobody will join (its handle was dropped). */
void nurl_fiber_detach(long long h) {
    NbCoro *c = (NbCoro *)(unsigned long)h;
    if (!c || !c->joinable) return;
    nb_detach(c);
}

/* ── §12  Sleep ───────────────────────────────────────────────────
 *
 * The reactor ABI: 1 = the fd was ready, 0 = the deadline passed,
 * -1 = not on a fiber. sleep_ms always answers 0. Only the timer half
 * exists in this file — see the header on why the fd half is a link
 * error rather than a stub. */

/* Yes: one vCPU, no preemption, and every "thread" in this program is a
 * coroutine on it. `std/time.nu` asks so that a sleep in the MAIN
 * context routes to `nurl_fiber_sleep_ms` below — which runs whatever is
 * runnable while the clock catches up — instead of a `nanosleep` that
 * stops every coroutine for the duration. A program that spawned a
 * server, slept in main and then connected to it found the port closed:
 * the server had never run. */
long long nurl_runtime_is_cooperative(void) { return 1; }

long long nurl_fiber_sleep_ms(long long ms) {
    if (ms <= 0) { nurl_fiber_yield(); return 0; }
    long long deadline = nb_now_ms() + ms;
    if (nb_current) {
        nb_timer_add(nb_current, deadline);
        nb_park();
        return 0;
    }
    /* Main: run whatever is runnable while the clock catches up, and
     * only actually sleep when nothing is — and never past THIS
     * deadline, however long the coroutines' own parks are. */
    for (;;) {
        long long now = nb_now_ms();
        if (now >= deadline) return 0;
        if (!nb_step_bounded(deadline - now)) {
            long long left = deadline - nb_now_ms();
            if (left > 0) nb_sleep_ms(left);
        }
    }
}

/* `sleep_ms`'s blocking path (std/time.nu), as the hosted runtime's: this
 * runtime is cooperative, so `sleep_ms` parks on the timer wheel and never
 * comes here; it sleeps the time all the same, with nothing to run. 0. */
long long nurl_sleep_blocking_ms(long long ms) {
    if (ms > 0) nb_sleep_ms(ms);
    return 0;
}

/* ── §12b  The socket seam's two questions ────────────────────────
 *
 * A blocking socket read has no kernel to hand the CPU to. The wait
 * loop lives above this file — in NURL, over the sans-IO stack
 * (unikernel/net/sockets.nu) — and needs exactly two things this file
 * knows and it does not:
 *
 *   nurl_bare_poll  run one scheduler step; 1 if anything ran. It is
 *                   also the only correct place to sleep: a step with
 *                   nothing runnable and a timer armed waits for the
 *                   timer rather than spinning the one vCPU.
 *   nurl_bare_idle  1 when nothing is runnable and no timer is armed
 *                   — i.e. when the caller blocks, nothing moves.
 *
 * The second is what makes a socket deadlock DECIDABLE rather than a
 * hang: no frames queued, nothing runnable, no timer, and no device
 * that could deliver unprompted means this fd will never be ready.
 * Whether a device exists is the caller's knowledge, not ours.
 *
 * Only the main context may step (nurl__bare_step switches through
 * nb_loop_ctx, which a coroutine would have to return through), so a
 * coroutine gets 0 and yields instead. */

long long nurl_bare_poll(void) {
    if (nb_current) return 0;
    if (!nb_initialized) nurl_runtime_init(0);
    /* UNBOUNDED, deliberately: the socket wait above this asks "can
     * anything still happen?" and reads a zero as "no". A step that
     * refused to wait for a timer that is about to fire would answer no
     * while a coroutine was one millisecond from waking — and a server
     * blocked in accept would call its own clean shutdown an error. */
    return nurl__bare_step() ? 1 : 0;
}

long long nurl_bare_runnable(void) {
    return nb_rq_head ? 1 : 0;
}

/* 1 when the main context is parked inside the scheduler (chan_recv,
 * join, runtime_run) rather than running application code.
 *
 * This is the fact a waiting coroutine cannot see for itself: the main
 * context is never in the run queue, so `nurl_bare_runnable` answering
 * 0 does NOT mean nothing can happen — usually it means main is busy
 * and yielding is exactly the right move. Only when main is blocked
 * too, with an empty run queue and no timer armed, is a coroutine's
 * wait provably hopeless. */
long long nurl_bare_blocked(void) {
    return nb_drive_depth > 0 ? 1 : 0;
}

/* Milliseconds until the earliest armed timer, 0 if one is already due,
 * -1 if none is armed. A waiter that is the only runnable coroutine
 * uses this to PARK instead of spinning: with nothing else runnable and
 * no frames queued, nothing can change its answer before that deadline,
 * and parking is what lets the machine actually idle. */
long long nurl_bare_timer_ms(void) {
    if (!nb_timers) return -1;
    long long d = nb_timers->wake_at_ms - nb_now_ms();
    return d > 0 ? d : 0;
}

/* ── §13  Entropy ─────────────────────────────────────────────────
 *
 * The plan's rule for this one is absolute: no entropy source → panic
 * at boot, no degraded path. The hosted runtime keeps an LCG fallback
 * for ancient kernels; here the caller is a TLS handshake or a Noise
 * key on a machine nobody can log into, and a weak key that reports
 * success is precisely the hole a "later TODO" leaves behind.
 *
 * Returns 1 or does not return. */
long long nurl_rand_fill(unsigned char *buf, long long n) {
    if (!buf || n <= 0) return 0;
    unsigned long want = (unsigned long)n, got = 0;
    while (got < want) {
        long long r = getrandom(buf + got, want - got, 0);
        if (r < 0) {
            if (*__errno_location() == 4 /* EINTR */) continue;
            fprintf(stderr, "nurl: no entropy source (getrandom failed) — "
                            "refusing to generate keys\n");
            abort();
        }
        if (r == 0) {                 /* cannot happen; would spin if it did */
            fprintf(stderr, "nurl: entropy source returned no bytes\n");
            abort();
        }
        got += (unsigned long)r;
    }
    return 1;
}

/* A draw for who can do without (a hash table that searches instead): 1, or 0
 * where the bytes are not to be had. GRND_NONBLOCK is 1 on Linux, and the
 * platforms take it for "answer -1, do not halt". */
long long nurl_rand_try(unsigned char *buf, long long n) {
    if (!buf || n <= 0) return 0;
    unsigned long want = (unsigned long)n, got = 0;
    while (got < want) {
        long long r = getrandom(buf + got, want - got, 1);
        if (r <= 0) return 0;
        got += (unsigned long)r;
    }
    return 1;
}

/* ── §14  Signals ─────────────────────────────────────────────────
 *
 * There are none: a freestanding guest has no POSIX signal delivery, and
 * a simulation (build_nolibc.sh --sim) runs one thread whose outside
 * world is its seed. So no signal is ever pending, and arming the soft
 * shutdown an HTTP server asks for on SIGINT/SIGTERM arms nothing —
 * those are the true answers here, not stubs: such a server stops the
 * way it does without a signal, when its listener is closed. */
long long nurl_signal_pending(long long signum) {
    (void)signum;
    return 0;
}

void nurl_signal_install_shutdown(long long listener) {
    (void)listener;
}

/* std/signal.nu's handler API: a handler cannot be armed (-1, as on
 * WASI), and no signal is ever pending to poll. */
long long nurl_signal_register(long long signum, void *fn, void *env) {
    (void)signum; (void)fn; (void)env;
    return -1;
}

void nurl_signal_unregister(long long signum) { (void)signum; }

long long nurl_signal_poll(void) { return -1; }

void nurl_signal_dispatch(void) {}

long long nurl_signal_pipe_fd(void) { return -1; }

long long nurl_signal_raise(long long signum) { (void)signum; return -1; }

/* ── §15  The system's TLS chain verifier ─────────────────────────
 *
 * runtime_ffi.c §14a asks Windows' chain engine whether it trusts a
 * server's chain; stdlib/std/tls_verify.nu calls it when no PEM bundle
 * anchors the chain. A guest has no operating system to ask, so the
 * answer is the one every non-Windows host gives: -1, no system
 * verifier. Trust comes from a bundle (SSL_CERT_FILE) or not at all. */
long long nurl_sys_chain_trusted(const void *chain, long long len) {
    (void)chain; (void)len;
    return -1;
}

/* ── A Locked's lock (stdlib/std/thread.nu) ──────────────────────────
 * The hosted runtime's, verbatim, over this file's mutex, condvar (which
 * parks a coroutine) and RwLocked holder records (§9b). */
#define NURL_LK_MUTEX_T  NbMutex
#define NURL_LK_COND_T   NbCond
#define NURL_LK_HOLDER_T NbRwHolder
#define NURL_LK_ME()     nb_rw_me()
#include "../stdlib/runtime_locked.c"
