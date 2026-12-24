// span.nu — the tracing API (stdlib/std/trace.nu) with an SDK that writes
// down what it is told (stdlib/std/span_data.nu): what is a span's parent, on
// every way out and in what it starts; what an attribute keeps; the limits;
// which spans a sampler keeps; and that without an SDK a span is nothing.
// The bytes are checked by OpenTelemetry's own bindings in
// packages/otel/tests/test_otel.py.

$ `stdlib/core/string.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/trace.nu`

// The spans that are over, a line each. Ids are random: each gets a small
// number when it is first seen.
: Seen { ( Vec u64 ) ids String lines }

@ make_seen → ( Locked Seen ) { ^ ( locked_new [Seen] @ Seen { ( vec_new [u64] ) ( string_new ) } ) }

: ( Locked Seen ) g_seen ( make_seen )

@ number inout Seen s u64 id → i {
    ? == # i id 0 { ^ 0 } {}
    : i n ( vec_len [u64] . s ids )
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [u64] . s ids k ) id { ^ + k 1 } {}
        = k + k 1
    }
    ( vec_push [u64] . s ids id )
    ^ + n 1
}

// The field `n` of a message, as text.
@ field ( Slice u ) message i n → String {
    : ~ i at 0
    ~ < at . message len {
        : i tag ( slice_byte message at )
        : ~ i body + at 1
        : i len ( _wire_varint_at message body )
        ? == tag + << n 3 2 { ^ ( string_from_slice message body len ) } {}
        = at + body len
    }
    ^ ( string_new )
}

@ note inout TraceSpanData d → v {
    ( locked_update [Seen] g_seen \ inout Seen s → v {
        ( string_append . s lines ( field ( slice_from_vec [u] . . d attrs bytes ) 5 ) )
        ( string_push_str . s lines ` #` )
        ( string_push_int . s lines ( number s . . d ctx span ) )
        ( string_push_str . s lines ` parent #` )
        ( string_push_int . s lines ( number s . d parent ) )
        ( string_push_str . s lines ` kind ` )
        ( string_push_int . s lines . d kind )
        ( string_push_str . s lines `, attributes ` )
        ( string_push_int . s lines . . d attrs count )
        ( string_push_str . s lines `-` )
        ( string_push_int . s lines . . d attrs dropped )
        ( string_push_str . s lines `, events ` )
        ( string_push_int . s lines . d events )
        ( string_push_str . s lines `, links ` )
        ( string_push_int . s lines . d links )
        ? != . d status 0 {
            ( string_push_str . s lines ? == . d status TRACE_STATUS_OK `, ok` `, error ` )
            ?? . d message { T m → { ( string_append . s lines m ) } F → {} }
        } {}
        ? < . d end_ns . d start_ns { ( string_push_str . s lines `, ends before it starts` ) } {}
        ( string_push_char . s lines 10 )
    } )
}

@ install i root → i {
    ^ ( trace_install @ TraceSdk {
        root TRACE_SAMPLE_ALL TRACE_SAMPLE_NONE TRACE_SAMPLE_ALL TRACE_SAMPLE_NONE
        @ ?( @ TraceSampleAnswer TraceSampleAsk ) { F }
        @ TraceLimits { 4 8 2 1 1 1 }
        @ ?( @ v TraceSpanRef SpanContext ) { F }
        \ inout TraceSpanData d → v { ( note d ) }
    } )
}

@ told s what → v {
    ( nurl_print `-- ` ) ( nurl_println what )
    ( locked_update [Seen] g_seen \ inout Seen s → v {
        ( nurl_print ( string_data . s lines ) )
        ( string_clear . s lines )
        ( vec_clear [u64] . s ids )
    } )
}

@ yes s label b v → v { ( nurl_print label ) ( nurl_println ? v ` yes` ` no` ) }

@ nested → v {
    : TraceSpan a ( trace_span `outer` )
    ( trace_int a `n` 1 )
    {
        : TraceSpan b ( trace_span_kind 0 `inner` TRACE_CLIENT )
        ( trace_event b `sent` )
        ( trace_ok b )
        ( trace_error b `late` `an ok stands` )
    }
    : TraceSpan _c ( trace_span `after it` )
}

@ in_others → v {
    : TraceSpan _a ( trace_span `starter` )
    ( fiber_join ( spawn_joinable \ → v { : TraceSpan _b ( trace_span `in a fiber` ) ( yield ) } ) )
    ?? ( thread_spawn \ → v { : TraceSpan _b ( trace_span `in a thread` ) } ) { T t → { : i _r ( thread_join t ) } F _ → {} }
    : TraceAsyncSpan job ( trace_async_span ( trace_spec `job` ) )
    ( fiber_join ( spawn_joinable \ → v {
        : TraceSpan _e ( trace_async_enter job )
        : TraceSpan _w ( trace_span `a step of it` )
    } ) )
    : TraceSpan _b ( trace_span `not of the job` )
}

