// net_full_duplex_fibers.nu — two fibers, one socket pair, 8 MB each
// way at once.
//
// One end echoes: tcp_read_into a piece, tcp_write_all it back. The other
// end pumps 8 MB in and reads the echo back while it still sends, never
// waiting on one direction alone (try reads and writes, tcp_wait_io), so
// neither end can hold the other up whatever the sockets' buffers hold.
// The echo's writes fill its send buffer and park it for room, while the
// pump's bytes keep raising readiness on the same socket. On Windows a
// socket has at most one readiness notification queued, and an edge that
// comes while one waits there is dropped: the echo's "room to write"
// edge, raised while the pump's bytes had a notification queued, never
// came, and it slept on an empty send buffer (AGORA-1235). One worker
// makes that order the usual one: the poller cannot dequeue while the
// pump runs. Every wait is bounded (tcp_set_timeout), so a lost edge
// ends the run short instead of hanging it.
// requires: live fibers

// Port 18979, unique across the corpus.

$ `stdlib/core/vec.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/channel.nu`

// Byte k of the stream: a pattern no piece, segment or window boundary
// lines up with.
@ byte_at i k → u { ^ # u & ^^ * k 31 >> k 9 255 }

// The echo: every byte back, until the pump closes.
@ echo TcpConn c → v {
    : ( Vec u ) buf ( vec_with_cap [u] 65536 )
    ~ T {
        ( vec_clear [u] buf )
        ?? ( tcp_read_into c buf 65536 ) {
            T _ → { ?? ( tcp_write_all c buf ) { T _ → {} F _ → { break } } }
            F _ → { break }
        }
    }
}

// The pump: `total` bytes out in 64 KB pieces while the echo comes back.
// Sends what went out, then what came back (-1: a byte that was not the
// one sent).
@ pump TcpConn c i total ( Channel i ) out → v {
    : ( Vec u ) wire ( vec_with_cap [u] 65536 )
    : ( Vec u ) buf ( vec_with_cap [u] 65536 )
    : ~ i made 0  // stream bytes put in `wire` so far
    : ~ i woff 0  // of `wire`, sent
    : ~ i got 0
    : ~ b same T
    : ~ b ok T
    ~ & ok < got total {
        : ~ b moved F
        ? & == woff ( vec_len [u] wire ) < made total {
            ( vec_clear [u] wire )
            = woff 0
            : i n ? < - total made 65536 - total made 65536
            : ~ i k 0
            ~ < k n { ( vec_push [u] wire ( byte_at + made k ) ) = k + k 1 }
            = made + made n
        } {}
        ? < woff ( vec_len [u] wire ) {
            ?? ( tcp_try_write_wire c wire woff ) { T w → { ? > w 0 { = woff + woff w = moved T } {} } F _ → { = ok F } }
        } {}
        ( vec_clear [u] buf )
        ?? ( tcp_try_read_into c buf 65536 ) {
            T n → {
                : ~ i k 0
                ~ < k n {
                    ? != ( vec_at [u] buf k ) ( byte_at + got k ) { = same F } {}
                    = k + k 1
                }
                = got + got n
                ? > n 0 { = moved T } {}
            }
            F _ → { = ok F }
        }
        ? & ok ! moved {
            ? <= ( tcp_wait_io c T < woff ( vec_len [u] wire ) 5000 ) 0 { = ok F } {}
        } {}
    }
    : i sent - made - ( vec_len [u] wire ) woff
    : b _s ( chan_send [i] out sent )
    : b _g ( chan_send [i] out ? same got -1 )
}

@ result s what i n i total → v {
    ( nurl_print what )
    ? == n total { ( nurl_println `=ok` ) } {
        ( nurl_print `=FAIL ` ) ( nurl_print_int n ) ( nurl_print ` of ` ) ( nurl_print_int total ) ( nurl_println `` )
    }
}

@ main → i {
    ( runtime_init 1 )
    : i total 8388608
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 18979 ) { T x → x F _ → { ( nurl_println `listen=FAIL` ) ^ 1 } }
    : TcpConn a ?? ( tcp_connect `127.0.0.1` 18979 ) { T x → x F _ → { ( nurl_println `connect=FAIL` ) ^ 1 } }
    : TcpConn b ?? ( tcp_accept l ) { T x → x F _ → { ( nurl_println `accept=FAIL` ) ^ 1 } }
    // a lost readiness ends its wait after 5 s, not never
    ( tcp_set_timeout a 5000 )
    ( tcp_set_timeout b 5000 )
    : ( Channel i ) res ( chan_new [i] )
    : ( Channel i ) r2 ( Channel_share [i] res )
    ( spawn \ → v { ( echo b ) } )
    ( spawn \ → v { ( pump a total r2 ) } )
    : i sent ?? ( chan_recv [i] res ) { T x → x F → -2 }
    : i got ?? ( chan_recv [i] res ) { T x → x F → -2 }
    ( result `sent` sent total )
    ( result `echoed` got total )
    ( tcp_close_listener l )
    // both fibers end before the runtime does: the echo on the end of
    // stream the pump's close gives it (a fiber still parked at shutdown
    // is never resumed, and what it holds is lost)
    ( runtime_run )
    ( runtime_shutdown )
    ^ 0
}
