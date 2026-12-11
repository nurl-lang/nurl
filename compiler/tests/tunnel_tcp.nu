// tunnel_tcp: two connections joined into one byte tunnel (ext/tunnel.nu).
//
// A relay accepts a client and joins it to an echo server. What the
// client sends comes back through both legs. A large write and a large
// read run at once, so neither direction may wait on the other. Bytes the
// relay already held for the echo side (as a proxy holds what came with
// a head) go first. The client's close ends the tunnel as "a closed". A
// tunnel nobody uses ends on its idle bound.
// requires: live fibers

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/tunnel.nu`

: ~ i g_bad 0

@ check b ok s what → v {
    ( nurl_print what ) ( nurl_println ? ok `: ok` `: FAIL` )
    ? ! ok { = g_bad + g_bad 1 } {}
}

// echo: every byte back, until the peer closes (what it read and wrote
// counted, said only when the run goes wrong)
@ echo_server TcpListener l Atomic rd Atomic wr → v {
    ~ T {
        ?? ( tcp_accept_async l ) {
            T c → {
                : Atomic rd2 ( Atomic_share rd )
                : Atomic wr2 ( Atomic_share wr )
                ( spawn \ → v {
                    : ( Vec u ) buf ( vec_new [u] )
                    ~ T {
                        ( vec_clear [u] buf )
                        ?? ( tcp_read_into c buf 65536 ) {
                            T n → {
                                : i _r ( atomic_add rd2 n )
                                ?? ( tcp_write_all c buf ) { T _ → { : i _w ( atomic_add wr2 n ) } F _ → { break } }
                            }
                            F _ → { break }
                        }
                    }
                    ( tcp_close_conn c )
                } )
            }
            F _ → { break }
        }
    }
}

// the relay: one client joined to the echo server, its stats sent on `out`
// A relay that could not start: its whole record (end, both counts), so
// the reader takes three as from a tunnel and reports it.
@ __fail3 ( Channel i ) out → v {
    : b _a ( chan_send [i] out -1 )
    : b _b ( chan_send [i] out -1 )
    : b _c ( chan_send [i] out -1 )
}

@ relay TcpListener l i echo_port i idle ( Vec u ) pre ( Channel i ) out → v {
    ?? ( tcp_accept_async l ) {
        T c → {
            ?? ( tcp_connect `127.0.0.1` echo_port ) {
                T up → {
                    : TunnelStats st ( tunnel_tcp c up idle pre ( vec_new [u] ) )
                    ( tcp_close_conn up )
                    ( tcp_close_conn c )
                    : b _s ( chan_send [i] out . st end )
                    : b _t ( chan_send [i] out . st a_to_b )
                    : b _u ( chan_send [i] out . st b_to_a )
                }
                F _ → { ( __fail3 out ) }
            }
        }
        F _ → { ( __fail3 out ) }
    }
}

@ read_exact TcpConn c i n → ( Vec u ) {
    : ( Vec u ) got ( vec_new [u] )
    : ( Vec u ) buf ( vec_new [u] )
    ~ < ( vec_len [u] got ) n {
        ( vec_clear [u] buf )
        ?? ( tcp_read_into c buf 65536 ) { T _ → { ( bytes_extend_bytes got buf ) } F _ → { break } }
    }
    ^ got
}

// the client: the held bytes, an echo, then 4 MB each way at once (a
// writer thread; this one reads). 0 when all came back as sent.
// (said only when the run goes wrong: what the client saw)
@ diag s what NetErr e i sent i got → v {
    ( nurl_print what ) ( nurl_print `: ` ) ( nurl_print ( net_err_name e ) )
    ( nurl_print ` sent=` ) ( nurl_print_int sent ) ( nurl_print ` got=` ) ( nurl_print_int got ) ( nurl_println `` )
}

@ client → i {
    : TcpConn c ?? ( tcp_connect `127.0.0.1` 18969 ) { T x → x F _ → { ^ 100 } }
    : ~ i bad 0
    ?? ( tcp_write_all c ( bytes_from_str `hello` ) ) { T _ → {} F _ → { = bad + bad 1 } }
    : ( Vec u ) g ( read_exact c 9 )
    ? ! ( bytes_eq g ( bytes_from_str `pre:hello` ) ) { = bad + bad 1 } {}
    : i big 4194304
    : ( Vec u ) data ( vec_new [u] )
    : ~ i k 0
    ~ < k big { ( vec_push [u] data # u % * k 7 251 ) = k + k 1 }
    // one fiber writes and reads without waiting on either: the echo's
    // bytes come back while ours still go out
    : ( Vec u ) back ( vec_new [u] )
    : ~ i off 0
    ~ | < off big < ( vec_len [u] back ) big {
        : ~ b moved F
        ? < off big {
            ?? ( tcp_try_write_wire c data off ) { T w → { ? > w 0 { = off + off w = moved T } {} } F e → { ( diag `client write` e off ( vec_len [u] back ) ) break } }
        } {}
        ?? ( tcp_try_read_into c back 65536 ) { T n → { ? > n 0 { = moved T } {} } F e → { ( diag `client read` e off ( vec_len [u] back ) ) break } }
        ? ! moved { : i _w ( tcp_wait_io c T < off big 1000 ) } {}
    }
    ? ! ( bytes_eq back data ) { = bad + bad 2 } {}
    ( tcp_close_conn c )
    ^ bad
}

@ main → i {
    ( runtime_init 2 )
    : TcpListener el ?? ( tcp_listen `127.0.0.1` 18968 ) { T x → x F _ → { ( nurl_println `listen failed` ) ^ 1 } }
    : TcpListener rl ?? ( tcp_listen `127.0.0.1` 18969 ) { T x → x F _ → { ( nurl_println `listen failed` ) ^ 1 } }
    : Atomic erd ( atomic_new 0 )
    : Atomic ewr ( atomic_new 0 )
    : Atomic erd2 ( Atomic_share erd )
    : Atomic ewr2 ( Atomic_share ewr )
    ( spawn \ → v { ( echo_server el erd2 ewr2 ) } )
    : ( Channel i ) stats ( chan_new [i] )
    : ( Channel i ) s2 ( Channel_share [i] stats )
    // bytes the relay holds for the echo side before the client sends any
    ( spawn \ → v { ( relay rl 18968 5000 ( bytes_from_str `pre:` ) s2 ) } )
    : ( Channel i ) res ( chan_new [i] )
    : ( Channel i ) r2 ( Channel_share [i] res )
    : Thread t ?? ( thread_spawn \ → v { : b _s ( chan_send [i] r2 ( client ) ) } ) { T x → x F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    : i cr ?? ( chan_recv [i] res ) { T x → x F → -1 }
    ( thread_join t )
    ( check == cr 0 `the bytes held for one side, then an echo, and 4 MB each way at once` )
    : i end ?? ( chan_recv [i] stats ) { T x → x F → -1 }
    : i ab ?? ( chan_recv [i] stats ) { T x → x F → -1 }
    : i ba ?? ( chan_recv [i] stats ) { T x → x F → -1 }
    ( check == end ( tunnel_end_a_closed ) `the client's close ends the tunnel` )
    ( check == ab + 5 4194304 `bytes counted client to server` )
    ( check == ba + 9 4194304 `bytes counted server to client` )
    ? > g_bad 0 {
        ( nurl_print `client=` ) ( nurl_print_int cr ) ( nurl_print ` end=` ) ( nurl_print_int end )
        ( nurl_print ` a_to_b=` ) ( nurl_print_int ab ) ( nurl_print ` b_to_a=` ) ( nurl_print_int ba )
        ( nurl_print ` echo_read=` ) ( nurl_print_int ( atomic_load erd ) ) ( nurl_print ` echo_wrote=` ) ( nurl_print_int ( atomic_load ewr ) ) ( nurl_println `` )
    } {}
    // a tunnel nobody uses ends on its idle bound
    : TcpListener rl2 ?? ( tcp_listen `127.0.0.1` 18970 ) { T x → x F _ → { ( nurl_println `listen failed` ) ^ 1 } }
    : ( Channel i ) s3 ( Channel_share [i] stats )
    ( spawn \ → v { ( relay rl2 18968 300 ( vec_new [u] ) s3 ) } )
    : i t0 ( monotonic_ms )
    : TcpConn idle ?? ( tcp_connect `127.0.0.1` 18970 ) { T x → x F _ → { ( nurl_println `connect failed` ) ^ 1 } }
    : i iend ?? ( chan_recv [i] stats ) { T x → x F → -1 }
    : i _a ?? ( chan_recv [i] stats ) { T x → x F → -1 }
    : i _b ?? ( chan_recv [i] stats ) { T x → x F → -1 }
    : i took - ( monotonic_ms ) t0
    ( check & == iend ( tunnel_end_idle ) & >= took 250 < took 3000 `an idle tunnel ends on its bound` )
    ( tcp_close_conn idle )
    ( tcp_close_listener el )
    // every fiber ends before the runtime does: the echo server's accept
    // loop on the listener's close, its last connection's fiber on the
    // idle tunnel's close (a fiber still parked at shutdown is never
    // resumed, and what it holds is lost)
    ( runtime_run )
    ( runtime_shutdown )
    ? == g_bad 0 { ( nurl_println `tunnel_tcp: all checks passed` ) } { ( nurl_println `tunnel_tcp: FAILURES` ) }
    ^ g_bad
}
