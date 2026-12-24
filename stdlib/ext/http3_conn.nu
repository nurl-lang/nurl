// stdlib/ext/http3_conn.nu — HTTP/3 (RFC 9114) over one QUIC
// connection, server side: the control and QPACK streams both ways,
// request streams turned into `HttpRequest`s for the same handler the
// HTTP/1.1 and HTTP/2 paths call, and the response written back as
// HEADERS + DATA + FIN.
//
//   ( h3_conn_new qc body_max )                 → H3Conn    opens our control / QPACK streams, sends SETTINGS
//   ( h3_conn_new_streams qc body_max hd q cap ext_connect ) → H3Conn   streaming mode; ext: RFC 9220 offered
//                                                           (one more owner of `qc`)
//   ( h3_conn_free h )                          → v         early release (optional: the last owner
//                                                           of an H3Conn releases it)
//   ( h3_conn_on_readable h handler )           → v         drain `quic_conn_take_readable`, run requests
//   ( h3_conn_goaway h )                        → v         GOAWAY: no new requests (shutdown)
//
// Errors are the RFC's: a connection error closes the QUIC connection
// with the HTTP/3 code (application close); a malformed request is a
// stream error (RESET_STREAM + STOP_SENDING with H3_MESSAGE_ERROR).
// Server push is never used (no MAX_PUSH_ID is sent); a push stream or
// PUSH_PROMISE from the peer is a violation, as the RFC says.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/quic_varint.nu`
$ `stdlib/std/quic_conn.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/ext/http3_frame.nu`
$ `stdlib/ext/http3_qpack.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/ext/server_stream.nu`

: H3Stream {
    i id
    i kind
    ( Vec u ) buf
    i at  // what of `buf` has been read (__h3_left)
    i state
    ( Vec Header ) headers
    ( Vec u ) body
    i done
    i drem  // streaming mode: payload bytes of the DATA frame under way not read yet
    i body_seen  // …and the body's bytes the frames announced so far
    i clen  // streaming mode: the request's content-length (-1: none)
    i hstart  // streaming mode: when its first bytes came (ms), for the head's deadline
    i srem  // streaming mode: bytes of an unknown frame still to skip
}

@ h3_kind_request → i { ^ 0 }

@ h3_kind_control → i { ^ 1 }

@ h3_kind_push → i { ^ 2 }

@ h3_kind_qpack_encoder → i { ^ 3 }

@ h3_kind_qpack_decoder → i { ^ 4 }

@ h3_kind_ignored → i { ^ 5 }

@ h3_kind_unknown → i { ^ -1 }

// A stream's state in an rcbox (stdlib/core/rcbox.nu). The connection's
// list holds one owner of each; the code below works on the H3Stream in
// place (its address stays put while the list grows or shrinks), and the
// stream goes when it leaves the list or the connection goes.
: H3StreamBox { ( Shared H3Stream ) ctl }

@ H3StreamBox_share H3StreamBox h → H3StreamBox { ^ @ H3StreamBox { ( shared_clone [H3Stream] . h ctl ) } }

@ H3StreamBox_drop sink H3StreamBox h → v {}

@ __h3_stream_new i id i kind → H3StreamBox {
    ^ @ H3StreamBox { ( shared_new [H3Stream] @ H3Stream {
            id kind ( vec_new [u] ) 0 0 ( vec_new [Header] ) ( vec_new [u] ) 0 0 0 -1 0 0
        } ) }
}

// What has arrived on a stream and is not read yet: `buf` from `at` on.
// Reading only moves `at`; the bytes read go when more arrive (__h3_more).
// Taking each frame off the buffer's front moved the rest of it down once a
// frame, and a peer's frames may be two bytes long.
@ __h3_left * H3Stream s → i { ^ - ( vec_len [u] . s buf ) . s at }

@ __h3_take * H3Stream s i n → v { = . s at + . s at ? < n ( __h3_left s ) n ( __h3_left s ) }

