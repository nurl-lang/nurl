// trace_span.nu — the spans of stdlib/std/trace.nu, all that can be done with
// one, as an SDK sees them end (stdlib/std/span_data.nu). That a backend
// understands them is checked in packages/otel.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/span_data.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

// ── the SDK ────────────────────────────────────────────────────────

: Ended { u64 id u64 parent String said }

@ make_ended → ( Locked ( Vec Ended ) ) { ^ ( locked_new [( Vec Ended )] ( vec_new [Ended] ) ) }

: ( Locked ( Vec Ended ) ) g_ended ( make_ended )

// Letters and digits of v[from..to), a dot for a run of anything else.
@ letters String out ( Slice u ) v i from i to → v {
    : ~ i k from
    : ~ b dot F
    ~ < k to {
        : i c ( slice_byte v k )
        ? | | & >= c 48 <= c 57 & >= c 97 <= c 122 & >= c 65 <= c 90 {
            ( string_push_char out c )
            = dot F
        } {
            ? ! dot { ( string_push_char out 46 ) } {}
            = dot T
        }
        = k + k 1
    }
}

// The name, attributes, events and links, without an event's time.
@ contents String out ( Slice u ) all i from → v {
    : ~ i at from
    ~ < at . all len {
        : i tag ( slice_byte all at )
        : ~ i body + at 1
        : i n ( _wire_varint_at all body )
        : s what ? == tag _SPAN_NAME `` ? == tag _SPAN_ATTR ` attr ` ? == tag _SPAN_EVENT ` event ` ? == tag _SPAN_LINK ` link ` ` ? `
        ( string_push_str out what )
        ( letters out all + body ? == tag _SPAN_EVENT 9 ? == tag _SPAN_LINK 28 0 + body n )
        = at + body n
    }
}

// `started`: 1 for each span that begins a trace, 1000 for each other one.
@ install i share b ask Atomic started → i {
    : ~ TraceSdk sdk ( trace_sdk
    \ inout TraceSpanData d → v {
        : String said ( string_new )
        ( contents said ( slice_from_vec [u] . . d attrs bytes ) . d name_at )
        ( string_push_str said `; kind ` ) ( string_push_int said . d kind )
        ( string_push_str said `, status ` ) ( string_push_int said . d status )
        ?? . d message { T m → { ( string_push_char said 32 ) ( string_append said m ) } F → {} }
        ? > + + . . d attrs dropped . d events_dropped . d links_dropped 0 { ( string_push_str said `; some dropped` ) } {}
        ? < . d end_ns . d start_ns { ( string_push_str said `; it ended before it began` ) } {}
        ? == . d start_ns 5 { ( string_push_str said `; from 5 to ` ) ( string_push_int said . d end_ns ) } {}
        ( locked_update [( Vec Ended )] g_ended \ inout ( Vec Ended ) all → v {
            ( vec_push [Ended] all @ Ended { . . d ctx span . d parent said } )
        } )
    } )
    = . sdk root share
    = . sdk remote_unsampled TRACE_SAMPLE_NONE
    = . sdk local_unsampled TRACE_SAMPLE_NONE
    ? ask {
        = . sdk sampler @ ?( Arc ( @ TraceSampleAnswer TraceSampleAsk ) ) { T ( arc_new [( @ TraceSampleAnswer TraceSampleAsk )] \ TraceSampleAsk a → TraceSampleAnswer {
                : ~ OtelAttrs more ( otel_attrs )
                ( otel_attr_int more `asked` . a kind )
                : b yes == 0 ( nurl_str_eq . a name `never` )
                ^ @ TraceSampleAnswer { yes yes ( tracestate_parse ( slice_of_str `by=sampler` ) ) more }
            } ) }
    } {}
    = . sdk limits @ TraceLimits { 6 12 2 1 1 1 }
    = . sdk started @ ?( Arc ( @ v TraceSpanRef SpanContext ) ) { T ( arc_new [( @ v TraceSpanRef SpanContext )] \ TraceSpanRef r SpanContext parent → v { : i _n ( atomic_add started ? ( span_context_valid parent ) 1000 1 ) } ) }
    ^ ( trace_install sdk )
}

// Every span that has ended, under its parent's name.
@ tell s what → v {
    ( nurl_print `-- ` ) ( nurl_println what )
    : ( Vec Ended ) all ( locked_get [( Vec Ended )] g_ended )
    ~ e all {
        ~ p all {
            ? == . p id . e parent {
                ( nurl_print `[` )
                ( nurl_print ( string_data ( string_substr . p said 0 ?? ( string_index_of . p said ` ` ) { T n → n F → 0 } ) ) )
                ( nurl_print `] ` )
            } {}
        }
        ( nurl_println ( string_data . e said ) )
    }
    ( locked_set [( Vec Ended )] g_ended ( vec_new [Ended] ) )
}

// ── the program ────────────────────────────────────────────────────

@ one_attr s key i v → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_int a key v )
    ^ a
}

@ far → SpanContext {
    ^ ( trace_context_parse ( slice_of_str `00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01` ) ( slice_of_str `vendor=opaque` ) )
}

