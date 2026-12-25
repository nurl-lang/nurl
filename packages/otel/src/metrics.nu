// otel/metrics.nu — the program's numbers (stdlib/std/metric.nu), collected
// every so often and sent to a backend.

$ `stdlib/core/mem.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/metric_read.nu`
$ `stdlib/std/thread.nu`
$ `bell.nu`
$ `config.nu`
$ `otlp_metrics.nu`
$ `out.nu`
$ `view.nu`
$ `way.nu`
$ `worker.nu`

: OtelMetrics { OtelWorker worker OtelOut out MetricReader reader ( Vec OtelView ) views i batch }

// ── names ──────────────────────────────────────────────────────────

// An instrument is asked about once, as it is first wanted. Two that differ
// and have one name, or a name no backend may take, is a mistake to be told.
@ __check_name Metric m ( Locked ( Vec String ) ) seen → v {
    : String name ( metric_name m )
    ? ! ( _metric_name_ok ( string_bytes name ) ) {
        ( log_warnf1 `otel: a metric's name should be a letter and then at most 254 letters, digits, _ . - and /: {}` ( string_data name ) )
    } {}
    : String key ( string_to_lower ( string_clone name ) )
    ( string_push_char key 32 )
    ( string_push_int key ( metric_scope m ) )
    : b twice ( locked_apply [( Vec String ) b] seen \ inout ( Vec String ) all → b {
        ~ s all { ? ( string_eq s key ) { ^ T } {} }
        ( vec_push [String] all ( string_clone key ) )
        ^ F
    } )
    ? twice { ( log_warnf1 `otel: two metrics that differ in kind or unit are both called {}` ( string_data name ) ) } {}
}

@ _metric_name_ok ( Slice u ) name → b {
    ? || == . name len 0 > . name len 255 { ^ F } {}
    : ~ i k 0
    ~ < k . name len {
        : i c ( slice_byte name k )
        : i low | c 32
        : b letter && >= low 97 <= low 122
        : b other && >= c 45 <= c 57
        ? letter {} { ? && > k 0 || other == c 95 {} { ^ F } }
        = k + k 1
    }
    ^ T
}

// ── the signal ─────────────────────────────────────────────────────

@ otel_metrics_start OtelConfig c → ?OtelMetrics {
    : ( Vec OtelView ) views ( mem_dup . c views )
    : b exponential . c exponential_histograms
    : i series_max . c series_max
    : ( Locked ( Vec String ) ) seen ( locked_new [( Vec String )] ( vec_new [String] ) )
    ? ! ( metric_collect_on \ Metric m → MetricPlan { ( __check_name m seen ) ^ ( otel_metric_plan m views exponential series_max ) } ) {
        ( log_warn `otel: another part of the program decided first how metrics are kept; its views are used` )
    } {}
    : OtelMetrics s @ OtelMetrics {
        ( otel_worker_new ( otel_bell_new ) . c metric_interval_ms )
        ( otel_out_new `data points` `Metrics` . c metrics_to . c metric_timeout_ms c )
        ?? . c temporality {
            OtelCumulative → ( metric_reader F F )
            OtelDelta → ( metric_reader T T )
            OtelLowMemory → ( metric_reader T F )
        }
        ( mem_dup . c views )
        . c metric_batch
    }
    ? ! ( otel_worker_start ( mem_dup . s worker ) \ → b { ^ F } \ → ( @ v ) { : OtlpWay way ( otel_out_way . s out ) ^ \ → v { ( __export_metrics s way ) } } ) { ^ @ ?OtelMetrics { F } } {}
    ^ @ ?OtelMetrics { T s }
}

@ otel_metrics_stop OtelMetrics s i ms → b { ^ ( otel_worker_stop . s worker ms ) }

@ otel_metrics_lost OtelMetrics s → i { ^ ( atomic_load . . s out lost ) }

@ __export_metrics OtelMetrics s OtlpWay way → v {
    : ( Vec MetricShot ) shots ( metric_read . s reader )
    : ( Vec ( Vec u ) ) scopes ( otel_scope_messages )
    : ( Vec OtlpMetricsRequest ) requests ( otlp_metrics shots . s views . s batch ( otlp_max_request . . s out to ) . . s out resource scopes )
    ~ r requests {
        : ( Vec ( Slice u ) ) whole ( vec_new [( Slice u )] )
        ( vec_push [( Slice u )] whole ( slice_from_vec [u] . r bytes ) )
        : b _all ( otel_out_send . s out way . s worker whole . r points )
    }
}
