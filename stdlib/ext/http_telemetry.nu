// stdlib/ext/http_telemetry.nu — what an HTTP server reports of a request: a
// span by OpenTelemetry's conventions
// (opentelemetry.io/docs/specs/semconv/http/http-spans).
//
// It listens to the servers and clients of the library (http_watch.nu) once
// ( http_telemetry_on ) is called, which packages/otel does. A program that
// does not hold this module pays a test or two a request.
//
// What a stranger sends is not to be trusted, and what a person sends is not
// ours to keep. Never recorded: a query string, a body, and the value of
// Authorization, Proxy-Authorization, Cookie and Set-Cookie. Other headers are
// recorded where the program names them:
//
//   : ~ HttpTelemetry t ( http_telemetry )
//   ( vec_push [String] . t request_headers ( string_from `x-tenant` ) )
//   = . t trust_callers F
//   ( http_telemetry_set t )
//
//   trust_callers     T: the trace a request comes with goes on here, sampled
//                     as its caller decided, and so does its baggage. F, for a server the world can
//                     reach: each request starts a trace of its own, linked
//                     to its caller's.
//   request_headers, response_headers
//
// A connection takes the settings as it opens: set them before the server
// starts.

$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_measure.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_span.nu`
$ `stdlib/ext/http_trace.nu`
$ `stdlib/ext/http_watch.nu`
$ `stdlib/ext/http_watch_server.nu`
$ `stdlib/std/baggage.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/semconv.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

: HttpTelemetry { b trust_callers ( Vec String ) request_headers ( Vec String ) response_headers }

: HttpTelemetrySet { ( Locked HttpTelemetry ) now }

// Made as they are first asked for, and kept. (Slot 15 of the runtime's;
// stdlib/std/tls_server.nu.)
@ __settings → *HttpTelemetrySet {
    : *HttpTelemetrySet there ( shared_published [HttpTelemetrySet] 15 )
    ? != 0 # i there { ^ there } {}
    ^ ( shared_publish_once [HttpTelemetrySet] 15 ( shared_new [HttpTelemetrySet] @ HttpTelemetrySet {
        ( locked_new [HttpTelemetry] @ HttpTelemetry { T ( vec_new [String] ) ( vec_new [String] ) } )
    } ) )
}

@ http_telemetry → HttpTelemetry { ^ ( locked_get [HttpTelemetry] . ( __settings ) now ) }

@ http_telemetry_set HttpTelemetry t → v {
    ( locked_set [HttpTelemetry] . ( __settings ) now @ HttpTelemetry {
        . t trust_callers ( __lower_names . t request_headers ) ( __lower_names . t response_headers )
    } )
}

// (As HTTP/2 writes them, and the attributes are called.)
@ __lower_names ( Vec String ) names → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ~ name names { ( vec_push [String] out ( string_to_lower name ) ) }
    ^ out
}

// ── what a connection's requests have in common ────────────────────

// `same`: the attributes that are the same from one request to the next while
// the method, the host and the client's name are: ready to be copied into a
// span as they stand. `method`: where http_method_known's word lies, 0 for
// none.
: HttpServedImpl {
    i scope s scheme s protocol String peer i peer_port HttpTelemetry set
    OtelAttrs same i method String host String agent
}

// A connection's handle on it, none until its first span: one connection
// serves its requests from one fiber.
: HttpServed { ( Shared HttpServedImpl ) ctl }

@ HttpServed_share HttpServed h → HttpServed { ^ @ HttpServed { ( shared_clone [HttpServedImpl] . h ctl ) } }

@ HttpServed_drop sink HttpServed h → v {}

@ http_served_none → HttpServed { ^ @ HttpServed { ( shared_null [HttpServedImpl] ) } }

@ __served HttpServed h → *HttpServedImpl { ^ ( shared_ptr [HttpServedImpl] . h ctl ) }

inline @ http_served_is_none HttpServed h → b { ^ == 0 ( shared_addr [HttpServedImpl] . h ctl ) }

: NetPeer { String address i port }

