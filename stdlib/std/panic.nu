// stdlib/std/panic.nu — explicit panic + setjmp/longjmp-based recover
//
// **When to use:**
//   * `panic msg` — abort execution from a place where surfacing an
//     error via `! T E` is not feasible (failed invariant, internal
//     bug, contract violation). If no recover frame is active on this
//     thread, the process aborts with the message to stderr.
//   * `recover closure` — wrap a closure invocation that might panic.
//     Returns Ok(0) on normal completion, Err(PanicInfo) if the closure
//     called `panic`. Use this at HTTP-server handler call sites, in
//     test scaffolds that probe failure paths, or anywhere you'd
//     otherwise want a process-isolated "this could go wrong" boundary.
//
// **What this is NOT:**
//   * It is NOT an exception system. There is no stack unwinding with
//     destructor calls in the C++ sense, but a thread-local allocation
//     journal DOES reclaim every owned auto-drop allocation the longjmp
//     skips — owned strings, slices, struct-field buffers, AND user
//     `% Drop` / autodrop-enum values (their typed destructor is
//     replayed) — see docs/MEMORY.md §7.2, so those no longer leak. Only
//     manually-managed handles (Vec / String) survive a panic unfreed,
//     the same as everywhere. Recover is a crash-mitigation tool, NOT a
//     routine error path. Always prefer `! T E` + `\` for expected errors.
//   * It does NOT catch SIGSEGV / SIGFPE / SIGBUS / SIGABRT. Signal
//     faults remain process-aborts. Async-signal-safety constraints
//     make bridging signals into the panic model infeasible without
//     making every runtime function async-signal-safe (which they
//     aren't, and shouldn't have to be).
//
// **Typed return shape:**
//   Recover's closure must return void (`(@ v)`). For typed results,
//   capture a `: ~`-mutable binding by-ref and write to it inside the
//   closure BEFORE the panic point (the assignment doesn't run if the
//   panic fires before the closure completes).
//
//   ```
//   : ~ HttpResponse resp ( response_text 500 `internal\n` )
//   : ! v PanicInfo r ( recover \ → v {
//       = resp ( risky_handler req )
//   } )
//   ?? r {
//     T _ → { /* resp holds risky_handler's return value */ }
//     F p → { /* resp holds the default 500; p.msg has the reason */
//             ( panic_info_free p ) }
//   }
//   ```
//
// **Memory cost per panic:** the allocation journal reclaims every owned
// auto-drop allocation (strings / slices / struct-field buffers / `% Drop`
// values) the closure made between recover entry and the panic, so a
// buggy HTTP handler under attack no longer leaks its per-request scratch.
// What still leaks is only what auto-drop never owned: manually-managed
// handles (Vec / String) left live in the scope.

$ `stdlib/core/string.nu`

& `c` @ nurl_recover_active → i

: PanicInfo {
    String msg
}

// Let go of `p` now rather than at the end of its owner's scope.
@ panic_info_free sink PanicInfo p → v {}

// Halt execution with `msg`. If a `recover` frame is active on this
// thread, longjmps to it; the matching `recover` returns Err with `msg`
// captured in PanicInfo.msg. Otherwise prints `msg` to stderr and
// aborts the process. Marked `→ v` (void) but in practice never
// returns to its caller — control either re-enters at recover or dies.
@ panic s msg → v {
    ( nurl_panic msg )
}

// `panic` with a message it takes over: nothing leaks when a `recover`
// catches it. The copy is an owned raw string, which the panic journal
// releases while unwinding.
@ panic_with sink String m → v {
    : s c ( nurl_str_cat ( string_data m ) `` )
    ( nurl_panic c )
}

// Would a panic raised here be caught? For a library that does part of its
// caller's work on another thread, where the caller's `recover` does not reach
// (stdlib/std/par.nu).
@ recover_active → b { ^ != 0 ( nurl_recover_active ) }

// Run `closure` under a recover guard. Closure must be a zero-arg
// void-returning closure (`(@ v)` shape). Returns Ok(0) if the closure
// completed normally, Err(PanicInfo) if it called `panic`. Nested
// recover scopes are supported — `panic` unwinds to the nearest one.
@ recover ( @ v ) closure → !v PanicInfo {
    // Decompose the closure into (fn_ptr, env_ptr) — the C trampoline
    // calls fn_ptr(env_ptr). Mirrors thread_spawn's shape.
    : *u fnp # *u closure 0
    : *u env # *u closure 1
    // nurl_recover is synchronous: the closure is only borrowed for the
    // call, and its env stays with the caller, who drops it (a literal
    // after the call, a binding at the end of its scope — docs/MEMORY.md
    // §7.4).
    : i rv ( nurl_recover fnp env )
    ? == rv 0 {
        ^ @ !v PanicInfo { T 0 }
    } {}
    // Copy the borrowed message slot into an owned String — the
    // runtime overwrites its slot on the next panic.
    : s raw ( nurl_panic_last_msg )
    : String msg ( string_from raw )
    ^ @ !v PanicInfo { F @ PanicInfo { msg } }
}
