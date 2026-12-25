// stdlib/ext/prometheus.nu — the numbers of stdlib/std/metric.nu for Prometheus
// to scrape: its text format, 0.0.4, or OpenMetrics 1.0 for who asks for that.
//
//   ( prometheus_start )        // at the start of the program: keep numbers
//   ( router_get r `/metrics` \ HttpRequest req Params p → HttpResponse { ^ ( prometheus_handler req ) } )
//
//   ( prometheus_start )             → v
//   ( prometheus_handler req )       → HttpResponse   what a scrape is answered
//   ( prometheus_text openmetrics )  → String         the text alone
//   ( prometheus_target attrs )      → v              what the program is, told as target_info
//
// Names follow OpenTelemetry's rules for Prometheus
// (opentelemetry.io/docs/specs/otel/compatibility/prometheus_and_openmetrics):
// `http.server.request.duration` in seconds is
// http_server_request_duration_seconds, a counter ends in _total, and a
// library's name and version are labels.
//
// An exponential histogram has no buckets in either format: its count and sum
// are there. (stdlib/ext/prometheus.nu keeps histograms with bounds, unless
// packages/otel is asked for the other kind.)

$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/metric_read.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otel_attrs_text.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/thread.nu`

: PrometheusState { MetricReader reader OtelAttrs target }

@ __prometheus_new → ( Locked PrometheusState ) {
    ^ ( locked_new [PrometheusState] @ PrometheusState { ( metric_reader F F ) ( otel_attrs ) } )
}

: ( Locked PrometheusState ) g_prometheus ( __prometheus_new )
: ~ b g_prometheus_told F

@ prometheus_start → v {
    ? ! ( http_telemetry_on ) { ( log_warn `prometheus: another listener has the HTTP servers and clients; their requests are not measured` ) } {}
    : b _first ( metric_collect_on \ Metric m → MetricPlan { ^ ( metric_plan_default m ) } )
}

@ prometheus_target OtelAttrs a → v {
    ( locked_update [PrometheusState] g_prometheus \ inout PrometheusState s → v { = . s target ( mem_dup a ) } )
}

// ── names ──────────────────────────────────────────────────────────

// `name` with every character Prometheus does not take an underscore, never
// two in a row; a digit in front gets one before it. `colons`: they are
// allowed in a metric's name, not in a label's.
@ __clean ( Slice u ) name b colons → String {
    : String out ( string_with_cap + . name len 1 )
    : ~ i k 0
    ~ < k . name len {
        : i c ( slice_byte name k )
        : b digit & >= c 48 <= c 57
        : b ok | | | & >= c 97 <= c 122 & >= c 65 <= c 90 digit & colons == c 58
        ? & digit == k 0 { ( string_push_char out 95 ) } {}
        ? ok { ( string_push_char out c ) } {
            ? | == ( string_len out ) 0 != 95 ( string_get out - ( string_len out ) 1 ) { ( string_push_char out 95 ) } {}
        }
        = k + k 1
    }
    ^ out
}

// A UCUM unit in Prometheus' words, empty for one that says nothing there:
// `s` is seconds, `{request}/s` is per_second.
@ __unit_words String unit → String {
    : String plain ( string_new )
    : ~ i deep 0
    : ( Slice u ) u ( string_bytes unit )
    : ~ i k 0
    ~ < k . u len {
        : i c ( slice_byte u k )
        ? == c 123 { = deep + deep 1 } { ? == c 125 { = deep - deep 1 } { ? == deep 0 { ( string_push_char plain c ) } {} } }
        = k + k 1
    }
    ?? ( string_index_of plain `/` ) {
        T at → {
            : String out ( __unit_word ( string_data ( string_substr plain 0 at ) ) )
            : String per ( string_substr plain + at 1 - - ( string_len plain ) at 1 )
            ? > ( string_len per ) 0 {
                ? > ( string_len out ) 0 { ( string_push_char out 95 ) } {}
                ( string_push_str out `per_` )
                ( string_append out ( __per_word ( string_data per ) ) )
            } {}
            ^ out
        }
        F → { ^ ( __unit_word ( string_data plain ) ) }
    }
}

@ __word_of s unit s table → String {
    : ( Vec String ) pairs ( string_split ( string_from table ) ` ` )
    : ~ i k 0
    ~ < k ( vec_len [String] pairs ) {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] pairs k ) ) unit ) { ^ ( string_clone ( vec_at [String] pairs + k 1 ) ) } {}
        = k + k 2
    }
    ^ ( __clean ( slice_of_str unit ) T )
}

@ __unit_word s unit → String {
    ? != 0 ( nurl_str_eq unit `1` ) { ^ ( string_new ) } {}
    ^ ( __word_of unit `d days h hours min minutes s seconds ms milliseconds us microseconds ns nanoseconds By bytes KiBy kibibytes MiBy mebibytes GiBy gibibytes TiBy tebibytes kBy kilobytes MBy megabytes GBy gigabytes TBy terabytes m meters V volts A amperes J joules W watts g grams Cel celsius Hz hertz % percent` )
}

@ __per_word s unit → String {
    ^ ( __word_of unit `s second min minute h hour d day w week mo month y year` )
}

@ __ends_with String name String word → b { ^ ( string_ends_with name ( string_data word ) ) }

// A metric's name there, without `_total`.
@ __family_name Metric m String unit → String {
    : String own ( metric_name m )
    : ~ String name ( __clean ( string_bytes own ) T )
    : i kind ( metric_kind m )
    ? & == kind METRIC_COUNTER ( string_ends_with name `_total` ) { = name ( string_substr name 0 - ( string_len name ) 6 ) } {}
    : String ratio ( string_from ? & == kind METRIC_GAUGE ( string_eq ( metric_unit m ) ( string_from `1` ) ) `ratio` `` )
    : String word ? > ( string_len ratio ) 0 ratio ( string_clone unit )
    ? & > ( string_len word ) 0 ! ( __ends_with name word ) {
        ( string_push_char name 95 )
        ( string_append name word )
    } {}
    ^ name
}

// ── labels ─────────────────────────────────────────────────────────

: Label { String name String value }

@ __labels ( Slice u ) attrs → ( Vec Label ) {
    : ( Vec Label ) out ( vec_new [Label] )
    // (They come by key, so values that meet under one name do too.)
    ( _attrs_each attrs \ ( Slice u ) key ( Slice u ) any → v {
        : String value ( _any_text any )
        : String name ( __clean key F )
        : ~ i at -1
        : ~ i k 0
        ~ < k ( vec_len [Label] out ) {
            ? ( string_eq . ( vec_at [Label] out k ) name name ) { = at k } {}
            = k + k 1
        }
        ? < at 0 { ( vec_push [Label] out @ Label { name value } ) } {
            : String both ( string_clone . ( vec_at [Label] out at ) value )
            ( string_push_char both 59 )
            ( string_append both value )
            ( vec_put [Label] out at @ Label { name both } )
        }
    } )
    ^ out
}

// `text` with `\`, a line's end, and in a label `"`, escaped.
@ __escaped String text b quote → String {
    : String out ( string_with_cap ( string_len text ) )
    : ( Slice u ) t ( string_bytes text )
    : ~ i k 0
    ~ < k . t len {
        : i c ( slice_byte t k )
        ? == c 92 { ( string_push_str out `\\\\` ) } {
            ? == c 10 { ( string_push_str out `\\n` ) } {
                ? & quote == c 34 { ( string_push_str out `\\"` ) } { ( string_push_char out c ) }
            }
        }
        = k + k 1
    }
    ^ out
}

