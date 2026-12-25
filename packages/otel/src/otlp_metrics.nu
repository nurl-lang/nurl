// otel/otlp_metrics.nu — ExportMetricsServiceRequests
// (opentelemetry/proto/metrics/v1/metrics.proto) out of what a reader read.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/metric_expo.nu`
$ `stdlib/std/metric_read.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/semconv.nu`
$ `otlp.nu`
$ `otlp_http.nu`
$ `view.nu`

: OtlpMetricsRequest { ( Vec u ) bytes i points }

// ── fields ─────────────────────────────────────────────────────────

@ __put_double ( Vec u ) out i tag f x → v { ( otlp_push_fixed out tag ( f64_to_bits x ) ) }

@ __put_varint ( Vec u ) out i tag i x → v { ( otlp_push_tag_len out tag x ) }

@ __put_zigzag ( Vec u ) out i tag i x → v { ( __put_varint out tag ^^ << x 1 >> x 63 ) }

@ __put_message ( Vec u ) out i tag ( Vec u ) body → v { ( otlp_push_bytes out tag ( slice_from_vec [u] body ) ) }

@ __put_text ( Vec u ) out i tag String text → v {
    ? > ( string_len text ) 0 { ( otlp_push_bytes out tag ( string_bytes ( _text_repaired ( string_bytes text ) -1 ) ) ) } {}
}

@ __put_attrs ( Vec u ) out i tag MetricPoint p → v {
    ( _attrs_copy out ( _attrs_over ( vec_clone [u] . p attrs ) 10 OTEL_ATTRS_MAX -1 ) tag )
}

// ── points ─────────────────────────────────────────────────────────

@ __times ( Vec u ) out MetricPoint p → v {
    ( otlp_push_fixed out 17 . p start_ns )
    ( otlp_push_fixed out 25 . p time_ns )
}

@ __point ( Vec u ) out MetricShot shot MetricPoint p → v {
    : ( Vec u ) body ( vec_new [u] )
    ( __times body p )
    ? != ( metric_kind . shot metric ) METRIC_HISTOGRAM {
        ? ( metric_is_whole . shot metric ) { ( otlp_push_fixed body 49 . p n ) } { ( __put_double body 33 . p x ) }
        ( __put_attrs body 58 p )
    } {
        ( otlp_push_fixed body 33 . p count )
        ( __put_double body 41 . p x )
        ?? . p expo {
            T e → {
                ( __put_attrs body 10 p )
                ( __put_zigzag body 48 . e scale )
                ( otlp_push_fixed body 57 . e zero )
                ( __put_side body 66 . e up )
                ( __put_side body 74 . e down )
                ? . p extremes { ( __put_double body 97 . p least ) ( __put_double body 105 . p greatest ) } {}
            }
            F → {
                ( __put_attrs body 74 p )
                ( otlp_push_tag_len body 50 * 8 ( vec_len [i] . p buckets ) )
                ~ n . p buckets { ( otlp_push_word body n ) }
                : ( Vec f ) bounds ( metric_bounds . shot metric )
                ? > ( vec_len [f] bounds ) 0 {
                    ( otlp_push_tag_len body 58 * 8 ( vec_len [f] bounds ) )
                    ~ b bounds { ( otlp_push_word body ( f64_to_bits b ) ) }
                } {}
                ? . p extremes { ( __put_double body 89 . p least ) ( __put_double body 97 . p greatest ) } {}
            }
        }
    }
    ( __put_message out 10 body )
}

@ __put_side ( Vec u ) out i tag MetricExpoSide s → v {
    : ~ i first 0
    : ( Vec i ) buckets ( metric_expo_buckets s first )
    ? == 0 ( vec_len [i] buckets ) { ^ } {}
    : ( Vec u ) counts ( vec_new [u] )
    ~ n buckets { ( otlp_push_varint counts n ) }
    : ( Vec u ) body ( vec_new [u] )
    ( __put_zigzag body 8 first )
    ( __put_message body 18 counts )
    ( __put_message out tag body )
}

// ── a metric, with some of its points ──────────────────────────────

