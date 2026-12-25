// metric_callback_that_captures_an_rc_is_refused: whoever collects the numbers asks an observed instrument's callback, on a thread of its own, beside the thread that still counts the same Rc
// map: §6.5 | A3 | rejected | - | a callback stands in an Arc, so it is held to what crosses a thread (AGORA-1589)
$ `stdlib/std/metric.nu`
$ `stdlib/std/rc.nu`

@ main → i {
    : ( Rc i ) r ( rc_new [i] 5 )
    : Metric _m ( metric_observe_gauge 0 `g` `` `` \ MetricObserver o → v { : ( Rc i ) c ( rc_clone [i] r ) ( metric_observe o ( rc_get [i] c ) ( otel_attrs ) ) } )
    ^ 0
}