@ everything → v {
    : TraceSpan s ( trace_span `whole` )
    ( trace_str s `text` `abc` )
    ( trace_text s `slice` ( slice_of_str `def` ) )
    ( trace_int s `whole` 7 )
    ( trace_float s `half` 0.5 )
    ( trace_bool s `yes` T )
    ( trace_int s `whole` 8 )
    ( trace_attrs s ( one_attr `sixth` 6 ) )
    ( trace_str s `seventh` `one too many` )
    ( trace_event s `first` )
    ( trace_event_with s `second` ( one_attr `size` 1 ) )
    ( trace_event s `third` )
    ( trace_link s ( far ) ( one_attr `why` 2 ) )
    ( trace_link s ( far ) ( otel_attrs ) )
    ( trace_name s `renamed` )
    ( trace_error s `timeout` `no answer` )
}

@ kinds → v {
    : TraceSpan _a ( trace_span_kind ( otel_scope `lib` `1` ) `server` TRACE_SERVER )
    : TraceSpan ok ( trace_span_kind 0 `ok` TRACE_CLIENT )
    ( trace_ok ok )
    ( trace_error ok `late` `it had said ok` )
    : TraceSpan near ( trace_span_nearest TRACE_SERVER )
    ( trace_str near `told` `later` )
    : TraceSpan here ( trace_span_current )
    ( trace_str here `told` `here` )
}

@ specs → v {
    : ~ TraceSpec spec ( trace_spec `spec` )
    = . spec root T
    = . spec start_ns 5
    = . spec kind TRACE_PRODUCER
    ( otel_attr_int . spec attrs `given` 1 )
    ( vec_push [TraceLink] . spec links @ TraceLink { ( far ) ( otel_attrs ) } )
    : TraceSpan s ( trace_span_with spec )
    ( trace_end_at s 9 )
    ( trace_str s `after` `the end` )
    ( nurl_println ? ( trace_recording s ) `it goes on` `it has ended` )
}

// The context of a span is what its children are under.
@ contexts → v {
    : TraceSpan s ( trace_span_from ( far ) 0 `from far` TRACE_CONSUMER )
    : SpanContext c ( trace_span_context s )
    : SpanContext now ( trace_current )
    : SpanContext theirs ( far )
    ( nurl_println ? && && == . c span . now span == . c hi . theirs hi == . c lo . theirs lo `the span's own, in the caller's trace` `another` )
    ( nurl_println ( tracestate_text . c state ) )
    ( trace_with ( far ) \ → v { : TraceSpan _t ( trace_span `under far` ) } )
    : SpanContext none ( trace_span_context ( trace_span_none ) )
    ( nurl_println ? == . none span . now span `nothing's is the current one` `another` )
}

@ asynchronous → v {
    : TraceAsyncSpan a ( trace_async_span ( trace_spec `job` ) )
    : TraceAsyncSpan plain ( trace_async_span_kind 0 `plain job` TRACE_CLIENT )
    : TraceSpan _beside ( trace_span `beside` )
    : Fiber f ( spawn_joinable \ → v {
        : TraceSpan s ( trace_async_enter a )
        ( trace_int s `step` 1 )
        : TraceSpan _t ( trace_span `in the job` )
    } )
    ( fiber_join f )
    ( nurl_println ? == . ( trace_async_context plain ) span . ( trace_current ) span `current` `apart` )
    : TraceAsyncSpan first ( trace_async_span_from ( span_context_none ) 0 `a trace of its own` TRACE_SERVER )
    : TraceAsyncSpan under ( trace_async_span_from ( trace_async_context first ) 0 `under it` TRACE_CLIENT )
    ( nurl_println ? == . ( trace_async_context first ) lo . ( trace_async_context plain ) lo `one trace` `two traces` )
    ( nurl_println ? == . ( trace_async_context first ) lo . ( trace_async_context under ) lo `one trace` `two traces` )
}

@ panics → v {
    : !v PanicInfo _r ( recover \ → v {
        : TraceSpan _s ( trace_span `falls` )
        ( panic `over` )
    } )
    : TraceSpan s ( trace_span `caught` )
    ( trace_panicked s `by the code` )
}

@ suppressed → v {
    : TraceScope _x ( trace_suppress )
    : TraceSpan s ( trace_span `never seen` )
    ( nurl_println ? ( trace_suppressed ) `suppressed` `not suppressed` )
    ( nurl_println ? ( trace_recording s ) `recorded` `nothing` )
}

@ all → v {
    ( everything )
    ( kinds )
    ( specs )
    ( contexts )
    ( asynchronous )
    ( panics )
    ( suppressed )
}

@ main → i {
    : Atomic started ( atomic_new 0 )
    ( all )
    ( tell `without an SDK` )
    : i _sdk1 ( install TRACE_SAMPLE_ALL F started )
    ( all )
    ( tell `with one` )
    : i _sdk2 ( install TRACE_SAMPLE_NONE F started )
    ( everything )
    ( kinds )
    ( tell `none sampled` )
    ( nurl_println ( nurl_str_int ( atomic_load started ) ) )
    : i last ( install TRACE_SAMPLE_ALL T started )
    ? T {
        : TraceSpan _s ( trace_span `asked for` )
        : TraceSpan _t ( trace_span `never` )
        ( nurl_println ( tracestate_text . ( trace_current ) state ) )
    } {}
    ( tell `a sampler of its own` )
    ( trace_uninstall last )
    ( everything )
    ( tell `uninstalled` )
    ^ 0
}
