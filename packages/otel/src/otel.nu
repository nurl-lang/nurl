// otel — OpenTelemetry for NURL programs.
//
//   $ `deps/otel/src/otel.nu`
//
//   @ main → i {
//       : Otel _otel ( otel_start `checkout` )
//       …
//   }
//
// That line turns telemetry on for the program: every span its code and its
// libraries make (stdlib/std/trace.nu) goes to the OTLP backend the
// environment names, http://localhost:4318 by default. When `_otel` goes, as
// main returns, or when the program ends another way (exit, a signal, a
// panic), what has not been sent yet is sent, within five seconds.
//
//   ( otel_start service )      → Otel  set up by OTEL_* variables; `service`
//                                       is the name where they give none
//   ( otel_start_with config )  → Otel  set up by a config (config.nu)
//   ( otel_flush o ms )         → b     send what there is now
//   ( otel_shutdown o ms )      → b     …and stop
//   ( otel_dropped o )          → i     records that never reached a backend
//
// The program is ahead of its telemetry in everything. Recording never
// waits for a backend and never holds more than its queue; a span too many is
// dropped and counted. Nothing the environment or a backend says stops the
// program.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/at_end.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace.nu`
$ `config.nu`
$ `otlp.nu`
$ `otlp_http.nu`
$ `queue.nu`
$ `resource.nu`
$ `sampler.nu`
$ `worker.nu`

// One signal's records on their way to a backend.
: OtelPipeline { OtelWorker worker OtelBatchConfig batch OtlpHttp to ( Vec u ) resource Atomic told }

// The backend's troubles, once a minute at most: a line for each batch would
// be a second problem.
@ __report ( Arc OtelPipeline ) p s what OtelSent sent → v {
    : i now ( monotonic_ms )
    : Atomic told . ( arc_get [OtelPipeline] p ) told
    : i last ( atomic_load told )
    ? & != last 0 < - now last 60000 { ^ } {}
    ? ! ( atomic_cas told last now ) { ^ } {}
    : String n ( string_new )
    ( string_push_int n . sent lost )
    ( log_warnf3 `otel: {} {} not delivered: {}` ( string_data n ) what ( string_data ( otlp_words . sent why . . . ( arc_get [OtelPipeline] p ) to to headers ) ) )
}

@ __export ( Arc OtelPipeline ) p s what OtelTaken taken → v {
    : OtelPipeline at_hand ( arc_get [OtelPipeline] p )
    : OtelWorker w . at_hand worker
    : OtelBatchConfig batch . at_hand batch
    : i ms ? < . batch timeout_ms . . . at_hand to to timeout_ms . batch timeout_ms . . . at_hand to to timeout_ms
    : ( Vec u ) resource ( vec_clone [u] . at_hand resource )
    : ( Vec ( Vec u ) ) scopes ( vec_new [( Vec u )] )
    : ( Vec OtelScope ) known ( otel_scopes )
    ~ scope known { ( vec_push [( Vec u )] scopes ( otlp_scope_bytes scope ) ) }
    : ~ OtlpCursor at @ OtlpCursor { 0 0 0 }
    ~ T {
        : OtlpBatch b ( otlp_batch taken at . batch batch OTLP_MAX_REQUEST resource scopes )
        ? == . b records 0 { ^ } {}
        : i until + ( monotonic_ms ) ms
        : OtelSent sent ( otlp_http_send . at_hand to ( otlp_pieces b taken ) . b records \ → i { ^ ( otel_worker_deadline w until ) } \ i pause → b { ^ ( otel_worker_wait w pause ) } )
        ? > . sent lost 0 { ( otel_queue_count_dropped . w queue . sent lost ) } {}
        ? | > . sent lost 0 > ( string_len . sent why ) 0 { ( __report p what sent ) } {}
    }
}

// ── the SDK, running ───────────────────────────────────────────────

: OtelImpl { ? ( Arc OtelPipeline ) spans i trace_sdk ? AtEnd at_end }

