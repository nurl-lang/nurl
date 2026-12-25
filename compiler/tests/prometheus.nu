// prometheus.nu — what stdlib/ext/prometheus.nu shows of a program's numbers,
// in both formats: names, units, labels and what has to be escaped in them.
// (That Prometheus' own parser reads it is checked in packages/otel.)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/prometheus.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otel_scope.nu`

@ attributes → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a `order.colour` `r"e\\d\n` )
    ( otel_attr_int a `order..colour` 5 )
    ( otel_attr_bool a `9x` T )
    ( otel_attr_float a `share` 0.5 )
    : ( Vec i ) xs ( vec_new [i] )
    ( vec_push [i] xs 1 ) ( vec_push [i] xs 2 )
    ( otel_attr_ints a `list` xs )
    ^ a
}

@ bounds → ( Vec f ) {
    : ( Vec f ) out ( vec_new [f] )
    ( vec_push [f] out 0.5 ) ( vec_push [f] out 1.0 ) ( vec_push [f] out 2.5 )
    ^ out
}

@ measured → v {
    : i scope ( otel_scope `lib "x"` `1.0` )
    ( metric_add_with ( metric_counter scope `shop.orders` `{order}` `Orders taken\nby "all"` ) 3 ( attributes ) )
    ( metric_add ( metric_counter 0 `already_total` `1` `` ) 2 )
    ( metric_add ( metric_counter 0 `in.bytes` `By` `` ) 7 )
    : Metric time ( metric_histogram_with 0 `request.duration` `s` `How long` ( bounds ) )
    ( metric_record time 0.25 ) ( metric_record time 1.0 ) ( metric_record time 9.0 )
    ( metric_set_f ( metric_gauge 0 `pool.used` `1` `` ) 0.25 )
    ( metric_add ( metric_up_down 0 `speed` `By/s` `` ) -4 )
    : Metric twice ( metric_gauge scope `pool.used` `1` `` )
    ( metric_set twice 1 )
    // Another kind under a name that is taken, and one nobody measured.
    ( metric_add ( metric_counter 0 `speed.bytes` `1/s` `` ) 1 )
    : Metric _never ( metric_counter 0 `never` `1` `` )
}

@ asked s accept → v {
    : HttpRequest req ( request_new )
    ? != 0 ( nurl_str_len accept ) { ( vec_push [Header] . req headers ( header_new `accept` accept ) ) } {}
    : HttpResponse r ( prometheus_handler req )
    ?? ( header_get . r headers `Content-Type` ) { T v → { ( nurl_println ( string_data v ) ) } F _ → {} }
}

@ main → i {
    ( nurl_print ( string_data ( prometheus_text F ) ) )
    ( nurl_println `-- the same, measured` )
    ( measured )
    : ~ OtelAttrs me ( otel_attrs )
    ( otel_attr_str me `service.name` `shop` )
    ( prometheus_target me )
    ( nurl_print ( string_data ( prometheus_text F ) ) )
    ( nurl_println `-- as OpenMetrics` )
    ( nurl_print ( string_data ( prometheus_text T ) ) )
    ( asked `` )
    ( asked `application/openmetrics-text; version=1.0.0,text/plain;q=0.5` )
    ^ 0
}
