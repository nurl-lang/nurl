// otel/config.nu — the SDK's configuration, from the environment variables
// every OpenTelemetry SDK reads
// (opentelemetry.io/docs/specs/otel/configuration/sdk-environment-variables).
//
//   : ~ OtelConfig c ( otel_config `checkout` )   // what the environment says
//   = . c sample_ratio 0.1                        // and what the program does
//   : Otel _otel ( otel_start_with c )
//
// A value that cannot be read is reported and left at its default: telemetry
// that is set up wrongly never stops a program.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/semconv.nu`
$ `stdlib/std/span_data.nu`
$ `stdlib/std/url.nu`
$ `view.nu`

: | OtelSampler {
    OtelAlwaysOn OtelAlwaysOff OtelRatio
    OtelOwnSampler ( Arc ( @ TraceSampleAnswer TraceSampleAsk ) )  // otel_own_sampler's
}

: | OtelExporter { OtelExporterOtlp OtelExporterNone }

: | OtlpProtocol { OtlpHttpProtobuf OtlpHttpJson OtlpGrpcProtobuf }

// Where one signal goes, and how.
: OtlpTarget {
    String endpoint  // the whole URL; for gRPC what is after the host does not count
    ( Vec Header ) headers
    i timeout_ms  // one batch, every retry included
    b gzip
    OtlpProtocol protocol
}

// How ended spans or log records are gathered.
// `delay_ms`: how long a record may wait for others; 0: each is sent at once.
: OtelBatchConfig { i queue i batch i delay_ms i timeout_ms }

// Sums since the start, or since the last time: OtelDelta for counters and
// histograms, OtelLowMemory for those of them that no callback is asked for.
: | OtelTemporality { OtelCumulative OtelDelta OtelLowMemory }

: OtelLogLimits { i attrs i chars }  // chars -1: any number

: OtelConfig {
    b disabled
    OtelAttrs resource  // service.name among them
    OtelSampler sampler
    b parent_based  // a caller's decision is followed
    f sample_ratio
    TraceLimits span_limits
    OtelExporter traces
    OtelBatchConfig spans
    OtlpTarget traces_to
    OtelExporter metrics
    OtlpTarget metrics_to
    i metric_interval_ms
    i metric_timeout_ms
    i metric_batch  // most data points in one request; 0: as many as fit
    OtelTemporality temporality
    b exponential_histograms
    i series_max  // most series of one instrument
    ( Vec OtelView ) views
    OtelExporter logs_exporter
    OtelBatchConfig logs
    OtlpTarget logs_to
    OtelLogLimits log_limits
    b trace_crosses  // traces go from service to service
    b baggage_crosses  // …and baggage (stdlib/std/baggage.nu)
    i shutdown_ms  // the longest an ending program waits for the last export
}

// ── reading one variable ───────────────────────────────────────────

@ __env s name → String { ^ ?? ( env_get name ) { T v → ( string_trim v ) F → ( string_new ) } }

@ __env_bad s name String value → v {
    ( log_warnf2 `otel: {}={} is not a value it can have; ignored` name ( string_data value ) )
}

// A set variable's whole number of at least `least`; `dflt` for one that is
// empty, or not that.
@ otel_env_whole s name i least i dflt → i {
    : String v ( __env name )
    ? == 0 ( string_len v ) { ^ dflt } {}
    ?? ( string_to_int v ) {
        T n → { ? >= n least { ^ n } {} }
        F _ → {}
    }
    ( __env_bad name v )
    ^ dflt
}

@ __env_true s name → b {
    : String v ( string_to_lower ( __env name ) )
    ? != 0 ( nurl_str_eq ( string_data v ) `true` ) { ^ T } {}
    ? & > ( string_len v ) 0 == 0 ( nurl_str_eq ( string_data v ) `false` ) { ( __env_bad name v ) } {}
    ^ F
}

@ __env_ratio s name f dflt → f {
    : String v ( __env name )
    ? == 0 ( string_len v ) { ^ dflt } {}
    ?? ( string_to_float v ) {
        T x → { ? & >= x 0.0 <= x 1.0 { ^ x } {} }
        F → {}
    }
    ( __env_bad name v )
    ^ dflt
}

// `key1=value1,key2=value2`, percent-encoded. F: malformed, all of it.
@ otel_env_pairs s text → ?( Vec Header ) {
    : ( Vec Header ) out ( vec_new [Header] )
    : ( Vec String ) parts ( string_split ( string_from text ) `,` )
    ~ p parts {
        : String part ( string_trim p )
        ? > ( string_len part ) 0 {
            : i eq ?? ( string_index_of part `=` ) { T at → at F → 0 }
            ? == eq 0 { ^ @ ?( Vec Header ) { F } } {}
            : String name ( string_trim ( string_substr part 0 eq ) )
            : String value ( string_trim ( string_substr part + eq 1 - - ( string_len part ) eq 1 ) )
            ( vec_push [Header] out @ Header { ( url_percent_decode ( string_data name ) ) ( url_percent_decode ( string_data value ) ) } )
        } {}
    }
    ^ @ ?( Vec Header ) { T out }
}