@ __push_labels String out ( Vec Label ) labels s le → v {
    ? & == 0 ( vec_len [Label] labels ) == 0 ( nurl_str_len le ) { ^ } {}
    ( string_push_char out 123 )
    : ~ b more F
    ~ l labels {
        ? more { ( string_push_char out 44 ) } {}
        ( string_append out . l name )
        ( string_push_str out `="` )
        ( string_append out ( __escaped . l value T ) )
        ( string_push_char out 34 )
        = more T
    }
    ? != 0 ( nurl_str_len le ) {
        ? more { ( string_push_char out 44 ) } {}
        ( string_push_str out `le="` )
        ( string_push_str out le )
        ( string_push_char out 34 )
    } {}
    ( string_push_char out 125 )
}

// ── values ─────────────────────────────────────────────────────────

// A number as both formats read it: +Inf, -Inf, NaN, and `1.0` for one.
@ __number f x → String {
    ? != x x { ^ ( string_from `NaN` ) } {}
    ? == x ( float_inf ) { ^ ( string_from `+Inf` ) } {}
    ? == x - 0.0 ( float_inf ) { ^ ( string_from `-Inf` ) } {}
    : String t ( string_from ( float_to_string x ) )
    ? & & ! ( string_contains t `.` ) ! ( string_contains t `e` ) ! ( string_contains t `E` ) { ( string_push_str t `.0` ) } {}
    ^ t
}

@ __sample String out String name s suffix ( Vec Label ) labels s le String value → v {
    ( string_append out name )
    ( string_push_str out suffix )
    ( __push_labels out labels le )
    ( string_push_char out 32 )
    ( string_append out value )
    ( string_push_char out 10 )
}

@ __whole i n → String { ^ ( string_from ( nurl_str_int n ) ) }

@ __point_text String out String name MetricShot shot MetricPoint p ( Vec Label ) labels b openmetrics → v {
    : i kind ( metric_kind . shot metric )
    ? != kind METRIC_HISTOGRAM {
        ( __sample out name ? == kind METRIC_COUNTER `_total` `` labels `` ? ( metric_is_whole . shot metric ) ( __whole . p n ) ( __number . p x ) )
        ^
    } {}
    : ( Vec f ) bounds ( metric_bounds . shot metric )
    : ~ i below 0
    : ~ i k 0
    ~ < k - ( vec_len [i] . p buckets ) 1 {
        = below + below ( vec_at [i] . p buckets k )
        ( __sample out name `_bucket` labels ( string_data ( __number ( vec_at [f] bounds k ) ) ) ( __whole below ) )
        = k + k 1
    }
    ( __sample out name `_bucket` labels `+Inf` ( __whole . p count ) )
    // (Where a value may be below zero the sum may fall, and OpenMetrics has
    // none then, nor a count.)
    ? & openmetrics & > ( vec_len [f] bounds ) 0 < ( vec_at [f] bounds 0 ) 0.0 { ^ } {}
    ( __sample out name `_sum` labels `` ( __number . p x ) )
    ( __sample out name `_count` labels `` ( __whole . p count ) )
}

