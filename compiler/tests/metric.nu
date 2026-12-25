// metric.nu — what stdlib/std/metric.nu keeps and stdlib/std/metric_read.nu
// reads: sums from many threads, series by their attributes in any order,
// histograms of both kinds, observed numbers, deltas and the limit on series.
// (That a backend gets the same is checked against OpenTelemetry's own SDK in
// packages/otel/tests/test_metrics.py.)
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/metric_read.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/thread.nu`

@ make_orders → Metric { ^ ( metric_counter 0 `shop.orders` `{order}` `Orders taken` ) }

: Metric g_orders ( make_orders )

@ make_taken → Metric { ^ ( metric_histogram_with 0 `shop.time` `s` `` ( bounds ) ) }

: Metric g_time ( make_taken )

@ bounds → ( Vec f ) {
    : ( Vec f ) out ( vec_new [f] )
    ( vec_push [f] out 1.0 ) ( vec_push [f] out 2.5 ) ( vec_push [f] out 10.0 )
    ^ out
}

@ colour s name → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a `colour` name )
    ^ a
}

@ both s colour i size b size_first → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    ? size_first { ( otel_attr_int a `size` size ) } {}
    ( otel_attr_str a `colour` colour )
    ? ! size_first { ( otel_attr_int a `size` size ) } {}
    ^ a
}

// The attributes' bytes with everything that is no letter or digit a dot.
@ shown ( Vec u ) attrs → String {
    : String out ( string_new )
    ~ c attrs {
        : i x # i c
        ? | | & >= x 48 <= x 57 & >= x 97 <= x 122 & >= x 65 <= x 90 { ( string_push_char out x ) } { ? < x 32 {} { ( string_push_char out 46 ) } }
    }
    ^ out
}

@ show s what ( Vec MetricShot ) shots → v {
    ( nurl_print `-- ` )
    ( nurl_println what )
    ~ shot shots {
        ? > ( vec_len [MetricPoint] . shot points ) 0 {
            ( nurl_print ( string_data ( metric_name . shot metric ) ) )
            ( nurl_println ? . shot delta `, since the last time` `` )
        } {}
        ~ point . shot points {
            ( nurl_print `  [` ) ( nurl_print ( string_data ( shown . point attrs ) ) ) ( nurl_print `]` )
            ? > . point count 0 {
                ( nurl_print ` count ` ) ( nurl_print ( nurl_str_int . point count ) )
                ( nurl_print ` sum ` ) ( nurl_print ( nurl_str_float . point x ) )
                ? . point extremes { ( nurl_print ` from ` ) ( nurl_print ( nurl_str_float . point least ) ) ( nurl_print ` to ` ) ( nurl_print ( nurl_str_float . point greatest ) ) } {}
                ~ n . point buckets { ( nurl_print ` ` ) ( nurl_print ( nurl_str_int n ) ) }
            } {
                ( nurl_print ` ` )
                ( nurl_print ? ( metric_is_whole . shot metric ) ( nurl_str_int . point n ) ( nurl_str_float . point x ) )
            }
            ( nurl_println `` )
        }
    }
}

@ main → i {
    // Nobody collects: nothing is kept.
    ( metric_add g_orders 1000 )
    ( metric_add_with g_orders 1000 ( colour `red` ) )
    ( nurl_println ? ( metric_on g_orders ) `on` `off` )

    : b _first ( metric_collect_on \ Metric m → MetricPlan {
        : ~ MetricPlan p ( metric_plan_default m )
        = . p series_max 5
        ^ p
    } )
    ( nurl_println ? ( metric_on g_orders ) `on` `off` )
    : MetricReader r ( metric_reader F F )
    : MetricReader d ( metric_reader T T )
    ( show `nothing yet` ( metric_read r ) )

    ( metric_add g_orders 1 )
    ( metric_add g_orders -5 )
    ( metric_add_with g_orders 2 ( both `red` 1 F ) )
    ( metric_add_with g_orders 3 ( both `red` 1 T ) )
    ( metric_add_with g_orders 4 ( both `red` 2 T ) )
    ( metric_record g_time 1.0 ) ( metric_record g_time 1.1 ) ( metric_record g_time 99.0 ) ( metric_record g_time / 0.0 0.0 )
    ( show `both spellings are one series` ( metric_read r ) )
    ( show `the other reader, all of it` ( metric_read d ) )
    ( metric_add g_orders 1 )
    ( metric_record g_time 2.0 )
    ( show `what came since` ( metric_read d ) )
    ( show `nothing came since` ( metric_read d ) )

    // Eight threads, each on the same series, on one of its own, and bound.
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i k 0
    ~ < k 8 {
        : i me k
        ?? ( thread_spawn \ → v {
            : MetricBound b ( metric_bind g_orders ( colour `green` ) )
            : ~ i j 0
            ~ < j 10000 {
                ( metric_add g_orders 1 )
                ( metric_bound_add b 1 )
                ( metric_record g_time # f % j 4 )
                ( metric_add_with g_orders 1 ( both `many` + 1 * me 1 F ) )
                = j + j 1
            }
        } ) {
            T t → { ( vec_push [Thread] ts t ) }
            F _ → {}
        }
        = k + k 1
    }
    ~ t ts { : i _r ( thread_join t ) }
    : ( Vec MetricShot ) shots ( metric_read d )
    : ~ i total 0
    : ~ i plain 0
    : ~ i green 0
    ~ shot shots {
        ? ( metric_is_whole . shot metric ) {
            ~ point . shot points {
                = total + total . point n
                ? == 0 ( vec_len [u] . point attrs ) { = plain . point n } {}
                ? >= ( nurl_str_find ( string_data ( shown . point attrs ) ) `green` ) 0 { = green . point n } {}
            }
            ( nurl_print `series ` ) ( nurl_println_int ( vec_len [MetricPoint] . shot points ) )
        } { ~ point . shot points { ( nurl_print `count ` ) ( nurl_println_int . point count ) ( nurl_println ( nurl_str_float . point x ) ) } }
    }
    ( nurl_print `in all ` ) ( nurl_println_int total )
    ( nurl_print `without attributes ` ) ( nurl_println_int plain )
    ( nurl_print `green ` ) ( nurl_println_int green )

    // Observed: the callback says the whole sum.
    : ~ i asked 0
    : Metric _m ( metric_observe_counter 0 `shop.visits` `{visit}` `` \ MetricObserver o → v {
        ( metric_observe o 100 ( colour `red` ) )
        ( metric_observe o 7 ( colour `blue` ) )
    } )
    : Metric _g ( metric_observe_gauge 0 `shop.warmth` `Cel` `` \ MetricObserver o → v { ( metric_observe_f o 21.5 ( otel_attrs ) ) } )
    ( show `observed` ( only `shop.visits shop.warmth` ( metric_read r ) ) )
    ( show `observed, the first time` ( only `shop.visits` ( metric_read d ) ) )
    ( show `observed, no change` ( only `shop.visits` ( metric_read d ) ) )

    // The same instrument asked for again is the same.
    : Metric again ( metric_counter 0 `Shop.Orders` `{order}` `whatever` )
    ( nurl_println ? ( metric_same again g_orders ) `the same instrument` `another one` )
    ^ 0
}

@ only s names ( Vec MetricShot ) shots → ( Vec MetricShot ) {
    : ( Vec MetricShot ) out ( vec_new [MetricShot] )
    ~ shot shots { ? >= ( nurl_str_find names ( string_data ( metric_name . shot metric ) ) ) 0 { ( vec_push [MetricShot] out ( mem_dup shot ) ) } {} }
    ^ out
}
