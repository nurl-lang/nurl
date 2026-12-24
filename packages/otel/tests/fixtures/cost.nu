// cost.nu — a server span with the ten attributes a request's has, over and
// over, for tests/test_cost.py to count its instructions and
// allocations.
//
//   cost <spans> none|off|unsampled|recorded
//
// `none`: the loop without the span. `recorded`: up to the queue's lock and
// the bytes OTLP sends, which are thrown away there. A hundred go before, and
// then it says that it is ready.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

@ make_out → ( Locked ( Vec u ) ) { ^ ( locked_new [( Vec u )] ( vec_new [u] ) ) }

: ( Locked ( Vec u ) ) g_out ( make_out )
: ~ i g_done 0

@ install i root → v {
    ( trace_install @ TraceSdk {
        root TRACE_SAMPLE_ALL TRACE_SAMPLE_NONE TRACE_SAMPLE_ALL TRACE_SAMPLE_NONE
        @ ?( @ TraceSampleAnswer TraceSampleAsk ) { F }
        ( trace_default_limits )
        @ ?( @ v TraceSpanRef SpanContext ) { F }
        \ inout TraceSpanData d → v {
            ( locked_update [( Vec u )] g_out \ inout ( Vec u ) out → v {
                ? > ( vec_len [u] out ) 100000 { ( vec_clear [u] out ) } {}
                ( _span_encode out _SCOPE_SPANS_SPANS d )
            } )
        }
    } )
}

@ request → v {
    : TraceSpan x ( trace_span_kind 0 `GET /api/users/:id` TRACE_SERVER )
    ? ( trace_recording x ) {
        ( trace_str x `http.request.method` `GET` )
        ( trace_str x `url.scheme` `http` )
        ( trace_str x `url.path` `/api/users/17` )
        ( trace_str x `server.address` `127.0.0.1` )
        ( trace_int x `server.port` 8080 )
        ( trace_str x `client.address` `127.0.0.1` )
        ( trace_str x `network.protocol.version` `1.1` )
        ( trace_str x `user_agent.original` `oha/1.8.0` )
        ( trace_str x `http.route` `/api/users/:id` )
        ( trace_int x `http.response.status_code` 200 )
    } {}
}

@ rounds i n b spans → v {
    : ~ i k 0
    ~ < k n {
        ? spans { ( request ) } {}
        = g_done + g_done 1
        = k + k 1
    }
}

@ main → i {
    : i n ( nurl_str_to_int ( string_data ( env_arg 1 ) ) )
    : String mode ( env_arg 2 )
    : b spans ! ( string_starts_with mode `none` )
    ? ( string_starts_with mode `recorded` ) { ( install TRACE_SAMPLE_ALL ) } {}
    ? ( string_starts_with mode `unsampled` ) { ( install TRACE_SAMPLE_NONE ) } {}
    ( rounds 100 spans )
    ( nurl_eprintln `ready` )
    ( rounds n spans )
    ^ 0
}
