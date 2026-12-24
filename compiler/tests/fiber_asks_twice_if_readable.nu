// fiber_asks_twice_if_readable.nu — a fiber asks whether a socket can be read
// now, is told yes, and asks again before it reads: yes again. The answer used
// up the readiness event it came from, so the second one was no, and a wait
// after that lasted until the deadline (an HTTP/2 client's reader asks so).
// More than four fibers: with fewer a wait spins and asks the socket.
//
// requires: live

$ `stdlib/core/vec.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/net.nu`

@ yes s label b v → v { ( nurl_print label ) ( nurl_println ? v ` yes` ` no` ) }

@ bytes5 → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ~ > 5 ( vec_len [u] v ) { ( vec_push [u] v 65 ) }
    ^ v
}

@ reader TcpConn c → v {
    ( yes `readable at first:` ( tcp_read_ready c ) )
    ( yes `waited for:` == 1 ( tcp_wait_io c T F 5000 ) )
    ( yes `readable:` ( tcp_read_ready c ) )
    ( yes `still readable:` ( tcp_read_ready c ) )
    : ( Vec u ) got ( vec_new [u] )
    ?? ( tcp_try_read_into c got 100 ) { T n → { ( nurl_print `read ` ) ( nurl_println_int n ) } F e → { ( nurl_println ( net_err_name e ) ) } }
    ( yes `readable once read:` ( tcp_read_ready c ) )
}

@ main → i {
    ( runtime_init 2 )
    : Atomic over ( atomic_new 0 )
    : ~ i k 0
    ~ < k 8 {
        ( spawn \ → v { ~ == 0 ( atomic_load over ) { ( sleep_ms 5 ) } } )
        = k + k 1
    }
    ?? ( tcp_listen `127.0.0.1` 0 ) {
        T l → {
            : i port ( tcp_local_port l )
            ( fiber_join ( spawn_joinable \ → v {
                ?? ( tcp_connect `127.0.0.1` port ) {
                    T c → {
                        ?? ( tcp_accept l ) {
                            T other → {
                                : Fiber f ( spawn_joinable \ → v { ( reader c ) } )
                                ( sleep_ms 50 )
                                ?? ( tcp_write_all other ( bytes5 ) ) { T _ → {} F e → { ( nurl_println ( net_err_name e ) ) } }
                                ( fiber_join f )
                            }
                            F e → { ( nurl_println ( net_err_name e ) ) }
                        }
                    }
                    F e → { ( nurl_println ( net_err_name e ) ) }
                }
            } ) )
        }
        F e → { ( nurl_println ( net_err_name e ) ) }
    }
    ( atomic_store over 1 )
    ( runtime_shutdown )
    ^ 0
}