// The two parts of what tcp_peer_addr says, address:port.
@ _net_peer s peer → NetPeer {
    : ( Slice u ) p ( slice_of_str peer )
    : ~ i colon . p len
    : ~ i k . p len
    ~ && > k 0 == colon . p len {
        = k - k 1
        ? == 58 ( slice_byte p k ) { = colon k } {}
    }
    // (An IPv6 address stands in brackets.)
    : b bracketed && > colon 1 && == 91 ( slice_byte p 0 ) == 93 ( slice_byte p - colon 1 )
    : i from ? bracketed 1 0
    ^ @ NetPeer { ( string_from_slice p from - ? bracketed - colon 1 colon from ) ( __digits p + colon 1 . p len ) }
}

// `peer` as tcp_peer_addr says it. `protocol`: 1.1, 2 or 3.
@ http_served b tls s protocol s peer → HttpServed {
    : NetPeer from ( _net_peer peer )
    ^ @ HttpServed { ( shared_new [HttpServedImpl] @ HttpServedImpl {
            ( otel_scope `nurl.http.server` `` )
            ? tls `https` `http`
            protocol
            ( string_clone . from address ) . from port
            ( http_telemetry )
            ( _attrs_new _SPAN_ATTR OTEL_ATTRS_MAX -1 0 ) 0 ( string_new ) ( string_new )
        } ) }
}

// The number in v[from..to); 0 where that is none.
@ __digits ( Slice u ) v i from i to → i {
    ? | >= from to > - to from 5 { ^ 0 } {}
    : ~ i n 0
    : ~ i k from
    ~ < k to {
        : i c ( slice_byte v k )
        ? | < c 48 > c 57 { ^ 0 } {}
        = n + * n 10 - c 48
        = k + k 1
    }
    ^ n
}

// ── the request ────────────────────────────────────────────────────

// The host the client asked for, and its port. (A user's name and password do
// not belong in the header; what stands where they would is left out.)
@ __host_attrs inout OtelAttrs a String host s scheme → v {
    : ( Slice u ) whole ( string_bytes host )
    : ~ i user . whole len
    ~ && > user 0 != 64 ( slice_byte whole - user 1 ) { = user - user 1 }
    : ( Slice u ) h ( slice_window [u] whole user - . whole len user )
    : i n . h len
    ? == n 0 { ^ } {}
    : ~ i end n
    : ~ i k n
    // Up to the last colon, unless a bracket comes after it.
    ~ && > k 0 && == end n != 93 ( slice_byte h - k 1 ) {
        = k - k 1
        ? == 58 ( slice_byte h k ) { = end k } {}
    }
    : i port ( __digits h + end 1 n )
    : b bracketed && > end 1 && == 91 ( slice_byte h 0 ) == 93 ( slice_byte h - end 1 )
    ( otel_attr_text a ATTR_SERVER_ADDRESS ? bracketed ( slice_window [u] h 1 - end 2 ) ( slice_window [u] h 0 end ) )
    ( otel_attr_int a ATTR_SERVER_PORT ? > port 0 port ? != 0 ( nurl_str_eq scheme `https` ) 443 80 )
}

// A header's value is a credential, whoever asks for it.
@ __secret String name → b {
    ^ || ( _header_is name `authorization` 13 ) || ( _header_is name `cookie` 6 )
    || ( _header_is name `set-cookie` 10 ) ( _header_is name `proxy-authorization` 19 )
}

// The headers the program named, each with every value it came with.
@ __header_attrs inout OtelAttrs a s prefix ( Vec String ) wanted ( Vec Header ) headers → v {
    ~ want wanted {
        : ( Vec String ) values ( vec_new [String] )
        ~ h headers {
            ? ( _header_is . h name ( string_data want ) ( string_len want ) ) {
                ( vec_push [String] values ? ( __secret . h name ) ( string_from `REDACTED` ) ( string_clone . h value ) )
            } {}
        }
        ? > ( vec_len [String] values ) 0 {
            : String key ( string_from prefix )
            ( string_append key want )
            ( otel_attr_strs a ( string_data key ) values )
        } {}
    }
}

// Where the headers this module reads are, -1 for one that is not there.
: HttpHeads { i host i agent i parent }

