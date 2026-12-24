// load.nu — makes spans as fast as it can, and says how it went:
//
//   load <spans> <threads>
//
// One line: the milliseconds the work took, the spans that were dropped, and
// the milliseconds the end of the program took.

$ `deps/otel/src/otel.nu`
$ `stdlib/ext/env.nu`

@ some i n → v {
    : ~ i k 0
    ~ < k n {
        : TraceSpan s ( trace_span `unit of work` )
        ( trace_int s `n` k )
        ( trace_str s `kind` `load` )
        = k + k 1
    }
}

@ main → i {
    : i n ( nurl_str_to_int ( string_data ( env_arg 1 ) ) )
    : i threads ( nurl_str_to_int ( string_data ( env_arg 2 ) ) )
    : Otel o ( otel_start `load` )
    : i t0 ( monotonic_ms )
    : ( Vec Thread ) all ( vec_new [Thread] )
    : ~ i k 0
    ~ < k threads {
        ?? ( thread_spawn \ → v { ( some / n threads ) } ) { T t → { ( vec_push [Thread] all t ) } F _ → {} }
        = k + k 1
    }
    ~ > ( vec_len [Thread] all ) 0 { ?? ( vec_pop [Thread] all ) { T t → { : i _r ( thread_join t ) } F → {} } }
    : i t1 ( monotonic_ms )
    : b _all ( otel_shutdown o 1000 )
    : i t2 ( monotonic_ms )
    ( nurl_print ( nurl_str_int - t1 t0 ) ) ( nurl_print ` ` )
    ( nurl_print ( nurl_str_int ( otel_dropped o ) ) ) ( nurl_print ` ` )
    ( nurl_println ( nurl_str_int - t2 t1 ) )
    ^ 0
}
