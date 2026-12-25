// Incremental gRPC server. A GrpcServer owns protocol state, never its TcpConn.
// Its owner's drop releases it (a final best-effort flush of the HTTP/2
// connection, then every call); nothing here is released by hand —
// grpc_server_free and the *_free functions are optional early releases.
// Unary, client streaming, server streaming, and bidirectional calls share
// this event API. send accepts one complete message into a bounded queue;
// flush writes only available HTTP/2 credit and next services the peer.
$ `metadata.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/ext/http2_server.nu`
$ `stdlib/ext/rpc_watch.nu`

: GrpcServerLimits {
    i max_message
    i max_buffer
    i max_metadata
    i max_calls
    i max_connection_buffer
    i idle_timeout_ns
}

@ grpc_server_limits → GrpcServerLimits {
    ^ @ GrpcServerLimits { GRPC_DEFAULT_MAX_MESSAGE + GRPC_DEFAULT_MAX_MESSAGE 65536
        GRPC_DEFAULT_MAX_METADATA 256 67108864 30000000000 }
}

: GrpcServerCall {
    i stream_id
    String method
    GrpcDecoder decoder
    i deadline_ns
    b input_ended
    b end_notified
    b headers_sent
    b output_finished
    b cancelled
    b accepts_gzip
    i output_encoding
    ( Vec u ) outgoing
    i outgoing_pos
    ( Vec Header ) trailers
    b finish_requested
    ( Vec Header ) request_trailers
    RpcCall watched  // who hears of the call knows it by this
}

: GrpcServer {
    H2Connection transport
    GrpcServerLimits limits
    ( Vec GrpcServerCall ) calls
    i cursor
    b closed
}

: GrpcServerEvent {
    i kind
    i stream_id
    String method
    ( Vec Header ) metadata
    ( Vec u ) message
    i code
}

@ grpc_server_event_control → i { ^ 0 }

@ grpc_server_event_open → i { ^ 1 }

@ grpc_server_event_message → i { ^ 2 }

@ grpc_server_event_half_close → i { ^ 3 }

@ grpc_server_event_cancelled → i { ^ 4 }

@ grpc_server_event_closed → i { ^ 5 }

@ __grpc_server_event i kind i sid i code → GrpcServerEvent {
    ^ @ GrpcServerEvent { kind sid ( string_new ) ( grpc_metadata_new ) ( vec_new [u] ) code }
}

// Let go of `event` now rather than at the end of its owner's scope.
@ grpc_server_event_free sink GrpcServerEvent event → v {}

// The connection's last frames are flushed (best effort) and its state
// released; the calls go with the drop glue.
% Drop GrpcServer { @ drop GrpcServer server → v { ( h2_conn_free . server transport ) } }

// Let go of `server` now rather than at the end of its owner's scope.
@ grpc_server_free sink GrpcServer server → v {}

@ __grpc_server_transport_error H2ConnErr error → GrpcError {
    ^ ?? error {
        H2ConnReadTimeout → ( grpc_error GRPC_DEADLINE_EXCEEDED `HTTP/2 I/O deadline exceeded` )
        H2ConnEnhanceCalm → ( grpc_error GRPC_RESOURCE_EXHAUSTED `HTTP/2 resource limit exceeded` )
        _ → ( grpc_error GRPC_UNAVAILABLE ( h2_conn_err_name error ) )
    }
}

// Preserve a caller's existing deadline. RPC work and I/O both have a bound;
// the terminal status after an RPC timeout uses the connection's I/O bound.
// Arms the connection's write deadline (the server's transport only: a
// call read out of the table stays valid across it).
@ __grpc_server_write_begin TcpConn tcp i idle_timeout_ns i rpc_deadline → i {
    : i previous ( tcp_write_deadline tcp )
    : ~ i deadline ( grpc_deadline_after ( monotonic_ns ) idle_timeout_ns )
    ? & > rpc_deadline 0 < rpc_deadline deadline { = deadline rpc_deadline } {}
    ? & > previous 0 < previous deadline { = deadline previous } {}
    ( tcp_set_write_deadline tcp deadline )
    ^ previous
}

@ grpc_server_deadline GrpcServer server i sid → !i GrpcError {
    : i idx ( __grpc_server_index server sid )
    ? < idx 0 { ^ @ !i GrpcError { F ( grpc_error GRPC_NOT_FOUND `unknown RPC stream` ) } } {}
    : GrpcServerCall call ( __grpc_server_get . server calls idx )
    ^ @ !i GrpcError { T . call deadline_ns }
}

