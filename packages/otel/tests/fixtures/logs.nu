// logs.nu — log records of every kind, once, for tests/test_logs.py; or, with
// a number, that many from eight threads at once, each inside a span whose
// name it repeats.
//
//   logs [N]

$ `deps/otel/src/otel.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/log_record.nu`
$ `stdlib/std/thread.nu`

@ of_every_kind → v {
    ( log_info `outside any trace` )
    ( log_debug `below the threshold` )
    : TraceSpan _s ( trace_span `work` )
    ( log_warn_kv2 `nearly full` `disk` `/var` `share` `93 %` )
    ( log_errorf2 `{} of {} failed` `3` `7` )
    ( log_set_level ( log_level_debug ) )
    ( log_set_json T )
    ( log_debug_kv1 `a "quoted" line` `path` `c:\\x` )
    ( log_set_json F )
    ( log_set_level ( log_level_info ) )
    : ~ LogRecord r ( log_record LOG_FATAL `an event` )
    = . r scope ( otel_scope `fixture.library` `2.0` )
    = . r event ( string_from `disk.full` )
    = . r time_ns 1500000000000000001
    ( otel_attr_int . r attrs `disk.free` 0 )
    ( otel_attr_bool . r attrs `disk.readonly` T )
    ( otel_attr_float . r attrs `disk.wear` 0.25 )
    = . r ctx @ ?SpanContext { T ( trace_context_parse
        ( slice_of_str `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-00` ) ( slice_of_str `` ) ) }
    ( log_emit r )
    : ~ LogRecord odd ( log_record 0 `` )
    = . odd text ( string_from_slice ( slice_of_str `half of ż` ) 0 9 )
    ( otel_attr_str . odd attrs `long` `0123456789` )
    ( otel_attr_str . odd attrs `one more` `` )
    ( log_emit odd )
}

@ every_eighth i first i n → v {
    : ~ i k first
    ~ < k n {
        : s number ( nurl_str_int k )
        : TraceSpan _s ( trace_span number )
        ( log_info number )
        = k + k 8
    }
}

@ many i n → v {
    : ( Vec Thread ) all ( vec_new [Thread] )
    : ~ i t 0
    ~ < t 8 {
        : i first t
        ?? ( thread_spawn \ → v { ( every_eighth first n ) } ) { T started → { ( vec_push [Thread] all started ) } F _ → {} }
        = t + t 1
    }
    ~ > ( vec_len [Thread] all ) 0 { ?? ( vec_pop [Thread] all ) { T t → { ( thread_join t ) } F → {} } }
}

@ main → i {
    : Otel o ( otel_start `logs` )
    ? > ( string_len ( env_arg 1 ) ) 0 {
        ( many ( nurl_str_to_int ( string_data ( env_arg 1 ) ) ) )
        : b _sent ( otel_shutdown o 10000 )
        ( nurl_println ( nurl_str_int ( otel_dropped o ) ) )
    } { ( of_every_kind ) }
    ^ 0
}
