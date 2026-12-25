// span_exporter_that_captures_an_rc_is_refused: `trace_sdk`'s closure is told of a span by the thread that ended it, whichever that is, beside the thread that still counts the same Rc
// main fcc628d8: accepted (`trace_install` took the closure as it was).
// map: §6.5 | A3 | rejected | - | what an SDK is told with stands in an Arc, so it is held to what crosses a thread (AGORA-1589)
$ `stdlib/std/rc.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

@ main → i {
    : ( Rc i ) r ( rc_new [i] 5 )
    : i _sdk ( trace_install ( trace_sdk \ inout TraceSpanData d → v { : ( Rc i ) _c ( rc_clone [i] r ) } ) )
    ?? ( thread_spawn \ → v { : TraceSpan _s ( trace_span `there` ) } ) { T t → { : i _j ( thread_join t ) } F _ → {} }
    { : TraceSpan _s ( trace_span `here` ) }
    ^ 0
}
