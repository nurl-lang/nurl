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
server_name = "other.org"
location = [ { path = "/", return = 404 } ]
`
}

@ err_of s text → String {
    ?? ( config_parse text ) {
        T _ → { ^ ( string_from `` ) }
        F m → { ^ m }
    }
}

@ main → i {
    ?? ( config_parse ( cfg_text ) ) {
        F m → { ( nurl_println ( string_data m ) ) ( check F `config parses` ) }
        T c → {
            ( check ( cf_eq ( string_data . c access_log ) `off` ) `access_log` )
            ( check == . c max_head 8192 `max_head_bytes` )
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
            ( check < ( up_pick rt up 4 1000 ) 2 `tried server skipped` )
            ( up_failed rt up 2 1000 )
            ( check < ( up_pick rt up 0 1000 ) 2 `failed server rests` )
            ( check == ( up_pick rt up 3 1000 ) 2 `all others tried: the resting one` )
            ( check == ( up_pick rt up 0 20000 ) 2 `rest ends` )
        }
    }
    ( check ( string_starts_with ( err_of `[[server]]
location = [ { path = "/", proxy_pass = "nope" } ]` ) `proxy_pass names no upstream` ) `unknown upstream refused` )
    ( check ( string_starts_with ( err_of `[[server]]
location = [ { path = "x", return = 200 } ]` ) `a location path must start` ) `relative path refused` )
    ( check ( string_starts_with ( err_of `[[upstream]]
name = "a"
servers = ["nohost"]
[[server]]
location = [ { path = "/", return = 200 } ]` ) `upstream server needs host:port` ) `server without port refused` )
    ( nurl_print `all ` )
    ( nurl_print ( nurl_str_int g_n ) )
    ( nurl_println ` checks passed` )
    ^ 0
}