@ __h3_more * H3Stream s ( Vec u ) part → v {
    ? > . s at 0 {
        : i left ( __h3_left s )
        : *u p ( vec_data [u] . s buf )
        ( nurl_memmove # s p # s # *u + # i p . s at left )
        ( vec_set_len [u] . s buf left )
        = . s at 0
    } {}
    ( bytes_extend_bytes . s buf part )
}

: H3ConnImpl {
    QuicConn qc
    ( Vec H3StreamBox ) streams
    i ctl_out
    i enc_out
    i dec_out
    i peer_control
    i peer_qenc
    i peer_qdec
    i peer_settings
    i max_field_section
    i body_max
    i goaway_sent
    i failed
    // streaming mode (h3_conn_new_streams): each request runs on a fiber
    // of its own through a ServerStream
    i smode
    SsHandler hd
    SsQueue q
    ( Vec ServerStream ) active
    ( Vec i ) pend  // request streams with bytes left in QUIC: read once their box has room
    i cap  // body bytes a box holds before the stream is left unread
    i req_hi  // one past the highest request stream id taken in (0: none yet)
    i goaway_id  // the id our GOAWAY named: request streams from there on are refused
    i header_ms  // streaming mode: a request head must be whole this long after its first byte (0: no bound)
    i drain_state  // a server's graceful stop: 0 not looked at · 1 GOAWAY owed or under way · 2 sent
    b ext_connect  // our SETTINGS took extended CONNECT (RFC 9220): `:protocol` is a request's
    HttpServed served  // what its requests' spans have in common; none until the first
}

// An H3Conn is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it — the
// streams and the QuicConn it shares go with the fields.
: H3Conn { ( Shared H3ConnImpl ) ctl }

@ H3Conn_share H3Conn h → H3Conn { ^ @ H3Conn { ( shared_clone [H3ConnImpl] . h ctl ) } }

@ H3Conn_drop sink H3Conn h → v {}

@ __H3Conn_ptr H3Conn h → *H3ConnImpl { ^ ( shared_ptr [H3ConnImpl] . h ctl ) }

@ h3_default_max_field_section → i { ^ 65536 }

@ h3_conn_new QuicConn qc i body_max → H3Conn { ^ ( __h3_conn_new qc body_max F ) }

@ __h3_conn_new QuicConn qc i body_max b ext_connect → H3Conn {
    : ( Shared H3ConnImpl ) h__box ( shared_zero [H3ConnImpl] )
    : *H3ConnImpl h ( shared_ptr [H3ConnImpl] h__box )
    = . h qc ( QuicConn_share qc )
    = . h streams ( vec_new [H3StreamBox] )
    = . h peer_control -1
    = . h peer_qenc -1
    = . h peer_qdec -1
    = . h peer_settings 0
    = . h max_field_section ( h3_default_max_field_section )
    = . h body_max body_max
    = . h goaway_sent 0
    = . h failed 0
    = . h ext_connect ext_connect
    = . h active ( vec_new [ServerStream] )
    = . h pend ( vec_new [i] )
    // our unidirectional streams: control (type 0x00 + SETTINGS), QPACK
    // encoder (0x02) and decoder (0x03), each just its type byte
    = . h ctl_out ( quic_conn_open_uni qc )
    = . h enc_out ( quic_conn_open_uni qc )
    = . h dec_out ( quic_conn_open_uni qc )
    ? >= . h ctl_out 0 {
        : ( Vec u ) c ( vec_new [u] )
        ( quic_varint_push c ( h3_st_control ) )
        ( h3_push_settings_ext c ( h3_default_max_field_section ) ext_connect )
        : i _n ( quic_conn_stream_send qc . h ctl_out c F )
    } {}
    ? >= . h enc_out 0 {
        : ( Vec u ) e ( vec_new [u] )
        ( quic_varint_push e ( h3_st_qpack_encoder ) )
        : i _n ( quic_conn_stream_send qc . h enc_out e F )
    } {}
    ? >= . h dec_out 0 {
        : ( Vec u ) d ( vec_new [u] )
        ( quic_varint_push d ( h3_st_qpack_decoder ) )
        : i _n ( quic_conn_stream_send qc . h dec_out d F )
    } {}
    ^ @ H3Conn { h__box }
}

// Let go of `h` now rather than at the end of its owner's scope.
@ h3_conn_free sink H3Conn h → v {}

@ __h3_ri ( Vec i ) v i k → i {
    ?? ( vec_get [i] v k ) { T x → ^ x F → ^ 0 }
}

// The k-th stream of the list, in place.
@ __h3_si * H3ConnImpl h i k → *H3Stream {
    ?? ( vec_get [H3StreamBox] . h streams k ) { T b → ^ ( shared_ptr [H3Stream] . b ctl ) F → ^ # *H3Stream 0 }
}

@ __h3_stream_get * H3ConnImpl h i id → *H3Stream {
    : ~ i k 0
    ~ < k ( vec_len [H3StreamBox] . h streams ) {
        : *H3Stream s ( __h3_si h k )
        ? == . s id id { ^ s } {}
        = k + k 1
    }
    ^ # *H3Stream 0
}

@ __h3_stream_drop * H3ConnImpl h i id → v {
    : ~ i k 0
    ~ < k ( vec_len [H3StreamBox] . h streams ) {
        : *H3Stream s ( __h3_si h k )
        ? == . s id id {
            ?? ( vec_remove [H3StreamBox] . h streams k ) { T _gone → {} F _ → {} }
            ( quic_conn_stream_done . h qc id )
            ^
        } {}
        = k + k 1
    }
}

// Connection error: application close with an HTTP/3 code.
@ __h3_fail * H3ConnImpl h i code → v {
    ? != . h failed 0 { ^ } {}
    = . h failed 1
    : ( Vec u ) e ( vec_new [u] )
    ( quic_conn_close . h qc 1 code e )
}

// Stream error (§8.1): reset our side, stop the peer's.
@ __h3_stream_error * H3ConnImpl h * H3Stream s i code → v {
    ( quic_conn_stream_reset . h qc . s id code )
    ( quic_conn_stream_stop_sending . h qc . s id code )
    = . s done 1
}

// Has our GOAWAY gone out — queued, and QUIC has sent the control
// stream's bytes (sent, not acknowledged: QUIC retransmits)?
@ h3_conn_goaway_out H3Conn h__h → b {
    : *H3ConnImpl h ( __H3Conn_ptr h__h )
    ? | == . h goaway_sent 0 < . h ctl_out 0 { ^ F } {}
    ^ == ( quic_conn_stream_unsent . h qc . h ctl_out ) 0
}

// A draining server's count of connections whose GOAWAY has not gone
// out: what this turn changes it by (+1 the first look, -1 once it is
// out, or `gone`: the connection closed before).
@ h3_conn_drain_note H3Conn h__h b gone → i {
    : *H3ConnImpl h ( __H3Conn_ptr h__h )
    : ~ i d 0
    ? == . h drain_state 0 { = . h drain_state 1 = d 1 } {}
    ? & == . h drain_state 1 | gone ( h3_conn_goaway_out h__h ) { = . h drain_state 2 = d - d 1 } {}
    ^ d
}

@ h3_conn_goaway H3Conn h__h → v {
    : *H3ConnImpl h ( __H3Conn_ptr h__h )
    ? | != . h goaway_sent 0 < . h ctl_out 0 { ^ } {}
    = . h goaway_sent 1
    : ( Vec u ) p ( vec_new [u] )
    // the smallest request stream id we will not process: "all taken in
    // so far" — those whose parser is done with (a handler has them) too
    : ~ i max_id . h req_hi
    : ~ i k 0
    ~ < k ( vec_len [H3StreamBox] . h streams ) {
        : *H3Stream s ( __h3_si h k )
        ? & == . s kind 0 > + . s id 4 max_id { = max_id + . s id 4 } {}
        = k + k 1
    }
    = . h goaway_id max_id
    ( quic_varint_push p max_id )
    : ( Vec u ) f ( vec_new [u] )
    ( h3_push_frame f ( h3_ft_goaway ) p )
    : i _n ( quic_conn_stream_send . h qc . h ctl_out f F )
}

// ── request validation (§4.1.2, §4.3.1) ─────────────────────────

@ __h3_lower_ok s nm → b {
    : i n ( nurl_str_len nm )
    : ~ i k 0
    ~ < k n {
        : i c ( nurl_str_at nm n k )
        ? & >= c 65 <= c 90 { ^ F } {}
        ? | | == c 32 == c 0 > c 126 { ^ F } {}
        = k + k 1
    }
    ^ > n 0
}

@ __h3_eq s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// Does the value hold NUL, CR or LF?
@ __h3_value_bad String v → b {
    : i n ( string_len v )
    : ~ i k 0
    ~ < k n {
        : i c ( string_get v k )
        ? | | == c 0 == c 10 == c 13 { ^ T } {}
        = k + k 1
    }
    ^ F
}

// 0 when the field section is a valid request; else H3_MESSAGE_ERROR.
@ _h3_validate_request ( Vec Header ) hs → i { ^ ( _h3_validate_request_ext hs F ) }

// …and `ext_connect` (our SETTINGS took extended CONNECT, RFC 9220 §3): a
// CONNECT with `:protocol` carries :scheme, :path and :authority as any
// request does (RFC 8441 §4).
@ _h3_validate_request_ext ( Vec Header ) hs b ext_connect → i {
    : ~ i seen_method 0
    : ~ i seen_scheme 0
    : ~ i seen_path 0
    : ~ i seen_authority 0
    : ~ i seen_host 0
    : ~ i seen_protocol 0
    : ~ i regular_seen 0
    : ~ b is_connect F
    : ~ b scheme_needs_authority F
    : i nh ( vec_len [Header] hs )
    : *Header hp ( vec_data [Header] hs )
    : ~ i k 0
    ~ < k nh {
        : Header hh . hp k
        : s nm ( string_data . hh name )
        : s vl ( string_data . hh value )
        ? ! ( __h3_lower_ok nm ) { ^ ( h3_err_message_error ) } {}
        // a value must not hold NUL, CR or LF (RFC 9114 §4.2, RFC 9110
        // §5.5): carried into an HTTP/1.1 head they would end a field and
        // forge another (HTTP/2's check is __h2_value_malformed)
        ? ( __h3_value_bad . hh value ) { ^ ( h3_err_message_error ) } {}
        ? == ( nurl_str_get nm 0 ) 58 {
            ? != regular_seen 0 { ^ ( h3_err_message_error ) } {}
            ? ( __h3_eq nm `:method` ) {
                ? != seen_method 0 { ^ ( h3_err_message_error ) } {}
                = seen_method 1
                ? ( __h3_eq vl `CONNECT` ) { = is_connect T } {}
                ? == ( nurl_str_len vl ) 0 { ^ ( h3_err_message_error ) } {}
            } {
                ? ( __h3_eq nm `:scheme` ) {
                    ? != seen_scheme 0 { ^ ( h3_err_message_error ) } {}
                    = seen_scheme 1
                    ? | ( __h3_eq vl `https` ) ( __h3_eq vl `http` ) { = scheme_needs_authority T } {}
                } {
                    ? ( __h3_eq nm `:path` ) {
                        ? != seen_path 0 { ^ ( h3_err_message_error ) } {}
                        = seen_path 1
                        ? == ( nurl_str_len vl ) 0 { ^ ( h3_err_message_error ) } {}
                    } {
                        ? ( __h3_eq nm `:authority` ) {
                            ? != seen_authority 0 { ^ ( h3_err_message_error ) } {}
                            = seen_authority 1
                        } {
                            ? & ext_connect ( __h3_eq nm `:protocol` ) {
                                ? != seen_protocol 0 { ^ ( h3_err_message_error ) } {}
                                ? == ( nurl_str_len vl ) 0 { ^ ( h3_err_message_error ) } {}
                                = seen_protocol 1
                            } {
                                // :status, :protocol where no extended CONNECT is offered, anything else
                                ^ ( h3_err_message_error )
                            }
                        }
                    }
                }
            }
        } {
            = regular_seen 1
            // connection-specific fields are forbidden (§4.2)
            ? | | | | ( __h3_eq nm `connection` ) ( __h3_eq nm `keep-alive` ) ( __h3_eq nm `proxy-connection` ) ( __h3_eq nm `transfer-encoding` ) ( __h3_eq nm `upgrade` ) { ^ ( h3_err_message_error ) } {}
            ? & ( __h3_eq nm `te` ) ! ( __h3_eq vl `trailers` ) { ^ ( h3_err_message_error ) } {}
            ? ( __h3_eq nm `host` ) { = seen_host 1 } {}
        }
        = k + k 1
    }
    ? & != seen_protocol 0 ! is_connect { ^ ( h3_err_message_error ) } {}
    ? & is_connect == seen_protocol 0 {
        ? | | == seen_authority 0 != seen_scheme 0 != seen_path 0 { ^ ( h3_err_message_error ) } {}
    } {
        ? & != seen_protocol 0 == seen_authority 0 { ^ ( h3_err_message_error ) } {}
        ? | | == seen_method 0 == seen_scheme 0 == seen_path 0 { ^ ( h3_err_message_error ) } {}
        // http / https targets need an authority: :authority or Host (§4.3.1)
        ? & & scheme_needs_authority == seen_authority 0 == seen_host 0 { ^ ( h3_err_message_error ) } {}
    }
    ^ 0
}

// ── request → HttpRequest → handler → response ──────────────────

@ __h3_to_request * H3Stream s → HttpRequest {
    : HttpRequest req ( request_new )
    : i nh ( vec_len [Header] . s headers )
    : *Header hp ( vec_data [Header] . s headers )
    : ~ i k 0
    ~ < k nh {
        : Header hh . hp k
        : s nm ( string_data . hh name )
        : s vl ( string_data . hh value )
        ? ( __h3_eq nm `:method` ) {
            = . req method ( string_from vl )
        } {
            ? ( __h3_eq nm `:path` ) {
                : i pl ( nurl_str_len vl )
                : ~ i qi -1
                : ~ i j 0
                ~ & == qi -1 < j pl {
                    ? == 63 ( nurl_str_at vl pl j ) { = qi j } {}
                    = j + j 1
                }
                ? >= qi 0 {
                    : String p ( string_with_cap qi )
                    ( string_push_bytes p # *u vl qi )
                    = . req path p
                    : String q ( string_with_cap - pl + qi 1 )
                    ( string_push_bytes q # *u + # i vl + qi 1 - pl + qi 1 )
                    = . req query q
                } { = . req path ( string_from vl ) }
            } {
                ? ( __h3_eq nm `:authority` ) {
                    ( vec_push [Header] . req headers ( header_new `Host` vl ) )
                } {
                    ? != 58 ( nurl_str_get nm 0 ) {
                        ( vec_push [Header] . req headers ( header_new nm vl ) )
                    } {}
                }
            }
        }
        = k + k 1
    }
    = . req version ( string_from `HTTP/3` )
    ( vec_extend [u] . req body . s body )
    ^ req
}

@ __h3_status_str i status → String {
    : String s ( string_new )
    ( string_push_int s status )
    ^ s
}

@ __h3_eq_ci s a s b → b {
    : i n ( nurl_str_len a )
    ? != n ( nurl_str_len b ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : ~ i x ( nurl_str_at a n k )
        : ~ i y ( nurl_str_get b k )
        ? & >= x 65 <= x 90 { = x + x 32 } {}
        ? & >= y 65 <= y 90 { = y + y 32 } {}
        ? != x y { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __h3_send_response * H3ConnImpl h * H3Stream s HttpResponse r → v {
    : ( Vec Header ) all ( vec_new [Header] )
    : String st ( __h3_status_str . r status )
    ( vec_push [Header] all ( header_new `:status` ( string_data st ) ) )
    : i nh ( vec_len [Header] . r headers )
    : *Header hp ( vec_data [Header] . r headers )
    : ~ i k 0
    ~ < k nh {
        : Header hh . hp k
        : s nm ( string_data . hh name )
        // hop-by-hop fields do not exist in HTTP/3 (§4.2); names are lower-case
        : b hop | | | | ( __h3_eq_ci nm `connection` ) ( __h3_eq_ci nm `transfer-encoding` ) ( __h3_eq_ci nm `keep-alive` ) ( __h3_eq_ci nm `proxy-connection` ) ( __h3_eq_ci nm `upgrade` )
        ? hop {} {
            : i ln ( nurl_str_len nm )
            : String lower ( string_with_cap ln )
            : ~ i j 0
            ~ < j ln {
                : i c ( nurl_str_at nm ln j )
                ( string_push_char lower ? & >= c 65 <= c 90 + c 32 c )
                = j + j 1
            }
            ( vec_push [Header] all ( header_new ( string_data lower ) ( string_data . hh value ) ) )
        }
        = k + k 1
    }
    : ( Vec u ) block ( qpack_encode_section all )
    : ( Vec u ) wire ( vec_new [u] )
    ( h3_push_frame wire ( h3_ft_headers ) block )
    : i blen ( vec_len [u] . r body )
    ? > blen 0 { ( h3_push_frame wire ( h3_ft_data ) . r body ) } {}
    : i _n ( quic_conn_stream_send . h qc . s id wire T )
}

@ __h3_span * H3ConnImpl h HttpRequest req → TraceSpan {
    ? ( http_served_is_none . h served ) {
        : String peer ( udp_addr_format ( quic_conn_peer . h qc ) )
        = . h served ( http_served T `3` ( string_data peer ) )
    } {}
    ^ ( http_server_span_of . h served req )
}

@ __h3_dispatch * H3ConnImpl h * H3Stream s ( @ HttpResponse HttpRequest ) handler → v {
    : HttpRequest req ( __h3_to_request s )
    : TraceSpan span ? ( trace_on ) ( __h3_span h req ) ( trace_span_none )
    // (A panic in it answers 500, as over HTTP/1.1 and 2: the server and its
    // other connections go on.)
    : ~ ? HttpResponse got @ ?HttpResponse { F }
    ?? ( recover \ → v { = got @ ?HttpResponse { T ( handler req ) } } ) {
        T _ → {}
        F p → {
            ( nurl_eprintln ( nurl_str_cat `[panic] HTTP/3 handler: ` ( string_data . p msg ) ) )
            ( trace_panicked span ( string_data . p msg ) )
        }
    }
    : HttpResponse resp ?? ( mem_replace [? HttpResponse] got @ ?HttpResponse { F } ) {
        T r → r
        F → ( response_text 500 `internal server error\n` )
    }
    ( http_server_span_done span . h served resp )
    ( __h3_send_response h s resp )
    = . s done 1
}

// ── request streams ──────────────────────────────────────────────

// One frame of a request stream; F when the loop must stop (waiting
// for more bytes, or the stream / connection is finished).
@ __h3_request_frame * H3ConnImpl h * H3Stream s b fin H3FrameHead fh → b {

    : i ft . fh ftype
    : i flen . fh length
    : i hl . fh head_len
    // frames that may never appear on a request stream (§7.2)
    ? | | | | == ft ( h3_ft_settings ) == ft ( h3_ft_goaway ) == ft ( h3_ft_max_push_id ) == ft ( h3_ft_cancel_push ) == ft ( h3_ft_push_promise ) { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ F } {}
    ? & == ft ( h3_ft_data ) == . s state 0 { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ F } {}
    ? > flen + ( h3_default_max_field_section ) . h body_max { ( __h3_fail h ( h3_err_excessive_load ) ) ^ F } {}
    : i have - ( __h3_left s ) hl
    ? < have flen {
        ? fin { ( __h3_fail h ( h3_err_frame_error ) ) } {}
        ^ F
    } {}
    : ( Vec u ) payload ( bytes_slice . s buf + . s at hl + . s at + hl flen )
    ( __h3_take s + hl flen )
    ? == ft ( h3_ft_headers ) {
        ? == . s state 2 { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ F } {}
        ? > flen . h max_field_section { ( __h3_fail h ( h3_err_excessive_load ) ) ^ F } {}
        ?? ( qpack_decode_section payload ) {
            T hs → {
                ? == . s state 0 {
                    : i bad ( _h3_validate_request_ext hs . h ext_connect )
                    ? != bad 0 {
                        ( __h3_stream_error h s bad )
                        ^ F
                    } {}
                    = . s headers hs
                    = . s state 1
                } {
                    // trailers: accepted, not surfaced
                    = . s state 2
                }
            }
            F code → { ( __h3_fail h code ) ^ F }
        }
    } {
        ? == ft ( h3_ft_data ) {
            ? == . s state 2 { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ F } {}
            ? > + ( vec_len [u] . s body ) flen . h body_max { ( __h3_stream_error h s ( h3_err_excessive_load ) ) ^ F } {}
            ( bytes_extend_bytes . s body payload )
        } {}
        // reserved / unknown types: skipped (§7.2.8, §9)
    }
    ^ T
}

// Process what has arrived on a request stream. `fin` says the peer
// has finished sending.
@ __h3_request_stream * H3ConnImpl h * H3Stream s b fin ( @ HttpResponse HttpRequest ) handler → v {
    : ~ b more T
    ~ & & more == . s done 0 == . h failed 0 {
        : H3FrameHead fh ( h3_frame_peek . s buf . s at )
        ? < . fh ftype 0 {
            ? & fin > ( __h3_left s ) 0 { ( __h3_fail h ( h3_err_frame_error ) ) } {}
            = more F
        } {
            ? ! ( __h3_request_frame h s fin fh ) { = more F } {}
        }
    }
    ? & & fin == . s done 0 == . h failed 0 {
        ? == ( __h3_left s ) 0 {
            ? >= . s state 1 { ( __h3_dispatch h s handler ) } { ( __h3_stream_error h s ( h3_err_request_incomplete ) ) }
        } {}
    } {}
}

// ── the peer's unidirectional streams ───────────────────────────

@ __h3_control_stream * H3ConnImpl h * H3Stream s b fin → v {
    ~ & == . h failed 0 T {
        : H3FrameHead fh ( h3_frame_peek . s buf . s at )
        ? < . fh ftype 0 { ? fin { ( __h3_fail h ( h3_err_closed_critical_stream ) ) } {} ^ } {}
        : i ft . fh ftype
        : i flen . fh length
        : i hl . fh head_len
        ? & == . h peer_settings 0 != ft ( h3_ft_settings ) { ? ( h3_type_is_reserved ft ) {} { ( __h3_fail h ( h3_err_missing_settings ) ) ^ } } {}
        ? & != . h peer_settings 0 == ft ( h3_ft_settings ) { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ } {}
        ? | | == ft ( h3_ft_data ) == ft ( h3_ft_headers ) == ft ( h3_ft_push_promise ) { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ } {}
        ? > flen 65536 { ( __h3_fail h ( h3_err_excessive_load ) ) ^ } {}
        : i have - ( __h3_left s ) hl
        ? < have flen { ? fin { ( __h3_fail h ( h3_err_closed_critical_stream ) ) } {} ^ } {}
        : ( Vec u ) payload ( bytes_slice . s buf + . s at hl + . s at + hl flen )
        ( __h3_take s + hl flen )
        ? == ft ( h3_ft_settings ) {
            : i bad ( h3_settings_parse payload )
            ? != bad 0 { ( __h3_fail h bad ) ^ } {}
            = . h peer_settings 1
            // the peer's dynamic-table capacity must stay 0 for us
            // (we never insert); any value is fine to receive
            : i mfs ( h3_settings_get payload ( h3_setting_max_field_section_size ) )
            ? > mfs 0 { ? < mfs . h max_field_section { = . h max_field_section mfs } {} } {}
        } {}
        // CANCEL_PUSH, GOAWAY, MAX_PUSH_ID, reserved, unknown: nothing to do
    }
}

@ __h3_qpack_stream * H3ConnImpl h * H3Stream s b fin b encoder → v {
    ~ & == . h failed 0 > ( __h3_left s ) 0 {
        : i r ? encoder ( qpack_encoder_instruction . s buf . s at ) ( qpack_decoder_instruction . s buf . s at )
        ? == r -1 { ? fin { ( __h3_fail h ( h3_err_closed_critical_stream ) ) } {} ^ } {}
        ? == r -2 { ( __h3_fail h ? encoder ( qpack_err_encoder_stream ) ( qpack_err_decoder_stream ) ) ^ } {}
        ( __h3_take s r )
    }
    ? & fin == . h failed 0 { ( __h3_fail h ( h3_err_closed_critical_stream ) ) } {}
}

// Classify a unidirectional stream by its first varint (§6.2).
@ __h3_classify * H3ConnImpl h * H3Stream s → v {
    : i t ( quic_varint_read . s buf . s at )
    ? < t 0 { ^ } {}
    : i tl ( quic_varint_len_at . s buf . s at )
    ( __h3_take s tl )
    ? == t ( h3_st_control ) {
        ? >= . h peer_control 0 { ( __h3_fail h ( h3_err_stream_creation ) ) ^ } {}
        = . h peer_control . s id
        = . s kind ( h3_kind_control )
        ^
    } {}
    ? == t ( h3_st_qpack_encoder ) {
        ? >= . h peer_qenc 0 { ( __h3_fail h ( h3_err_stream_creation ) ) ^ } {}
        = . h peer_qenc . s id
        = . s kind ( h3_kind_qpack_encoder )
        ^
    } {}
    ? == t ( h3_st_qpack_decoder ) {
        ? >= . h peer_qdec 0 { ( __h3_fail h ( h3_err_stream_creation ) ) ^ } {}
        = . h peer_qdec . s id
        = . s kind ( h3_kind_qpack_decoder )
        ^
    } {}
    ? == t ( h3_st_push ) { ( __h3_fail h ( h3_err_stream_creation ) ) ^ } {}
    // unknown type: stop reading it (§6.2.3). Release whatever was
    // buffered while its type was still unknown — from here on its bytes
    // are drained and discarded, never accumulated.
    = . s kind ( h3_kind_ignored )
    ( vec_clear [u] . s buf )
    = . s at 0
    ( quic_conn_stream_stop_sending . h qc . s id ( h3_err_stream_creation ) )
}

// ── the entry point ──────────────────────────────────────────────

@ __h3_on_stream H3Conn hc * H3ConnImpl h i id ( @ HttpResponse HttpRequest ) handler → v {
    : QuicConn qc . h qc
    : ~ * H3Stream s ( __h3_stream_get h id )
    : b uni != & id 2 0
    ? == # i s 0 {
        ? & ( _qc_stream_is_server id ) T { ^ } {}
        // A stream whose parser is done with (an answer that went before
        // its upload ended, and asked the peer to stop it): what still
        // comes is read and dropped until QUIC lets the stream go, never
        // parsed as a new request. (Retired, as QUIC knows it: a lower id
        // arriving after a higher one is a new request still.)
        ? ( quic_conn_stream_released qc id ) {
            ~ > ( vec_len [u] ( quic_conn_stream_recv qc id 65536 ) ) 0 {}
            ^
        } {}
        ? ! uni {
            // a request past our GOAWAY is refused, never run (§5.2)
            ? & != . h goaway_sent 0 >= id . h goaway_id {
                ( quic_conn_stream_reset qc id ( h3_err_request_rejected ) )
                ( quic_conn_stream_stop_sending qc id ( h3_err_request_rejected ) )
                ( quic_conn_stream_done qc id )
                ^
            } {}
            ? >= id . h req_hi { = . h req_hi + id 4 } {}
        } {}
        : H3StreamBox nb ( __h3_stream_new id ? uni ( h3_kind_unknown ) ( h3_kind_request ) )
        = s ( shared_ptr [H3Stream] . nb ctl )
        ? & ! uni != . h smode 0 { = . s hstart ( monotonic_ms ) } {}
        ( vec_push [H3StreamBox] . h streams nb )
    } {}
    ? != . s done 0 { ^ } {}
    // a reset request stream is simply gone
    ? >= ( quic_conn_stream_reset_err qc id ) 0 {
        ? | == . s kind ( h3_kind_control ) | == . s kind ( h3_kind_qpack_encoder ) == . s kind ( h3_kind_qpack_decoder ) { ( __h3_fail h ( h3_err_closed_critical_stream ) ) ^ } {}
        ( __h3_stream_drop h id )
        ^
    } {}
    // the peer asked us to stop: nothing more to do on this request
    ? >= ( quic_conn_stream_stop_err qc id ) 0 { = . s done 1 ( __h3_stream_drop h id ) ^ } {}
    // pull everything available — a request stream in streaming mode only
    // as far as its box has room: the rest stays in QUIC, whose window
    // then holds the peer back (h3_conn_pump reads on)
    : b bounded & != . h smode 0 == . s kind ( h3_kind_request )
    : ~ b more T
    // (between frames, a head or trailers may be larger than the body's
    // room: up to their limit; inside a DATA payload, the box's room)
    : ~ i budget + . h cap 16384
    ? & == . s drem 0 < budget + . h max_field_section 16 { = budget + . h max_field_section 16 } {}
    ~ more {
        ? & bounded >= ( __h3_left s ) budget {
            ( __h3s_pend h id )
            break
        } {}
        : ( Vec u ) d ( quic_conn_stream_recv qc id 65536 )
        ? == ( vec_len [u] d ) 0 { = more F } {
            // An ignored unidirectional stream (unknown type, STOP_SENDING
            // already sent) must not buffer: a peer that ignores our
            // STOP_SENDING could otherwise grow . s buf without bound. Drain
            // and discard its bytes instead of accumulating them.
            ? == . s kind ( h3_kind_ignored ) {} {
                ( __h3_more s d )
            }
        }
    }
    : b fin ( quic_conn_stream_fin qc id )
    ? == . s kind ( h3_kind_unknown ) { ( __h3_classify h s ) } {}
    ? == . h failed 0 {
        ? == . s kind ( h3_kind_request ) {
            ? != . h smode 0 { ( __h3s_request hc h s fin ) } { ( __h3_request_stream h s fin handler ) }
        } {}
        ? == . s kind ( h3_kind_control ) { ( __h3_control_stream h s fin ) } {}
        ? == . s kind ( h3_kind_qpack_encoder ) { ( __h3_qpack_stream h s fin T ) } {}
        ? == . s kind ( h3_kind_qpack_decoder ) { ( __h3_qpack_stream h s fin F ) } {}
    } {}
    // Decide terminal state while the stream is alive, then release it once.
    ? | & == . s kind ( h3_kind_request ) != . s done 0
    & == . s kind ( h3_kind_ignored ) fin { ( __h3_stream_drop h id ) } {}
}

// ── streaming mode ───────────────────────────────────────────────
//
// A request stream's HEADERS start its handler on a fiber with a
// ServerStream (stdlib/ext/server_stream.nu). Its DATA goes into that
// box as the handler takes it, and its FIN ends the box's body. What the
// handler answers, h3_conn_pump frames back: HEADERS, DATA, trailers and
// FIN, or a reset. The QUIC stream's send queue is kept under `cap`
// unsent bytes, so the handler waits for the peer's credit the way an
// HTTP/2 stream's does.

@ __h3s_pend * H3ConnImpl h i id → v {
    : i n ( vec_len [i] . h pend )
    : ~ i k 0
    ~ < k n { ? == ( vec_at [i] . h pend k ) id { ^ } {} = k + k 1 }
    ( vec_push [i] . h pend id )
}

@ __h3s_find * H3ConnImpl h i id → i {
    : i n ( vec_len [ServerStream] . h active )
    : ~ i k 0
    ~ < k n {
        ? == . ( _ss_ptr ( vec_at [ServerStream] . h active k ) ) sid id { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Frames of a request stream in streaming mode, as far as they are here
// and the box has room.
@ __h3s_request H3Conn hc * H3ConnImpl h * H3Stream s b fin → v {
    : ~ i at ( __h3s_find h . s id )
    ~ & == . s done 0 == . h failed 0 {
        // the payload of a DATA frame goes into the box as it comes, as
        // far as the box has room (a frame may be larger than the box)
        ? > . s drem 0 {
            ? < at 0 { ^ } {}
            : i avail ( __h3_left s )
            ? == avail 0 { break } {}
            : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] . h active at ) )
            ( mutex_lock . k m )
            : i room - . h cap ( vec_len [u] . k rx )
            : ~ i take ? < avail . s drem avail . s drem
            ? > take room { = take room } {}
            ? <= take 0 {
                ( mutex_unlock . k m )
                ( __h3s_pend h . s id )
                ^
            } {}
            ( bytes_extend_slice . k rx ( slice_window [u] ( slice_from_vec [u] . s buf ) . s at take ) )
            ( waker_wake . k w )
            ( mutex_unlock . k m )
            ( __h3_take s take )
            = . s drem - . s drem take
            continue
        } {}
        // an unknown frame's payload is skipped as it comes, never held
        ? > . s srem 0 {
            : i avail ( __h3_left s )
            ? == avail 0 { break } {}
            : i take ? < avail . s srem avail . s srem
            ( __h3_take s take )
            = . s srem - . s srem take
            continue
        } {}
        : H3FrameHead fh ( h3_frame_peek . s buf . s at )
        ? < . fh ftype 0 {
            ? & fin > ( __h3_left s ) 0 { ( __h3_fail h ( h3_err_frame_error ) ) } {}
            break
        } {}
        : i ft . fh ftype
        : i flen . fh length
        : i hl . fh head_len
        ? | | | | == ft ( h3_ft_settings ) == ft ( h3_ft_goaway ) == ft ( h3_ft_max_push_id ) == ft ( h3_ft_cancel_push ) == ft ( h3_ft_push_promise ) { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ } {}
        ? & == ft ( h3_ft_data ) == . s state 0 { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ } {}
        ? == ft ( h3_ft_data ) {
            ? == . s state 2 { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ } {}
            // its header now, its payload as it comes (above)
            ? < ( __h3_left s ) hl { break } {}
            : i total + . s body_seen flen
            // (a tunnel's bytes are no body: flow control bounds them)
            ? & & > . h body_max 0 > total . h body_max ! ( __h3s_tunnel h at ) { ( __h3s_reject h s at ( h3_err_excessive_load ) ) ^ } {}
            // more body than its content-length said: malformed (§4.1.2)
            ? & >= . s clen 0 > total . s clen { ( __h3s_reject h s at ( h3_err_message_error ) ) ^ } {}
            = . s body_seen total
            ( __h3_take s hl )
            = . s drem flen
            continue
        } {}
        ? != ft ( h3_ft_headers ) {
            // reserved / unknown types: skipped (§7.2.8, §9), whatever
            // their length
            ? < ( __h3_left s ) hl { break } {}
            ( __h3_take s hl )
            = . s srem flen
            continue
        } {}
        // a head (or trailers) is taken whole, so one over the limit is
        // refused before it is waited for: the read budget holds the limit
        ? > flen . h max_field_section { ( __h3_fail h ( h3_err_excessive_load ) ) ^ } {}
        ? < - ( __h3_left s ) hl flen {
            ? fin { ( __h3_fail h ( h3_err_frame_error ) ) } {}
            break
        } {}
        : ( Vec u ) payload ( bytes_slice . s buf + . s at hl + . s at + hl flen )
        ( __h3_take s + hl flen )
        ? == ft ( h3_ft_headers ) {
            ? == . s state 2 { ( __h3_fail h ( h3_err_frame_unexpected ) ) ^ } {}
            ? > flen . h max_field_section { ( __h3_fail h ( h3_err_excessive_load ) ) ^ } {}
            ?? ( qpack_decode_section payload ) {
                T hs → {
                    ? == . s state 0 {
                        : i bad ( _h3_validate_request_ext hs . h ext_connect )
                        ? != bad 0 {
                            ( __h3_stream_error h s bad )
                            ^
                        } {}
                        : i cl ( __h3_declared_length hs )
                        ? < cl -1 {
                            ( __h3_stream_error h s ( h3_err_message_error ) )
                            ^
                        } {}
                        = . s clen cl
                        = . s state 1
                        // a request that ends with its head has no body,
                        // known before its handler asks (sstream_has_body)
                        : b whole & & fin == ( __h3_left s ) 0 < cl 1
                        : ServerStream st ( _ss_new ( SsQueue_share . h q ) . s id hs whole . h cap ( udp_addr_format ( quic_conn_peer . h qc ) ) )
                        ( vec_push [ServerStream] . h active ( ServerStream_share st ) )
                        = at - ( vec_len [ServerStream] . h active ) 1
                        // (the fiber takes the handler, not the connection:
                        // only the loop touches that)
                        : SsHandler hd2 ( SsHandler_share . h hd )
                        ( spawn_owned \ → v { ( ssh_run hd2 st ( h3_err_internal ) ) } )
                    } {
                        // trailers: accepted, not surfaced
                        = . s state 2
                    }
                }
                F code → { ( __h3_fail h code ) ^ }
            }
        } {}
    }
    // the whole request has arrived
    ? & fin & | > . s drem 0 > . s srem 0 == ( __h3_left s ) 0 { ( __h3_fail h ( h3_err_frame_error ) ) ^ } {}
    // less body than its content-length said: malformed (§4.1.2)
    ? & & & & fin == ( __h3_left s ) 0 == . s drem 0 == . s done 0 & >= . s clen 0 != . s body_seen . s clen {
        ( __h3s_reject h s at ( h3_err_message_error ) )
        ^
    } {}
    ? & & & & fin == ( __h3_left s ) 0 == . s drem 0 == . s done 0 >= at 0 {
        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] . h active at ) )
        ( mutex_lock . k m )
        = . k rx_end T
        ( waker_wake . k w )
        ( mutex_unlock . k m )
        // the box has the stream now: the H3Stream is done with
        = . s done 1
    } {}
    ? & fin < . s state 1 { ( __h3_stream_error h s ( h3_err_request_incomplete ) ) } {}
}

// A request the server will not take further (a limit, a malformed
// body): the stream is reset both ways, and its handler, if it has one,
// hears so (sstream_read fails) — the connection carries on.
// Is the active stream at `at` (-1: none) an extended CONNECT's tunnel?
@ __h3s_tunnel * H3ConnImpl h i at → b {
    ? < at 0 { ^ F } {}
    ^ ( sstream_is_tunnel ( vec_at [ServerStream] . h active at ) )
}

@ __h3s_reject * H3ConnImpl h * H3Stream s i at i code → v {
    ( __h3_stream_error h s code )
    ? >= at 0 {
        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] . h active at ) )
        ( mutex_lock . k m )
        = . k ended T
        ( _ss_set_gone k 4 )
        ( mutex_unlock . k m )
    } {}
}

