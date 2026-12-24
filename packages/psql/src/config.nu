// packages/psql/src/config.nu — where a connection goes, and how.
//
//   : PgConfig cfg \ ( pg_config `postgres://me:pw@db.example.com/app?sslmode=verify-full` )
//
// or from its parts; what is not set keeps the default pg_config_new gives:
//
//   : ~ PgConfig cfg ( pg_config_new )
//   = . cfg host ( string_from `db.example.com` )
//   = . cfg sslmode # PgSslMode PgSslVerifyFull
//
// No error of this file repeats what it was given: a URL holds a password,
// and a misplaced `?` or `:` can put a piece of it anywhere in the URL.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/url.nu`
$ `err.nu`

: | PgSslMode {
    PgSslDisable  // plaintext
    PgSslPrefer  // TLS if the server offers it, its certificate not checked; without TLS a password goes only through SCRAM
    PgSslRequire  // TLS or no connection, the certificate not checked; with `roots` of its own, as PgSslVerifyCa
    PgSslVerifyCa  // TLS, its chain checked against `roots`, whatever name it is for
    PgSslVerifyFull  // TLS, its chain checked against `roots` or the system's trust store, and its name against the host
}

// The login bound to the TLS connection it runs in (SCRAM-SHA-256-PLUS): nobody
// between the two can pass it on, with a certificate of their own, to the server.
: | PgBinding {
    PgBindPrefer  // when the server offers it
    PgBindRequire  // or no login
    PgBindDisable
}

: PgConfig {
    String host
    i port
    String user
    String password
    String database  // empty: the one named as the user
    PgSslMode sslmode
    ? TlsRoots roots  // whom to trust with the server's certificate; F: the system's store
    ? ( Arc TlsIdent ) ident  // the client's own certificate, for a server that asks for one
    PgBinding binding
    b direct_tls  // TLS from the first byte, without asking for it first: PostgreSQL 17 and newer
    String options  // settings the session starts with, as `-c statement_timeout=5000 -c search_path=app`; empty: none
    String application_name  // as pg_stat_activity shows it; empty: none
    i connect_ms  // for name lookup, TLS and login together; 0: no limit
    i query_ms  // for each request of a session or a pool, unless pg_set_timeout says otherwise; 0: no limit
    i stmt_cache  // prepared statements kept per connection; 0: none
    NetDialer dialer  // what makes the socket: the kernel, or a simulated network's node
}

// localhost:5432 as `postgres`, sslmode prefer, ten seconds to connect.
@ pg_config_new → PgConfig {
    ^ @ PgConfig {
        ( string_from `localhost` )
        5432
        ( string_from `postgres` )
        ( string_new )
        ( string_new )
        # PgSslMode PgSslPrefer
        @ ?TlsRoots { F }
        @ ?( Arc TlsIdent ) { F }
        # PgBinding PgBindPrefer
        F
        ( string_new )
        ( string_new )
        10000
        0
        64
        ( net_dialer_kernel )
    }
}

@ pg_config_clone PgConfig c → PgConfig {
    ^ @ PgConfig {
        ( string_clone . c host )
        . c port
        ( string_clone . c user )
        ( string_clone . c password )
        ( string_clone . c database )
        . c sslmode
        ?? . c roots { T r → @ ?TlsRoots { T ( TlsRoots_share r ) } F → @ ?TlsRoots { F } }
        ?? . c ident { T id → @ ?( Arc TlsIdent ) { T ( arc_clone [TlsIdent] id ) } F → @ ?( Arc TlsIdent ) { F } }
        . c binding
        . c direct_tls
        ( string_clone . c options )
        ( string_clone . c application_name )
        . c connect_ms
        . c query_ms
        . c stmt_cache
        ( NetDialer_share . c dialer )
    }
}

