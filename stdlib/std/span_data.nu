// stdlib/std/span_data.nu — what a recording span has gathered, and the
// contract between the tracing API and an SDK.
//
// Programs and libraries use stdlib/std/trace.nu; this file is for what
// stands behind it. An SDK (packages/otel) installs a TraceSdk: which new
// spans to record, and what to do with one that has ended. Without one,
// nothing here runs.
//
// A span is recorded as the bytes OTLP sends for it
// (opentelemetry/proto/trace/v1/trace.proto): `attrs.bytes` holds the TraceSpan
// message's name, attributes, events and links, each written when it is
// given. The numbers beside it become the message's other fields when the
// span ends (_span_encode). There is one buffer a span, and it goes back to its
// thread to be the next span's, as the record itself does.
//
// The name comes first, and a better one is often known later: a request's
// route. So the buffer begins with a place kept for it, and the name is
// written so that it ends where the place does: `name_at` is where the
// message begins, `name_end` where the rest of it does. What is before the
// name is a field no message has, so that whoever walks the buffer steps
// over it.

$ `stdlib/core/rcbox.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/brief_lock.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/trace_context.nu`

: TraceLimits { i attrs i chars i events i links i event_attrs i link_attrs }

@ trace_default_limits → TraceLimits { ^ @ TraceLimits { 128 -1 128 128 128 128 } }

// Protobuf tag bytes of TraceSpan's fields: name, attributes, events, links.
: i _SPAN_NAME 42
: i _SPAN_ATTR 74
: i _SPAN_EVENT 90
: i _SPAN_LINK 106

// …and ScopeSpans.spans, under which a queue keeps whole spans.
: i _SCOPE_SPANS_SPANS 18

// Read by whoever is told of the end; only this library changes it (`raw`), and
// `ctx`, `kind` and `scope` it never does: they are read without the lock.
raw : TraceSpanData {
    SpanContext ctx
    u64 parent  // the parent span's id, 0 for a root
    i parent_flags
    i scope  // stdlib/std/otel_scope.nu
    i kind
    i start_ns i start_tick i end_ns
    i status ? String message
    OtelAttrs attrs i name_at i name_end
    i events i events_dropped
    i links i links_dropped
    TraceLimits limits
    i sdk  // who is told its end: the TraceSdk that began it, by address
    b ended
}

// ── the handle ─────────────────────────────────────────────────────
//
// Every fiber that works for a span reaches its one record, so a change is
// made under a lock: one word, held for the few instructions a change
// takes, never across a call that waits.

: TraceSpanCell { i busy TraceSpanData data }

: TraceSpanRef { ( Shared TraceSpanCell ) ctl }

// SAFETY: a record is changed between _span_open and _span_close, under `busy`,
// or before its handle is given to anyone; what is read without the lock
// (`ctx`, `kind`) stays as made. Not derived: the record lies behind an address.
% Sync TraceSpanRef {}

@ TraceSpanRef_share TraceSpanRef r → TraceSpanRef { ^ @ TraceSpanRef { ( shared_clone [TraceSpanCell] . r ctl ) } }

