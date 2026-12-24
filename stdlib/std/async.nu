// stdlib/std/async.nu — Stackful fiber primitives (Phase 1 + 2)
//
// Pure-NURL wrapper over the `runtime.c §24` async runtime. Phase 1
// shipped a single-thread round-robin scheduler with ucontext-based
// context switch and mmap'd 64 KB stacks with a 4 KB guard page below
// (POSIX). Windows and WASI return failure / no-ops until Phase 3.
//
// API:
//
//   ( spawn            ( @ v ) body )    → Fiber
//   ( yield )                             → v   (cooperative reschedule)
//   ( fiber_current )                     → ? Fiber
//   ( runtime_init     i workers )        → v   (Phase 1: workers ignored)
//   ( runtime_run )                       → v   (drain to scheduler idle)
//   ( runtime_shutdown )                  → v   (stop the run loop)
//
// Memory model:
//
//   * Fiber is an opaque single-pointer handle (`{ s ctl }`). The
//     scheduler owns the fiber's stack and control block; the runtime
//     frees them when the fiber's body returns. Do NOT call
//     `nurl_free` on a Fiber handle.
//   * `spawn` BORROWS the closure value and the captured env it points
//     at. The closure (and its env heap allocation) MUST OUTLIVE the
//     fiber's execution — typical pattern is to hold it in a local
//     binding through `runtime_run` and free both afterwards.
//   * From inside a fiber, `yield` parks the current fiber at the back
//     of the runqueue and returns when the scheduler reschedules it.
//     `runtime_run` returns only when every spawned fiber has exited.
//   * From OUTSIDE a fiber (e.g. main thread before `runtime_run`),
//     `yield` is a no-op and `fiber_current` returns None.
//   * Phase 1 is single-thread. M:N work-stealing across worker OS
//     threads is Phase 3 — the API does not change.
//   * `spawn` is a THREAD BOUNDARY for the compiler's purposes, and is
//     checked exactly like `thread_spawn`: every value the body
//     captures must be `Send` (stdlib/core/marker.nu). A fiber runs on
//     whichever worker pthread picks it up, so capturing an `Rc` is
//     the same undefined behaviour there as on a pthread — and it
//     stays undefined whether or not a given run happens to schedule
//     the fiber elsewhere, which is what makes it worth a compile
//     error rather than a race to find later.
//
// Minimal producer / consumer pattern:
//
//   $ `stdlib/std/async.nu`
//
//   @ worker *u env → v {
//     : i i 0
//     ~ < i 5 {
//       ( puts `tick` )
//       ( yield )
//       = i + i 1
//     }
//   }
//
//   @ main → i {
//     ( runtime_init 0 )
//     ( spawn \ ( worker 0 ) )
//     ( spawn \ ( worker 0 ) )
//     ( runtime_run )
//     ^ 0
//   }

// ── Runtime FFI bridge (factored into a separate `_ffi` module so
//    foundational consumers — e.g. `stdlib/std/channel.nu` for fiber-
//    aware parking — can pull in just the FFI declarations without
//    also dragging in this wrapper surface and tripping a duplicate-
//    declare at link time). ────────────────────────────────────────

$ `stdlib/std/async_ffi.nu`

// ── Opaque handle ──────────────────────────────────────────────────

// A fiber handle. `raw` is the runtime's control block; `joinable` says
// this handle is the one owner of a joinable fiber's block, which a
// fiber_join or the handle's drop (a detach) releases exactly once.
// Sealed (`raw`) and move-only (its own drop): a copy of the handle was
// joined twice and freed the block twice, and an unjoined joinable fiber
// leaked it (agora #168). A handle from spawn or fiber_current is not
// joinable and never touches the block.
raw : Fiber { s raw b joinable }

