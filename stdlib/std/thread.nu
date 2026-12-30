// stdlib/std/thread.nu — Threads, mutexes, condition variables
//
// Pure-NURL FFI over libpthread. On POSIX `pthread_mutex_*` /
// `pthread_cond_*` / `pthread_create` are libc symbols; on Windows
// mingw-w64 supplies them via libwinpthread (link with -lpthread).
//
// What stays on the C side (runtime.c §19):
//
//   * `nurl_pthread_join_ptr` / `nurl_pthread_detach_ptr` — pthread_t
//     is passed BY VALUE to pthread_join / pthread_detach, and on
//     winpthreads it's a 16-byte struct. NURL's `&`-FFI cannot express
//     by-value-struct args, so these two pointer-taking trampolines
//     bridge the gap (deref, call, return).
//   * WASI stubs — wasi-libc has no pthread; all entries degrade.
//
// NURL-side storage:
//
//   * `Mutex { s p }` — a `[ owners ][ pthread_mutex_t ]` block, the
//     native part sized via `nurl_native_sizeof("pthread_mutex_t")`.
//   * `Cond  { s p }` — same pattern, "nurl_fcond_t": the runtime's
//     condition variable, a pthread_cond_t for the threads that wait
//     on it plus the fibers parked on it (runtime_ffi.c §19). A fiber
//     that waits parks — its worker runs other fibers meanwhile —
//     where a pthread_cond_wait would stop the worker thread, and every
//     fiber on it, the one that would signal included (agora #255).
//   * `Thread { s p }` — a `[ owners ][ settled ][ pthread_t ]` block,
//     the pthread_t sized via `nurl_native_sizeof("pthread_t")`.
//
// API:
//
//   ( thread_spawn   ( @ v ) f )           → ! Thread ThreadErr
//   ( thread_spawn_owned ( @ v ) f )       → ! Thread ThreadErr  (frees f's env after the body)
//   ( thread_join    Thread t )            → i      (0 ok; -1 err, or already
//                                                      joined / detached)
//   ( thread_detach  Thread t )            → v      (no-op once joined / detached)
//   ( thread_ordinal )                     → i   a small number for the running
//                                               thread, 0 for the first that asks:
//                                               which copy of a thing kept once a
//                                               thread, or a few, it uses
//   ( mutex_new )                          → Mutex
//   ( mutex_lock     Mutex m )             → v
//   ( mutex_unlock   Mutex m )             → v
//   ( mutex_free     Mutex m )             → v   (early release; optional)
//   ( mutex_with     Mutex m ( @ v ) body) → v   (lock + run + unlock)
//   ( locked_new     [T] x )               → ( Locked T )  a value with its own lock
//   ( locked_with    [T] l ( @ v T ) f )   → v   run f on the value, holding the lock
//   ( locked_get     [T] l )               → T   a copy, taken under the lock
//   ( locked_set     [T] l x )             → v   replace the value under the lock
//   ( locked_take    [T] l )               → T   check the value out to change it
//   ( locked_restore [T] l x )             → v   check it back in
//   ( locked_update  [T] l f )             → v   f changes the value in place
//   ( locked_apply   [T R] l f )           → R   …and hands back a result
//   ( locked_await   [T R] l f )           → R   f runs on the value each time
//                                               it changes, until it hands back
//                                               a result (a monitor: wait until)
//   ( cond_new )                           → Cond
//   ( cond_wait      Cond c Mutex m )      → v   (must hold m)
//   ( cond_wait_ms   Cond c Mutex m i ms ) → b   …at most ms milliseconds
//                                               (ms < 0: no bound); F when
//                                               the time ran out
//   ( cond_signal    Cond c )              → v
//   ( cond_broadcast Cond c )              → v
//   ( cond_free      Cond c )              → v   (early release; optional)
//   ( sem_new        i n )                 → Semaphore  n permits
//   ( sem_acquire    Semaphore s )         → v   block for a permit
//   ( sem_try_acquire Semaphore s )        → b   non-blocking
//   ( sem_release    Semaphore s )         → v   return a permit
//   ( sem_avail      Semaphore s )         → i   free permits (diagnostic)
//   ( sem_free       Semaphore s )         → v   (early release; optional)
//   ( thread_err_name ThreadErr e )        → s
//
// Memory model:
//
//   * Thread / Mutex / Cond / Semaphore are opaque single-pointer
//     handles, reference counted: every copy (a struct field, a Vec
//     element, a closure capture, `X_share`) is the same object and the
//     last owner releases it — nothing to free by hand (docs/MEMORY.md
//     §7.6). A Mutex / Cond / Semaphore is destroyed then.
//   * A Thread is joined or detached at most once, through any copy:
//     the first `thread_join` / `thread_detach` settles it, and a later
//     one is a no-op (`thread_join` returns -1). A thread nobody settled
//     is DETACHED when the last copy of its handle goes — it keeps
//     running, and its resources are reclaimed when it ends (Rust's
//     JoinHandle). So a fire-and-forget spawn is
//     `( thread_spawn \ → v { … } )` with the result discarded; join to
//     wait for the body. `@ Thread { # s 0 }` is no thread — a
//     placeholder for one not spawned (yet): joining it returns -1,
//     detaching or dropping it does nothing.
//   * The thread runs on its OWN copy of the closure env (the runtime
//     clones it — or adopts a closure written in the call, handed over —
//     and drops it when the body returns), so the
//     spawner's closure stays the spawner's to drop and an inline
//     closure can be spawned without outliving anything.
//   * The mutex passed to `cond_wait` must already be held by the
//     calling thread; the primitive atomically releases-and-reacquires
//     it per POSIX semantics.
//   * On WASI, every entry degrades to a no-op stub; `thread_spawn`
//     surfaces `ThreadCreate` so callers can fall back to a serial path.

