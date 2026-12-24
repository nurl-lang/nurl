// trace_concurrent.nu — thousands of requests at once, and each one's code
// sees its own trace: across yields, nested fibers, threads, a channel, and
// a panic caught in the middle of it.
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

: Job { SpanContext trace i request }

: Seen { Atomic checks Atomic wrong Atomic jobs }

@ make_seen → ( Arc Seen ) { ^ ( arc_new [Seen] @ Seen { ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) } ) }

: ( Arc Seen ) g_seen ( make_seen )

@ expect SpanContext want → v {
    : i _c ( atomic_add . ( arc_get [Seen] g_seen ) checks 1 )
    ? ( span_context_same ( trace_current ) want ) {} { : i _w ( atomic_add . ( arc_get [Seen] g_seen ) wrong 1 ) }
}

// Each level works for a span of its own and starts the next two.
@ nest SpanContext parent i depth → v {
    ( expect parent )
    ? == depth 0 { ^ } {}
    : SpanContext mine ( span_context_child parent )
    : TraceScope _t ( trace_enter mine )
    ( expect mine )
    : Fiber a ( spawn_joinable \ → v { ( nest mine - depth 1 ) } )
    ( yield )
    : Fiber b ( spawn_joinable \ → v { ( nest mine - depth 1 ) } )
    ( expect mine )
    ( fiber_join a )
    ( expect mine )
    ( fiber_join b )
    ( yield )
    ( expect mine )
}

@ request ( Channel Job ) jobs i n → v {
    : SpanContext root ( span_context_root )
    : TraceScope _t ( trace_enter root )
    ( nest root 2 )
    : SpanContext inner ( span_context_child root )
    : !v PanicInfo r ( recover \ → v {
        : TraceScope _i ( trace_enter inner )
        ( yield )
        ( expect inner )
        ? == 0 % n 3 { ( panic `request failed` ) } {}
    } )
    ( expect root )
    : b _sent ( chan_send [Job] jobs @ Job { ( trace_current ) n } )
    ( yield )
    ( expect root )
}

@ main → i {
    ( runtime_init 4 )
    : ( Channel Job ) jobs ( chan_new [Job] )
    : i requests 3000
    // The other side of a channel works for whichever trace a job names.
    : Fiber worker ( spawn_joinable \ → v {
        : ~ b open T
        ~ open {
            ?? ( chan_recv [Job] jobs ) {
                T j → {
                    ( expect ( span_context_none ) )
                    : SpanContext t . j trace
                    ( trace_with t \ → v { ( yield ) ( expect t ) } )
                    : i _n ( atomic_add . ( arc_get [Seen] g_seen ) jobs 1 )
                }
                F → { = open F }
            }
        }
    } )
    : ( Vec Fiber ) all ( vec_new [Fiber] )
    : ~ i n 0
    ~ < n requests {
        : i k n
        ( vec_push [Fiber] all ( spawn_joinable \ → v { ( request jobs k ) } ) )
        = n + n 1
    }
    ~ > ( vec_len [Fiber] all ) 0 { ?? ( vec_pop [Fiber] all ) { T f → { ( fiber_join f ) } F → {} } }
    ( chan_close [Job] jobs )
    ( fiber_join worker )
    ( expect ( span_context_none ) )

    // A thread begins with its starter's trace and keeps its own changes.
    : SpanContext here ( span_context_root )
    : TraceScope _t ( trace_enter here )
    : SpanContext same ( mem_dup here )
    ?? ( thread_spawn \ → v {
        ( expect same )
        : SpanContext other ( span_context_root )
        ( trace_with other \ → v { ( expect other ) } )
        ( expect same )
    } ) {
        T t → { : i _r ( thread_join t ) }
        F _ → { ( nurl_println `no thread` ) }
    }
    ( expect here )
    ( runtime_shutdown )

    ( nurl_print `jobs ` ) ( nurl_println_int ( atomic_load . ( arc_get [Seen] g_seen ) jobs ) )
    ( nurl_print `checks ` ) ( nurl_println_int ( atomic_load . ( arc_get [Seen] g_seen ) checks ) )
    ( nurl_print `wrong ` ) ( nurl_println_int ( atomic_load . ( arc_get [Seen] g_seen ) wrong ) )
    ^ 0
}
