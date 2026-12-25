// otel/logs.nu — the program's log records (stdlib/std/log_record.nu, and what
// stdlib/std/log.nu writes) into their pipe.

$ `stdlib/core/mem.nu`
$ `stdlib/std/log_encode.nu`
$ `stdlib/std/log_record.nu`
$ `stdlib/std/trace.nu`
$ `config.nu`
$ `pipe.nu`
$ `queue.nu`

// ScopeLogs.log_records
: i __LOG_RECORDS 18

@ __put OtelQueue into LogRecord r OtelLogLimits limits → v {
    ? ( trace_suppressed ) { ^ } {}
    : SpanContext ctx ?? . r ctx { T own → ( mem_dup own ) F → ( trace_current ) }
    ?? ( otel_queue_begin into . r scope ( _log_size r ) ) {
        T at → { ( _log_encode ( otel_put_buffer at ) __LOG_RECORDS r ctx . limits attrs . limits chars ) ( otel_queue_end into at ) }
        F → {}
    }
}

// Records are kept from here on. (What the exporter itself has to say stays
// here: sent to a backend in trouble, it would only be more trouble.)
@ otel_logs_start OtelConfig c → ?OtelPipe {
    ?? ( otel_pipe_start `log records` `Logs` . c logs_to . c logs c ) {
        T started → {
            : ~ OtelPipe p started
            : OtelQueue into ( mem_dup . p queue )
            : OtelLogLimits limits . c log_limits
            = . p sdk ( log_install \ LogRecord r → v { ( __put into r limits ) } )
            ^ @ ?OtelPipe { T p }
        }
        F → { ^ @ ?OtelPipe { F } }
    }
}
