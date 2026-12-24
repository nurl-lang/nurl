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
$ `stdlib/std/url.nu`
$ `err.nu`

: | PgSslMode {
    PgSslDisable  // plaintext
    PgSslPrefer  // TLS if the server offers it, its certificate not checked; without TLS a password goes only through SCRAM
    PgSslRequire  // TLS or no connection, the certificate not checked
    PgSslVerifyFull  // TLS, its chain checked against the system's trust store and its name against the host
}

: PgConfig {
    String host
    i port
    String user
    String password
    String database  // empty: the one named as the user
    PgSslMode sslmode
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
        ( string_clone . c application_name )
        . c connect_ms
        . c query_ms
        . c stmt_cache
        ( NetDialer_share . c dialer )
    }
}

// The mode libpq gives this name; F for a name this client has no mode for
// (`allow`, `verify-ca`), so that nobody gets less than they asked for.
@ pg_sslmode s name → ?PgSslMode {
    ? != 0 ( nurl_str_eq name `disable` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslDisable } } {}
    ? != 0 ( nurl_str_eq name `prefer` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslPrefer } } {}
    ? != 0 ( nurl_str_eq name `require` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslRequire } } {}
    ? != 0 ( nurl_str_eq name `verify-full` ) { ^ @ ?PgSslMode { T # PgSslMode PgSslVerifyFull } } {}
    ^ @ ?PgSslMode { F }
}

@ __pg_bad_config s why → !PgConfig PgError { ^ @ !PgConfig PgError { F ( pg_error_text # PgErrKind PgBadConfig why ) } }

// postgres://[user[:password]@]host[:port][/database][?setting=value&…]
//
// `postgresql://` too; every part percent-decoded. The settings are sslmode,
// application_name and connect_timeout (whole seconds, 0 for no limit).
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
        : ( Vec String ) settings ( string_split . u query `&` )
        ~ one settings {
            : i len ( string_len one )
            : i eq ?? ( string_index_of one `=` ) { T at → at F → len }
            : String key ( url_percent_decode ( string_data ( string_substr one 0 eq ) ) )
            : String val ( url_percent_decode ( string_data ( string_substr one ? < eq len + eq 1 len len ) ) )
            : s why ( __pg_setting c ( string_data key ) val )
            ? > ( nurl_str_len why ) 0 { ^ ( __pg_bad_config why ) } {}
        }
    } {}
    ^ @ !PgConfig PgError { T c }
}

// One setting of a URL's query taken into `c`; what is wrong with it, or ``.
@ __pg_setting inout PgConfig c s key String val → s {
    ? != 0 ( nurl_str_eq key `sslmode` ) {
        ?? ( pg_sslmode ( string_data val ) ) {
            T m → { = . c sslmode m ^ `` }
            F → { ^ `sslmode is one of disable, prefer, require and verify-full` }
        }
    } {}
    ? != 0 ( nurl_str_eq key `application_name` ) { = . c application_name ( string_clone val ) ^ `` } {}
    ? != 0 ( nurl_str_eq key `connect_timeout` ) {
        : i n ( __pg_seconds val )
        ? < n 0 { ^ `connect_timeout is a number of seconds, at most 86400` } {}
        = . c connect_ms * n 1000
        ^ ``
    } {}
    ^ `the URL has a setting this client does not take; it takes sslmode, application_name and connect_timeout`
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
    ? | | ( __pg_has_nul . c host ) ( __pg_has_nul . c user ) | ( __pg_has_nul . c password ) | ( __pg_has_nul . c database ) ( __pg_has_nul . c application_name ) {
        ^ `a zero byte in the host, user, password, database or application_name`
    } {}
    ? < . c connect_ms 0 { ^ `connect_ms is negative` } {}
    ? < . c query_ms 0 { ^ `query_ms is negative` } {}
    ? < . c stmt_cache 0 { ^ `stmt_cache is negative` } {}
    ^ ``
}