// The mode libpq gives this name; F for a name this client has no mode for
// (`allow`), so that nobody gets less than they asked for.
@ pg_sslmode s name → ?PgSslMode {
    ? != 0 ( nurl_str_eq name `disable` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslDisable } } {}
    ? != 0 ( nurl_str_eq name `prefer` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslPrefer } } {}
    ? != 0 ( nurl_str_eq name `require` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslRequire } } {}
    ? != 0 ( nurl_str_eq name `verify-ca` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslVerifyCa } } {}
    ? != 0 ( nurl_str_eq name `verify-full` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslVerifyFull } } {}
    ^ @ ?PgSslMode { F }
}

@ __pg_bad_config s why → !PgConfig PgError { ^ @ !PgConfig PgError { F ( pg_error_text # PgErrKind PgBadConfig why ) } }

// postgres://[user[:password]@]host[:port][/database][?setting=value&…]
//
// `postgresql://` too; every part percent-decoded. The settings, by libpq's
// names: sslmode; sslrootcert (a PEM file, or `system`); sslcert and sslkey
// (PEM files, the key not encrypted); sslnegotiation (postgres, direct);
// channel_binding (disable, prefer, require); options; application_name;
// connect_timeout (whole seconds, 0 for no limit). The files are read here.
// Anything else is an error: a setting somebody wrote is never ignored.
@ pg_config s url → !PgConfig PgError { ^ ( pg_config_over ( pg_config_new ) url ) }

// What the URL says, and `base` for the rest.
@ pg_config_over PgConfig base s url → !PgConfig PgError {
    : Url u ?? ( url_parse url ) {
        T x → x
        F → { ^ ( __pg_bad_config `not a postgres:// URL` ) }
    }
    ? & == 0 ( nurl_str_eq ( string_data . u scheme ) `postgres` ) == 0 ( nurl_str_eq ( string_data . u scheme ) `postgresql` ) {
        ^ ( __pg_bad_config `not a postgres:// URL` )
    } {}
    ? == 0 ( string_len . u host ) { ^ ( __pg_bad_config `the URL names no host` ) } {}
    ? > ( string_len . u fragment ) 0 { ^ ( __pg_bad_config `the URL has a #; in a password, write it %23` ) } {}
    : ~ PgConfig c ( pg_config_clone base )
    = . c host ( string_clone . u host )
    ? >= . u port 0 { = . c port . u port } {}
    : i ulen ( string_len . u userinfo )
    ? > ulen 0 {
        ?? ( string_index_of . u userinfo `:` ) {
            T at → {
                = . c user ( url_percent_decode ( string_data ( string_substr . u userinfo 0 at ) ) )
                = . c password ( url_percent_decode ( string_data ( string_substr . u userinfo + at 1 ulen ) ) )
            }
            F → { = . c user ( url_percent_decode ( string_data . u userinfo ) ) }
        }
    } {}
    : i plen ( string_len . u path )
    ? > plen 1 { = . c database ( url_percent_decode ( string_data ( string_substr . u path 1 plen ) ) ) } {}
    ? > ( string_len . u query ) 0 {
        : ~ String cert ( string_new )
        : ~ String cert_key ( string_new )
        : ~ b system F
        : ( Vec String ) settings ( string_split . u query `&` )
        ~ one settings {
            : i len ( string_len one )
            : i eq ?? ( string_index_of one `=` ) { T at → at F → len }
            : String key ( url_percent_decode ( string_data ( string_substr one 0 eq ) ) )
            : String val ( url_percent_decode ( string_data ( string_substr one ? < eq len + eq 1 len len ) ) )
            ? != 0 ( nurl_str_eq ( string_data key ) `sslcert` ) { = cert val } {
                ? != 0 ( nurl_str_eq ( string_data key ) `sslkey` ) { = cert_key val } {
                    ? != 0 ( nurl_str_eq ( string_data key ) `sslrootcert` ) { = system != 0 ( nurl_str_eq ( string_data val ) `system` ) } {}
                    : s why ( __pg_setting c ( string_data key ) val )
                    ? > ( nurl_str_len why ) 0 { ^ ( __pg_bad_config why ) } {}
                }
            }
        }
        // (Anybody can have a certificate that the system's roots vouch for,
        // for a name of their own.)
        ? & system ?? . c sslmode { PgSslVerifyFull → F _ → T } { ^ ( __pg_bad_config `sslrootcert=system goes with sslmode=verify-full` ) } {}
        ? | > ( string_len cert ) 0 > ( string_len cert_key ) 0 {
            ? | == ( string_len cert ) 0 == ( string_len cert_key ) 0 { ^ ( __pg_bad_config `sslcert and sslkey go together` ) } {}
            = . c ident @ ?( Arc TlsIdent ) { T \ ( pg_ident_file ( string_data cert ) ( string_data cert_key ) ) }
        } {}
    } {}
    ^ @ !PgConfig PgError { T c }
}

// The certificates of a PEM file, to trust with a server's:
//   = . cfg roots @ ?TlsRoots { T \ ( pg_roots_file `ca.pem` ) }
@ pg_roots_file s path → !TlsRoots PgError {
    : PgError wrong ( pg_error_text # PgErrKind PgBadConfig `the file of trusted certificates cannot be read, or holds none` )
    : String pem ?? ( read_file path ) { T x → x F _ → { ^ @ !TlsRoots PgError { F wrong } } }
    : ( Vec u ) text ( bytes_from_str ( string_data pem ) )
    ^ ?? ( tls_roots_pem text ) { T r → @ !TlsRoots PgError { T r } F _ → @ !TlsRoots PgError { F wrong } }
}

// The client's certificate, with those between it and its root after it, and
// its key, both of PEM files:
//   = . cfg ident @ ?( Arc TlsIdent ) { T \ ( pg_ident_file `me.pem` `me.key` ) }
@ pg_ident_file s cert s key → !( Arc TlsIdent ) PgError {
    : PgError wrong ( pg_error_text # PgErrKind PgBadConfig `the client's certificate or its key cannot be read, or the key is encrypted or not the certificate's` )
    : String chain ?? ( read_file cert ) { T x → x F _ → { ^ @ !( Arc TlsIdent ) PgError { F wrong } } }
    : String secret ?? ( read_file key ) { T x → x F _ → { ^ @ !( Arc TlsIdent ) PgError { F wrong } } }
    ^ ?? ( tls_ident_pem chain secret ) {
        T id → ? ( tls_ident_matches id ) @ !( Arc TlsIdent ) PgError { T id } @ !( Arc TlsIdent ) PgError { F wrong }
        F _ → @ !( Arc TlsIdent ) PgError { F wrong }
    }
}

// One setting of a URL's query taken into `c`; what is wrong with it, or ``.
@ __pg_setting inout PgConfig c s key String val → s {
    ? != 0 ( nurl_str_eq key `sslmode` ) {
        ?? ( pg_sslmode ( string_data val ) ) {
            T m → { = . c sslmode m ^ `` }
            F → { ^ `sslmode is one of disable, prefer, require, verify-ca and verify-full` }
        }
    } {}
    ? != 0 ( nurl_str_eq key `sslrootcert` ) {
        ? != 0 ( nurl_str_eq ( string_data val ) `system` ) { = . c roots @ ?TlsRoots { F } ^ `` } {}
        ?? ( pg_roots_file ( string_data val ) ) {
            T r → { = . c roots @ ?TlsRoots { T r } ^ `` }
            F _ → { ^ `sslrootcert cannot be read, or holds no certificate` }
        }
    } {}
    ? != 0 ( nurl_str_eq key `sslnegotiation` ) {
        = . c direct_tls != 0 ( nurl_str_eq ( string_data val ) `direct` )
        ^ ? | . c direct_tls != 0 ( nurl_str_eq ( string_data val ) `postgres` ) `` `sslnegotiation is postgres or direct`
    } {}
    ? != 0 ( nurl_str_eq key `channel_binding` ) {
        : s v ( string_data val )
        ? != 0 ( nurl_str_eq v `disable` ) { = . c binding # PgBinding PgBindDisable ^ `` } {}
        ? != 0 ( nurl_str_eq v `prefer` ) { = . c binding # PgBinding PgBindPrefer ^ `` } {}
        ? != 0 ( nurl_str_eq v `require` ) { = . c binding # PgBinding PgBindRequire ^ `` } {}
        ^ `channel_binding is one of disable, prefer and require`
    } {}
    ? != 0 ( nurl_str_eq key `options` ) { = . c options ( string_clone val ) ^ `` } {}
    ? != 0 ( nurl_str_eq key `application_name` ) { = . c application_name ( string_clone val ) ^ `` } {}
    ? != 0 ( nurl_str_eq key `connect_timeout` ) {
        : i n ( __pg_seconds val )
        ? < n 0 { ^ `connect_timeout is a number of seconds, at most 86400` } {}
        = . c connect_ms * n 1000
        ^ ``
    } {}
    ^ `the URL has a setting this client does not take; it takes sslmode, sslrootcert, sslcert, sslkey, sslnegotiation, channel_binding, options, application_name and connect_timeout`
}

// Digits alone, up to a day; -1 for anything else.
@ __pg_seconds String val → i {
    : ( Slice u ) b ( string_bytes val )
    : i n ( slice_len [u] b )
    ? | == n 0 > n 5 { ^ -1 } {}
    : ~ i out 0
    : ~ i k 0
    ~ < k n {
        : i d - ( slice_byte b k ) 48
        ? | < d 0 > d 9 { ^ -1 } {}
        = out + * out 10 d
        = k + k 1
    }
    ^ ? > out 86400 -1 out
}

@ __pg_has_nul String x → b {
    : ( Slice u ) b ( string_bytes x )
    : i n ( slice_len [u] b )
    : ~ i k 0
    ~ < k n { ? == ( slice_byte b k ) 0 { ^ T } {} = k + k 1 }
    ^ F
}

// Why no connection can be made from `c`, or ``. The protocol ends each text
// with a zero byte, so one inside a text would cut it short: a login as
// somebody else.
@ pgc_wrong PgConfig c → s {
    ? == ( string_len . c host ) 0 { ^ `no host` } {}
    ? | < . c port 1 > . c port 65535 { ^ `the port is not one of 1 to 65535` } {}
    ? == ( string_len . c user ) 0 { ^ `no user` } {}
    ? | | ( __pg_has_nul . c host ) ( __pg_has_nul . c user ) | ( __pg_has_nul . c password ) | ( __pg_has_nul . c database ) | ( __pg_has_nul . c options ) ( __pg_has_nul . c application_name ) {
        ^ `a zero byte in the host, user, password, database, options or application_name`
    } {}
    : b own ?? . c roots { T _ → T F → F }
    ?? . c sslmode {
        PgSslVerifyCa → {
            ? ! own { ^ `sslmode verify-ca needs roots of its own (sslrootcert): the system's vouch for anybody's certificate` } {}
        }
        PgSslRequire → {}
        PgSslVerifyFull → {}
        _ → {
            ? own { ^ `roots (sslrootcert) are for sslmode require, verify-ca and verify-full` } {}
            ? . c direct_tls { ^ `direct TLS (sslnegotiation) is for sslmode require, verify-ca and verify-full` } {}
        }
    }
    ? & ?? . c binding { PgBindRequire → T _ → F } ?? . c sslmode { PgSslDisable → T _ → F } { ^ `channel_binding=require needs TLS` } {}
    ? < . c connect_ms 0 { ^ `connect_ms is negative` } {}
    ? < . c query_ms 0 { ^ `query_ms is negative` } {}
    ? < . c stmt_cache 0 { ^ `stmt_cache is negative` } {}
    ^ ``
}
