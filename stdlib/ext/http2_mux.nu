// stdlib/ext/http2_mux.nu — an HTTP/2 server connection whose streams
// run on fibers of their own.
//
// stdlib/ext/http2_conn.nu's own loop (h2_conn_serve) answers a stream
// with a handler that returns a whole HttpResponse, one stream at a
// time. A proxy, or any handler that waits on something else (an
// upstream, a database), would hold every other stream of the
// connection while it waits. Here the connection's loop owns the
// H2Connection and does only protocol work. Each request stream gets a
// fiber that reads the request body and writes the response as it goes,
// through an ServerStream:
//
//   ( h2mux_serve tcp carry o on_stream draining ) → !v H2ConnErr
//   ( h2mux_new on_stream ) → H2Mux · ( h2mux_waker mux ) → Waker
//   ( h2mux_run mux conn o draining ) → !v H2ConnErr
//       the same in steps: the loop's Waker is known before it runs
//       Serve the connection on the calling fiber until the peer goes
//       away, a connection error, `o.idle_ms` with no stream open, or a
//       drain (draining → T: GOAWAY, the streams under way finish).
//       `carry`: bytes already read (the preface onwards; empty for a
//       TLS connection that chose h2 by ALPN). `on_stream st` runs on a
//       fiber of its own per request stream. When it returns, the stream
//       must be ended (sstream_end), or it is reset (INTERNAL_ERROR).
//
//   On a stream the handler reads and writes through the ServerStream
//   (stdlib/ext/server_stream.nu: sstream_take_request, sstream_read,
//   sstream_respond, sstream_write, sstream_end, sstream_trailers,
//   sstream_reset), the same box an HTTP/3 stream is.
//
// Flow control: a stream's receive window is given back as its handler
// reads (h2_stream_release), so a slow reader holds at most one window
// of the peer's data. A response's bytes leave as the peer's credit
// allows, and a writer waits once `o.stream_buffer` bytes are queued and
// unsent, so the memory a stream holds is bounded both ways.
//
// Threads: the loop and each stream's fiber meet only in the stream's
// state, under its mutex. A stream that has work for the loop puts
// itself on the connection's list and wakes it (std/waker.nu), so the
// loop waits on the socket and its streams at once.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/waker.nu`
$ `stdlib/ext/server_stream.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_frame.nu`
$ `stdlib/ext/http2_conn.nu`

: H2MuxOpts {
    i body_max  // cap on one request's body (0: none)
    i idle_ms  // a connection with no stream open closes after this
    i stream_buffer  // response bytes a stream queues before its writer waits
    i header_ms  // a header block (HEADERS and its CONTINUATIONs) must be whole within this (0: no bound)
    // extended CONNECT offered (RFC 8441): a request `:method CONNECT`
    // with `:protocol` (a WebSocket) reaches the handler, which opens the
    // tunnel by answering 2xx — the stream's DATA is the tunnel's from then
    b ext_connect
}

@ h2mux_opts_default → H2MuxOpts { ^ @ H2MuxOpts { 0 60000 65536 30000 F } }

// ── the connection's shared state ──────────────────────────────────

: H2MuxImpl {
    SsQueue q  // the streams with work, and the loop's Waker
    // the handler: every stream's fiber holds a share of this block and
    // calls it from there, so it lives as long as the last of them
    ( @ v ServerStream ) on_stream
}

: H2Mux { ( Shared H2MuxImpl ) ctl }

// SAFETY: neither field changes: `q` is an SsQueue, itself Sync, and `on_stream`
// is run by many fibers at once, for which the compiler asks that what it
// captured be Sync (h2mux_new). Not derived: both lie behind an address.
% Sync H2Mux {}

@ H2Mux_share H2Mux x → H2Mux { ^ @ H2Mux { ( shared_clone [H2MuxImpl] . x ctl ) } }

@ H2Mux_drop sink H2Mux x → v {}

@ __h2mx_ptr H2Mux x → *H2MuxImpl { ^ ( shared_ptr [H2MuxImpl] . x ctl ) }

