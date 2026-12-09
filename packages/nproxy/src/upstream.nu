// packages/nproxy/src/upstream.nu — the live state of the upstream servers:
// who is resting after failures, how many requests each carries, and the
// idle connections kept open to each for the next request.
//
// Every connection fiber, on whichever worker thread it runs, reads and
// changes this state, so it is made of the shared primitives: counters are
// Atomics, and each server's idle connections wait in a Channel — a take
// or a give-back checks the one connection that crosses, where a Locked
// list would re-check every idle connection in it on every give-back
// (measured: 11 % of the proxy's time at 256 pooled connections). Picking
// a server takes no lock at all.
//
//   ( up_rt_new Upstream cfg )                     → UpRt
//   ( up_pick UpRt u Upstream cfg i tried i now )  → i   server index, -1: none left
//   ( up_take_idle UpRt u i k )                    → ?TcpConn
//   ( up_put_idle UpRt u i k i keep TcpConn c )    → v
//   ( up_begin / up_end UpRt u i k )               → v   least_conn's count
//   ( up_failed UpRt u Upstream cfg i k i now )    → v
//   ( up_ok UpRt u i k )                           → v
//
// `tried` is a bit set of the servers this request already failed on, so
// a retry goes to another one. Up to 62 servers in a group take part in
// retries; a larger group is still balanced over, retried less precisely.

$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/net.nu`
$ `config.nu`

// A kept connection and when it was put back (ms).
: IdleConn {
    TcpConn c
    i at
}

: UpSlot {
    ( Channel IdleConn ) idle
    Atomic active
    Atomic fails
    Atomic down_until  // ms; the server rests until then
}

: UpRt {
    ( Vec UpSlot ) slots
    Atomic rr
}

@ up_rt_new Upstream cfg → UpRt {
    : ( Vec UpSlot ) slots ( vec_new [UpSlot] )
    : i n ( vec_len [UpServer] . cfg servers )
    : ~ i k 0
    ~ < k n {
        ( vec_push [UpSlot] slots @ UpSlot {
            ( chan_new [IdleConn] )
            ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 )
        } )
        = k + k 1
    }
    ^ @ UpRt { slots ( atomic_new 0 ) }
}

@ up_bit i k → i { ^ ? < k 62 << 1 k 0 }

// The server for the next attempt. Resting servers and those in `tried`
// are passed over; when every untried server rests, the one whose rest
// ends first is used rather than failing the request outright.
@ up_pick UpRt u Upstream cfg i tried i now → i {
    : i n ( vec_len [UpSlot] . u slots )
    : i start % ( atomic_add . u rr 1 ) n
    : ~ i best -1
    : ~ i best_load 0
    : ~ i rest -1
    : ~ i rest_until 0
    : ~ i j 0
    ~ < j n {
        : i k ? >= + start j n - + start j n + start j
        ? == & tried ( up_bit k ) 0 {
            : UpSlot sl ( vec_at [UpSlot] . u slots k )
            : i until ( atomic_load . sl down_until )
            ? > until now {
                ? | < rest 0 < until rest_until { = rest k = rest_until until } {}
            } {
                ? ! . cfg least_conn { ^ k } {}
                : i load ( atomic_load . sl active )
                ? | < best 0 < load best_load { = best k = best_load load } {}
            }
        } {}
        = j + j 1
    }
    ? >= best 0 { ^ best } {}
    ^ rest
}

// A kept connection to server `k` idle for less than `max_idle` ms; the
// older ones on the way close (the upstream may have closed them already,
// and a request sent on one would fail).
@ up_take_idle UpRt u i k i max_idle i now → ?TcpConn {
    : UpSlot sl ( vec_at [UpSlot] . u slots k )
    ~ T {
        : IdleConn e ?? ( chan_try_recv [IdleConn] . sl idle ) { T x → x F → { ^ @ ?TcpConn { F } } }
        ? < - now . e at max_idle { ^ @ ?TcpConn { T . e c } } {}
    }
    ^ @ ?TcpConn { F }
}

// Keep `c` for the next request, unless `keep` are kept already — then
// it closes as it goes.
@ up_put_idle UpRt u i k i keep sink TcpConn c i now → v {
    : UpSlot sl ( vec_at [UpSlot] . u slots k )
    // (two give-backs racing past the length check keep one extra: a
    // bound, not an exact count)
    ? < ( chan_len [IdleConn] . sl idle ) keep { : b _sent ( chan_send [IdleConn] . sl idle @ IdleConn { c now } ) } {}
}

@ up_begin UpRt u i k → v { ( atomic_add . ( vec_at [UpSlot] . u slots k ) active 1 ) }

@ up_end UpRt u i k → v { ( atomic_sub . ( vec_at [UpSlot] . u slots k ) active 1 ) }

@ up_failed UpRt u Upstream cfg i k i now → v {
    : UpSlot sl ( vec_at [UpSlot] . u slots k )
    : i f + ( atomic_add . sl fails 1 ) 1
    ? & > . cfg max_fails 0 >= f . cfg max_fails {
        ( atomic_store . sl down_until + now . cfg fail_ms )
        ( atomic_store . sl fails 0 )
    } {}
}

@ up_ok UpRt u i k → v {
    : UpSlot sl ( vec_at [UpSlot] . u slots k )
    ? != ( atomic_load . sl fails ) 0 { ( atomic_store . sl fails 0 ) } {}
}
