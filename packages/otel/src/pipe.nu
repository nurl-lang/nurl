// otel/pipe.nu — records of one kind, spans or logs, from the queue to a
// backend in batches.

$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
$ `bell.nu`
$ `config.nu`
$ `otlp.nu`
$ `out.nu`
$ `queue.nu`
$ `way.nu`
$ `worker.nu`

// `sdk`: the number of what puts the records in, for whoever stops it.
: OtelPipe { OtelWorker worker OtelQueue queue OtelOut out i sdk }

// `what`: the records, in words; `message`: their request in the table of
// otlp_json.nu. F: there is no thread to export them with.
@ otel_pipe_start s what s message OtlpTarget to OtelBatchConfig b OtelConfig c → ?OtelPipe {
    // With no delay the exporting thread sleeps until a record wakes it.
    : b at_once <= . b delay_ms 0
    : OtelQueue q ( otel_queue_new . b queue ? at_once 1 . b batch )
    : OtelPipe p @ OtelPipe {
        ( otel_worker_new ( mem_dup . q bell ) ? at_once 60000 . b delay_ms )
        q
        ( otel_out_new what message to . b timeout_ms c )
        0
    }
    : ( Locked OtelTaken ) taken ( locked_new [OtelTaken] ( otel_taken_new ) )
    : i batch . b batch
    ? ! ( otel_worker_start ( mem_dup . p worker )
    \ → b { ^ >= ( otel_queue_count . p queue ) . . p queue batch }
    \ → ( @ v ) { : OtlpWay way ( otel_out_way . p out ) ^ \ → v { ( __export p way taken batch ) } } ) { ^ @ ?OtelPipe { F } } {}
    ^ @ ?OtelPipe { T p }
}

@ otel_pipe_flush OtelPipe p i ms → b { ^ ( otel_worker_flush . p worker ms ) }

@ otel_pipe_stop OtelPipe p i ms → b {
    ( otel_queue_close . p queue )
    ^ ( otel_worker_stop . p worker ms )
}

@ otel_pipe_lost OtelPipe p → i { ^ + ( otel_queue_dropped . p queue ) ( atomic_load . . p out lost ) }

@ __export OtelPipe p OtlpWay way ( Locked OtelTaken ) taken i batch → v {
    : ~ OtelTaken t ( locked_take [OtelTaken] taken )
    ( otel_queue_take . p queue t )
    : ~ i sent 0
    ?? ( recover \ → v {
        : ( Vec ( Vec u ) ) scopes ( otel_scope_messages )
        : ~ OtlpCursor at @ OtlpCursor { 0 0 0 }
        ~ T {
            : OtlpBatch b ( otlp_batch t at batch ( otlp_max_request . . p out to ) . . p out resource scopes )
            ? == . b records 0 { ^ } {}
            : b _all ( otel_out_send . p out way . p worker ( otlp_pieces b t ) . b records )
            = sent + sent . b records
        }
    } ) {
        T _ → {}
        F e → {
            ( otel_out_count_lost . p out - . t count sent )
            ( log_warnf1 `otel: an export stopped: {}` ( string_data . e msg ) )
        }
    }
    ( locked_restore [OtelTaken] taken t )
}
