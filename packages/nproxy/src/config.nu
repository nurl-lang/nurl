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
//   http2 = true                    # HTTP/2: by ALPN over TLS, by prior
//                                   # knowledge (h2c) on plain addresses
//   http3 = true                    # HTTP/3 over QUIC beside every TLS
//                                   # address (the same port, UDP), told to
//                                   # clients by Alt-Svc
//   max_ranges = 64                 # byte ranges taken from one Range
//                                   # field (more: the whole file); 0
//                                   # turns range requests off
//   websocket_idle_timeout_ms = 3600000  # (at most 30 days) a WebSocket tunnel with no byte
//                                   # either way this long is closed
//   metrics = "127.0.0.1:9113"      # an address of its own that answers
//                                   # /metrics for Prometheus (none by
//                                   # default; keep it off the open net)
//   strict_sni = false              # a TLS client asking for a name (SNI)
//                                   # no server on its address has, or for
//                                   # none, is refused (unrecognized_name)
//                                   # rather than shown the address's
//                                   # first certificate
//
// Any value may come from the environment: ${NAME}, or ${NAME:-default}
// when it may be unset (`servers = ["${APP_HOST}:8080"]`,
// `keepalive = ${KEEPALIVE:-64}`); $${ is a literal `${`. A variable
// with no default that is not set is an error, as an unknown key is.
// Inside a quoted string the value is escaped, so it cannot end the
// string; comments are not looked at.
//
//   [acme]                          # certificates from a CA (RFC 8555)
//   directory = "https://acme-v02.api.letsencrypt.org/directory"
//   email = "ops@example.com"       # optional: the CA's contact for the account
//   state = "/var/lib/nproxy/acme"  # the account key and the certificates
//   # A server with tls_acme = true has its certificate issued, and renewed,
//   # by this CA: <state>/<first server_name>.crt and .key. Every name of
//   # the server is proved over http-01, so the CA must reach this proxy on
//   # port 80 for each name (a plain address; the answers come before any
//   # location). Until the first certificate arrives, a self-signed one is
//   # shown. Renewal follows the CA's renewal window (RFC 9773, ARI) when it
//   # has one, else two thirds into the certificate's life; a renewed pair
//   # is served from the next connection on.
//
//   [telemetry]                     # traces and metrics to an OpenTelemetry
//                                   # backend (packages/otel); where to is
//                                   # said by the standard OTEL_* variables
//   service = "nproxy"              # its name there
//   traces = true
//   metrics = true
//   trust_callers = false           # T: a client's trace goes on here, and is
//                                   # sampled as it says; F: each request
//                                   # starts a trace, linked to the client's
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
//   server_name = ["example.com", "*.example.com"]   # a request (by Host) and a TLS
//                                   # client (by SNI) go to the server with
//                                   # the exact name, else the longest
//                                   # *.suffix over it, the first on a tie
//   tls_cert = "ec.pem"             # a classical leaf (EC P-256 / RSA)
//   tls_key = "ec.key"
//   tls_pq_cert = "mldsa.pem"       # optional ML-DSA leaf beside it
//   tls_pq_key = "mldsa.key"
//   # tls_acme = true               # instead of tls_cert / tls_key: from [acme]
//   # Several servers may share a TLS address, each with its own
//   # certificate: a client is shown the one whose server_name matches
//   # the name it asks for (SNI) — exactly, else the longest *.suffix —
//   # and otherwise the first server's on the address. Certificate and
//   # key files changed on disk (a renewal) are served from the next
//   # connection on, within about a second, or at once on SIGHUP; a pair
//   # that does not load is reported and the old one stays.
//   location = [
//     { path = "/", proxy_pass = "app" },        # websocket = false: no upgrade passed on
//     { path = "/static/", alias = "/srv/www" },  # /static/a → /srv/www/a
//     { path = "/img/", root = "/srv" },          # /img/a → /srv/img/a
//     { exact = "/health", return = 200, body = "ok\n" },
//     { exact = "/metrics", metrics = true },    # the same text as [global] metrics
//     { path = "/old/", return = 301, location = "https://example.com/" },
//   ]

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/toml.nu`
$ `stdlib/ext/toml_env.nu`
$ `stdlib/ext/env.nu`

@ act_proxy → i { ^ 0 }

@ act_static → i { ^ 1 }

@ act_return → i { ^ 2 }

// A cache zone's purge endpoint (proxy_cache.nu pc_purge).
@ act_purge → i { ^ 3 }

// The proxy's numbers for Prometheus (telemetry.nu).
@ act_metrics → i { ^ 4 }

: Location {
    // (the flags side by side: one word for the three, where each took
    // one of its own — the location is copied for every request)
    b exact
    b alias  // act_static: alias (+ the path past the location's prefix), not root (+ the whole path)
    b websocket  // act_proxy: an upgrade (a WebSocket) is passed on, and its tunnel kept
    String path
    i action
    i upstream  // index into Config.upstreams (act_proxy)
    i cache  // act_proxy: index into Config.caches, -1: no response cache; act_purge: the zone purged
    String root  // act_static: the directory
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
    b acme  // tls_cert / tls_key are kept by the ACME client (acme.nu)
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
// A response cache zone (cache.nu), named by the locations that use it.
: CacheZone {
    String name
    i max_mem  // bytes of responses held in memory, and of the keys of both tiers' indexes
    i max_entries
    i max_object  // a larger response is passed on, not stored
    i heur_max  // seconds: the most a heuristic freshness lifetime is (RFC 9111 §4.2.2)
    i lock_ms  // how long a request waits for another's fill of the same key
    String path  // the disk tier's directory, "" for none
    i max_disk  // bytes of files it holds
    b ignore_cc  // freshness from default_ttl, not the response's Cache-Control / Expires
    i default_ttl  // seconds (with ignore_cc)
    i min_uses  // a response is stored once its key was asked this many times
}

: Listen {
    String host
    i port
    b tls
    ( Vec i ) servers
}

// `scraped`: some location answers with the metrics.
: Telemetry { b on String service b traces b metrics b trust_callers b scraped }

: Config {
    String access_log
    i idle_ms
    i header_ms
    i max_head
    i max_body
    i max_ranges
    b http2  // HTTP/2: offered by ALPN on TLS addresses, by prior knowledge (h2c) on plain ones
    b http3  // HTTP/3: a UDP listener beside every TLS address, offered by Alt-Svc
    i ws_idle_ms  // a WebSocket (upgrade) tunnel with no byte either way this long is closed
    b strict_sni  // TLS: refuse a client whose name (SNI) no server on its address has
    String acme_directory  // [acme]: the CA's directory URL, "" for no ACME
    String acme_email
    String acme_state  // the directory the account key and the certificates are kept in
    b acme_on  // a server has tls_acme
    ( Vec Upstream ) upstreams
    ( Vec CacheZone ) caches
    ( Vec VServer ) servers
    ( Vec Listen ) listens
    // (One word: what a request is served with goes by value.)
    ( Arc Telemetry ) telemetry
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

@ __cf_bool TomlValue t s key b dflt → b {
    ?? ( toml_get t key ) {
        T v → { ?? v { TBool x → { ^ x } _ → {} } }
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
            ? > p 65535 { = p -1 break } {}
            = j + j 1
        }
        ? & > n 0 >= p 0 { = port p ( string_clear host ) } {}
    }
    ^ @ HostPort { host port }
}

// ── what a table may hold ──────────────────────────────────────────
//
// Every table is checked against the keys it may have before anything is
// read from it: a key nobody reads (a typo) or a value of the wrong type
// (`listen = 8080` for `listen = "8080"`) is an error the configuration
// check reports, never a default quietly put in its place. A spec is
// `key:t` words, `t` one of: s a string, i a whole number >= 0, p one
// >= 1, S a string or a list of strings, A a list of tables, T a table.

// The type letter `key` has in `spec`, or -1 when it has none.
@ __cf_spec_type s spec String key → i {
    : ( Slice u ) b ( slice_of_str spec )
    : ( Slice u ) kb ( slice_of_str ( string_data key ) )
    : i n ( slice_len [u] b )
    : i kl ( slice_len [u] kb )
    : ~ i p 0
    ~ < p n {
        : ~ i q p
        ~ & < q n != ( slice_byte b q ) 58 { = q + q 1 }
        ? >= + q 1 n { ^ -1 } {}
        ? == - q p kl {
            : ~ i j 0
            ~ & < j kl == ( slice_byte b + p j ) ( slice_byte kb j ) { = j + j 1 }
            ? == j kl { ^ ( slice_byte b + q 1 ) } {}
        } {}
        = p + q 3
    }
    ^ -1
}

@ __cf_is_table TomlValue v → b { ^ ?? v { TTable _ → T _ → F } }

@ __cf_type_ok TomlValue v i ty → b {
    ? == ty 115 { ^ ?? v { TStr _ → T _ → F } } {}
    ? == ty 98 { ^ ?? v { TBool _ → T _ → F } } {}
    ? == ty 105 { ^ ?? v { TInt x → >= x 0 _ → F } } {}
    ? == ty 112 { ^ ?? v { TInt x → >= x 1 _ → F } } {}
    ? == ty 84 { ^ ( __cf_is_table v ) } {}
    : b strs == ty 83
    ?? v {
        TStr _ → { ^ strs }
        TTable _ → { ^ ! strs }
        TArr items → {
            : i n ( vec_len [TomlValue] items )
            : ~ i k 0
            ~ < k n {
                : TomlValue e ( vec_at [TomlValue] items k )
                ? strs { ?? e { TStr _ → {} _ → { ^ F } } } { ? ! ( __cf_is_table e ) { ^ F } {} }
                = k + k 1
            }
            ^ T
        }
        _ → { ^ F }
    }
}

@ __cf_type_name i ty → s {
    ? == ty 115 { ^ `a string` } {}
    ? == ty 98 { ^ `true or false` } {}
    ? == ty 105 { ^ `a whole number (0 or more)` } {}
    ? == ty 112 { ^ `a whole number (1 or more)` } {}
    ? == ty 83 { ^ `a string or a list of strings` } {}
    ? == ty 65 { ^ `a list of tables` } {}
    ^ `a table`
}

@ __cf_check TomlValue t s spec s what → !v String {
    ?? t {
        TTable es → {
            : i n ( vec_len [TomlEntry] es )
            : ~ i k 0
            ~ < k n {
                : TomlEntry e ( vec_at [TomlEntry] es k )
                : i ty ( __cf_spec_type spec . e key )
                ? < ty 0 {
                    : String m ( string_from `unknown key in ` )
                    ( string_push_str m what )
                    ( string_push_str m `: ` )
                    ( string_append m . e key )
                    ^ @ !v String { F m }
                } {}
                ? ! ( __cf_type_ok . e value ty ) {
                    : String m ( string_from what )
                    ( string_push_char m 46 )
                    ( string_append m . e key )
                    ( string_push_str m ` must be ` )
                    ( string_push_str m ( __cf_type_name ty ) )
                    ^ @ !v String { F m }
                } {}
                = k + k 1
            }
            ^ @ !v String { T 0 }
        }
        _ → {
            : String m ( string_from what )
            ( string_push_str m ` must be a table` )
            ^ @ !v String { F m }
        }
    }
}

@ __cf_spec_root → s { ^ `global:T acme:T telemetry:T upstream:A cache:A server:A ` }

@ __cf_spec_acme → s { ^ `directory:s email:s state:s ` }

@ __cf_spec_telemetry → s { ^ `service:s traces:b metrics:b trust_callers:b ` }

@ __cf_spec_cache → s { ^ `name:s max_mem:p max_entries:p max_object:p heuristic_max_s:i lock_timeout_ms:p path:s max_disk:p ignore_cache_control:b default_ttl_s:i min_uses:p ` }

@ __cf_spec_global → s { ^ `access_log:s client_idle_timeout_ms:p client_header_timeout_ms:p max_head_bytes:p max_body_bytes:i max_ranges:i http2:b http3:b websocket_idle_timeout_ms:p strict_sni:b metrics:s ` }

@ __cf_spec_upstream → s {
    ^ `name:s servers:S balance:s keepalive:i keepalive_timeout_ms:p connect_timeout_ms:p read_timeout_ms:p max_fails:i fail_timeout_ms:p `
}

@ __cf_spec_server → s { ^ `listen:S server_name:S tls_cert:s tls_key:s tls_pq_cert:s tls_pq_key:s tls_acme:b location:A ` }

@ __cf_spec_location → s { ^ `path:s exact:s proxy_pass:s root:s alias:s index:s return:i body:s location:s websocket:b cache:s purge:s metrics:b ` }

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

@ __cf_location TomlValue t ( Vec Upstream ) ups ( Vec CacheZone ) caches → !Location String {
    ?? ( __cf_check t ( __cf_spec_location ) `location` ) { T _ → {} F m → { ^ @ !Location String { F m } } }
    : b exact ( __cf_has t `exact` )
    ? & exact ( __cf_has t `path` ) { ^ @ !Location String { F ( string_from `a location has path or exact, not both` ) } } {}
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
    : b has_root ( __cf_has t `root` )
    : b has_ret ( __cf_has t `return` )
    : b has_purge ( __cf_has t `purge` )
    // one thing to do with a request: proxy it, serve a file, answer, or
    // purge a cache zone
    : b has_metrics ( __cf_bool t `metrics` F )
    : i acts + + + + ? >= action 0 1 0 ? | alias has_root 1 0 ? has_ret 1 0 ? has_purge 1 0 ? has_metrics 1 0
    ? | > acts 1 & alias has_root {
        : String m ( string_from `a location has one of proxy_pass, root, alias, return, purge or metrics: ` )
        ( string_append m path )
        ^ @ !Location String { F m }
    } {}
    ? | alias has_root { = action ( act_static ) } {}
    ? has_ret { = action ( act_return ) } {}
    ? has_purge { = action ( act_purge ) } {}
    ? has_metrics { = action ( act_metrics ) } {}
    ? < action 0 {
        : String m ( string_from `a location needs proxy_pass, root, alias, return, purge or metrics: ` )
        ( string_append m path )
        ^ @ !Location String { F m }
    } {}
    : i code ( __cf_int t `return` 0 )
    // a final response: a 1xx is interim, and a request answered with
    // one alone would leave its client waiting for the final one
    ? & == action ( act_return ) | < code 200 > code 599 {
        ^ @ !Location String { F ( string_from `return needs a final status code 200-599` ) }
    } {}
    : String given_root ? alias ( __cf_str t `alias` `` ) ( __cf_str t `root` `` )
    : i rl ( string_len given_root )
    // an empty directory would make the request's own path the file's
    ? & == action ( act_static ) == rl 0 {
        : String m ( string_from `root and alias name a directory: ` )
        ( string_append m path )
        ^ @ !Location String { F m }
    } {}
    // a root without its trailing slash, so root + path never doubles it
    : String root ? & > rl 1 == ( string_get given_root - rl 1 ) 47 ( string_substr given_root 0 - rl 1 ) ( string_clone given_root )
    : ~ i cache -1
    ? has_purge {
        : String pn ( __cf_str t `purge` `` )
        = cache ( __cf_cache_index caches ( string_data pn ) )
        ? < cache 0 {
            : String m ( string_from `purge names no [[cache]] zone: ` )
            ( string_append m pn )
            ^ @ !Location String { F m }
        } {}
    } {}
    ? ( __cf_has t `cache` ) {
        : String cn ( __cf_str t `cache` `` )
        = cache ( __cf_cache_index caches ( string_data cn ) )
        ? < cache 0 {
            : String m ( string_from `cache names no [[cache]] zone: ` )
            ( string_append m cn )
            ^ @ !Location String { F m }
        } {}
        ? != action ( act_proxy ) {
            : String m ( string_from `cache is for a proxy_pass location: ` )
            ( string_append m path )
            ^ @ !Location String { F m }
        } {}
    } {}
    ^ @ !Location String { T @ Location {
            exact alias ( __cf_bool t `websocket` T ) path action up cache root ( __cf_str t `index` `index.html` )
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

// A server name as a client's request and TLS name are compared with
// it: lower case, and without the trailing dot of an absolute name
// ("Example.COM." is example.com, as std/tls_server.nu reads a TLS name).
@ __cf_canon_name String n → String {
    : String low ( string_to_lower n )
    : i l ( string_len low )
    ? & > l 1 == ( slice_byte ( string_bytes low ) - l 1 ) 46 { ^ ( string_substr low 0 - l 1 ) } {}
    ^ low
}

// No label of `n` (a canonical name: its one trailing dot gone) is empty:
// no leading dot, no "..", no dot left at the end ("b.test.." is not a
// name, and stripped of one dot it would match one by TLS but not by Host).
@ __cf_labels_ok String n → b {
    : ( Slice u ) b ( string_bytes n )
    : i l ( slice_len [u] b )
    ? == l 0 { ^ F } {}
    ? | == ( slice_byte b 0 ) 46 == ( slice_byte b - l 1 ) 46 { ^ F } {}
    : ~ i k 1
    ~ < k l {
        ? & == ( slice_byte b k ) 46 == ( slice_byte b - k 1 ) 46 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __cf_host_name String n → b {
    : ( Slice u ) b ( string_bytes n )
    : i l ( slice_len [u] b )
    : ~ i k 0
    ~ < k l {
        : i c ( slice_byte b k )
        ? ! | | & >= c 97 <= c 122 & >= c 65 <= c 90 | & >= c 48 <= c 57 | | | == c 45 == c 46 == c 95 == c 126 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __cf_upstreams TomlValue root → !( Vec Upstream ) String {
    : ( Vec Upstream ) ups ( vec_new [Upstream] )
    : ( Vec TomlValue ) ts ( __cf_tables root `upstream` )
    : i n ( vec_len [TomlValue] ts )
    : ~ i k 0
    ~ < k n {
        : TomlValue t ( vec_at [TomlValue] ts k )
        ?? ( __cf_check t ( __cf_spec_upstream ) `upstream` ) { T _ → {} F m → { ^ @ !( Vec Upstream ) String { F m } } }
        : String name ( __cf_str t `name` `` )
        ? == ( string_len name ) 0 { ^ @ !( Vec Upstream ) String { F ( string_from `an upstream needs a name` ) } } {}
        // the name is the Host a request without one is sent with
        ? ! ( __cf_host_name name ) {
            : String msg ( string_from `an upstream name is letters, digits, '-', '.', '_' and '~': ` )
            ( string_append msg name )
            ^ @ !( Vec Upstream ) String { F msg }
        } {}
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

@ __cf_cache_index ( Vec CacheZone ) zs s name → i {
    : i n ( vec_len [CacheZone] zs )
    : ~ i k 0
    ~ < k n {
        ? ( cf_eq ( string_data . ( vec_at [CacheZone] zs k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// The [[cache]] zones: a name each, once.
// A directory as compared: without its trailing slashes.
@ __cf_dir_key String p → String {
    : ~ i n ( string_len p )
    ~ & > n 1 == ( string_get p - n 1 ) 47 { = n - n 1 }
    ^ ( string_substr p 0 n )
}

@ __cf_caches TomlValue root → !( Vec CacheZone ) String {
    : ( Vec CacheZone ) zs ( vec_new [CacheZone] )
    : ( Vec TomlValue ) ts ( __cf_tables root `cache` )
    : i n ( vec_len [TomlValue] ts )
    : ~ i k 0
    ~ < k n {
        : TomlValue t ( vec_at [TomlValue] ts k )
        ?? ( __cf_check t ( __cf_spec_cache ) `cache` ) { T _ → {} F m → { ^ @ !( Vec CacheZone ) String { F m } } }
        : String name ( __cf_str t `name` `` )
        ? == ( string_len name ) 0 { ^ @ !( Vec CacheZone ) String { F ( string_from `a [[cache]] zone needs a name` ) } } {}
        ? >= ( __cf_cache_index zs ( string_data name ) ) 0 {
            : String msg ( string_from `two [[cache]] zones are named ` )
            ( string_append msg name )
            ^ @ !( Vec CacheZone ) String { F msg }
        } {}
        // two zones on one directory would read each other's files back
        // at start — a response of one answering the other's requests
        : String zpath ( __cf_str t `path` `` )
        ? > ( string_len zpath ) 0 {
            : String zp ( __cf_dir_key zpath )
            : ~ i q 0
            ~ < q ( vec_len [CacheZone] zs ) {
                : String other . ( vec_at [CacheZone] zs q ) path
                ? & > ( string_len other ) 0 ( string_eq ( __cf_dir_key other ) zp ) {
                    : String msg ( string_from `two [[cache]] zones share the directory ` )
                    ( string_append msg zpath )
                    ^ @ !( Vec CacheZone ) String { F msg }
                } {}
                = q + q 1
            }
        } {}
        : i hm ( __cf_int t `heuristic_max_s` 86400 )
        ? < hm 0 { ^ @ !( Vec CacheZone ) String { F ( string_from `heuristic_max_s is 0 or more` ) } } {}
        ( vec_push [CacheZone] zs @ CacheZone {
            name ( __cf_int t `max_mem` 67108864 ) ( __cf_int t `max_entries` 65536 ) ( __cf_int t `max_object` 8388608 )
            hm ( __cf_int t `lock_timeout_ms` 5000 ) ( __cf_str t `path` `` ) ( __cf_int t `max_disk` 1073741824 )
            ( __cf_bool t `ignore_cache_control` F ) ( __cf_int t `default_ttl_s` 600 ) ( __cf_int t `min_uses` 1 )
        } )
        = k + k 1
    }
    ^ @ !( Vec CacheZone ) String { T zs }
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

// A tls_acme server's files: "<state>/<first server_name>" (the caller
// adds .crt and .key). Err: what keeps it from ACME — no [acme], a
// certificate of its own, no name, or a name http-01 cannot prove.
@ __cf_acme_server String dir String state ( Vec String ) names String cert String key → !String String {
    ? == ( string_len dir ) 0 { ^ @ !String String { F ( string_from `tls_acme needs an [acme] table` ) } } {}
    ? | > ( string_len cert ) 0 > ( string_len key ) 0 { ^ @ !String String { F ( string_from `tls_acme and tls_cert / tls_key: one or the other` ) } } {}
    : i n ( vec_len [String] names )
    ? == n 0 { ^ @ !String String { F ( string_from `tls_acme needs a server_name` ) } } {}
    : ~ i k 0
    ~ < k n {
        : String nm ( vec_at [String] names k )
        ? | ( string_starts_with nm `*` ) ! ( __cf_host_name nm ) {
            : String m ( string_from `tls_acme: a CA proves each name over http-01, not this one: ` )
            ( string_append m nm )
            ^ @ !String String { F m }
        } {}
        = k + k 1
    }
    : String base ( string_clone state )
    ? ! ( string_ends_with base `/` ) { ( string_push_str base `/` ) } {}
    ( string_append base ( vec_at [String] names 0 ) )
    ^ @ !String String { T base }
}

// `a` and `b` hold the same names, in any order and however often each
// is repeated: each one's names are all the other's.
@ __cf_same_names ( Vec String ) a ( Vec String ) b → b {
    ^ & ( __cf_names_in a b ) ( __cf_names_in b a )
}

// Every name of `a` is one of `b`'s.
@ __cf_names_in ( Vec String ) a ( Vec String ) b → b {
    : i na ( vec_len [String] a )
    : i nb ( vec_len [String] b )
    : ~ i k 0
    ~ < k na {
        : ~ b found F
        : ~ i j 0
        ~ & ! found < j nb {
            = found ( string_eq ( vec_at [String] a k ) ( vec_at [String] b j ) )
            = j + j 1
        }
        ? ! found { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __cf_metrics_location → Location {
    ^ @ Location { T F F ( string_from `/metrics` ) ( act_metrics ) -1 -1 ( string_new ) ( string_new ) 0 ( string_new ) ( string_new ) }
}

@ __cf_scraped ( Vec VServer ) servers → b {
    ~ vs servers {
        : ( Vec Location ) locs . vs locs
        ~ loc locs { ? == . loc action ( act_metrics ) { ^ T } {} }
    }
    ^ F
}

@ config_parse s text → !Config String {
    : TomlValue root ?? ( toml_parse text ) {
        T v → v
        F e → { ^ ( __cf_err `configuration is not valid TOML: ` ( toml_err_name e ) ) }
    }
    ?? ( __cf_check root ( __cf_spec_root ) `the configuration` ) { T _ → {} F m → { ^ @ !Config String { F m } } }
    : TomlValue g ?? ( toml_get root `global` ) { T v → v F _ → @ TomlValue { TTable ( vec_new [TomlEntry] ) } }
    ?? ( __cf_check g ( __cf_spec_global ) `global` ) { T _ → {} F m → { ^ @ !Config String { F m } } }
    ? < ( __cf_int g `max_head_bytes` 16384 ) 256 { ^ ( __cf_err `max_head_bytes is 256 or more` `` ) } {}
    // (a deadline the runtime adds to its clock: thirty days is past any
    // tunnel's use and far from overflowing)
    ? > ( __cf_int g `websocket_idle_timeout_ms` 3600000 ) 2592000000 { ^ ( __cf_err `websocket_idle_timeout_ms is at most 2592000000 (30 days)` `` ) } {}
    : TomlValue am ?? ( toml_get root `acme` ) { T v → v F _ → @ TomlValue { TTable ( vec_new [TomlEntry] ) } }
    ?? ( __cf_check am ( __cf_spec_acme ) `acme` ) { T _ → {} F m → { ^ @ !Config String { F m } } }
    : String acme_dir ( __cf_str am `directory` `` )
    : String acme_state ( __cf_str am `state` `` )
    ? & ( __cf_has root `acme` ) | == ( string_len acme_dir ) 0 == ( string_len acme_state ) 0 {
        ^ ( __cf_err `[acme] needs directory (the CA's URL) and state (where its files are kept)` `` )
    } {}
    : ~ b any_acme F
    : ~ b any_plain F
    : ( Vec Upstream ) ups ?? ( __cf_upstreams root ) { T u → u F m → { ^ @ !Config String { F m } } }
    : ( Vec CacheZone ) caches ?? ( __cf_caches root ) { T z → z F m → { ^ @ !Config String { F m } } }
    : ( Vec VServer ) servers ( vec_new [VServer] )
    : ( Vec Listen ) listens ( vec_new [Listen] )
    : ( Vec TomlValue ) ts ( __cf_tables root `server` )
    : i n ( vec_len [TomlValue] ts )
    ? == n 0 { ^ ( __cf_err `no [[server]] in the configuration` `` ) } {}
    : ~ i k 0
    ~ < k n {
        : TomlValue t ( vec_at [TomlValue] ts k )
        ?? ( __cf_check t ( __cf_spec_server ) `server` ) { T _ → {} F m → { ^ @ !Config String { F m } } }
        : ( Vec Location ) locs ( vec_new [Location] )
        ?? ( toml_get t `location` ) {
            T lv → {
                ?? lv {
                    TArr items → {
                        : i m ( vec_len [TomlValue] items )
                        : ~ i j 0
                        ~ < j m {
                            ?? ( __cf_location ( vec_at [TomlValue] items j ) ups caches ) {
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
        ~ < j gn {
            : String nm ( __cf_canon_name ( vec_at [String] given j ) )
            ? ! ( __cf_labels_ok nm ) {
                : String m ( string_from `server_name has an empty label: ` )
                ( string_append m ( vec_at [String] given j ) )
                ^ @ !Config String { F m }
            } {}
            ( vec_push [String] names nm )
            = j + j 1
        }
        : b acme ( __cf_bool t `tls_acme` F )
        : ~ String cert ( __cf_str t `tls_cert` `` )
        : ~ String key ( __cf_str t `tls_key` `` )
        ? acme {
            ?? ( __cf_acme_server acme_dir acme_state names cert key ) {
                T base → {
                    = cert ( string_clone base )
                    ( string_push_str cert `.crt` )
                    = key base
                    ( string_push_str key `.key` )
                }
                F m → { ^ @ !Config String { F m } }
            }
            = any_acme T
        } {}
        : b tls > ( string_len cert ) 0
        // a certificate and its key, both or neither: half of one would
        // otherwise make an HTTPS address a plain one
        ? != tls > ( string_len key ) 0 { ^ ( __cf_err `tls_cert and tls_key go together` `` ) } {}
        : String pq_cert ( __cf_str t `tls_pq_cert` `` )
        : String pq_key ( __cf_str t `tls_pq_key` `` )
        : b pq > ( string_len pq_cert ) 0
        ? != pq > ( string_len pq_key ) 0 { ^ ( __cf_err `tls_pq_cert and tls_pq_key go together` `` ) } {}
        ? & pq ! tls { ^ ( __cf_err `tls_pq_cert needs a classical tls_cert beside it` `` ) } {}
        = any_plain | any_plain ! tls
        : i sidx ( vec_len [VServer] servers )
        ( vec_push [VServer] servers @ VServer {
            names ( __cf_order_locs locs ) cert key pq_cert pq_key acme
        } )
        : ( Vec String ) addrs ( __cf_strs t `listen` )
        ? == ( vec_len [String] addrs ) 0 {
            ? ( __cf_has t `listen` ) { ^ ( __cf_err `listen names no address` `` ) } {}
            ( vec_push [String] addrs ( string_from ? tls `0.0.0.0:443` `0.0.0.0:80` ) )
        } {}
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
    // the metrics' own address: a server with one location
    ? ( __cf_has g `metrics` ) {
        : String addr ( __cf_str g `metrics` `` )
        : HostPort hp ( cf_split_hostport ( string_data addr ) )
        ? | < . hp port 1 == ( string_len . hp host ) 0 { ^ ( __cf_err `metrics needs host:port: ` ( string_data addr ) ) } {}
        ? >= ( __cf_listen_index listens . hp host . hp port ) 0 { ^ ( __cf_err `metrics has an address of its own, not one a server listens on: ` ( string_data addr ) ) } {}
        : ( Vec Location ) locs ( vec_new [Location] )
        ( vec_push [Location] locs ( __cf_metrics_location ) )
        : ( Vec i ) sv ( vec_new [i] )
        ( vec_push [i] sv ( vec_len [VServer] servers ) )
        ( vec_push [VServer] servers @ VServer { ( vec_new [String] ) locs ( string_new ) ( string_new ) ( string_new ) ( string_new ) F } )
        ( vec_push [Listen] listens @ Listen { ( string_clone . hp host ) . hp port F sv } )
    } {}
    : TomlValue tm ?? ( toml_get root `telemetry` ) { T v → v F _ → @ TomlValue { TTable ( vec_new [TomlEntry] ) } }
    ?? ( __cf_check tm ( __cf_spec_telemetry ) `telemetry` ) { T _ → {} F m → { ^ @ !Config String { F m } } }
    // tls_acme servers whose first names match share their files: only
    // with the same names, or one would show the other's certificate,
    // which does not name all of its own
    : i nsv ( vec_len [VServer] servers )
    : ~ i sa 0
    ~ < sa nsv {
        : VServer va ( vec_at [VServer] servers sa )
        : ~ i sb + sa 1
        ~ & . va acme < sb nsv {
            : VServer vb ( vec_at [VServer] servers sb )
            ? & & . vb acme ( string_eq . va tls_cert . vb tls_cert ) ! ( __cf_same_names . va names . vb names ) {
                : String m ( string_from `tls_acme servers named first ` )
                ( string_append m ( vec_at [String] . va names 0 ) )
                ( string_push_str m ` share one certificate, so they need the same server_names` )
                ^ @ !Config String { F m }
            } {}
            = sb + sb 1
        }
        = sa + sa 1
    }
    // the CA asks for its http-01 answer over plain HTTP (port 80)
    ? & any_acme ! any_plain { ^ ( __cf_err `tls_acme needs a plain address (port 80) for the CA's http-01 challenge` `` ) } {}
    ^ @ !Config String { T @ Config {
            ( __cf_str g `access_log` `-` )
            ( __cf_int g `client_idle_timeout_ms` 60000 )
            ( __cf_int g `client_header_timeout_ms` 30000 )
            ( __cf_int g `max_head_bytes` 16384 )
            ( __cf_int g `max_body_bytes` 0 )
            ( __cf_int g `max_ranges` 64 )
            ( __cf_bool g `http2` T )
            ( __cf_bool g `http3` T )
            ( __cf_int g `websocket_idle_timeout_ms` 3600000 )
            ( __cf_bool g `strict_sni` F )
            acme_dir ( __cf_str am `email` `` ) acme_state any_acme
            ups caches servers listens
            ( arc_new [Telemetry] @ Telemetry {
                ( __cf_has root `telemetry` ) ( __cf_str tm `service` `nproxy` ) ( __cf_bool tm `traces` T ) ( __cf_bool tm `metrics` T ) ( __cf_bool tm `trust_callers` F ) ( __cf_scraped servers )
            } )
        } }
}

// The file, its ${NAME} references filled from the environment first
// (stdlib/ext/toml_env.nu: ${NAME}, ${NAME:-default}, $${ for a literal;
// an unset variable with no default is an error, and a value cannot
// change the shape of the document).
@ config_load s path → !Config String {
    ?? ( read_file path ) {
        T text → {
            : ( @ ?String String ) look \ String name → ?String { ^ ( env_get ( string_data name ) ) }
            ?? ( toml_expand_env ( string_data text ) look ) {
                T doc → { ^ ( config_parse ( string_data doc ) ) }
                F m → { ^ @ !Config String { F m } }
            }
        }
        F _ → { ^ ( __cf_err `cannot read the configuration file: ` path ) }
    }
}
