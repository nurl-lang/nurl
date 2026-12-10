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
// through an H2MuxStream:
//
//   ( h2mux_serve tcp carry o on_stream draining ) → !v H2ConnErr
//       Serve the connection on the calling fiber until the peer goes
//       away, a connection error, `o.idle_ms` with no stream open, or a
//       drain (draining → T: GOAWAY, the streams under way finish).
//       `carry`: bytes already read (the preface onwards; empty for a
//       TLS connection that chose h2 by ALPN). `on_stream st` runs on a
//       fiber of its own per request stream. When it returns, the stream
//       must be ended (h2ms_end), or it is reset (INTERNAL_ERROR).
//
//   On a stream (the handler's side; every call may block its fiber
//   only):
//   ( h2ms_take_request st )             → ( Vec Header )   the request's fields,
//                                          pseudo-headers first (once)
//   ( h2ms_read st buf max timeout_ms )  → i   >0 body bytes appended to `buf`,
//                                          0 the body ended, -1 reset or gone, -2 timed out
//   ( h2ms_respond st headers end )      → b   the response head (`:status` first);
//                                          `end`: no body follows
//   ( h2ms_write st bytes timeout_ms )   → b   body bytes, queued; waits while the
//                                          stream's queue is full (flow control reaches
//                                          back to the writer). F: reset, gone or timed out
//   ( h2ms_end st )                      → b   the body is complete (END_STREAM after
//                                          what is queued)
//   ( h2ms_trailers st headers )         → b   trailers, then END_STREAM
//   ( h2ms_reset st code )               → v   RST_STREAM with `code`
//   ( h2ms_has_body st )                 → b   a request body is to come (or came)
//   ( h2ms_gone st )                     → b   the peer reset the stream or the
//                                          connection is gone: stop work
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
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_frame.nu`
$ `stdlib/ext/http2_conn.nu`

: H2MuxOpts {
    i body_max  // cap on one request's body (0: none)
    i idle_ms  // a connection with no stream open closes after this
    i stream_buffer  // response bytes a stream queues before its writer waits
}

@ h2mux_opts_default → H2MuxOpts { ^ @ H2MuxOpts { 0 60000 65536 } }

// ── the connection's list of streams with work ─────────────────────

// One stream, as its handler and the loop hold it (H2MsImpl below).
: H2MuxStream { ( Shared H2MsImpl ) ctl }

: H2MuxImpl {
    Mutex m
    ( Vec H2MuxStream ) dirty
    Waker w  // the loop's
    // the handler: every stream's fiber holds a share of this block and
    // calls it from there, so it lives as long as the last of them
    ( @ v H2MuxStream ) on_stream
}

: H2Mux { ( Shared H2MuxImpl ) ctl }

// Every copy is the same list, reached only under its mutex (never held
// while a caller's code runs): an assertion, backed by every function
// below taking the lock first (stdlib/core/marker.nu).
% Sync H2Mux {}

@ H2Mux_share H2Mux x → H2Mux { ^ @ H2Mux { ( shared_clone [H2MuxImpl] . x ctl ) } }

@ H2Mux_drop sink H2Mux x → v {}

@ __h2mx_ptr H2Mux x → *H2MuxImpl { ^ ( shared_ptr [H2MuxImpl] . x ctl ) }

// ── one stream ─────────────────────────────────────────────────────

: H2MsImpl {
    Mutex m
    Waker w  // its handler's
    H2Mux mux
    i sid
    ( Vec Header ) req
    ( Vec u ) rx  // request body bytes not read yet
    b rx_end  // the peer ended its half
    i rx_taken  // read since the loop last gave window back
    ( Vec Header ) head
    b head_set
    ( Vec u ) tx  // response body bytes queued
    i tx_off  // the first of them not framed yet (the loop's)
    b tx_end
    ( Vec Header ) trl
    b trl_set
    i reset_out  // the handler's RST_STREAM code, -1 none
    i gone  // 0 live · 1 the peer reset it · 2 the connection is gone · 3 finished
    b queued  // on the connection's list
    i cap  // tx bytes before the writer waits
    // the loop's own
    b head_sent
    b ended  // END_STREAM (or a reset) went out
}

// As H2Mux: one stream's state, reached only under its mutex.
% Sync H2MuxStream {}

@ H2MuxStream_share H2MuxStream x → H2MuxStream { ^ @ H2MuxStream { ( shared_clone [H2MsImpl] . x ctl ) } }

@ H2MuxStream_drop sink H2MuxStream x → v {}

@ __h2ms_ptr H2MuxStream x → *H2MsImpl { ^ ( shared_ptr [H2MsImpl] . x ctl ) }

@ __h2ms_new H2Mux mux i sid sink ( Vec Header ) req b rx_end i cap → H2MuxStream {
    ^ @ H2MuxStream { ( shared_new [H2MsImpl] @ H2MsImpl {
            ( mutex_new ) ( waker_new ) mux sid req ( vec_new [u] ) rx_end 0
            ( vec_new [Header] ) F ( vec_new [u] ) 0 F ( vec_new [Header] ) F
            -1 0 F cap F F
        } ) }
}

// Lock held: put the stream on the connection's list (once) and wake
// the loop.
@ __h2ms_kick H2MuxStream st * H2MsImpl k → v {
    ? ! . k queued {
        = . k queued T
        : *H2MuxImpl x ( __h2mx_ptr . k mux )
        ( mutex_lock . x m )
        ( vec_push [H2MuxStream] . x dirty ( H2MuxStream_share st ) )
        ( mutex_unlock . x m )
    } {}
    ( waker_wake . ( __h2mx_ptr . k mux ) w )
}

// Lock held on entry and on return: wait for the loop until `deadline`
// (absolute ms, < 0: none). F: the deadline passed.
@ __h2ms_wait * H2MsImpl k i deadline → b {
    : ~ i left -1
    ? >= deadline 0 {
        = left - deadline ( monotonic_ms )
        ? <= left 0 { ^ F } {}
    } {}
    ( mutex_unlock . k m )
    : i r ( waker_wait_fd . k w -1 0 left )
    ( mutex_lock . k m )
    ^ != r 0
}

@ __h2ms_deadline i timeout_ms → i { ^ ? < timeout_ms 0 -1 + ( monotonic_ms ) timeout_ms }

@ h2ms_id H2MuxStream st → i { ^ . ( __h2ms_ptr st ) sid }

@ h2ms_take_request H2MuxStream st → ( Vec Header ) {
    : *H2MsImpl k ( __h2ms_ptr st )
    ( mutex_lock . k m )
    : ( Vec Header ) r ( mem_replace [( Vec Header )] . k req ( vec_new [Header] ) )
    ( mutex_unlock . k m )
    ^ r
}

// Will a request body come? F once the peer ended its half with
// nothing left to read (a GET's HEADERS carry END_STREAM).
@ h2ms_has_body H2MuxStream st → b {
    : *H2MsImpl k ( __h2ms_ptr st )
    ( mutex_lock . k m )
    : b more | ! . k rx_end > ( vec_len [u] . k rx ) 0
    ( mutex_unlock . k m )
    ^ more
}

@ h2ms_gone H2MuxStream st → b {
    : *H2MsImpl k ( __h2ms_ptr st )
    ( mutex_lock . k m )
    : b g != . k gone 0
    ( mutex_unlock . k m )
    ^ g
}

@ h2ms_read H2MuxStream st ( Vec u ) buf i max i timeout_ms → i {
    : *H2MsImpl k ( __h2ms_ptr st )
    : i dl ( __h2ms_deadline timeout_ms )
    ( mutex_lock . k m )
    ~ T {
        : i have ( vec_len [u] . k rx )
        ? > have 0 {
            : i n ? > have max max have
            ( bytes_extend_slice buf ( slice_window [u] ( slice_from_vec [u] . k rx ) 0 n ) )
            ( bytes_drop_front . k rx n )
            = . k rx_taken + . k rx_taken n
            // the window comes back through the loop
            ( __h2ms_kick st k )
            ( mutex_unlock . k m )
            ^ n
        } {}
        ? . k rx_end { ( mutex_unlock . k m ) ^ 0 } {}
        ? != . k gone 0 { ( mutex_unlock . k m ) ^ -1 } {}
        ? ! ( __h2ms_wait k dl ) { ( mutex_unlock . k m ) ^ -2 } {}
    }
    ( mutex_unlock . k m )
    ^ -1
}

@ h2ms_respond H2MuxStream st sink ( Vec Header ) headers b end → b {
    : *H2MsImpl k ( __h2ms_ptr st )
    ( mutex_lock . k m )
    ? | | . k head_set != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ F } {}
    : ( Vec Header ) _old ( mem_replace [( Vec Header )] . k head headers )
    = . k head_set T
    ? end { = . k tx_end T } {}
    ( __h2ms_kick st k )
    ( mutex_unlock . k m )
    ^ T
}

@ h2ms_write H2MuxStream st ( Slice u ) bytes i timeout_ms → b {
    : *H2MsImpl k ( __h2ms_ptr st )
    : i dl ( __h2ms_deadline timeout_ms )
    : i n ( slice_len [u] bytes )
    : ~ i done 0
    ( mutex_lock . k m )
    ~ < done n {
        ? | | ! . k head_set . k tx_end | != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ F } {}
        : i queued - ( vec_len [u] . k tx ) . k tx_off
        : i room - . k cap queued
        ? > room 0 {
            : i take ? > - n done room room - n done
            ( bytes_extend_slice . k tx ( slice_window [u] bytes done take ) )
            = done + done take
            ( __h2ms_kick st k )
        } {
            ? ! ( __h2ms_wait k dl ) { ( mutex_unlock . k m ) ^ F } {}
        }
    }
    ( mutex_unlock . k m )
    ^ T
}

@ h2ms_end H2MuxStream st → b {
    : *H2MsImpl k ( __h2ms_ptr st )
    ( mutex_lock . k m )
    ? | | ! . k head_set != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ F } {}
    = . k tx_end T
    ( __h2ms_kick st k )
    ( mutex_unlock . k m )
    ^ T
}

@ h2ms_trailers H2MuxStream st sink ( Vec Header ) headers → b {
    : *H2MsImpl k ( __h2ms_ptr st )
    ( mutex_lock . k m )
    ? | | | ! . k head_set . k tx_end != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ F } {}
    : ( Vec Header ) _old ( mem_replace [( Vec Header )] . k trl headers )
    = . k trl_set T
    = . k tx_end T
    ( __h2ms_kick st k )
    ( mutex_unlock . k m )
    ^ T
}

@ h2ms_reset H2MuxStream st i code → v {
    : *H2MsImpl k ( __h2ms_ptr st )
    ( mutex_lock . k m )
    ? & == . k gone 0 < . k reset_out 0 {
        = . k reset_out code
        ( __h2ms_kick st k )
    } {}
    ( mutex_unlock . k m )
}

// Wait until the loop has sent everything queued (or the stream is
// gone), so a handler's fiber ends only once its answer left. F: gone
// before that, or timed out.
@ h2ms_flush H2MuxStream st i timeout_ms → b {
    : *H2MsImpl k ( __h2ms_ptr st )
    : i dl ( __h2ms_deadline timeout_ms )
    ( mutex_lock . k m )
    ~ T {
        ? . k ended { ( mutex_unlock . k m ) ^ T } {}
        ? != . k gone 0 { ( mutex_unlock . k m ) ^ == . k gone 3 } {}
        ? ! ( __h2ms_wait k dl ) { ( mutex_unlock . k m ) ^ F } {}
    }
    ( mutex_unlock . k m )
    ^ F
}

// The handler returned: a stream it did not end is reset, so the peer
// never waits on it.
@ __h2ms_finish H2MuxStream st → v {
    : *H2MsImpl k ( __h2ms_ptr st )
    ( mutex_lock . k m )
    ? & & == . k gone 0 < . k reset_out 0 ! . k tx_end {
        = . k reset_out ( h2_err_internal_error )
        ( __h2ms_kick st k )
    } {}
    ( mutex_unlock . k m )
}

@ __h2ms_run H2Mux mux H2MuxStream st → v {
    : *H2MuxImpl x ( __h2mx_ptr mux )
    : ( @ v H2MuxStream ) f . x on_stream
    ( f st )
    ( __h2ms_finish st )
}

// ── the loop ───────────────────────────────────────────────────────

// Lock held: tell the handler the stream is over (`why`: gone's codes).
@ __h2mx_gone * H2MsImpl k i why → v {
    ? == . k gone 0 { = . k gone why } {}
    ( waker_wake . k w )
}

// Lock held: move what stream `k` has queued into the connection, as
// far as credit and the writer allow. F: a connection error.
@ __h2mx_pump inout H2Connection c * H2MsImpl k → b {
    : i sid . k sid
    ? != . k gone 0 { ^ T } {}
    ? >= . k reset_out 0 {
        : !v H2ConnErr r ( h2_stream_reset c sid . k reset_out )
        = . k ended T
        ( __h2mx_gone k 3 )
        ^ ?? r { T _ → T F _ → F }
    } {}
    // window for what the handler read
    ? > . k rx_taken 0 {
        : !v H2ConnErr rr ( h2_stream_release c sid . k rx_taken )
        = . k rx_taken 0
        ?? rr { T _ → {} F _ → { ^ F } }
    } {}
    ? ! . k head_set { ^ T } {}
    : ~ b woke F
    ? ! . k head_sent {
        : b end_now & & . k tx_end == ( vec_len [u] . k tx ) . k tx_off ! . k trl_set
        : ( Vec Header ) hd ( mem_replace [( Vec Header )] . k head ( vec_new [Header] ) )
        : !v H2ConnErr hr ( h2_stream_headers c sid hd end_now )
        ?? hr {
            T _ → {}
            F e → {
                // a head the protocol refuses (a malformed field): the
                // stream is reset, the connection carries on
                ?? e {
                    H2ConnProtocol → {
                        = . k reset_out ( h2_err_internal_error )
                        ^ ( __h2mx_pump c k )
                    }
                    _ → { ^ F }
                }
            }
        }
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
                    : ( Vec Header ) tl ( mem_replace [( Vec Header )] . k trl ( vec_new [Header] ) )
                    : !v H2ConnErr tr ( h2_stream_trailers c sid tl )
                    ?? tr { T _ → {} F _ → { ^ F } }
                } {
                    : ( Vec u ) none ( vec_new [u] )
                    : !i H2ConnErr er ( h2_stream_data c sid none T )
                    ?? er { T _ → {} F _ → { ^ F } }
                }
                = . k ended T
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
        // The answer is complete. A request body still coming is not
        // wanted any more: RST_STREAM NO_ERROR (RFC 9113 §8.1).
        ? ! . k rx_end {
            : !v H2ConnErr nr ( h2_stream_reset c sid ( h2_err_no_error ) )
            ?? nr { T _ → {} F _ → { ^ F } }
        } {}
        ( __h2mx_gone k 3 )
        ^ T
    } {}
    ? woke { ( waker_wake . k w ) } {}
    ^ T
}

// The stream with `sid` among `active`, -1 when none.
@ __h2mx_find ( Vec H2MuxStream ) active i sid → i {
    : i n ( vec_len [H2MuxStream] active )
    : ~ i j 0
    ~ < j n {
        ? == . ( __h2ms_ptr ( vec_at [H2MuxStream] active j ) ) sid sid { ^ j } {}
        = j + j 1
    }
    ^ -1
}

// Pump every stream that asked (the list) or waits for credit (`blocked`
// streams stay listed in `waiting`), then drop the finished ones. F: a
// connection error.
@ __h2mx_pump_all inout H2Connection c H2Mux mux ( Vec H2MuxStream ) active ( Vec i ) waiting → b {
    : *H2MuxImpl x ( __h2mx_ptr mux )
    ( mutex_lock . x m )
    : ( Vec H2MuxStream ) asked ( mem_replace [( Vec H2MuxStream )] . x dirty ( vec_new [H2MuxStream] ) )
    ( mutex_unlock . x m )
    : i na ( vec_len [H2MuxStream] asked )
    : ~ i j 0
    ~ < j na {
        : *H2MsImpl k ( __h2ms_ptr ( vec_at [H2MuxStream] asked j ) )
        ( mutex_lock . k m )
        = . k queued F
        : b ok ( __h2mx_pump c k )
        ? & & ok ! . k ended & . k head_sent < . k tx_off ( vec_len [u] . k tx ) {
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
            : *H2MsImpl k ( __h2ms_ptr ( vec_at [H2MuxStream] active at ) )
            ( mutex_lock . k m )
            : b ok ( __h2mx_pump c k )
            : b still & & ok ! . k ended < . k tx_off ( vec_len [u] . k tx )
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
    ~ < r ( vec_len [H2MuxStream] active ) {
        : *H2MsImpl k ( __h2ms_ptr ( vec_at [H2MuxStream] active r ) )
        ( mutex_lock . k m )
        : b over != . k gone 0
        ( mutex_unlock . k m )
        ? over { : ?H2MuxStream _gone ( vec_remove [H2MuxStream] active r ) } { = r + r 1 }
    }
    ^ T
}

@ __h2mx_close_all ( Vec H2MuxStream ) active H2Mux mux → v {
    : i n ( vec_len [H2MuxStream] active )
    : ~ i j 0
    ~ < j n {
        : *H2MsImpl k ( __h2ms_ptr ( vec_at [H2MuxStream] active j ) )
        ( mutex_lock . k m )
        ( __h2mx_gone k 2 )
        ( mutex_unlock . k m )
        = j + j 1
    }
    ( vec_clear [H2MuxStream] active )
    // (the list's shares go too: no stream keeps the list alive)
    : *H2MuxImpl x ( __h2mx_ptr mux )
    ( mutex_lock . x m )
    ( vec_clear [H2MuxStream] . x dirty )
    ( mutex_unlock . x m )
}

@ h2mux_serve TcpConn tcp sink ( Vec u ) carry H2MuxOpts o sink ( @ v H2MuxStream ) on_stream ( @ b ) draining → !v H2ConnErr {
    // (the connection keeps a share of the socket: the caller's stays its own)
    ?? ( h2_conn_new_buffered ( TcpConn_share tcp ) carry ? > . o body_max 0 . o body_max ( h2_default_max_body_bytes ) ) {
        T c → { ^ ( h2mux_run c o on_stream draining ) }
        F e → { ^ @ !v H2ConnErr { F e } }
    }
}

// h2mux_serve over a connection already set up (h2_conn_new_buffered).
@ h2mux_run sink H2Connection conn H2MuxOpts o sink ( @ v H2MuxStream ) on_stream ( @ b ) draining → !v H2ConnErr {
    : ~ H2Connection c conn
    : H2Mux mux @ H2Mux { ( shared_new [H2MuxImpl] @ H2MuxImpl { ( mutex_new ) ( vec_new [H2MuxStream] ) ( waker_new ) on_stream } ) }
    ( h2_conn_set_app_credit c T )
    : ( Vec H2MuxStream ) active ( vec_new [H2MuxStream] )
    : ( Vec i ) waiting ( vec_new [i] )
    : ~ b peer_gone F
    : ~ i idle_since ( monotonic_ms )
    : ~ i linger 0
    : ~ ! v H2ConnErr result @ !v H2ConnErr { T 0 }
    ~ T {
        ? ! ( __h2mx_pump_all c mux active waiting ) {
            = result @ !v H2ConnErr { F H2ConnWriteIo }
            break
        } {}
        : i na ( vec_len [H2MuxStream] active )
        ? > na 0 { = idle_since ( monotonic_ms ) } {}
        ? & ( draining ) ( h2_conn_goaway c ) {} {}
        // Going away with nothing open: what the peer still sent (a PING,
        // its own GOAWAY) is read and answered for a moment first, so the
        // close is a FIN, not a reset over unread bytes.
        ? & & == na 0 | peer_gone . c goaway_sent == linger 0 { = linger + ( monotonic_ms ) 200 } {}
        // with nothing open, the idle time (or the linger) bounds the wait
        : i until ? > linger 0 linger + idle_since . o idle_ms
        : i dl ? == na 0 + ( monotonic_ns ) * - until ( monotonic_ms ) 1000000 0
        ?? ( h2_conn_next_wake c dl . ( __h2mx_ptr mux ) w ) {
            F e → {
                ?? e {
                    H2ConnReadTimeout → {
                        ? == ( vec_len [H2MuxStream] active ) 0 {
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
                    ? < ( __h2mx_find active sid ) 0 {
                        : H2MuxStream st ( __h2ms_new ( H2Mux_share mux ) sid . ev headers . ev end_stream . o stream_buffer )
                        ( vec_push [H2MuxStream] active ( H2MuxStream_share st ) )
                        : H2Mux mx ( H2Mux_share mux )
                        ( spawn_owned \ → v { ( __h2ms_run mx st ) } )
                    } {}
                } {}
                ? | == kind ( h2_event_data ) == kind ( h2_event_trailers ) {
                    : i at ( __h2mx_find active sid )
                    ? >= at 0 {
                        : *H2MsImpl k ( __h2ms_ptr ( vec_at [H2MuxStream] active at ) )
                        ( mutex_lock . k m )
                        ? == kind ( h2_event_data ) { ( bytes_extend_bytes . k rx . ev data ) } {}
                        ? . ev end_stream { = . k rx_end T } {}
                        ( waker_wake . k w )
                        ( mutex_unlock . k m )
                    } {}
                } {}
                ? == kind ( h2_event_reset ) {
                    : i at ( __h2mx_find active sid )
                    ? >= at 0 {
                        : *H2MsImpl k ( __h2ms_ptr ( vec_at [H2MuxStream] active at ) )
                        ( mutex_lock . k m )
                        = . k ended T
                        ( __h2mx_gone k 1 )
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