// ── families ───────────────────────────────────────────────────────

// Metrics of two libraries may have one name there: they are one family.
: Family { String name i kind String unit String help String samples }

@ __add_family ( Vec Family ) all sink Family f → v {
    : ~ i k 0
    ~ < k ( vec_len [Family] all ) {
        : Family there ( vec_at [Family] all k )
        ? ( string_eq . there name . f name ) {
            // (Of another type, it cannot be told apart: it is left out, and
            // that is said once.)
            ? == . there kind . f kind { ( string_append . there samples . f samples ) } {
                ? ! g_prometheus_told { ( log_warnf1 `prometheus: two metrics of different kinds are both called {} there; the second is left out` ( string_data . f name ) ) } {}
                = g_prometheus_told T
            }
            ^
        } {}
        = k + k 1
    }
    ( vec_push [Family] all f )
}

@ prometheus_text b openmetrics → String {
    ( prometheus_start )
    : PrometheusState state ( locked_get [PrometheusState] g_prometheus )
    : ( Vec OtelScope ) scopes ( otel_scopes )
    : ( Vec Family ) families ( vec_new [Family] )
    : ( Vec MetricShot ) shots ( metric_read . state reader )
    ~ shot shots {
        ? > ( vec_len [MetricPoint] . shot points ) 0 {
            : String unit ( __unit_words ( metric_unit . shot metric ) )
            : String name ( __family_name . shot metric unit )
            : String samples ( string_new )
            : OtelScope scope ( vec_at [OtelScope] scopes ( metric_scope . shot metric ) )
            ~ p . shot points {
                : ( Vec Label ) labels ( __labels ( slice_from_vec [u] . p attrs ) )
                ( __scope_label labels `otel_scope_name` . scope name )
                ( __scope_label labels `otel_scope_version` . scope version )
                ( __point_text samples name shot p labels openmetrics )
            }
            ( __add_family families @ Family { name ( metric_kind . shot metric ) unit ( metric_description . shot metric ) samples } )
        } {}
    }
    : String out ( string_with_cap 4096 )
    ( __target_info out ( slice_from_vec [u] . . state target bytes ) openmetrics )
    ~ f families { ( __family_text out f openmetrics ) }
    ? openmetrics { ( string_push_str out `# EOF\n` ) } {}
    ^ out
}

@ __scope_label ( Vec Label ) labels s name String value → v {
    ? > ( string_len value ) 0 { ( vec_push [Label] labels @ Label { ( string_from name ) ( string_clone value ) } ) } {}
}

@ __comment String out s word String name s suffix String text → v {
    ( string_push_str out `# ` )
    ( string_push_str out word )
    ( string_push_char out 32 )
    ( string_append out name )
    ( string_push_str out suffix )
    ( string_push_char out 32 )
    ( string_append out text )
    ( string_push_char out 10 )
}

@ __family_text String out Family f b openmetrics → v {
    : b counter == . f kind METRIC_COUNTER
    // (OpenMetrics names the family, the older format the sample.)
    : s suffix ? & counter ! openmetrics `_total` ``
    ? > ( string_len . f help ) 0 { ( __comment out `HELP` . f name suffix ( __escaped . f help openmetrics ) ) } {}
    ( __comment out `TYPE` . f name suffix ( string_from ? counter `counter` ? == . f kind METRIC_HISTOGRAM `histogram` `gauge` ) )
    ? & & openmetrics > ( string_len . f unit ) 0 ( __ends_with . f name . f unit ) { ( __comment out `UNIT` . f name `` . f unit ) } {}
    ( string_append out . f samples )
}

@ __target_info String out ( Slice u ) attrs b openmetrics → v {
    ? == . attrs len 0 { ^ } {}
    : String name ( string_from `target` )
    : s suffix ? openmetrics `` `_info`
    ( __comment out `HELP` name suffix ( string_from `Target metadata` ) )
    ( __comment out `TYPE` name suffix ( string_from ? openmetrics `info` `gauge` ) )
    ( __sample out name `_info` ( __labels attrs ) `` ( string_from `1` ) )
}

// ── a scrape ───────────────────────────────────────────────────────

@ prometheus_handler HttpRequest req → HttpResponse {
    : b openmetrics ?? ( header_get . req headers `Accept` ) { T a → ( string_contains a `application/openmetrics-text` ) F _ → F }
    : HttpResponse r ( response_text 200 ( string_data ( prometheus_text openmetrics ) ) )
    ( response_set_header r `Content-Type` ? openmetrics `application/openmetrics-text; version=1.0.0; charset=utf-8` `text/plain; version=0.0.4; charset=utf-8` )
    ^ r
}
