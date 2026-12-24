// tls_client_terms.nu — a TLS client on terms of its own (std/tls.nu,
// TlsClient): the roots it trusts, whether the name counts, the protocols it
// offers. The server's certificate is signed by a private CA and is for
// `db.internal`; the client connects to it over loopback, and is refused or
// not. A server trusted by accident is the one failure that nobody notices, so
// each refusal has its accepted twin.
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/pkey.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/x509_gen.nu`

: s CA_PEM `-----BEGIN CERTIFICATE-----
MIIBijCCATGgAwIBAgIUBaqFu/EhZU4OgjKzj/THPpkQByAwCgYIKoZIzj0EAwIw
EjEQMA4GA1UEAwwHVGVzdCBDQTAgFw0yNjEyMjQwNjI1NTZaGA8yMTI2MTEzMDA2
MjU1NlowEjEQMA4GA1UEAwwHVGVzdCBDQTBZMBMGByqGSM49AgEGCCqGSM49AwEH
A0IABOgMeQAoWvmZMFE6JqhGnGd5zcBXlDQSVr2yiPksNDGxLN/YwfXTVLPCaaIX
BCI425iK9SZMwUdyqbZVofoZbpKjYzBhMB0GA1UdDgQWBBQZ/WHTEvMm4PDNykRd
2MQsYpWqcTAfBgNVHSMEGDAWgBQZ/WHTEvMm4PDNykRd2MQsYpWqcTAPBgNVHRMB
Af8EBTADAQH/MA4GA1UdDwEB/wQEAwICBDAKBggqhkjOPQQDAgNHADBEAiAs7W/B
uiEo0Zyso15vnCfSKAMuh6CVcpr6gAVPfhT+DgIgC7bJxpIIC55heuwqDpNSoDfx
6i4ukxz1E9eGMLDTBE0=
-----END CERTIFICATE-----
`

: s LEAF_PEM `-----BEGIN CERTIFICATE-----
MIIBkTCCATegAwIBAgIUG0jbTdKlZGlwpc+Q07SdgKV4rK0wCgYIKoZIzj0EAwIw
EjEQMA4GA1UEAwwHVGVzdCBDQTAgFw0yNjEyMjQwNjI1NTZaGA8yMTI2MTEzMDA2
MjU1NlowFjEUMBIGA1UEAwwLZGIuaW50ZXJuYWwwWTATBgcqhkjOPQIBBggqhkjO
PQMBBwNCAASVA3NtdXt0P1GpKkfg8UfL6WnDZEtI7VIBatJ7yrN54U2WKJvLQ9Cl
LkM1bNsZQsvuCTvBFKTo4KJdoRmrTgI3o2UwYzAWBgNVHREEDzANggtkYi5pbnRl
cm5hbDAJBgNVHRMEAjAAMB0GA1UdDgQWBBTR34/r4qkdLiS5QIbxj57UOS0TxDAf
BgNVHSMEGDAWgBQZ/WHTEvMm4PDNykRd2MQsYpWqcTAKBggqhkjOPQQDAgNIADBF
AiEArqyrNzcE61oMqKc3KJUCKF1zgV/CSYEbFOTGAyQKycYCICNHm8K80JKNEfQ0
A/cejtIiCq3XTGtvqVSz/bOzX5t2
-----END CERTIFICATE-----
`

: s LEAF_KEY `-----BEGIN EC PRIVATE KEY-----
MHcCAQEEIIVDYrdd1Z9I3nfcb3TP8QXb90fxdFdbsTpxoTibMCj3oAoGCCqGSM49
AwEHoUQDQgAElQNzbXV7dD9RqSpH4PFHy+lpw2RLSO1SAWrSe8qzeeFNliiby0PQ
pS5DNWzbGULL7gk7wRSk6OCiXaEZq04CNw==
-----END EC PRIVATE KEY-----
`

@ say s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `: ok\n` `: FAILED\n` )
}

@ port_of TcpListener l → i {
    : String a ( tcp_local_addr l )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len a ) {
        : i ch ( string_get a k )
        ? == ch 58 { = port 0 } { ? & >= ch 48 <= ch 57 { = port + * port 10 - ch 48 } {} }
        = k + k 1
    }
    ^ port
}

// `count` connections, one after another: the handshake, and one byte sent
// and one read, so that each side has gone through with it.
@ serve TcpListener l ( Arc TlsIdent ) id i count → v {
    : ( Vec u ) protocols ( tls_alpn_pack `postgresql h2` )
    : ( Vec u ) one ( vec_new [u] )
    ( vec_push [u] one # u 33 )
    : ~ i k 0
    ~ < k count {
        ?? ( tcp_accept l ) {
            T c → {
                ( tcp_set_timeout c 5000 )
                ?? ( tcp_starttls_server c ( arc_clone [TlsIdent] id ) protocols ) {
                    T _ → {
                        ?? ( tcp_write_all c one ) { T _ → {} F _ → {} }
                        ?? ( tcp_read_chunk c 16 ) { T _ → {} F _ → {} }
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
        = k + k 1
    }
}

// What a connection on the terms `how` came to: `connected`, or the error;
// then the protocol it settled on.
@ dial i port s name TlsClient how → String { ^ ( dial_to port name how LEAF_PEM ) }

// …to the server with the certificate `pem`.
@ dial_to i port s name TlsClient how s pem → String { ^ ( dial_until port name how pem 0 ) }

@ dial_until i port s name TlsClient how s pem i within_ns → String {
    : TcpConn c ?? ( tcp_connect `127.0.0.1` port ) { T x → x F _ → { ^ ( string_from `no connection` ) } }
    ?? ( tcp_starttls_with c name how ? > within_ns 0 + ( monotonic_ns ) within_ns 0 ) {
        F e → { ^ ( string_from ( net_err_name e ) ) }
        T _ → {}
    }
    ?? ( tcp_read_chunk c 16 ) { T v → { ? != ( vec_len [u] v ) 1 { ^ ( string_from `nothing read` ) } {} } F _ → { ^ ( string_from `not read` ) } }
    ?? ( tcp_write_all c ( tcp_tls_peer_cert c ) ) { T _ → {} F _ → {} }
    : ( Vec u ) der ?? ( pem_to_der pem ) { T v → v F _ → ( vec_new [u] ) }
    ? ! ( bytes_eq der ( tcp_tls_peer_cert c ) ) { ^ ( string_from `another certificate` ) } {}
    : String out ( string_from `connected` )
    : String proto ( tcp_alpn_protocol c )
    ? > ( string_len proto ) 0 { ( string_push_char out 32 ) ( string_append out proto ) } {}
    ^ out
}

// Upgraded with no check first: terms that come after it are refused, never
// passed over, and the connection stays as it was.
@ late i port TlsClient how → b {
    : TcpConn c ?? ( tcp_connect `127.0.0.1` port ) { T x → x F _ → { ^ F } }
    ?? ( tcp_starttls c `db.internal` F ) { T _ → {} F _ → { ^ F } }
    : b refused ?? ( tcp_starttls_with c `db.internal` how 0 ) { T _ → F F e → ?? e { NetTlsHandshake → T _ → F } }
    : b again ?? ( tcp_starttls c `db.internal` F ) { T _ → T F _ → F }
    : b works ?? ( tcp_read_chunk c 16 ) { T v → == ( vec_len [u] v ) 1 F _ → F }
    ^ & & refused again works
}

@ is String got s want → b {
    ? != 0 ( nurl_str_eq ( string_data got ) want ) { ^ T } {}
    ( nurl_print `got ` ) ( nurl_print ( string_data got ) ) ( nurl_print `, ` )
    ^ F
}

@ terms TlsCheck check ? TlsRoots roots s alpn → TlsClient {
    ^ @ TlsClient { check ?? roots { T r → @ ?TlsRoots { T ( TlsRoots_share r ) } F → @ ?TlsRoots { F } } @ ?TlsShown { F } ( string_from alpn ) }
}

@ pem_roots ( Vec u ) pem → ?TlsRoots { ^ ?? ( tls_roots_pem pem ) { T r → @ ?TlsRoots { T r } F _ → @ ?TlsRoots { F } } }

@ main → i {
    : ( Arc TlsIdent ) id ?? ( tls_ident_pem ( string_from LEAF_PEM ) ( string_from LEAF_KEY ) ) { T x → x F _ → { ( say `the server's identity` F ) ^ 1 } }
    : ?TlsRoots system @ ?TlsRoots { F }
    : ?TlsRoots ours ( pem_roots ( bytes_from_str CA_PEM ) )
    : ?TlsRoots itself ( pem_roots ( bytes_from_str LEAF_PEM ) )
    : X509SelfSigned other ( x509_selfsigned_p256 `db.internal` 30 )
    : String two ( string_clone . other cert_pem )
    : ?TlsRoots theirs ( pem_roots ( bytes_from_str ( string_data two ) ) )
    ( string_push_str two CA_PEM )
    : ?TlsRoots both ( pem_roots ( bytes_from_str ( string_data two ) ) )
    ( say `roots: ours, itself, another's, two` & & & ?? ours { T _ → T F → F } ?? itself { T _ → T F → F } ?? theirs { T _ → T F → F } ?? both { T _ → T F → F } )
    : ?TlsRoots empty ( pem_roots ( bytes_from_str `` ) )
    : ?TlsRoots junk ( pem_roots ( bytes_from_str `-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n` ) )
    : ?TlsRoots cut ( pem_roots ( bytes_from_str `-----BEGIN CERTIFICATE-----\nAAAA` ) )
    : ?TlsRoots key ( pem_roots ( bytes_from_str LEAF_KEY ) )
    ( say `roots: nothing in an empty file, junk, a torn one, a key` ! | | | ?? empty { T _ → T F → F } ?? junk { T _ → T F → F } ?? cut { T _ → T F → F } ?? key { T _ → T F → F } )

    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( say `a listener` F ) ^ 1 } }
    : i port ( port_of l )
    : i dials 14
    : Thread th ?? ( thread_spawn \ → v { ( serve l id dials ) } ) { T x → x F _ → { ( say `a thread` F ) ^ 1 } }
    : TlsCheck none # TlsCheck TlsCheckNone
    : TlsCheck chain # TlsCheck TlsCheckChain
    : TlsCheck name # TlsCheck TlsCheckName
    : TlsClient new ( tls_client_new )
    ( say `a new client does not trust it` ( is ( dial port `db.internal` new ) `NetTlsHandshake` ) )
    ( say `…nor the chain alone` ( is ( dial port `db.internal` ( terms chain system `` ) ) `NetTlsHandshake` ) )
    ( say `no check` ( is ( dial port `db.internal` ( terms none system `` ) ) `connected` ) )
    ( say `its CA` ( is ( dial port `db.internal` ( terms name ours `` ) ) `connected` ) )
    ( say `its CA after another` ( is ( dial port `db.internal` ( terms name both `` ) ) `connected` ) )
    ( say `its own certificate` ( is ( dial port `db.internal` ( terms name itself `` ) ) `connected` ) )
    ( say `another of the same name` ( is ( dial port `db.internal` ( terms name theirs `` ) ) `NetTlsHandshake` ) )
    ( say `…for the chain too` ( is ( dial port `db.internal` ( terms chain theirs `` ) ) `NetTlsHandshake` ) )
    ( say `another name` ( is ( dial port `localhost` ( terms name ours `` ) ) `NetTlsHandshake` ) )
    ( say `…where the chain is enough` ( is ( dial port `localhost` ( terms chain ours `` ) ) `connected` ) )
    ( say `a protocol` ( is ( dial port `db.internal` ( terms name ours `postgresql` ) ) `connected postgresql` ) )
    ( say `the server's choice of two` ( is ( dial port `db.internal` ( terms name ours `h2 postgresql` ) ) `connected postgresql` ) )
    // After all of these, one more: the roots are still what they were.
    ( say `once more` ( is ( dial port `db.internal` ( terms name ours `` ) ) `connected` ) )
    ( say `terms for a connection that is TLS without a check` ( late port ( terms name theirs `` ) ) )
    ( thread_join th )

    // A server's own certificate as the root, with a post-quantum key.
    : X509SelfSigned quantum ( x509_selfsigned_mldsa 44 `db.internal` 30 )
    : X509SelfSigned another ( x509_selfsigned_mldsa 44 `db.internal` 30 )
    : ( Arc TlsIdent ) qid ?? ( tls_ident_pem ( string_clone . quantum cert_pem ) ( string_clone . quantum key_pem ) ) { T x → x F _ → { ( say `an ML-DSA identity` F ) ^ 1 } }
    : ?TlsRoots pinned ( pem_roots ( bytes_from_str ( string_data . quantum cert_pem ) ) )
    : ?TlsRoots wrong ( pem_roots ( bytes_from_str ( string_data . another cert_pem ) ) )
    : i two_dials 2
    : Thread th2 ?? ( thread_spawn \ → v { ( serve l qid two_dials ) } ) { T x → x F _ → { ( say `a thread` F ) ^ 1 } }
    ( say `ML-DSA: its own certificate` ( is ( dial_to port `db.internal` ( terms name pinned `` ) ( string_data . quantum cert_pem ) ) `connected` ) )
    ( say `…and another of the same name` ( is ( dial_to port `db.internal` ( terms name wrong `` ) ( string_data . quantum cert_pem ) ) `NetTlsHandshake` ) )
    ( thread_join th2 )

    // The server sends its CA along; its own certificate is still the root.
    : String whole ( string_from LEAF_PEM )
    ( string_push_str whole CA_PEM )
    : ( Arc TlsIdent ) wid ?? ( tls_ident_pem whole ( string_from LEAF_KEY ) ) { T x → x F _ → { ( say `an identity of two` F ) ^ 1 } }
    : i sweep 120
    : i all + sweep 4
    : Thread th3 ?? ( thread_spawn \ → v { ( serve l wid all ) } ) { T x → x F _ → { ( say `a thread` F ) ^ 1 } }
    ( say `with its CA: its own certificate` ( is ( dial port `db.internal` ( terms name itself `` ) ) `connected` ) )
    ( say `…its CA` ( is ( dial port `db.internal` ( terms name ours `` ) ) `connected` ) )
    ( say `…another of the same name` ( is ( dial port `db.internal` ( terms name theirs `` ) ) `NetTlsHandshake` ) )

    // A deadline that passes anywhere in the handshake: it fails, or the
    // connection works.
    : i t0 ( monotonic_ns )
    : String _once ( dial port `db.internal` ( terms name ours `` ) )
    : i step / * - ( monotonic_ns ) t0 2 sweep
    : ~ b sound T
    : ~ i k 1
    ~ <= k sweep {
        : String got ( dial_until port `db.internal` ( terms name ours `` ) LEAF_PEM * k step )
        ? & == 0 ( nurl_str_eq ( string_data got ) `connected` ) == 0 ( nurl_str_eq ( string_data got ) `NetTimeout` ) {
            ( nurl_print ( string_data got ) ) ( nurl_print `\n` )
            = sound F
        } {}
        = k + k 1
    }
    ( say `a deadline anywhere: a timeout, or a connection` sound )
    ( thread_join th3 )
    ^ 0
}
