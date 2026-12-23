// tests/hostile_test.nu — servers that do not keep to the protocol, played
// by a thread on the loopback: the client answers each with an error. No
// PostgreSQL needed.
//
//   nurl tests/hostile_test.nu /tmp/hostile && /tmp/hostile

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ port_of TcpListener l → i {
    : String a ( tcp_local_addr l )
    ^ ?? ( string_index_of a `:` ) {
        T at → ?? ( pgw_parse_int ( string_bytes ( string_substr a + at 1 ( string_len a ) ) ) ) { T x → x F → 0 }
        F → 0
    }
}

// An AuthenticationRequest: its code, then `rest`.
@ auth ( Vec u ) out i code s rest → v {
    : i at ( pgw_begin out 82 )
    ( pgw_put32 out code )
    ( pgw_put_raw out rest )
    ( pgw_end out at )
}

@ sasl ( Vec u ) out → v {
    : i at ( pgw_begin out 82 )
    ( pgw_put32 out 10 )
    ( pgw_put_cstr out `SCRAM-SHA-256` )
    ( vec_push [u] out # u 0 )
    ( pgw_end out at )
}

@ ready ( Vec u ) out → v {
    : i at ( pgw_begin out 90 )
    ( vec_push [u] out # u 73 )
    ( pgw_end out at )
}

// Connect and hang up again: the name of the error, or `connected`.
@ outcome i port → s {
    ?? ( pg_connect `127.0.0.1` port `nurl` `secret` `postgres` 0 ) {
        T _ → { ^ `connected` }
        F e → { ^ ( pg_err_name e ) }
    }
}

// Log in to a server that answers the startup message with `script`, all of
// it at once, and say how it went.
@ login ( Vec u ) script → s {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ `no listener` } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ?? ( tcp_read_chunk c 4096 ) { T _ → {} F _ → {} }
                ?? ( tcp_write_all c script ) { T _ → {} F _ → {} }
                // Whatever the client still says, until it hangs up.
                ~ T {
                    ?? ( tcp_read_chunk c 4096 ) { T v → { ? == ( vec_len [u] v ) 0 { break } {} } F _ → { break } }
                }
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ^ `no thread` } }
    : s got ( outcome port )
    ( thread_join th )
    ^ got
}

@ is s got s want → b {
    ? != 0 ( nurl_str_eq got want ) { ^ T } {}
    ( nurl_print `  got ` ) ( nurl_print got ) ( nurl_print `\n` )
    ^ F
}

@ main → i {
    : ( Vec u ) trust ( vec_new [u] )
    ( auth trust 0 `` ) ( ready trust )
    ( ok `a server that asks for nothing connects` ( is ( login trust ) `connected` ) )

    : ( Vec u ) skip ( vec_new [u] )
    ( sasl skip ) ( auth skip 0 `` ) ( ready skip )
    ( ok `SCRAM begun, and no proof from the server` ( is ( login skip ) `PgAuth` ) )

    : ( Vec u ) empty ( vec_new [u] )
    ( sasl empty ) ( auth empty 12 `v=` ) ( auth empty 0 `` ) ( ready empty )
    ( ok `an empty server signature before the exchange` ( is ( login empty ) `PgAuth` ) )

    : ( Vec u ) twice ( vec_new [u] )
    ( sasl twice ) ( sasl twice ) ( auth twice 0 `` ) ( ready twice )
    ( ok `SCRAM begun twice` ( is ( login twice ) `PgAuth` ) )

    : ( Vec u ) cont ( vec_new [u] )
    ( auth cont 11 `r=x,s=AAAA,i=4096` ) ( auth cont 0 `` ) ( ready cont )
    ( ok `SCRAM continued that was never begun` ( is ( login cont ) `PgAuth` ) )

    : ( Vec u ) early ( vec_new [u] )
    ( ready early )
    ( ok `ready before the login is done` ( is ( login early ) `PgProtocol` ) )

    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `all passed\n` )
    ^ 0
}