@ __h2ms_run H2Mux mux ServerStream st → v {
    : *H2MuxImpl x ( __h2mx_ptr mux )
    : ( @ v ServerStream ) f . x on_stream
    ( f st )
    ( _ss_finish st ( h2_err_internal_error ) )
}

// ── the loop ───────────────────────────────────────────────────────

// Lock held: move what stream `k` has queued into the connection, as
// far as credit and the writer allow. F: a connection error. A writer
// with no room takes nothing: the stream stays waiting (__h2mx_stuck),
// and a flush that makes room brings the loop back to it.
@ __h2mx_pump inout H2Connection c * SsImpl k → b {
    : i sid . k sid
    ? != . k gone 0 { ^ T } {}
    ? >= . k reset_out 0 {
        : !v H2ConnErr r ( h2_stream_reset c sid . k reset_out )
        = . k ended T
        // (reset by us: over, and no answer went)
        ( _ss_set_gone k 4 )
        // a stream the connection has closed already needs no frame
        ^ ?? r { T _ → T F e → ?? e { H2ConnProtocol → T _ → F } }
    } {}
    // window for what the handler read
    ? > . k rx_taken 0 {
        : !v H2ConnErr rr ( h2_stream_release c sid . k rx_taken )
        ?? rr { T _ → { = . k rx_taken 0 } F _ → { ^ F } }
    } {}
    // an informational head (100 Continue) goes before the answer
    ? & . k interim_set ! . k head_sent {
        : !v H2ConnErr ir ( h2_stream_informational c sid . k interim )
        ?? ir {
            T _ → {}
            F e → {
                ?? e {
                    H2ConnWouldBlock → { ^ T }
                    H2ConnProtocol → {}
                    _ → { ^ F }
                }
            }
        }
        = . k interim_set F
        ( vec_clear [Header] . k interim )
    } {}
    ? ! . k head_set { ^ T } {}
    : ~ b woke F
    ? ! . k head_sent {
        : b end_now & & . k tx_end == ( vec_len [u] . k tx ) . k tx_off ! . k trl_set
        : !v H2ConnErr hr ( h2_stream_headers c sid . k head end_now )
        ?? hr {
            T _ → {}
            F e → {
                ?? e {
                    H2ConnWouldBlock → { ^ T }
                    // a head the protocol refuses (a malformed field): the
                    // stream is reset, the connection carries on
                    H2ConnProtocol → {
                        = . k reset_out ( h2_err_internal_error )
                        ^ ( __h2mx_pump c k )
                    }
                    _ → { ^ F }
                }
            }
        }
        ( vec_clear [Header] . k head )
        = . k head_sent T
        ? end_now { = . k ended T } {}
    } {}
    ? ! . k ended {
        : b fin & . k tx_end ! . k trl_set
        : ~ b more T
        ~ & more < . k tx_off ( vec_len [u] . k tx ) {
            : !i H2ConnErr dr ( h2_stream_data_at c sid . k tx . k tx_off fin )
            ?? dr {
                T n → {
                    ? <= n 0 { = more F } {
                        = . k tx_off + . k tx_off n
                        ? & fin == . k tx_off ( vec_len [u] . k tx ) { = . k ended T } {}
                    }
                }
                F _ → { ^ F }
            }
        }
        ? == . k tx_off ( vec_len [u] . k tx ) {
            ? > . k tx_off 0 {
                ( vec_clear [u] . k tx )
                = . k tx_off 0
                = woke T
            } {}
            ? & . k tx_end ! . k ended {
                ? . k trl_set {
                    : !v H2ConnErr tr ( h2_stream_trailers c sid . k trl )
                    ?? tr {
                        T _ → {
                            ( vec_clear [Header] . k trl )
                            = . k ended T
                        }
                        F e → {
                            ?? e {
                                H2ConnWouldBlock → {}
                                // trailers the protocol refuses: this
                                // stream is reset, not the connection
                                H2ConnProtocol → {
                                    = . k reset_out ( h2_err_internal_error )
                                    ^ ( __h2mx_pump c k )
                                }
                                _ → { ^ F }
                            }
                        }
                    }
                } {
                    ?? ( h2_stream_end c sid ) { T q → { ? q { = . k ended T } {} } F _ → { ^ F } }
                }
            } {}
        } {
            // half or more sent: the writer gets its room back
            ? >= * . k tx_off 2 ( vec_len [u] . k tx ) {
                ( bytes_drop_front . k tx . k tx_off )
                = . k tx_off 0
                = woke T
            } {}
        }
    } {}
    ? . k ended {
        ? < . k end_pos 0 {
            // The answer is complete. A request body still coming is not
            // wanted any more: RST_STREAM NO_ERROR (RFC 9113 §8.1).
            ? ! . k rx_end {
                : !v H2ConnErr nr ( h2_stream_reset c sid ( h2_err_no_error ) )
                ?? nr { T _ → {} F e → { ?? e { H2ConnProtocol → {} _ → { ^ F } } } }
            } {}
            = . k end_pos ( h2_frame_writer_mark . c writer )
        } {}
        // over once its last byte has left, not when it was queued: a
        // stop that waits for it (sstream_count_until_done) or a handler
        // in sstream_flush sees the answer sent
        ? >= ( h2_frame_writer_written . c writer ) . k end_pos {
            ( _ss_set_gone k 3 )
        } {
            // (a flush that writes some brings the loop back)
            ( h2_frame_writer_starve . c writer )
        }
        ^ T
    } {}
    ? woke { ( waker_wake . k w ) } {}
    ^ T
}

