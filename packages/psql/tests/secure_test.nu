// packages/psql/tests/secure_test.nu — whom the client trusts, and whom a
// server lets in: private roots, names, client certificates, a login bound to
// its connection, TLS from the first byte. Against a live server as in
// live_test.nu, with the certificates tests/run.sh makes in $PSQL_TEST_CERTS.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/tls.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ env_or s name s dflt → String {
    ?? ( env_get name ) { T v → ^ v F → ^ ( string_from dflt ) }
}

@ certs s file → String {
    : String out ( env_or `PSQL_TEST_CERTS` `` )
    ( string_push_char out 47 )
    ( string_push_str out file )
    ^ out
}

@ roots s file → ?TlsRoots { ^ ?? ( pg_roots_file ( string_data ( certs file ) ) ) { T r → @ ?TlsRoots { T r } F e → { ( ok ( string_data ( pg_err_text e ) ) F ) @ ?TlsRoots { F } } } }

@ ident s name → ?( Arc TlsIdent ) {
    : String cert ( certs name )
    : String key ( string_clone cert )
    ( string_push_str cert `.crt` )
    ( string_push_str key `.key` )
    ^ ?? ( pg_ident_file ( string_data cert ) ( string_data key ) ) { T x → @ ?( Arc TlsIdent ) { T x } F e → { ( ok ( string_data ( pg_err_text e ) ) F ) @ ?( Arc TlsIdent ) { F } } }
}

@ settings PgSslMode mode → PgConfig {
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ?? ( string_to_int ( env_or `PSQL_TEST_PORT` `5432` ) ) { T n → n F → 0 }
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    = . cfg sslmode mode
    ^ cfg
}

@ trusting PgSslMode mode s file → PgConfig {
    : ~ PgConfig cfg ( settings mode )
    = . cfg roots ( roots file )
    ^ cfg
}

// `user`, when the connection is made; else the kind of the error.
@ enters PgConfig cfg → String {
    ?? ( pg_session cfg ) {
        F e → { ^ ( string_from ( pg_err_name e ) ) }
        T s → {
            : PgResult r ?? ( pg_query s `SELECT current_user::text` [PgVal |] ) { T r → r F e → { ^ ( pg_err_text e ) } }
            : PgRow row ?? ( pg_first r ) { T x → x F → { ^ ( string_from `no row` ) } }
            ^ ?? ( pg_get_s row 0 ) { T o → ?? o { T x → x F → ( string_from `null` ) } F _ → ( string_from `no text` ) }
        }
    }
}

@ gives s name PgConfig cfg s want → v {
    : String got ( enters cfg )
    : b same != 0 ( nurl_str_eq ( string_data got ) want )
    ( ok name same )
    ? ! same { ( nurl_print `  got ` ) ( nurl_print ( string_data got ) ) ( nurl_print `\n` ) } {}
}

@ does PgSession s s sql → b { ^ ?? ( pg_exec s sql [PgVal |] ) { T _ → T F e → { ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) ^ F } } }

// Somebody between the client and the server, with a certificate of their own,
// who passes everything on: one connection.
@ between TcpListener l ( Arc TlsIdent ) id i port → v {
    : TcpConn c ?? ( tcp_accept l ) { T x → x F _ → { ^ } }
    ( tcp_set_timeout c 5000 )
    ?? ( tcp_read_chunk c 8 ) { T _ → {} F _ → { ^ } }
    ?? ( tcp_write_str c `S` ) { T _ → {} F _ → { ^ } }
    : ( Vec u ) speaks ( tls_alpn_pack `postgresql` )
    ?? ( tcp_starttls_server c id speaks ) { T _ → {} F _ → { ^ } }
    : TcpConn up ?? ( tcp_connect `127.0.0.1` port ) { T x → x F _ → { ^ } }
    ( tcp_set_timeout up 5000 )
    : ( Vec u ) ask ( vec_new [u] )
    ( pgw_put32 ask 8 )
    ( pgw_put32 ask 80877103 )
    ?? ( tcp_write_all up ask ) { T _ → {} F _ → { ^ } }
    ?? ( tcp_read_chunk up 1 ) { T _ → {} F _ → { ^ } }
    ?? ( tcp_starttls up `localhost` F ) { T _ → {} F _ → { ^ } }
    // A login is one message each way at a time.
    : ~ b on T
    ~ on {
        : ( Vec u ) said ?? ( tcp_read_chunk c 65536 ) { T x → x F _ → { ^ } }
        ? == ( vec_len [u] said ) 0 { ^ } {}
        ?? ( tcp_write_all up said ) { T _ → {} F _ → { = on F } }
        : ( Vec u ) heard ?? ( tcp_read_chunk up 65536 ) { T x → x F _ → { ^ } }
        ? == ( vec_len [u] heard ) 0 { ^ } {}
        ?? ( tcp_write_all c heard ) { T _ → {} F _ → { = on F } }
    }
}