@ grpc_server_is_cancelled GrpcServer server i sid → b {
    : i idx ( __grpc_server_index server sid )
    ? | . server closed < idx 0 { ^ T } {}
    : GrpcServerCall call ( __grpc_server_get . server calls idx )
    ^ | . call cancelled & > . call deadline_ns 0 >= ( monotonic_ns ) . call deadline_ns
}

@ grpc_server_new TcpConn conn GrpcServerLimits limits → !GrpcServer GrpcError {
    ? | | | | | <= . limits max_message 0 > . limits max_message 2147483647
    < . limits max_buffer + . limits max_message 5 <= . limits max_metadata 0
    | <= . limits max_calls 0 > . limits max_calls 256
    | < . limits max_connection_buffer . limits max_buffer <= . limits idle_timeout_ns 0 {
        ^ @ !GrpcServer GrpcError { F ( grpc_error GRPC_INVALID_ARGUMENT `invalid server limits` ) }
    } {}
    // The preface handshake is bounded as well as established RPC traffic.
    : i deadline ( grpc_deadline_after ( monotonic_ns ) . limits idle_timeout_ns )
    : !H2Connection H2ConnErr opened ( h2_conn_new_until conn deadline )
    ?? opened {
        F e → { ^ @ !GrpcServer GrpcError { F ( __grpc_server_transport_error e ) } }
        T transport → {
            ^ @ !GrpcServer GrpcError { T @ GrpcServer { transport limits ( vec_new [GrpcServerCall] ) 0 F } }
        }
    }
}

