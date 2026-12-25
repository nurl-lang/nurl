// service.nu — an HTTP service between two others, for the tests of traces
// that cross them.
//
//   service PORT [flags]
//
//   GET /hello           answers by itself
//   GET /items/:id       through the router; 404 for item 0
//   GET /relay?URL       GET URL with the http-client package, and says what came
//   GET /stdlib?URL      the same with the standard library's client
//   GET /keep?URL        …with one client, kept from request to request
//   GET /fan?URL         three calls at once, from fibers
//   GET /baggage?URL     says what baggage came, and GETs URL with one member
//                        more, from a fiber
//   GET /panic           falls over
//   GET /fail            answers 503
//
// Flags: `untrusted`: no caller's trace goes on here. `headers`: x-tenant,
// cookie and x-answer are recorded. `tls`: HTTPS and HTTP/3, by server.pem and
// server.key of the working directory.

$ `deps/http/src/http.nu`
$ `deps/http-client/src/http_client.nu`
$ `deps/otel/src/otel.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http_router.nu`
$ `stdlib/ext/http_server.nu`
$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/baggage.nu`

@ relay HttpRequest req → HttpResponse { ^ ( relay_with ( http_client_new ) req ) }

@ relay_with HttpClient c HttpRequest req → HttpResponse {
    ^ ?? ( http_client_get c ( string_data . req query ) ) {
        T r → ( response_text . r status ( string_data ( http_client_body_str r ) ) )
        F e → ( response_text 502 ( http_client_err_name e ) )
    }
}

@ with_stdlib HttpRequest req → HttpResponse {
    ^ ?? ( http_get ( string_data . req query ) ) {
        T r → ( response_text ( http_status r ) ( http_body_str r ) )
        F e → ( response_text 502 ( http_err_name e ) )
    }
}

@ one_call String url → Fiber {
    ^ ( spawn_joinable \ → v {
        : TraceSpan _s ( trace_span `one of three` )
        ?? ( http_get ( string_data url ) ) { T _ → {} F _ → {} }
    } )
}

@ fan HttpRequest req → HttpResponse {
    : ( Vec Fiber ) calls ( vec_new [Fiber] )
    : ~ i k 0
    ~ < k 3 {
        ( vec_push [Fiber] calls ( one_call ( string_clone . req query ) ) )
        = k + k 1
    }
    ~ > ( vec_len [Fiber] calls ) 0 { ?? ( vec_pop [Fiber] calls ) { T f → { ( fiber_join f ) } F → {} } }
    ^ ( response_text 200 `three calls` )
}

@ with_baggage HttpRequest req → HttpResponse {
    : String came ( string_new )
    ( baggage_each ( baggage_current ) \ s key s value s meta → v {
        ( string_push_str came key ) ( string_push_char came 61 ) ( string_push_str came value ) ( string_push_char came 10 )
    } )
    ? > ( string_len . req query ) 0 {
        : BaggageScope _b ( baggage_enter ( baggage_set ( baggage_current ) `nurl` `was, here` ) )
        : String url ( string_clone . req query )
        ( fiber_join ( spawn_joinable \ → v { ?? ( http_get ( string_data url ) ) { T _ → {} F _ → {} } } ) )
        ?? ( http_client_get ( http_client_new ) ( string_data . req query ) ) { T _ → {} F _ → {} }
    } {}
    ^ ( response_text 200 ( string_data came ) )
}

@ routes HttpClient kept → Router {
    : Router r ( router_new )
    ( router_get r `/hello` \ HttpRequest req Params p → HttpResponse { ^ ( response_text 200 `hello` ) } )
    ( router_get r `/items/:id` \ HttpRequest req Params p → HttpResponse {
        : TraceSpan s ( trace_span `find item` )
        : String id ?? ( params_get p `id` ) { T v → v F → ( string_new ) }
        ( trace_text s `item.id` ( string_bytes id ) )
        : HttpResponse resp ? ( string_starts_with id `0` ) ( response_text 404 `no such item` ) ( response_text 200 ( string_data id ) )
        ( response_set_header resp `X-Answer` `42` )
        ^ resp
    } )
    ( router_get r `/relay` \ HttpRequest req Params p → HttpResponse { ^ ( relay req ) } )
    ( router_get r `/keep` \ HttpRequest req Params p → HttpResponse { ^ ( relay_with kept req ) } )
    ( router_get r `/stdlib` \ HttpRequest req Params p → HttpResponse { ^ ( with_stdlib req ) } )
    ( router_get r `/baggage` \ HttpRequest req Params p → HttpResponse { ^ ( with_baggage req ) } )
    ( router_get r `/fan` \ HttpRequest req Params p → HttpResponse { ^ ( fan req ) } )
    ( router_get r `/panic` \ HttpRequest req Params p → HttpResponse { ( panic `the handler fell over` ) ^ ( response_text 200 `never` ) } )
    ( router_get r `/fail` \ HttpRequest req Params p → HttpResponse { ^ ( response_text 503 `not now` ) } )
    ^ r
}

@ main → i {
    : Otel _otel ( otel_start `nurl service` )
    : i port ( nurl_str_to_int ( string_data ( env_arg 1 ) ) )
    : String flags ( env_arg 2 )
    : ~ HttpTelemetry t ( http_telemetry )
    ? ( string_contains flags `untrusted` ) { = . t trust_callers F } {}
    ? ( string_contains flags `headers` ) {
        ( vec_push [String] . t request_headers ( string_from `x-tenant` ) )
        ( vec_push [String] . t request_headers ( string_from `cookie` ) )
        ( vec_push [String] . t response_headers ( string_from `x-answer` ) )
    } {}
    ( http_telemetry_set t )
    : HttpClient kept ( http_client_new )
    ? ( string_contains flags `tls` ) {
        : HttpApp app ( http_app_new )
        ( http_app_use_router app ( routes kept ) )
        ^ ( http_app_listen_tls app `127.0.0.1` port `server.pem` `server.key` )
    } {}
    ( runtime_init 0 )
    ^ ?? ( tcp_listen `127.0.0.1` port ) {
        T listener → {
            : Router r ( routes kept )
            : HttpServer server ( server_new listener \ HttpRequest req → HttpResponse { ^ ( router_handle r req ) } )
            ( nurl_eprintln `listening` )
            ?? ( server_run_async server ) { T _ → 0 F _ → 1 }
        }
        F e → { ( nurl_eprintln ( net_err_name e ) ) 1 }
    }
}