// A variable for one signal, or the one for all: `OTEL_EXPORTER_OTLP_` and
// `TRACES_` and `TIMEOUT`, then without the middle.
@ __env_signal s signal s what → String {
    : String own ( __env ( string_data ( string_concat ( string_from `OTEL_EXPORTER_OTLP_` ) ( string_concat ( string_from signal ) ( string_from what ) ) ) ) )
    ? > ( string_len own ) 0 { ^ own } {}
    ^ ( __env ( string_data ( string_concat ( string_from `OTEL_EXPORTER_OTLP_` ) ( string_from what ) ) ) )
}

// ── the parts ──────────────────────────────────────────────────────

// `path` is added to the address for all signals; one signal's own is used
// as it is. For gRPC there is no path, and an address without a scheme is
// allowed: OTEL_EXPORTER_OTLP_INSECURE says which one it has.
@ __endpoint s signal s path b grpc → String {
    ? grpc {
        : String to ( __env_signal signal `ENDPOINT` )
        ? == 0 ( string_len to ) { ^ ( string_from `http://localhost:4317` ) } {}
        ? ( string_contains to `://` ) { ^ to } {}
        : b clear != 0 ( nurl_str_eq ( string_data ( string_to_lower ( __env_signal signal `INSECURE` ) ) ) `true` )
        ^ ( string_concat ( string_from ? clear `http://` `https://` ) to )
    } {}
    : String own ( __env ( string_data ( string_concat ( string_from `OTEL_EXPORTER_OTLP_` ) ( string_concat ( string_from signal ) ( string_from `ENDPOINT` ) ) ) ) )
    ? > ( string_len own ) 0 { ^ own } {}
    : ~ String base ( __env `OTEL_EXPORTER_OTLP_ENDPOINT` )
    ? == 0 ( string_len base ) { = base ( string_from `http://localhost:4318` ) } {}
    // (It is the path's end that `path` goes to, and not a query's.)
    : i n ( string_len base )
    : ~ i query 0
    ~ && < query n && != ( string_get base query ) 63 != ( string_get base query ) 35 { = query + query 1 }
    : String url ( string_substr base 0 query )
    ? ! ( string_ends_with url `/` ) { ( string_push_char url 47 ) } {}
    ( string_push_str url path )
    ( string_push_str url ( string_data ( string_substr base query - n query ) ) )
    ^ url
}

// What this package has no support for is said, not passed over.
@ __unsupported s signal s what → v {
    ? > ( string_len ( __env_signal signal what ) ) 0 {
        ( log_warnf1 `otel: OTEL_EXPORTER_OTLP_{} is not supported; ignored` what )
    } {}
}

@ __protocol s signal → OtlpProtocol {
    : String v ( __env_signal signal `PROTOCOL` )
    ? != 0 ( nurl_str_eq ( string_data v ) `http/json` ) { ^ @ OtlpProtocol { OtlpHttpJson } } {}
    ? != 0 ( nurl_str_eq ( string_data v ) `grpc` ) { ^ @ OtlpProtocol { OtlpGrpcProtobuf } } {}
    ? & > ( string_len v ) 0 == 0 ( nurl_str_eq ( string_data v ) `http/protobuf` ) {
        ( log_warnf1 `otel: the OTLP protocol {} is not one this package speaks; http/protobuf is used` ( string_data v ) )
    } {}
    ^ @ OtlpProtocol { OtlpHttpProtobuf }
}

// `signal`: TRACES_, METRICS_ or LOGS_.
@ otlp_target s signal s path → OtlpTarget {
    : OtlpProtocol protocol ( __protocol signal )
    ( __unsupported signal `CERTIFICATE` )
    ( __unsupported signal `CLIENT_KEY` )
    ( __unsupported signal `CLIENT_CERTIFICATE` )
    : String headers ( __env_signal signal `HEADERS` )
    : String compression ( __env_signal signal `COMPRESSION` )
    : String timeout ( __env_signal signal `TIMEOUT` )
    ^ @ OtlpTarget {
        ( __endpoint signal path ?? protocol { OtlpGrpcProtobuf → T _ → F } )
        ?? ( otel_env_pairs ( string_data headers ) ) {
            T pairs → pairs
            // The value may be a secret: only its name is said.
            F → { ( log_warn `otel: OTEL_EXPORTER_OTLP_HEADERS is not a list of name=value; ignored` ) ( vec_new [Header] ) }
        }
        ( __timeout_ms timeout )
        ( __gzip compression )
        protocol
    }
}