// Lock held: does stream `k` need the loop again without its handler
// asking — a head, bytes, an end or trailers the writer had no room or
// credit for, or an answer queued and not yet written?
@ __h2mx_stuck * SsImpl k → b {
    ? != . k gone 0 { ^ F } {}
    ? . k ended { ^ T } {}
    ? | . k interim_set . k head_set {
        // (a 1xx not yet sent waits on its own, a 100 Continue before
        // any answer)
        ? ! . k head_sent { ^ T } {}
        ^ | < . k tx_off ( vec_len [u] . k tx ) . k tx_end
    } {}
    ^ F
}

// The stream with `sid` among `active`, -1 when none.
@ __h2mx_find ( Vec ServerStream ) active i sid → i {
    : i n ( vec_len [ServerStream] active )
    : ~ i j 0
    ~ < j n {
        ? == . ( _ss_ptr ( vec_at [ServerStream] active j ) ) sid sid { ^ j } {}
        = j + j 1
    }
    ^ -1
}

// Pump every stream that asked (the list) or waits for credit (`blocked`
// streams stay listed in `waiting`), then drop the finished ones. F: a
// connection error.
@ __h2mx_pump_all inout H2Connection c H2Mux mux ( Vec ServerStream ) active ( Vec i ) waiting → b {
    : ( Vec ServerStream ) asked ( ssq_take . ( __h2mx_ptr mux ) q )
    : i na ( vec_len [ServerStream] asked )
    : ~ i j 0
    ~ < j na {
        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] asked j ) )
        ( mutex_lock . k m )
        = . k queued F
        : b ok ( __h2mx_pump c k )
        // (listed once: a stream that waits already is looked at below)
        ? & & ok ( __h2mx_stuck k ) ! . k waiting {
            = . k waiting T
            ( vec_push [i] waiting . k sid )
        } {}
        ( mutex_unlock . k m )
        ? ! ok { ^ F } {}
        = j + j 1
    }
    // streams that waited for credit: once more (a WINDOW_UPDATE may have
    // come); those still short stay
    : i nw ( vec_len [i] waiting )
    : ~ i w 0
    : ~ i q 0
    ~ < q nw {
        : i sid ( vec_at [i] waiting q )
        : i at ( __h2mx_find active sid )
        ? >= at 0 {
            : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] active at ) )
            ( mutex_lock . k m )
            : b ok ( __h2mx_pump c k )
            : b still & ok ( __h2mx_stuck k )
            = . k waiting still
            ( mutex_unlock . k m )
            ? ! ok { ^ F } {}
            ? still {
                ( vec_put [i] waiting w sid )
                = w + w 1
            } {}
        } {}
        = q + q 1
    }
    ( vec_truncate [i] waiting w )
    // finished streams leave the table
    : ~ i r 0
    ~ < r ( vec_len [ServerStream] active ) {
        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] active r ) )
        ( mutex_lock . k m )
        : b over != . k gone 0
        ( mutex_unlock . k m )
        ? over { : ?ServerStream _gone ( vec_remove [ServerStream] active r ) } { = r + r 1 }
    }
    ^ T
}