@ __grpc_server_index GrpcServer server i sid → i {
    : ~ i k 0
    : ( Slice GrpcServerCall ) p ( slice_from_vec [GrpcServerCall] . server calls )
    ~ < k ( vec_len [GrpcServerCall] . server calls ) {
        : GrpcServerCall call ( slice_at [GrpcServerCall] p k )
        ? == . call stream_id sid { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// The call in slot `idx` of the server's table (`. server calls`): a borrow
// of that table only.
@ __grpc_server_get ( Vec GrpcServerCall ) calls i idx → GrpcServerCall {
    ^ ( vec_at [GrpcServerCall] calls idx )
}

// Check the call in slot `idx` out of the table to change it, and put it
// back with __grpc_slot_put. While it is out, the table is one call
// shorter and its last call sits in slot `idx`, so nothing in between may
// look a call up by its index or stream id. No copy and no allocation:
// two swaps, a pop and a push.
@ __grpc_slot_take inout GrpcServer server i idx → GrpcServerCall {
    : b _s ( vec_swap [GrpcServerCall] . server calls idx - ( vec_len [GrpcServerCall] . server calls ) 1 )
    ?? ( vec_pop [GrpcServerCall] . server calls ) {
        T c → { ^ c }
        F → { ( nurl_panic `grpc: no call in that slot` ) }
    }
}

@ __grpc_slot_put inout GrpcServer server i idx sink GrpcServerCall c → v {
    ( vec_push [GrpcServerCall] . server calls c )
    : b _s ( vec_swap [GrpcServerCall] . server calls idx - ( vec_len [GrpcServerCall] . server calls ) 1 )
}

// Response headers went out with `encoding`.
@ __grpc_call_headers_sent inout GrpcServer server i idx i encoding → v {
    : ~ GrpcServerCall c ( __grpc_slot_take server idx )
    = . c headers_sent T
    = . c output_encoding encoding
    ( __grpc_slot_put server idx c )
}

// `frame` joins the call's send queue (what was sent already is cut off
// the front first).
@ __grpc_call_queue inout GrpcServer server i idx ( Vec u ) frame → v {
    : ~ GrpcServerCall c ( __grpc_slot_take server idx )
    ? > . c outgoing_pos 0 {
        : i queued - ( vec_len [u] . c outgoing ) . c outgoing_pos
        : ( Vec u ) compact ( vec_new [u] )
        ( vec_extend_range [u] compact . c outgoing . c outgoing_pos queued )
        = . c outgoing compact
        = . c outgoing_pos 0
    } {}
    ( vec_extend [u] . c outgoing frame )
    ( __grpc_slot_put server idx c )
}

// The call's status trailers are queued: they replace any set before.
@ __grpc_call_finish inout GrpcServer server i idx sink ( Vec Header ) trailers → v {
    : ~ GrpcServerCall c ( __grpc_slot_take server idx )
    = . c trailers trailers
    = . c finish_requested T
    ( __grpc_slot_put server idx c )
}

// A decoder whose call has finished keeps no input.
@ __grpc_decoder_drain inout GrpcDecoder d → v {
    = . d pending ( vec_new [u] )
    = . d pos 0
}

// Drop the calls that are over: cancelled, or answered with their input
// ended and the end reported.
@ __grpc_server_prune inout GrpcServer server → v {
    ( vec_retain [GrpcServerCall] . server calls \ GrpcServerCall call → b {
        ^ ! | . call cancelled & & . call output_finished . call input_ended . call end_notified
    } )
}

@ __grpc_server_buffered GrpcServer server → i {
    : ~ i total 0
    : ~ i k 0
    ~ < k ( vec_len [GrpcServerCall] . server calls ) {
        : GrpcServerCall call ( __grpc_server_get . server calls k )
        : GrpcDecoder decoder . call decoder
        = total + total + ( vec_len [u] . decoder pending ) ( vec_len [u] . call outgoing )
        = k + k 1
    }
    ^ total
}

@ __grpc_server_alive GrpcServer server i sid → !i GrpcError {
    ? . server closed { ^ @ !i GrpcError { F ( grpc_error GRPC_UNAVAILABLE `server connection is closed` ) } } {}
    : i idx ( __grpc_server_index server sid )
    ? < idx 0 { ^ @ !i GrpcError { F ( grpc_error GRPC_NOT_FOUND `unknown RPC stream` ) } } {}
    : GrpcServerCall call ( __grpc_server_get . server calls idx )
    ? | . call cancelled . call output_finished { ^ @ !i GrpcError { F ( grpc_error GRPC_CANCELLED `RPC has ended` ) } } {}
    ? & > . call deadline_ns 0 >= ( monotonic_ns ) . call deadline_ns {
        ^ @ !i GrpcError { F ( grpc_error GRPC_DEADLINE_EXCEEDED `RPC deadline exceeded` ) }
    } {}
    ^ @ !i GrpcError { T idx }
}

@ __grpc_server_headers ( Vec Header ) metadata i encoding i max_metadata → !( Vec Header ) GrpcError {
    : ( Vec Header ) encoded \ ( grpc_metadata_encode metadata max_metadata )
    : ( Vec Header ) headers ( grpc_metadata_new )
    ( vec_push [Header] headers ( header_new `:status` `200` ) )
    ( vec_push [Header] headers ( header_new `content-type` `application/grpc` ) )
    ( vec_push [Header] headers ( header_new `grpc-accept-encoding` `identity,gzip` ) )
    ? == encoding GRPC_GZIP {
        ( vec_push [Header] headers ( header_new `grpc-encoding` `gzip` ) )
    } {}
    : ~ i k 0
    ~ < k ( vec_len [Header] encoded ) {
        ( vec_push [Header] headers ( grpc_header_clone ( vec_at [Header] encoded k ) ) )
        = k + k 1
    }
    ?? ( grpc_headers_check_size headers max_metadata ) {
        T _ → { ^ @ !( Vec Header ) GrpcError { T headers } }
        F e → { ^ @ !( Vec Header ) GrpcError { F e } }
    }
}

@ grpc_server_send_metadata inout GrpcServer server i sid ( Vec Header ) metadata i encoding → !v GrpcError {
    : i idx \ ( __grpc_server_alive server sid )
    : GrpcServerCall call ( __grpc_server_get . server calls idx )
    ? | . call headers_sent . call finish_requested {
        ^ @ !v GrpcError { F ( grpc_error GRPC_FAILED_PRECONDITION `response headers already sent` ) }
    } {}
    ? | & != encoding GRPC_IDENTITY != encoding GRPC_GZIP
    & == encoding GRPC_GZIP ! . call accepts_gzip {
        ^ @ !v GrpcError { F ( grpc_error GRPC_UNIMPLEMENTED `response encoding is not supported by the peer` ) }
    } {}
    : ( Vec Header ) headers \ ( __grpc_server_headers metadata encoding . . server limits max_metadata )
    : i previous ( __grpc_server_write_begin . . server transport tcp . . server limits idle_timeout_ns . call deadline_ns )
    : !v H2ConnErr written ( h2_stream_headers . server transport sid headers F )
    ( tcp_set_write_deadline . . server transport tcp previous )
    ?? written { T _ → {} F e → { = . server closed T ^ @ !v GrpcError { F ( __grpc_server_transport_error e ) } } }
    ( __grpc_call_headers_sent server idx encoding )
    ^ @ !v GrpcError { T 0 }
}

@ __grpc_server_default_headers inout GrpcServer server i sid → !v GrpcError {
    : ( Vec Header ) empty ( grpc_metadata_new )
    : !v GrpcError result ( grpc_server_send_metadata server sid empty GRPC_IDENTITY )
    ^ result
}

// Flushes queued frames without consuming any peer frame. A stalled stream
// does not prevent another stream from sending or receiving messages.
@ grpc_server_flush inout GrpcServer server → !v GrpcError {
    : ~ b progress T
    ~ progress {
        = progress F
        : ~ i k 0
        ~ < k ( vec_len [GrpcServerCall] . server calls ) {
            : GrpcServerCall peek ( __grpc_server_get . server calls k )
            ? & ! . peek cancelled ! . peek output_finished {
                : ~ GrpcServerCall call ( __grpc_slot_take server k )
                : i previous ( __grpc_server_write_begin . . server transport tcp . . server limits idle_timeout_ns . call deadline_ns )
                : i length ( vec_len [u] . call outgoing )
                ? > length . call outgoing_pos {
                    : !i H2ConnErr written ( h2_stream_data_at . server transport . call stream_id . call outgoing . call outgoing_pos F )
                    ?? written {
                        F e → {
                            ( tcp_set_write_deadline . . server transport tcp previous )
                            = . server closed T
                            ( __grpc_slot_put server k call )
                            ^ @ !v GrpcError { F ( __grpc_server_transport_error e ) }
                        }
                        T n → { = . call outgoing_pos + . call outgoing_pos n ? > n 0 { = progress T } {} }
                    }
                } {}
                ? == . call outgoing_pos length {
                    ? > length 0 { = . call outgoing ( vec_new [u] ) } {}
                    = . call outgoing_pos 0
                    ? . call finish_requested {
                        : !v H2ConnErr finished ( h2_stream_trailers . server transport . call stream_id . call trailers )
                        ?? finished { T _ → {} F e → {
                                ( tcp_set_write_deadline . . server transport tcp previous )
                                = . server closed T
                                ( __grpc_slot_put server k call )
                                ^ @ !v GrpcError { F ( __grpc_server_transport_error e ) }
                            } }
                        = . call output_finished T
                        = progress T
                    } {}
                } {}
                ( tcp_set_write_deadline . . server transport tcp previous )
                ( __grpc_slot_put server k call )
            } {}
            = k + k 1
        }
    }
    ^ @ !v GrpcError { T 0 }
}

// While what this returns lives, the code works for call `sid`: the spans it
// makes are under the call's, what it asks others takes the call's trace
// along, and the caller's baggage is the current one. One line where a
// handler begins:
//
//   : RpcServing _s ( grpc_server_enter server . event stream_id )
@ grpc_server_enter GrpcServer server i sid → RpcServing {
    : i idx ( __grpc_server_index server sid )
    ^ ? < idx 0 ( rpc_enter ( rpc_unwatched ) ) ( rpc_enter . ( __grpc_server_get . server calls idx ) watched )
}

// Success means the message was accepted. The caller keeps its input; the
// server owns the encoded frame until all bytes have reached the peer.
@ grpc_server_send inout GrpcServer server i sid ( Vec u ) message → !v GrpcError {
    : i idx \ ( __grpc_server_alive server sid )
    : GrpcServerCall initial ( __grpc_server_get . server calls idx )
    ? . initial finish_requested { ^ @ !v GrpcError { F ( grpc_error GRPC_FAILED_PRECONDITION `status trailers already queued` ) } } {}
    ? ! . initial headers_sent { \ ( __grpc_server_default_headers server sid ) } {}
    : GrpcServerCall call ( __grpc_server_get . server calls idx )
    : ( Vec u ) frame \ ( grpc_frame message . call output_encoding . . server limits max_message )
    : i n ( vec_len [u] frame )
    : i queued - ( vec_len [u] . call outgoing ) . call outgoing_pos
    ? | > n - . . server limits max_buffer queued
    > n - . . server limits max_connection_buffer ( __grpc_server_buffered server ) {
        ^ @ !v GrpcError { F ( grpc_error GRPC_RESOURCE_EXHAUSTED `response queue exceeds limit` ) }
    } {}
    ( __grpc_call_queue server idx frame )
    ^ ( grpc_server_flush server )
}

@ grpc_server_finish inout GrpcServer server i sid GrpcStatus status ( Vec Header ) metadata → !v GrpcError {
    : i idx \ ( __grpc_server_alive server sid )
    : GrpcServerCall initial ( __grpc_server_get . server calls idx )
    ? . initial finish_requested { ^ @ !v GrpcError { F ( grpc_error GRPC_FAILED_PRECONDITION `status trailers already queued` ) } } {}
    : ( Vec Header ) trailers \ ( grpc_status_headers status metadata . . server limits max_metadata )
    ? ! . initial headers_sent {
        : !v GrpcError hr ( __grpc_server_default_headers server sid )
        ?? hr { T _ → {} F e → { ^ @ !v GrpcError { F e } } }
    } {}
    ( __grpc_call_finish server idx trailers )
    ( grpc_call_over . ( __grpc_server_get . server calls idx ) watched . status code T )
    ^ ( grpc_server_flush server )
}

// Send a terminal status without an application callback (malformed request,
// deadline, or message decoder error). An existing send queue is discarded.
@ __grpc_server_reject inout GrpcServer server i sid i code s message i http_status → !v GrpcError {
    : GrpcStatus status ( grpc_status code message )
    : ( Vec Header ) empty ( grpc_metadata_new )
    : !( Vec Header ) GrpcError encoded ( grpc_status_headers status empty . . server limits max_metadata )
    : ~ ( Vec Header ) trailers ( grpc_metadata_new )
    ?? encoded {
        T headers → { = trailers headers }
        F e → { ^ @ !v GrpcError { F e } }
    }
    : i idx ( __grpc_server_index server sid )
    : ~ b headers_sent F
    : ~ b output_finished F
    ? >= idx 0 {
        : GrpcServerCall call ( __grpc_server_get . server calls idx )
        = headers_sent . call headers_sent
        = output_finished . call output_finished
    } {}
    ? output_finished { ^ @ !v GrpcError { T 0 } } {}
    : i previous ( __grpc_server_write_begin . . server transport tcp . . server limits idle_timeout_ns 0 )
    : ~ ! v H2ConnErr result @ !v H2ConnErr { T 0 }
    ? headers_sent {
        = result ( h2_stream_trailers . server transport sid trailers )
    } {
        : ( Vec Header ) headers ( grpc_metadata_new )
        ( vec_push [Header] headers ( header_new `:status` ( nurl_str_int http_status ) ) )
        ( vec_push [Header] headers ( header_new `content-type` `application/grpc` ) )
        ( vec_push [Header] headers ( header_new `grpc-accept-encoding` `identity,gzip` ) )
        : ~ i k 0
        ~ < k ( vec_len [Header] trailers ) {
            ( vec_push [Header] headers ( grpc_header_clone ( vec_at [Header] trailers k ) ) )
            = k + k 1
        }
        ?? ( grpc_headers_check_size headers . . server limits max_metadata ) {
            T _ → {}
            F e → {
                ( tcp_set_write_deadline . . server transport tcp previous )
                ^ @ !v GrpcError { F e }
            }
        }
        = result ( h2_stream_headers . server transport sid headers T )
    }
    ( tcp_set_write_deadline . . server transport tcp previous )
    ?? result { T _ → {} F e → { = . server closed T ^ @ !v GrpcError { F ( __grpc_server_transport_error e ) } } }
    ? >= idx 0 {
        : ~ GrpcServerCall call ( __grpc_slot_take server idx )
        = . call outgoing ( vec_new [u] )
        = . call outgoing_pos 0
        = . call output_finished T
        = . call cancelled T
        ( grpc_call_over . call watched code T )
        ( __grpc_slot_put server idx call )
    } {}
    ^ @ !v GrpcError { T 0 }
}

@ __grpc_accept_gzip s text → b {
    : String value ( string_from text )
    : ~ i start 0
    : ~ i k 0
    : i n ( string_len value )
    : ~ b found F
    ~ <= k n {
        ? | == k n == ( string_get value k ) 44 {
            : String part ( string_substr value start - k start )
            : String trimmed ( string_trim part )
            ? != 0 ( nurl_str_eq ( string_data trimmed ) `gzip` ) { = found T } {}
            = start + k 1
        } {}
        = k + k 1
    }
    ^ found
}

@ __grpc_server_open inout GrpcServer server H2Event event → !GrpcServerEvent GrpcError {
    : i sid . event stream_id
    : ( Vec Header ) headers . event headers
    : ~ i error_code GRPC_OK
    : ~ s error_message ``
    : ~ i http_status 200
    ? != 0 ( nurl_str_eq ( grpc_header_value headers `:method` ) `POST` ) {} {
        = error_code GRPC_UNIMPLEMENTED = error_message `gRPC requires POST`
    }
    : s method ( grpc_header_value headers `:path` )
    ? ! ( grpc_method_path method ) { = error_code GRPC_UNIMPLEMENTED = error_message `invalid gRPC method path` } {}
    : String content_type ( string_from ( grpc_header_value headers `content-type` ) )
    ? | != ( grpc_header_count headers `content-type` ) 1 ! ( grpc_content_type content_type ) {
        = error_code GRPC_INTERNAL = error_message `unsupported gRPC content-type` = http_status 415
    } {}
    ? | != ( grpc_header_count headers `te` ) 1
    == 0 ( nurl_str_eq ( grpc_header_value headers `te` ) `trailers` ) {
        = error_code GRPC_INVALID_ARGUMENT = error_message `gRPC requires te: trailers`
    } {}
    ? | > ( grpc_header_count headers `grpc-encoding` ) 1 > ( grpc_header_count headers `grpc-timeout` ) 1 {
        = error_code GRPC_INVALID_ARGUMENT = error_message `duplicate protocol metadata`
    } {}
    ? >= ( vec_len [GrpcServerCall] . server calls ) . . server limits max_calls {
        = error_code GRPC_RESOURCE_EXHAUSTED = error_message `too many active RPCs`
    } {}
    : ~ i encoding GRPC_IDENTITY
    ?? ( grpc_encoding ( grpc_header_value headers `grpc-encoding` ) ) {
        T value → { = encoding value }
        F e → { = error_code . e code = error_message `unsupported grpc-encoding` }
    }
    : ~ i deadline_ns 0
    ? == ( grpc_header_count headers `grpc-timeout` ) 1 {
        : String timeout ( string_from ( grpc_header_value headers `grpc-timeout` ) )
        : !i GrpcError parsed ( grpc_timeout_ns timeout )
        ?? parsed {
            T duration → { = deadline_ns ( grpc_deadline_after ( monotonic_ns ) duration ) }
            F e → { = error_code . e code = error_message `invalid grpc-timeout` }
        }
    } {}
    ? & > deadline_ns 0 >= ( monotonic_ns ) deadline_ns {
        = error_code GRPC_DEADLINE_EXCEEDED = error_message `RPC deadline exceeded`
    } {}
    : ~ ( Vec Header ) metadata ( grpc_metadata_new )
    ?? ( grpc_metadata_decode headers . . server limits max_metadata ) {
        T value → { = metadata value }
        F e → { = error_code . e code = error_message `invalid request metadata` }
    }
    ? != error_code GRPC_OK {
        \ ( __grpc_server_reject server sid error_code error_message http_status )
        ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_cancelled ) sid error_code ) }
    } {}
    : !GrpcDecoder GrpcError dr ( grpc_decoder . . server limits max_message . . server limits max_buffer encoding )
    ?? dr {
        F e → { ^ @ !GrpcServerEvent GrpcError { F e } }
        T decoder → {
            : GrpcServerCall call @ GrpcServerCall { sid ( string_from method ) decoder deadline_ns
                . event end_stream F F F F ( __grpc_accept_gzip ( grpc_header_value headers `grpc-accept-encoding` ) )
                GRPC_IDENTITY ( vec_new [u] ) 0 ( grpc_metadata_new ) F ( grpc_metadata_new )
                ( rpc_called `grpc` ( grpc_method_name method ) ( string_from ( tcp_peer_addr . . server transport tcp ) ) metadata ) }
            ( vec_push [GrpcServerCall] . server calls call )
            ^ @ !GrpcServerEvent GrpcError { T @ GrpcServerEvent {
                    ( grpc_server_event_open ) sid ( string_from method ) metadata ( vec_new [u] ) GRPC_OK } }
        }
    }
}