$ `stdlib/core/cell.nu`
$ `stdlib/core/marker.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/atomic.nu`

// FFI: direct libpthread surface. On Linux/macOS these are libc; on
// mingw-w64 Windows they come from libwinpthread (link with -lpthread).
// Return value is the POSIX errno-style int — 0 on success, non-zero
// on failure. We ignore most of them: every documented failure
// (EAGAIN/EINVAL/ENOMEM/EBUSY/EDEADLK/EPERM) for the mutex/cond
// primitives is either a programmer error (unbalanced lock, destroying
// a held mutex) or an OOM the caller can't recover from. thread_spawn
// IS error-checking because pthread_create's EAGAIN ("would exceed
// thread cap") is a real recoverable condition.
& `c` @ pthread_mutex_init *u m in *u attr → i32

& `c` @ pthread_mutex_lock sync *u m → i32

& `c` @ pthread_mutex_unlock sync *u m → i32

& `c` @ pthread_mutex_destroy *u m → i32

& `c` @ pthread_cond_init *u cv in *u attr → i32

& `c` @ pthread_cond_wait sync *u cv sync *u m → i32

& `c` @ pthread_cond_signal sync *u cv → i32

& `c` @ pthread_cond_broadcast sync *u cv → i32

& `c` @ pthread_cond_destroy *u cv → i32

// The Cond's own primitives (runtime_ffi.c §19): a wait on a fiber parks
// the fiber; ms < 0 is no bound. 1 woken (or spuriously), 0 timed out.
& `c` @ nurl_fcond_init *u cv → i32

& `c` @ nurl_fcond_destroy *u cv → i32

& `c` @ nurl_fcond_wait_ms sync *u cv sync *u m i ms → i32

& `c` @ nurl_fcond_signal sync *u cv → i32

& `c` @ nurl_fcond_broadcast sync *u cv → i32

// A Mutex is an error-checking pthread mutex: a relock by its holder, or an
// unlock by a thread that does not hold it, panics;
// a Locked's lock is a check-out with a holder (stdlib/runtime_locked.c,
// agora #455).
& `c` @ nurl_mutex_init *u m → i32

& `c` @ nurl_mutex_lock sync *u m → v

& `c` @ nurl_mutex_unlock sync *u m → v

& `c` @ nurl_lk_size → i

& `c` @ nurl_lk_init *u l → v

& `c` @ nurl_lk_destroy *u l → v

& `c` @ nurl_lk_enter sync *u l in s op → v

& `c` @ nurl_lk_exit sync *u l i changed → v

& `c` @ nurl_lk_take sync *u l in s op → v

& `c` @ nurl_lk_try_take sync *u l → i

& `c` @ nurl_lk_restore_begin sync *u l → i

& `c` @ nurl_lk_taken *u l → i

& `c` @ nurl_lk_await sync *u l i changed in s op → v

// pthread_create's start_routine signature is `void *(*)(void *)`.
// NURL closures compile to `void(*)(void *env)` — same arg shape; the
// return is discarded at the OS layer because the runtime trampolines
// below always pass NULL for the join's value pointer. ABI-compatible
// on every System V target (x86_64 / aarch64 / riscv64).
& `c` @ pthread_create *u t in *u attr in *u start in *u arg → i32

// pthread_t is by-value and 16-byte struct on winpthreads — NURL has
// no struct-by-value FFI. These two trampolines (runtime.c §19) take
// pthread_t* and dereference inside C.
& `c` @ nurl_pthread_join_ptr *u t → i32

& `c` @ nurl_pthread_detach_ptr *u t → v

// pthread_create through a trampoline that runs the body on its own copy
// of the closure env and drops the copy once the body returns
// (runtime_ffi.c §19). What thread_spawn is made of.
& `c` @ nurl_pthread_create_owned *u t in *u start in *u env → i32

