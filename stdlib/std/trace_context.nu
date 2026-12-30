// stdlib/std/trace_context.nu — W3C Trace Context: the name a request keeps
// on its way through many services.
//
// Every service that handles a request adds a span to its trace and hands
// the trace on in two HTTP headers (https://www.w3.org/TR/trace-context-2/,
// which reads every header a level 1 service writes):
//
//   traceparent: 00-<32 hex: trace id>-<16 hex: span id>-<2 hex: flags>
//   tracestate:  vendor=opaque,other=opaque
//
// A `SpanContext` is what the two carry: the trace, the span that called,
// whether it is sampled, and the vendors' state, kept as it came. It is a
// value; nothing here changes one in place.
//
//   ( span_context_none )              → SpanContext   no trace at all
//   ( span_context_root )              → SpanContext   a new trace, sampled
//   ( span_context_child c )           → SpanContext   the same trace, a new span id
//   ( span_context_valid c )           → b             it names a trace and a span
//   ( span_context_sampled c )         → b
//   ( span_context_remote c )          → b             it came from another service
//   ( span_context_same a b )          → b             the same trace and span
//   ( trace_id_hex c )                 → String        32 digits
//   ( span_id_hex c )                  → String        16 digits
//
//   ( traceparent_parse v )            → ?SpanContext  F: malformed
//   ( traceparent_push out c )         → v             the header's value
//   ( trace_context_parse parent state ) → SpanContext none when parent is malformed
//   ( trace_context_push_headers out c ) → v           both header lines, CRLF each
//
//   ( tracestate_parse v )             → TraceState    empty when malformed
//   ( tracestate_text t )              → s
//   ( tracestate_get t key )           → ?String
//   ( tracestate_put t key value )     → TraceState    first in the list, as W3C asks
//   ( tracestate_del t key )           → TraceState
//
// Reading is strict, as the specification is: a traceparent with an upper
// case digit, a wrong length or an all-zero id names no trace, and a
// tracestate with one bad member is dropped whole while its traceparent
// stands. The input is a stranger's, so neither is ever an error to report.
// A traceparent of a later version is read by the fields this one has.