% Drop Fiber {
    @ drop Fiber f → v {
        ? . f joinable { ( nurl_fiber_detach # i . f raw ) } {}
    }
}

// ── spawn ──────────────────────────────────────────────────────────

// Spawn a new fiber to run `body`. The closure's function and its OWN
// copy of the env land on the scheduler's runqueue (the runtime clones
// the env and drops the copy when the body returns — docs/MEMORY.md
// §7.4; a closure written in the call is handed over and adopted in
// place instead), so the spawner's closure stays the spawner's: spawning one
// closure many times, or letting it go out of scope right after, is
// fine. Fire-and-forget — the fiber's control block is freed
// automatically once its body returns.
@ spawn ( @ v ) body → Fiber {
    // A fiber may run on any worker thread: a handle whose copies are one
    // state that `body` captures goes with it only with every owner of that
    // state (docs/MEMORY.md §6.5).
    ( mem_send_check [( @ v )] body `spawn` )
    // Decompose the closure exactly as `thread_spawn` does — bare-form
    // `#`-cast (parenthesised `( # ... )` would be parsed as a call
    // whose function is named `#`).
    : *u fnp # *u body 0
    : *u env # *u body 1
    : i raw ( nurl_fiber_spawn fnp env )
    : s rp # s raw
    ^ @ Fiber { rp F }
}

// The same as `spawn`: every spawn now runs on its own copy of the env.
// Kept for the programs written when plain `spawn` borrowed the env and
// this was the only leak-free spelling of a fire-and-forget fiber.
@ spawn_owned ( @ v ) body → Fiber {
    ( mem_send_check [( @ v )] body `spawn_owned` )
    : *u fnp # *u body 0
    : *u env # *u body 1
    : i raw ( nurl_fiber_spawn_owned fnp env )
    : s rp # s raw
    ^ @ Fiber { rp F }
}

// Spawn a joinable fiber. The returned handle survives the fiber's
// completion; `fiber_join` takes it, waits for completion and releases
// the control block. A handle dropped without a join detaches the fiber:
// it runs on, and its block is released when it ends.
@ spawn_joinable ( @ v ) body → Fiber {
    ( mem_send_check [( @ v )] body `spawn_joinable` )
    : *u fnp # *u body 0
    : *u env # *u body 1
    : i raw ( nurl_fiber_spawn_joinable fnp env )
    : s rp # s raw
    ^ @ Fiber { rp T }
}

// Wait until `f` has ended. A fiber that joins parks, and its worker runs
// others meanwhile; a thread blocks. A fiber that runtime_shutdown
// abandoned never ends: the join of one returns then. Joining a
// non-joinable fiber is a silent no-op. The join takes the handle: joining
// it again is a use after move.
@ fiber_join sink Fiber f → v {
    : i raw # i . f raw
    : b joinable . f joinable
    // The join releases what the handle names. It gives the handle up before:
    // where the fiber never ran, a destructor of a value it was to begin with
    // may panic out of the join, and nothing is left to release then either.
    ( mem_forget f )
    ? joinable { ( nurl_fiber_join raw ) } {}
}

// ── yield ──────────────────────────────────────────────────────────

// Cooperative reschedule: put the current fiber at the back of the
// runqueue and let the scheduler pick the next runnable one. From
// outside a fiber (no scheduler-attached current), this is a no-op.
@ yield → v {
    ( nurl_fiber_yield )
}

// ── fiber_current / fiber_worker_id ────────────────────────────────

// Returns the currently running fiber, or None if called from outside
// any fiber (e.g. main thread before `runtime_run` enters the loop).
@ fiber_current → ?Fiber {
    : i raw ( nurl_fiber_current )
    ? == raw 0 { ^ @ ?Fiber { F } } {}
    : s rp # s raw
    ^ @ ?Fiber { T @ Fiber { rp F } }
}

// Returns 0..worker_count-1 when called from inside a fiber, or -1
// when called from outside any worker thread (e.g. the main thread
// between `runtime_init` and `runtime_run`). Useful for diagnostics
// — DO NOT use as a partitioning key: a fiber can migrate workers
// via the steal protocol.
@ fiber_worker_id → i {
    ^ ( nurl_fiber_worker_id )
}

// ── runtime lifecycle ──────────────────────────────────────────────

// Start the scheduler with `workers` worker threads; 0 is one per CPU the
// process may use, or what the NURL_WORKERS environment variable says. The
// first `spawn` of the program starts it so when nothing has, from whichever
// threads come first; a call while it runs does nothing. After
// runtime_shutdown it starts anew.
@ runtime_init i workers → v {
    ( nurl_runtime_init workers )
}

// The worker pthreads the runtime runs fibers on (0 before runtime_init;
// 1 on a single-threaded target).
@ runtime_worker_count → i {
    ^ ( nurl_runtime_worker_count )
}

// Wait until every fiber has ended, or the runtime is stopped. Blocks the
// calling thread. Inside a fiber it panics: the caller is one of the fibers
// it would wait for.
@ runtime_run → v {
    ( nurl_runtime_run )
}

// Stop the runtime: each worker leaves when the fiber it runs yields, parks
// or ends, and a runtime_run that waits returns. A fiber that has not ended
// is abandoned where it stands: nothing runs it again, neither what it waits
// for nor a runtime started later. Outside a fiber the call returns when the
// workers have left. Inside one it only asks for the stop, and the
// runtime_run that waits finishes it.
@ runtime_shutdown → v {
    ( nurl_runtime_shutdown )
}

// ── I/O reactor & timers ──────────────────────────────────────────

// Park the current fiber until `fd` is readable OR `timeout_ms`
// milliseconds elapse. timeout_ms < 0 means infinite. Returns 1 if
// the fd became ready, 0 on timeout, -1 if not on a fiber. The
// underlying reactor is epoll on Linux and `poll(2)` on the other
// POSIX targets; any fd works (TCP, UDP, pipes); on WASI / Windows
// this is a no-op returning -1.
@ wait_readable i fd i timeout_ms → i {
    ^ ( nurl_reactor_wait_read fd timeout_ms )
}

// Park the current fiber until `fd` is writable OR `timeout_ms`
// milliseconds elapse. Same return conventions as wait_readable.
@ wait_writable i fd i timeout_ms → i {
    ^ ( nurl_reactor_wait_write fd timeout_ms )
}

// (Context-aware `sleep_ms` lives in `stdlib/std/time.nu` — calling
// it from a fiber parks via the reactor; from a plain OS thread it
// `nanosleep`s as before.)