@ __timeout_ms String timeout → i {
    ?? ( string_to_int timeout ) { T ms → { ? > ms 0 { ^ ms } {} } F _ → {} }
    ? > ( string_len timeout ) 0 { ( __env_bad `OTEL_EXPORTER_OTLP_TIMEOUT` timeout ) } {}
    ^ 10000
}

@ __gzip String compression → b {
    ? != 0 ( nurl_str_eq ( string_data compression ) `gzip` ) { ^ T } {}
    ? & > ( string_len compression ) 0 == 0 ( nurl_str_eq ( string_data compression ) `none` ) {
        ( __env_bad `OTEL_EXPORTER_OTLP_COMPRESSION` compression )
    } {}
    ^ F
}

@ __batch_config s prefix i delay_ms → OtelBatchConfig {
    : String p ( string_from prefix )
    : i queue ( otel_env_whole ( string_data ( string_concat p ( string_from `MAX_QUEUE_SIZE` ) ) ) 1 2048 )
    : i batch ( otel_env_whole ( string_data ( string_concat p ( string_from `MAX_EXPORT_BATCH_SIZE` ) ) ) 1 512 )
    ^ @ OtelBatchConfig {
        queue
        ? <= batch queue batch queue
        ( otel_env_whole ( string_data ( string_concat p ( string_from `SCHEDULE_DELAY` ) ) ) 0 delay_ms )
        ( otel_env_whole ( string_data ( string_concat p ( string_from `EXPORT_TIMEOUT` ) ) ) 1 30000 )
    }
}

// (0 is a limit; -1, the default of a length, is none.)
@ __span_limits → TraceLimits {
    : i count ( otel_env_whole `OTEL_ATTRIBUTE_COUNT_LIMIT` 0 128 )
    : i chars ( otel_env_whole `OTEL_ATTRIBUTE_VALUE_LENGTH_LIMIT` 0 -1 )
    ^ @ TraceLimits {
        ( otel_env_whole `OTEL_SPAN_ATTRIBUTE_COUNT_LIMIT` 0 count )
        ( otel_env_whole `OTEL_SPAN_ATTRIBUTE_VALUE_LENGTH_LIMIT` 0 chars )
        ( otel_env_whole `OTEL_SPAN_EVENT_COUNT_LIMIT` 0 128 )
        ( otel_env_whole `OTEL_SPAN_LINK_COUNT_LIMIT` 0 128 )
        ( otel_env_whole `OTEL_EVENT_ATTRIBUTE_COUNT_LIMIT` 0 128 )
        ( otel_env_whole `OTEL_LINK_ATTRIBUTE_COUNT_LIMIT` 0 128 )
    }
}

@ __log_limits → OtelLogLimits {
    ^ @ OtelLogLimits {
        ( otel_env_whole `OTEL_LOGRECORD_ATTRIBUTE_COUNT_LIMIT` 0 ( otel_env_whole `OTEL_ATTRIBUTE_COUNT_LIMIT` 0 128 ) )
        ( otel_env_whole `OTEL_LOGRECORD_ATTRIBUTE_VALUE_LENGTH_LIMIT` 0 ( otel_env_whole `OTEL_ATTRIBUTE_VALUE_LENGTH_LIMIT` 0 -1 ) )
    }
}

// Is `what` among OTEL_PROPAGATORS? Those of other projects are not known here.
@ __propagates s what → b {
    : String v ( string_to_lower ( __env `OTEL_PROPAGATORS` ) )
    ? == 0 ( string_len v ) { ^ T } {}
    : ( Vec String ) names ( string_split v `,` )
    ~ n names {
        : String name ( string_trim n )
        ? != 0 ( nurl_str_eq ( string_data name ) what ) { ^ T } {}
        : b known | | != 0 ( nurl_str_eq ( string_data name ) `none` ) != 0 ( nurl_str_eq ( string_data name ) `tracecontext` ) != 0 ( nurl_str_eq ( string_data name ) `baggage` )
        // (Asked for each of two, and said once.)
        ? & ! known != 0 ( nurl_str_eq what `tracecontext` ) { ( log_warnf1 `otel: the propagator {} is not one this package has; ignored` ( string_data name ) ) } {}
    }
    ^ F
}

@ __exporter s name → OtelExporter {
    : String v ( string_to_lower ( __env name ) )
    ? | == 0 ( string_len v ) != 0 ( nurl_str_eq ( string_data v ) `otlp` ) { ^ @ OtelExporter { OtelExporterOtlp } } {}
    ? == 0 ( nurl_str_eq ( string_data v ) `none` ) { ( __env_bad name v ) ^ @ OtelExporter { OtelExporterOtlp } } {}
    ^ @ OtelExporter { OtelExporterNone }
}