@ __h2mx_close_all ( Vec ServerStream ) active H2Mux mux → v {
    : i n ( vec_len [ServerStream] active )
    : ~ i j 0
    ~ < j n {
        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] active j ) )
        ( mutex_lock . k m )
        ( _ss_set_gone k 2 )
        ( mutex_unlock . k m )
        = j + j 1
    }
    ( vec_clear [ServerStream] active )
    // (the list's shares go too: no stream keeps the list alive)
    ( ssq_clear . ( __h2mx_ptr mux ) q )
}

@ h2mux_serve TcpConn tcp sink ( Vec u ) carry H2MuxOpts o sink ( @ v ServerStream ) on_stream ( @ b ) draining → !v H2ConnErr {
    // (the connection keeps a share of the socket: the caller's stays its own)
    ?? ( h2_conn_new_buffered_ext ( TcpConn_share tcp ) carry ? > . o body_max 0 . o body_max ( h2_default_max_body_bytes ) . o ext_connect ) {
        T c → { ^ ( h2mux_run ( h2mux_new on_stream ) c o draining ) }
        F e → { ^ @ !v H2ConnErr { F e } }
    }
}

// h2mux_serve over a connection already set up (h2_conn_new_buffered).
// A connection's shared state with its handler, before its loop runs.
@ h2mux_new sink ( @ v ServerStream ) on_stream → H2Mux {
    ^ @ H2Mux { ( shared_new [H2MuxImpl] @ H2MuxImpl { ( ssq_new ) on_stream } ) }
}

// The loop's Waker. Its streams wake it, and so may its owner, to have
// `draining` asked again at once (a server that stops wakes every idle
// connection, which then says GOAWAY).
@ h2mux_waker H2Mux mux → Waker { ^ ( ssq_waker . ( __h2mx_ptr mux ) q ) }