: Otel { ( Arc OtelImpl ) impl }

@ __worker_of ( Arc OtelPipeline ) p → OtelWorker { ^ ( mem_dup . ( arc_get [OtelPipeline] p ) worker ) }

@ __stop ? ( Arc OtelPipeline ) spans i trace_sdk i ms → b {
    ^ ?? spans {
        T p → { ( trace_uninstall trace_sdk ) ( otel_worker_stop ( __worker_of p ) ms ) }
        F → T
    }
}

@ __stop_at_end ( Arc OtelPipeline ) p i trace_sdk i ms → AtEnd {
    ^ ( at_end \ → v {
        ? ! ( __stop @ ?( Arc OtelPipeline ) { T ( mem_dup p ) } trace_sdk ms ) {
            ( log_warn `otel: the program ends before everything was sent` )
        } {}
    } )
}

@ __otel_off → Otel {
    ^ @ Otel { ( arc_new [OtelImpl] @ OtelImpl { @ ?( Arc OtelPipeline ) { F } 0 @ ?AtEnd { F } } ) }
}

@ otel_start s service → Otel { ^ ( otel_start_with ( otel_config service ) ) }

@ otel_start_with OtelConfig c → Otel {
    ? | . c disabled ?? . c traces { OtelExporterNone → T _ → F } { ^ ( __otel_off ) } {}
    // With no delay the exporting thread sleeps until a record wakes it.
    : OtelBatchConfig b . c spans
    : b at_once <= . b delay_ms 0
    : ( Arc OtelPipeline ) p ( arc_new [OtelPipeline] @ OtelPipeline {
        ( otel_worker_new ( otel_queue_new . b queue ? at_once 1 . b batch ) ? at_once 60000 . b delay_ms )
        . c spans
        ( otlp_http_new ( mem_dup . c traces_to ) )
        ( otlp_resource_bytes ( otel_resource . c resource ) )
        ( atomic_new 0 )
    } )
    ? ! ( otel_worker_start ( __worker_of p ) \ OtelTaken t → v { ( __export p `spans` t ) } ) {
        ( log_warn `otel: no thread to export with; telemetry stays off` )
        ^ ( __otel_off )
    } {}
    : OtelQueue q . ( __worker_of p ) queue
    ? ! ( http_telemetry_on ) { ( log_warn `otel: another listener has the HTTP servers and clients; their requests have no spans` ) } {}
    : i trace_sdk ( trace_install ( otel_trace_sdk c \ inout TraceSpanData d → v {
        ? ( span_context_sampled . d ctx ) {
            ?? ( otel_queue_begin q . d scope ( _span_size d ) ) {
                T p → { ( _span_encode ( otel_put_buffer p ) _SCOPE_SPANS_SPANS d ) ( otel_queue_end q p ) }
                F → {}
            }
        } {}
    } ) )
    ^ @ Otel { ( arc_new [OtelImpl] @ OtelImpl { @ ?( Arc OtelPipeline ) { T ( mem_dup p ) } trace_sdk @ ?AtEnd { T ( __stop_at_end p trace_sdk . c shutdown_ms ) } } ) }
}

// Send what has ended so far. T: it was sent, or given up on, within `ms`.
@ otel_flush Otel o i ms → b {
    ^ ?? . ( arc_get [OtelImpl] . o impl ) spans { T p → ( otel_worker_flush ( __worker_of p ) ms ) F → T }
}

// Stop recording, send the rest and end the exporting thread, within `ms`.
@ otel_shutdown Otel o i ms → b {
    : OtelImpl at_hand ( arc_get [OtelImpl] . o impl )
    ^ ( __stop . at_hand spans . at_hand trace_sdk ms )
}

// Records that did not reach a backend: the queue was full, or the backend
// did not take them.
@ otel_dropped Otel o → i {
    ^ ?? . ( arc_get [OtelImpl] . o impl ) spans { T p → ( otel_queue_dropped . ( __worker_of p ) queue ) F → 0 }
}
