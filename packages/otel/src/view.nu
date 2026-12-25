// otel/view.nu — how the program wants an instrument of somebody else's kept:
// by another name, with fewer attributes, in other buckets, or not at all.
//
//   : ~ OtelView v ( otel_view `http.server.*` )
//   = . v keep @ OtelKeep { OtelKeepNot }
//   ( vec_push [OtelView] . c views v )
//
// The first view whose pattern matches an instrument's name is the one that
// holds; a pattern is a name in any case, with `*` for any characters and `?`
// for one.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/metric_data.nu`

: | OtelKeep {
    OtelKeepUsual  // as the instrument itself asks
    OtelKeepNot
    OtelKeepBuckets ( Vec f )  // a histogram with these bounds
    OtelKeepExponential  // a histogram with buckets by powers of two
}

: OtelView {
    String pattern
    ? String name
    ? String description
    ? ( Vec String ) keys  // the attributes to keep; F: all
    OtelKeep keep
    i series_max  // 0: as the configuration says
}

@ otel_view s pattern → OtelView {
    ^ @ OtelView {
        ( string_to_lower ( string_from pattern ) )
        @ ?String { F } @ ?String { F } @ ?( Vec String ) { F }
        @ OtelKeep { OtelKeepUsual } 0
    }
}

// The view that holds for `m`, or -1.
@ otel_view_of ( Vec OtelView ) views Metric m → i {
    : String name ( string_to_lower ( metric_name m ) )
    : ~ i k 0
    ~ < k ( vec_len [OtelView] views ) {
        ? ( __matches . ( vec_at [OtelView] views k ) pattern 0 name 0 ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// (A `*` that fails where it is tried goes back to the last one only, so this
// takes no longer than the two lengths' product.)
@ __matches String pattern i p0 String name i n0 → b {
    : ( Slice u ) p ( string_bytes pattern )
    : ( Slice u ) s ( string_bytes name )
    : ~ i i p0
    : ~ i j n0
    : ~ i star -1
    : ~ i from 0
    ~ < j . s len {
        : i c ? < i . p len ( slice_byte p i ) -1
        ? == c 42 {
            = star i
            = from j
            = i + i 1
        } {
            ? || == c 63 == c ( slice_byte s j ) {
                = i + i 1
                = j + j 1
            } {
                ? < star 0 { ^ F } {}
                = i + star 1
                = from + from 1
                = j from
            }
        }
    }
    ~ && < i . p len == 42 ( slice_byte p i ) { = i + i 1 }
    ^ == i . p len
}

@ otel_metric_plan Metric m ( Vec OtelView ) views b exponential i series_max → MetricPlan {
    : ~ MetricPlan plan ( metric_plan_default m )
    = . plan series_max series_max
    = . plan exponential exponential
    : i at ( otel_view_of views m )
    ? < at 0 { ^ plan } {}
    : OtelView v ( vec_at [OtelView] views at )
    ?? . v keys { T ks → { = . plan keys @ ?( Vec String ) { T ( mem_dup ks ) } } F → {} }
    ? > . v series_max 0 { = . plan series_max . v series_max } {}
    ?? . v keep {
        OtelKeepUsual → {}
        OtelKeepNot → { = . plan kept F }
        OtelKeepBuckets b → { = . plan bounds ( vec_clone [f] b ) = . plan exponential F }
        OtelKeepExponential → { = . plan exponential T }
    }
    ^ plan
}
