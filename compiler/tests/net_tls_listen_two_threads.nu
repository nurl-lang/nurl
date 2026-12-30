// net_tls_listen_two_threads.nu — two threads open TLS listeners at the same
// time, change their certificates and close them: each listener keeps its own.

$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/tls_server.nu`

@ sites i key → ( Arc TlsSites ) {
    : ( Vec u ) priv ( vec_zeroed [u] 32 )
    ( vec_put [u] priv 31 # u key )
    : ( Arc TlsIdent ) id ( tls_ident_ec ( vec_zeroed [u] 8 ) priv )
    ^ ( arc_new [TlsSites] ( tls_sites_new ( tls_cert_set id @ ?( Arc TlsIdent ) { F } ) F ) )
}

@ serves TcpListener l → s { ^ ?? ( tcp_listener_sites l ) { T _ → `sites` F → `none` } }

@ serve i key → i {
    : ( Arc TlsSites ) mine ( sites key )
    : ~ i good 0
    : ~ i k 0
    ~ < k 50 {
        ?? ( tcp_listen_tls_sites `127.0.0.1` 0 16 mine `h2` ) {
            T l → {
                : b open != 0 ( nurl_str_eq ( serves l ) `sites` )
                : b changed ( tcp_listener_set_sites l mine )
                ( tcp_close_listener l )
                ? & & open changed ! ( tcp_listener_set_sites l mine ) { = good + good 1 } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ good
}

@ main → i {
    ?? ( thread_spawn \ → v { ( nurl_println ( nurl_str_int ( serve 7 ) ) ) } ) {
        T t → {
            : i here ( serve 9 )
            : i _joined ( thread_join t )
            ( nurl_println ( nurl_str_int here ) )
        }
        F _ → { ( nurl_println `no thread` ) }
    }
    ^ 0
}
