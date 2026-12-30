// diag_async_span_holds_no_thread_bound_span.nu
// A TraceSpan is current on the thread that made it, so it is NotSend. The
// span that does go from thread to thread is no box to carry one over in: a
// program builds none by hand.

$ `stdlib/std/channel.nu`
$ `stdlib/std/trace.nu`

@ main → i {
    : TraceSpan here ( trace_span `here` )
    : ( Channel TraceAsyncSpan ) c ( chan_new [TraceAsyncSpan] )
    : b _s ( chan_send [TraceAsyncSpan] c @ TraceAsyncSpan { here ( trace_current ) } )
    ^ 0
}