@ intercepted s name PgBinding binding s want → v {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( ok `a listener` F ) ^ } }
    : ( Arc TlsIdent ) id ?? ( ident `other` ) { T x → x F → { ( ok `an identity` F ) ^ } }
    : ~ PgConfig cfg ( settings # PgSslMode PgSslRequire )
    : i port . cfg port
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port ( tcp_local_port l )
    = . cfg binding binding
    : Thread th ?? ( thread_spawn \ → v { ( between l id port ) } ) { T x → x F _ → { ( ok `a thread` F ) ^ } }
    ( gives name cfg want )
    ( thread_join th )
}

@ main → i {
    ? == ( string_len ( env_or `PSQL_TEST_CERTS` `` ) ) 0 { ( nurl_print `skipped: no PSQL_TEST_CERTS\n` ) ^ 0 } {}
    : String me_text ( env_or `PSQL_TEST_USER` `postgres` )
    : s me ( string_data me_text )
    : PgSslMode require # PgSslMode PgSslRequire
    : PgSslMode ca # PgSslMode PgSslVerifyCa
    : PgSslMode full # PgSslMode PgSslVerifyFull

    // The server's certificate is for `localhost` alone.
    : ~ PgConfig named ( trusting full `ca.crt` )
    = . named host ( string_from `localhost` )
    ( gives `verify-full: its CA and its name` named me )
    ( gives `verify-full: its CA, another name` ( trusting full `ca.crt` ) `PgTls` )
    ( gives `verify-ca: its CA, another name` ( trusting ca `ca.crt` ) me )
    ( gives `verify-ca: another CA` ( trusting ca `other.crt` ) `PgTls` )
    ( gives `require with roots checks the chain` ( trusting require `other.crt` ) `PgTls` )
    ( gives `require without them does not` ( settings require ) me )
    = . named roots @ ?TlsRoots { F }
    ( gives `verify-full: the system does not know the CA` named `PgTls` )

    // nurl_cert comes in with a certificate alone.
    : ~ PgConfig cert ( trusting ca `ca.crt` )
    = . cert user ( string_from `nurl_cert` )
    = . cert password ( string_new )
    ( gives `a login by certificate, and none shown` cert `PgServerError` )
    = . cert ident ( ident `client` )
    ( gives `…and the right one` cert `nurl_cert` )
    = . cert ident ( ident `other` )
    ( gives `…and one that the server's CA did not sign` cert `PgConnFail` )
    ( ok `a key of another certificate` ?? ( pg_ident_file ( string_data ( certs `client.crt` ) ) ( string_data ( certs `other.key` ) ) ) { T _ → F F _ → T } )

    : ~ PgConfig bound ( settings require )
    = . bound binding # PgBinding PgBindRequire
    ( gives `a login bound to the connection` bound me )
    = . bound binding # PgBinding PgBindDisable
    ( gives `a login that is not` bound me )
    ( intercepted `somebody between, and the login bound` # PgBinding PgBindPrefer `PgServerError` )
    ( intercepted `…or bound as a must` # PgBinding PgBindRequire `PgServerError` )
    ( intercepted `…and not bound: they are in` # PgBinding PgBindDisable me )
    = . bound sslmode # PgSslMode PgSslPrefer
    = . bound binding # PgBinding PgBindRequire
    ( gives `a must, and the server trusts whoever comes` ( trusted bound ) `PgAuth` )

    : PgSession s ?? ( pg_session ( settings require ) ) { T x → x F e → { ( ok ( string_data ( pg_err_text e ) ) F ) ^ 1 } }
    : i major ?? ( pg_query s `SELECT current_setting('server_version_num')::int4 / 10000` [PgVal |] ) {
        T r → ?? ( pg_first r ) { T row → ?? ( pg_get_i row 0 ) { T o → ?? o { T n → n F → 0 } F _ → 0 } F → 0 }
        F _ → 0
    }
    : ~ PgConfig direct ( trusting ca `ca.crt` )
    = . direct direct_tls T
    ? >= major 17 {
        ( gives `TLS from the first byte` direct me )
        = . direct query_ms 200
        ?? ( pg_session direct ) {
            T d → {
                ( ok `…and a query cancelled over it` ?? ( pg_exec d `SELECT pg_sleep(20)` [PgVal |] ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgTimeout` ) } )
                ( ok `…the connection goes on` ( does d `SELECT 1` ) )
            }
            F e → { ( ok ( string_data ( pg_err_text e ) ) F ) }
        }
    } {
        ( gives `TLS from the first byte: this server does not know it` direct `PgTls` )
    }

    // The same password, typed another way.
    ( ok `a password with an accent and a ligature` ( does s `ALTER ROLE nurl_typed PASSWORD 'été ﬁn'` ) )
    : ~ PgConfig typed ( settings require )
    = . typed user ( string_from `nurl_typed` )
    = . typed password ( string_from `été fin` )
    ( gives `…typed another way` typed `nurl_typed` )
    = . typed password ( string_from `ete fin` )
    ( gives `…and a wrong one` typed `PgServerError` )
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `all passed\n` )
    ^ 0
}

// …as the role that the server asks nothing of.
@ trusted PgConfig c → PgConfig {
    : ~ PgConfig out ( pg_config_clone c )
    = . out user ( string_from `nurl_trust` )
    ^ out
}
