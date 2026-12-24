// trees.nu — thousands of requests at once, each a tree of spans over nested
// fibers with a panic in some: every span names the request it belongs to and
// the span it should be under.

$ `deps/otel/src/otel.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/panic.nu`

@ branch i request s under i depth → v {
    : TraceSpan s ( trace_span ? == depth 0 `leaf` `branch` )
    ( trace_int s `request` request )
    ( trace_str s `under` under )
    ( yield )
    ? == depth 0 { ^ } {}
    : Fiber a ( spawn_joinable \ → v { ( branch request `branch` - depth 1 ) } )
    : Fiber b ( spawn_joinable \ → v {
        : !v PanicInfo _r ( recover \ → v {
            : TraceSpan p ( trace_span `risky` )
            ( trace_int p `request` request )
            ( trace_str p `under` `branch` )
            ( yield )
            ? == 0 % request 3 { ( panic `unlucky` ) } {}
        } )
    } )
    ( yield )
    ( fiber_join a )
    ( fiber_join b )
}

@ main → i {
    : i n ( nurl_str_to_int ( string_data ( env_arg 1 ) ) )
    ( runtime_init 4 )
    : Otel o ( otel_start `trees` )
    : ( Vec Fiber ) all ( vec_new [Fiber] )
    : ~ i k 0
    ~ < k n {
        : i request k
        ( vec_push [Fiber] all ( spawn_joinable \ → v {
            : TraceSpan s ( trace_span `request` )
            ( trace_int s `request` request )
            ( branch request `request` 2 )
        } ) )
        = k + k 1
    }
    ~ > ( vec_len [Fiber] all ) 0 { ?? ( vec_pop [Fiber] all ) { T f → { ( fiber_join f ) } F → {} } }
    ( runtime_shutdown )
    ^ 0
}
