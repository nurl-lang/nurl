// net_reset_tls.nu — a reset under TLS is NetReset too, on a transport that is
// not the system's socket: a waiting read says it and so does one that does
// not wait. The server's node goes down while the client's connection is up;
// what the client sends next is answered with a reset.
//
// requires: live

$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/net_sim.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/x509_gen.nu`

@ said ! i NetErr got → s { ^ ?? got { T _ → `bytes` F e → ( net_err_name e ) } }

@ check NetSim net i port ( Arc TlsIdent ) id b waits → v {
    : TcpListener l ?? ( netsim_listen_tls net 0 port id `echo` ) { T x → x F _ → { ( nurl_panic `no listener` ) } }
    : !Thread ThreadErr th ( thread_spawn \ → v {
        : TcpConn c ?? ( tcp_accept l ) { T x → x F _ → { ^ } }
        ?? ( tcp_write_str c `hello` ) { T _ → {} F _ → {} }
        // (it stays open until the client has said that it read this)
        : ( Vec u ) more ( vec_new [u] )
        ?? ( tcp_read_into c more 100 ) { T _ → {} F _ → {} }
        ( netsim_crash net 0 )
    } )
    : TcpConn c ?? ( netsim_connect net 1 `10.0.0.1` port 5000 ) { T x → x F _ → { ( nurl_panic `no connection` ) } }
    ?? ( tcp_starttls c `localhost` F ) { T _ → {} F _ → ( nurl_println `no handshake` ) }
    ( tcp_set_timeout c 5000 )
    : ( Vec u ) got ( vec_new [u] )
    ( nurl_print `before: ` ) ( nurl_println ( said ( tcp_read_into c got 100 ) ) )
    ?? ( tcp_write_str c `read it` ) { T _ → {} F _ → {} }
    ?? th { T h → { : i _j ( thread_join h ) } F _ → {} }
    ?? ( tcp_write_str c `is anybody there` ) { T _ → {} F _ → {} }
    ? waits {
        ( nurl_print `a read that waits: ` ) ( nurl_println ( said ( tcp_read_into c got 100 ) ) )
    } {
        : i t0 ( monotonic_ms )
        : ~ ! i NetErr r ( tcp_try_read_into c got 100 )
        ~ && ?? r { T n → == n 0 F _ → F } < - ( monotonic_ms ) t0 5000 {
            ( sleep_ms 1 )
            = r ( tcp_try_read_into c got 100 )
        }
        ( nurl_print `a read that does not: ` ) ( nurl_println ( said r ) )
    }
}

@ main → i {
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : ( Arc TlsIdent ) id ?? ( tls_ident_pem ( string_clone . cert cert_pem ) ( string_clone . cert key_pem ) ) { T x → x F _ → { ( nurl_panic `no identity` ) } }
    ( check ( netsim_new 2 7 0 1 0 ) 443 ( arc_clone [TlsIdent] id ) T )
    ( check ( netsim_new 2 8 0 1 0 ) 443 id F )
    ^ 0
}
