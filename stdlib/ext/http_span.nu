// stdlib/ext/http_span.nu — the span of a request an HTTP client sends, by
// OpenTelemetry's conventions (opentelemetry.io/docs/specs/semconv/http/http-spans).
//
// For whoever writes a client; a program that uses one has nothing to do.
//
//   : TraceAsyncSpan a ( http_client_span method scheme host port target resend )
//   … send the request, with ( http_client_context a given ) in its headers
//     (stdlib/ext/http_trace.nu), and then one of
//   ( http_client_span_done . a span status protocol )
//   ( http_client_span_failed . a span reason )
//
// It ends when `a` goes. Nothing runs under a request that waits for its
// answer, so it is never the current span.
//
// A redirect or another attempt is a request of its own, and has a span of
// its own: `resend` counts them, 0 for the first.
//
// The URL is recorded without what may be a secret in it: its query, and a
// user's name and password.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/semconv.nu`
$ `stdlib/std/trace.nu`

// The method as the conventions want it: one that is registered, or _OTHER,
// so that a stranger's inventions do not become the names of spans.
@ http_method_known s m → s { ^ ( http_method_of ( slice_of_str m ) ) }

@ http_method_of ( Slice u ) w → s {
    // (Most are one of two.)
    ? && == . w len 3 && == ( slice_byte w 0 ) 71 && == ( slice_byte w 1 ) 69 == ( slice_byte w 2 ) 84 { ^ `GET` } {}
    ? ( slice_bytes_eq w ( slice_of_str `POST` ) ) { ^ `POST` } {}
    ? ( slice_bytes_eq w ( slice_of_str `PUT` ) ) { ^ `PUT` } {}
    ? ( slice_bytes_eq w ( slice_of_str `DELETE` ) ) { ^ `DELETE` } {}
    ? ( slice_bytes_eq w ( slice_of_str `HEAD` ) ) { ^ `HEAD` } {}
    ? ( slice_bytes_eq w ( slice_of_str `PATCH` ) ) { ^ `PATCH` } {}
    ? ( slice_bytes_eq w ( slice_of_str `OPTIONS` ) ) { ^ `OPTIONS` } {}
    ? ( slice_bytes_eq w ( slice_of_str `CONNECT` ) ) { ^ `CONNECT` } {}
    ? ( slice_bytes_eq w ( slice_of_str `TRACE` ) ) { ^ `TRACE` } {}
    ? ( slice_bytes_eq w ( slice_of_str `QUERY` ) ) { ^ `QUERY` } {}
    ^ `_OTHER`
}

// …and how it begins a span's name.
@ http_method_word s known → s { ^ ? != 0 ( nurl_str_eq known `_OTHER` ) `HTTP` known }

@ _http_method_attrs inout OtelAttrs a s method s known → v {
    ( otel_attr_str a ATTR_HTTP_REQUEST_METHOD known )
    ? != 0 ( nurl_str_eq known `_OTHER` ) { ( otel_attr_str a ATTR_HTTP_REQUEST_METHOD_ORIGINAL method ) } {}
}

// The registered number of this module's scope, asked for once.
: ~ i g_http_client_scope 0

@ __scope → i {
    ? == g_http_client_scope 0 { = g_http_client_scope ( otel_scope `nurl.http.client` `` ) } {}
    ^ g_http_client_scope
}

// The URL up to its query. `port` 0, or the scheme's own, is left out.
@ __url_shown s scheme s host i port s target → String {
    : String u ( string_with_cap + + 16 ( nurl_str_len host ) ( nurl_str_len target ) )
    ( string_push_str u scheme )
    ( string_push_str u `://` )
    // (An IPv6 address stands in brackets in a URL.)
    : b six >= ( nurl_str_find host `:` ) 0
    ? six { ( string_push_char u 91 ) } {}
    ( string_push_str u host )
    ? six { ( string_push_char u 93 ) } {}
    : i usual ? != 0 ( nurl_str_eq scheme `https` ) 443 80
    ? & != port 0 != port usual {
        ( string_push_char u 58 )
        ( string_push_int u port )
    } {}
    : ( Slice u ) t ( slice_of_str target )
    : ~ i n 0
    ~ && < n . t len && != 63 ( slice_byte t n ) != 35 ( slice_byte t n ) { = n + n 1 }
    ( string_push_window u t 0 n )
    ^ u
}