// A request's content-length: -1 none, -2 malformed (not digits, or two
// that differ).
@ __h3_declared_length ( Vec Header ) hs → i {
    : ~ i declared -1
    : i nh ( vec_len [Header] hs )
    : *Header hp ( vec_data [Header] hs )
    : ~ i k 0
    ~ < k nh {
        : Header hh . hp k
        ? ( __h3_eq ( string_data . hh name ) `content-length` ) {
            : s vl ( string_data . hh value )
            : i n ( nurl_str_len vl )
            ? == n 0 { ^ -2 } {}
            : ~ i acc 0
            : ~ i j 0
            ~ < j n {
                : i c & ( nurl_str_at vl n j ) 255
                ? | < c 48 > c 57 { ^ -2 } {}
                ? > acc / - 9223372036854775807 - c 48 10 { ^ -2 } {}
                = acc + * acc 10 - c 48
                = j + j 1
            }
            ? & >= declared 0 != declared acc { ^ -2 } {}
            = declared acc
        } {}
        = k + k 1
    }
    ^ declared
}

// Queue one frame, whole or not at all: F when the stream's send queue
// has no room for all of it now (QUIC takes a part, and no FIN with a
// part), so the caller keeps it for a later turn.
@ __h3s_send * H3ConnImpl h i id i ftype ( Slice u ) payload b fin → b {
    : ( Vec u ) wire ( vec_with_cap [u] + ( slice_len [u] payload ) 16 )
    ( quic_varint_push wire ftype )
    ( quic_varint_push wire ( slice_len [u] payload ) )
    ( bytes_extend_slice wire payload )
    ? > ( vec_len [u] wire ) ( quic_conn_stream_room . h qc id ) { ^ F } {}
    ^ == ( quic_conn_stream_send . h qc id wire fin ) ( vec_len [u] wire )
}