@ __metric ( Vec u ) out MetricShot shot ( Vec OtelView ) views ( Vec u ) points → v {
    : Metric m . shot metric
    : ( Vec u ) body ( vec_new [u] )
    : ~ String name ( metric_name m )
    : ~ String description ( metric_description m )
    : i at ( otel_view_of views m )
    ? >= at 0 {
        ?? . ( vec_at [OtelView] views at ) name { T x → { = name ( string_clone x ) } F → {} }
        ?? . ( vec_at [OtelView] views at ) description { T x → { = description ( string_clone x ) } F → {} }
    } {}
    ( __put_text body 10 name )
    ( __put_text body 18 description )
    ( __put_text body 26 ( metric_unit m ) )
    : ( Vec u ) data ( vec_new [u] )
    ( otlp_push data ( slice_from_vec [u] points ) )
    : i kind ( metric_kind m )
    ? == kind METRIC_GAUGE { ( __put_message body 42 data ) } {
        ( __put_varint data 16 ? . shot delta 1 2 )
        ? == kind METRIC_HISTOGRAM { ( __put_message body ? ( metric_is_exponential m ) 82 74 data ) } {
            ? == kind METRIC_COUNTER { ( __put_varint data 24 1 ) } {}
            ( __put_message body 58 data )
        }
    }
    ( __put_message out 18 body )
}

// ── requests ───────────────────────────────────────────────────────

// `shots` as requests of at most `max` points (0: any number) and about
// `max_bytes`, scope by scope.
@ otlp_metrics ( Vec MetricShot ) shots ( Vec OtelView ) views i max i max_bytes ( Vec u ) resource ( Vec ( Vec u ) ) scopes → ( Vec OtlpMetricsRequest ) {
    : ( Vec OtlpMetricsRequest ) out ( vec_new [OtlpMetricsRequest] )
    // What the request at hand has so far: whole ScopeMetrics, the metrics of
    // the scope at hand, the points of the metric at hand.
    : ~ ( Vec u ) request ( vec_new [u] )
    : ~ i count 0
    : ~ i k 0
    ~ < k ( vec_len [( Vec u )] scopes ) {
        : ~ ( Vec u ) metrics ( vec_new [u] )
        ~ shot shots {
            ? == k ( metric_scope . shot metric ) {
                : ~ ( Vec u ) points ( vec_new [u] )
                ~ p . shot points {
                    ( __point points shot p )
                    = count + count 1
                    : i size + + ( vec_len [u] request ) ( vec_len [u] metrics ) ( vec_len [u] points )
                    ? || == count max > size - max_bytes / max_bytes 16 {
                        ( __metric metrics shot views points )
                        ( __scope request metrics ( vec_at [( Vec u )] scopes k ) )
                        ( vec_push [OtlpMetricsRequest] out @ OtlpMetricsRequest { ( __request request resource ) count } )
                        = request ( vec_new [u] )
                        = metrics ( vec_new [u] )
                        = points ( vec_new [u] )
                        = count 0
                    } {}
                }
                ? > ( vec_len [u] points ) 0 { ( __metric metrics shot views points ) } {}
            } {}
        }
        ( __scope request metrics ( vec_at [( Vec u )] scopes k ) )
        = k + k 1
    }
    ? > count 0 { ( vec_push [OtlpMetricsRequest] out @ OtlpMetricsRequest { ( __request request resource ) count } ) } {}
    ^ out
}

// ScopeMetrics { scope = 1, metrics = 2 }
@ __scope ( Vec u ) request ( Vec u ) metrics ( Vec u ) scope → v {
    ? == 0 ( vec_len [u] metrics ) { ^ } {}
    ( otlp_push_tag_len request 18 + ( _wire_field_len ( vec_len [u] scope ) ) ( vec_len [u] metrics ) )
    ( __put_message request 10 scope )
    ( otlp_push request ( slice_from_vec [u] metrics ) )
}

// ResourceMetrics { resource = 1, scope_metrics = 2, schema_url = 3 }
@ __request ( Vec u ) scopes ( Vec u ) resource → ( Vec u ) {
    : i url_n ( nurl_str_len SEMCONV_SCHEMA_URL )
    : i body + + ( _wire_field_len ( vec_len [u] resource ) ) ( _wire_field_len url_n ) ( vec_len [u] scopes )
    : ( Vec u ) out ( vec_with_cap [u] ( _wire_field_len body ) )
    ( otlp_push_tag_len out 10 body )
    ( __put_message out 10 resource )
    ( otlp_push out ( slice_from_vec [u] scopes ) )
    ( otlp_push_bytes out 26 ( slice_of_str SEMCONV_SCHEMA_URL ) )
    ^ out
}
