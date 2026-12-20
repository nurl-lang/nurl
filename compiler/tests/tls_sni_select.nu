// tls_sni_select.nu — several certificates on one address, chosen by the
// name the client asks for (SNI, RFC 6066 §3), and replaced while the
// listener serves.
//
// The choice lives in `__srv_pick_cert` on the shared `SrvHs` (std/
// tls_server.nu TlsSites), so the TCP listener and the QUIC handshake
// get it from the same lines. What is asserted:
//
//   message level (offline, the RFC 9001 A.2 ClientHello with its
//   server_name rewritten)
//     exact_name           a name registered exactly gets its set
//     name_case_dot        case and a trailing dot do not matter
//     wildcard             *.example.com covers x.example.com …
//     wildcard_any_depth   … and z.y.example.com
//     longest_wildcard     *.b.example.com wins over *.example.com
//     exact_over_wildcard  a.example.com wins over *.example.com
//     apex_is_not_wild     example.com itself is not under *.example.com
//     unknown_default      a name nothing matches gets the default set
//     no_sni_default       so does a hello without server_name
//     strict_unknown       strict sites refuse it: unrecognized_name (112)
//     malformed_sni        a leading dot, an empty label, a `*` or a second
//                          trailing dot in the hello's name: no name (the
//                          default set), never a wildcard's
//     strict_malformed     …and strict sites refuse it (112)
//     strict_no_sni        and the hello without a name
//     pq_twin_in_set       within a set, signature_algorithms still pick
//                          its ML-DSA twin (and the classical leaf for a
//                          classical client)
//     pair_must_match      a key that is not its leaf's is refused at load
//     bad_names            malformed names and a second mapping of one
//                          name are refused
//     ticket_bound         a ticket opens only under the name it was
//                          issued under
//
//   end to end (tcp_listen_tls_sites + the NURL client)
//     e2e_a / e2e_w / e2e_default   each name is shown its own leaf
//     e2e_swap             tcp_listener_set_sites: the next handshake is
//                          shown the new leaf, and the connection made
//                          before the swap still works
//
// requires: live fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/pkey.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/tls_server.nu`
$ `stdlib/std/net.nu`

@ chk s label b ok → b {
    ( nurl_print label )
    ( nurl_print ? ok ` ok\n` ` FAIL\n` )
    ^ ok
}

@ hx s raw → ( Vec u ) {
    ?? ( bytes_from_hex raw ) { T v → ^ v F _ → ^ ( vec_new [u] ) }
}

// The RFC 9001 Appendix A.2 ClientHello: server_name example.com, an
// x25519 share, ALPN "alpn", classical signature_algorithms only.
@ client_hello → ( Vec u ) {
    ^ ( hx `010000ed0303ebf8fa56f12939b9584a3896472ec40bb863cfd3e86804fe3a47f06a2b69484c00000413011302010000c000000010000e00000b6578616d706c652e636f6dff01000100000a00080006001d0017001800100007000504616c706e000500050100000000003300260024001d00209370b2c9caa47fbabaf4559fedba753de171fa71f50f1ce15d43e994ec74d748002b0003020304000d0010000e0403050306030203080408050806002d00020101001c00024001003900320408ffffffffffffffff05048000ffff07048000ffff0801100104800075300901100f088394c8f03e51570806048000ffff` )
}

