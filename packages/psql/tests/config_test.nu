// tests/config_test.nu — the settings of a connection and the URL they are
// read from. No server.
//
//   nurl tests/config_test.nu /tmp/config && /tmp/config

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ mode_name PgSslMode m → s {
    ^ ?? m { PgSslDisable → `disable` PgSslPrefer → `prefer` PgSslRequire → `require` PgSslVerifyCa → `verify-ca` PgSslVerifyFull → `verify-full` }
}

// Every setting in one line, or the error's kind.
@ show ! PgConfig PgError r → String {
    ?? r {
        T c → {
            : String o ( string_clone . c user )
            ( string_push_str o `|` )
            ( string_append o . c password )
            ( string_push_str o `|` )
            ( string_append o . c host )
            ( string_push_str o `|` )
            ( string_push_int o . c port )
            ( string_push_str o `|` )
            ( string_append o . c database )
            ( string_push_str o `|` )
            ( string_push_str o ( mode_name . c sslmode ) )
            ( string_push_str o `|` )
            ( string_append o . c application_name )
            ( string_push_str o `|` )
            ( string_push_int o . c connect_ms )
            ^ o
        }
        F e → { ^ ( string_from ( pg_err_name e ) ) }
    }
}

@ reads s url s want → v {
    : String got ( show ( pg_config url ) )
    : b same != 0 ( nurl_str_eq ( string_data got ) want )
    ( ok url same )
    ? ! same { ( nurl_print `  got ` ) ( nurl_print ( string_data got ) ) ( nurl_print `\n` ) } {}
}

// Refused, and the error does not repeat the URL's secret.
@ refused s url → v {
    ?? ( pg_config url ) {
        T c → { ( ok url F ) }
        F e → {
            : String text ( pg_err_text e )
            : b leaks ?? ( string_index_of text `hunter2` ) { T _ → T F → F }
            ( ok url & ! leaks != 0 ( nurl_str_eq ( pg_err_name e ) `PgBadConfig` ) )
        }
    }
}

// A configuration no connection is tried with.
@ unusable s name PgConfig c → v {
    ( ok name ?? ( pg_connect c ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgBadConfig` ) } )
}

@ main → i {
    ( reads `postgres://db.example.com` `postgres||db.example.com|5432||prefer||10000` )
    ( reads `postgresql://me@db/app` `me||db|5432|app|prefer||10000` )
    ( reads `postgres://me:p%40ss%3A%2F%3Fw@db:6000/my%20app?sslmode=verify-full` `me|p@ss:/?w|db|6000|my app|verify-full||10000` )
    ( reads `postgres://me:a:b@db/app` `me|a:b|db|5432|app|prefer||10000` )
    ( reads `postgres://me:a+b@db/app?application_name=c+d%20e&connect_timeout=3` `me|a+b|db|5432|app|prefer|c+d e|3000` )
    ( reads `postgres://db/app?sslmode=disable&connect_timeout=0` `postgres||db|5432|app|disable||0` )
    ( reads `postgres://[::1]:5433/app?sslmode=require` `postgres||::1|5433|app|require||10000` )

    ( refused `mysql://db/app` )
    ( refused `db.example.com` )
    ( refused `` )
    ( refused `postgres:///app` )
    ( reads `postgres://db/app?sslmode=verify-ca` `postgres||db|5432|app|verify-ca||10000` )
    ( reads `postgres://db/app?sslmode=verify-full&sslrootcert=system&channel_binding=require&sslnegotiation=direct` `postgres||db|5432|app|verify-full||10000` )
    ( refused `postgres://me:hunter2@db/app?sslrootcert=system` )
    ( refused `postgres://me:hunter2@db/app?sslmode=verify-ca&sslrootcert=system` )
    ( refused `postgres://me:hunter2@db/app?sslcert=client.pem` )
    ( refused `postgres://me:hunter2@db/app?sslkey=client.key` )
    ( refused `postgres://me:hunter2@db/app?sslcert=no/client.pem&sslkey=no/client.key` )
    ( refused `postgres://me:hunter2@db/app?sslnegotiation=yes` )
    ( refused `postgres://me:hunter2@db/app?channel_binding=1` )
    ( refused `postgres://me:hunter2@db/app?sslmode=allow` )
    ( refused `postgres://me:hunter2@db/app?sslmode=` )
    ( refused `postgres://me:hunter2@db/app?sslmode` )
    ( refused `postgres://me:hunter2@db/app?SSLMODE=require` )
    ( refused `postgres://me:hunter2@db/app?sslmode=verify-ca&sslrootcert=no/ca.pem` )
    ( refused `postgres://me:hunter2@db/app?connect_timeout=5s` )
    ( refused `postgres://me:hunter2@db/app?connect_timeout=-1` )
    ( refused `postgres://me:hunter2@db/app?connect_timeout=86401` )
    ( refused `postgres://me:hunter2@db/app?sslmode=require&` )
    ( refused `postgres://me:x?hunter2=y@db/app` )
    ( refused `postgres://me:x#hunter2@db/app` )

    : ~ PgConfig base ( pg_config_new )
    = . base user ( string_from `flag` )
    = . base port 7000
    = . base sslmode # PgSslMode PgSslRequire
    : String over ( show ( pg_config_over base `postgres://db/app` ) )
    ( ok `over a base: the URL's parts, and the base's for the rest` != 0 ( nurl_str_eq ( string_data over ) `flag||db|7000|app|require||10000` ) )

    : ~ PgConfig c ( pg_config_new )
    = . c port 0
    ( unusable `port 0` c )
    = . c port 65536
    ( unusable `port 65536` c )
    = . c port 5432
    = . c host ( string_new )
    ( unusable `no host` c )
    = . c host ( string_from `127.0.0.1` )
    = . c user ( string_new )
    ( unusable `no user` c )
    = . c user ( url_percent_decode `me%00postgres` )
    ( unusable `a zero byte in the user` c )
    = . c user ( string_from `me` )
    = . c database ( url_percent_decode `a%00b` )
    ( unusable `a zero byte in the database` c )
    = . c database ( string_new )
    = . c sslmode # PgSslMode PgSslVerifyCa
    ( unusable `verify-ca without roots` c )
    = . c sslmode # PgSslMode PgSslPrefer
    = . c direct_tls T
    ( unusable `direct TLS that is only preferred` c )
    = . c direct_tls F
    = . c sslmode # PgSslMode PgSslDisable
    = . c binding # PgBinding PgBindRequire
    ( unusable `a login bound to TLS without TLS` c )

    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `all passed\n` )
    ^ 0
}