// ── ThreadErr ─────────────────────────────────────────────────────

: | ThreadErr {
    ThreadCreate  // pthread_create / _beginthreadex returned 0
    ThreadOther  // catch-all for unsupported targets, etc.
}

@ thread_err_name ThreadErr e → s {
    ^ ?? e {
        ThreadCreate → `ThreadCreate`
        ThreadOther → `ThreadOther`
    }
}

// ── Opaque handles ────────────────────────────────────────────────

// A Thread is a handle on one spawned thread that every copy of it
// shares; whoever holds the last copy settles the thread if nobody did
// (ThreadImpl's drop detaches it). The pthread_t is a RawBlock sized at
// runtime (`nurl_native_sizeof`), which releases itself. `settled`
// counts the joins and detaches asked for: the one that moves it from 0
// owns the thread's single join-or-detach, so two copies can never join
// (or join and detach) the same pthread_t.
: ThreadImpl { i settled RawBlock tid }

% Drop ThreadImpl {
    // SAFETY: the last handle goes once, and `settled` is 0 only from the start of
    // a thread until somebody joins or detaches it, over or not: __thread_start
    // sets it to 0 when the block holds the thread, __thread_claim takes it from
    // there.
    unsafe @ drop ThreadImpl t → v {
        ? == 0 . t settled { ( nurl_pthread_detach_ptr ( raw_block_ptr . t tid ) ) } {}
    }
}

: Thread { ( Shared ThreadImpl ) ctl }

// A Mutex (a Cond) is a handle on one pthread object that every copy of
// it shares: storing a borrowed one into a struct, a Vec or a thread's
// closure takes another reference (`Mutex_share`), and whoever holds the
// last one destroys the object when it goes (the impl's drop) — nothing
// to release by hand. The native object is a RawBlock sized at runtime
// (`nurl_native_sizeof`), so the handle is one word whatever the
// platform's pthread layout is; `obj` caches its address.
: MutexImpl { RawBlock blk }

% Drop MutexImpl {
    // SAFETY: the block holds a mutex from mutex_new on, and stands until after
    // this. No other handle is left, so no thread waits for it or can lock it. One
    // that was never unlocked may go too: the C libraries and the runtime's own
    // versions answer EBUSY for it or let it go, and reach for nothing but the
    // block.
    unsafe @ drop MutexImpl m → v { ( pthread_mutex_destroy ( raw_block_ptr . m blk ) ) }
}

: CondImpl { RawBlock blk }

% Drop CondImpl {
    // SAFETY: as MutexImpl's, of a condition from cond_new on.
    unsafe @ drop CondImpl c → v { ( nurl_fcond_destroy ( raw_block_ptr . c blk ) ) }
}

: Mutex { ( Shared MutexImpl ) ctl }
: Cond { ( Shared CondImpl ) ctl }

// Sync markers (stdlib/core/marker.nu): these three are why there are any. A
// bare block of bytes is not Sync, rightly, and a Mutex is what makes others
// shareable, so the compiler has to be told. (All of them are Send by what they
// hold.)

// SAFETY: the pthread object is made before the handle is, changed only by the
// pthread calls, which order themselves, and destroyed by the last owner. Not
// derived: it is a block of raw bytes.
% Sync Mutex {}

// SAFETY: as a Mutex: the runtime's condition variable orders its own calls
// (runtime_ffi.c §19).
% Sync Cond {}

// SAFETY: `settled` is an atomic word, and whoever moves it from 0 is the only
// one to join or detach; the pthread_t is written before the handle is given
// out. Not derived: both lie behind an address.
% Sync Thread {}

// Counting semaphore built on Mutex + Cond: a handle like them. Every
// copy — a worker closure's capture, a struct field — shares one count,
// mutex and condvar in a counted block (stdlib/core/rcbox.nu), and the
// last owner drops them.
: SemaphoreImpl {
    i count
    Mutex m
    Cond c
}

: Semaphore { ( Shared SemaphoreImpl ) ctl }

// SAFETY: `count` is read and changed under `m`, and nothing else changes. Not
// derived: the count lies behind an address.
% Sync Semaphore {}

// ── Thread lifecycle ──────────────────────────────────────────────

// A thread started on a fresh one-owner handle: fn(env) on its own copy
// of the env (the runtime clones it, or adopts a closure written in the
// call, and drops it when the body returns — docs/MEMORY.md §7.4), so
// the spawner's closure stays the
// spawner's to drop. F when the thread could not be had. (The handle is
// settled until it can: dropped before — a panic in a copy of what the
// closure holds, too — it detaches nothing.)
@ __thread_start * u fnp * u env inout Thread out → b {
    : ~ i sz ( nurl_native_sizeof `pthread_t` )
    ? < sz 8 { = sz 8 } {}
    : RawBlock tid ( raw_block_zero sz )
    : *u tp ( raw_block_ptr tid )
    = out @ Thread { ( shared_new [ThreadImpl] @ ThreadImpl { 1 tid } ) }
    ? != 0 ( nurl_pthread_create_owned tp fnp env ) { ^ F } {}
    = . ( __thi out ) settled 0
    ^ T
}