@ __heads ( Vec Header ) headers → HttpHeads {
    : ~ HttpHeads at @ HttpHeads { -1 -1 -1 }
    : i n ( vec_len [Header] headers )
    : ~ i k 0
    ~ < k n {
        : Header h ( vec_at [Header] headers k )
        : i len ( string_len . h name )
        ? == len 4 { ? ( _header_is . h name `host` 4 ) { = . at host k } {} } {
            ? == len 10 { ? ( _header_is . h name `user-agent` 10 ) { = . at agent k } {} } {
                ? && && == len 11 ( _header_is . h name `traceparent` 11 ) ( trace_crosses ) { = . at parent k } {}
            }
        }
        = k + k 1
    }
    ^ at
}

// Is header `k` (-1: none) what it was?
@ __still ( Vec Header ) headers i k String was → b {
    ? < k 0 { ^ == 0 ( string_len was ) } {}
    ^ ( string_eq . ( vec_at [Header] headers k ) value was )
}

@ __header_or_none ( Vec Header ) headers i k → String {
    ^ ? < k 0 ( string_new ) ( string_clone . ( vec_at [Header] headers k ) value )
}

// `. c same` for this request.
@ __same_attrs * HttpServedImpl c HttpRequest req HttpHeads at s known → v {
    ? && == # i known . c method && ( __still . req headers . at host . c host ) ( __still . req headers . at agent . c agent ) { ^ } {}
    // (Nobody's method is kept: the next one may be another.)
    = . c method ? != 0 ( nurl_str_eq known `_OTHER` ) 0 # i known
    = . c host ( __header_or_none . req headers . at host )
    = . c agent ( __header_or_none . req headers . at agent )
    : ~ OtelAttrs a ( _attrs_new _SPAN_ATTR OTEL_ATTRS_MAX -1 256 )
    ( _http_method_attrs a ( string_data . req method ) known )
    ( otel_attr_str a ATTR_URL_SCHEME . c scheme )
    ( otel_attr_str a ATTR_NETWORK_PROTOCOL_VERSION . c protocol )
    ( __host_attrs a . c host . c scheme )
    ? > ( string_len . c peer ) 0 {
        ( otel_attr_text a ATTR_CLIENT_ADDRESS ( string_bytes . c peer ) )
        ( otel_attr_text a ATTR_NETWORK_PEER_ADDRESS ( string_bytes . c peer ) )
        ( otel_attr_int a ATTR_NETWORK_PEER_PORT . c peer_port )
    } {}
    ? >= . at agent 0 { ( otel_attr_text a ATTR_USER_AGENT_ORIGINAL ( string_bytes . c agent ) ) } {}
    = . c same a
}

// The path of what was asked for. A target may be a whole URL (RFC 9112
// §3.2.2), and hold a user's name and password: what stands before its path is
// left out. Empty where there is no path, as in CONNECT's `host:port`.
@ __path_of ( Slice u ) target → ( Slice u ) {
    ? || == 0 . target len || == 47 ( slice_byte target 0 ) && == 1 . target len == 42 ( slice_byte target 0 ) { ^ target } {}
    : i scheme ( slice_find_bytes target 0 ( slice_of_str `://` ) )
    ? < scheme 0 { ^ ( slice_empty [u] ) } {}
    : ~ i at + scheme 3
    ~ && < at . target len != 47 ( slice_byte target at ) { = at + at 1 }
    ^ ? < at . target len ( slice_window [u] target at - . target len at ) ( slice_of_str `/` )
}

@ __server_attrs inout OtelAttrs a * HttpServedImpl c HttpRequest req HttpHeads at s known → v {
    ( __same_attrs c req at known )
    ( _attrs_merge a . c same )
    : ( Slice u ) path ( __path_of ( string_bytes . req path ) )
    ? > . path len 0 { ( otel_attr_text a ATTR_URL_PATH path ) } {}
    ? > ( vec_len [String] . . c set request_headers ) 0 {
        ( __header_attrs a ATTR_HTTP_REQUEST_HEADER_ . . c set request_headers . req headers )
    } {}
}

// The baggage a request came with, current while its handler runs: where
// baggage is let in at all, and this server trusts its callers.
@ __baggage_of HttpRequest req → BaggageScope {
    ? ! ( baggage_crosses ) { ^ ( baggage_stay ) } {}
    // (What a request before this one on the connection brought has gone with
    // it; the server's own fiber has none.)
    : Baggage b ( http_baggage . req headers )
    ? || ( baggage_is_empty b ) ! . ( http_telemetry ) trust_callers { ^ ( baggage_stay ) } {}
    ^ ( baggage_enter b )
}