// Lock held: frame what box `k` queued, as far as the stream's send queue
// has room under `cap` (and QUIC's own bound). A frame goes whole or
// waits for a later turn; the stream is over for its handler once QUIC
// has sent its last byte and FIN, not when they were queued.
@ __h3s_pump_one * H3ConnImpl h * SsImpl k → v {
    : QuicConn qc . h qc
    : i id . k sid
    ? != . k gone 0 { ^ } {}
    : b peer_reset >= ( quic_conn_stream_reset_err qc id ) 0
    : b peer_stop >= ( quic_conn_stream_stop_err qc id ) 0
    // The peer gave up on the answer (STOP_SENDING), or on its request
    // before the answer was whole (a reset): an answer not finished is
    // abandoned, and its sending side reset so the stream can close. A
    // reset of the upload after the answer is complete (what our
    // STOP_SENDING asks for, RFC 9114 §4.1) ends nothing: the answer is
    // still sent, and counted until it is.
    ? | peer_stop & peer_reset ! . k ended {
        ? ! . k ended { ( quic_conn_stream_reset qc id ( h3_err_request_cancelled ) ) } {}
        = . k ended T
        ( _ss_set_gone k 1 )
        ^
    } {}
    ? >= . k reset_out 0 {
        ( quic_conn_stream_reset qc id . k reset_out )
        ( quic_conn_stream_stop_sending qc id . k reset_out )
        = . k ended T
        // (reset by us: over, and no answer went)
        ( _ss_set_gone k 4 )
        ^
    } {}
    : b was_ended . k ended
    // an informational head (100 Continue) goes before the answer
    ? & . k interim_set ! . k head_sent {
        : ( Vec u ) iblock ( qpack_encode_section . k interim )
        ? ! ( __h3s_send h id ( h3_ft_headers ) ( slice_from_vec [u] iblock ) F ) { ^ } {}
        = . k interim_set F
        ( vec_clear [Header] . k interim )
    } {}
    ? ! . k head_set { ^ } {}
    ? ! . k head_sent {
        : b end_now & & . k tx_end == ( vec_len [u] . k tx ) . k tx_off ! . k trl_set
        : ( Vec u ) block ( qpack_encode_section . k head )
        ? ! ( __h3s_send h id ( h3_ft_headers ) ( slice_from_vec [u] block ) end_now ) { ^ } {}
        ( vec_clear [Header] . k head )
        = . k head_sent T
        ? end_now { = . k ended T } {}
    } {}
    : ~ b woke F
    ? ! . k ended {
        : i unsent ( quic_conn_stream_unsent qc id )
        : ~ i room - . k cap unsent
        // (QUIC's own bound, a frame header's bytes below it)
        : i qroom - ( quic_conn_stream_room qc id ) 16
        ? < qroom room { = room qroom } {}
        : i have - ( vec_len [u] . k tx ) . k tx_off
        : i take ? > have room room have
        ? > take 0 {
            : b last & & . k tx_end == take have ! . k trl_set
            ? ( __h3s_send h id ( h3_ft_data ) ( slice_window [u] ( slice_from_vec [u] . k tx ) . k tx_off take ) last ) {
                = . k tx_off + . k tx_off take
                ? last { = . k ended T } {}
                ? == . k tx_off ( vec_len [u] . k tx ) {
                    ( vec_clear [u] . k tx )
                    = . k tx_off 0
                } {
                    ( bytes_drop_front . k tx . k tx_off )
                    = . k tx_off 0
                }
                = woke T
            } {}
        } {}
        ? & & ! . k ended . k tx_end == ( vec_len [u] . k tx ) . k tx_off {
            ? . k trl_set {
                : ( Vec u ) block ( qpack_encode_section . k trl )
                ? ( __h3s_send h id ( h3_ft_headers ) ( slice_from_vec [u] block ) T ) {
                    ( vec_clear [Header] . k trl )
                    = . k ended T
                } {}
            } {
                : ( Vec u ) none ( vec_new [u] )
                ? >= ( quic_conn_stream_send qc id none T ) 0 { = . k ended T } {}
            }
        } {}
    } {}
    ? . k ended {
        // the answer is complete; a request body still coming is not
        // wanted (RFC 9114 §4.1) — said once
        ? & ! was_ended ! . k rx_end { ( quic_conn_stream_stop_sending qc id ( h3_err_no_error ) ) } {}
        // over once QUIC has sent it (the listener's next turn after the
        // packets that carry it; ACKs bring that turn)
        ? ( quic_conn_stream_sent_all qc id ) { ( _ss_set_gone k 3 ) } {}
        ^
    } {}
    ? woke { ( waker_wake . k w ) } {}
}

