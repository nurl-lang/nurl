// stdlib/std/waker.nu — Waker: an event loop waits on its socket and
// for work other fibers hand it, in one wait.
//
// The loop that owns a connection (an HTTP/2 or HTTP/3 connection, a
// proxy's upstream mux) sleeps on its socket's readiness. The fibers it
// serves run beside it and, from time to time, have something for it:
// bytes to send, a stream to close. They queue the work wherever the
// loop keeps it, then wake it. The loop wakes on whichever comes first:
// the socket, a wake or its deadline.
//
//   ( waker_new )                              → Waker
//   ( waker_wake w )                           → v    from any fiber or thread
//   ( waker_wait_fd w fd events timeout_ms )   → i
//       1 the fd is ready for `events` (1 read, 2 write, 3 either),
//       2 woken, 0 the deadline passed (timeout_ms < 0: none), -1 not
//       on a fiber or the wait failed (a plain thread waits its own way;
//       a wake is kept for the next wait). A wake that comes while nobody waits is kept:
//       the next wait answers 2 at once — and so is one that comes with
//       the fd's readiness: that wait answers 1, the next 2 at once.
//       Readiness is an edge the runtime reports once, so an answer
//       must never trade it away for the wake.
//   ( waker_take w )                           → b    woken since the last look (no wait)
//   ( waker_same a b )                         → b    copies of one Waker
//   ( Waker_share w )                          → Waker   another owner
//
// stdlib/std/net.nu builds tcp_wait_io_wake on this (TLS bytes already
// buffered count as ready), and stdlib/std/udp.nu udp_wait_wake.
//
// One fiber waits on a Waker at a time: it is the loop's. Every other
// copy only wakes. The wait is the runtime's
// nurl_fiber_park_io_with_mutex_ms: readiness, a wake and the deadline
// race for one entry under the netpoller's lock, so the fiber runs once
// however they interleave, and a wake that comes between the check and
// the park is not lost.

$ `stdlib/core/vec.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/async_ffi.nu`

: WakerImpl {
    Mutex m
    i pending  // 1: a wake nobody has seen yet
    i fiber  // the fiber waiting, 0 none
}

: Waker { ( Shared WakerImpl ) ctl }

// Every copy is the same Waker, reached only under its mutex, which is
// never held while a caller's code runs (stdlib/core/marker.nu). An
// assertion, not a proof; what backs it is that waker_wake and
// waker_wait_fd take the lock before they touch the state, and let it go
// before they return or park.
% Sync Waker {}

@ Waker_share Waker w → Waker { ^ @ Waker { ( shared_clone [WakerImpl] . w ctl ) } }

@ Waker_drop sink Waker w → v {}

@ __wk_ptr Waker w → *WakerImpl { ^ ( shared_ptr [WakerImpl] . w ctl ) }

// Are `a` and `b` copies of one Waker?
@ waker_same Waker a Waker b → b { ^ == # i ( __wk_ptr a ) # i ( __wk_ptr b ) }

@ waker_new → Waker {
    ^ @ Waker { ( shared_new [WakerImpl] @ WakerImpl { ( mutex_new ) 0 0 } ) }
}

@ waker_wake Waker w → v {
    : *WakerImpl k ( __wk_ptr w )
    ( mutex_lock . k m )
    = . k pending 1
    ? != . k fiber 0 { : i _w ( nurl_fiber_wake . k fiber ) } {}
    ( mutex_unlock . k m )
}

// Was it woken since the last wait? T once per wake (a wait-less look,
// for a loop that waits on something the Waker cannot park beside).
@ waker_take Waker w → b {
    : *WakerImpl k ( __wk_ptr w )
    ( mutex_lock . k m )
    : b was != . k pending 0
    = . k pending 0
    ( mutex_unlock . k m )
    ^ was
}

@ waker_wait_fd Waker w i fd i events i timeout_ms → i {
    : *WakerImpl k ( __wk_ptr w )
    ( mutex_lock . k m )
    ? != . k pending 0 {
        = . k pending 0
        ( mutex_unlock . k m )
        ^ 2
    } {}
    : i me ( nurl_fiber_current )
    ? != me 0 {
        = . k fiber me
        // released after the swap-out; a wake from here on finds the
        // fiber (or, before the park took hold, its entry) and ends it
        : i rc ( nurl_fiber_park_io_with_mutex_ms # i ( mutex_raw . k m ) fd events timeout_ms )
        ? >= rc 0 {
            ( mutex_lock . k m )
            = . k fiber 0
            // the fd ready (1, with an fd) and a wake as well: the
            // readiness now, the wake kept for the next wait — a caller
            // that waits on the fd without reading it (a watcher) would
            // never hear of that edge again
            : b ready & >= fd 0 == rc 1
            : b woke & ! ready != . k pending 0
            ? woke { = . k pending 0 } {}
            ( mutex_unlock . k m )
            ^ ? woke 2 rc
        } {}
        // no fiber backend after all: the mutex is still held
        = . k fiber 0
    } {}
    ( mutex_unlock . k m )
    // a plain readiness wait, which answers -1 off a fiber (a unikernel
    // image links its socket layer's wait through this call too:
    // runtime_bare.c's wakeable park reaches it by name)
    ^ ( nurl_reactor_wait_io fd events timeout_ms )
}
