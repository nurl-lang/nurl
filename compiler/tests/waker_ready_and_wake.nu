// waker_ready_and_wake.nu — waker_wait_fd (std/waker.nu) when the fd's
// readiness and a wake come to one wait: the readiness is answered (1)
// and the wake kept for the next wait (2 at once). A watcher that waits on
// a socket it never reads (ext/tunnel.nu's) hears of each edge only from
// that answer: the runtime reports an edge once, so a wait that answered
// 2 for both lost the edge, and the watcher slept on bytes already there.
// 3000 rounds: a peer fiber writes a byte and wakes the waiter at once;
// the waiter goes on waiting while it is only woken, and must see the
// byte within the round's 2 s (before the fix, one in a few hundred
// rounds lost its edge).
// requires: live fibers

$ `stdlib/std/async.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/waker.nu`

@ say s what b ok → v {
    ( nurl_print what )
    ( nurl_println ? ok `: ok` `: FAIL` )
}

// The waiter: the byte's readiness each round, however many wakes come
// with it; the byte read only once its readiness was answered.
@ waiter TcpConn c Waker w ( Channel i ) ack i rounds → i {
    : i fd ( tcp_conn_wait_fd c )
    : ( Vec u ) buf ( vec_new [u] )
    : ~ i lost 0
    : ~ i k 0
    ~ < k rounds {
        : ~ b seen F
        ~ ! seen {
            : i r ( waker_wait_fd w fd 1 2000 )
            ? == r 1 { = seen T } {}
            // (the first lost edge ends the test: each costs the round's 2 s)
            ? <= r 0 { ^ 1 } {}
        }
        ( vec_clear [u] buf )
        ?? ( tcp_try_read_into c buf 64 ) { T _ → {} F _ → { = lost + lost 1 } }
        ( chan_send [i] ack k )
        = k + k 1
    }
    ^ lost
}

@ main → i {
    ( runtime_init 2 )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 18988 ) { T x → x F _ → { ( nurl_println `listen failed` ) ^ 1 } }
    : ( Channel i ) ack ( chan_new [i] )
    : ( Channel i ) result ( chan_new [i] )
    : i rounds 3000
    : Waker w ( waker_new )
    : Waker w2 ( Waker_share w )
    ( spawn \ → v {
        : TcpConn c ?? ( tcp_accept_async l ) { T x → x F _ → { ( chan_send [i] result -1 ) ^ v } }
        : i lost ( waiter c w2 ack rounds )
        // (the writer stops at once, should the waiter have)
        ( chan_close [i] ack )
        ( chan_send [i] result lost )
    } )
    ( spawn \ → v {
        : TcpConn p ?? ( tcp_connect `127.0.0.1` 18988 ) { T x → x F _ → { ^ v } }
        : ( Vec u ) one ( bytes_from_str `x` )
        : ~ i k 0
        ~ < k rounds {
            // the byte and the wake, as close together as they come
            : !v NetErr _w ( tcp_write_all p one )
            ( waker_wake w )
            ?? ( chan_recv [i] ack ) { T _ → {} F → { break } }
            = k + k 1
        }
        ( tcp_close_conn p )
    } )
    : i lost ?? ( chan_recv [i] result ) { T v → v F → -1 }
    ( say `every byte's readiness answered, its wake kept` == lost 0 )
    ( runtime_run )
    ( runtime_shutdown )
    ? == lost 0 { ( nurl_println `waker_ready_and_wake: all checks passed` ) } { ( nurl_println `waker_ready_and_wake: FAILURES` ) }
    ^ ? == lost 0 0 1
}
