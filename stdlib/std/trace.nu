// stdlib/std/trace.nu — the trace the running code works for.
//
// Every fiber, and every thread outside fibers, has a current SpanContext
// (stdlib/std/trace_context.nu): the trace and span it works for, or none.
// What it starts, a fiber or a thread, begins with the same one, and two
// requests served at once never see each other's. A server takes it out of
// a request's headers and enters it; a client puts it into the headers of
// the calls it makes; a log line names it.
//
//   ( trace_current )              → SpanContext   none outside a trace
//   ( trace_active )               → b
//   ( trace_enter c )              → TraceScope    c is current until the scope ends
//   ( trace_with c body )          → v             c is current while body runs
//
//   : TraceScope _t ( trace_enter ( trace_context_parse parent state ) )
//
// The context that was current comes back on every way out, a panic
// included. A value that goes to other code by another road, in a message
// through a channel, say, takes the context along as a field, and the code
// that handles it enters it:
//
//   ( chan_send [Job] jobs @ Job { ( trace_current ) … } )
//   …
//   ( trace_with . job trace \ → v { ( run job ) } )

$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/trace_context.nu`

@ __trace_local → ( FiberLocal SpanContext ) { ^ ( fiber_local_new [SpanContext] ) }

: ( FiberLocal SpanContext ) g_trace ( __trace_local )

// (Read where it stands: copying one counts a share of its state and runs
// no code of a program's.)
unsafe @ trace_current → SpanContext {
    : *SpanContext c ( fiber_local_at [SpanContext] g_trace )
    ? == 0 # i c { ^ ( span_context_none ) } {}
    ^ ( mem_dup . c 0 )
}

unsafe @ trace_active → b {
    : *SpanContext c ( fiber_local_at [SpanContext] g_trace )
    ^ && != 0 # i c ( span_context_valid . c 0 )
}

: TraceScope { ( FiberLocalHold SpanContext ) hold }

@ trace_enter SpanContext c → TraceScope {
    ^ @ TraceScope { ( fiber_local_enter [SpanContext] g_trace ( mem_dup c ) ) }
}

@ trace_with SpanContext c ( @ v ) body → v { ( fiber_local_with [SpanContext] g_trace ( mem_dup c ) body ) }
