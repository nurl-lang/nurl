// stdlib/ext/http_measure.nu — how long HTTP requests take, by OpenTelemetry's
// conventions (opentelemetry.io/docs/specs/semconv/http/http-metrics):
//
//   http.server.request.duration   by method, scheme, protocol, status, route
//   http.client.request.duration   by method, server, protocol, status, error
//
// stdlib/ext/http_telemetry.nu hears of each request and measures it here; a
// program has nothing to do but keep numbers (packages/otel, or
// stdlib/ext/prometheus.nu).
//
// Nothing a stranger can make up is in them: a method that is not registered
// is _OTHER, and the route is the router's pattern, not the path.

$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http_span.nu`
$ `stdlib/std/brief_lock.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/semconv.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace.nu`

// The boundaries the conventions ask for, in seconds.
@ __duration_bounds → ( Vec f ) {
    : [f d [f | 0.005 0.01 0.025 0.05 0.075 0.1 0.25 0.5 0.75 1.0 2.5 5.0 7.5 10.0]
    : ( Vec f ) out ( vec_new [f] )
    ~ x d { ( vec_push [f] out x ) }
    ^ out
}

@ __seconds_since i began → f { ^ / # f - ( nurl_monotonic_ns ) began 1000000000.0 }

// ── series at hand ─────────────────────────────────────────────────

// A server measures the same few series over and over, and a client too.
// Those a thread used last are at hand, each at the place its status and route
// give it, or its port and host, and asking for one asks no other thread.
// `method`, `scheme`, `protocol` and `reason` are the library's own words, told
// apart by where they lie.
: HttpSeries { i method i scheme i protocol i status String route String server MetricBound series }

: HttpAskedSeries { i method i port i protocol i status i reason String host MetricBound series }

: i __HTTP_SERIES 16
: i __HTTP_THREADS 64

// (`busy` is for two threads whose numbers fall on one place.)
: HttpSeriesCache { i busy ( Vec ? HttpSeries ) last ( Vec ? HttpAskedSeries ) asked }

// Where the caches are, made as they are first wanted, and kept: 0, or the
// address of a place for each thread's.
: ~ i g_http_series 0

@ __word_once * u word i made → i {
    : i was ( nurl_atomic_i64_cas word 0 made )
    ^ ? == was 0 made was
}

@ __cache_here → *HttpSeriesCache {
    : ~ i all ( nurl_atomic_i64_load # *u ( mem_addr g_http_series ) )
    ? == all 0 {
        : i made # i ( nurl_zalloc * __HTTP_THREADS 8 )
        = all ( __word_once # *u ( mem_addr g_http_series ) made )
        ? != all made { ( nurl_free # s made ) } {}
    } {}
    : *u slot # *u + all * & ( thread_ordinal ) - __HTTP_THREADS 1 8
    : i here ( nurl_atomic_i64_load slot )
    ? != here 0 { ^ # *HttpSeriesCache here } {}
    ^ # *HttpSeriesCache ( __cache_made slot )
}

@ __cache_made * u slot → i {
    : *HttpSeriesCache c # *HttpSeriesCache ( nurl_zalloc Z HttpSeriesCache )
    : ( Vec ? HttpSeries ) last ( vec_with_cap [? HttpSeries] __HTTP_SERIES )
    : ( Vec ? HttpAskedSeries ) asked ( vec_with_cap [? HttpAskedSeries] __HTTP_SERIES )
    : ~ i k 0
    ~ < k __HTTP_SERIES {
        ( vec_push [? HttpSeries] last @ ?HttpSeries { F } )
        ( vec_push [? HttpAskedSeries] asked @ ?HttpAskedSeries { F } )
        = k + k 1
    }
    = . c last last
    = . c asked asked
    : i here ( __word_once slot # i c )
    ? != here # i c {
        : ( Vec ? HttpSeries ) mine . c last
        ( mem_take mine )
        : ( Vec ? HttpAskedSeries ) mine_too . c asked
        ( mem_take mine_too )
        ( nurl_free # s c )
    } {}
    ^ here
}

// ── the server ─────────────────────────────────────────────────────

// A request that began at `began`, on nurl_monotonic_ns' clock, has been
// answered. `protocol` is a word of the program's: 1.1, 2 or 3. `route`:
// what the request's path was matched with, empty for nothing. `server`: a
// name of this program's own for the server that answered, where it is
// several (empty: it is one).
@ http_measure_server i began s request_method b tls s protocol i status ( Slice u ) route ( Slice u ) server → v {
    : s method ( http_method_known request_method )
    : s scheme ? tls `https` `http`
    : f took ( __seconds_since began )
    : i place & + + status * . route len 3 ? == . route len 0 0 ( slice_byte route - . route len 1 ) - __HTTP_SERIES 1
    : *HttpSeriesCache c ( __cache_here )
    ( _brief_lock # *u c )
    ?? ( vec_at [? HttpSeries] . c last place ) {
        T was → {
            ? && && && == . was status status && == . was method # i method == . was scheme # i scheme == . was protocol # i protocol
            && ( slice_bytes_eq ( string_bytes . was route ) route ) ( slice_bytes_eq ( string_bytes . was server ) server ) {
                ( metric_bound_record . was series took )
                ( _brief_unlock # *u c )
                ^
            } {}
        }
        F → {}
    }
    ( _brief_unlock # *u c )
    : MetricBound series ( metric_bind ( __server_duration ) ( __server_series method scheme protocol status route server ) )
    ( metric_bound_record series took )
    : ?HttpSeries now @ ?HttpSeries {
        T @ HttpSeries { # i method # i scheme # i protocol status ( string_from_slice route 0 . route len ) ( string_from_slice server 0 . server len ) series }
    }
    ( _brief_lock # *u c )
    : ?? HttpSeries _old ( vec_replace [? HttpSeries] . c last place now )
    ( _brief_unlock # *u c )
}

@ __server_duration → Metric {
    ^ ( metric_histogram_with ( otel_scope `nurl.http.server` `` ) METRIC_HTTP_SERVER_REQUEST_DURATION `s` `Duration of HTTP server requests.` ( __duration_bounds ) )
}

@ __server_series s method s scheme s protocol i status ( Slice u ) route ( Slice u ) server → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a ATTR_HTTP_REQUEST_METHOD method )
    ( otel_attr_str a ATTR_URL_SCHEME scheme )
    ( otel_attr_str a ATTR_NETWORK_PROTOCOL_VERSION protocol )
    ( otel_attr_int a ATTR_HTTP_RESPONSE_STATUS_CODE status )
    ? > . route len 0 { ( otel_attr_text a ATTR_HTTP_ROUTE route ) } {}
    ? > . server len 0 { ( otel_attr_text a ATTR_SERVER_ADDRESS server ) } {}
    ? >= status 500 { ( otel_attr_str a ATTR_ERROR_TYPE ( nurl_str_int status ) ) } {}
    ^ a
}

// ── the route of the request a fiber works for ─────────────────────
//
// The router knows it, the server measures. A server with one request at a
// time on a fiber leaves it there.

// `status`: of an answer whose head was written by hand (http_answer_begins).
: HttpRoute { String route i status }

// (What a handler starts works for no request of its own.)
@ HttpRoute_clone HttpRoute r → HttpRoute { ^ @ HttpRoute { ( string_new ) 0 } }

@ HttpRoute_drop sink HttpRoute r → v {}

: ~ i g_http_route 0

@ __route_key → ( FiberLocal HttpRoute ) { ^ ( fiber_local_once [HttpRoute] # *u ( mem_addr g_http_route ) ) }

// A request has come: when, for http_server_measured, or 0 while nobody keeps
// numbers.
inline @ http_server_clock → i { ^ ? ( metric_collecting ) ( __server_clock ) 0 }

@ __server_clock → i {
    : *HttpRoute at ( fiber_local_at [HttpRoute] ( __route_key ) )
    ? != 0 # i at {
        ( string_clear . at route )
        = . at status 0
    } {}
    ^ ( nurl_monotonic_ns )
}

@ __route_here → *HttpRoute {
    ? == 0 # i ( fiber_local_at [HttpRoute] ( __route_key ) ) {
        : ?HttpRoute _none ( fiber_local_set [HttpRoute] ( __route_key ) @ ?HttpRoute { T @ HttpRoute { ( string_with_cap 32 ) 0 } } )
    } {}
    ^ ( fiber_local_at [HttpRoute] ( __route_key ) )
}

// The status of an answer whose head was written by hand, for the request this
// code works for.
@ http_answer_begins i status → v {
    ? ! ( metric_collecting ) { ^ } {}
    : *HttpRoute at ( __route_here )
    = . at status status
}

// The router's pattern for the request this fiber works for.
@ http_route_measured ( Slice u ) route → v {
    ? ! ( metric_collecting ) { ^ } {}
    : *HttpRoute at ( __route_here )
    ( string_clear . at route )
    ( string_push_window . at route route 0 . route len )
}

// The request that began at `began` has been answered. `protocol`: 1.1, 2 or 3.
@ http_server_measured i began s request_method b tls s protocol i status → v {
    : *HttpRoute at ( fiber_local_at [HttpRoute] ( __route_key ) )
    : ( Slice u ) route ? == 0 # i at ( slice_empty [u] ) ( string_bytes . at route )
    ( http_measure_server began request_method tls protocol status route ( slice_empty [u] ) )
}

// The same for a request whose connection a handler of its own took over, now
// that it is done with it. A WebSocket is no request that lasted for hours: it
// is not measured, and neither is an answer nobody told the status of.
@ http_server_taken_over i began s request_method b tls s protocol → v {
    : *HttpRoute at ( fiber_local_at [HttpRoute] ( __route_key ) )
    ? == 0 # i at { ^ } {}
    ? > . at status 101 { ( http_server_measured began request_method tls protocol . at status ) } {}
}

// ── the client ─────────────────────────────────────────────────────

@ __client_duration → Metric {
    ^ ( metric_histogram_with ( _http_client_scope ) METRIC_HTTP_CLIENT_REQUEST_DURATION `s` `Duration of HTTP client requests.` ( __duration_bounds ) )
}

// A request on its way, measured as this goes: `began` 0 while nobody keeps
// numbers. `status` 0 while it is not answered; `reason`: a word for the
// error's kind. Words are the library's own, each by where it lies, 0 for none.
// (`host` is null in one that measures nothing.)
: HttpTimed { i began i method String host i port i status i protocol i reason }

@ HttpTimed_drop sink HttpTimed t → v { ? != . t began 0 { ( __client_measured t ) } {} }

inline @ http_client_timed_none → HttpTimed { ^ @ HttpTimed { 0 0 @ String { # s 0 } 0 0 0 0 } }

inline @ http_client_timed s method s host i port → HttpTimed {
    // (What an exporter sends is not the program's.)
    ^ ? && ( metric_collecting ) ! ( trace_suppressed )
    @ HttpTimed { ( nurl_monotonic_ns ) # i ( http_method_known method ) ( string_from host ) port 0 0 0 }
    ( http_client_timed_none )
}

// Answered. `protocol`: 1.1, 2 or 3.
@ http_client_timed_done inout HttpTimed t i status s protocol → v {
    = . t status status
    = . t protocol # i protocol
}

// Not answered: `reason` is a word for the error's kind.
@ http_client_timed_failed inout HttpTimed t s reason → v { = . t reason # i reason }

@ __client_measured HttpTimed t → v {
    : f took ( __seconds_since . t began )
    : i host_len ( string_len . t host )
    : i ends ? == host_len 0 0 ( string_get . t host - host_len 1 )
    : i place & + + + . t status . t port host_len ends - __HTTP_SERIES 1
    : *HttpSeriesCache c ( __cache_here )
    ( _brief_lock # *u c )
    ?? ( vec_at [? HttpAskedSeries] . c asked place ) {
        T was → {
            ? && && && && && == . was status . t status == . was port . t port == . was method . t method == . was protocol . t protocol
            == . was reason . t reason ( slice_bytes_eq ( string_bytes . was host ) ( string_bytes . t host ) ) {
                ( metric_bound_record . was series took )
                ( _brief_unlock # *u c )
                ^
            } {}
        }
        F → {}
    }
    ( _brief_unlock # *u c )
    : MetricBound series ( metric_bind ( __client_duration ) ( __client_series t ) )
    ( metric_bound_record series took )
    : ?HttpAskedSeries now @ ?HttpAskedSeries {
        T @ HttpAskedSeries { . t method . t port . t protocol . t status . t reason ( string_clone . t host ) series }
    }
    ( _brief_lock # *u c )
    : ?? HttpAskedSeries _old ( vec_replace [? HttpAskedSeries] . c asked place now )
    ( _brief_unlock # *u c )
}

@ __client_series HttpTimed t → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a ATTR_HTTP_REQUEST_METHOD # s . t method )
    ( otel_attr_str a ATTR_SERVER_ADDRESS ( string_data . t host ) )
    ( otel_attr_int a ATTR_SERVER_PORT . t port )
    ? > . t status 0 {
        ( otel_attr_int a ATTR_HTTP_RESPONSE_STATUS_CODE . t status )
        ( otel_attr_str a ATTR_NETWORK_PROTOCOL_VERSION # s . t protocol )
    } {}
    ? != 0 . t reason { ( otel_attr_str a ATTR_ERROR_TYPE # s . t reason ) } {
        ? >= . t status 400 { ( otel_attr_str a ATTR_ERROR_TYPE ( nurl_str_int . t status ) ) } {}
    }
    ^ a
}
