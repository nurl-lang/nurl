// spans.nu — every kind of thing a span can hold, once. What it records is
// what tests/test_otel.py expects, field by field.
//
//   spans [how the program ends: return, exit, wait or panic]

$ `deps/otel/src/otel.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/panic.nu`

@ strings s a s b → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from a ) )
    ( vec_push [String] v ( string_from b ) )
    ^ v
}

@ values TraceSpan s → v {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a `text` `Zażółć gęślą jaźń` )
    ( otel_attr_str a `empty` `` )
    ( otel_attr_int a `least` -9223372036854775808 )
    ( otel_attr_int a `most` 9223372036854775807 )
    ( otel_attr_int a `zero` 0 )
    ( otel_attr_float a `float` -0.125 )
    ( otel_attr_bool a `yes` T )
    ( otel_attr_bool a `no` F )
    : ( Vec u ) raw ( vec_new [u] )
    ( vec_push [u] raw 0 ) ( vec_push [u] raw 255 ) ( vec_push [u] raw 10 )
    ( otel_attr_bytes a `bytes` ( slice_from_vec [u] raw ) )
    ( otel_attr_text a `not utf-8` ( slice_from_vec [u] raw ) )
    ( otel_attr_strs a `texts` ( strings `a` `` ) )
    ( otel_attr_ints a `ints` ( vec_iota -1 2 ) )
    : ( Vec f ) fs ( vec_new [f] )
    ( vec_push [f] fs 0.5 ) ( vec_push [f] fs 1.0e300 )
    ( otel_attr_floats a `floats` fs )
    : ( Vec b ) bs ( vec_new [b] )
    ( vec_push [b] bs T ) ( vec_push [b] bs F )
    ( otel_attr_bools a `bools` bs )
    : ~ OtelAttrs m ( otel_attrs )
    ( otel_attr_str m `inner` `x` )
    ( otel_attr_int m `n` 7 )
    ( otel_attr_map a `map` m )
    ( otel_attr_str a `long` ( string_data ( string_repeat ( string_from `0123456789` ) 100 ) ) )
    ( otel_attr_int a `twice` 1 )
    ( otel_attr_str a `twice` `the second` )
    ( otel_attr_str a `` `no key, no attribute` )
    ( trace_attrs s a )
}

@ events_and_links TraceSpan s → v {
    ( trace_event s `bare` )
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_int a `size` 3 )
    ( trace_event_with s `with a size` a )
    : ~ SpanContext far ( trace_context_parse
    ( slice_of_str `00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01` )
    ( slice_of_str `vendor=opaque,other=1` ) )
    ( trace_link s far a )
}

@ called_by_another_service → v {
    : TraceScope _t ( trace_enter ( trace_context_parse
    ( slice_of_str `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01` )
    ( slice_of_str `congo=t61rcWkgMzE` ) ) )
    : TraceSpan s ( trace_span_kind ( otel_scope `fixture.library` `2.0` ) `handle` TRACE_SERVER )
    ( trace_name s `handle order` )
    {
        : ~ TraceSpec spec ( trace_spec `send` )
        = . spec kind TRACE_CLIENT
        ( otel_attr_str . spec attrs `server.address` `example.org` )
        : TraceSpan c ( trace_span_with spec )
        ( trace_error c `timeout` `no answer in 5 s` )
    }
    ( trace_ok s )
    ( trace_error s `ignored` `the program said ok` )
}

@ in_the_past → v {
    : ~ TraceSpec spec ( trace_spec `long ago` )
    = . spec root T
    = . spec kind TRACE_PRODUCER
    = . spec start_ns 1500000000000000001
    : TraceSpan _s ( trace_span_with spec )
}

@ panics → v {
    : !v PanicInfo _r ( recover \ → v {
        : TraceSpan s ( trace_span `falls over` )
        ( trace_int s `step` 1 )
        ( panic `the floor is gone` )
    } )
}

@ in_fibers → v {
    : TraceSpan s ( trace_span `gather` )
    : TraceAsyncSpan job ( trace_async_span ( trace_spec `job` ) )
    : Fiber a ( spawn_joinable \ → v {
        : TraceSpan _e ( trace_async_enter job )
        : TraceSpan _w ( trace_span `step of the job` )
        ( yield )
    } )
    : Fiber b ( spawn_joinable \ → v { : TraceSpan _w ( trace_span `beside it` ) ( yield ) } )
    ( fiber_join a )
    ( fiber_join b )
    ( trace_int s `done` 1 )
}

@ main → i {
    : Otel o ( otel_start `fixture` )
    {
        : TraceSpan root ( trace_span `everything` )
        ( values root )
        ( events_and_links root )
        ( called_by_another_service )
        ( in_the_past )
        ( panics )
        ( in_fibers )
        ( trace_end root )
        ( trace_str root `late` `after the end` )
    }
    ( runtime_shutdown )
    : String how ( env_arg 1 )
    ? ( string_starts_with how `exit` ) { ( env_exit 3 ) } {}
    ? ( string_starts_with how `wait` ) { ( nurl_eprintln `ready` ) ( sleep_ms 20000 ) } {}
    ? ( string_starts_with how `panic` ) { ( panic `nobody catches this` ) } {}
    ^ 0
}
