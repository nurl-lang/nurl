// otel — OpenTelemetry for NURL programs.
//
//   $ `deps/otel/src/otel.nu`
//
//   @ main → i {
//       : Otel _otel ( otel_start `checkout` )
//       …
//   }
//
// That line turns telemetry on for the program: every span
// (stdlib/std/trace.nu), every number (stdlib/std/metric.nu) and every log
// record (stdlib/std/log.nu, stdlib/std/log_record.nu) of its code and of its
// libraries goes to the OTLP backend the environment names,
// http://localhost:4318 by default. When `_otel` goes, as main returns, or
// when the program ends another way (exit, a signal, a panic), what has not
// been sent yet is sent, within five seconds.
//
//   ( otel_start service )      → Otel  set up by OTEL_* variables; `service`
//                                       is the name where they give none
//   ( otel_start_with config )  → Otel  set up by a config (config.nu)
//   ( otel_flush o ms )         → b     send what there is now
//   ( otel_shutdown o ms )      → b     …and stop
//   ( otel_dropped o )          → i     records that never reached a backend
//
// The program is ahead of its telemetry in everything. Recording never waits
// for a backend and never holds more than it was allowed to; a span too many
// is dropped and counted. Nothing the environment or a backend says stops the
// program.

$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/ext/rpc_telemetry.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/at_end.nu`
$ `stdlib/std/baggage.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/log_record.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace.nu`
$ `config.nu`
$ `logs.nu`
$ `metrics.nu`
$ `pipe.nu`
$ `spans.nu`
$ `view.nu`
$ `worker.nu`

: OtelSignals { ? OtelPipe spans ? OtelMetrics metrics ? OtelPipe logs }

: OtelImpl { OtelSignals on ? AtEnd at_end }

: Otel { ( Arc OtelImpl ) impl }

@ otel_start s service → Otel { ^ ( otel_start_with ( otel_config service ) ) }

@ otel_start_with OtelConfig c → Otel {
    : ~ OtelSignals on @ OtelSignals { @ ?OtelPipe { F } @ ?OtelMetrics { F } @ ?OtelPipe { F } }
    ? ! . c disabled {
        ( trace_propagate . c trace_crosses )
        ( baggage_propagate . c baggage_crosses )
        ? ! ( http_telemetry_on ) { ( log_warn `otel: another listener has the HTTP servers and clients; their requests are neither traced nor measured` ) } {}
        ? ! ( rpc_telemetry_on ) { ( log_warn `otel: another listener has the RPC servers and clients; their calls are neither traced nor measured` ) } {}
        ? ?? . c traces { OtelExporterNone → F _ → T } { = . on spans ( __started [OtelPipe] ( otel_spans_start c ) ) } {}
        ? ?? . c metrics { OtelExporterNone → F _ → T } { = . on metrics ( __started [OtelMetrics] ( otel_metrics_start c ) ) } {}
        ? ?? . c logs_exporter { OtelExporterNone → F _ → T } { = . on logs ( __started [OtelPipe] ( otel_logs_start c ) ) } {}
    } {}
    : OtelSignals ending ( mem_dup on )
    : i ms . c shutdown_ms
    ^ @ Otel { ( arc_new [OtelImpl] @ OtelImpl { on @ ?AtEnd { T ( at_end \ → v {
                    ? ! ( __stop ending ms ) { ( log_warn `otel: the program ends before everything was sent` ) } {}
                } ) } } ) }
}

@ __started [A] sink ? A signal → ?A {
    ? ?? signal { T _ → F F → T } { ( log_warn `otel: no thread to export with; telemetry stays off` ) } {}
    ^ signal
}

// Each signal has the time that is left.
@ __each OtelSignals on i ms ( @ b OtelPipe i ) pipe ( @ b OtelMetrics i ) metrics → b {
    : i until + ( monotonic_ms ) ms
    : ~ b all T
    ?? . on spans { T s → { ? ! ( pipe s - until ( monotonic_ms ) ) { = all F } {} } F → {} }
    ?? . on metrics { T m → { ? ! ( metrics m - until ( monotonic_ms ) ) { = all F } {} } F → {} }
    ?? . on logs { T l → { ? ! ( pipe l - until ( monotonic_ms ) ) { = all F } {} } F → {} }
    ^ all
}

@ __stop OtelSignals on i ms → b {
    ?? . on spans { T s → { ( trace_uninstall . s sdk ) } F → {} }
    ?? . on logs { T l → { ( log_uninstall . l sdk ) } F → {} }
    ^ ( __each on ms \ OtelPipe p i left → b { ^ ( otel_pipe_stop p left ) } \ OtelMetrics m i left → b { ^ ( otel_metrics_stop m left ) } )
}

// Send what there is now. T: it was sent, or given up on, within `ms`.
@ otel_flush Otel o i ms → b {
    ^ ( __each . ( arc_get [OtelImpl] . o impl ) on ms
    \ OtelPipe p i left → b { ^ ( otel_pipe_flush p left ) }
    \ OtelMetrics m i left → b { ^ ( otel_worker_flush . m worker left ) } )
}

// Stop recording, send the rest and end the exporting threads, within `ms`.
@ otel_shutdown Otel o i ms → b { ^ ( __stop . ( arc_get [OtelImpl] . o impl ) on ms ) }

// Records that did not reach a backend: the queue was full, or the backend
// did not take them.
@ otel_dropped Otel o → i {
    : OtelImpl impl ( arc_get [OtelImpl] . o impl )
    ^ + + ?? . . impl on spans { T s → ( otel_pipe_lost s ) F → 0 } ?? . . impl on metrics { T m → ( otel_metrics_lost m ) F → 0 }
    ?? . . impl on logs { T l → ( otel_pipe_lost l ) F → 0 }
}
