// packages/nproxy/src/telemetry.nu — what nproxy tells of a request: a
// server's span named after its location, a client's span for each attempt at
// an upstream, and how long both took. By OpenTelemetry's conventions for
// HTTP, on the standard library's API; where it goes is main's business
// (`[telemetry]`, `[global] metrics`).
//
// While nobody asks for any of it a request pays two tests. Never told: a
// query, a body, a field's value but the client's User-Agent.
//
//   ( tel_on )                          → b    is anybody asking?
//   ( tel_begin t b hs h ip proto tls trust )  a request's head is read
//   ( tel_located t server location )          …and this is who answers it
//   ( tel_end t status )                       …and it has been answered
//
// The head that goes to the upstream takes the trace along: tel_head_fields
// writes it, instead of the client's own fields (tel_drops), and tel_ask puts
// in the attempt's span before each time it is sent.
//   ( tel_ask t out server attempt )  ( tel_answered t )  ( tel_unanswered t why )

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http_measure.nu`
$ `stdlib/ext/http_span.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/semconv.nu`
$ `stdlib/std/trace.nu`
$ `config.nu`
$ `head.nu`

// One request's; a connection keeps it, and its texts' buffers, for the next.
// `began`: 0 where nobody keeps numbers. `method`, `proto`:
// words of the library's own. `up_status`: what the upstream answered this
// attempt, 0 for nothing yet. `at`: where the span's id lies in the head for
// the upstream, 0 while there is none.
: Tel {
    b traced
    b trust
    i began
    s method
    s proto
    b tls
    String server
    String route
    TraceAsyncSpan span
    TraceAsyncSpan ask
    HttpTimed timed
    i up_status
    i at
}

@ tel_none → Tel {
    ^ @ Tel { F F 0 `` `` F ( string_new ) ( string_new ) ( trace_async_none ) ( trace_async_none ) ( http_client_timed_none ) 0 0 }
}

inline @ tel_on → b { ^ || ( trace_on ) ( metric_collecting ) }

@ __scope → i { ^ ( otel_scope `nproxy` ( pkg_version ) ) }

// ── connections ────────────────────────────────────────────────────

@ __connections → Metric { ^ ( metric_up_down ( __scope ) `nproxy.connections` `{connection}` `Connections with clients that are open.` ) }

// One that is open while this lives. (An HTTP/3 connection is not one of the
// kernel's, and is not counted.)
: TelConnection { Metric m b counted }

@ TelConnection_drop sink TelConnection c → v { ? . c counted { ( metric_add . c m -1 ) } {} }

@ tel_connection → TelConnection {
    : Metric m ( __connections )
    : b counted ( metric_on m )
    ? counted { ( metric_add m 1 ) } {}
    ^ @ TelConnection { m counted }
}

// ── the client's request ───────────────────────────────────────────

@ __field ( Slice u ) b ( Vec i ) hs i k → ( Slice u ) { ^ ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) }

@ __named ( Slice u ) b ( Vec i ) hs i k s name i n → b {
    ^ && == n ( hd_name_len hs k ) ( hd_ci_eq b ( hd_name_off hs k ) n name )
}

// The trace the client says it works for. Two traceparents name none; more
// than one tracestate is one list.
@ __caller ( Slice u ) b ( Vec i ) hs i n → SpanContext {
    : ~ i parent -1
    : ~ i states 0
    : String state ( string_new )
    : ~ i k 0
    ~ < k n {
        ? == 0 ( hd_kind hs k ) {
            ? ( __named b hs k `traceparent` 11 ) {
                ? >= parent 0 { ^ ( span_context_none ) } {}
                = parent k
            } {
                ? ( __named b hs k `tracestate` 10 ) {
                    ? > states 0 { ( string_push_char state 44 ) } {}
                    ( string_push_window state b ( hd_value_off hs k ) ( hd_value_len hs k ) )
                    = states + states 1
                } {}
            }
        } {}
        = k + k 1
    }
    ^ ? < parent 0 ( span_context_none ) ( trace_context_parse ( __field b hs parent ) ( string_bytes state ) )
}

@ tel_begin inout Tel t ( Slice u ) b ( Vec i ) hs ReqHead h ( Vec u ) ip i proto b tls b trust → v {
    : ( Slice u ) name ( slice_window [u] b . h m_off . h m_len )
    = . t method ( http_method_of name )
    = . t proto ? == proto 3 `3` ? == proto 2 `2` ? == . h minor 0 `1.0` `1.1`
    = . t tls tls
    = . t began ( http_server_clock )
    ( string_clear . t server )
    ( string_clear . t route )
    = . t at 0
    = . t traced ( trace_on )
    ? ! . t traced { ^ } {}
    = . t trust trust
    : SpanContext caller ? ( trace_crosses ) ( __caller b hs . h nhdr ) ( span_context_none )
    : b known ( span_context_valid caller )
    = . t span ? && known trust
    ( trace_async_span_from caller ( __scope ) ( http_method_word . t method ) TRACE_SERVER )
    ( trace_async_span_from ( span_context_none ) ( __scope ) ( http_method_word . t method ) TRACE_SERVER )
    : TraceSpan s ( trace_async_ref . t span )
    ? ! ( trace_recording s ) { ^ } {}
    ? && known ! trust { ( trace_link s caller ( otel_attrs ) ) } {}
    ( trace_str s ATTR_HTTP_REQUEST_METHOD . t method )
    ? != 0 ( nurl_str_eq . t method `_OTHER` ) { ( trace_text s ATTR_HTTP_REQUEST_METHOD_ORIGINAL name ) } {}
    ( trace_str s ATTR_URL_SCHEME ? tls `https` `http` )
    ( trace_text s ATTR_URL_PATH ( __path b h ) )
    ( trace_str s ATTR_NETWORK_PROTOCOL_VERSION . t proto )
    ( trace_text s ATTR_CLIENT_ADDRESS ( slice_from_vec [u] ip ) )
    ? >= . h host_off 0 { ( trace_text s ATTR_SERVER_ADDRESS ( __host_of b . h host_off . h host_len ) ) } {}
    : ~ i k 0
    ~ < k . h nhdr {
        ? && == 0 ( hd_kind hs k ) ( __named b hs k `user-agent` 10 ) { ( trace_text s ATTR_USER_AGENT_ORIGINAL ( __field b hs k ) ) } {}
        = k + k 1
    }
}

// The target's path, without its query.
@ __path ( Slice u ) b ReqHead h → ( Slice u ) {
    : i end + . h t_off . h t_len
    : ~ i to . h p_off
    ~ && < to end != 63 ( slice_byte b to ) { = to + to 1 }
    ^ ( slice_window [u] b . h p_off - to . h p_off )
}

// The host of an authority, without its port, the brackets of an IPv6 address
// and a user's name and password, which do not belong there.
@ __host_of ( Slice u ) b i off i len → ( Slice u ) {
    : ~ i user len
    ~ && > user 0 != 64 ( slice_byte b + off - user 1 ) { = user - user 1 }
    : i from + off user
    : i n - len user
    : ~ i end n
    : ~ i k n
    ~ && > k 0 && == end n != 93 ( slice_byte b + from - k 1 ) {
        = k - k 1
        ? == 58 ( slice_byte b + from k ) { = end k } {}
    }
    : b bracketed && > end 1 && == 91 ( slice_byte b from ) == 93 ( slice_byte b + from - end 1 )
    ^ ? bracketed ( slice_window [u] b + from 1 - end 2 ) ( slice_window [u] b from end )
}

// Who answers: a server, by the first name the configuration gives it, and its
// location.
@ tel_located inout Tel t VServer server String location → v {
    ? > ( vec_len [String] . server names ) 0 { ( string_append . t server ( vec_at [String] . server names 0 ) ) } {}
    ( string_append . t route location )
    ? ! . t traced { ^ } {}
    : TraceSpan s ( trace_async_ref . t span )
    ? ( trace_recording s ) {
        ( trace_text s ATTR_HTTP_ROUTE ( string_bytes location ) )
        : String name ( string_from ( http_method_word . t method ) )
        ( string_push_char name 32 )
        ( string_append name location )
        ( trace_name s ( string_data name ) )
    } {}
}

@ tel_end inout Tel t i status → v {
    ? . t traced {
        : TraceSpan s ( trace_async_ref . t span )
        ? ( trace_recording s ) {
            ( trace_int s ATTR_HTTP_RESPONSE_STATUS_CODE status )
            ? >= status 500 { ( trace_error s ( nurl_str_int status ) `` ) } {}
        } {}
        ( trace_end s )
    } {}
    ? != . t began 0 {
        ( http_measure_server . t began . t method . t tls . t proto status ( string_bytes . t route ) ( string_bytes . t server ) )
    } {}
    = . t traced F
    = . t began 0
}

// ── the upstream's ─────────────────────────────────────────────────

// Is there a trace of our own to go on?
inline @ tel_rewrites Tel t → b { ^ && . t traced ( trace_crosses ) }

// Then these fields of the client's are not for the upstream: the trace that
// ends here, and a stranger's baggage.
@ tel_drops Tel t ( Slice u ) b ( Vec i ) hs i k → b {
    ^ || || ( __named b hs k `traceparent` 11 ) ( __named b hs k `tracestate` 10 ) && ! . t trust ( __named b hs k `baggage` 7 )
}

@ tel_head_fields inout Tel t ( Vec u ) out → v {
    = . t at 0
    ? ! ( tel_rewrites t ) { ^ } {}
    : SpanContext c ( trace_async_context . t span )
    ? ! ( span_context_valid c ) { ^ } {}
    : String fields ( string_with_cap 72 )
    ( trace_context_push_headers fields c )
    // traceparent: 00-<32>-<16>-<2>
    = . t at + ( vec_len [u] out ) 49
    ( bytes_extend_slice out ( string_bytes fields ) )
}

// `attempt`: 1 for the first. `out` is the head as it is about to be sent.
@ tel_ask inout Tel t ( Vec u ) out UpServer server i attempt → v {
    = . t up_status 0
    = . t timed ( http_client_timed . t method ( string_data . server host ) . server port )
    ? ! . t traced { ^ } {}
    = . t ask ( trace_async_span_from ( trace_async_context . t span ) ( __scope ) ( http_method_word . t method ) TRACE_CLIENT )
    : TraceSpan s ( trace_async_ref . t ask )
    ? ( trace_recording s ) {
        ( trace_str s ATTR_HTTP_REQUEST_METHOD . t method )
        ( trace_text s ATTR_SERVER_ADDRESS ( string_bytes . server host ) )
        ( trace_int s ATTR_SERVER_PORT . server port )
        ? > attempt 1 { ( trace_int s ATTR_HTTP_REQUEST_RESEND_COUNT - attempt 1 ) } {}
    } {}
    : SpanContext c ( trace_async_context . t ask )
    ? && > . t at 0 ( span_context_valid c ) { ( __put_id out . t at . c span ) } {}
}

@ __put_id ( Vec u ) out i at u64 id → v {
    : ~ i k 0
    ~ < k 16 {
        : i d & # i >> id * 4 - 15 k 15
        ( vec_put [u] out + at k # u ? < d 10 + 48 d + 87 d )
        = k + k 1
    }
}

// The attempt is over: with what the upstream answered (`up_status`), or
// with nothing that can be read as an answer.
@ tel_answered inout Tel t → v {
    : i status . t up_status
    ? == status 0 { ( tel_unanswered t `protocol` ) ^ } {}
    ( http_client_timed_done . t timed status `1.1` )
    ? . t traced {
        ( http_client_span_done ( trace_async_ref . t ask ) status `1.1` )
        ( trace_end ( trace_async_ref . t ask ) )
    } {}
    = . t timed ( http_client_timed_none )
}

// `why`: a word for the error's kind.
@ tel_unanswered inout Tel t s why → v {
    ( http_client_timed_failed . t timed why )
    ? . t traced {
        ( http_client_span_failed ( trace_async_ref . t ask ) why )
        ( trace_end ( trace_async_ref . t ask ) )
    } {}
    = . t timed ( http_client_timed_none )
}
