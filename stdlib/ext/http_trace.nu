// stdlib/ext/http_trace.nu — a trace's way into and out of HTTP headers.
//
// The rules of W3C Trace Context that are about headers, not about their
// values (those are stdlib/std/trace_context.nu):
//
//   ( http_trace_context headers )   → SpanContext   the caller's, or none
//   ( http_trace_headers c )         → String        the header lines for a call
//
// A server takes the caller's context for the time it serves the request:
//
//   : TraceScope _t ( trace_enter ( http_trace_context . req headers ) )
//
// Names are matched in any case. More than one traceparent names no trace.
// Several tracestate headers are one list, in the order they came.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/std/trace_context.nu`

// Is `name` the header `want` (lower case, `n` bytes)?
@ __trace_header_is String name s want i n → b {
    ? != n ( string_len name ) { ^ F } {}
    : ( Slice u ) a ( string_bytes name )
    : ( Slice u ) b ( slice_of_str want )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte a k )
        ? != ( slice_byte b k ) ? & >= c 65 <= c 90 + c 32 c { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ http_trace_context ( Vec Header ) headers → SpanContext {
    : ~ i parent -1
    : ~ i states 0
    : ~ i first -1
    : i n ( vec_len [Header] headers )
    : ~ i k 0
    ~ < k n {
        : Header h ( vec_at [Header] headers k )
        ? ( __trace_header_is . h name `traceparent` 11 ) {
            ? >= parent 0 { ^ ( span_context_none ) } {}
            = parent k
        } {
            ? ( __trace_header_is . h name `tracestate` 10 ) {
                ? == states 0 { = first k } {}
                = states + states 1
            } {}
        }
        = k + k 1
    }
    ? < parent 0 { ^ ( span_context_none ) } {}
    : Header p ( vec_at [Header] headers parent )
    ? == states 0 { ^ ( trace_context_parse ( string_bytes . p value ) ( slice_empty [u] ) ) } {}
    ? == states 1 {
        : Header one ( vec_at [Header] headers first )
        ^ ( trace_context_parse ( string_bytes . p value ) ( string_bytes . one value ) )
    } {}
    : String all ( string_new )
    = k 0
    ~ < k n {
        : Header h ( vec_at [Header] headers k )
        ? ( __trace_header_is . h name `tracestate` 10 ) {
            ? > k first { ( string_push_char all 44 ) } {}
            ( string_append all . h value )
        } {}
        = k + k 1
    }
    ^ ( trace_context_parse ( string_bytes . p value ) ( string_bytes all ) )
}

@ http_trace_headers SpanContext c → String {
    : String out ( string_with_cap 72 )
    ? ( span_context_valid c ) { ( trace_context_push_headers out c ) } {}
    ^ out
}
