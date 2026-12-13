// tests/config_test.nu — configuration parsing and upstream picking.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `../src/config.nu`
$ `../src/upstream.nu`

: ~ i g_n 0

@ check b cond s what → v {
    = g_n + g_n 1
    ? cond { ( nurl_print `ok ` ) ( nurl_println what ) } {
        ( nurl_print `FAIL ` ) ( nurl_println what )
        ( nurl_exit 1 )
    }
}

@ cfg_text → s {
    ^ `[global]
access_log = "off"
max_head_bytes = 8192

[[upstream]]
name = "app"
servers = ["127.0.0.1:8081", "[::1]:8082", "localhost:8083"]
balance = "least_conn"
keepalive = 8
keepalive_timeout_ms = 2500

[[server]]
listen = ["127.0.0.1:8080", ":9090"]
server_name = ["Example.COM", "*.example.com"]
location = [
  { path = "/", proxy_pass = "app" },
  { path = "/static/", root = "/srv/www/" },
  { exact = "/health", return = 200, body = "ok" },
  { path = "/static/img/", return = 301, location = "https://x/" },
]

[[server]]
listen = ["127.0.0.1:8080"]
server_name = "Other.ORG."
location = [ { path = "/", return = 404 } ]
`
}

@ err_of s text → String {
    ?? ( config_parse text ) {
        T _ → { ^ ( string_from `` ) }
        F m → { ^ m }
    }
}

// Server 0 or 1 (not none: -1).
@ one_of_first_two i k → b { ^ & >= k 0 < k 2 }

// `text`'s error starts with `want`.
@ refused s text s want → b {
    : String m ( err_of text )
    ? ! ( string_starts_with m want ) { ( nurl_eprint `  got: ` ) ( nurl_eprintln ( string_data m ) ) } {}
    ^ ( string_starts_with m want )
}

