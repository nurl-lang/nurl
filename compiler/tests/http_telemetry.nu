// http_telemetry.nu — the spans of HTTP requests (stdlib/ext/http_telemetry.nu
// and http_span.nu): one server and one client in this process, over
// loopback, and an SDK that writes down what ends. That other languages'
// services understand them is checked in packages/otel.
//
// requires: live

$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_router.nu`
$ `stdlib/ext/http_server.nu`
$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/span_data.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

// ── the SDK ────────────────────────────────────────────────────────

: Ended { u64 id u64 parent String name String said }

@ make_ended → ( Locked ( Vec Ended ) ) { ^ ( locked_new [( Vec Ended )] ( vec_new [Ended] ) ) }

: ( Locked ( Vec Ended ) ) g_ended ( make_ended )

// What differs from run to run: where the kernel put the two ends.
@ a_port s key → b { ^ | != 0 ( nurl_str_eq key `server.port` ) != 0 ( nurl_str_eq key `network.peer.port` ) }

// http://127.0.0.1:PORT/path as http://PORT/path
@ without_port String url → String {
    ? >= ( nurl_str_find ( string_data url ) `[` ) 0 { ^ ( string_clone url ) } {}
    : String out ( string_from `http://PORT` )
    : ( Slice u ) u ( string_bytes url )
    : ~ i slashes 0
    : ~ i k 0
    ~ < k . u len {
        ? == 47 ( slice_byte u k ) { = slashes + slashes 1 } {}
        ? >= slashes 3 { ( string_push_char out ( slice_byte u k ) ) } {}
        = k + k 1
    }
    ^ out
}

// Each attribute as key=value, a list's values between bars; the rest is not
// looked at.
@ told ( Slice u ) all i from inout String name → String {
    : String out ( string_new )
    : ~ i at from
    ~ < at . all len {
        : i tag ( slice_byte all at )
        : ~ i body + at 1
        : i n ( _wire_varint_at all body )
        ? == tag _SPAN_NAME { = name ( string_from_slice all body n ) } {}
        ? == tag _SPAN_ATTR {
            : ~ i k + body 1
            : i key_n ( _wire_varint_at all k )
            : String key ( string_from_slice all k key_n )
            : ~ i v + + k key_n 1
            : i any_n ( _wire_varint_at all v )
            ( string_push_char out 32 )
            ( string_append out key )
            ( string_push_char out 61 )
            ? ( a_port ( string_data key ) ) { ( string_push_str out `PORT` ) } {
                : String text ( string_new )
                ( value text all v + v any_n )
                ( string_append out ? != 0 ( nurl_str_eq ( string_data key ) `url.full` ) ( without_port text ) text )
            }
        } {}
        = at + body n
    }
    ^ out
}

@ value String out ( Slice u ) all i from i to → v {
    : ~ i at + from 1
    : i tag ( slice_byte all from )
    : i n ( _wire_varint_at all at )
    ? == tag 24 { ( string_push_int out n ) ^ } {}
    ? == tag 42 {
        ~ < at to {
            : ~ i item + at 1
            : i item_n ( _wire_varint_at all item )
            ( string_push_char out 124 )
            ( value out all item + item item_n )
            = at + item item_n
        }
        ^
    } {}
    ( string_append out ( string_from_slice all at n ) )
}

@ install → i {
    ^ ( trace_install @ TraceSdk {
        TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL TRACE_SAMPLE_NONE TRACE_SAMPLE_ALL TRACE_SAMPLE_NONE
        @ ?( @ TraceSampleAnswer TraceSampleAsk ) { F }
        ( trace_default_limits )
        @ ?( @ v TraceSpanRef SpanContext ) { F }
        \ inout TraceSpanData d → v {
            : ~ String name ( string_new )
            : String said ( told ( slice_from_vec [u] . . d attrs bytes ) . d name_at name )
            ( string_push_str said ? == . d status 2 ` ERROR` `` )
            ( string_push_str said ? > . d events 0 ` event` `` )
            ( string_push_str said ? > . d links 0 ` link` `` )
            ( locked_update [( Vec Ended )] g_ended \ inout ( Vec Ended ) all → v { ( vec_push [Ended] all @ Ended { . . d ctx span . d parent name said } ) } )
        }
    } )
}