// Poll pending decoded messages before reading more wire bytes. This makes
// message boundaries independent of HTTP/2 frame boundaries and bounds memory.
@ __grpc_server_pending inout GrpcServer server → !GrpcServerEvent GrpcError {
    : i count ( vec_len [GrpcServerCall] . server calls )
    : ~ i visited 0
    ~ < visited count {
        : i idx % + . server cursor visited count
        // The call is checked out while it is updated, and back in the
        // table before a reject (which looks it up) and before any return.
        : ~ GrpcServerCall call ( __grpc_slot_take server idx )
        : i sid . call stream_id
        ? . call output_finished {
            ( __grpc_decoder_drain . call decoder )
            ? . call input_ended { = . call end_notified T } {}
        } {}
        ? & ! . call cancelled > . call deadline_ns 0 {
            ? & ! . call output_finished >= ( monotonic_ns ) . call deadline_ns {
                ( __grpc_slot_put server idx call )
                \ ( __grpc_server_reject server sid GRPC_DEADLINE_EXCEEDED `RPC deadline exceeded` 200 )
                ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_cancelled ) sid GRPC_DEADLINE_EXCEEDED ) }
            } {}
        } {}
        ? & ! . call cancelled ! . call end_notified {
            : !GrpcMessage GrpcError decoded ( grpc_decoder_next . call decoder )
            ?? decoded {
                F e → {
                    : i code . e code
                    ( __grpc_slot_put server idx call )
                    : !v GrpcError rejected ( __grpc_server_reject server sid code ( string_data . e message ) 200 )
                    \ rejected
                    ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_cancelled ) sid code ) }
                }
                T message → {
                    ? . message present {
                        = . server cursor + idx 1
                        : String method ( string_clone . call method )
                        ( __grpc_slot_put server idx call )
                        ^ @ !GrpcServerEvent GrpcError { T @ GrpcServerEvent {
                                ( grpc_server_event_message ) sid method
                                ( grpc_metadata_new ) . message data GRPC_OK } }
                    } {}
                }
            }
            ? . call input_ended {
                : !v GrpcError finished ( grpc_decoder_finish . call decoder )
                ?? finished {
                    F e → {
                        : i code . e code
                        ( __grpc_slot_put server idx call )
                        : !v GrpcError rejected ( __grpc_server_reject server sid code ( string_data . e message ) 200 )
                        \ rejected
                        ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_cancelled ) sid code ) }
                    }
                    T _ → {
                        = . call end_notified T
                        = . server cursor + idx 1
                        : String method ( string_clone . call method )
                        : ( Vec Header ) trailers ( grpc_metadata_clone . call request_trailers )
                        ( __grpc_slot_put server idx call )
                        ^ @ !GrpcServerEvent GrpcError { T @ GrpcServerEvent {
                                ( grpc_server_event_half_close ) sid method trailers ( vec_new [u] ) GRPC_OK } }
                    }
                }
            } {}
        } {}
        ( __grpc_slot_put server idx call )
        = visited + visited 1
    }
    ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_control ) 0 GRPC_OK ) }
}

