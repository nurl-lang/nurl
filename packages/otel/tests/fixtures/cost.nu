// cost.nu — a server span with the ten attributes a request's has, or one
// measurement, or one log record with two attributes, over and over, for
// tests/test_cost.py to count its instructions and allocations.
//
//   cost <rounds> none|off|unsampled|recorded
//   cost <rounds> log|log-off
//   cost <rounds> count|count-with|count-bound|time|time-with|time-bound[-off]
//
// `none`: the loop with nothing in it. `recorded`: up to the queue's lock and
// the bytes OTLP sends, which are thrown away there; so is `log`. `count` adds to a
// counter and `time` records in a histogram: `with` two attributes, or
// `bound` to its series beforehand; `-off`: while nobody collects. A hundred
// go before, and then it says that it is ready.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/log_encode.nu`
$ `stdlib/std/log_record.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

@ make_out → ( Locked ( Vec u ) ) { ^ ( locked_new [( Vec u )] ( vec_new [u] ) ) }

: ( Locked ( Vec u ) ) g_out ( make_out )
: ~ i g_done 0

@ install i root → v {
    : ~ TraceSdk sdk ( trace_sdk \ inout TraceSpanData d → v {
        ( locked_update [( Vec u )] g_out \ inout ( Vec u ) out → v {
            ? > ( vec_len [u] out ) 100000 { ( vec_clear [u] out ) } {}
            ( _span_encode out _SCOPE_SPANS_SPANS d )
        } )
    } )
    = . sdk root root
    = . sdk remote_unsampled TRACE_SAMPLE_NONE
    = . sdk local_unsampled TRACE_SAMPLE_NONE
    ( trace_install sdk )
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

@ two_attributes → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a `http.request.method` `GET` )
    ( otel_attr_int a `http.response.status_code` 200 )
    ^ a
}

@ log_two → v {
    : ~ LogRecord r ( log_record LOG_INFO `the queue is half full` )
    ( otel_attr_str . r attrs `queue.name` `orders` )
    ( otel_attr_int . r attrs `queue.length` 512 )
    ( log_emit r )
}

@ install_logs → v {
    : i _sdk ( log_install \ LogRecord r → v {
        ( locked_update [( Vec u )] g_out \ inout ( Vec u ) out → v {
            ? > ( vec_len [u] out ) 100000 { ( vec_clear [u] out ) } {}
            ( _log_encode out 18 r ( trace_current ) 128 -1 )
        } )
    } )
}

@ measure Metric m MetricBound bound b time b with b by_bound → v {
    ? time {
        ? with { ( metric_record_with m 0.25 ( two_attributes ) ) } {
            ? by_bound { ( metric_bound_record bound 0.25 ) } { ( metric_record m 0.25 ) }
        }
    } {
        ? with { ( metric_add_with m 1 ( two_attributes ) ) } {
            ? by_bound { ( metric_bound_add bound 1 ) } { ( metric_add m 1 ) }
        }
    }
}

@ rounds i n String mode → v {
    : b time ( string_starts_with mode `time` )
    : b numbers | time ( string_starts_with mode `count` )
    : b logs ( string_starts_with mode `log` )
    : b spans & & ! numbers ! logs ! ( string_starts_with mode `none` )
    : Metric m ? time ( metric_histogram 0 `cost.time` `s` `` ) ( metric_counter 0 `cost.count` `1` `` )
    : MetricBound bound ( metric_bind m ( two_attributes ) )
    : b with ( string_contains mode `with` )
    : b by_bound ( string_contains mode `bound` )
    : ~ i k 0
    ~ < k n {
        ? spans { ( request ) } {}
        ? logs { ( log_two ) } {}
        ? numbers { ( measure m bound time with by_bound ) } {}
        = g_done + g_done 1
        = k + k 1
    }
}

@ main → i {
    : i n ( nurl_str_to_int ( string_data ( env_arg 1 ) ) )
    : String mode ( env_arg 2 )
    ? ( string_starts_with mode `recorded` ) { ( install TRACE_SAMPLE_ALL ) } {}
    ? ( string_starts_with mode `unsampled` ) { ( install TRACE_SAMPLE_NONE ) } {}
    ? & ( string_starts_with mode `log` ) ! ( string_ends_with mode `-off` ) { ( install_logs ) } {}
    ? ( string_ends_with mode `-off` ) {} { : b _first ( metric_collect_on \ Metric m → MetricPlan { ^ ( metric_plan_default m ) } ) }
    ( rounds 100 mode )
    ( nurl_eprintln `ready` )
    ( rounds n mode )
    ^ 0
}