// The last owner leaves the block to the next span of its thread
// (core/vec.nu's stash).
@ TraceSpanRef_drop sink TraceSpanRef r → v {
    ( mem_forget r )
    : i b ( shared_addr [TraceSpanCell] . r ctl )
    ? == 0 b { ^ } {}
    ? != 0 ( nurl_rc_release # *u b ) { ( __span_cell_done b ) } {}
}

: i __SPAN_CELLS 5

@ __span_cell_done i b → v {
    : *( RcBox TraceSpanCell ) box # *( RcBox TraceSpanCell ) b
    // (What it owned is taken out, and leaves zeros: the next span's fields
    // replace nothing. The stash reads the first word as a buffer's address.)
    : TraceSpanCell whole . box value
    ( mem_take whole )
    = . box owners 0
    ? == 0 ( nurl_stash_push __SPAN_CELLS # s b ) { ( nurl_free # s b ) } {}
}

// A block for a new span, with one owner. Its `value` owns nothing.
inline @ _span_cell_new → *( RcBox TraceSpanCell ) {
    : ~ s b ( nurl_stash_pop __SPAN_CELLS )
    ? == 0 # i b { = b ( nurl_zalloc Z ( RcBox TraceSpanCell ) ) } {}
    : *( RcBox TraceSpanCell ) box # *( RcBox TraceSpanCell ) b
    = . box owners 1
    ^ box
}

@ _span_ref_none → TraceSpanRef { ^ @ TraceSpanRef { ( shared_null [TraceSpanCell] ) } }

inline @ _span_ref_is_none TraceSpanRef r → b { ^ == 0 ( shared_addr [TraceSpanCell] . r ctl ) }

// The record, locked. Null when the span has ended (and not locked then).
@ _span_open TraceSpanRef r → *TraceSpanData {
    : *TraceSpanCell c ( shared_ptr [TraceSpanCell] . r ctl )
    ( _brief_lock # *u c )
    ? . . c data ended {
        ( _brief_unlock # *u c )
        ^ # *TraceSpanData 0
    } {}
    ^ # *TraceSpanData + # i c ( mem_offset_of [TraceSpanCell] data )
}

// The record of a span nobody but its maker knows yet.
inline @ _span_new_data TraceSpanRef r → *TraceSpanData {
    ^ # *TraceSpanData + # i ( shared_ptr [TraceSpanCell] . r ctl ) ( mem_offset_of [TraceSpanCell] data )
}

inline @ _span_close TraceSpanRef r → v { ( _brief_unlock # *u ( shared_ptr [TraceSpanCell] . r ctl ) ) }

// ── the contract ───────────────────────────────────────────────────

// Which traces to record, as W3C Trace Context level 2 gives every service
// the same answer: a trace is recorded when the last 56 bits of its id are
// at least the threshold (2^56 times one less the share to keep).
: i TRACE_SAMPLE_ALL 0
: i TRACE_SAMPLE_NONE 72057594037927936

// What a sampler is asked, and answers. A record that is not sampled is
// seen by the SDK and not exported.
: TraceSampleAsk { SpanContext parent u64 trace_hi u64 trace_lo s name i kind OtelAttrs attrs }

: TraceSampleAnswer { b record b sampled TraceState state OtelAttrs attrs }

// Any thread calls these. They stand in Arcs, which take no closure that
// holds what two threads may not have.
: TraceSdk {
    // By the parent: none, another service's (sampled or not), or a span of
    // this program (sampled or not).
    i root i remote_sampled i remote_unsampled i local_sampled i local_unsampled
    // Asked instead of the thresholds when there is one.
    ? ( Arc ( @ TraceSampleAnswer TraceSampleAsk ) ) sampler
    TraceLimits limits
    // Told of each recorded span as it starts, with its parent.
    ? ( Arc ( @ v TraceSpanRef SpanContext ) ) started
    // The span is over; `d` is lent for the call.
    ( Arc ( @ v inout TraceSpanData ) ) ended
}

// It records every span, within the default limits, and hands it to `ended`.
@ trace_sdk ( @ v inout TraceSpanData ) ended → TraceSdk {
    ^ @ TraceSdk {
        TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL
        @ ?( Arc ( @ TraceSampleAnswer TraceSampleAsk ) ) { F }
        ( trace_default_limits )
        @ ?( Arc ( @ v TraceSpanRef SpanContext ) ) { F }
        ( arc_new [( @ v inout TraceSpanData )] ended )
    }
}

// ── one span as an OTLP message ────────────────────────────────────

// What few spans have, and stands last: a tracestate, counts of what was
// dropped, a status.
@ __span_has_rest inout TraceSpanData d → b {
    ^ || != 0 | | | . . d attrs dropped . d events_dropped . d links_dropped . d status ! ( tracestate_is_empty . . d ctx state )
}

@ __span_rest_len inout TraceSpanData d → i {
    : ~ i n ( _wire_opt_field_len ( nurl_str_len ( tracestate_text . . d ctx state ) ) )
    ? > . . d attrs dropped 0 { = n + n + 1 ( _wire_varint_len . . d attrs dropped ) } {}
    ? > . d events_dropped 0 { = n + n + 1 ( _wire_varint_len . d events_dropped ) } {}
    ? > . d links_dropped 0 { = n + n + 1 ( _wire_varint_len . d links_dropped ) } {}
    ? != . d status 0 { = n + n ( _wire_field_len ( __status_len d ) ) } {}
    ^ n
}

@ __status_len inout TraceSpanData d → i {
    ^ + 2 ?? . d message { T m → ( _wire_opt_field_len ( string_len m ) ) F → 0 }
}

@ __span_put_rest * u p i from inout TraceSpanData d → v {
    : ~ i at from
    : s state ( tracestate_text . . d ctx state )
    : i state_n ( nurl_str_len state )
    ? > state_n 0 { = at ( _wire_put_bytes p at 26 # *u state state_n ) } {}
    ? > . . d attrs dropped 0 { = at ( _wire_put_tag_len p at 80 . . d attrs dropped ) } {}
    ? > . d events_dropped 0 { = at ( _wire_put_tag_len p at 96 . d events_dropped ) } {}
    ? > . d links_dropped 0 { = at ( _wire_put_tag_len p at 112 . d links_dropped ) } {}
    ? != . d status 0 {
        = at ( _wire_put_tag_len p at 122 ( __status_len d ) )
        ?? . d message {
            T m → { ? > ( string_len m ) 0 { = at ( _wire_put_bytes p at 18 # *u ( string_data m ) ( string_len m ) ) } {} }
            F → {}
        }
        = at ( _wire_put_tag_len p at 24 . d status )
    } {}
}

// At least the bytes _span_encode writes for it.
@ _span_size inout TraceSpanData d → i {
    : ~ i n + 160 ( vec_len [u] . . d attrs bytes )
    ?? . d message { T m → { = n + n ( string_len m ) } F → {} }
    ^ + n ( nurl_str_len ( tracestate_text . . d ctx state ) )
}

// The span at the end of `out`, as field `tag` (a tag byte) of the message
// around it. First what every span has, 54 bytes that lie where they lie.
@ _span_encode ( Vec u ) out i tag inout TraceSpanData d → v {
    : b more ( __span_has_rest d )
    : i skip . d name_at
    : i given - ( vec_len [u] . . d attrs bytes ) skip
    : i parent ? != # i . d parent 0 10 0
    : i body + + + 54 parent given ? more ( __span_rest_len d ) 0
    // (Eight bytes over: the flags' four are written as eight.)
    : *u p ( _wire_room out + ( _wire_field_len body ) 8 )
    : i head ( _wire_put_tag_len p 0 tag body )
    : *u q # *u + # i p head
    = . q 0 # u 10
    = . q 1 # u 16
    : i _hi ( _wire_put_be64 q 2 . . d ctx hi )
    : i _lo ( _wire_put_be64 q 10 . . d ctx lo )
    = . q 18 # u 18
    = . q 19 # u 8
    : i _id ( _wire_put_be64 q 20 . . d ctx span )
    = . q 28 # u 57
    : i _from ( _wire_put_le q 29 . d start_ns 8 )
    = . q 37 # u 65
    : i _to ( _wire_put_le q 38 . d end_ns 8 )
    = . q 46 # u 48
    = . q 47 # u . d kind
    // flags, field 16: the trace flags, and whether the parent was remote.
    = . q 48 # u 133
    = . q 49 # u 1
    : i _flags ( _wire_put_le q 50 | | & . . d ctx flags 255 256 & . d parent_flags TRACE_REMOTE 8 )
    ? != parent 0 {
        = . q 54 # u 34
        = . q 55 # u 8
        : i _p ( _wire_put_be64 q 56 . d parent )
    } {}
    : i at ( _wire_put_raw q + 54 parent # *u + # i ( vec_data [u] . . d attrs bytes ) skip given )
    ? more { ( __span_put_rest q at d ) } {}
    ( _wire_wrote out + head body )
}
