// metrics.nu — measures what a script says (tests/test_metrics.py writes it, and
// gives the same one to OpenTelemetry's own SDK):
//
//   metrics SCRIPT [views]
//
//   new KIND NAME UNIT [BOUND,BOUND,…]     an instrument, by its place: 0, 1, …
//   at N VALUE [KEY=VALUE,…]               a measurement; of an observed one,
//                                          what its callback says next time
//   collect
//   scrape                                 prints what Prometheus would get,
//                                          in both formats

$ `deps/otel/src/otel.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/prometheus.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/thread.nu`

: Said { String value String attrs }

: Made { Metric m String kind ( Locked ( Vec Said ) ) said }

@ attrs_of String text → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    ? == 0 ( string_len text ) { ^ a } {}
    : ( Vec String ) parts ( string_split text `,` )
    ~ p parts {
        : ( Vec String ) kv ( string_split p `=` )
        ( otel_attr_str a ( string_data ( vec_at [String] kv 0 ) ) ( string_data ( vec_at [String] kv 1 ) ) )
    }
    ^ a
}

@ number String s → f { ^ ?? ( string_to_float s ) { T x → x F → 0.0 } }

@ whole String s → i { ^ ?? ( string_to_int s ) { T n → n F _ → 0 } }

@ tell MetricObserver o ( Locked ( Vec Said ) ) said b doubles → v {
    : ( Vec Said ) all ( locked_get [( Vec Said )] said )
    ~ s all {
        ? doubles { ( metric_observe_f o ( number . s value ) ( attrs_of . s attrs ) ) } { ( metric_observe o ( whole . s value ) ( attrs_of . s attrs ) ) }
    }
}

@ make ( Vec String ) w → Made {
    : String kind ( string_clone ( vec_at [String] w 1 ) )
    : s k ( string_data kind )
    : s name ( string_data ( vec_at [String] w 2 ) )
    : s unit ( string_data ( vec_at [String] w 3 ) )
    : ( Locked ( Vec Said ) ) said ( locked_new [( Vec Said )] ( vec_new [Said] ) )
    : ( Vec f ) bounds ( vec_new [f] )
    ? > ( vec_len [String] w ) 4 {
        : ( Vec String ) bs ( string_split ( vec_at [String] w 4 ) `,` )
        ~ b bs { ( vec_push [f] bounds ( number b ) ) }
    } {}
    : i scope ( otel_scope `a library` `1.2` )
    : Metric m ? != 0 ( nurl_str_eq k `counter` ) ( metric_counter 0 name unit `counts` )
    ? != 0 ( nurl_str_eq k `counter_f` ) ( metric_counter_f scope name unit `` )
    ? != 0 ( nurl_str_eq k `up_down` ) ( metric_up_down 0 name unit `` )
    ? != 0 ( nurl_str_eq k `gauge` ) ( metric_gauge scope name unit `` )
    ? != 0 ( nurl_str_eq k `observe_counter` ) ( metric_observe_counter 0 name unit `` \ MetricObserver o → v { ( tell o said F ) } )
    ? != 0 ( nurl_str_eq k `observe_up_down` ) ( metric_observe_up_down 0 name unit `` \ MetricObserver o → v { ( tell o said F ) } )
    ? != 0 ( nurl_str_eq k `observe_gauge` ) ( metric_observe_gauge scope name unit `` \ MetricObserver o → v { ( tell o said T ) } )
    ? > ( vec_len [f] bounds ) 0 ( metric_histogram_with 0 name unit `` bounds ) ( metric_histogram 0 name unit `` )
    ^ @ Made { m kind said }
}

@ measure Made x String value String attrs → v {
    ? ( string_starts_with . x kind `observe` ) {
        ( locked_update [( Vec Said )] . x said \ inout ( Vec Said ) v → v { ( vec_push [Said] v @ Said { ( string_clone value ) ( string_clone attrs ) } ) } )
        ^
    } {}
    : s k ( string_data . x kind )
    : b none == 0 ( string_len attrs )
    ? | != 0 ( nurl_str_eq k `counter` ) != 0 ( nurl_str_eq k `up_down` ) {
        ? none { ( metric_add . x m ( whole value ) ) } { ( metric_add_with . x m ( whole value ) ( attrs_of attrs ) ) }
    } {
        ? != 0 ( nurl_str_eq k `counter_f` ) {
            ? none { ( metric_add_f . x m ( number value ) ) } { ( metric_add_f_with . x m ( number value ) ( attrs_of attrs ) ) }
        } {
            ? != 0 ( nurl_str_eq k `gauge` ) {
                ? none { ( metric_set_f . x m ( number value ) ) } { ( metric_set_f_with . x m ( number value ) ( attrs_of attrs ) ) }
            } {
                ? none { ( metric_record . x m ( number value ) ) } { ( metric_record_with . x m ( number value ) ( attrs_of attrs ) ) }
            }
        }
    }
}

@ views inout OtelConfig c → v {
    : ~ OtelView a ( otel_view `One.X` )
    : ( Vec String ) keys ( vec_new [String] )
    ( vec_push [String] keys ( string_from `b` ) )
    = . a keys @ ?( Vec String ) { T keys }
    = . a name @ ?String { T ( string_from `first.one` ) }
    = . a description @ ?String { T ( string_from `renamed` ) }
    ( vec_push [OtelView] . c views a )
    : ~ OtelView gone ( otel_view `*.?wo` )
    = . gone keep @ OtelKeep { OtelKeepNot }
    ( vec_push [OtelView] . c views gone )
    : ~ OtelView fine ( otel_view `three.x` )
    = . fine keep @ OtelKeep { OtelKeepExponential }
    = . fine series_max 3
    ( vec_push [OtelView] . c views fine )
}

@ main → i {
    : ~ OtelConfig c ( otel_config `metrics` )
    ? > ( string_len ( env_arg 2 ) ) 0 { ( views c ) } {}
    : Otel otel ( otel_start_with c )
    : ( Vec Made ) made ( vec_new [Made] )
    : String script ?? ( read_file ( string_data ( env_arg 1 ) ) ) { T t → t F _ → { ^ 2 } }
    : ( Vec String ) lines ( string_split script `\n` )
    ~ line lines {
        : ( Vec String ) w ( string_split line ` ` )
        : s what ( string_data ( vec_at [String] w 0 ) )
        ? != 0 ( nurl_str_eq what `new` ) { ( vec_push [Made] made ( make w ) ) } {}
        ? != 0 ( nurl_str_eq what `at` ) {
            : Made x ( vec_at [Made] made ( whole ( vec_at [String] w 1 ) ) )
            ( measure x ( vec_at [String] w 2 ) ? > ( vec_len [String] w ) 3 ( string_clone ( vec_at [String] w 3 ) ) ( string_new ) )
        } {}
        ? != 0 ( nurl_str_eq what `scrape` ) {
            ( nurl_print ( string_data ( prometheus_text F ) ) )
            ( nurl_println `|` )
            ( nurl_print ( string_data ( prometheus_text T ) ) )
        } {}
        ? != 0 ( nurl_str_eq what `collect` ) {
            : b _sent ( otel_flush otel 5000 )
            ~ x made { ( locked_set [( Vec Said )] . x said ( vec_new [Said] ) ) }
        } {}
    }
    ^ 0
}
