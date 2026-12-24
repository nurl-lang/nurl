// net_sim_clients.nu — http-client over the simulated network (agora #249,
// DST): it dials through a NetDialer made from a NetSim node (std/net_sim.nu's
// netsim_dialer) instead of the kernel's TCP and runs unchanged against the
// HttpApp facade served on node 1, in plaintext and over TLS (#250, #289:
// netsim_listen_tls). Every byte crosses the sans-IO TCP/IP stacks and the
// simulated bus; no operating system socket is opened (strace shows none).
//
// The PostgreSQL client's test of the same is its package's own
// (packages/psql/tests/sim_test.nu).
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/net_sim.nu`
$ `stdlib/std/x509_gen.nu`
$ `packages/http/src/http.nu`
$ `packages/http-client/src/http_client.nu`

: ~ i g_fail 0

@ check s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `ok` `FAIL` )
    ( nurl_print `\n` )
    ? ! ok { = g_fail + g_fail 1 } {}
}

// ── node 1: the HttpApp facade, as main() would build it ──────────────
@ build_app → HttpApp {
    : HttpApp a ( http_app_new )
    ( http_app_quiet a )
    ( http_app_get a `/hello/:name` \ HttpRequest req Params p → HttpResponse {
        : String out ( string_from `hello ` )
        ?? ( params_get p `name` ) {
            T nm → { ( string_push_str out ( string_data nm ) ) }
            F _ → {}
        }
        ^ ( response_text 200 ( string_data out ) )
    } )
    ^ a
}

@ main → i {
    : NetSim net ( netsim_new 3 11 0 1 0 )
    : TcpListener hl ?? ( netsim_listen net 1 80 ) { T x → x F _ → { ( check `listen on node 1: ` F ) ^ 1 } }
    : TcpListener hstop ( TcpListener_share hl )
    : !Thread ThreadErr hsrv ( thread_spawn \ → v { : i _rc ( http_app_serve ( build_app ) ( TcpListener_share hl ) ) } )
    // TLS on the simulated network: an identity generated in memory and an
    // HttpApp on a TLS listener (node 1, 443).
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : ( Arc TlsIdent ) id ?? ( tls_ident_pem ( string_clone . cert cert_pem ) ( string_clone . cert key_pem ) ) {
        T x → x
        F _ → {
            ( check `a TLS identity: ` F )
            ^ 1
        }
    }
    : TcpListener tl ?? ( netsim_listen_tls net 1 443 ( arc_clone [TlsIdent] id ) `http/1.1` ) {
        T x → x
        F _ → {
            ( check `a TLS listener on node 1: ` F )
            ^ 1
        }
    }
    : TcpListener tstop ( TcpListener_share tl )
    : !Thread ThreadErr tsrv ( thread_spawn \ → v { : i _rc ( http_app_serve ( build_app ) ( TcpListener_share tl ) ) } )

    // ── http-client from node 0 ──
    : HttpClient hc ( http_client_new )
    ( http_client_set_dialer hc ( netsim_dialer net 0 ) )
    ( http_client_set_timeout hc 5000 )
    ?? ( http_client_get hc `http://10.0.0.2/hello/sim` ) {
        T r → { ( check `http-client over the sim: 200 hello sim: ` & == . r status 200 ( slice_bytes_eq ( slice_from_vec [u] . r body ) ( slice_of_str `hello sim` ) ) ) }
        F e → { ( check `http-client over the sim: 200 hello sim: ` F ) ( nurl_print ( http_client_err_name e ) ) ( nurl_print `\n` ) }
    }
    ?? ( http_client_get hc `http://10.0.0.2/hello/again` ) {
        T r → { ( check `a second request on the client's connection: ` == . r status 200 ) }
        F _ → { ( check `a second request on the client's connection: ` F ) }
    }
    ( http_client_set_verify hc F )
    ?? ( http_client_get hc `https://10.0.0.2/hello/tls` ) {
        T r → { ( check `https over the sim: 200 hello tls: ` & == . r status 200 ( slice_bytes_eq ( slice_from_vec [u] . r body ) ( slice_of_str `hello tls` ) ) ) }
        F e → { ( check `https over the sim: 200 hello tls: ` F ) ( nurl_print ( http_client_err_name e ) ) ( nurl_print `\n` ) }
    }
    ?? ( http_client_get hc `https://10.0.0.2/hello/again` ) {
        T r → { ( check `a second https request: ` == . r status 200 ) }
        F _ → { ( check `a second https request: ` F ) }
    }

    ( tcp_close_listener hstop )
    ( tcp_close_listener tstop )
    ?? hsrv { T t → { ( thread_join t ) } F _ → { ( check `http server thread: ` F ) } }
    ?? tsrv { T t → { ( thread_join t ) } F _ → { ( check `https server thread: ` F ) } }
    ( nurl_print ? == g_fail 0 `net_sim_clients: all ok\n` `net_sim_clients: FAILURES\n` )
    ^ ? == g_fail 0 0 1
}
