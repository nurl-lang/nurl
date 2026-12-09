// closure_capture_taken_over_copied.nu — a closure's capture handed to a
// function that takes it over without keeping it is handed a copy: the
// env still owns the capture and drops it.
//
// The accepted connection is captured by a spawned body and handed to
// `serve`, which hands what `tcp_conn_complete_tls` gives back (the
// connection itself, on a plain listener) to `ctx_new`, which keeps it.
// `serve` takes its parameter over (the ownership engine's answer at
// module end), though it keeps nothing itself. Handed the capture as it
// was, `serve` released the connection and the env released it again
// (a use after free, under AddressSanitizer).
// requires: fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/net.nu`

: Ctx { TcpConn c ( Vec u ) buf i id }

@ ctx_new TcpConn c i id → Ctx {
    ^ @ Ctx { c ( vec_new [u] ) id }
}

@ serve TcpListener l i id TcpConn c0 → v {
    : TcpConn c ?? ( tcp_conn_complete_tls l c0 ) { T x → x F _ → { ^ v } }
    : ~ Ctx cx ( ctx_new c id )
    ?? ( tcp_write_str . cx c `served\n` ) { T _ → {} F _ → {} }
    ( tcp_close_conn . cx c )
}

@ __port TcpListener l → i {
    : String address ( tcp_local_addr l )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len address ) {
        : i ch ( string_get address k )
        ? == ch 58 { = port 0 } { ? & >= ch 48 <= ch 57 { = port + * port 10 - ch 48 } {} }
        = k + k 1
    }
    ^ port
}

@ main → i {
    ( runtime_init 2 )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ 1 } }
    : i port ( __port l )
    ( spawn \ → v {
        : ~ i k 0
        ~ < k 3 {
            ?? ( tcp_connect `127.0.0.1` port ) {
                T c → {
                    : ( Vec u ) b ( vec_new [u] )
                    // (the answer, to the server's close: one read may
                    // bring only part of it)
                    ~ < ( vec_len [u] b ) 64 {
                        ?? ( tcp_read_into c b 64 ) { T _ → {} F _ → { break } }
                    }
                    ( nurl_println ? == ( vec_len [u] b ) 7 `served` `no answer` )
                    ( tcp_close_conn c )
                }
                F _ → { ( nurl_println `no connection` ) }
            }
            = k + k 1
        }
    } )
    ( spawn \ → v {
        : ~ i k 0
        ~ < k 3 {
            ?? ( tcp_accept_transport l ) {
                T c → {
                    : i id k
                    ( spawn_owned \ → v { ( serve l id c ) } )
                }
                F _ → {}
            }
            = k + k 1
        }
    } )
    ( runtime_run )
    ^ 0
}