@ __temporality → OtelTemporality {
    : String v ( string_to_lower ( __env `OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE` ) )
    ? != 0 ( nurl_str_eq ( string_data v ) `delta` ) { ^ @ OtelTemporality { OtelDelta } } {}
    ? != 0 ( nurl_str_eq ( string_data v ) `lowmemory` ) { ^ @ OtelTemporality { OtelLowMemory } } {}
    ? & > ( string_len v ) 0 == 0 ( nurl_str_eq ( string_data v ) `cumulative` ) { ( __env_bad `OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE` v ) } {}
    ^ @ OtelTemporality { OtelCumulative }
}

@ __exponential → b {
    : String v ( string_to_lower ( __env `OTEL_EXPORTER_OTLP_METRICS_DEFAULT_HISTOGRAM_AGGREGATION` ) )
    ? != 0 ( nurl_str_eq ( string_data v ) `base2_exponential_bucket_histogram` ) { ^ T } {}
    ? & > ( string_len v ) 0 == 0 ( nurl_str_eq ( string_data v ) `explicit_bucket_histogram` ) { ( __env_bad `OTEL_EXPORTER_OTLP_METRICS_DEFAULT_HISTOGRAM_AGGREGATION` v ) } {}
    ^ F
}

@ __sampler inout OtelConfig c → v {
    : String v ( string_to_lower ( __env `OTEL_TRACES_SAMPLER` ) )
    ? == 0 ( string_len v ) { ^ } {}
    : b parent ( string_starts_with v `parentbased_` )
    : String kind ? parent ( string_substr v 12 - ( string_len v ) 12 ) ( string_clone v )
    ? != 0 ( nurl_str_eq ( string_data kind ) `always_on` ) { = . c sampler @ OtelSampler { OtelAlwaysOn } } {
        ? != 0 ( nurl_str_eq ( string_data kind ) `always_off` ) { = . c sampler @ OtelSampler { OtelAlwaysOff } } {
            ? != 0 ( nurl_str_eq ( string_data kind ) `traceidratio` ) {
                = . c sampler @ OtelSampler { OtelRatio }
                = . c sample_ratio ( __env_ratio `OTEL_TRACES_SAMPLER_ARG` 1.0 )
            } {
                ( __env_bad `OTEL_TRACES_SAMPLER` v )
                ^
            }
        }
    }
    = . c parent_based parent
}

// What the environment asks for. `service` names the program where the
// environment does not.
@ otel_config s service → OtelConfig {
    : ~ OtelConfig c @ OtelConfig {
        ( __env_true `OTEL_SDK_DISABLED` )
        ( otel_attrs )
        @ OtelSampler { OtelAlwaysOn } T 1.0
        ( __span_limits )
        ( __exporter `OTEL_TRACES_EXPORTER` )
        ( __batch_config `OTEL_BSP_` 5000 )
        ( otlp_target `TRACES_` `v1/traces` )
        ( __exporter `OTEL_METRICS_EXPORTER` )
        ( otlp_target `METRICS_` `v1/metrics` )
        ( otel_env_whole `OTEL_METRIC_EXPORT_INTERVAL` 1 60000 )
        ( otel_env_whole `OTEL_METRIC_EXPORT_TIMEOUT` 1 30000 )
        ( otel_env_whole `OTEL_METRIC_EXPORT_MAX_BATCH_SIZE` 1 0 )
        ( __temporality ) ( __exponential )
        METRIC_SERIES_MAX ( vec_new [OtelView] )
        ( __exporter `OTEL_LOGS_EXPORTER` )
        ( __batch_config `OTEL_BLRP_` 1000 )
        ( otlp_target `LOGS_` `v1/logs` )
        ( __log_limits )
        ( __propagates `tracecontext` ) ( __propagates `baggage` )
        5000
    }
    ( __sampler c )
    ( __resource_env c service )
    ^ c
}

@ __resource_env inout OtelConfig c s service → v {
    ? != 0 ( nurl_str_len service ) { ( otel_attr_str . c resource ATTR_SERVICE_NAME service ) } {}
    : String given ( __env `OTEL_RESOURCE_ATTRIBUTES` )
    ?? ( otel_env_pairs ( string_data given ) ) {
        T pairs → { ~ p pairs { ( otel_attr_str . c resource ( string_data . p name ) ( string_data . p value ) ) } }
        F → { ( __env_bad `OTEL_RESOURCE_ATTRIBUTES` given ) }
    }
    : String name ( __env `OTEL_SERVICE_NAME` )
    ? > ( string_len name ) 0 { ( otel_attr_str . c resource ATTR_SERVICE_NAME ( string_data name ) ) } {}
}