// Handles that go in another order than they came: the current span stays the
// newest that is still held.
@ left_out_of_order → v {
    : ~ ? TraceSpan first @ ?TraceSpan { T ( trace_span `first` ) }
    : ~ ? TraceSpan second @ ?TraceSpan { T ( trace_span `second` ) }
    : ~ ? TraceSpan third @ ?TraceSpan { T ( trace_span `third` ) }
    = second @ ?TraceSpan { F }
    { : TraceSpan _a ( trace_span `under the third` ) }
    = first @ ?TraceSpan { F }
    = third @ ?TraceSpan { F }
    { : TraceSpan _a ( trace_span `under none` ) }
}

@ limited → v {
    : TraceSpan a ( trace_span `limits` )
    ( trace_str a `one` `1` )
    ( trace_str a `two` `more than eight characters` )
    ( trace_bool a `three` T )
    ( trace_float a `four` 0.5 )
    ( trace_int a `five` 5 )
    ( trace_int a `one` 1 )
    ( trace_event a `1` ) ( trace_event a `2` ) ( trace_event a `3` )
    : SpanContext other ( span_context_root )
    ( trace_link a other ( otel_attrs ) ) ( trace_link a other ( otel_attrs ) )
    ( trace_name a `limits, renamed` )
}

@ main → i {
    ( runtime_init 2 )
    {
        : TraceSpan a ( trace_span `nobody sees it` )
        ( yes `recorded without an SDK:` ( trace_recording a ) )
        ( yes `a trace without an SDK:` ( trace_active ) )
    }
    : i _sdk1 ( install TRACE_SAMPLE_ALL )
    ( nested )
    ( told `nested` )
    ( in_others )
    ( told `a fiber, a thread, a job` )
    ( left_out_of_order )
    ( told `out of order` )
    ( limited )
    ( told `limits` )
    {
        : TraceSpan a ( trace_span `ended before its scope` )
        ( yes `recorded before its end:` ( trace_recording a ) )
        ( trace_end_at a + ( nurl_realtime_ns ) 1000000000 )
        ( yes `and after it:` ( trace_recording a ) )
        ( trace_int a `late` 1 )
    }
    ( told `an end of its own` )
    {
        : TraceSpan _a ( trace_span `survivor` )
        : !v PanicInfo r ( recover \ → v {
            : TraceSpan _b ( trace_span `falls` )
            ( panic `the floor is gone` )
        } )
        : TraceSpan _c ( trace_span `afterwards` )
    }
    ( told `a panic` )
    {
        : TraceScope _quiet ( trace_suppress )
        : TraceSpan a ( trace_span `quiet` )
        ( yes `recorded while suppressed:` ( trace_recording a ) )
    }
    ( told `suppressed` )
    // The caller decides: its sampled trace goes on, its other one is handed
    // on and not recorded.
    ?? ( traceparent_parse ( slice_of_str `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01` ) ) {
        T c → { : TraceScope _t ( trace_enter c ) : TraceSpan _a ( trace_span `for a caller` ) }
        F → {}
    }
    ?? ( traceparent_parse ( slice_of_str `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-00` ) ) {
        T c → {
            : TraceScope _t ( trace_enter c )
            : TraceSpan a ( trace_span `not wanted` )
            ( yes `recorded for a caller that does not:` ( trace_recording a ) )
            ( yes `its trace goes on:` == . ( trace_current ) lo . c lo )
        }
        F → {}
    }
    ( told `callers` )
    // A sampler of the program's is asked about each span, and may add to it.
    : i _asks ( trace_install @ TraceSdk {
        TRACE_SAMPLE_NONE TRACE_SAMPLE_NONE TRACE_SAMPLE_NONE TRACE_SAMPLE_NONE TRACE_SAMPLE_NONE
        @ ?( @ TraceSampleAnswer TraceSampleAsk ) { T \ TraceSampleAsk a → TraceSampleAnswer {
                : b keep != 0 ( nurl_str_starts . a name `keep` )
                : ~ OtelAttrs add ( otel_attrs )
                ( otel_attr_str add `sampler.rule` `by name` )
                ^ @ TraceSampleAnswer { keep keep ( tracestate_put ( tracestate_none ) `rule` `1` ) add }
            } }
        ( trace_default_limits )
        @ ?( @ v TraceSpanRef SpanContext ) { F }
        \ inout TraceSpanData d → v { ( note d ) }
    } )
    {
        : TraceSpan _a ( trace_span `keep this` )
        ( yes `its tracestate:` != 0 ( nurl_str_eq ( tracestate_text . ( trace_current ) state ) `rule=1` ) )
        : TraceSpan b ( trace_span `not this` )
        ( yes `recorded:` ( trace_recording b ) )
    }
    ( told `a sampler` )
    : i last ( install TRACE_SAMPLE_NONE )
    { : TraceSpan a ( trace_span `unsampled` ) ( yes `recorded with nothing sampled:` ( trace_recording a ) ) }
    ( trace_uninstall last )
    { : TraceSpan a ( trace_span `off again` ) ( yes `recorded after uninstall:` ( trace_recording a ) ) }
    ( told `the end` )
    ( runtime_shutdown )
    ^ 0
}