@ __thi Thread t → *ThreadImpl { ^ ( shared_ptr [ThreadImpl] . t ctl ) }

// The pthread_t of `t`.
@ __thread_tid Thread t → *u { ^ ( raw_block_ptr . ( __thi t ) tid ) }

@ thread_spawn ( @ v ) f → !Thread ThreadErr {
    // A handle whose copies are one state that `f` captures goes with it
    // only with every owner of that state (docs/MEMORY.md §6.5).
    ( mem_send_check [( @ v )] f `thread_spawn` )
    // Decompose the closure into (fn_ptr, env_ptr) — pthread_create
    // calls fn_ptr(env_ptr) on the worker thread. Closure-field-extract
    // `#`-cast lands here in bare-form, no outer parens — `( # ... )`
    // would be parsed as a call with `#` as the function name.
    : *u fnp # *u f 0
    : *u env # *u f 1
    : ~ Thread t ( thread_null )
    ? ( __thread_start fnp env t ) {} {
        ^ @ !Thread ThreadErr { F # ThreadErr ThreadCreate }
    }
    ^ @ !Thread ThreadErr { T t }
}

// The same as `thread_spawn`: every thread now runs on its own copy of
// the env. Kept for the programs written when `thread_spawn` borrowed
// the env and this was the only leak-free fire-and-forget spelling.
// Mirrors `spawn_owned` for fibers.
@ thread_spawn_owned ( @ v ) f → !Thread ThreadErr {
    ( mem_send_check [( @ v )] f `thread_spawn_owned` )
    : *u fnp # *u f 0
    : *u env # *u f 1
    : ~ Thread t ( thread_null )
    ? ( __thread_start fnp env t ) {} {
        ^ @ !Thread ThreadErr { F # ThreadErr ThreadCreate }
    }
    ^ @ !Thread ThreadErr { T t }
}

// A handle on no thread (a slot filled later): join and detach do
// nothing on it, and dropping it releases nothing.
@ thread_null → Thread { ^ @ Thread { ( shared_null [ThreadImpl] ) } }

// Claim `t`'s one join-or-detach: T for the first caller only.
@ __thread_claim Thread t → b {
    ? == 0 ( shared_addr [ThreadImpl] . t ctl ) { ^ F } {}
    ^ == 0 ( nurl_atomic_i64_inc # *u ( __thi t ) )
}

// Wait for the thread to finish. 0 once it has; -1 when the join failed
// or the thread was already joined or detached (through this copy of the
// handle or another), so a second join never touches the pthread_t again.
@ thread_join Thread t → i {
    ? ( __thread_claim t ) {} { ^ -1 }
    ? == 0 ( nurl_pthread_join_ptr ( __thread_tid t ) ) { ^ 0 } {}
    // Not joined (a thread joining itself): give the claim back, so the
    // last owner still detaches it.
    ( nurl_atomic_i64_store # *u ( __thi t ) 0 )
    ^ -1
}

// Let the thread run on its own; it is reclaimed when it ends. A no-op
// once the thread was joined or detached.
@ thread_detach Thread t → v {
    ? ( __thread_claim t ) { ( nurl_pthread_detach_ptr ( __thread_tid t ) ) } {}
}

& `c` @ nurl_thread_ordinal → i

@ thread_ordinal → i { ^ ( nurl_thread_ordinal ) }

@ Thread_share Thread t → Thread { ^ @ Thread { ( shared_clone [ThreadImpl] . t ctl ) } }

// The last owner detaches a thread nobody joined or detached — it keeps
// running and is reclaimed when it ends (ThreadImpl's drop).
@ Thread_drop sink Thread t → v {}

// ── Shared pthread objects ────────────────────────────────────────

& `c` @ nurl_atomic_i64_inc sync *u p → i

& `c` @ nurl_atomic_i64_dec_fetch sync *u p → i

// A zeroed block the size of the native object `native`.
@ __sync_block s native → RawBlock {
    : ~ i sz ( nurl_native_sizeof native )
    ? < sz 8 { = sz 8 } {}
    ^ ( raw_block_zero sz )
}

@ __mutex_obj Mutex m → *u { ^ ( raw_block_ptr . ( shared_ptr [MutexImpl] . m ctl ) blk ) }

@ __cond_obj Cond c → *u { ^ ( raw_block_ptr . ( shared_ptr [CondImpl] . c ctl ) blk ) }

// ── Mutex ─────────────────────────────────────────────────────────

@ mutex_new → Mutex {
    : RawBlock b ( __sync_block `pthread_mutex_t` )
    ( nurl_mutex_init ( raw_block_ptr b ) )
    ^ @ Mutex { ( shared_new [MutexImpl] @ MutexImpl { b } ) }
}

// The pthread_mutex_t itself, for the runtime calls that take one
// (`nurl_fiber_park_with_mutex`).
@ mutex_raw Mutex m → *u { ^ ( __mutex_obj m ) }

@ mutex_lock Mutex m → v { ( nurl_mutex_lock ( __mutex_obj m ) ) }

@ mutex_unlock Mutex m → v { ( nurl_mutex_unlock ( __mutex_obj m ) ) }

@ Mutex_share Mutex m → Mutex { ^ @ Mutex { ( shared_clone [MutexImpl] . m ctl ) } }

@ Mutex_drop sink Mutex m → v {}

// Let go of `m` now rather than at the end of its owner's scope.
@ mutex_free sink Mutex m → v {}

// Run `body` while holding `m`. The lock is let go when body returns, and
// also when it panics under a `recover` (MutexHold).
@ mutex_with Mutex m ( @ v ) body → v {
    ( mutex_lock m )
    : MutexHold h @ MutexHold { ( __mutex_obj m ) }
    ( body )
}

// The mutex mutex_with holds while `body` runs: a panic in it under a
// `recover` finds this record in the journal, and its drop unlocks — as
// the normal way out does, at mutex_with's end (AGORA-1085).
: MutexHold { * u m }

@ MutexHold_drop sink MutexHold h → v { ( nurl_mutex_unlock . h m ) }

// ── Locked ──────────────────────────────────────────────────────────

// A value with its own lock (docs/MEMORY.md §6.5). An Arc's payload is
// frozen once made, so the state threads share and change is a Locked
// one: the value is reached only through the functions below, each of
// which holds the lock for the whole call — which lock guards which data
// is decided by the type, not by where `mutex_lock` calls fall. A Locked
// is itself a shared handle (every copy is the same value, the last one
// releases it), so it is captured or sent to the threads that use it;
// T must be Send, since it is reached from whichever thread holds the
// lock.
//
// The lock (stdlib/runtime_locked.c) is a check-out, as the proof models
// it (formal/A3/DESIGN.md, A3.2): each call below takes the value — in
// place, or out for locked_take — and gives it back, and no OS mutex is
// held while a closure runs on it. So a fiber that parks inside the
// closure (on a channel, a socket) lets the other fibers of its worker
// run, and one of them asking for the same Locked parks until it is let
// go. A thread or fiber that asks for a Locked it already holds — a
// locked_* call nested in another one's closure on the same Locked —
// panics, naming the call: it would wait for itself (agora #455).
: LkLatch { RawBlock blk }

% Drop LkLatch {
    // SAFETY: as MutexImpl's, of the lock a Locked is made with; who waits for it
    // or holds it has a handle of the Locked, and none is left.
    unsafe @ drop LkLatch x → v { ( nurl_lk_destroy ( raw_block_ptr . x blk ) ) }
}

@ __lk_latch → LkLatch {
    : RawBlock b ( raw_block_zero ( nurl_lk_size ) )
    ( nurl_lk_init ( raw_block_ptr b ) )
    ^ @ LkLatch { b }
}

: LockedImpl [T] {
    LkLatch lk
    T val
}

: Locked [T] { ( Shared ( LockedImpl T ) ) ctl }

// SAFETY: `val` is reached by whoever holds `lk` alone (one thread, or the one it
// was checked out to), and by the last owner's drop. T must be Send, which the
// compiler asks wherever a Locked is shared, and each value that goes in may
// have no owner outside (mem_send_check). Not derived: T need not be Sync.
% Sync Locked {}

@ __lk [T] * ( LockedImpl T ) p → *u { ^ ( raw_block_ptr . . p lk blk ) }

// The lock a locked_* operation holds while code of the program's own runs
// under it — the caller's closure, a destructor, a handle's `_clone` —
// which may panic under a `recover`. The record is a binding of the
// operation's frame, so the panic's journal holds it and its drop lets the
// lock go; the operation's own way out is the same drop, at its end. The
// value is left as the code that panicked left it: each store into it is
// whole, so it is a value of its type — whatever invariant the program
// keeps across several stores is the program's (no poisoning: every later
// operation would have to answer for it; AGORA-1085). `changed` wakes the
// threads waiting in locked_await, as nurl_lk_exit's argument does.
//
// `sticky`: the lock stays held. The code under it may have left an owner
// of the value's state outside — a share of a handle whose copies are one
// state, stored where the code could reach — which the operation's crossing
// check (mem_send_check) refuses before it lets the lock go. A panic before
// that check, or the check's own, would otherwise hand the state to the
// next thread that takes the lock while that owner still changes it with
// none: so for a T that can hold such a handle (mem_send_checks) the lock
// is held until the check has passed, and a panic before then keeps it, as
// every panic under a lock did before. A T that cannot hold one has no
// owner to leave outside, and its lock always goes.
: LkHold { * u l i changed b sticky }

@ LkHold_drop sink LkHold h → v {
    ? ! . h sticky { ( nurl_lk_exit . h l . h changed ) } {}
}

@ locked_new [T] sink T x → ( Locked T ) {
    // The value goes where every thread holding the Locked reaches it: a
    // handle in it whose copies are one state may have no owner outside
    // (docs/MEMORY.md §6.5). So, below, for every value going in — and for
    // the value after a closure ran on it, which may have kept a copy of
    // it, or stored one of a handle kept outside: checked before the lock
    // is let go (a failure panics with it held, as a panic in `f` does).
    ( mem_send_check [T] x `locked_new` )
    ^ @ ( Locked T ) { ( shared_new [( LockedImpl T )] @ ( LockedImpl T ) { ( __lk_latch ) x } ) }
}

// A Locked over the all-zero value of T. Outside `unsafe` only for a T
// a zero is a value of (the arc_zero rule); an `unsafe` caller that fills
// every other field in — under locked_take — before anything reads it
// vouches for that (a large engine record built field by field).
@ locked_zero [T] → ( Locked T ) {
    : ( Shared ( LockedImpl T ) ) sh ( shared_zero [( LockedImpl T )] )
    : *( LockedImpl T ) p ( shared_ptr [( LockedImpl T )] sh )
    = . p lk ( __lk_latch )
    ^ @ ( Locked T ) { sh }
}

@ Locked_share [T] ( Locked T ) l → ( Locked T ) {
    ^ @ ( Locked T ) { ( shared_clone [( LockedImpl T )] . l ctl ) }
}

// The last share releases the block — and the value only when it is in
// its slot: one checked out by locked_take and never put back is its
// taker's, and the slot holds zero bytes nobody owns. Run through T's
// drop glue, they ran a `% Drop` type's destructor a second time, on
// zeros (agora #795). Asked once the share is known to be the last, when
// no other can restore it in between.
@ Locked_drop [T] sink ( Locked T ) l → v {
    ( mem_forget l )
    : i b ( shared_addr [( LockedImpl T )] . l ctl )
    ? == 0 b { ^ } {}
    ? != 0 ( nurl_rc_release # *u b ) {
        : *( RcBox ( LockedImpl T ) ) box # *( RcBox ( LockedImpl T ) ) b
        : *( LockedImpl T ) p ( rcbox_ptr [( LockedImpl T )] b )
        ? != 0 ( nurl_lk_taken ( __lk [T] p ) ) {
            : LkLatch lk . p lk
            ( mem_take lk )
        } {
            : ( LockedImpl T ) whole . box value
            ( mem_take whole )
        }
        ( nurl_free # s b )
    } {}
}

// Run `f` on the value while holding the lock. `f` gets a view: what it
// does to a container changes the value; a copy it keeps is its own (a
// scalar is replaced with locked_set).
@ locked_with [T] ( Locked T ) l ( @ v T ) f → v {
    : *( LockedImpl T ) p ( shared_ptr [( LockedImpl T )] . l ctl )
    : *u lk ( __lk [T] p )
    ( nurl_lk_enter lk `locked_with` )
    // (What f did to a container changed the value: awaiters look again.
    // The lock is let go by h's drop, at the end or on a panic.)
    : ~ LkHold h @ LkHold { lk 1 ( mem_send_checks [T] ) }
    ( f . p val )
    ( mem_send_check [T] . p val `locked_with` )
    = . h sticky F
}

// Run `f` on the value IN PLACE while holding the lock: `f` takes it
// `inout`, so it may change any field, scalars included, and the value
// never moves — it stays at the address it has had since locked_new (what
// a record other code holds the address of needs). Nothing is copied.
@ locked_update [T] ( Locked T ) l ( @ v inout T ) f → v {
    : ~ * ( LockedImpl T ) p ( shared_ptr [( LockedImpl T )] . l ctl )
    : *u lk ( __lk [T] p )
    ( nurl_lk_enter lk `locked_update` )
    : ~ LkHold h @ LkHold { lk 1 ( mem_send_checks [T] ) }
    ( f . p val )
    ( mem_send_check [T] . p val `locked_update` )
    = . h sticky F
}

// locked_update with a result: `f`'s, returned once the lock is let go.
@ locked_apply [T R] ( Locked T ) l ( @ R inout T ) f → R {
    : ~ * ( LockedImpl T ) p ( shared_ptr [( LockedImpl T )] . l ctl )
    : *u lk ( __lk [T] p )
    ( nurl_lk_enter lk `locked_apply` )
    : ~ LkHold h @ LkHold { lk 1 ( mem_send_checks [T] ) }
    : R r ( f . p val )
    ( mem_send_check [T] . p val `locked_apply` )
    = . h sticky F
    ^ r
}

// A monitor's wait: run `f` on the value IN PLACE with the lock held — and
// again each time another thread changes the value (locked_with,
// locked_update, locked_apply, locked_set, locked_restore) — until it
// hands back a result, which is returned once the lock is let go. Between
// two runs the lock is not held, so the thread waits without stopping the
// ones that will change what it is waiting for. `f` may change the value
// too (to register itself, say); a run that hands back nothing wakes the
// other waiters before this one sleeps.
//
//   ( locked_await [Queue Job] q \ inout Queue x → ?Job { ^ ( queue_pop x ) } )
@ locked_await [A R] ( Locked A ) l ( @ ?R inout A ) f → R {
    : ~ * ( LockedImpl A ) p ( shared_ptr [( LockedImpl A )] . l ctl )
    : *u lk ( __lk [A] p )
    ( nurl_lk_enter lk `locked_await` )
    // (Held across the waits too: nurl_lk_await gives the lock up while it
    // sleeps and takes it again before it returns.)
    : ~ LkHold h @ LkHold { lk 1 F }
    ~ T {
        = . h sticky ( mem_send_checks [A] )
        : ?R r ( f . p val )
        ( mem_send_check [A] . p val `locked_await` )
        = . h sticky F
        // (matched, so that an answer that owns memory moves out of `r`)
        ?? r { T x → { ^ x } F → {} }
        ( nurl_lk_await ( __lk [A] p ) 1 `locked_await` )
    }
}

// A copy of the value, taken under the lock.
@ locked_get [T] ( Locked T ) l → T {
    : *( LockedImpl T ) p ( shared_ptr [( LockedImpl T )] . l ctl )
    : *u lk ( __lk [T] p )
    ( nurl_lk_enter lk `locked_get` )
    // (The copy may run a handle's own `_clone`: LkHold lets the lock go on
    // that unwind — unless the copy's check is still to come, `sticky` —
    // and at the return. `c` stays a direct copy out of the Locked, which
    // is what the send check below reads.)
    : ~ LkHold h @ LkHold { lk 0 ( mem_send_checks [T] ) }
    : T c ( mem_dup . p val )
    // A copy of a handle whose copies are one state is that state, which
    // the threads holding the Locked change: none is handed out.
    ( mem_send_check [T] c `locked_get` )
    = . h sticky F
    ^ c
}

// Replace the value under the lock (the old one is dropped).
@ locked_set [T] ( Locked T ) l sink T x → v {
    ( mem_send_check [T] x `locked_set` )
    : *( LockedImpl T ) p ( shared_ptr [( LockedImpl T )] . l ctl )
    : *u lk ( __lk [T] p )
    ( nurl_lk_enter lk `locked_set` )
    // (The old value's destructor runs under the lock: LkHold. What it may
    // leave outside is the old value's, which the Locked no longer holds,
    // and `x` was checked before the lock was taken: never sticky.)
    : LkHold h @ LkHold { lk 1 F }
    = . p val x
}

// Take the value out to change it, holding no lock while it is out:
// every other operation on the Locked — from any thread — waits until
// `locked_restore` puts it back, which any thread may do (the value may
// be handed on to the one that restores it). Nothing is copied. (Taken
// twice without a restore in between, the second take waits for one.)
@ locked_take [T] ( Locked T ) l → T {
    : *( LockedImpl T ) p ( shared_ptr [( LockedImpl T )] . l ctl )
    ( nurl_lk_take ( __lk [T] p ) `locked_take` )
    // (Claimed out of its slot, it leaves zero bytes there.)
    : T x . p val
    ( mem_take x )
    ^ x
}

// locked_take where nobody has the value now; F at once where somebody does,
// for one who has something else to do.
@ locked_try_take [A] ( Locked A ) l → ?A {
    : *( LockedImpl A ) p ( shared_ptr [( LockedImpl A )] . l ctl )
    ? == 0 ( nurl_lk_try_take ( __lk [A] p ) ) { ^ @ ?A { F } } {}
    : A x . p val
    ( mem_take x )
    ^ @ ?A { T x }
}

// Put back the value `locked_take` took out, and wake the threads
// waiting for it. Panics when the value was not taken.
@ locked_restore [T] ( Locked T ) l sink T x → v {
    ( mem_send_check [T] x `locked_restore` )
    : *( LockedImpl T ) p ( shared_ptr [( LockedImpl T )] . l ctl )
    ? == 0 ( nurl_lk_restore_begin ( __lk [T] p ) ) { ( nurl_panic `locked_restore: the value was not taken` ) } {}
    // It replaces the zero bytes locked_take left: they own nothing, so
    // they are swapped out and forgotten rather than run through the
    // value's drop glue (which walks every field of a large record).
    : T zero ( mem_replace [T] . p val x )
    ( mem_forget zero )
    ( nurl_lk_exit ( __lk [T] p ) 1 )
}

// ── Condition variable ────────────────────────────────────────────

@ cond_new → Cond {
    : RawBlock b ( __sync_block `nurl_fcond_t` )
    ( nurl_fcond_init ( raw_block_ptr b ) )
    ^ @ Cond { ( shared_new [CondImpl] @ CondImpl { b } ) }
}

// Wait on `c` with `m` held (held again on return). On a fiber the fiber
// parks and its worker runs other fibers; on a thread the thread sleeps.
// Woken by cond_signal / cond_broadcast — or spuriously: loop on the
// predicate.
@ cond_wait Cond c Mutex m → v { ( nurl_fcond_wait_ms ( __cond_obj c ) ( __mutex_obj m ) -1 ) }

// cond_wait for at most `ms` milliseconds (ms < 0: no bound). F when the
// time ran out, T when signalled — or woken spuriously, as cond_wait may
// be: the caller loops on its predicate and its own deadline either way.
@ cond_wait_ms Cond c Mutex m i ms → b { ^ != 0 ( nurl_fcond_wait_ms ( __cond_obj c ) ( __mutex_obj m ) ms ) }

@ cond_signal Cond c → v { ( nurl_fcond_signal ( __cond_obj c ) ) }

@ cond_broadcast Cond c → v { ( nurl_fcond_broadcast ( __cond_obj c ) ) }

@ Cond_share Cond c → Cond { ^ @ Cond { ( shared_clone [CondImpl] . c ctl ) } }

@ Cond_drop sink Cond c → v {}

// Let go of `c` now rather than at the end of its owner's scope.
@ cond_free sink Cond c → v {}

// ── Semaphore ─────────────────────────────────────────────────────
//
// Counting semaphore: at most `n` holders may hold a permit at once.
// `sem_acquire` blocks until a permit is free; `sem_release` returns one
// and wakes a waiter. The classic tool for bounding concurrency — e.g.
// capping how many worker threads run a memory-heavy job (a compiler
// invocation, a large download) simultaneously while leaving the rest of
// the pool free to serve light requests.
//
//   : Semaphore gate ( sem_new 4 )
//   // on each worker, around the heavy section:
//   ( sem_acquire gate )  ( do_heavy_work )  ( sem_release gate )

@ sem_new i n → Semaphore {
    : i count ? > n 0 n 0
    ^ @ Semaphore { ( shared_new [SemaphoreImpl] @ SemaphoreImpl { count ( mutex_new ) ( cond_new ) } ) }
}

// Block until a permit is available, then take one.
@ sem_acquire Semaphore s → v {
    : *SemaphoreImpl impl ( shared_ptr [SemaphoreImpl] . s ctl )
    ( mutex_lock . impl m )
    ~ <= . impl count 0 {
        ( cond_wait . impl c . impl m )
    }
    = . impl count - . impl count 1
    ( mutex_unlock . impl m )
}

// Take a permit if one is free right now; never blocks. Returns T iff a
// permit was acquired (caller must sem_release on T).
@ sem_try_acquire Semaphore s → b {
    : *SemaphoreImpl impl ( shared_ptr [SemaphoreImpl] . s ctl )
    ( mutex_lock . impl m )
    : ~ b ok F
    ? > . impl count 0 {
        = . impl count - . impl count 1
        = ok T
    } {}
    ( mutex_unlock . impl m )
    ^ ok
}

// Return a permit and wake one waiter.
@ sem_release Semaphore s → v {
    : *SemaphoreImpl impl ( shared_ptr [SemaphoreImpl] . s ctl )
    ( mutex_lock . impl m )
    = . impl count + . impl count 1
    ( cond_signal . impl c )
    ( mutex_unlock . impl m )
}

// Current free-permit count. A point-in-time read (no lock held by the
// caller) — for diagnostics, not for acquire decisions (use
// sem_try_acquire, which is atomic).
@ sem_avail Semaphore s → i {
    : *SemaphoreImpl impl ( shared_ptr [SemaphoreImpl] . s ctl )
    ( mutex_lock . impl m )
    : i v . impl count
    ( mutex_unlock . impl m )
    ^ v
}

@ Semaphore_share Semaphore s → Semaphore { ^ @ Semaphore { ( shared_clone [SemaphoreImpl] . s ctl ) } }

@ Semaphore_drop sink Semaphore s → v {}

// Let go of `s` now rather than at the end of its owner's scope.
@ sem_free sink Semaphore s → v {}