@ __grpc_server_receive inout GrpcServer server H2Event event → !GrpcServerEvent GrpcError {
    : i kind . event kind
    : i sid . event stream_id
    ? == kind ( h2_event_headers ) { ^ ( __grpc_server_open server event ) } {}
    ? == kind ( h2_event_closed ) {
        = . server closed T
        ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_closed ) 0 GRPC_OK ) }
    } {}
    : i idx ( __grpc_server_index server sid )
    ? >= idx 0 {
        ? == kind ( h2_event_reset ) {
            : ~ GrpcServerCall reset ( __grpc_slot_take server idx )
            = . reset cancelled T
            ( grpc_call_over . reset watched GRPC_CANCELLED T )
            ( __grpc_slot_put server idx reset )
            ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_cancelled ) sid ( grpc_reset_status . event error_code ) ) }
        } {}
        ? == kind ( h2_event_data ) {
            ? . ( __grpc_server_get . server calls idx ) output_finished {
                ? . event end_stream {
                    : ~ GrpcServerCall ended ( __grpc_slot_take server idx )
                    = . ended input_ended T
                    ( __grpc_slot_put server idx ended )
                } {}
                ^ ( __grpc_server_pending server )
            } {}
            : i n ( vec_len [u] . event data )
            ? > n - . . server limits max_connection_buffer ( __grpc_server_buffered server ) {
                \ ( __grpc_server_reject server sid GRPC_RESOURCE_EXHAUSTED `connection receive queue exceeds limit` 200 )
                ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_cancelled ) sid GRPC_RESOURCE_EXHAUSTED ) }
            } {}
            : ~ GrpcServerCall call ( __grpc_slot_take server idx )
            : !v GrpcError fed ( grpc_decoder_feed . call decoder . event data )
            ( __grpc_slot_put server idx call )
            ?? fed {
                T _ → {}
                F e → {
                    : i code . e code
                    : !v GrpcError rejected ( __grpc_server_reject server sid code ( string_data . e message ) 200 )
                    \ rejected
                    ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_cancelled ) sid code ) }
                }
            }
        } {}
        ? == kind ( h2_event_trailers ) {
            ?? ( grpc_metadata_decode . event headers . . server limits max_metadata ) {
                T metadata → {
                    // The new trailers replace (and drop) the old ones.
                    : ~ GrpcServerCall tcall ( __grpc_slot_take server idx )
                    = . tcall request_trailers metadata
                    ( __grpc_slot_put server idx tcall )
                }
                F e → {
                    : i code . e code
                    : !v GrpcError rejected ( __grpc_server_reject server sid code ( string_data . e message ) 200 )
                    \ rejected
                    ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_cancelled ) sid code ) }
                }
            }
        } {}
        ? . event end_stream {
            : ~ GrpcServerCall last ( __grpc_slot_take server idx )
            = . last input_ended T
            ( __grpc_slot_put server idx last )
        } {}
    } {}
    ^ ( __grpc_server_pending server )
}

