// web.nu — an HTTP service on a table: a fiber for each connection, a pool of
// connections to the database.
//
//   DATABASE_URL=postgres://… PORT=8080 ./web
//   curl -d '{"customer":"Ada","total":"12.50"}' localhost:8080/orders
//   curl localhost:8080/orders/1

$ `stdlib/core/string.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http_full.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/pool.nu`
$ `src/pg.nu`

// What the caller is told of an error, and what the log is.
@ failed PgError e → HttpResponse {
    ? ( pg_err_is e `23505` ) { ^ ( response_error 409 `there is one already` ) } {}
    // A value the table does not take: SQLSTATE classes 22 and 23.
    : String code ( string_clone . ( pg_err_info e ) code )
    ? | ( string_starts_with code `22` ) ( string_starts_with code `23` ) { ^ ( response_error 400 `the table does not take that` ) } {}
    ( nurl_eprint ( string_data ( pg_err_text e ) ) )
    ( nurl_eprint `\n` )
    ^ ( response_error 503 `try again` )
}

@ order_json PgRow row → !Json PgError {
    : ?i id \ ( pg_get_i row 0 )
    : ?String customer \ ( pg_get_s row 1 )
    : ?String total \ ( pg_get_s row 2 )
    : Json o ( json_obj_new )
    : b _i ( json_obj_set o `id` ( json_int ?? id { T x → x F → 0 } ) )
    : b _c ( json_obj_set o `customer` ( json_str_lit ?? customer { T x → ( string_data x ) F → `` } ) )
    : b _t ( json_obj_set o `total` ( json_str_lit ?? total { T x → ( string_data x ) F → `` } ) )
    ^ @ !Json PgError { T o }
}

@ first_order ! PgResult PgError r i status → HttpResponse {
    ?? r {
        F e → { ^ ( failed e ) }
        T x → {
            ?? ( pg_first x ) {
                F → { ^ ( response_error 404 `no such order` ) }
                T row → { ^ ?? ( order_json row ) { T o → ( response_json status o ) F e → ( failed e ) } }
            }
        }
    }
}

@ show PgPool db Params p → HttpResponse {
    : String id ?? ( params_get p `id` ) { T x → x F _ → ( string_new ) }
    ^ ( first_order ( pg_query db `SELECT id, customer, total FROM orders WHERE id = $1` [PgVal | ( pg_str id )] ) 200 )
}

@ add PgPool db HttpRequest req → HttpResponse {
    : Json body ?? ( json_parse_bytes . req body ) { T x → x F _ → { ^ ( response_error 400 `not JSON` ) } }
    : String customer ?? ( json_obj_get body `customer` ) { T x → ( string_from ( json_as_str x ) ) F → ( string_new ) }
    : String total ?? ( json_obj_get body `total` ) { T x → ( string_from ( json_as_str x ) ) F → ( string_new ) }
    ^ ( first_order ( pg_query db `INSERT INTO orders (customer, total) VALUES ($1, $2) RETURNING id, customer, total` [PgVal | ( pg_str customer ) ( pg_str total )] ) 201 )
}

@ main → i {
    : String url ?? ( env_get `DATABASE_URL` ) { T v → v F → ( string_new ) }
    : ~ PgConfig cfg ?? ( pg_config ( string_data url ) ) {
        T c → c
        F e → { ( nurl_eprint ( string_data ( pg_err_text e ) ) ) ( nurl_eprint `\n` ) ^ 1 }
    }
    = . cfg query_ms 2000
    : PgPool db ( pg_pool cfg @ PoolCfg { 1 16 1000 60000 } )
    ?? ( pg_pool_fill db ) {
        T _ → {}
        F e → { ( nurl_eprint ( string_data ( pg_err_text e ) ) ) ( nurl_eprint `\n` ) ^ 1 }
    }

    : i port ?? ( env_get `PORT` ) { T v → ?? ( string_to_int v ) { T x → x F _ → 8080 } F → 8080 }
    : TcpListener l ?? ( tcp_listen `127.0.0.1` port ) { T x → x F _ → { ( nurl_eprint `the port is taken\n` ) ^ 1 } }
    : Router r ( router_new )
    ( router_get r `/orders/:id` \ HttpRequest req Params p → HttpResponse { ^ ( show db p ) } )
    ( router_post r `/orders` \ HttpRequest req Params p → HttpResponse { ^ ( add db req ) } )
    : HttpServer srv ( server_new l \ HttpRequest req → HttpResponse { ^ ( router_handle r req ) } )
    // SIGTERM or Ctrl+C: no new connections, and the requests under way finish.
    ( signal_install_shutdown l )
    ( runtime_init 0 )
    : !v NetErr ended ( server_run_async srv )
    ( runtime_shutdown )
    ^ ? & ?? ended { T _ → T F _ → F } ( pg_pool_drain db 5000 ) 0 1
}
