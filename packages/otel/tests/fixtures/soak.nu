// soak.nu — a program that never stops telling: spans, numbers and log
// records from four threads, some thousands a second, until it gets SIGTERM.
// For tests/test_soak.py, which watches its memory.

$ `deps/otel/src/otel.nu`
$ `stdlib/std/log_record.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace.nu`

@ work i me → v {
    : Metric done ( metric_counter 0 `soak.done` `1` `` )
    : Metric took ( metric_histogram 0 `soak.took` `s` `` )
    : ~ i n 0
    ~ T {
        : ~ i k 0
        ~ < k 20 {
            : TraceSpan s ( trace_span `unit of work` )
            ( trace_int s `unit.number` n )
            ( trace_str s `unit.text` `some text that a span may well have` )
            : TraceSpan t ( trace_span `part of it` )
            ( trace_event t `halfway` )
            : ~ OtelAttrs a ( otel_attrs )
            ( otel_attr_int a `soak.kind` % n 50 )
            ( metric_add_with done 1 a )
            ( metric_record took # f % n 100 )
            : ~ LogRecord r ( log_record LOG_INFO `a unit is done` )
            ( otel_attr_int . r attrs `unit.number` n )
            ( log_emit r )
            = n + n 1
            = k + k 1
        }
        ( sleep_ms 10 )
    }
}

@ main → i {
    : Otel _otel ( otel_start `soak` )
    : ~ i k 0
    ~ < k 3 {
        : i me k
        ?? ( thread_spawn \ → v { ( work me ) } ) { T t → { ( thread_detach t ) } F _ → {} }
        = k + k 1
    }
    ( work 3 )
    ^ 0
}