@ grpc_server_next inout GrpcServer server → !GrpcServerEvent GrpcError {
    ^ ( grpc_server_next_until server 0 )
}

// Application timers can wake an idle connection without cancelling its
// RPCs. An expired poll deadline returns control; RPC deadlines still produce
// cancelled events and terminal status. Zero uses the ordinary idle bound.
@ grpc_server_next_until inout GrpcServer server i poll_deadline_ns → !GrpcServerEvent GrpcError {
    ? . server closed {
        ^ @ !GrpcServerEvent GrpcError { T ( __grpc_server_event ( grpc_server_event_closed ) 0 GRPC_OK ) }
    } {}
    ( __grpc_server_prune server )
    : !GrpcServerEvent GrpcError pending ( __grpc_server_pending server )
    ?? pending {
        F e → { ^ @ !GrpcServerEvent GrpcError { F e } }
        T event → {
            ? != . event kind ( grpc_server_event_control ) { ^ @ !GrpcServerEvent GrpcError { T event } } {}
        }
    }
    \ ( grpc_server_flush server )
    : i idle_deadline ( grpc_deadline_after ( monotonic_ns ) . . server limits idle_timeout_ns )
    : ~ i deadline idle_deadline
    ? & > poll_deadline_ns 0 < poll_deadline_ns deadline { = deadline poll_deadline_ns } {}
    : ~ i k 0
    ~ < k ( vec_len [GrpcServerCall] . server calls ) {
        : GrpcServerCall call ( __grpc_server_get . server calls k )
        ? & & ! . call cancelled ! . call output_finished > . call deadline_ns 0 {
            ? < . call deadline_ns deadline { = deadline . call deadline_ns } {}
        } {}
        = k + k 1
    }
    : !H2Event H2ConnErr next ( h2_conn_next_until . server transport deadline )
    ?? next {
        F e → {
            ?? e {
                H2ConnReadTimeout → {
                    ? < deadline idle_deadline { ^ ( __grpc_server_pending server ) } {}
                }
                _ → {}
            }
            = . server closed T
            ^ @ !GrpcServerEvent GrpcError { F ( __grpc_server_transport_error e ) }
        }
        T event → {
            : !GrpcServerEvent GrpcError received ( __grpc_server_receive server event )
            ^ received
        }
    }
}