// The spans that have ended, in the order of their text, with the names of
// those above them. (A server's ends when its answer is on its way, which may
// be after the client has it: `n` are waited for.)
@ tell s what i n → v {
    ( nurl_print `-- ` ) ( nurl_println what )
    : ~ i tries 0
    ~ && < tries 500 < ( vec_len [Ended] ( locked_get [( Vec Ended )] g_ended ) ) n { ( sleep_ms 10 ) = tries + tries 1 }
    : ( Vec Ended ) all ( locked_get [( Vec Ended )] g_ended )
    ( locked_set [( Vec Ended )] g_ended ( vec_new [Ended] ) )
    : ( Vec String ) lines ( vec_new [String] )
    ~ e all {
        : String line ( string_new )
        : ~ u64 above . e parent
        ~ p all { ? == . p id above { ( string_append line . p name ) ( string_push_str line ` > ` ) } {} }
        ( string_append line . e name )
        ( string_append line . e said )
        ( vec_push [String] lines line )
    }
    ( sort_by [String] lines \ String a String b → i { ^ ( nurl_str_cmp ( string_data a ) ( string_data b ) ) } )
    ~ line lines { ( nurl_println ( string_data line ) ) }
}

// ── the program ────────────────────────────────────────────────────

@ routes i port → Router {
    : Router r ( router_new )
    ( router_get r `/items/:id` \ HttpRequest req Params p → HttpResponse {
        : TraceSpan _s ( trace_span `find` )
        : HttpResponse resp ( response_text 200 `item` )
        ( response_set_header resp `X-Answer` `42` )
        ^ resp
    } )
    ( router_get r `/whose` \ HttpRequest req Params p → HttpResponse {
        : String theirs ( string_new )
        ( traceparent_push theirs ( http_trace_context . req headers ) )
        ( nurl_println ( string_data theirs ) )
        ^ ( response_text 200 `yours` )
    } )
    ( router_get r `/fail` \ HttpRequest req Params p → HttpResponse { ^ ( response_text 503 `no` ) } )
    ( router_get r `/panic` \ HttpRequest req Params p → HttpResponse { ( panic `over` ) ^ ( response_text 200 `never` ) } )
    ( router_get r `/ask` \ HttpRequest req Params p → HttpResponse { ^ ( response_text ( ask port `/items/2` `` ) `asked` ) } )
    ^ r
}

@ ask i port s path s headers → i {
    : String url ( string_from `http://user:pw@127.0.0.1:` )
    ( string_push_int url port )
    ( string_push_str url path )
    ^ ?? ( http_get_with_headers ( string_data url ) headers ) { T r → ( http_status r ) F _ → 0 }
}

@ requests i port → v {
    ( nurl_println ( nurl_str_int ( ask port `/items/1?secret=1` `` ) ) )
    ( nurl_println ( nurl_str_int ( ask port `/fail` `` ) ) )
    ( nurl_println ( nurl_str_int ( ask port `/panic` `` ) ) )
    ( nurl_println ( nurl_str_int ( ask port `/nowhere/3` `Cookie: secret=1\r\nX-Tenant: acme` ) ) )
    ( nurl_println ( nurl_str_int ( ask port `/ask` `` ) ) )
}

// A response written to the connection piece by piece.
@ streamed TcpConn c HttpRequest req → b {
    ? == 0 ( nurl_str_eq ( string_data . req path ) `/stream` ) { ^ F } {}
    : !v NetErr _head ( response_begin_chunked c 200 ( vec_new [Header] ) )
    { : TraceSpan _s ( trace_span `piece` ) : !v NetErr _piece ( response_write_chunk c ( bytes_from_str `one` ) ) }
    : !v NetErr _end ( response_end_chunked c )
    ^ T
}

// `text`, sent as it stands; what comes back is not looked at.
@ raw i port s text → v {
    ?? ( tcp_connect `127.0.0.1` port ) {
        T c → {
            : !v NetErr _sent ( tcp_write_all c ( bytes_from_str text ) )
            ~ T { ?? ( tcp_read_chunk c 4096 ) { T got → { ? == 0 ( vec_len [u] got ) { ^ } {} } F _ → { ^ } } }
        }
        F _ → { ( nurl_println `no connection` ) }
    }
}

