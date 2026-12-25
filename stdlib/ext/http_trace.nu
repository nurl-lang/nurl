// stdlib/ext/http_trace.nu — a trace's way into and out of HTTP headers.
//
// The rules of W3C Trace Context that are about headers, not about their
// values (those are stdlib/std/trace_context.nu):
//
//   ( http_trace_context headers )   → SpanContext   the caller's, or none
//   ( http_trace_headers c )         → String        the header lines for a call
//   ( http_trace_inject headers c )  → v             the same, into a list
//
// A server takes the caller's context for the time it serves the request:
//
//   : TraceScope _t ( trace_enter ( http_trace_context . req headers ) )
//
// …and of W3C Baggage (stdlib/std/baggage.nu):
//
//   ( http_baggage headers )         → Baggage       the caller's
//   ( http_baggage_inject headers )  → v             the current one, into a call's
//
// Names are matched in any case. More than one traceparent names no trace.
// Several tracestate headers are one list, in the order they came.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/std/baggage.nu`
$ `stdlib/std/trace_context.nu`

// Is `name` the header `want` (lower case, `n` bytes)? Eight bytes at a time,
// the bit that makes a letter small set in each: of the characters a header's
// name may have, that makes no two others the same.
@ _header_is String name s want i n → b {
    ? != n ( string_len name ) { ^ F } {}
    : ( Slice u ) a ( string_bytes name )
    : ( Slice u ) b ( slice_of_str want )
    ? >= n 8 {
        : ~ i at 0
        ~ < at - n 8 {
            ? != | 2314885530818453536 ( slice_u64_le a at ) ( slice_u64_le b at ) { ^ F } {}
            = at + at 8
        }
        ^ == | 2314885530818453536 ( slice_u64_le a - n 8 ) ( slice_u64_le b - n 8 )
    } {}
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
        ? ( _header_is . h name `traceparent` 11 ) {
            ? >= parent 0 { ^ ( span_context_none ) } {}
            = parent k
        } {
            ? ( _header_is . h name `tracestate` 10 ) {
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
        ? ( _header_is . h name `tracestate` 10 ) {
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

// Do the headers name a trace?
@ http_trace_is_there ( Vec Header ) headers → b {
    ~ h headers { ? ( _header_is . h name `traceparent` 11 ) { ^ T } {} }
    ^ F
}

// `c` in the headers of a call, instead of any trace that is there. A `c`
// that is none changes nothing.
@ http_trace_inject ( Vec Header ) headers SpanContext c → v {
    ? ! ( span_context_valid c ) { ^ } {}
    ( vec_retain [Header] headers \ Header h → b {
        ^ ! || ( _header_is . h name `traceparent` 11 ) ( _header_is . h name `tracestate` 10 )
    } )
    : String parent ( string_with_cap 55 )
    ( traceparent_push parent c )
    ( vec_push [Header] headers ( header_new `traceparent` ( string_data parent ) ) )
    ? ! ( tracestate_is_empty . c state ) {
        ( vec_push [Header] headers ( header_new `tracestate` ( tracestate_text . c state ) ) )
    } {}
}

// ── baggage ────────────────────────────────────────────────────────

@ http_baggage ( Vec Header ) headers → Baggage {
    : String all ( string_new )
    ~ h headers {
        ? ( _header_is . h name `baggage` 7 ) {
            ? > ( string_len all ) 0 { ( string_push_char all 44 ) } {}
            ( string_append all . h value )
        } {}
    }
    ^ ( baggage_parse ( string_bytes all ) )
}

// What a call takes along, empty for none: where baggage stays at home, too.
@ _http_baggage_leaving → String {
    ? ! ( baggage_crosses ) { ^ ( string_new ) } {}
    ^ ( baggage_text ( baggage_current ) )
}

// The current baggage in the headers of a call, instead of any that is there.
@ http_baggage_inject ( Vec Header ) headers → v {
    : String text ( _http_baggage_leaving )
    ? == 0 ( string_len text ) { ^ } {}
    ( vec_retain [Header] headers \ Header h → b { ^ ! ( _header_is . h name `baggage` 7 ) } )
    ( vec_push [Header] headers ( header_new `baggage` ( string_data text ) ) )
}
