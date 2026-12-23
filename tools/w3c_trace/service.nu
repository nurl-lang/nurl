// tools/w3c_trace/service.nu — the service W3C's Trace Context test suite
// drives (tools/w3c_trace_gate.sh). A POST's body is a JSON list of
// { "url", "arguments" }: each url is called in turn with its arguments as
// the body, under the trace the request came with, or a new one.
//
//   service <port>

$ `stdlib/core/string.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_server.nu`
$ `stdlib/ext/http_trace.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/trace.nu`

@ call Json step → v {
    : SpanContext span ( span_context_child ( trace_current ) )
    : String headers ( string_from `Content-Type: application/json\r\n` )
    ( string_append headers ( http_trace_headers span ) )
    ?? ( json_obj_get step `url` ) {
        T url → {
            : String body ?? ( json_obj_get step `arguments` ) { T a → ( json_stringify a ) F → ( string_from `[]` ) }
            ?? ( http_request_to `POST` ( json_str_data url ) ( string_data body ) ( string_data headers ) 5000 5000 ) {
                T _ → {}
                F _ → { ( nurl_eprintln `a call failed` ) }
            }
        }
        F → {}
    }
}

@ serve HttpRequest req → HttpResponse {
    : SpanContext caller ( http_trace_context . req headers )
    : TraceScope _t ( trace_enter ? ( span_context_valid caller ) caller ( span_context_root ) )
    ^ ?? ( json_parse_bytes . req body ) {
        T steps → {
            ( json_arr_each steps \ Json step → v { ( call step ) } )
            ( response_text 200 `ok` )
        }
        F _ → ( response_text 400 `a JSON list, please` )
    }
}

@ main → i {
    : i port ( nurl_str_to_int ( string_data ( env_arg 1 ) ) )
    ( runtime_init 0 )
    ^ ?? ( tcp_listen `127.0.0.1` port ) {
        T listener → {
            ( nurl_eprintln `listening` )
            : HttpServer server ( server_new listener \ HttpRequest req → HttpResponse { ^ ( serve req ) } )
            ?? ( server_run_async server ) { T _ → 0 F _ → 1 }
        }
        F e → { ( nurl_eprintln ( net_err_name e ) ) 1 }
    }
}