// Move every stream's work into the connection: what the handlers
// queued, the bodies whose boxes made room. The QUIC listener sends what
// this queued once its event returns (quic_server_post, event 4).
@ h3_conn_pump H3Conn h__h → v {
    : *H3ConnImpl h ( __H3Conn_ptr h__h )
    ? == . h smode 0 { ^ } {}
    : ( Vec ServerStream ) asked ( ssq_take . h q )
    : i na ( vec_len [ServerStream] asked )
    : ~ i j 0
    ~ < j na {
        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] asked j ) )
        ( mutex_lock . k m )
        = . k queued F
        ( mutex_unlock . k m )
        = j + j 1
    }
    // bodies that waited for room (a parser done with since is not
    // brought back)
    : ( Vec i ) pend ( mem_replace [( Vec i )] . h pend ( vec_new [i] ) )
    : ~ i p 0
    ~ < p ( vec_len [i] pend ) {
        : i pid ( vec_at [i] pend p )
        ? != 0 # i ( __h3_stream_get h pid ) {
            ( __h3_on_stream h__h h pid \ HttpRequest r → HttpResponse { ^ ( response_new 500 ) } )
        } {}
        = p + p 1
    }
    // request heads that did not come whole in time
    ? > . h header_ms 0 { ( __h3s_head_deadlines h ) } {}
    // every open stream once: what it queued, and what credit freed
    : ~ i r 0
    ~ < r ( vec_len [ServerStream] . h active ) {
        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] . h active r ) )
        ( mutex_lock . k m )
        ( __h3s_pump_one h k )
        : b over != . k gone 0
        : i sid . k sid
        ( mutex_unlock . k m )
        ? over {
            : ?ServerStream _g ( vec_remove [ServerStream] . h active r )
            ( __h3_stream_drop h sid )
        } { = r + r 1 }
    }
}