$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/random.nu`

// ── flags ──────────────────────────────────────────────────────────
// The header's own bits (sampled; the trace id's last 56 bits are random:
// Trace Context level 2) and one of ours, with the value OTLP gives it.
: i TRACE_SAMPLED 1
: i TRACE_RANDOM 2
: i TRACE_REMOTE 512

// ── tracestate ─────────────────────────────────────────────────────

: i TRACESTATE_MAX_MEMBERS 32

// The longest list, commas included: what the format asks everyone to hand
// on. It is a stranger's, and goes with every request a program makes in
// turn, so it must not be what makes one too long for its receiver.
: i TRACESTATE_MAX_BYTES 512

// …and the longest header that is looked at.
: i __TS_MAX_HEADER 8192

// A checked list, shared by every span of the trace that did not change it.
// No block: the empty list, which most traces carry.
: TraceStateText { String text }

: TraceState { ( Shared TraceStateText ) ctl }

// SAFETY: the text is written once, before the handle exists, and
// tracestate_text lends it as an `s`, which is only read. Not derived: the text
// lies behind an address.
% Sync TraceState {}

@ TraceState_share TraceState t → TraceState { ^ @ TraceState { ( shared_clone [TraceStateText] . t ctl ) } }

@ TraceState_drop sink TraceState t → v {}

@ tracestate_none → TraceState { ^ @ TraceState { ( shared_null [TraceStateText] ) } }

@ tracestate_is_empty TraceState t → b { ^ == 0 ( shared_addr [TraceStateText] . t ctl ) }

@ __ts TraceState t → *TraceStateText { ^ ( shared_ptr [TraceStateText] . t ctl ) }

@ tracestate_text TraceState t → s {
    ? ( tracestate_is_empty t ) { ^ `` } {}
    ^ ( string_data . ( __ts t ) text )
}

@ __ts_make sink String text → TraceState {
    : String t ( __ts_cut text )
    ? == 0 ( string_len t ) { ^ ( tracestate_none ) } {}
    ^ @ TraceState { ( shared_new [TraceStateText] @ TraceStateText { t } ) }
}

// A list that is too long loses whole members, as the format has it: first
// those over 128 bytes, then any, each time the last there is.
@ __ts_cut sink String text → String {
    : ~ String t text
    : ~ i over 128
    ~ > ( string_len t ) TRACESTATE_MAX_BYTES {
        : ~ i from -1
        : ~ i to 0
        : ~ i at 0
        ~ < at ( string_len t ) {
            : i end ( __ts_byte_index ( string_bytes t ) at ( string_len t ) 44 )
            ? > - end at over { = from at = to end } {}
            = at + end 1
        }
        ? < from 0 { = over 0 } { = t ( __ts_without ( string_bytes t ) from to ) }
    }
    ^ t
}

// The list without its member at [from, to), and without a comma of its.
@ __ts_without ( Slice u ) v i from i to → String {
    : i rest ? == from 0 + to 1 to
    : String out ( string_with_cap . v len )
    ? > from 0 { ( string_push_window out v 0 - from 1 ) } {}
    ? < rest . v len { ( string_push_window out v rest - . v len rest ) } {}
    ^ out
}

@ __ts_lower_digit i c → b { ^ | & >= c 97 <= c 122 & >= c 48 <= c 57 }

@ __ts_key_byte i c → b { ^ | | | | | ( __ts_lower_digit c ) == c 95 == c 45 == c 42 == c 47 == c 64 }

// key = ( lcalpha / DIGIT ) 0*255keychar
@ __ts_key_ok ( Slice u ) v i from i to → b {
    : i n - to from
    ? | | < n 1 > n 256 ! ( __ts_lower_digit ( slice_byte v from ) ) { ^ F } {}
    : ~ i k from
    ~ < k to {
        ? ! ( __ts_key_byte ( slice_byte v k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// value = 0*255chr nblk-chr: printable ASCII but `,` and `=`, not ending in
// a space.
@ __ts_value_ok ( Slice u ) v i from i to → b {
    : i n - to from
    ? | < n 1 > n 256 { ^ F } {}
    : ~ i k from
    ~ < k to {
        : i c ( slice_byte v k )
        ? | | < c 32 > c 126 | == c 44 == c 61 { ^ F } {}
        = k + k 1
    }
    ^ != 32 ( slice_byte v - to 1 )
}

@ __ts_byte_index ( Slice u ) v i from i to i want → i {
    : ~ i k from
    ~ & < k to != want ( slice_byte v k ) { = k + k 1 }
    ^ k
}

@ __ts_blank i c → b { ^ | == c 32 == c 9 }

// The members of a tracestate header, or of several joined with commas.
// Blank around a member and empty members are not part of the list.
@ tracestate_parse ( Slice u ) v → TraceState {
    : i n . v len
    ? | == n 0 > n __TS_MAX_HEADER { ^ ( tracestate_none ) } {}
    : String out ( string_with_cap n )
    : ~ i members 0
    : ~ i at 0
    ~ < at n {
        : i comma ( __ts_byte_index v at n 44 )
        : ~ i from at
        : ~ i to comma
        ~ & < from to ( __ts_blank ( slice_byte v from ) ) { = from + from 1 }
        ~ & < from to ( __ts_blank ( slice_byte v - to 1 ) ) { = to - to 1 }
        ? < from to {
            : i eq ( __ts_byte_index v from to 61 )
            = members + members 1
            ? | | > members TRACESTATE_MAX_MEMBERS ! ( __ts_key_ok v from eq ) ! ( __ts_value_ok v + eq 1 to ) {
                ^ ( tracestate_none )
            } {}
            ? > members 1 { ( string_push_char out 44 ) } {}
            ( string_push_window out v from - to from )
        } {}
        = at + comma 1
    }
    ^ ( __ts_make out )
}

// Is the member that begins at `at` of a checked list `key`'s?
@ __ts_member_is ( Slice u ) v i at ( Slice u ) key → b {
    ? != - ( __ts_byte_index v at . v len 61 ) at . key len { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] v at . key len ) key )
}

// Where the first member `key` begins in a checked list, or -1.
@ __ts_find ( Slice u ) v ( Slice u ) key → i {
    : ~ i at 0
    ~ < at . v len {
        ? ( __ts_member_is v at key ) { ^ at } {}
        = at + 1 ( __ts_byte_index v at . v len 44 )
    }
    ^ -1
}

@ tracestate_get TraceState t s key → ?String {
    : ( Slice u ) v ( slice_of_str ( tracestate_text t ) )
    : i at ( __ts_find v ( slice_of_str key ) )
    ? < at 0 { ^ @ ?String { F } } {}
    : i from + + at ( nurl_str_len key ) 1
    ^ @ ?String { T ( string_from_slice v from - ( __ts_byte_index v from . v len 44 ) from ) }
}

// `out` gets the members of `v` but `key`'s (a list may name a key twice),
// at most `room` of them, each after a comma where something is there
// already.
@ __ts_push_others String out ( Slice u ) v ( Slice u ) key i room → v {
    : ~ i left room
    : ~ i at 0
    ~ & < at . v len > left 0 {
        : i end ( __ts_byte_index v at . v len 44 )
        ? ! ( __ts_member_is v at key ) {
            ? > ( string_len out ) 0 { ( string_push_char out 44 ) } {}
            ( string_push_window out v at - end at )
            = left - left 1
        } {}
        = at + end 1
    }
}

// The list with `key` first, its old value gone. A key or a value the
// format does not allow changes nothing; a 33rd member, or one too long for
// the rest, pushes the last out.
@ tracestate_put TraceState t s key s value → TraceState {
    : ( Slice u ) k ( slice_of_str key )
    : ( Slice u ) x ( slice_of_str value )
    ? | ! ( __ts_key_ok k 0 . k len ) ! ( __ts_value_ok x 0 . x len ) { ^ ( TraceState_share t ) } {}
    : ( Slice u ) v ( slice_of_str ( tracestate_text t ) )
    : String out ( string_with_cap + + . v len . k len + . x len 2 )
    ( string_push_str out key )
    ( string_push_char out 61 )
    ( string_push_str out value )
    ( __ts_push_others out v k - TRACESTATE_MAX_MEMBERS 1 )
    ^ ( __ts_make out )
}

@ tracestate_del TraceState t s key → TraceState {
    : ( Slice u ) v ( slice_of_str ( tracestate_text t ) )
    : ( Slice u ) k ( slice_of_str key )
    ? < ( __ts_find v k ) 0 { ^ ( TraceState_share t ) } {}
    : String out ( string_with_cap . v len )
    ( __ts_push_others out v k TRACESTATE_MAX_MEMBERS )
    ^ ( __ts_make out )
}

// ── the context ────────────────────────────────────────────────────

// A trace id (two halves, the first digits in `hi`), the id of a span in
// it, TRACE_* flags and the vendors' state. All zero: no trace.
: SpanContext { u64 hi u64 lo u64 span i flags TraceState state }

@ span_context_none → SpanContext { ^ @ SpanContext { # u64 0 # u64 0 # u64 0 0 ( tracestate_none ) } }

@ span_context_root → SpanContext {
    ^ @ SpanContext {
        # u64 ( rand_id64 ) # u64 ( rand_id64 ) # u64 ( rand_id64 )
        | TRACE_SAMPLED TRACE_RANDOM
        ( tracestate_none )
    }
}

@ span_context_child SpanContext c → SpanContext {
    ^ @ SpanContext { . c hi . c lo # u64 ( rand_id64 ) & . c flags | TRACE_SAMPLED TRACE_RANDOM . c state }
}

@ span_context_valid SpanContext c → b { ^ & | != # i . c hi 0 != # i . c lo 0 != # i . c span 0 }

@ span_context_sampled SpanContext c → b { ^ != 0 & . c flags TRACE_SAMPLED }

@ span_context_remote SpanContext c → b { ^ != 0 & . c flags TRACE_REMOTE }

@ span_context_same SpanContext a SpanContext b → b {
    ^ & & == . a hi . b hi == . a lo . b lo == . a span . b span
}

// ── hex ────────────────────────────────────────────────────────────

// Eight digits of the low 32 bits at once: each half byte into a byte of its
// own, the last digit's lowest, and 48 added to it, or 87 where it is over 9.
@ __tctx_hex8 * u p i at i v → v {
    : ~ i x & v 4294967295
    = x & | x << x 16 281470681808895
    = x & | x << x 8 71777214294589695
    = x & | x << x 4 1085102592571150095
    : i over & >> + x 434041037028460038 4 72340172838076673
    = x + + x 3472328296227680304 * over 39
    : ~ i k 0
    ~ < k 8 {
        = . p + at k # u & >> x - 56 * k 8 255
        = k + k 1
    }
}

@ __tctx_hex16 * u p i at u64 v → v {
    ( __tctx_hex8 p at # i >> v 32 )
    ( __tctx_hex8 p + at 8 # i & v # u64 4294967295 )
}

@ __tctx_hex_push String out u64 v → v {
    ( __tctx_hex16 ( string_reserve_at out 16 ) 0 v )
    ( string_commit out 16 )
}

@ __tctx_digit i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    ? & >= c 97 <= c 102 { ^ - c 87 } {}
    ^ -1
}

// The number that `n` lower-case hex digits at `off` spell.
@ __tctx_hex_at ( Slice u ) v i off i n → ?u64 {
    : ~ u64 x # u64 0
    : ~ i k 0
    ~ < k n {
        : i d ( __tctx_digit ( slice_byte v + off k ) )
        ? < d 0 { ^ @ ?u64 { F } } {}
        = x | << x 4 # u64 d
        = k + k 1
    }
    ^ @ ?u64 { T x }
}

@ trace_id_hex SpanContext c → String {
    : String out ( string_with_cap 32 )
    ( __tctx_hex_push out . c hi )
    ( __tctx_hex_push out . c lo )
    ^ out
}

@ span_id_hex SpanContext c → String {
    : String out ( string_with_cap 16 )
    ( __tctx_hex_push out . c span )
    ^ out
}

// ── headers ────────────────────────────────────────────────────────

: i __TRACEPARENT_LEN 55

@ traceparent_parse ( Slice u ) v → ?SpanContext {
    : i n . v len
    ? | | | < n __TRACEPARENT_LEN != 45 ( slice_byte v 2 ) != 45 ( slice_byte v 35 ) != 45 ( slice_byte v 52 ) { ^ @ ?SpanContext { F } } {}
    : i version # i \ ( __tctx_hex_at v 0 2 )
    ? == version 255 { ^ @ ?SpanContext { F } } {}
    // Version 0 ends here; a later one may go on, after a dash.
    ? > n __TRACEPARENT_LEN { ? | == version 0 != 45 ( slice_byte v __TRACEPARENT_LEN ) { ^ @ ?SpanContext { F } } {} } {}
    : u64 hi \ ( __tctx_hex_at v 3 16 )
    : u64 lo \ ( __tctx_hex_at v 19 16 )
    : u64 span \ ( __tctx_hex_at v 36 16 )
    : i flags # i \ ( __tctx_hex_at v 53 2 )
    : SpanContext c @ SpanContext { hi lo span | & flags | TRACE_SAMPLED TRACE_RANDOM TRACE_REMOTE ( tracestate_none ) }
    ? ! ( span_context_valid c ) { ^ @ ?SpanContext { F } } {}
    ^ @ ?SpanContext { T c }
}

@ traceparent_push String out SpanContext c → v {
    : *u p ( string_reserve_at out __TRACEPARENT_LEN )
    = . p 0 # u 48
    = . p 1 # u 48
    = . p 2 # u 45
    ( __tctx_hex16 p 3 . c hi )
    ( __tctx_hex16 p 19 . c lo )
    = . p 35 # u 45
    ( __tctx_hex16 p 36 . c span )
    = . p 52 # u 45
    = . p 53 # u 48
    // (Two flags: one digit.)
    = . p 54 # u + 48 & . c flags | TRACE_SAMPLED TRACE_RANDOM
    ( string_commit out __TRACEPARENT_LEN )
}

// What the two headers' values name. An absent header is an empty slice; a
// traceparent that names nothing takes its tracestate with it.
@ trace_context_parse ( Slice u ) parent ( Slice u ) state → SpanContext {
    ^ ?? ( traceparent_parse parent ) {
        T c → @ SpanContext { . c hi . c lo . c span . c flags ( tracestate_parse state ) }
        F → ( span_context_none )
    }
}

@ trace_context_push_headers String out SpanContext c → v {
    ( string_push_str out `traceparent: ` )
    ( traceparent_push out c )
    ( string_push_str out `\r\n` )
    ? ( tracestate_is_empty . c state ) {} {
        ( string_push_str out `tracestate: ` )
        ( string_push_str out ( tracestate_text . c state ) )
        ( string_push_str out `\r\n` )
    }
}
