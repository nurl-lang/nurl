// stdlib/ext/rpc_telemetry.nu — what is reported of an RPC call, a client's or
// a server's: a span and how long it took, by OpenTelemetry's conventions
// (opentelemetry.io/docs/specs/semconv/rpc), and the caller's trace and
// baggage in the metadata.
//
//   ( rpc_telemetry_on )      → b     packages/otel calls it; F: the calls have
//                                     another listener (rpc_watch.nu)
//
// Whether a server follows its callers' traces is HTTP's setting
// (http_telemetry.nu). Metadata, messages and a status' text are never
// recorded.

$ `stdlib/core/mem.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/ext/http_trace.nu`
$ `stdlib/ext/rpc_watch.nu`
$ `stdlib/std/baggage.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/semconv.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace.nu`

// `system`: a word of the library's or the package's. `began`: 0 where nobody
// keeps numbers. `over`: it has been reported.
: RpcTracing { TraceAsyncSpan span Baggage baggage b server s system String method String address i port i began b over }

// (A call that was dropped is a cancelled one.)
@ RpcTracing_drop sink RpcTracing t → v { ? ! . t over { ( __report t `CANCELLED` ? . t server 0 RPC_ERROR ) } {} }

// A call's number is the word of its Locked, which owns one share.
@ __rpc_word sink RpcTracing t → i {
    : ( Locked RpcTracing ) l ( locked_new [RpcTracing] t )
    ^ ( shared_into_word [( LockedImpl RpcTracing )] ( shared_clone [( LockedImpl RpcTracing )] . l ctl ) )
}

@ __rpc_of i at → ( Locked RpcTracing ) {
    : ( Shared ( LockedImpl RpcTracing ) ) theirs ( shared_from_word [( LockedImpl RpcTracing )] at )
    : ( Locked RpcTracing ) mine @ ( Locked RpcTracing ) { ( shared_clone [( LockedImpl RpcTracing )] theirs ) }
    ( mem_forget theirs )
    ^ mine
}

inline @ __wanted → b { ^ || ( trace_on ) ( metric_collecting ) }

@ __rpc_scope s system b server → i {
    : String name ( string_from `nurl.` )
    ( string_push_str name system )
    ( string_push_str name ? server `.server` `.client` )
    ^ ( otel_scope ( string_data name ) `` )
}

@ __now → i { ^ ? ( metric_collecting ) ( monotonic_ns ) 0 }

// ── a client's call ────────────────────────────────────────────────

@ __calls s system ( Slice u ) method String authority → i {
    ? || ! ( __wanted ) ( trace_suppressed ) { ^ 0 } {}
    : String called ( string_from_slice method 0 . method len )
    : NetPeer to ( _net_peer ( string_data authority ) )
    : ~ TraceSpec spec ( trace_spec ( string_data called ) )
    = . spec kind TRACE_CLIENT
    = . spec scope ( __rpc_scope system F )
    ( otel_attr_str . spec attrs ATTR_RPC_SYSTEM_NAME system )
    ( otel_attr_str . spec attrs ATTR_RPC_METHOD ( string_data called ) )
    ( otel_attr_str . spec attrs ATTR_SERVER_ADDRESS ( string_data . to address ) )
    ? > . to port 0 { ( otel_attr_int . spec attrs ATTR_SERVER_PORT . to port ) } {}
    : TraceAsyncSpan span ( trace_async_span spec )
    ^ ( __rpc_word @ RpcTracing { span ( baggage_none ) F system called ( string_clone . to address ) . to port ( __now ) F } )
}

// The trace and the baggage a call takes along, in a copy of its metadata.
@ __metadata_along i at ( Vec Header ) metadata → ( Vec Header ) {
    : ( Vec Header ) out ( vec_clone [Header] metadata )
    ? ( trace_crosses ) { ( http_trace_inject out ( __context at ( http_trace_is_there out ) ) ) } {}
    ( http_baggage_inject out )
    ^ out
}

// (Where nobody keeps spans, the trace the code works for goes on, unless the
// program wrote one into the call's metadata itself: `given`.)
@ __context i at b given → SpanContext {
    : SpanContext otherwise ? given ( span_context_none ) ( trace_current )
    ? == at 0 { ^ otherwise } {}
    : SpanContext own ( locked_apply [RpcTracing SpanContext] ( __rpc_of at ) \ inout RpcTracing t → SpanContext { ^ ( trace_async_context . t span ) } )
    ^ ? ( span_context_valid own ) own otherwise
}

// ── a server's call ────────────────────────────────────────────────

// A stranger names the method, so the span has its name when the program has
// answered: that it knows the method.
@ __called s system ( Slice u ) method String peer ( Vec Header ) metadata → i {
    ? && ! ( __wanted ) ! ( baggage_crosses ) { ^ 0 } {}
    : b trusted . ( http_telemetry ) trust_callers
    : SpanContext caller ? ( trace_crosses ) ( http_trace_context metadata ) ( span_context_none )
    : NetPeer from ( _net_peer ( string_data peer ) )
    : ~ TraceSpec spec ( trace_spec system )
    = . spec kind TRACE_SERVER
    = . spec scope ( __rpc_scope system T )
    ( otel_attr_str . spec attrs ATTR_RPC_SYSTEM_NAME system )
    ? > ( string_len . from address ) 0 {
        ( otel_attr_str . spec attrs ATTR_CLIENT_ADDRESS ( string_data . from address ) )
        ( otel_attr_str . spec attrs ATTR_NETWORK_PEER_ADDRESS ( string_data . from address ) )
        ( otel_attr_int . spec attrs ATTR_NETWORK_PEER_PORT . from port )
    } {}
    ? && trusted ( span_context_valid caller ) { = . spec parent @ ?SpanContext { T ( mem_dup caller ) } } {
        = . spec root T
        ? ( span_context_valid caller ) { ( vec_push [TraceLink] . spec links @ TraceLink { ( mem_dup caller ) ( otel_attrs ) } ) } {}
    }
    : TraceAsyncSpan span ( trace_async_span spec )
    : Baggage came ? && trusted ( baggage_crosses ) ( http_baggage metadata ) ( baggage_none )
    ^ ( __rpc_word @ RpcTracing { span came T system ( string_from_slice method 0 . method len ) ( string_new ) 0 ( __now ) F } )
}

