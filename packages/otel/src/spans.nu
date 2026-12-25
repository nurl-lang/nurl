// otel/spans.nu — ended spans into their pipe.

$ `stdlib/core/mem.nu`
$ `stdlib/std/span_data.nu`
$ `stdlib/std/trace.nu`
$ `config.nu`
$ `pipe.nu`
$ `queue.nu`
$ `sampler.nu`

// Spans are recorded from here on.
@ otel_spans_start OtelConfig c → ?OtelPipe {
    ?? ( otel_pipe_start `spans` `Traces` . c traces_to . c spans c ) {
        T started → {
            : ~ OtelPipe p started
            : OtelQueue into ( mem_dup . p queue )
            = . p sdk ( trace_install ( otel_trace_sdk c \ inout TraceSpanData d → v { ( __put into d ) } ) )
            ^ @ ?OtelPipe { T p }
        }
        F → { ^ @ ?OtelPipe { F } }
    }
}

@ __put OtelQueue into inout TraceSpanData d → v {
    ? ! ( span_context_sampled . d ctx ) { ^ } {}
    ?? ( otel_queue_begin into . d scope ( _span_size d ) ) {
        T at → { ( _span_encode ( otel_put_buffer at ) _SCOPE_SPANS_SPANS d ) ( otel_queue_end into at ) }
        F → {}
    }
}
