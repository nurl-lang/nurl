// packages/nproxy/src/config.nu — the configuration, read once.
//
// The file is TOML. Everything a request needs is resolved here, once:
// upstream names become indexes, locations are ordered so the first match
// is the right one (exact paths, then prefixes longest first), and each
// listening address knows its servers. What reaches a connection is plain
// data it only reads.
//
//   [global]
//   access_log = "-"                # a path, "-" for stdout, "off"
//   client_idle_timeout_ms = 60000  # between requests on a connection
//   client_header_timeout_ms = 30000
//   max_head_bytes = 16384          # request line + fields
//   max_body_bytes = 0              # 0 = no limit
//
//   [[upstream]]
//   name = "app"
//   servers = ["127.0.0.1:8081", "127.0.0.1:8082"]
//   balance = "round_robin"         # or "least_conn"
//   keepalive = 64                  # idle connections kept per server
//   keepalive_timeout_ms = 30000    # an idle one older than this is closed
//                                   # (keep it below the upstream's own)
//   connect_timeout_ms = 3000
//   read_timeout_ms = 60000         # also the send timeout
//   max_fails = 1                   # failures before a server rests
//   fail_timeout_ms = 10000         # how long it rests
//
//   [[server]]
//   listen = ["0.0.0.0:443"]
//   server_name = ["example.com", "*.example.com"]
//   tls_cert = "ec.pem"             # a classical leaf (EC P-256 / RSA)
//   tls_key = "ec.key"
//   tls_pq_cert = "mldsa.pem"       # optional ML-DSA leaf beside it
//   tls_pq_key = "mldsa.key"
//   location = [
//     { path = "/", proxy_pass = "app" },
//     { path = "/static/", alias = "/srv/www" },  # /static/a → /srv/www/a
//     { path = "/img/", root = "/srv" },          # /img/a → /srv/img/a
//     { exact = "/health", return = 200, body = "ok\n" },
//     { path = "/old/", return = 301, location = "https://example.com/" },
//   ]

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/toml.nu`

@ act_proxy → i { ^ 0 }

@ act_static → i { ^ 1 }

@ act_return → i { ^ 2 }

: Location {
    b exact
    String path
    i action
    i upstream  // index into Config.upstreams (act_proxy)
    String root  // act_static: the directory (root: + the whole path;
    b alias  //   alias: + the path past the location's prefix)
    String index  // act_static: file served for a directory
    i code  // act_return
    String body  // act_return
    String redirect  // act_return: Location value
}

: VServer {
    ( Vec String ) names  // lower case; "*.x" matches any subdomain of x
    ( Vec Location ) locs
    String tls_cert
    String tls_key
    String tls_pq_cert
    String tls_pq_key
}

: UpServer {
    String host
    i port
    String addr  // "host:port" as written, for the log
}

: Upstream {
    String name
    ( Vec UpServer ) servers
    b least_conn
    i keepalive
    i keepalive_ms
    i connect_ms
    i read_ms
    i max_fails
    i fail_ms
}

// One listening address and the servers on it (the first is the default).
: Listen {
    String host
    i port
    b tls
    ( Vec i ) servers
}

: Config {
    String access_log
    i idle_ms
    i header_ms
    i max_head
    i max_body
    ( Vec Upstream ) upstreams
    ( Vec VServer ) servers
    ( Vec Listen ) listens
}

@ cf_eq s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// ── reading values ─────────────────────────────────────────────────

@ __cf_str TomlValue t s key s dflt → String {
    ?? ( toml_get t key ) {
        T v → { ?? ( toml_as_str v ) { T x → { ^ x } F → {} } }
        F _ → {}
    }
    ^ ( string_from dflt )
}

@ __cf_int TomlValue t s key i dflt → i {
    ?? ( toml_get t key ) {
        T v → { ?? ( toml_as_int v ) { T x → { ^ x } F _ → {} } }
        F _ → {}
    }
    ^ dflt
}

@ __cf_has TomlValue t s key → b {
    ?? ( toml_get t key ) { T _ → { ^ T } F _ → { ^ F } }
}

// A string, or an array of strings, as a list.
@ __cf_strs TomlValue t s key → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ?? ( toml_get t key ) {
        T v → {
            ?? v {
                TStr x → { ( vec_push [String] out ( string_clone x ) ) }
                TArr items → {
                    : i n ( vec_len [TomlValue] items )
                    : ~ i k 0
                    ~ < k n {
                        ?? ( toml_as_str ( vec_at [TomlValue] items k ) ) {
                            T x → { ( vec_push [String] out x ) }
                            F → {}
                        }
                        = k + k 1
                    }
                }
                _ → {}
            }
        }
        F _ → {}
    }
    ^ out
}

// The tables of an array of tables (`[[name]]`).
@ __cf_tables TomlValue t s key → ( Vec TomlValue ) {
    : ( Vec TomlValue ) out ( vec_new [TomlValue] )
    ?? ( toml_get t key ) {
        T v → {
            ?? v {
                TArr items → {
                    : i n ( vec_len [TomlValue] items )
                    : ~ i k 0
                    ~ < k n {
                        : TomlValue e ( vec_at [TomlValue] items k )
                        ?? e { TTable _ → { ( vec_push [TomlValue] out e ) } _ → {} }
                        = k + k 1
                    }
                }
                TTable _ → { ( vec_push [TomlValue] out v ) }
                _ → {}
            }
        }
        F _ → {}
    }
    ^ out
}

// "host:port" / "[v6]:port" / ":port" / "port" → host and port; port -1
// when there is none.
: HostPort { String host i port }

@ cf_split_hostport s text → HostPort {
    : ( Slice u ) b ( slice_of_str text )
    : i n ( slice_len [u] b )
    : ~ i colon -1
    : ~ i k - n 1
    ~ >= k 0 {
        : i c ( slice_byte b k )
        ? == c 58 { = colon k break } {}
        ? == c 93 { break } {}
        = k - k 1
    }
    : ~ i hs 0
    : ~ i he ? < colon 0 n colon
    ? & > he 0 & == ( slice_byte b 0 ) 91 == ( slice_byte b - he 1 ) 93 { = hs 1 = he - he 1 } {}
    : String host ( string_new )
    ( string_push_window host b hs - he hs )
    : ~ i port -1
    ? >= colon 0 {
        : ~ i p 0
        : ~ i j + colon 1
        ? >= j n { = p -1 } {}
        ~ < j n {
            : i d ( slice_byte b j )
            ? | < d 48 > d 57 { = p -1 break } {}
            = p + * p 10 - d 48
            ? > p 65535 { = p -1 break } {}
            = j + j 1
        }
        = port p
    } {
        // a bare number is a port
        : ~ i p 0
        : ~ i j 0
        ~ < j n {
            : i d ( slice_byte b j )
            ? | < d 48 > d 57 { = p -1 break } {}
            = p + * p 10 - d 48
            = j + j 1
        }
        ? & > n 0 & >= p 0 <= p 65535 { = port p ( string_clear host ) } {}
    }
    ^ @ HostPort { host port }
}

// ── errors ─────────────────────────────────────────────────────────

@ __cf_err s a s b → !Config String {
    : String m ( string_from a )
    ( string_push_str m b )
    ^ @ !Config String { F m }
}

// ── locations ──────────────────────────────────────────────────────

@ __cf_upstream_index ( Vec Upstream ) ups s name → i {
    : i n ( vec_len [Upstream] ups )
    : ~ i k 0
    ~ < k n {
        ? ( cf_eq ( string_data . ( vec_at [Upstream] ups k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ __cf_location TomlValue t ( Vec Upstream ) ups → !Location String {
    : b exact ( __cf_has t `exact` )
    : String path ? exact ( __cf_str t `exact` `` ) ( __cf_str t `path` `/` )
    ? | == ( string_len path ) 0 != ( string_get path 0 ) 47 {
        : String m ( string_from `a location path must start with '/': ` )
        ( string_append m path )
        ^ @ !Location String { F m }
    } {}
    : ~ i action -1
    : ~ i up -1
    ? ( __cf_has t `proxy_pass` ) {
        : String name ( __cf_str t `proxy_pass` `` )
        = up ( __cf_upstream_index ups ( string_data name ) )
        ? < up 0 {
            : String m ( string_from `proxy_pass names no upstream: ` )
            ( string_append m name )
            ^ @ !Location String { F m }
        } {}
        = action ( act_proxy )
    } {}
    : b alias ( __cf_has t `alias` )
    ? | alias ( __cf_has t `root` ) { = action ( act_static ) } {}
    ? ( __cf_has t `return` ) { = action ( act_return ) } {}
    ? < action 0 {
        : String m ( string_from `a location needs proxy_pass, root, alias or return: ` )
        ( string_append m path )
        ^ @ !Location String { F m }
    } {}
    : i code ( __cf_int t `return` 0 )
    ? & == action ( act_return ) | < code 100 > code 599 {
        ^ @ !Location String { F ( string_from `return needs a status code 100-599` ) }
    } {}
    : String given_root ? alias ( __cf_str t `alias` `` ) ( __cf_str t `root` `` )
    : i rl ( string_len given_root )
    // a root without its trailing slash, so root + path never doubles it
    : String root ? & > rl 1 == ( string_get given_root - rl 1 ) 47 ( string_substr given_root 0 - rl 1 ) ( string_clone given_root )
    ^ @ !Location String { T @ Location {
            exact path action up root alias ( __cf_str t `index` `index.html` )
            code ( __cf_str t `body` `` ) ( __cf_str t `location` `` )
        } }
}

// Exact locations first, then prefixes, longest first: the first match is
// then the one nginx's rules pick.
@ __cf_order_locs ( Vec Location ) locs → ( Vec Location ) {
    : ( Vec Location ) out ( vec_new [Location] )
    : i n ( vec_len [Location] locs )
    : ( Vec b ) taken ( vec_new [b] )
    : ~ i k 0
    ~ < k n { ( vec_push [b] taken F ) = k + k 1 }
    = k 0
    ~ < k n {
        ? . ( vec_at [Location] locs k ) exact {
            ( vec_push [Location] out ( vec_at [Location] locs k ) )
            ( vec_put [b] taken k T )
        } {}
        = k + k 1
    }
    : ~ i placed ( vec_len [Location] out )
    ~ < placed n {
        : ~ i best -1
        : ~ i best_len -1
        = k 0
        ~ < k n {
            ? ! ( vec_at [b] taken k ) {
                : i l ( string_len . ( vec_at [Location] locs k ) path )
                ? > l best_len { = best k = best_len l } {}
            } {}
            = k + k 1
        }
        ( vec_push [Location] out ( vec_at [Location] locs best ) )
        ( vec_put [b] taken best T )
        = placed + placed 1
    }
    ^ out
}

// ── loading ────────────────────────────────────────────────────────

@ __cf_upstreams TomlValue root → !( Vec Upstream ) String {
    : ( Vec Upstream ) ups ( vec_new [Upstream] )
    : ( Vec TomlValue ) ts ( __cf_tables root `upstream` )
    : i n ( vec_len [TomlValue] ts )
    : ~ i k 0
    ~ < k n {
        : TomlValue t ( vec_at [TomlValue] ts k )
        : String name ( __cf_str t `name` `` )
        ? == ( string_len name ) 0 { ^ @ !( Vec Upstream ) String { F ( string_from `an upstream needs a name` ) } } {}
        : ( Vec String ) addrs ( __cf_strs t `servers` )
        : ( Vec UpServer ) svs ( vec_new [UpServer] )
        : i m ( vec_len [String] addrs )
        : ~ i j 0
        ~ < j m {
            : String a ( vec_at [String] addrs j )
            : HostPort hp ( cf_split_hostport ( string_data a ) )
            ? | < . hp port 1 == ( string_len . hp host ) 0 {
                : String msg ( string_from `upstream server needs host:port: ` )
                ( string_append msg a )
                ^ @ !( Vec Upstream ) String { F msg }
            } {}
            ( vec_push [UpServer] svs @ UpServer { . hp host . hp port ( string_clone a ) } )
            = j + j 1
        }
        ? == m 0 {
            : String msg ( string_from `upstream has no servers: ` )
            ( string_append msg name )
            ^ @ !( Vec Upstream ) String { F msg }
        } {}
        : String bal ( __cf_str t `balance` `round_robin` )
        : b lc ( cf_eq ( string_data bal ) `least_conn` )
        ? & ! lc ! ( cf_eq ( string_data bal ) `round_robin` ) {
            : String msg ( string_from `balance is round_robin or least_conn: ` )
            ( string_append msg bal )
            ^ @ !( Vec Upstream ) String { F msg }
        } {}
        ( vec_push [Upstream] ups @ Upstream {
            name svs lc ( __cf_int t `keepalive` 64 ) ( __cf_int t `keepalive_timeout_ms` 30000 ) ( __cf_int t `connect_timeout_ms` 3000 )
            ( __cf_int t `read_timeout_ms` 60000 ) ( __cf_int t `max_fails` 1 ) ( __cf_int t `fail_timeout_ms` 10000 )
        } )
        = k + k 1
    }
    ^ @ !( Vec Upstream ) String { T ups }
}

@ __cf_listen_index ( Vec Listen ) ls String host i port → i {
    : i n ( vec_len [Listen] ls )
    : ~ i k 0
    ~ < k n {
        : Listen l ( vec_at [Listen] ls k )
        ? & == . l port port ( string_eq . l host host ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ config_parse s text → !Config String {
    : TomlValue root ?? ( toml_parse text ) {
        T v → v
        F e → { ^ ( __cf_err `configuration is not valid TOML: ` ( toml_err_name e ) ) }
    }
    : TomlValue g ?? ( toml_get root `global` ) { T v → v F _ → @ TomlValue { TTable ( vec_new [TomlEntry] ) } }
    : ( Vec Upstream ) ups ?? ( __cf_upstreams root ) { T u → u F m → { ^ @ !Config String { F m } } }
    : ( Vec VServer ) servers ( vec_new [VServer] )
    : ( Vec Listen ) listens ( vec_new [Listen] )
    : ( Vec TomlValue ) ts ( __cf_tables root `server` )
    : i n ( vec_len [TomlValue] ts )
    ? == n 0 { ^ ( __cf_err `no [[server]] in the configuration` `` ) } {}
    : ~ i k 0
    ~ < k n {
        : TomlValue t ( vec_at [TomlValue] ts k )
        : ( Vec Location ) locs ( vec_new [Location] )
        ?? ( toml_get t `location` ) {
            T lv → {
                ?? lv {
                    TArr items → {
                        : i m ( vec_len [TomlValue] items )
                        : ~ i j 0
                        ~ < j m {
                            ?? ( __cf_location ( vec_at [TomlValue] items j ) ups ) {
                                T loc → { ( vec_push [Location] locs loc ) }
                                F msg → { ^ @ !Config String { F msg } }
                            }
                            = j + j 1
                        }
                    }
                    _ → { ^ ( __cf_err `location must be an array of tables` `` ) }
                }
            }
            F _ → {}
        }
        ? == ( vec_len [Location] locs ) 0 { ^ ( __cf_err `a server has no location` `` ) } {}
        : ( Vec String ) names ( vec_new [String] )
        : ( Vec String ) given ( __cf_strs t `server_name` )
        : i gn ( vec_len [String] given )
        : ~ i j 0
        ~ < j gn { ( vec_push [String] names ( string_to_lower ( vec_at [String] given j ) ) ) = j + j 1 }
        : String cert ( __cf_str t `tls_cert` `` )
        : String key ( __cf_str t `tls_key` `` )
        : b tls > ( string_len cert ) 0
        ? & tls == ( string_len key ) 0 { ^ ( __cf_err `tls_cert without tls_key` `` ) } {}
        : i sidx ( vec_len [VServer] servers )
        ( vec_push [VServer] servers @ VServer {
            names ( __cf_order_locs locs ) cert key ( __cf_str t `tls_pq_cert` `` ) ( __cf_str t `tls_pq_key` `` )
        } )
        : ( Vec String ) addrs ( __cf_strs t `listen` )
        ? == ( vec_len [String] addrs ) 0 { ( vec_push [String] addrs ( string_from ? tls `0.0.0.0:443` `0.0.0.0:80` ) ) } {}
        : i an ( vec_len [String] addrs )
        = j 0
        ~ < j an {
            : HostPort hp ( cf_split_hostport ( string_data ( vec_at [String] addrs j ) ) )
            ? < . hp port 0 {
                : String m ( string_from `listen needs a port: ` )
                ( string_append m ( vec_at [String] addrs j ) )
                ^ @ !Config String { F m }
            } {}
            : String host ? == ( string_len . hp host ) 0 ( string_from `0.0.0.0` ) . hp host
            : i li ( __cf_listen_index listens host . hp port )
            ? < li 0 {
                : ( Vec i ) sv ( vec_new [i] )
                ( vec_push [i] sv sidx )
                ( vec_push [Listen] listens @ Listen { host . hp port tls sv } )
            } {
                : Listen l ( vec_at [Listen] listens li )
                ? != . l tls tls {
                    : String m ( string_from `one address is both TLS and plain: ` )
                    ( string_append m ( vec_at [String] addrs j ) )
                    ^ @ !Config String { F m }
                } {}
                ( vec_push [i] . l servers sidx )
            }
            = j + j 1
        }
        = k + k 1
    }
    ^ @ !Config String { T @ Config {
            ( __cf_str g `access_log` `-` )
            ( __cf_int g `client_idle_timeout_ms` 60000 )
            ( __cf_int g `client_header_timeout_ms` 30000 )
            ( __cf_int g `max_head_bytes` 16384 )
            ( __cf_int g `max_body_bytes` 0 )
            ups servers listens
        } }
}

@ config_load s path → !Config String {
    ?? ( read_file path ) {
        T text → { ^ ( config_parse ( string_data text ) ) }
        F _ → { ^ ( __cf_err `cannot read the configuration file: ` path ) }
    }
}