// The same hello with server_name `name` ("" drops the extension) and,
// when `algs` is not empty, signature_algorithms `algs`; lengths fixed up.
@ hello_for s name ( Vec u ) algs → ( Vec u ) {
    : ( Vec u ) ch ( client_hello )
    : i sidlen ( _t_bget ch 38 )
    : i p1 + 39 sidlen
    : i cslen ( _rdint ch p1 2 )
    : i p2 + + p1 2 cslen
    : i complen ( _t_bget ch p2 )
    : i p3 + + p2 1 complen
    : i extlen ( _rdint ch p3 2 )
    : i es + p3 2
    : i ee + es extlen
    : ( Vec u ) head ( bytes_slice ch 4 p3 )
    : ( Vec u ) exts ( vec_new [u] )
    : ~ i p es
    ~ < + p 4 ee {
        : i t ( _rdint ch p 2 )
        : i l ( _rdint ch + p 2 2 )
        ? == t 0 {
            : ( Slice u ) nv ( slice_of_str name )
            : i nl ( slice_len [u] nv )
            ? > nl 0 {
                : ( Vec u ) entry ( vec_new [u] )
                ( vec_push [u] entry # u 0 )
                ( _tls_u16 entry nl )
                : ~ i k 0
                ~ < k nl {
                    ( vec_push [u] entry # u ( slice_byte nv k ) )
                    = k + k 1
                }
                : ( Vec u ) body ( vec_new [u] )
                ( _blk16 body entry )
                ( _tls_u16 exts 0 )
                ( _blk16 exts body )
            } {}
        } {
            ? & == t 13 > ( vec_len [u] algs ) 0 {
                : ( Vec u ) body ( vec_new [u] )
                ( _blk16 body algs )
                ( _tls_u16 exts 13 )
                ( _blk16 exts body )
            } {
                : ( Vec u ) e ( bytes_slice ch p + + p 4 l )
                ( bytes_extend_bytes exts e )
            }
        }
        = p + + p 4 l
    }
    : ( Vec u ) body ( vec_new [u] )
    ( bytes_extend_bytes body head )
    ( _blk16 body exts )
    : ( Vec u ) out ( vec_new [u] )
    ( vec_push [u] out # u 1 )
    ( _u24 out ( vec_len [u] body ) )
    ( bytes_extend_bytes out body )
    ^ out
}

// Does `hay` hold `needle` anywhere?
@ holds ( Vec u ) hay ( Vec u ) needle → b {
    : i n ( vec_len [u] hay )
    : i m ( vec_len [u] needle )
    ? | == m 0 > m n { ^ F } {}
    : ~ i i0 0
    ~ <= + i0 m n {
        : ~ i k 0
        ~ & < k m == ( _t_bget hay + i0 k ) ( _t_bget needle k ) { = k + k 1 }
        ? == k m { ^ T } {}
        = i0 + i0 1
    }
    ^ F
}

: Id { ( Vec u ) chain ( Arc TlsIdent ) id }

@ ec_id s cn → Id {
    : X509SelfSigned x ( x509_selfsigned_p256 cn 1 )
    : ( Vec u ) der ?? ( pem_to_der ( string_data . x cert_pem ) ) { T d → d F _ → ( vec_new [u] ) }
    : ( Vec u ) chain ( tls_cert_entry der )
    : ( Vec u ) priv ?? ( ec_p256_priv_from_pem ( string_data . x key_pem ) ) { T k → k F _ → ( vec_new [u] ) }
    ^ @ Id { ( bytes_slice chain 0 ( vec_len [u] chain ) ) ( tls_ident_ec chain priv ) }
}

@ ml_id s cn → Id {
    : X509SelfSigned x ( x509_selfsigned_mldsa 65 cn 1 )
    : ( Vec u ) der ?? ( pem_to_der ( string_data . x cert_pem ) ) { T d → d F _ → ( vec_new [u] ) }
    : ( Vec u ) chain ( tls_cert_entry der )
    : ( Vec u ) sk ?? ( mldsa_priv_from_pem ( string_data . x key_pem ) ) {
        T k → ( bytes_slice . k sk 0 ( vec_len [u] . k sk ) )
        F _ → ( vec_new [u] )
    }
    ^ @ Id { ( bytes_slice chain 0 ( vec_len [u] chain ) ) ( tls_ident_mldsa chain 65 sk ) }
}

// The first flight a handshake over `sites` answers `ch` with (empty when
// it refuses), and the alert it refused with through the result's
// first byte position: [rc] ++ out_hs.
@ flight ( Arc TlsSites ) sites ( Vec u ) ch → ( Vec u ) {
    : ( Vec u ) prefs ( tls_alpn_pack `alpn` )
    : SrvHs hs ( _srv_hs_new_sites sites prefs )
    : i rc ( _srv_hs_client_hello hs ch )
    : ( Vec u ) out ( vec_new [u] )
    ( vec_push [u] out # u rc )
    ? == rc 0 { ( bytes_extend_bytes out ( _srv_hs_out_hs hs ) ) } {}
    ^ out
}

// Was `ch` shown `want`'s leaf?
@ shown ( Arc TlsSites ) sites ( Vec u ) ch Id want → b {
    : ( Vec u ) f ( flight sites ch )
    ^ & == ( _t_bget f 0 ) 0 ( holds f . want chain )
}

: ~ i g_served 0

@ main → i {
    : ~ b all T
    : Id dflt ( ec_id `default.test` )
    : Id a ( ec_id `a.example.com` )
    : Id w ( ec_id `w.example.com` )
    : Id w2 ( ec_id `w2.b.example.com` )
    : Id p ( ec_id `pq.test` )
    : Id pm ( ml_id `pq.test` )
    : ( Vec u ) none ( vec_new [u] )

    : TlsSites s ( tls_sites_new ( tls_cert_set . dflt id @ ?( Arc TlsIdent ) { F } ) F )
    : i ka ( tls_sites_add s ( tls_cert_set . a id @ ?( Arc TlsIdent ) { F } ) )
    : i kw ( tls_sites_add s ( tls_cert_set . w id @ ?( Arc TlsIdent ) { F } ) )
    : i kw2 ( tls_sites_add s ( tls_cert_set . w2 id @ ?( Arc TlsIdent ) { F } ) )
    : i kp ( tls_sites_add s ( tls_cert_set . p id @ ?( Arc TlsIdent ) { T ( arc_clone [TlsIdent] . pm id ) } ) )
    : b named & & & & ( tls_sites_name s ka `a.example.com` ) ( tls_sites_name s kw `*.example.com` )
    ( tls_sites_name s kw2 `*.B.Example.com` ) ( tls_sites_name s kp `pq.test` ) ( tls_sites_name s 0 `default.test` )
    = all & all ( chk `names_mapped        ` named )

    // malformed, or mapped already
    : b bad_ok & & & & & & & & ! ( tls_sites_name s ka `x.example.com..` ) ! ( tls_sites_name s ka `` ) ! ( tls_sites_name s ka `a..b` ) ! ( tls_sites_name s ka `*a.com` )
    ! ( tls_sites_name s ka `a*.com` ) ! ( tls_sites_name s ka `*.` ) ! ( tls_sites_name s ka `a.example.com` )
    ! ( tls_sites_name s 99 `z.test` ) ! ( tls_sites_name s ka `sp ace.test` )
    = all & all ( chk `bad_names           ` bad_ok )
    = all & all ( chk `find_name           ` & == ( tls_sites_find_name s `*.EXAMPLE.com.` ) kw == ( tls_sites_find_name s `nope.test` ) -1 )

    // a key that is not the leaf's is refused when loaded (EC and ML-DSA)
    : X509SelfSigned m1 ( x509_selfsigned_p256 `m1.test` 1 )
    : X509SelfSigned m2 ( x509_selfsigned_p256 `m2.test` 1 )
    : X509SelfSigned q1 ( x509_selfsigned_mldsa 65 `q1.test` 1 )
    : X509SelfSigned q2 ( x509_selfsigned_mldsa 65 `q2.test` 1 )
    : b mism ?? ( tls_ident_pem . m1 cert_pem . m2 key_pem ) { T _ → F F e → != 0 ( nurl_str_eq ( net_err_name e ) `NetTlsKeyLoad` ) }
    : b qmism ?? ( tls_ident_pem . q1 cert_pem . q2 key_pem ) { T _ → F F e → != 0 ( nurl_str_eq ( net_err_name e ) `NetTlsKeyLoad` ) }
    : b match ?? ( tls_ident_pem . m1 cert_pem . m1 key_pem ) { T _ → T F _ → F }
    : b qmatch ?? ( tls_ident_pem . q1 cert_pem . q1 key_pem ) { T _ → T F _ → F }
    = all & all ( chk `pair_must_match     ` & & & mism qmism match qmatch )

    : ( Arc TlsSites ) sa ( arc_new [TlsSites] ( tls_sites_copy s ) )
    = all & all ( chk `exact_name          ` ( shown sa ( hello_for `a.example.com` none ) a ) )
    = all & all ( chk `name_case_dot       ` ( shown sa ( hello_for `A.Example.COM.` none ) a ) )
    = all & all ( chk `wildcard            ` ( shown sa ( hello_for `x.example.com` none ) w ) )
    = all & all ( chk `wildcard_any_depth  ` ( shown sa ( hello_for `z.y.example.com` none ) w ) )
    = all & all ( chk `longest_wildcard    ` ( shown sa ( hello_for `q.b.example.com` none ) w2 ) )
    = all & all ( chk `exact_over_wildcard ` ( shown sa ( hello_for `a.example.com` none ) a ) )
    = all & all ( chk `apex_is_not_wild    ` ( shown sa ( hello_for `example.com` none ) dflt ) )
    = all & all ( chk `unknown_default     ` ( shown sa ( hello_for `other.org` none ) dflt ) )
    = all & all ( chk `no_sni_default      ` ( shown sa ( hello_for `` none ) dflt ) )
    // a name that is not a host name matches nothing, a wildcard least of all
    : b mal & & & ( shown sa ( hello_for `.x.example.com` none ) dflt ) ( shown sa ( hello_for `x..example.com` none ) dflt )
    ( shown sa ( hello_for `*.example.com` none ) dflt ) ( shown sa ( hello_for `x.example.com..` none ) dflt )
    = all & all ( chk `malformed_sni       ` mal )
    : ( Vec u ) algs_pq ( hx `090504030804` )
    = all & all ( chk `pq_twin_in_set      ` & ( shown sa ( hello_for `pq.test` algs_pq ) pm ) ( shown sa ( hello_for `pq.test` none ) p ) )
    = all & all ( chk `no_twin_no_mldsa    ` ( shown sa ( hello_for `a.example.com` algs_pq ) a ) )

    : TlsSites st ( tls_sites_new ( tls_cert_set . dflt id @ ?( Arc TlsIdent ) { F } ) T )
    : i sa1 ( tls_sites_add st ( tls_cert_set . a id @ ?( Arc TlsIdent ) { F } ) )
    : b _n ( tls_sites_name st sa1 `a.example.com` )
    : ( Arc TlsSites ) sst ( arc_new [TlsSites] st )
    = all & all ( chk `strict_known        ` ( shown sst ( hello_for `a.example.com` none ) a ) )
    = all & all ( chk `strict_unknown      ` == ( _t_bget ( flight sst ( hello_for `other.org` none ) ) 0 ) 112 )
    = all & all ( chk `strict_no_sni       ` == ( _t_bget ( flight sst ( hello_for `` none ) ) 0 ) 112 )
    = all & all ( chk `strict_malformed    ` == ( _t_bget ( flight sst ( hello_for `.a.example.com` none ) ) 0 ) 112 )

    // a ticket opens under its own name only
    : ( Vec u ) psk ( hx `000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f` )
    : ( Vec u ) site_a ( hx `612e6578616d706c652e636f6d` )
    : ( Vec u ) site_w ( hx `2a2e6578616d706c652e636f6d` )
    : ( Vec u ) t ( _tls_ticket_seal psk 7200 site_a )
    : ( Vec u ) back ( _tls_ticket_open t site_a )
    : ( Vec u ) other ( _tls_ticket_open t site_w )
    : ( Vec u ) dflt_site ( _tls_ticket_open t none )
    = all & all ( chk `ticket_bound        ` & & ( holds back psk ) == ( vec_len [u] other ) 0 == ( vec_len [u] dflt_site ) 0 )

    // ── end to end ──
    : !TcpListener NetErr lr ( tcp_listen_tls_sites `127.0.0.1` 0 16 sa `` )
    : ~ b have_l F
    ?? lr { T _l → { = have_l T } F _e → {} }
    ? ! have_l { ( chk `listen_sites        ` F ) ^ 1 } {}
    : TcpListener l ?? lr { T x → x F _e → { ^ 1 } }
    : i port ( tcp_local_port l )
    // Three connections closed at once; the fourth held open while the
    // fifth (after the swap) is accepted, then echoed and closed.
    : ( @ v ) server \ → v {
        : ~ i k 0
        ~ < k 3 {
            ?? ( tcp_accept l ) { T conn → { = g_served + g_served 1 ( tcp_close_conn conn ) } F _e → {} }
            = k + k 1
        }
        ?? ( tcp_accept l ) {
            T held → {
                = g_served + g_served 1
                ?? ( tcp_accept l ) { T conn → { = g_served + g_served 1 ( tcp_close_conn conn ) } F _e → {} }
                ?? ( tcp_read_chunk held 64 ) {
                    T b → { ?? ( tcp_write_all held b ) { T _ → {} F _e → {} } }
                    F _e → {}
                }
                ( tcp_close_conn held )
            }
            F _e → {}
        }
    }
    : !Thread ThreadErr th ( thread_spawn server )
    ?? th {
        T thr → {
            ( sleep_ms 200 )
            ?? ( tls_connect_insecure `127.0.0.1` port `a.example.com` ) {
                T c → { = all & all ( chk `e2e_a               ` ( holds ( tls_cert_msg c ) . a chain ) ) ( tls_close c ) }
                F _e → { = all ( chk `e2e_a               ` F ) }
            }
            ?? ( tls_connect_insecure `127.0.0.1` port `x.example.com` ) {
                T c → { = all & all ( chk `e2e_w               ` ( holds ( tls_cert_msg c ) . w chain ) ) ( tls_close c ) }
                F _e → { = all ( chk `e2e_w               ` F ) }
            }
            ?? ( tls_connect_insecure `127.0.0.1` port `nobody.test` ) {
                T c → { = all & all ( chk `e2e_default         ` ( holds ( tls_cert_msg c ) . dflt chain ) ) ( tls_close c ) }
                F _e → { = all ( chk `e2e_default         ` F ) }
            }
            // one connection made before the swap …
            ?? ( tls_connect_insecure `127.0.0.1` port `a.example.com` ) {
                T held → {
                    // … the swap: a.example.com is now shown a new leaf
                    : Id a2 ( ec_id `a.example.com` )
                    : TlsSites ns ( tls_sites_copy s )
                    : b _r ( tls_sites_replace ns ka ( tls_cert_set . a2 id @ ?( Arc TlsIdent ) { F } ) )
                    = all & all ( chk `e2e_set_sites       ` ( tcp_listener_set_sites l ( arc_new [TlsSites] ns ) ) )
                    ?? ( tls_connect_insecure `127.0.0.1` port `a.example.com` ) {
                        T c → {
                            : ( Vec u ) cm ( tls_cert_msg c )
                            = all & all ( chk `e2e_swap            ` & ( holds cm . a2 chain ) ! ( holds cm . a chain ) )
                            ( tls_close c )
                        }
                        F _e → { = all ( chk `e2e_swap            ` F ) }
                    }
                    // … still works, on the certificate it began with
                    : ( Vec u ) ping ( hx `70696e67` )
                    : !v TlsErr wr ( tls_write held ping )
                    : ~ b echoed F
                    ?? ( tls_read held 64 ) { T b → { = echoed ( holds b ping ) } F _e → {} }
                    = all & all ( chk `e2e_held_conn       ` & echoed ( holds ( tls_cert_msg held ) . a chain ) )
                    ( tls_close held )
                }
                F _e → { = all ( chk `e2e_held_conn       ` F ) }
            }
            ( thread_join thr )
        }
        F _e → { = all ( chk `thread              ` F ) }
    }
    = all & all ( chk `served_all          ` == g_served 5 )
    ( tcp_close_listener l )
    ^ ? all 0 1
}