// The span of a request that has been read. It is current while its handler
// runs, and the handler's own spans and calls are under it.
@ http_server_span_of HttpServed h HttpRequest req → TraceSpan {
    : *HttpServedImpl c ( __served h )
    : s known ( http_method_known ( string_data . req method ) )
    : HttpHeads at ( __heads . req headers )
    : SpanContext caller ? < . at parent 0 ( span_context_none ) ( http_trace_context . req headers )
    : b theirs && ( span_context_valid caller ) ! . . c set trust_callers
    ? || theirs ( trace_sampler_asks ) { ^ ( __server_span_spec c req at known caller theirs ) } {}
    : TraceSpan s ( trace_span_from caller . c scope ( http_method_word known ) TRACE_SERVER )
    : *TraceSpanData d ( trace_fill s )
    ? != 0 # i d {
        ( __server_attrs . d attrs c req at known )
        ( trace_filled s )
    } {}
    ^ s
}

// The same for a sampler that reads attributes, or for a caller whose trace is
// linked and not followed.
@ __server_span_spec * HttpServedImpl c HttpRequest req HttpHeads at s known SpanContext caller b theirs → TraceSpan {
    : ~ TraceSpec spec ( trace_spec ( http_method_word known ) )
    = . spec scope . c scope
    = . spec kind TRACE_SERVER
    ? || theirs ! ( span_context_valid caller ) { = . spec root T } { = . spec parent @ ?SpanContext { T ( mem_dup caller ) } }
    ? theirs { ( vec_push [TraceLink] . spec links @ TraceLink { ( mem_dup caller ) ( otel_attrs ) } ) } {}
    ( __server_attrs . spec attrs c req at known )
    ^ ( trace_span_with spec )
}

// The route a router found for the request, `/users/:id`: what makes the
// spans and the numbers of a thousand paths those of one kind of request.
@ __routed ( Slice u ) route → v {
    ( http_route_measured route )
    : *TraceSpanData d ( _span_nearest_fill TRACE_SERVER )
    ? == 0 # i d { ^ } {}
    ( otel_attr_text . d attrs ATTR_HTTP_ROUTE route )
    ( _span_name_words d ( __method_of d ) route )
    ( _span_nearest_filled d )
}

// (A server's span is called by its request's method until then.)
@ __method_of * TraceSpanData d → ( Slice u ) {
    : ( Slice u ) all ( slice_from_vec [u] . . d attrs bytes )
    : ~ i at + . d name_at 1
    : i n ( _wire_varint_at all at )
    : ( Slice u ) name ( slice_window [u] all at n )
    : ~ i k 0
    ~ && < k n != 32 ( slice_byte name k ) { = k + k 1 }
    ^ ( slice_window [u] name 0 k )
}

@ __answers i status → v {
    ( http_answer_begins status )
    : *TraceSpanData d ( _span_nearest_fill TRACE_SERVER )
    ? == 0 # i d { ^ } {}
    ( otel_attr_int . d attrs ATTR_HTTP_RESPONSE_STATUS_CODE status )
    ( _span_nearest_filled d )
    ? >= status 500 { ( trace_error ( trace_span_nearest TRACE_SERVER ) ( nurl_str_int status ) `` ) } {}
}

