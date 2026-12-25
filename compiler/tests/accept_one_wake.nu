// accept_one_wake.nu — of the fibers that wait to accept on one listener, a
// connection wakes one, and none is left waiting for want of a wake-up
// (Admission, stdlib/runtime_ffi.c "Service order"; AGORA-1733).
//
//   held       K fibers accept on one listener; each keeps its connection until
//              all K have one. The client makes K at once, so the kernel may
//              report several with one edge: the first fiber woken must see to
//              the next. A wake-up that is lost here leaves a connection in the
//              queue, and the round never fills. Many rounds, on one worker and
//              on several.
//   one by one the same fibers, the connections one after another.
//   stop       closing the listener wakes them all.
//
// How many wake-ups a connection costs is counted by library_scaling.sh.
// requires: live fibers

$ `stdlib/std/async.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/time.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ port_of TcpListener l → i {
    : String address ( tcp_local_addr l )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len address ) {
        : i ch ( string_get address k )
        ? == ch 58 { = port 0 } { ? && >= ch 48 <= ch 57 { = port + * port 10 - ch 48 } {} }
        = k + k 1
    }
    ^ port
}

// Accept until the listener stops. A connection is kept until `width` of its
// round are there; ten seconds without them is a wake-up lost.
@ acceptor TcpListener l i width Atomic taken Atomic late Atomic ended → v {
    ~ T {
        ?? ( tcp_accept_transport l ) {
            T c → {
                : i mine ( atomic_add taken 1 )
                : i full * width + / mine width 1
                : i start ( monotonic_ns )
                ~ < ( atomic_load taken ) full {
                    ? > - ( monotonic_ns ) start 10000000000 { : i _l ( atomic_add late 1 ) break } {}
                    ( sleep_ms 1 )
                }
                ( tcp_close_conn c )
            }
            F _ → { break }
        }
    }
    : i _e ( atomic_add ended 1 )
}

@ run_with i workers i k i width i rounds → v {
    ( runtime_init workers )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_print `listen failed\n` ) ^ } }
    : i port ( port_of l )
    : Atomic taken ( atomic_new 0 )
    : Atomic late ( atomic_new 0 )
    : Atomic ended ( atomic_new 0 )
    : ~ i a 0
    ~ < a k { ( spawn_owned \ → v { ( acceptor l width taken late ended ) } ) = a + a 1 }
    : TcpListener lc ( TcpListener_share l )
    : Atomic seen ( Atomic_share taken )
    : Atomic missing ( Atomic_share late )
    : !Thread ThreadErr client ( thread_spawn \ → v {
        : ~ i r 0
        ~ && < r rounds == ( atomic_load missing ) 0 {
            : ( Vec TcpConn ) open ( vec_new [TcpConn] )
            : ~ i j 0
            ~ < j width {
                ?? ( tcp_connect `127.0.0.1` port ) { T c → { ( vec_push [TcpConn] open c ) } F _ → {} }
                = j + j 1
            }
            ~ && < ( atomic_load seen ) * width + r 1 == ( atomic_load missing ) 0 { ( sleep_ms 1 ) }
            = r + r 1
        }
        ( tcp_close_listener lc )
    } )
    ( runtime_run )
    ?? client { T t → { : i _j ( thread_join t ) } F _ → {} }
    ( runtime_shutdown )
    ( nurl_print `workers=` ) ( nurl_print ? == workers 1 `one` `more` )
    ( nurl_print ` acceptors=` ) ( nurl_print_int k )
    ( nurl_print ` at once=` ) ( nurl_print_int width )
    ( nurl_print ` taken=` ) ( nurl_print_int ( atomic_load taken ) )
    ( nurl_print ` late=` ) ( nurl_print_int ( atomic_load late ) )
    ( nurl_print ` ended=` ) ( nurl_println_int ( atomic_load ended ) )
}

@ main → i {
    ( run_with 1 8 8 100 )
    ( run_with 4 8 8 100 )
    ( run_with 1 8 1 200 )
    ( run_with 4 8 1 200 )
    // more fibers than connections: the last of a round are not all needed
    ( run_with 4 32 8 50 )
    ^ 0
}