// A server that promises ten bytes, sends three and hangs up; and one who
// reads the answer as it comes.
@ cut_short → v {
    ?? ( tcp_listen `127.0.0.1` 0 ) {
        T l → {
            : i port ( port_of l )
            ?? ( thread_spawn \ → v {
                ?? ( tcp_accept l ) {
                    T c → {
                        : !( Vec u ) NetErr _asked ( tcp_read_chunk c 4096 )
                        : !v NetErr _sent ( tcp_write_all c ( bytes_from_str `HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabc` ) )
                    }
                    F _ → {}
                }
            } ) {
                T t → {
                    : String url ( string_from `http://127.0.0.1:` )
                    ( string_push_int url port )
                    ( string_push_str url `/ten` )
                    ?? ( http_stream_open `GET` ( string_data url ) `` `` ) {
                        T st → {
                            : ~ i n 0
                            : ~ b more T
                            ~ more { ?? ( http_stream_next_bytes st ) { T piece → { = n + n ( vec_len [u] piece ) } F → { = more F } } }
                            ( nurl_println_int n )
                        }
                        F _ → { ( nurl_println `no answer` ) }
                    }
                    ( thread_join t )
                }
                F _ → {}
            }
        }
        F _ → {}
    }
}

@ handler sink Router r → ( @ HttpResponse HttpRequest ) { ^ \ HttpRequest req → HttpResponse { ^ ( router_handle r req ) } }

// `body` asks from a thread of its own while this one serves.
@ serve TcpListener listener ( @ v i ) body → v {
    : i port ( port_of listener )
    : HttpServer server ( server_new listener ( handler ( routes port ) ) )
    ?? ( thread_spawn \ → v { ( body port ) ( server_stop server ) } ) {
        T t → {
            ?? ( server_run_pool server 2 ) { T _ → {} F _ → {} }
            ( thread_join t )
        }
        F _ → {}
    }
}

@ port_of TcpListener l → i {
    : ( Vec String ) parts ( string_split ( tcp_local_addr l ) `:` )
    ^ ?? ( string_to_int ( vec_at [String] parts - ( vec_len [String] parts ) 1 ) ) { T n → n F _ → 0 }
}

@ with_server ( @ v i ) body → v {
    ?? ( tcp_listen `127.0.0.1` 0 ) { T l → { ( serve l body ) } F _ → { ( nurl_println `cannot listen` ) } }
}

@ main → i {
    ( with_server \ i port → v { ( requests port ) } )
    ( tell `without an SDK` 0 )
    ? ! ( http_telemetry_on ) { ( nurl_println `nobody else listens` ) } {}
    : i sdk ( install )
    ( with_server \ i port → v { ( requests port ) } )
    ( tell `with one` 13 )

    : ~ HttpTelemetry t ( http_telemetry )
    = . t trust_callers F
    ( vec_push [String] . t request_headers ( string_from `X-Tenant` ) )
    ( vec_push [String] . t request_headers ( string_from `Cookie` ) )
    ( vec_push [String] . t response_headers ( string_from `x-answer` ) )
    ( http_telemetry_set t )
    ( with_server \ i port → v { ( nurl_println ( nurl_str_int ( ask port `/items/4` `X-Tenant: acme\r\nCookie: secret=1` ) ) ) } )
    ( tell `callers are strangers, some headers wanted` 3 )

    ( server_set_stream \ TcpConn c HttpRequest req → b { ^ ( streamed c req ) } )
    ( with_server \ i port → v {
        ( nurl_println ( nurl_str_int ( ask port `/stream` `` ) ) )
        ( raw port `GET http://user:pw@example.org/items/5?x=1 HTTP/1.1\r\nHost: user:pw@example.org:81\r\nConnection: close\r\n\r\n` )
        ( raw port `GET http://user:pw@example.org HTTP/1.1\r\nHost: [::1]:81\r\nConnection: close\r\n\r\n` )
        ( raw port `CONNECT user:pw@example.org:443 HTTP/1.1\r\nHost: example.org\r\nConnection: close\r\n\r\n` )
    } )
    ( tell `a streamed answer, and targets that are whole URLs` 6 )
    ( cut_short )
    { : TraceAsyncSpan _six ( http_client_span `GET` `http` `::1` 8080 `/a` 0 ) }
    ( tell `an answer cut short, and an address with colons` 2 )

    ( trace_uninstall sdk )
    // Without an SDK the caller's trace goes along, unless the program says
    // itself which one the request belongs to.
    ( trace_with ( trace_context_parse ( slice_of_str `00-61626364656667686162636465666768-6162636465666768-01` ) ( slice_of_str `` ) ) \ → v {
        ( with_server \ i port → v {
            ( nurl_println ( nurl_str_int ( ask port `/whose` `` ) ) )
            ( nurl_println ( nurl_str_int ( ask port `/whose` `X-One: 1\r\nTraceParent: 00-61626364656667686162636465666768-7172737475767778-01` ) ) )
        } )
    } )
    ( nurl_println ( nurl_str_int ( ask 1 `/` `` ) ) )
    ( tell `uninstalled` 0 )
    ^ 0
}