@ main → i {
    ?? ( config_parse ( cfg_text ) ) {
        F m → { ( nurl_println ( string_data m ) ) ( check F `config parses` ) }
        T c → {
            ( check ( cf_eq ( string_data . c access_log ) `off` ) `access_log` )
            ( check == . c max_head 8192 `max_head_bytes` )
            ( check == . c max_ranges 64 `max_ranges by default` )
            ( check . c http2 `http2 by default` )
            ( check . c http3 `http3 by default` )
            ( check == ( vec_len [Upstream] . c upstreams ) 1 `one upstream` )
            : Upstream up ( vec_at [Upstream] . c upstreams 0 )
            ( check . up least_conn `least_conn` )
            ( check == . up keepalive 8 `keepalive` )
            ( check == . up keepalive_ms 2500 `keepalive_timeout_ms` )
            : UpServer s1 ( vec_at [UpServer] . up servers 1 )
            ( check ( cf_eq ( string_data . s1 host ) `::1` ) `v6 host` )
            ( check == . s1 port 8082 `v6 port` )
            ( check == ( vec_len [VServer] . c servers ) 2 `two servers` )
            ( check == ( vec_len [Listen] . c listens ) 2 `two listen addresses` )
            : Listen l0 ( vec_at [Listen] . c listens 0 )
            ( check == ( vec_len [i] . l0 servers ) 2 `shared address has both servers` )
            : Listen l1 ( vec_at [Listen] . c listens 1 )
            ( check ( cf_eq ( string_data . l1 host ) `0.0.0.0` ) `:9090 binds all` )
            : VServer v0 ( vec_at [VServer] . c servers 0 )
            ( check ( cf_eq ( string_data ( vec_at [String] . v0 names 0 ) ) `example.com` ) `names lower-cased` )
            : VServer v1 ( vec_at [VServer] . c servers 1 )
            ( check ( cf_eq ( string_data ( vec_at [String] . v1 names 0 ) ) `other.org` ) `an absolute name's dot dropped` )
            : Location f0 ( vec_at [Location] . v0 locs 0 )
            ( check & . f0 exact ( cf_eq ( string_data . f0 path ) `/health` ) `exact first` )
            : Location f1 ( vec_at [Location] . v0 locs 1 )
            ( check ( cf_eq ( string_data . f1 path ) `/static/img/` ) `longest prefix next` )
            : Location f2 ( vec_at [Location] . v0 locs 2 )
            ( check ( cf_eq ( string_data . f2 root ) `/srv/www` ) `root trailing slash dropped` )
            : Location f3 ( vec_at [Location] . v0 locs 3 )
            ( check == . f3 action ( act_proxy ) `catch-all proxies` )

            : UpRt rt ( up_rt_new up )
            ( up_begin rt 0 )
            ( up_begin rt 1 )
            ( check == ( up_pick rt up 0 1000 ) 2 `least_conn picks the idle one` )
            ( check ( one_of_first_two ( up_pick rt up 4 1000 ) ) `tried server skipped` )
            ( up_failed rt up 2 1000 )
            ( check ( one_of_first_two ( up_pick rt up 0 1000 ) ) `failed server rests` )
            ( check == ( up_pick rt up 3 1000 ) 2 `all others tried: the resting one` )
            ( check == ( up_pick rt up 0 20000 ) 2 `rest ends` )
        }
    }
    ( check ( string_starts_with ( err_of `[[server]]
location = [ { path = "/", proxy_pass = "nope" } ]` ) `proxy_pass names no upstream` ) `unknown upstream refused` )
    ( check ( string_starts_with ( err_of `[[server]]
server_name = "b.test.."
location = [ { path = "/", return = 200 } ]` ) `server_name has an empty label` ) `a name with two trailing dots refused` )
    ( check ( string_starts_with ( err_of `[[server]]
server_name = "a..test"
location = [ { path = "/", return = 200 } ]` ) `server_name has an empty label` ) `a name with an empty label refused` )
    ( check ( string_starts_with ( err_of `[[server]]
location = [ { path = "x", return = 200 } ]` ) `a location path must start` ) `relative path refused` )
    ( check ( string_starts_with ( err_of `[[upstream]]
name = "a"
servers = ["nohost"]
[[server]]
location = [ { path = "/", return = 200 } ]` ) `upstream server needs host:port` ) `server without port refused` )
    ( check ( refused `[[server]]
location = [ { path = "/", return = 103 } ]` `return needs a final status code` ) `interim status refused` )
    ( check ( refused `[[server]]
lsten = "80"
location = [ { path = "/", return = 200 } ]` `unknown key in server: lsten` ) `unknown key refused` )
    ( check ( refused `[[server]]
listen = 8080
location = [ { path = "/", return = 200 } ]` `server.listen must be a string or a list of strings` ) `listen as a number refused` )
    ( check ( refused `[[server]]
listen = []
location = [ { path = "/", return = 200 } ]` `listen names no address` ) `empty listen refused` )
    ( check ( refused `[[server]]
listen = "99999999999999999999999"
location = [ { path = "/", return = 200 } ]` `listen needs a port` ) `bare port past 65535 refused` )
    ( check ( refused `[[server]]
tls_key = "k.pem"
location = [ { path = "/", return = 200 } ]` `tls_cert and tls_key go together` ) `key without certificate refused` )
    ( check ( refused `[[server]]
tls_pq_cert = "c.pem"
tls_pq_key = "k.pem"
location = [ { path = "/", return = 200 } ]` `tls_pq_cert needs a classical` ) `ML-DSA alone refused` )
    ( check ( refused `[[server]]
location = [ { path = "/", root = "" } ]` `root and alias name a directory` ) `empty root refused` )
    ( check ( refused `[[server]]
location = [ { path = "/", root = "/srv", return = 200 } ]` `a location has one of` ) `two actions refused` )
    ( check ( refused `[[upstream]]
name = "a"
servers = ["h:1"]
keepalive = -2
[[server]]
location = [ { path = "/", proxy_pass = "a" } ]` `upstream.keepalive must be a whole number (0 or more)` ) `negative keepalive refused` )
    // two certificates on one TLS address: the client's name (SNI) picks
    ?? ( config_parse `[global]
strict_sni = true
[[server]]
listen = "127.0.0.1:443"
server_name = "a.test"
tls_cert = "a.pem"
tls_key = "a.key"
location = [ { path = "/", return = 200 } ]
[[server]]
listen = "127.0.0.1:443"
server_name = "b.test"
tls_cert = "b.pem"
tls_key = "b.key"
location = [ { path = "/", return = 200 } ]` ) {
        T c2 → {
            ( check == ( vec_len [Listen] . c2 listens ) 1 `two certificates share one TLS address` )
            ( check == ( vec_len [i] . ( vec_at [Listen] . c2 listens 0 ) servers ) 2 `both servers on it` )
            ( check . c2 strict_sni `strict_sni read` )
        }
        F m → { ( nurl_eprintln ( string_data m ) ) ( check F `two certificates share one TLS address` ) }
    }
    ( check ( refused `[[upstream]]
name = "app group"
servers = ["h:1"]
[[server]]
location = [ { path = "/", proxy_pass = "app group" } ]` `an upstream name is` ) `upstream name with a space refused` )
    ( check ( refused `[[server]]
tls_cert = "c.pem"
location = [ { path = "/", return = 200 } ]` `tls_cert and tls_key go together` ) `certificate without key refused` )
    ( check ( refused `[[server]]
tls_cert = "c.pem"
tls_key = "k.pem"
tls_pq_cert = "p.pem"
location = [ { path = "/", return = 200 } ]` `tls_pq_cert and tls_pq_key go together` ) `ML-DSA certificate without key refused` )
    ( check ( refused `[global]
max_head_bytes = 10
[[server]]
location = [ { path = "/", return = 200 } ]` `max_head_bytes is 256 or more` ) `tiny head limit refused` )
    ( check ( refused `[global]
max_ranges = -1
[[server]]
location = [ { path = "/", return = 200 } ]` `global.max_ranges must be a whole number` ) `negative max_ranges refused` )
    ( check ( refused `[global]
http2 = 1
[[server]]
location = [ { path = "/", return = 200 } ]` `global.http2 must be true or false` ) `http2 must be a boolean` )
    // response cache zones
    : s ctext `[[upstream]]
name = "app"
servers = ["127.0.0.1:1"]
[[cache]]
name = "main"
max_mem = 1000000
[[cache]]
name = "small"
max_object = 10
heuristic_max_s = 60
[[server]]
location = [ { path = "/a/", proxy_pass = "app", cache = "small" }, { path = "/", proxy_pass = "app" } ]`
    ?? ( config_parse ctext ) {
        T c → {
            ( check == ( vec_len [CacheZone] . c caches ) 2 `two cache zones` )
            : CacheZone z0 ( vec_at [CacheZone] . c caches 0 )
            : CacheZone z1 ( vec_at [CacheZone] . c caches 1 )
            ( check == . z0 max_mem 1000000 `max_mem read` )
            ( check == . z0 max_object 8388608 `max_object default` )
            ( check == . z0 lock_ms 5000 `lock_timeout_ms default` )
            ( check & == . z1 max_object 10 == . z1 heur_max 60 `max_object and heuristic_max_s read` )
            : VServer v ( vec_at [VServer] . c servers 0 )
            : ~ i with -9
            : ~ i without -9
            : i nl ( vec_len [Location] . v locs )
            : ~ i k 0
            ~ < k nl {
                : Location l ( vec_at [Location] . v locs k )
                ? != 0 ( nurl_str_eq ( string_data . l path ) `/a/` ) { = with . l cache } { = without . l cache }
                = k + k 1
            }
            ( check == with 1 `a location names its zone` )
            ( check == without -1 `a location without one has none` )
        }
        F m → { ( nurl_eprintln ( string_data m ) ) ( check F `cache config parses` ) }
    }
    ( check ( refused `[[upstream]]
name = "app"
servers = ["127.0.0.1:1"]
[[server]]
location = [ { path = "/", proxy_pass = "app", cache = "none" } ]` `cache names no [[cache]] zone` ) `an unknown zone refused` )
    ( check ( refused `[[cache]]
name = "z"
[[server]]
location = [ { path = "/", return = 200, cache = "z" } ]` `cache is for a proxy_pass location` ) `cache on a non-proxy location refused` )
    ( check ( refused `[[cache]]
name = "z"
[[cache]]
name = "z"
[[server]]
location = [ { path = "/", return = 200 } ]` `two [[cache]] zones are named` ) `duplicate zone names refused` )
    ( check ( refused `[[cache]]
max_mem = 5
[[server]]
location = [ { path = "/", return = 200 } ]` `a [[cache]] zone needs a name` ) `a nameless zone refused` )
    : String acme_hdr ( string_from `[acme]
directory = "https://ca.test/dir"
state = "/var/lib/np"
[[server]]
listen = "127.0.0.1:80"
location = [ { path = "/", return = 200 } ]
` )
    : String same ( string_clone acme_hdr )
    ( string_push_str same `[[server]]
listen = "127.0.0.1:443"
server_name = ["a.test", "b.test"]
tls_acme = true
location = [ { path = "/", return = 200 } ]
[[server]]
listen = "127.0.0.1:8443"
server_name = ["B.test", "a.test"]
tls_acme = true
location = [ { path = "/", return = 200 } ]` )
    ?? ( config_parse ( string_data same ) ) {
        T c → {
            : VServer va ( vec_at [VServer] . c servers 1 )
            ( check ( cf_eq ( string_data . va tls_cert ) `/var/lib/np/a.test.crt` ) `a tls_acme pair in the state directory` )
            ( check ( cf_eq ( string_data . va tls_key ) `/var/lib/np/a.test.key` ) `…its key beside it` )
        }
        F m → { ( nurl_println ( string_data m ) ) ( check F `tls_acme servers with the same names share a pair` ) }
    }
    : String differ ( string_clone acme_hdr )
    ( string_push_str differ `[[server]]
listen = "127.0.0.1:443"
server_name = ["a.test", "b.test"]
tls_acme = true
location = [ { path = "/", return = 200 } ]
[[server]]
listen = "127.0.0.1:8443"
server_name = ["a.test", "c.test"]
tls_acme = true
location = [ { path = "/", return = 200 } ]` )
    ( check ( refused ( string_data differ ) `tls_acme servers named first a.test share one certificate` ) `tls_acme servers sharing a pair with other names refused` )
    : String dup ( string_clone acme_hdr )
    ( string_push_str dup `[[server]]
listen = "127.0.0.1:443"
server_name = ["a.test", "b.test", "b.test"]
tls_acme = true
location = [ { path = "/", return = 200 } ]
[[server]]
listen = "127.0.0.1:8443"
server_name = ["a.test", "b.test", "c.test"]
tls_acme = true
location = [ { path = "/", return = 200 } ]` )
    ( check ( refused ( string_data dup ) `tls_acme servers named first a.test share one certificate` ) `…a repeated name does not stand in for another` )
    ( nurl_print `all ` )
    ( nurl_print ( nurl_str_int g_n ) )
    ( nurl_println ` checks passed` )
    ^ 0
}
