// waker_tcp_wake.nu — tcp_wait_io_wake (std/net.nu over std/waker.nu,
// the runtime's nurl_fiber_park_io_with_mutex_ms): a fiber waiting on a
// quiet socket wakes when another fiber calls waker_wake (2), when its
// peer writes (1), or at its deadline (0). A wake nobody was waiting for
// is kept for the next wait. Then 2000 rounds where the wake races the
// park, each one ending exactly once: a lost wake would hang the round
// until its 5 s deadline, a doubled run would crash the scheduler.
// requires: live fibers

$ `stdlib/std/async.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/waker.nu`

@ say s what b ok → v {
    ( nurl_print what )
    ( nurl_println ? ok `: ok` `: FAIL` )
}

@ server TcpListener l ( Channel i ) go ( Channel i ) done ( Channel i ) fin → v {
    : TcpConn c ?? ( tcp_accept_async l ) { T x → x F _ → { ( chan_send [i] done 0 ) ^ v } }
    : Waker w ( waker_new )
    : ~ i bad 0
    // a wake from another fiber ends a wait on a quiet socket
    : Waker w2 ( Waker_share w )
    ( spawn \ → v {
        ( sleep_ms 50 )
        ( waker_wake w2 )
    } )
    : i t0 ( monotonic_ms )
    : i r1 ( tcp_wait_io_wake c T F w 5000 )
    : b ok1 & == r1 2 < - ( monotonic_ms ) t0 2000
    ( say `woken by another fiber` ok1 )
    ? ! ok1 { = bad + bad 1 } {}
    // a wake nobody waited for is kept
    ( waker_wake w )
    : i r2 ( tcp_wait_io_wake c T F w 5000 )
    ( say `an earlier wake is kept` == r2 2 )
    ? != r2 2 { = bad + bad 1 } {}
    // and used once
    : i r3 ( tcp_wait_io_wake c T F w 100 )
    ( say `the deadline` == r3 0 )
    ? != r3 0 { = bad + bad 1 } {}
    // the peer writes: ready
    ( chan_send [i] go 1 )
    : i r4 ( tcp_wait_io_wake c T F w 5000 )
    ( say `the socket ready` == r4 1 )
    ? != r4 1 { = bad + bad 1 } {}
    : ( Vec u ) buf ( vec_new [u] )
    ?? ( tcp_read_into c buf 16 ) { T _ → {} F _ → { = bad + bad 1 } }
    // the wake racing the park
    : ~ i k 0
    : ~ i lost 0
    : i t1 ( monotonic_ms )
    ~ < k 2000 {
        : Waker w3 ( Waker_share w )
        ( spawn \ → v { ( waker_wake w3 ) } )
        : i r ( tcp_wait_io_wake c T F w 5000 )
        ? != r 2 { = lost + lost 1 } {}
        = k + k 1
    }
    ( say `2000 racing wakes, each seen once` & == lost 0 < - ( monotonic_ms ) t1 20000 )
    ? != lost 0 { = bad + bad 1 } {}
    ( tcp_close_conn c )
    // the peer may close now: its EOF would have made the socket ready
    // inside the rounds, and a wait that saw it is no lost wake
    : b _f ( chan_send [i] fin 1 )
    ( chan_send [i] done ? == bad 0 1 0 )
}

@ main → i {
    ( runtime_init 2 )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 18977 ) {
        T x → x
        F e → {
            ( nurl_print `listen: ` )
            ( nurl_println ( net_err_name e ) )
            ^ 1
        }
    }
    : ( Channel i ) go ( chan_new [i] )
    : ( Channel i ) done ( chan_new [i] )
    : ( Channel i ) go2 ( Channel_share [i] go )
    : ( Channel i ) fin ( chan_new [i] )
    : ( Channel i ) fin2 ( Channel_share [i] fin )
    ( spawn \ → v { ( server l go done fin ) } )
    : !Thread ThreadErr ct ( thread_spawn \ → v {
        ?? ( tcp_connect `127.0.0.1` 18977 ) {
            F _ → {}
            T c → {
                : ?i _g ( chan_recv [i] go2 )
                : ( Vec u ) msg ( bytes_from_str `x` )
                : !v NetErr _w ( tcp_write_all c msg )
                : ?i _d ( chan_recv [i] fin2 )
                ( tcp_close_conn c )
            }
        }
    } )
    : i ok ?? ( chan_recv [i] done ) { T v → v F → 0 }
    ?? ct { T t → { ( thread_join t ) } F _ → {} }
    ( runtime_run )
    ( runtime_shutdown )
    ( tcp_close_listener l )
    ? == ok 1 { ( nurl_println `waker_tcp_wake: all checks passed` ) } { ( nurl_println `waker_tcp_wake: FAILURES` ) }
    ^ - 1 ok
}