// Request streams whose head is overdue are refused; the earliest
// deadline still ahead becomes the connection's timer (a turn then).
@ __h3s_head_deadlines * H3ConnImpl h → v {
    : i now ( monotonic_ms )
    : ( Vec i ) late ( vec_new [i] )
    : ~ i next 0
    : ~ i k 0
    ~ < k ( vec_len [H3StreamBox] . h streams ) {
        : *H3Stream s ( __h3_si h k )
        ? & & & == . s kind ( h3_kind_request ) == . s state 0 == . s done 0 > . s hstart 0 {
            : i due + . s hstart . h header_ms
            ? <= due now { ( vec_push [i] late . s id ) } {
                ? | == next 0 < due next { = next due } {}
            }
        } {}
        = k + k 1
    }
    : ~ i j 0
    ~ < j ( vec_len [i] late ) {
        : i id ( vec_at [i] late j )
        : *H3Stream s ( __h3_stream_get h id )
        ? != 0 # i s {
            ( __h3_stream_error h s ( h3_err_request_incomplete ) )
            ( __h3_stream_drop h id )
        } {}
        = j + j 1
    }
    // (the listener's clock is ms since the same origin as monotonic_ms)
    ( quic_conn_set_app_deadline . h qc next )
}

// Request heads must be whole within `ms` of their first byte (0: no
// bound), as an HTTP/1.1 head must be.
@ h3_conn_set_header_ms H3Conn h__h i ms → v {
    : *H3ConnImpl h ( __H3Conn_ptr h__h )
    = . h header_ms ms
}