// What was answered. A server has failed where that is 5xx; a 4xx is the
// client's error.
@ __request_answered i at HttpResponse r → v {
    : TraceSpan s . # *HttpSeen at served
    : HttpServed h ( __peer . # *HttpSeen at peer )
    : *HttpServedImpl c ( __served h )
    ( __measured # *HttpSeen at c . r status )
    : *TraceSpanData d ( trace_fill s )
    ? == 0 # i d { ^ } {}
    ( otel_attr_int . d attrs ATTR_HTTP_RESPONSE_STATUS_CODE . r status )
    ? > ( vec_len [String] . . c set response_headers ) 0 {
        ( __header_attrs . d attrs ATTR_HTTP_RESPONSE_HEADER_ . . c set response_headers . r headers )
    } {}
    ( trace_filled s )
    ? >= . r status 500 { ( trace_error s ( nurl_str_int . r status ) `` ) } {}
}

// How long it took. `status` 0: a handler of its own took the connection over,
// and is done with it.
@ __measured * HttpSeen seen * HttpServedImpl c i status → v {
    : i began . seen began
    ? == began 0 { ^ } {}
    = . seen began 0
    : b tls ( nurl_str_eq . c scheme `https` )
    ? == status 0 {
        ( http_server_taken_over began # s . seen method tls . c protocol )
    } {
        ( http_server_measured began # s . seen method tls . c protocol status )
    }
}

// ── listening ──────────────────────────────────────────────────────

// What is kept of a request while it is under way: a server's span or a
// client's, the caller's baggage, the number of the server's connection, and
// what it takes to measure the one or the other. Its block goes to the next one of its thread
// (core/vec.nu's stash). `began` 0: a server's that is not measured, or has
// been. `method`: a word of the library's.
: HttpSeen { TraceSpan served TraceAsyncSpan sent i peer i began i method HttpTimed timed BaggageScope baggage }

: i __SEEN_STASH 7

@ __seen_new → *HttpSeen {
    : s old ( nurl_stash_pop __SEEN_STASH )
    ^ # *HttpSeen ? != 0 # i old old ( nurl_zalloc Z HttpSeen )
}

@ __seen_over i at → v {
    : *HttpSeen r # *HttpSeen at
    ? != . r began 0 {
        : HttpServed h ( __peer . r peer )
        ( __measured r ( __served h ) 0 )
    } {}
    {
        : HttpSeen whole . r 0
        ( mem_take whole )
    }
    ? == 0 ( nurl_stash_push __SEEN_STASH # s at ) { ( nurl_free # s at ) } {}
}

@ __asked i peer HttpRequest req → i {
    : i began ( http_server_clock )
    : TraceSpan s ? ( trace_on ) ( __span_of_peer peer req ) ( trace_span_none )
    : BaggageScope baggage ( __baggage_of req )
    ? && && == began 0 == 0 . s does ?? . baggage hold { T _ → F F → T } { ^ 0 } {}
    : *HttpSeen r ( __seen_new )
    = . r served s
    = . r peer peer
    = . r began began
    = . r baggage baggage
    = . r method # i ( http_method_known ( string_data . req method ) )
    ^ # i r
}

@ __span_of_peer i peer HttpRequest req → TraceSpan {
    : HttpServed h ( __peer peer )
    ^ ( http_server_span_of h req )
}

// A connection's number is its HttpServed's word: it owns one share.
@ __met b tls s protocol String address → i {
    : HttpServed h ( http_served tls protocol ( string_data address ) )
    ^ ( shared_into_word [HttpServedImpl] ( shared_clone [HttpServedImpl] . h ctl ) )
}

@ __left i peer → v { : ( Shared HttpServedImpl ) _last ( shared_from_word [HttpServedImpl] peer ) }

@ __peer i peer → HttpServed {
    : ( Shared HttpServedImpl ) theirs ( shared_from_word [HttpServedImpl] peer )
    : HttpServed mine @ HttpServed { ( shared_clone [HttpServedImpl] theirs ) }
    ( mem_forget theirs )
    ^ mine
}

@ __call_begins s method s scheme s host i port s target i resend → i {
    : TraceAsyncSpan a ( http_client_span method scheme host port target resend )
    : HttpTimed timed ( http_client_timed method host port )
    ? && == . timed began 0 ! ( span_context_valid . a ctx ) { ^ 0 } {}
    : *HttpSeen r ( __seen_new )
    = . r sent a
    = . r timed timed
    ^ # i r
}

// The trace goes along, the request's own or the one the code works for, and
// so does the baggage.
@ __along i at s lines → String {
    : b given ( _http_names_a_trace lines )
    : TraceAsyncSpan none ( trace_async_none )
    : SpanContext c ? == at 0 ( http_client_context none given ) ( http_client_context . # *HttpSeen at sent given )
    : String baggage ( _http_baggage_leaving )
    ^ ? || ( span_context_valid c ) > ( string_len baggage ) 0 ( _http_lines_traced lines c baggage ) ( string_new )
}

// Do the header lines name a trace?
@ _http_names_a_trace s lines → b {
    : ( Slice u ) all ( slice_of_str lines )
    : ~ i at 0
    ~ <= + at 12 . all len {
        ? && == 116 | 32 ( slice_byte all at ) ( string_starts_with ( string_to_lower ( string_from_slice all at 12 ) ) `traceparent:` ) { ^ T } {}
        ~ && < at . all len != 10 ( slice_byte all at ) { = at + at 1 }
        = at + at 1
    }
    ^ F
}

// The header lines with those of trace `c` and with `baggage` instead of any
// that are there; without the one or the other where it is none or empty.
@ _http_lines_traced s lines SpanContext c String baggage → String {
    : ( Slice u ) all ( slice_of_str lines )
    : String out ( string_with_cap + . all len 80 )
    : ~ i at 0
    ~ < at . all len {
        : ~ i end at
        ~ && < end . all len != 10 ( slice_byte all end ) { = end + end 1 }
        : i next ? < end . all len + end 1 end
        : String line ( string_to_lower ( string_from_slice all at ? < - next at 12 - next at 12 ) )
        : b ours ? ( span_context_valid c ) || ( string_starts_with line `traceparent:` ) ( string_starts_with line `tracestate:` ) F
        ? || ours && > ( string_len baggage ) 0 ( string_starts_with line `baggage:` ) {} {
            ( string_push_window out all at - next at )
        }
        = at next
    }
    // (The last line may come without its end.)
    ? && > ( string_len out ) 0 != 10 ( string_get out - ( string_len out ) 1 ) { ( string_push_str out `\r\n` ) } {}
    ? ( span_context_valid c ) { ( trace_context_push_headers out c ) } {}
    ? > ( string_len baggage ) 0 {
        ( string_push_str out `baggage: ` )
        ( string_append out baggage )
        ( string_push_str out `\r\n` )
    } {}
    ^ out
}

// What a client's error is called in a span (HTTP_FAILED's numbers).
@ __error_word i error → s {
    ^ ? == error 1 `connect` ? == error 2 `timeout` ? == error 3 `tls` ? == error 4 `dns`
    ? == error 7 `too_large` ? == error 9 `decode` ? == error 10 `protocol` `_OTHER`
}

@ __told i what i at i n s word → v {
    ? == what HTTP_OVER { ( __seen_over at ) ^ } {}
    ? == what HTTP_ROUTED { ( __routed ( slice_of_str word ) ) ^ } {}
    ? == what HTTP_ANSWERS { ( __answers n ) ^ } {}
    : *HttpSeen r # *HttpSeen at
    ? == what HTTP_CAME {
        ( http_client_span_done ( trace_async_ref . r sent ) n word )
        ( http_client_timed_done . r timed n word )
    } {}
    ? == what HTTP_FAILED {
        ( http_client_span_failed ( trace_async_ref . r sent ) ( __error_word n ) )
        ( http_client_timed_failed . r timed ( __error_word n ) )
    } {}
}

// 1: this module listens. 2: another one does.
: ~ i g_http_telemetry_on 0

// Every request of the program's HTTP servers and clients has a span from here
// on, while an SDK keeps spans, and takes the trace it belongs to along.
// packages/otel turns it on. F: they have another listener.
@ http_telemetry_on → b {
    : *u on # *u ( mem_addr g_http_telemetry_on )
    ? && == 0 ( nurl_atomic_i64_cas on 0 1 ) ! && ( __watch_calls ) ( __watch_servers ) { ( nurl_atomic_i64_store on 2 ) } {}
    ^ == 1 ( nurl_atomic_i64_load on )
}

@ __watch_calls → b {
    ^ ( http_watch @ HttpWatch {
        \ s method s scheme s host i port s target i resend → i { ^ ( __call_begins method scheme host port target resend ) }
        \ i at s lines → String { ^ ( __along at lines ) }
        \ i what i at i n s word → v { ( __told what at n word ) }
    } )
}

@ __watch_servers → b {
    ^ ( http_watch_servers @ HttpServerWatch {
        \ b tls s protocol String address → i { ^ ( __met tls protocol address ) }
        \ i peer → v { ( __left peer ) }
        \ i peer HttpRequest req → i { ^ ( __asked peer req ) }
        \ i at s message → v { ( trace_panicked . # *HttpSeen at served message ) }
        \ i at HttpResponse r → v { ( __request_answered at r ) }
    } )
}