// h2mux_serve over a connection already set up (h2_conn_new_buffered),
// with the state h2mux_new made.
@ h2mux_run H2Mux mux sink H2Connection conn H2MuxOpts o ( @ b ) draining → !v H2ConnErr {
    : ~ H2Connection c conn
    : Waker lw ( ssq_waker . ( __h2mx_ptr mux ) q )
    // the last stream a GOAWAY of ours accepted (-1: none sent yet)
    : ~ i gcut -1
    // when the header block under way began (0: none is)
    : ~ i hstart 0
    ( h2_conn_set_app_credit c T )
    : ( Vec ServerStream ) active ( vec_new [ServerStream] )
    : ( Vec i ) waiting ( vec_new [i] )
    : ~ b peer_gone F
    : ~ i idle_since ( monotonic_ms )
    : ~ i was_open 0
    : ~ i linger 0
    : ~ ! v H2ConnErr result @ !v H2ConnErr { T 0 }
    ~ T {
        ? ! ( __h2mx_pump_all c mux active waiting ) {
            = result @ !v H2ConnErr { F H2ConnWriteIo }
            break
        } {}
        : i na ( vec_len [ServerStream] active )
        // (idle from when the last stream closed, not from the turn before
        // a long wait on it)
        ? | > na 0 > was_open 0 { = idle_since ( monotonic_ms ) } {}
        = was_open na
        ? & ( draining ) ( h2_conn_goaway c ) {} {}
        ? & . c goaway_sent < gcut 0 { = gcut . c last_peer_stream_id } {}
        // Going away with nothing open: what the peer still sent (a PING,
        // its own GOAWAY) is read and answered for a moment first, so the
        // close is a FIN, not a reset over unread bytes.
        ? & & == na 0 | peer_gone . c goaway_sent == linger 0 { = linger + ( monotonic_ms ) 200 } {}
        // with nothing open, the idle time (or the linger) bounds the wait
        : i until ? > linger 0 linger + idle_since . o idle_ms
        : ~ i dl ? == na 0 + ( monotonic_ns ) * - until ( monotonic_ms ) 1000000 0
        // a header block split over CONTINUATIONs is whole within header_ms
        // of its HEADERS, as an HTTP/1.1 head is
        ? != . c partial_headers_stream 0 {
            ? == hstart 0 { = hstart ( monotonic_ms ) } {}
            : i hdl + ( monotonic_ns ) * - + hstart . o header_ms ( monotonic_ms ) 1000000
            ? & > . o header_ms 0 | == dl 0 < hdl dl { = dl hdl } {}
        } { = hstart 0 }
        ?? ( h2_conn_next_wake c dl lw ) {
            F e → {
                ?? e {
                    H2ConnReadTimeout → {
                        // a header block that did not finish in time
                        ? & != . c partial_headers_stream 0 & > . o header_ms 0 >= - ( monotonic_ms ) hstart . o header_ms {
                            : b _g ( h2_conn_goaway c )
                            break
                        } {}
                        ? == ( vec_len [ServerStream] active ) 0 {
                            : b _g ( h2_conn_goaway c )
                            break
                        } {}
                    }
                    _ → {
                        = result @ !v H2ConnErr { F e }
                        break
                    }
                }
            }
            T ev → {
                : i kind . ev kind
                : i sid . ev stream_id
                ? == kind ( h2_event_closed ) { break } {}
                ? == kind ( h2_event_goaway ) { = peer_gone T } {}
                ? == kind ( h2_event_headers ) {
                    // past our GOAWAY's last stream: refused, never run
                    // (its header block was decoded all the same, so the
                    // HPACK table stays in step)
                    ? & >= gcut 0 > sid gcut {
                        : !v H2ConnErr _rf ( h2_stream_reset c sid ( h2_err_refused_stream ) )
                        continue
                    } {}
                    ? < ( __h2mx_find active sid ) 0 {
                        : ServerStream st ( _ss_new ( SsQueue_share . ( __h2mx_ptr mux ) q ) sid . ev headers . ev end_stream . o stream_buffer ( string_new ) )
                        ( vec_push [ServerStream] active ( ServerStream_share st ) )
                        : H2Mux mx ( H2Mux_share mux )
                        ( spawn_owned \ → v { ( __h2ms_run mx st ) } )
                    } {}
                } {}
                ? | == kind ( h2_event_data ) == kind ( h2_event_trailers ) {
                    : i at ( __h2mx_find active sid )
                    ? >= at 0 {
                        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] active at ) )
                        ( mutex_lock . k m )
                        = . k rx_total + . k rx_total ( vec_len [u] . ev data )
                        // (a tunnel's bytes are no body: flow control bounds them)
                        ? & & > . o body_max 0 > . k rx_total . o body_max ! . k tunnel {
                            // a body over the limit: this stream is reset,
                            // the connection carries on
                            = . k ended T
                            ( _ss_set_gone k 4 )
                            ( mutex_unlock . k m )
                            : !v H2ConnErr _rb ( h2_stream_reset c sid ( h2_err_cancel ) )
                            continue
                        } {}
                        ? == kind ( h2_event_data ) { ( bytes_extend_bytes . k rx . ev data ) } {}
                        ? . ev end_stream { = . k rx_end T } {}
                        ( waker_wake . k w )
                        ( mutex_unlock . k m )
                    } {}
                } {}
                ? == kind ( h2_event_reset ) {
                    : i at ( __h2mx_find active sid )
                    ? >= at 0 {
                        : *SsImpl k ( _ss_ptr ( vec_at [ServerStream] active at ) )
                        ( mutex_lock . k m )
                        = . k ended T
                        ( _ss_set_gone k 1 )
                        ( mutex_unlock . k m )
                    } {}
                } {}
            }
        }
    }
    ( __h2mx_close_all active mux )
    ( h2_conn_finish c )
    ^ result
}