// The connection is gone: every handler hears so.
@ h3_conn_close_streams H3Conn h__h → v {
    : *H3ConnImpl h ( __H3Conn_ptr h__h )
    : i n ( vec_len [ServerStream] . h active )
    : ~ i k 0
    ~ < k n {
        : *SsImpl x ( _ss_ptr ( vec_at [ServerStream] . h active k ) )
        ( mutex_lock . x m )
        ( _ss_set_gone x 2 )
        ( mutex_unlock . x m )
        = k + k 1
    }
    ( vec_clear [ServerStream] . h active )
    ? != . h smode 0 { ( ssq_clear . h q ) } {}
}

// h3_conn_new in streaming mode: the handler `hd` runs on a fiber of its
// own per request; `q` is the list its streams post themselves on (the
// listener's poke: quic_server_post).
// `ext_connect`: our SETTINGS take extended CONNECT (RFC 9220), and such
// a request reaches `hd` as a stream whose DATA is the tunnel.
@ h3_conn_new_streams QuicConn qc i body_max sink SsHandler hd sink SsQueue q i cap b ext_connect → H3Conn {
    : H3Conn hc ( __h3_conn_new qc body_max ext_connect )
    : *H3ConnImpl h ( __H3Conn_ptr hc )
    = . h smode 1
    = . h hd hd
    = . h q q
    = . h cap ? > cap 0 cap 65536
    ^ hc
}

@ h3_conn_on_readable_streams H3Conn h__h → v {
    ( h3_conn_on_readable h__h \ HttpRequest r → HttpResponse { ^ ( response_new 500 ) } )
    ( h3_conn_pump h__h )
}

@ h3_conn_on_readable H3Conn h__h ( @ HttpResponse HttpRequest ) handler → v {
    : *H3ConnImpl h ( __H3Conn_ptr h__h )
    : ( Vec i ) ids ( quic_conn_take_readable . h qc )
    : ~ i k 0
    ~ & < k ( vec_len [i] ids ) == . h failed 0 {
        ( __h3_on_stream h__h h ( __h3_ri ids k ) handler )
        = k + k 1
    }
}
