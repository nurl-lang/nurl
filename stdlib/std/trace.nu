// stdlib/std/trace.nu — the trace the running code works for, and the spans
// it adds to it: OpenTelemetry's tracing API.
//
// Every fiber, and every thread outside fibers, has a current span. What it
// starts, a fiber or a thread, begins with the same one, and two requests
// served at once never see each other's.
//
//   @ load_user i id → !User DbErr {
//       : TraceSpan s ( trace_span `load user` )
//       ( trace_int s `user.id` id )
//       …
//   }
//
// `trace_span` starts a child of the current span and makes it current. It
// ends when its scope does, whichever way that is left; the span before it is
// current again. After a panic it ends as an error.
//
// A library writes spans and never chooses where they go. Where a program
// installs no SDK (packages/otel), or this trace is not sampled, nothing is
// recorded: no string is built and nothing is allocated.
//
// SPANS
//   ( trace_span name )                      → TraceSpan
//   ( trace_span_kind scope name kind )      → TraceSpan    TRACE_SERVER, TRACE_CLIENT, …;
//                                                           scope: stdlib/std/otel_scope.nu
//   ( trace_span_from ctx scope name kind )  → TraceSpan    a child of `ctx`, a caller's;
//                                                           of none, a trace's first
//   ( trace_span_with spec )                 → TraceSpan    with a TraceSpec: parent, start
//                                                           time, attributes, links
//   ( trace_span_current )                   → TraceSpan    the one the code works for
//   ( trace_span_nearest kind )              → TraceSpan    …or the nearest of a kind under it
//   ( trace_recording s )                    → b            F: nothing given to it is kept
//   ( trace_span_context s )                 → SpanContext
//   ( trace_str s key v )                    → v            and trace_text, trace_int,
//                                                           trace_float, trace_bool
//   ( trace_attrs s attrs )                  → v            several at once
//   ( trace_fill s ) ( trace_filled s )                     …written straight into the record
//   ( trace_event s name )                   → v
//   ( trace_event_with s name attrs )        → v
//   ( trace_link s ctx attrs )               → v
//   ( trace_name s name )                    → v            a better one, known later
//   ( trace_ok s )                           → v
//   ( trace_error s type message )           → v            error.type, and status Error
//   ( trace_panicked s message )             → v            …for a panic the code caught itself
//   ( trace_end s )                          → v            before its scope does
//   ( trace_end_at s ns )                    → v            …at this time of day, in ns
//
// Give what is known when the span starts in its TraceSpec: a sampler sees
// only that.
//
// SPANS THAT OUTLIVE THE CODE THAT STARTED THEM
//   ( trace_async_span spec )  → TraceAsyncSpan  not current; ends when dropped
//   ( trace_async_span_kind scope name kind )  the same, nothing given but that
//   ( trace_async_span_from ctx scope name kind )  …a child of `ctx`; of none, a
//                                                trace's first
//   ( trace_async_enter a )    → TraceSpan       current here until the scope ends
//   ( trace_async_ref a )      → TraceSpan       …not current either: what trace_str,
//                                                trace_error, trace_end are given
//   ( trace_async_context a )  → SpanContext
//
// THE CONTEXT
//   ( trace_current )        → SpanContext  none outside a trace
//   ( trace_active )         → b
//   ( trace_enter ctx )      → TraceScope   ctx is current until the scope ends
//   ( trace_with ctx body )  → v            …while body runs
//   ( trace_propagate on )   → v            F: it stays in this program, and callers'
//                                           stay out
//
// A server enters the context a request came with
// (stdlib/ext/http_trace.nu). A value that goes to other code by another
// road, in a message through a channel, takes its context along as a field,
// and the code that handles it enters that.