@ __client_attrs inout OtelAttrs a s method s known s scheme s host i port s target i resend → v {
    ( _http_method_attrs a method known )
    ( otel_attr_str a ATTR_SERVER_ADDRESS host )
    ( otel_attr_int a ATTR_SERVER_PORT port )
    : String url ( __url_shown scheme host port target )
    ( otel_attr_str a ATTR_URL_FULL ( string_data url ) )
    ? > resend 0 { ( otel_attr_int a ATTR_HTTP_REQUEST_RESEND_COUNT resend ) } {}
}

inline @ http_client_span s method s scheme s host i port s target i resend → TraceAsyncSpan {
    ^ ? ( trace_on ) ( __client_span method scheme host port target resend ) ( trace_async_none )
}

@ __client_span s method s scheme s host i port s target i resend → TraceAsyncSpan {
    : s known ( http_method_known method )
    ? ( trace_sampler_asks ) {
        : ~ TraceSpec spec ( trace_spec ( http_method_word known ) )
        = . spec scope ( __scope )
        = . spec kind TRACE_CLIENT
        ( __client_attrs . spec attrs method known scheme host port target resend )
        ^ ( trace_async_span spec )
    } {}
    : TraceAsyncSpan a ( trace_async_span_kind ( __scope ) ( http_method_word known ) TRACE_CLIENT )
    : *TraceSpanData d ( trace_fill . a span )
    ? != 0 # i d {
        ( __client_attrs . d attrs method known scheme host port target resend )
        ( trace_filled . a span )
    } {}
    ^ a
}

// The trace to hand on: the request's own, or the one the code works for
// where nobody keeps spans. `given`: the program wrote one into the headers
// itself. That one stays where the request has no span: whoever keeps spans by
// hand knows which one this request is. None: nothing to add to the headers.
@ http_client_context TraceAsyncSpan a b given → SpanContext {
    ? ( span_context_valid . a ctx ) { ^ ( mem_dup . a ctx ) } {}
    ^ ? given ( span_context_none ) ( trace_current )
}

// Answered. `protocol`: 1.1, 2 or 3. A client's request has failed where the
// answer is 4xx or 5xx.
@ http_client_span_done TraceSpan s i status s protocol → v {
    : *TraceSpanData d ( trace_fill s )
    ? == 0 # i d { ^ } {}
    ( otel_attr_int . d attrs ATTR_HTTP_RESPONSE_STATUS_CODE status )
    ( otel_attr_str . d attrs ATTR_NETWORK_PROTOCOL_VERSION protocol )
    ( trace_filled s )
    ? >= status 400 { ( trace_error s ( nurl_str_int status ) `` ) } {}
}

// The server's side: whoever writes an answer's head to the connection itself
// (a chunked response, a WebSocket's handshake) says its status here, for the
// request this code works for.
inline @ http_server_answers i status → v { ? ( trace_on ) { ( __server_answers status ) } {} }

@ __server_answers i status → v {
    : *TraceSpanData d ( _span_nearest_fill TRACE_SERVER )
    ? == 0 # i d { ^ } {}
    ( otel_attr_int . d attrs ATTR_HTTP_RESPONSE_STATUS_CODE status )
    ( _span_nearest_filled d )
    ? >= status 500 { ( trace_error ( trace_span_nearest TRACE_SERVER ) ( nurl_str_int status ) `` ) } {}
}

// Not answered: `reason` is a word for the error's kind.
@ http_client_span_failed TraceSpan s s reason → v { ( trace_error s reason `` ) }