// While this lives, the code works for the call: its spans are under the
// call's, and its baggage is the caller's.
: RpcHere { TraceSpan span BaggageScope baggage }

@ __enters i at → i {
    : *RpcHere here # *RpcHere ( nurl_zalloc Z RpcHere )
    = . here 0 ( locked_apply [RpcTracing RpcHere] ( __rpc_of at ) \ inout RpcTracing t → RpcHere {
        ^ @ RpcHere { ( trace_async_enter . t span ) ? ( baggage_is_empty . t baggage ) ( baggage_stay ) ( baggage_enter . t baggage ) }
    } )
    ^ # i here
}

@ __over i what i at → v {
    ? == what RPC_OVER { : ( Shared ( LockedImpl RpcTracing ) ) _last ( shared_from_word [( LockedImpl RpcTracing )] at ) ^ } {}
    : *RpcHere here # *RpcHere at
    {
        : RpcHere whole . here 0
        ( mem_take whole )
    }
    ( nurl_free # s here )
}

// ── the end ────────────────────────────────────────────────────────

@ __ended i at s status i flags → v {
    ( locked_update [RpcTracing] ( __rpc_of at ) \ inout RpcTracing t → v {
        ? ! . t over {
            = . t over T
            ( __report t status flags )
        } {}
    } )
}

@ __report RpcTracing t s status i flags → v {
    : b error != 0 & flags RPC_ERROR
    : b known == 0 & flags RPC_NO_METHOD
    : TraceSpan span ( trace_async_ref . t span )
    ? ( trace_recording span ) {
        ( trace_str span ATTR_RPC_STATUS_CODE status )
        ? . t server {
            ( trace_str span ATTR_RPC_METHOD ? known ( string_data . t method ) `_OTHER` )
            ? known { ( trace_name span ( string_data . t method ) ) } { ( trace_str span `rpc.method_original` ( string_data . t method ) ) }
        } {}
        ? error { ( trace_error span status `` ) } {}
        ( trace_end span )
    } {}
    ? == . t began 0 { ^ } {}
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a ATTR_RPC_SYSTEM_NAME . t system )
    ( otel_attr_str a ATTR_RPC_METHOD ? known ( string_data . t method ) `_OTHER` )
    ( otel_attr_str a ATTR_RPC_STATUS_CODE status )
    ? ! . t server {
        ( otel_attr_str a ATTR_SERVER_ADDRESS ( string_data . t address ) )
        ? > . t port 0 { ( otel_attr_int a ATTR_SERVER_PORT . t port ) } {}
    } {}
    ? error { ( otel_attr_str a ATTR_ERROR_TYPE status ) } {}
    ( metric_record_with ( __duration . t system . t server ) / # f - ( monotonic_ns ) . t began 1000000000.0 a )
}

@ __duration s system b server → Metric {
    : [f d [f | 0.0 0.00001 0.00005 0.0001 0.0003 0.0006 0.0008 0.001 0.002 0.003 0.004 0.005 0.006 0.008 0.01 0.013 0.016 0.02 0.025 0.03 0.04 0.05 0.065 0.08 0.1 0.13 0.16 0.2 0.25 0.3 0.4 0.5 0.65 0.8 1.0 2.0 5.0 10.0 20.0 50.0 100.0]
    : ( Vec f ) bounds ( vec_new [f] )
    ~ x d { ( vec_push [f] bounds x ) }
    ^ ? server
    ( metric_histogram_with ( __rpc_scope system T ) METRIC_RPC_SERVER_CALL_DURATION `s` `Measures the duration of an incoming gRPC call.` bounds )
    ( metric_histogram_with ( __rpc_scope system F ) METRIC_RPC_CLIENT_CALL_DURATION `s` `Measures the duration of an outgoing gRPC call.` bounds )
}

// ── listening ──────────────────────────────────────────────────────

// 1: this module listens. 2: another one does.
: ~ i g_rpc_telemetry_on 0

@ rpc_telemetry_on → b {
    : *u on # *u ( mem_addr g_rpc_telemetry_on )
    ? && == 0 ( nurl_atomic_i64_cas on 0 1 ) ! ( __watch_rpc ) { ( nurl_atomic_i64_store on 2 ) } {}
    ^ == 1 ( nurl_atomic_i64_load on )
}

@ __watch_rpc → b {
    ^ ( rpc_watch @ RpcWatch {
        \ s system ( Slice u ) method String authority → i { ^ ( __calls system method authority ) }
        \ i at ( Vec Header ) metadata → ( Vec Header ) { ^ ( __metadata_along at metadata ) }
        \ s system ( Slice u ) method String peer ( Vec Header ) metadata → i { ^ ( __called system method peer metadata ) }
        \ i at → i { ^ ( __enters at ) }
        \ i at s status i flags → v { ( __ended at status flags ) }
        \ i what i at → v { ( __over what at ) }
    } )
}