$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/span_data.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace_context.nu`

: i TRACE_INTERNAL 1
: i TRACE_SERVER 2
: i TRACE_CLIENT 3
: i TRACE_PRODUCER 4
: i TRACE_CONSUMER 5

// ── the current span ───────────────────────────────────────────────

: TraceEntry { SpanContext ctx TraceSpanRef span }

// What one fiber or thread works for: the newest entry in place, since that
// is what everybody asks for, and those it stands on (a null Vec before the
// second entry). `depth` counts both.
: TraceStack { TraceEntry top i depth ( Vec TraceEntry ) under }

// What a new fiber or thread begins with: the current one, and nothing under
// it.
@ TraceStack_clone TraceStack t → TraceStack {
    ^ @ TraceStack { ( mem_dup . t top ) ? > . t depth 0 1 0 @ ( Vec TraceEntry ) { # s 0 } }
}

@ TraceStack_drop sink TraceStack t → v {}

// (fiber_local_once's word.)
: ~ i g_trace 0

// This context's, null while nothing was entered in it.
inline @ __stack → *TraceStack {
    : i key ( nurl_atomic_i64_load # *u ( mem_addr g_trace ) )
    ^ ? <= key 0 # *TraceStack 0 # *TraceStack ( nurl_local_at - key 1 )
}

// An entry whose owner has left it before the ones above it.
: i __TRACE_LEFT 2097152

@ __entry_none → TraceEntry { ^ @ TraceEntry { ( span_context_none ) ( _span_ref_none ) } }

// `now` becomes current; the number to leave it by.
@ __trace_push sink TraceEntry now → i {
    : ( FiberLocal TraceStack ) l ( fiber_local_once [TraceStack] # *u ( mem_addr g_trace ) )
    ^ ( __trace_push_on # *TraceStack ( nurl_local_place # i . l key ) now )
}

@ __trace_push_on * TraceStack t sink TraceEntry now → i {
    ? > . t depth 0 {
        ? == 0 # i . . t under ctl { = . t under ( vec_new [TraceEntry] ) } {}
        ( vec_push [TraceEntry] . t under ( mem_replace [TraceEntry] . t top now ) )
    } { = . t top now }
    = . t depth + . t depth 1
    ^ . t depth
}

// Entry `k` is left. Mostly it is the current one, and what it stands on is
// current again; one that is not goes when those above it have.
@ __trace_pop i k → v {
    : *TraceStack t ( __stack )
    ? == 0 # i t { ^ } {}
    ? > k . t depth { ^ } {}
    ? < k . t depth {
        ( vec_put [TraceEntry] . t under - k 1 @ TraceEntry {
            @ SpanContext { # u64 0 # u64 0 # u64 0 __TRACE_LEFT ( tracestate_none ) } ( _span_ref_none )
        } )
        ^
    } {}
    ~ T {
        = . t depth - . t depth 1
        ? == . t depth 0 { = . t top ( __entry_none ) ^ } {}
        = . t top ?? ( vec_pop [TraceEntry] . t under ) { T e → e F → ( __entry_none ) }
        ? == 0 & . . . t top ctx flags __TRACE_LEFT { ^ } {}
    }
}

@ trace_current → SpanContext {
    : *TraceStack t ( __stack )
    ? == 0 # i t { ^ ( span_context_none ) } {}
    ^ ( mem_dup . . t top ctx )
}

@ trace_active → b {
    : *TraceStack t ( __stack )
    ^ && != 0 # i t ( span_context_valid . . t top ctx )
}

: TraceScope { i at }

% NotSend TraceScope {}

@ TraceScope_drop sink TraceScope t → v { ( __trace_pop . t at ) }

@ trace_enter SpanContext c → TraceScope {
    ^ @ TraceScope { ( __trace_push @ TraceEntry { ( mem_dup c ) ( _span_ref_none ) } ) }
}

@ trace_with SpanContext c ( @ v ) body → v {
    : TraceScope _t ( trace_enter c )
    ( body )
}

// Code that must leave no trace of its own: the thread that sends spans, say.
// It and what it starts have no spans, and hand no trace on.
: i TRACE_SUPPRESSED 1048576

@ trace_suppress → TraceScope {
    ^ ( trace_enter @ SpanContext { # u64 0 # u64 0 # u64 0 TRACE_SUPPRESSED ( tracestate_none ) } )
}

// Does a trace go from service to service: a caller's into this program, the
// current one along with what it asks others? It does; an SDK may be told
// otherwise (OTEL_PROPAGATORS).
: ~ b g_trace_crosses T

@ trace_propagate b on → v { = g_trace_crosses on }

inline @ trace_crosses → b { ^ g_trace_crosses }

@ trace_suppressed → b {
    : *TraceStack t ( __stack )
    ^ && != 0 # i t != 0 & . . . t top ctx flags TRACE_SUPPRESSED
}

// ── the SDK ────────────────────────────────────────────────────────
//
// 0: none, and every span is nothing at all. The one installed is never
// freed, for a span may be asking it as another takes its place. Each names the
// one before it, from `g_trace_sdks`, the last.
//
// (Plain words, and nothing made as the program starts: every program that
// speaks HTTP has them.)

: ~ i g_trace_sdk 0
: ~ i g_trace_sdks 0
: ~ i g_trace_clock 0

: TraceInstalledSdk { TraceSdk sdk i before }

// It begins the spans from now on, and is told the end of those it began. The
// answer is its number, for trace_uninstall.
@ trace_install sink TraceSdk sdk → i {
    ( trace_clock_sync )
    : *TraceInstalledSdk now # *TraceInstalledSdk ( nurl_zalloc Z TraceInstalledSdk )
    = . now sdk sdk
    : *u last # *u ( mem_addr g_trace_sdks )
    ~ T {
        : i before ( nurl_atomic_i64_load last )
        = . now before before
        ? == before ( nurl_atomic_i64_cas last before # i now ) {
            ( nurl_atomic_i64_store # *u ( mem_addr g_trace_sdk ) # i now )
            ^ # i now
        } {}
    }
}

// It begins no more spans. One installed since goes on.
@ trace_uninstall i sdk → v { : i _was ( nurl_atomic_i64_cas # *u ( mem_addr g_trace_sdk ) sdk 0 ) }

// Is there an SDK that records spans?
inline @ trace_on → b { ^ != 0 g_trace_sdk }

// A span reads one clock, the monotonic one, and `g_trace_clock` turns its
// time into the time of day. The SDK sets it now and then, as the time of
// day is adjusted.
@ trace_clock_sync → v { = g_trace_clock - ( nurl_realtime_ns ) ( nurl_monotonic_ns ) }

// ── starting ───────────────────────────────────────────────────────

// A handle: the record, nothing where none is kept, and the entry it is
// current by (__trace_push). `does`: what is this value's to do as it goes.
: TraceSpan { TraceSpanRef ref i at i does }

: i __SPAN_ENDS 1
: i __SPAN_LEAVES 2

% NotSend TraceSpan {}

: TraceSpec {
    i scope s name i kind
    ? SpanContext parent  // F: the current span
    b root  // no parent at all
    i start_ns  // time of day; 0: now
    OtelAttrs attrs
    ( Vec TraceLink ) links
}

: TraceLink { SpanContext ctx OtelAttrs attrs }

@ trace_spec s name → TraceSpec {
    ^ @ TraceSpec { 0 name TRACE_INTERNAL @ ?SpanContext { F } F 0 ( otel_attrs ) ( vec_new [TraceLink] ) }
}

inline @ __span_nothing → TraceSpan { ^ @ TraceSpan { ( _span_ref_none ) 0 0 } }

// A span that is none: what a function returns where it starts no span.
inline @ trace_span_none → TraceSpan { ^ ( __span_nothing ) }

// A span's record holds its bytes in a buffer the last span of this thread
// left (core/vec.nu's stash).
: i __SPAN_STASH 4
: i __SPAN_ROOM 512
: i __SPAN_KEEP 4096

@ __span_bytes → ( Vec u ) { ^ ( vec_unstash [u] __SPAN_STASH __SPAN_ROOM ) }

// The place kept for a name (stdlib/std/span_data.nu).
: i __NAME_ROOM 64

@ __span_new * TraceSdk sdk SpanContext ctx SpanContext parent b has_parent i scope i kind i start_ns → TraceSpanRef {
    : TraceLimits l . sdk limits
    : i tick ( nurl_monotonic_ns )
    : ( Vec u ) bytes ( __span_bytes )
    : b _ok ( vec_set_len [u] bytes __NAME_ROOM )
    : *( RcBox TraceSpanCell ) box ( _span_cell_new )
    = . box value @ TraceSpanCell {
        0
        @ TraceSpanData {
            ( mem_dup ctx )
            ? has_parent . parent span # u64 0 . parent flags
            scope kind
            ? != start_ns 0 start_ns + tick g_trace_clock
            ? != start_ns 0 - start_ns g_trace_clock tick
            0
            0 @ ?String { F }
            @ OtelAttrs { bytes _SPAN_ATTR 0 0 . l attrs . l chars # u64 0 } 0 __NAME_ROOM
            0 0 0 0
            l # i sdk F
        }
    }
    ^ @ TraceSpanRef { ( shared_from_word [TraceSpanCell] # i box ) }
}

// The share of traces to record, by the parent.
@ __span_share * TraceSdk sdk b has_parent i pf → i {
    ^ ? ! has_parent . sdk root ? != 0 & pf TRACE_REMOTE
    ? != 0 & pf TRACE_SAMPLED . sdk remote_sampled . sdk remote_unsampled
    ? != 0 & pf TRACE_SAMPLED . sdk local_sampled . sdk local_unsampled
}

// How a span begins: under `parent`, or as a trace's first where that is
// none. (The caller has seen that spans are not suppressed.) Nothing is given
// but the name and the kind, and no hook of the SDK's asks for more:
// __span_begin is for the rest.
@ __span_begin_plain * TraceSdk sdk i scope s name i kind SpanContext parent → TraceEntry {
    : b has_parent ( span_context_valid parent )
    : i pf . parent flags
    : u64 hi ? has_parent . parent hi # u64 ( nurl_rand_id )
    : u64 lo ? has_parent . parent lo # u64 ( nurl_rand_id )
    : b sampled >= # i & lo # u64 72057594037927935 ( __span_share sdk has_parent pf )
    : SpanContext ctx @ SpanContext {
        hi lo # u64 ( nurl_rand_id )
        | ? sampled TRACE_SAMPLED 0 ? has_parent & pf TRACE_RANDOM TRACE_RANDOM
        ? has_parent ( TraceState_share . parent state ) ( tracestate_none )
    }
    ? ! sampled { ^ @ TraceEntry { ctx ( _span_ref_none ) } } {}
    : TraceSpanRef ref ( __span_new sdk ctx parent has_parent scope kind 0 )
    // (Nobody else knows it yet: no lock.)
    ( __span_set_name ( _span_new_data ref ) name )
    ^ @ TraceEntry { ctx ref }
}

// `spec` null: nothing is given but the name and the kind.
@ __span_begin * TraceSdk sdk i scope s name i kind SpanContext parent * TraceSpec spec → ?TraceEntry {
    : b has_parent ( span_context_valid parent )
    : i pf . parent flags

    : u64 hi ? has_parent . parent hi # u64 ( nurl_rand_id )
    : u64 lo ? has_parent . parent lo # u64 ( nurl_rand_id )
    : ~ b sampled >= # i & lo # u64 72057594037927935 ( __span_share sdk has_parent pf )
    : ~ b record sampled
    : ~ TraceState state ? has_parent ( TraceState_share . parent state ) ( tracestate_none )
    : ~ ? OtelAttrs extra @ ?OtelAttrs { F }
    ?? . sdk sampler {
        T sampler → {
            : ( @ TraceSampleAnswer TraceSampleAsk ) sdk_sampler . # *( ArcImpl ( @ TraceSampleAnswer TraceSampleAsk ) ) . sampler ctl value
            : TraceSampleAnswer a ( sdk_sampler @ TraceSampleAsk {
                ? has_parent ( mem_dup parent ) ( span_context_none ) hi lo name kind
                ? == 0 # i spec ( otel_attrs ) ( mem_dup . spec attrs )
            } )
            = sampled . a sampled
            = record | . a record sampled
            = state ( TraceState_share . a state )
            = extra @ ?OtelAttrs { T ( mem_dup . a attrs ) }
        }
        F → {}
    }
    : SpanContext ctx @ SpanContext {
        hi lo # u64 ( nurl_rand_id )
        | ? sampled TRACE_SAMPLED 0 ? has_parent & pf TRACE_RANDOM TRACE_RANDOM
        state
    }
    ? ! record { ^ @ ?TraceEntry { T @ TraceEntry { ctx ( _span_ref_none ) } } } {}
    : TraceSpanRef ref ( __span_new sdk ctx parent has_parent scope kind ? == 0 # i spec 0 . spec start_ns )
    : *TraceSpanData d ( _span_open ref )
    ( __span_set_name d name )
    ? != 0 # i spec { ( __span_take_spec d spec ) } {}
    ?? extra { T a → { ( _attrs_merge . d attrs a ) } F → {} }
    ( _span_close ref )
    ?? . sdk started { T started → { : ( @ v TraceSpanRef SpanContext ) sdk_started . # *( ArcImpl ( @ v TraceSpanRef SpanContext ) ) . started ctl value ( sdk_started ref ? has_parent parent ( span_context_none ) ) } F → {} }
    ^ @ ?TraceEntry { T @ TraceEntry { ctx ref } }
}

// A new span, current until its handle goes.
@ __span_enter sink ? TraceEntry begun → TraceSpan {
    ?? begun {
        T e → {
            : TraceSpanRef ref ( TraceSpanRef_share . e span )
            : i ends ? ( _span_ref_is_none ref ) 0 __SPAN_ENDS
            ^ @ TraceSpan { ref ( __trace_push e ) | ends __SPAN_LEAVES }
        }
        F → { ^ ( __span_nothing ) }
    }
}

@ __span_take_spec * TraceSpanData d * TraceSpec spec → v {
    ( _attrs_merge . d attrs . spec attrs )
    : ( Vec TraceLink ) links . spec links
    : ~ i k 0
    ~ < k ( vec_len [TraceLink] links ) {
        : TraceLink l ( vec_at [TraceLink] links k )
        ( __span_add_link d . l ctx . l attrs )
        = k + k 1
    }
}

@ __span_plain i scope s name i kind → TraceSpan { ^ ( __span_under ( trace_current ) scope name kind ) }

@ __span_under SpanContext parent i scope s name i kind → TraceSpan {
    : *TraceStack t ( __stack )
    ? && != 0 # i t != 0 & . . . t top ctx flags TRACE_SUPPRESSED { ^ ( __span_nothing ) } {}
    // (Read once: another thread may uninstall it meanwhile.)
    : *TraceSdk sdk # *TraceSdk g_trace_sdk
    ? == 0 # i sdk { ^ ( __span_nothing ) } {}
    ? || ?? . sdk sampler { T _ → T F → F } ?? . sdk started { T _ → T F → F } {
        ^ ( __span_enter ( __span_begin sdk scope name kind parent # *TraceSpec 0 ) )
    } {}
    : TraceEntry e ( __span_begin_plain sdk scope name kind parent )
    : TraceSpanRef ref ( TraceSpanRef_share . e span )
    : i does ? ( _span_ref_is_none ref ) __SPAN_LEAVES | __SPAN_ENDS __SPAN_LEAVES
    ^ @ TraceSpan { ref ? == 0 # i t ( __trace_push e ) ( __trace_push_on t e ) does }
}

inline @ trace_span s name → TraceSpan {
    ^ ? ( trace_on ) ( __span_plain 0 name TRACE_INTERNAL ) ( __span_nothing )
}

inline @ trace_span_kind i scope s name i kind → TraceSpan {
    ^ ? ( trace_on ) ( __span_plain scope name kind ) ( __span_nothing )
}

inline @ trace_span_from SpanContext parent i scope s name i kind → TraceSpan {
    ^ ? ( trace_on ) ( __span_under parent scope name kind ) ( __span_nothing )
}

@ trace_span_with sink TraceSpec spec → TraceSpan {
    ? ! ( trace_on ) { ^ ( __span_nothing ) } {}
    : ~ TraceSpec own spec
    ^ ( __span_enter ( __span_from own ) )
}

@ __span_from inout TraceSpec spec → ?TraceEntry {
    : *TraceSdk sdk # *TraceSdk g_trace_sdk
    ? || == 0 # i sdk ( trace_suppressed ) { ^ @ ?TraceEntry { F } } {}
    : SpanContext parent ? . spec root ( span_context_none ) ?? . spec parent { T c → ( mem_dup c ) F → ( trace_current ) }
    ^ ( __span_begin sdk . spec scope . spec name . spec kind parent ( mem_addr spec ) )
}

@ trace_span_current → TraceSpan {
    : *TraceStack t ( __stack )
    ? == 0 # i t { ^ ( __span_nothing ) } {}
    ^ @ TraceSpan { ( TraceSpanRef_share . . t top span ) . t depth 0 }
}

// The nearest span of `kind` this code works for, itself or one it stands on.
@ trace_span_nearest i kind → TraceSpan {
    : i at ( __nearest kind )
    ? == at 0 { ^ ( __span_nothing ) } {}
    ^ @ TraceSpan { ( TraceSpanRef_share ( __entry_ref ( __stack ) at ) ) at 0 }
}

// Its entry's number, 0 where there is none.
@ __nearest i kind → i {
    : *TraceStack t ( __stack )
    ? == 0 # i t { ^ 0 } {}
    : ~ i at . t depth
    ~ > at 0 {
        : TraceSpanRef r ( __entry_ref t at )
        ? && ! ( _span_ref_is_none r ) == kind . . ( shared_ptr [TraceSpanCell] . r ctl ) data kind { ^ at } {}
        = at - at 1
    }
    ^ 0
}

inline @ __entry_ref * TraceStack t i at → TraceSpanRef {
    ^ ? == at . t depth . . t top span . ( vec_at [TraceEntry] . t under - at 1 ) span
}

// The nearest server's or client's record to write into, held as trace_fill
// holds one: _span_nearest_filled lets it go. Null where there is none. For
// one who writes and is done, without a handle.
@ _span_nearest_fill i kind → *TraceSpanData {
    : i at ( __nearest kind )
    ? == at 0 { ^ # *TraceSpanData 0 } {}
    ^ ( _span_open ( __entry_ref ( __stack ) at ) )
}

inline @ _span_nearest_filled * TraceSpanData d → v {
    ( _brief_unlock # *u - # i d ( mem_offset_of [TraceSpanCell] data ) )
}

// Does a sampler look at more than the parent and the trace's number? What is
// known of a span then goes into its TraceSpec.
@ trace_sampler_asks → b {
    : *TraceSdk sdk # *TraceSdk g_trace_sdk
    ^ && != 0 # i sdk ?? . sdk sampler { T _ → T F → F }
}

// ── ending ─────────────────────────────────────────────────────────

// The message of the panic this code is being unwound by, or empty.
& `c` @ nurl_panic_unwinding → s

// `end_ns`: the time of day, 0 for now.
@ __span_finish TraceSpanRef ref i end_ns → v {
    : *TraceSpanData d ( _span_open ref )
    ? == 0 # i d { ^ } {}
    : s why ( nurl_panic_unwinding )
    ? != 0 ( nurl_str_len why ) { ( __span_panicked d why ) } {}
    = . d end_ns ? != end_ns 0 end_ns + . d start_ns - ( nurl_monotonic_ns ) . d start_tick
    = . d ended T
    : *TraceSdk sdk # *TraceSdk . d sdk
    // (Out of its field, not by arc_get: a closure a call answers is a copy.)
    : ( @ v inout TraceSpanData ) sdk_ended . # *( ArcImpl ( @ v inout TraceSpanData ) ) . . sdk ended ctl value
    : ~ * TraceSpanCell c ( shared_ptr [TraceSpanCell] . ref ctl )
    ( sdk_ended . c data )
    // The bytes were for whoever was told: the buffer is the next span's.
    ( vec_stash [u] __SPAN_STASH ( _attrs_take_bytes . d attrs ) __SPAN_KEEP )
    ( _span_close ref )
}

@ __span_panicked * TraceSpanData d s why → v {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a `exception.type` `panic` )
    ( otel_attr_str a `exception.message` why )
    ( __span_add_event d `exception` a )
    ( __span_set_error d `panic` why )
}

// A panic with this message, caught by whoever serves many: an exception
// event, and status Error.
@ trace_panicked TraceSpan s s why → v {
    : *TraceSpanData d ( trace_fill s )
    ? == 0 # i d { ^ } {}
    ( __span_panicked d why )
    ( trace_filled s )
}

@ trace_end_at TraceSpan s i ns → v { ? ( __span_has_record s ) { ( __span_finish . s ref ns ) } {} }

@ trace_end TraceSpan s → v { ( trace_end_at s 0 ) }

inline @ TraceSpan_drop sink TraceSpan s → v { ? != 0 . s does { ( __span_goes . s ref . s at . s does ) } {} }

@ __span_goes TraceSpanRef ref i at i does → v {
    ? != 0 & does __SPAN_ENDS { ( __span_finish ref 0 ) } {}
    ? != 0 & does __SPAN_LEAVES { ( __trace_pop at ) } {}
}

// ── what a span is given ───────────────────────────────────────────

// Is there a record? (It may be over: _span_open says.)
inline @ __span_has_record TraceSpan s → b { ^ ! ( _span_ref_is_none . s ref ) }

// Would what the span is given be kept? Not when nothing records it, and not
// after its end.
inline @ trace_recording TraceSpan s → b { ^ && ( __span_has_record s ) ( __span_goes_on . s ref ) }

@ __span_goes_on TraceSpanRef r → b {
    : *TraceSpanData d ( _span_open r )
    ? == 0 # i d { ^ F } {}
    ( _span_close r )
    ^ T
}

// The context to hand on for this span's work. Where the span is nothing,
// that is the one the code runs under.
@ trace_span_context TraceSpan s → SpanContext {
    ? ( __span_has_record s ) { ^ ( mem_dup . . ( shared_ptr [TraceSpanCell] . . s ref ctl ) data ctx ) } {}
    : *TraceStack t ( __stack )
    ? && != 0 # i t && > . s at 0 < . s at . t depth { ^ ( mem_dup . ( vec_at [TraceEntry] . t under - . s at 1 ) ctx ) } {}
    ^ ( trace_current )
}

inline @ trace_str TraceSpan s s key s v → v { ( trace_text s key ( slice_of_str v ) ) }

inline @ trace_text TraceSpan s s key ( Slice u ) v → v {
    ? ( __span_has_record s ) { ( __span_text . s ref key ( nurl_str_len key ) ( _attr_bit key ( nurl_str_len key ) ) v ) } {}
}

@ __span_text TraceSpanRef r s key i kn u64 bit ( Slice u ) v → v {
    : *TraceSpanData d ( _span_open r )
    ? == 0 # i d { ^ } {}
    ( _attr_text . d attrs key kn bit v )
    ( _span_close r )
}

inline @ trace_int TraceSpan s s key i v → v { ? ( __span_has_record s ) { ( __span_int . s ref key ( nurl_str_len key ) ( _attr_bit key ( nurl_str_len key ) ) v ) } {} }

@ __span_int TraceSpanRef r s key i kn u64 bit i v → v {
    : *TraceSpanData d ( _span_open r )
    ? == 0 # i d { ^ } {}
    ( _attr_int . d attrs key kn bit v )
    ( _span_close r )
}

inline @ trace_float TraceSpan s s key f v → v { ? ( __span_has_record s ) { ( __span_float . s ref key ( nurl_str_len key ) ( _attr_bit key ( nurl_str_len key ) ) v ) } {} }

@ __span_float TraceSpanRef r s key i kn u64 bit f v → v {
    : *TraceSpanData d ( _span_open r )
    ? == 0 # i d { ^ } {}
    ( _attr_float . d attrs key kn bit v )
    ( _span_close r )
}

inline @ trace_bool TraceSpan s s key b v → v { ? ( __span_has_record s ) { ( __span_bool . s ref key ( nurl_str_len key ) ( _attr_bit key ( nurl_str_len key ) ) v ) } {} }

@ __span_bool TraceSpanRef r s key i kn u64 bit b v → v {
    : *TraceSpanData d ( _span_open r )
    ? == 0 # i d { ^ } {}
    ( _attr_bool . d attrs key kn bit v )
    ( _span_close r )
}

@ trace_attrs TraceSpan s OtelAttrs a → v {
    ? ! ( __span_has_record s ) { ^ } {}
    : *TraceSpanData d ( _span_open . s ref )
    ? == 0 # i d { ^ } {}
    ( _attrs_merge . d attrs a )
    ( _span_close . s ref )
}

// For an instrumentation that says much at once: the record, held, to write
// into `. d attrs` with stdlib/std/otel_attrs.nu's writers; null where nothing would
// keep it. trace_filled lets it go, before anything that may wait.
inline @ trace_fill TraceSpan s → *TraceSpanData {
    ^ ? ( __span_has_record s ) ( _span_open . s ref ) # *TraceSpanData 0
}

inline @ trace_filled TraceSpan s → v { ( _span_close . s ref ) }

// ── events and links ───────────────────────────────────────────────

// Room in the span for one more field of `n` bytes?
@ __span_fits * TraceSpanData d i n → b { ^ <= + ( vec_len [u] . . d attrs bytes ) n OTEL_ATTRS_MAX_BYTES }

// The collection `a` cut to `max` attributes, by which a limit of the
// span's own (event_attrs, link_attrs) holds for one built without it.
@ __attrs_within OtelAttrs a i max i chars → OtelAttrs {
    : ~ OtelAttrs out ( otel_attrs_limited max chars )
    ( _attrs_merge out a )
    ^ out
}

@ __span_add_event * TraceSpanData d s name OtelAttrs given → v {
    ? >= . d events . . d limits events { = . d events_dropped + . d events_dropped 1 ^ } {}
    : OtelAttrs a ( __attrs_within given . . d limits event_attrs . . d limits chars )
    : String nm ( _text_repaired ( slice_of_str name ) -1 )
    : i n ( string_len nm )
    : i attrs_n ( vec_len [u] . a bytes )
    : i body + + + 9 ( _wire_opt_field_len n ) attrs_n ? > . a dropped 0 + 1 ( _wire_varint_len . a dropped ) 0
    ? ! ( __span_fits d body ) { = . d events_dropped + . d events_dropped 1 ^ } {}
    = . d events + . d events 1
    : ( Vec u ) out . . d attrs bytes
    : *u p ( _wire_room out + 12 body )
    : ~ i at ( _wire_put_tag_len p 0 _SPAN_EVENT body )
    = . p at # u 9
    = at ( _wire_put_le p + at 1 + . d start_ns - ( nurl_monotonic_ns ) . d start_tick 8 )
    ? > n 0 { = at ( _wire_put_bytes p at 18 # *u ( string_data nm ) n ) } {}
    ( _wire_wrote out at )
    ( _attrs_copy out a 26 )
    ? > . a dropped 0 {
        : *u q ( _wire_room out 11 )
        ( _wire_wrote out ( _wire_put_tag_len q 0 32 . a dropped ) )
    } {}
}

@ trace_event_with TraceSpan s s name OtelAttrs a → v {
    ? ! ( __span_has_record s ) { ^ } {}
    : *TraceSpanData d ( _span_open . s ref )
    ? == 0 # i d { ^ } {}
    ( __span_add_event d name a )
    ( _span_close . s ref )
}

@ trace_event TraceSpan s s name → v {
    ? ( __span_has_record s ) { ( trace_event_with s name ( otel_attrs ) ) } {}
}

@ __span_add_link * TraceSpanData d SpanContext to OtelAttrs given → v {
    ? ! ( span_context_valid to ) { ^ } {}
    ? >= . d links . . d limits links { = . d links_dropped + . d links_dropped 1 ^ } {}
    : OtelAttrs a ( __attrs_within given . . d limits link_attrs . . d limits chars )
    : s state ( tracestate_text . to state )
    : i state_n ( nurl_str_len state )
    : i body + + + 33 ( _wire_opt_field_len state_n ) ( vec_len [u] . a bytes ) ? > . a dropped 0 + 1 ( _wire_varint_len . a dropped ) 0
    ? ! ( __span_fits d body ) { = . d links_dropped + . d links_dropped 1 ^ } {}
    = . d links + . d links 1
    : ( Vec u ) out . . d attrs bytes
    : *u p ( _wire_room out + 12 body )
    : ~ i at ( _wire_put_tag_len p 0 _SPAN_LINK body )
    = at ( _wire_put_tag_len p at 10 16 )
    = at ( _wire_put_be64 p at . to hi )
    = at ( _wire_put_be64 p at . to lo )
    = at ( _wire_put_tag_len p at 18 8 )
    = at ( _wire_put_be64 p at . to span )
    ? > state_n 0 { = at ( _wire_put_bytes p at 26 # *u state state_n ) } {}
    ( _wire_wrote out at )
    ( _attrs_copy out a 34 )
    : *u q ( _wire_room out 16 )
    = at ? > . a dropped 0 ( _wire_put_tag_len q 0 40 . a dropped ) 0
    = . q at # u 53
    ( _wire_wrote out ( _wire_put_le q + at 1 | 256 & . to flags 767 4 ) )
}

@ trace_link TraceSpan s SpanContext to OtelAttrs a → v {
    ? ! ( __span_has_record s ) { ^ } {}
    : *TraceSpanData d ( _span_open . s ref )
    ? == 0 # i d { ^ } {}
    ( __span_add_link d to a )
    ( _span_close . s ref )
}

// ── name and status ────────────────────────────────────────────────

@ __span_set_name * TraceSpanData d s name → v { ( _span_name_words d ( slice_of_str name ) ( slice_empty [u] ) ) }

// "first second", or `first` alone: put together here, not in a String of the
// caller's.
@ _span_name_words * TraceSpanData d ( Slice u ) first ( Slice u ) second → v {
    ? ! && ( _text_is_ascii first ) ( _text_is_ascii second ) {
        : String whole ( string_from_slice first 0 . first len )
        ? > . second len 0 { ( string_push_char whole 32 ) ( string_push_window whole second 0 . second len ) } {}
        : String clean ( _text_repaired ( string_bytes whole ) -1 )
        ( __span_put_name d ( string_bytes clean ) ( slice_empty [u] ) )
        ^
    } {}
    ( __span_put_name d first second )
}

@ __span_put_name * TraceSpanData d ( Slice u ) a ( Slice u ) b → v {
    : i n + . a len ? > . b len 0 + 1 . b len 0
    : i head ( _wire_field_len n )
    ? > + head 2 . d name_end { ? ! ( __span_name_room d + head 2 ) { ^ } {} } {}
    : *u p ( vec_data [u] . . d attrs bytes )
    : i start - . d name_end head
    // What is before it: field 0 of the message, bytes. The length of the
    // length is what fits.
    : ~ i vl 1
    ~ > ( _wire_varint_len - - start 1 vl ) vl { = vl + vl 1 }
    : i _pad ( _wire_put_tag_len p 0 2 - - start 1 vl )
    : ~ i at ( _wire_put_tag_len p start _SPAN_NAME n )
    = at ( _wire_put_raw p at . a data . a len )
    ? > . b len 0 {
        = . p at # u 32
        : i _end ( _wire_put_raw p + at 1 . b data . b len )
    } {}
    = . d name_at start
}

// A name longer than its place: the rest makes room. F: the span is too long
// for that, and keeps the name it has.
@ __span_name_room * TraceSpanData d i room → b {
    : i more - room . d name_end
    ? ! ( __span_fits d more ) { ^ F } {}
    : ( Vec u ) out . . d attrs bytes
    : i len ( vec_len [u] out )
    ( _vec_reserve_more [u] out more )
    : *u p ( vec_data [u] out )
    ( nurl_memmove # s + # i p room # s + # i p . d name_end - len . d name_end )
    : b _ok ( vec_set_len [u] out + len more )
    = . d name_end room
    ^ T
}

@ trace_name TraceSpan s s name → v {
    ? ! ( __span_has_record s ) { ^ } {}
    : *TraceSpanData d ( _span_open . s ref )
    ? == 0 # i d { ^ } {}
    ( __span_set_name d name )
    ( _span_close . s ref )
}

: i TRACE_STATUS_OK 1
: i TRACE_STATUS_ERROR 2

// The program says so, and no library's error changes it afterwards.
@ trace_ok TraceSpan s → v {
    ? ! ( __span_has_record s ) { ^ } {}
    : *TraceSpanData d ( _span_open . s ref )
    ? == 0 # i d { ^ } {}
    = . d status TRACE_STATUS_OK
    = . d message @ ?String { F }
    ( _span_close . s ref )
}

@ __span_set_error * TraceSpanData d s type s message → v {
    ? == . d status TRACE_STATUS_OK { ^ } {}
    ? != 0 ( nurl_str_len type ) { ( otel_attr_str . d attrs `error.type` type ) } {}
    = . d status TRACE_STATUS_ERROR
    // (Who has nothing to say leaves what was said before.)
    ? != 0 ( nurl_str_len message ) { = . d message @ ?String { T ( _text_repaired ( slice_of_str message ) . . d limits chars ) } } {}
}

@ trace_error TraceSpan s s type s message → v {
    ? ! ( __span_has_record s ) { ^ } {}
    : *TraceSpanData d ( _span_open . s ref )
    ? == 0 # i d { ^ } {}
    ( __span_set_error d type message )
    ( _span_close . s ref )
}

// ── spans that outlive the code that started them ──────────────────

// (`ctx`: a span nobody records has one to hand on all the same. No TraceSpan
// is in it: that one belongs to the thread it is current on, and this goes
// from thread to thread.)
: TraceAsyncSpan { TraceSpanRef ref SpanContext ctx }

// (It ends with the first of its owners that goes.)
@ TraceAsyncSpan_share TraceAsyncSpan a → TraceAsyncSpan { ^ @ TraceAsyncSpan { ( TraceSpanRef_share . a ref ) ( mem_dup . a ctx ) } }

@ TraceAsyncSpan_drop sink TraceAsyncSpan a → v {
    ? ! ( _span_ref_is_none . a ref ) { ( __span_finish . a ref 0 ) } {}
}

inline @ trace_async_none → TraceAsyncSpan { ^ @ TraceAsyncSpan { ( _span_ref_none ) ( span_context_none ) } }

@ __span_apart ? TraceEntry begun → TraceAsyncSpan {
    ?? begun {
        T e → { ^ @ TraceAsyncSpan { ( TraceSpanRef_share . e span ) ( mem_dup . e ctx ) } }
        F → { ^ ( trace_async_none ) }
    }
}

@ trace_async_span sink TraceSpec spec → TraceAsyncSpan {
    ? ! ( trace_on ) { ^ ( trace_async_none ) } {}
    : ~ TraceSpec own spec
    ^ ( __span_apart ( __span_from own ) )
}

// A child of the current span, with nothing given but its name and kind.
@ trace_async_span_kind i scope s name i kind → TraceAsyncSpan {
    ? ! ( trace_on ) { ^ ( trace_async_none ) } {}
    ^ ( trace_async_span_from ( trace_current ) scope name kind )
}

// A child of `parent`, or a trace's first where that is none.
@ trace_async_span_from SpanContext parent i scope s name i kind → TraceAsyncSpan {
    : *TraceSdk sdk # *TraceSdk g_trace_sdk
    ? || == 0 # i sdk ( trace_suppressed ) { ^ ( trace_async_none ) } {}
    ^ ( __span_apart ( __span_begin sdk scope name kind parent # *TraceSpec 0 ) )
}

@ trace_async_context TraceAsyncSpan a → SpanContext { ^ ( mem_dup . a ctx ) }

inline @ trace_async_ref TraceAsyncSpan a → TraceSpan { ^ @ TraceSpan { ( TraceSpanRef_share . a ref ) 0 0 } }

@ trace_async_enter TraceAsyncSpan a → TraceSpan {
    ? ! ( span_context_valid . a ctx ) { ^ ( __span_nothing ) } {}
    : TraceSpanRef ref ( TraceSpanRef_share . a ref )
    ^ @ TraceSpan { ref ( __trace_push @ TraceEntry { ( mem_dup . a ctx ) ( TraceSpanRef_share ref ) } ) __SPAN_LEAVES }
}
