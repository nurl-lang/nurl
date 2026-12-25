// otel/spans.nu — ended spans, from the queue to a backend in batches.

$ `stdlib/core/mem.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`
$ `bell.nu`
$ `config.nu`
$ `otlp.nu`
$ `out.nu`
$ `queue.nu`
$ `sampler.nu`
$ `worker.nu`

// `sdk`: trace_install's number.
: OtelSpans { OtelWorker worker OtelQueue queue OtelOut out i sdk }

// Spans are recorded from here on. F: there is no thread to export them with,
// and none is.
@ otel_spans_start OtelConfig c → ?OtelSpans {
    : OtelBatchConfig b . c spans
    // With no delay the exporting thread sleeps until a record wakes it.
    : b at_once <= . b delay_ms 0
    : OtelQueue q ( otel_queue_new . b queue ? at_once 1 . b batch )
    : OtelSpans s @ OtelSpans {
        ( otel_worker_new ( mem_dup . q bell ) ? at_once 60000 . b delay_ms )
        q
        ( otel_out_new `spans` . c traces_to . b timeout_ms c )
        0
    }
    : ( Locked OtelTaken ) taken ( locked_new [OtelTaken] ( otel_taken_new ) )
    : i batch . b batch
    ? ! ( otel_worker_start ( mem_dup . s worker )
    \ → b { ^ >= ( otel_queue_count . s queue ) . . s queue batch }
    \ → v { ( __export_spans s taken batch ) } ) { ^ @ ?OtelSpans { F } } {}
    : OtelQueue into ( mem_dup . s queue )
    : ~ OtelSpans started ( mem_dup s )
    = . started sdk ( trace_install ( otel_trace_sdk c \ inout TraceSpanData d → v { ( __put into d ) } ) )
    ^ @ ?OtelSpans { T started }
}

@ __put OtelQueue into inout TraceSpanData d → v {
    ? ! ( span_context_sampled . d ctx ) { ^ } {}
    ?? ( otel_queue_begin into . d scope ( _span_size d ) ) {
        T p → { ( _span_encode ( otel_put_buffer p ) _SCOPE_SPANS_SPANS d ) ( otel_queue_end into p ) }
        F → {}
    }
}

@ otel_spans_stop OtelSpans s i ms → b {
    ( trace_uninstall . s sdk )
    ( otel_queue_close . s queue )
    ^ ( otel_worker_stop . s worker ms )
}

@ otel_spans_lost OtelSpans s → i { ^ + ( otel_queue_dropped . s queue ) ( atomic_load . . s out lost ) }

@ __export_spans OtelSpans s ( Locked OtelTaken ) taken i batch → v {
    : ~ OtelTaken t ( locked_take [OtelTaken] taken )
    ( otel_queue_take . s queue t )
    : ~ i sent 0
    ?? ( recover \ → v {
        : ( Vec ( Vec u ) ) scopes ( otel_scope_messages )
        : ~ OtlpCursor at @ OtlpCursor { 0 0 0 }
        ~ T {
            : OtlpBatch b ( otlp_batch t at batch OTLP_MAX_REQUEST . . s out resource scopes )
            ? == . b records 0 { ^ } {}
            : b _all ( otel_out_send . s out . s worker ( otlp_pieces b t ) . b records )
            = sent + sent . b records
        }
    } ) {
        T _ → {}
        F e → {
            ( otel_out_count_lost . s out - . t count sent )
            ( log_warnf1 `otel: an export stopped: {}` ( string_data . e msg ) )
        }
    }
    ( locked_restore [OtelTaken] taken t )
}
