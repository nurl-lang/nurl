// stdlib/ext/server_stream.nu — one request stream of a multiplexed HTTP
// connection (HTTP/2, HTTP/3), as the fiber that answers it and the
// connection's loop share it.
//
// The loop owns the connection and does the protocol. Each request
// stream's handler runs on a fiber of its own and talks to its stream
// through this box. It reads the request body as the loop hands it over
// and writes the answer, which the loop frames as the protocol says
// (stdlib/ext/http2_mux.nu, stdlib/ext/http3_conn.nu). A handler written
// against an ServerStream does not know which version it answers.
//
//   ( sstream_take_request st )            → ( Vec Header )   the request's fields,
//                                            pseudo-headers first (once)
//   ( sstream_has_body st )                → b   a request body is to come (or came)
//   ( sstream_uncount st )                 → v   no longer counted under way (a tunnel opened)
//   ( sstream_is_tunnel st )               → b   an extended CONNECT (RFC 8441 / 9220): the
//                                                stream's DATA is a tunnel's both ways once
//                                                answered 2xx, and no body limit holds it
//   ( sstream_read st buf max timeout_ms ) → i   >0 body bytes appended to `buf`,
//                                            0 the body ended, -1 reset or gone, -2 timed out
//   ( sstream_respond st headers end )     → b   the response head (`:status` first);
//                                            `end`: no body follows
//   ( sstream_write st bytes timeout_ms )  → b   body bytes, queued; waits while the
//                                            stream's queue is full. F: reset, gone, timed out
//   ( sstream_interim st headers )         → b   an informational head (1xx) first
//   ( sstream_try_write st bytes )         → i   as many body bytes as the queue
//                                            has room for now (0: none), -1 reset or gone
//   ( sstream_waker st )                   → Waker   woken when body bytes come,
//                                            room frees or the stream ends: a fiber
//                                            that also waits on a socket waits on both
//   ( sstream_end st )                     → b   the body is complete
//   ( sstream_trailers st headers )        → b   trailers, then the end
//   ( sstream_reset st code )              → v   reset, with the protocol's error code
//   ( sstream_gone st )                    → b   the peer reset it or the connection is gone
//   ( sstream_peer st )                    → String   the client's address, if the loop knows it
//   ( sstream_flush st timeout_ms )        → b   everything queued has left
//   ( sstream_count_until_done st counter ) → v   counter - 1 once the stream is over
//
// The loop's side: an SsQueue (`ssq_new`) is the connection's (or the
// listener's) list of streams with work and the Waker its loop waits on.
// A stream with work for the loop puts itself on the list once and wakes
// it. The loop takes the list (`ssq_take`) and moves what each stream
// queued into the connection, under the stream's mutex (`_ss_ptr`).
//
// Threads: the loop and a handler meet only in the stream's state, under
// its mutex, never held while a caller's code runs.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/waker.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/ext/http.nu`

// One stream, as its handler and the loop hold it (SsImpl below).
: ServerStream { ( Shared SsImpl ) ctl }

// ── the loop's list of streams with work ───────────────────────────

: SsQueueImpl {
    Mutex m
    ( Vec ServerStream ) dirty
    Waker w  // the loop's
    // how a stream with work tells the loop when the loop waits on
    // something else (a QUIC listener's: quic_server_post); else `w` is woken
    ? ( @ v ) poke
}

: SsQueue { ( Shared SsQueueImpl ) ctl }

// SAFETY: `dirty` is read and changed under `m`; `w` is a Waker, itself Sync, and
// `poke`, which the streams' fibers call at once, stays as made, the compiler
// asking that what it captured be Sync. Not derived: all of it lies behind an
// address.
% Sync SsQueue {}

@ SsQueue_share SsQueue x → SsQueue { ^ @ SsQueue { ( shared_clone [SsQueueImpl] . x ctl ) } }

@ SsQueue_drop sink SsQueue x → v {}

@ _ssq_ptr SsQueue x → *SsQueueImpl { ^ ( shared_ptr [SsQueueImpl] . x ctl ) }

@ ssq_new → SsQueue {
    ^ @ SsQueue { ( shared_new [SsQueueImpl] @ SsQueueImpl { ( mutex_new ) ( vec_new [ServerStream] ) ( waker_new ) @ ?( @ v ) { F } } ) }
}

// A list whose loop waits on `w` (a Waker its owner keeps too).
@ ssq_new_waker sink Waker w → SsQueue {
    ^ @ SsQueue { ( shared_new [SsQueueImpl] @ SsQueueImpl { ( mutex_new ) ( vec_new [ServerStream] ) w @ ?( @ v ) { F } } ) }
}

// A list whose streams tell their loop by calling `poke` (from their own
// fibers, any number at once) instead of waking a Waker of the list's.
@ ssq_new_poke sink ( @ v ) poke → SsQueue {
    ^ @ SsQueue { ( shared_new [SsQueueImpl] @ SsQueueImpl { ( mutex_new ) ( vec_new [ServerStream] ) ( waker_new ) @ ?( @ v ) { T poke } } ) }
}

@ __ssq_poke * SsQueueImpl x → v {
    ?? . x poke {
        T f → { ( f ) }
        F → { ( waker_wake . x w ) }
    }
}

// The Waker the loop waits on (a share of it).
@ ssq_waker SsQueue x → Waker { ^ ( Waker_share . ( _ssq_ptr x ) w ) }

// The streams that asked since the last take, in the order they asked.
@ ssq_take SsQueue x → ( Vec ServerStream ) {
    : *SsQueueImpl q ( _ssq_ptr x )
    ( mutex_lock . q m )
    : ( Vec ServerStream ) asked ( mem_replace [( Vec ServerStream )] . q dirty ( vec_new [ServerStream] ) )
    ( mutex_unlock . q m )
    ^ asked
}

// Drop what is listed (the loop is done): no stream keeps the list alive.
@ ssq_clear SsQueue x → v {
    : *SsQueueImpl q ( _ssq_ptr x )
    ( mutex_lock . q m )
    ( vec_clear [ServerStream] . q dirty )
    ( mutex_unlock . q m )
}

// ── one stream ─────────────────────────────────────────────────────

: SsImpl {
    Mutex m
    Waker w  // its handler's
    SsQueue q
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
    i gone  // 0 live · 1 the peer reset it · 2 the connection is gone · 3 finished, its answer sent · 4 reset by this side
    b queued  // on the connection's list
    i cap  // tx bytes before the writer waits
    // the loop's own
    b head_sent
    b ended  // END_STREAM (or a reset) went out
    String peer  // the client's address as the transport knows it ("ip:port"), maybe empty
    ( Vec Header ) interim  // an informational head (100 Continue) to send before the answer
    b interim_set
    b waiting  // the loop's: listed among the streams waiting for send credit
    i rx_total  // the loop's: request body bytes delivered so far
    ? Atomic doneq  // lowered by one when the stream is over (sstream_count_until_done)
    i end_pos  // the loop's: where its transport's output must reach for the answer to have left (-1: not yet known)
    b tunnel  // an extended CONNECT (`:protocol`): its DATA is a tunnel's, not a body under the body limit
}

// SAFETY: what changes in a stream is read and changed under `m`, by its handler
// and by the loop (__h2mx_pump and http3_conn.nu's lock it first). Read without
// it are `sid`, `peer`, `tunnel`, `w`, `q` and `cap`, which stay as made. Not
// derived: the state lies behind an address.
% Sync ServerStream {}

@ ServerStream_share ServerStream x → ServerStream { ^ @ ServerStream { ( shared_clone [SsImpl] . x ctl ) } }

@ ServerStream_drop sink ServerStream x → v {}

@ _ss_ptr ServerStream x → *SsImpl { ^ ( shared_ptr [SsImpl] . x ctl ) }

@ _ss_new SsQueue q i sid sink ( Vec Header ) req b rx_end i cap sink String peer → ServerStream {
    // (a connection lets `:protocol` through only when it offered extended
    // CONNECT and the request is one: http2_conn.nu, http3_conn.nu)
    // (pseudo-header fields come first: the look ends at the first other)
    : ~ b tunnel F
    : i nh ( vec_len [Header] req )
    : ~ i k 0
    ~ < k nh {
        : String nm . ( vec_at [Header] req k ) name
        ? | == ( string_len nm ) 0 != ( string_get nm 0 ) 58 { break } {}
        ? & == ( string_len nm ) 9 != 0 ( nurl_str_eq ( string_data nm ) `:protocol` ) { = tunnel T break } {}
        = k + k 1
    }
    ^ @ ServerStream { ( shared_new [SsImpl] @ SsImpl {
            ( mutex_new ) ( waker_new ) q sid req ( vec_new [u] ) rx_end 0
            ( vec_new [Header] ) F ( vec_new [u] ) 0 F ( vec_new [Header] ) F
            -1 0 F cap F F peer ( vec_new [Header] ) F F 0 @ ?Atomic { F } -1 tunnel
        } ) }
}

// Lock held: put the stream on the connection's list and wake the loop
// — once until the loop takes it: a stream already listed will be looked
// at (the loop clears `queued` under this lock before it pumps), so a
// head, its body and its end written in a row cost one wake, not three.
@ _ss_kick ServerStream st * SsImpl k → v {
    // (a stream that is over is no work for the loop, which may be gone:
    // listing it would leave it owned by a list nobody clears)
    ? | . k queued != . k gone 0 { ^ v } {}
    = . k queued T
    : *SsQueueImpl x ( _ssq_ptr . k q )
    ( mutex_lock . x m )
    ( vec_push [ServerStream] . x dirty ( ServerStream_share st ) )
    ( mutex_unlock . x m )
    ( __ssq_poke x )
}

// Lock held on entry and on return: wait for the loop until `deadline`
// (absolute ms, < 0: none). F: the deadline passed.
@ _ss_wait * SsImpl k i deadline → b {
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

@ _ss_deadline i timeout_ms → i { ^ ? < timeout_ms 0 -1 + ( monotonic_ms ) timeout_ms }

@ sstream_id ServerStream st → i { ^ . ( _ss_ptr st ) sid }

// The client's address as the connection's transport gives it ("ip:port"
// or "[v6]:port"); empty when the loop did not say (an HTTP/2 connection's
// owner knows its own socket).
@ sstream_peer ServerStream st → String { ^ ( string_clone . ( _ss_ptr st ) peer ) }

@ sstream_take_request ServerStream st → ( Vec Header ) {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    : ( Vec Header ) r ( mem_replace [( Vec Header )] . k req ( vec_new [Header] ) )
    ( mutex_unlock . k m )
    ^ r
}

// Will a request body come? F once the peer ended its half with
// nothing left to read (a GET's HEADERS carry END_STREAM).
@ sstream_is_tunnel ServerStream st → b { ^ . ( _ss_ptr st ) tunnel }

@ sstream_has_body ServerStream st → b {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    : b more | ! . k rx_end > ( vec_len [u] . k rx ) 0
    ( mutex_unlock . k m )
    ^ more
}

@ sstream_gone ServerStream st → b {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    : b g != . k gone 0
    ( mutex_unlock . k m )
    ^ g
}

@ sstream_read ServerStream st ( Vec u ) buf i max i timeout_ms → i {
    : *SsImpl k ( _ss_ptr st )
    : i dl ( _ss_deadline timeout_ms )
    ( mutex_lock . k m )
    ~ T {
        : i have ( vec_len [u] . k rx )
        ? > have 0 {
            : i n ? > have max max have
            ( bytes_extend_slice buf ( slice_window [u] ( slice_from_vec [u] . k rx ) 0 n ) )
            ( bytes_drop_front . k rx n )
            = . k rx_taken + . k rx_taken n
            // the window comes back through the loop
            ( _ss_kick st k )
            ( mutex_unlock . k m )
            ^ n
        } {}
        ? . k rx_end { ( mutex_unlock . k m ) ^ 0 } {}
        ? != . k gone 0 { ( mutex_unlock . k m ) ^ -1 } {}
        ? ! ( _ss_wait k dl ) { ( mutex_unlock . k m ) ^ -2 } {}
    }
    ( mutex_unlock . k m )
    ^ -1
}

@ sstream_respond ServerStream st sink ( Vec Header ) headers b end → b {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    ? | | . k head_set != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ F } {}
    : ( Vec Header ) _old ( mem_replace [( Vec Header )] . k head headers )
    = . k head_set T
    ? end { = . k tx_end T } {}
    ( _ss_kick st k )
    ( mutex_unlock . k m )
    ^ T
}

// An informational answer (1xx, `:status` first: 100 Continue) before
// the final one. F: the answer has begun, or the stream is over.
@ sstream_interim ServerStream st sink ( Vec Header ) headers → b {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    ? | | . k head_set != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ F } {}
    : ( Vec Header ) _old ( mem_replace [( Vec Header )] . k interim headers )
    = . k interim_set T
    ( _ss_kick st k )
    ( mutex_unlock . k m )
    ^ T
}

@ sstream_write ServerStream st ( Slice u ) bytes i timeout_ms → b {
    : *SsImpl k ( _ss_ptr st )
    : i dl ( _ss_deadline timeout_ms )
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
            ( _ss_kick st k )
        } {
            ? ! ( _ss_wait k dl ) { ( mutex_unlock . k m ) ^ F } {}
        }
    }
    ( mutex_unlock . k m )
    ^ T
}

// sstream_write without the wait: the bytes the queue takes now.
@ sstream_try_write ServerStream st ( Slice u ) bytes → i {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    ? | | ! . k head_set . k tx_end | != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ -1 } {}
    : i room - . k cap - ( vec_len [u] . k tx ) . k tx_off
    : i n ( slice_len [u] bytes )
    : i take ? > n room room n
    ? > take 0 {
        ( bytes_extend_slice . k tx ( slice_window [u] bytes 0 take ) )
        ( _ss_kick st k )
    } {}
    ( mutex_unlock . k m )
    ^ ? < take 0 0 take
}

// The Waker this stream's handler waits on: the loop wakes it when body
// bytes come, when the queue has room again and when the stream ends.
@ sstream_waker ServerStream st → Waker { ^ ( Waker_share . ( _ss_ptr st ) w ) }

@ sstream_end ServerStream st → b {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    ? | | ! . k head_set != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ F } {}
    = . k tx_end T
    ( _ss_kick st k )
    ( mutex_unlock . k m )
    ^ T
}

@ sstream_trailers ServerStream st sink ( Vec Header ) headers → b {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    ? | | | ! . k head_set . k tx_end != . k gone 0 >= . k reset_out 0 { ( mutex_unlock . k m ) ^ F } {}
    : ( Vec Header ) _old ( mem_replace [( Vec Header )] . k trl headers )
    = . k trl_set T
    = . k tx_end T
    ( _ss_kick st k )
    ( mutex_unlock . k m )
    ^ T
}

@ sstream_reset ServerStream st i code → v {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    ? & == . k gone 0 < . k reset_out 0 {
        = . k reset_out code
        ( _ss_kick st k )
    } {}
    ( mutex_unlock . k m )
}

// Wait until the loop has sent everything queued (or the stream is
// gone), so a handler's fiber ends only once its answer left. F: gone
// before that, or timed out.
@ sstream_flush ServerStream st i timeout_ms → b {
    : *SsImpl k ( _ss_ptr st )
    : i dl ( _ss_deadline timeout_ms )
    ( mutex_lock . k m )
    ~ T {
        // only a finished answer is a success: a reset (either side's) or
        // a lost connection is none, and an answer queued is not yet sent
        ? != . k gone 0 { ( mutex_unlock . k m ) ^ == . k gone 3 } {}
        ? ! ( _ss_wait k dl ) { ( mutex_unlock . k m ) ^ F } {}
    }
    ( mutex_unlock . k m )
    ^ F
}

// The handler returned: a stream it did not end is reset with `code`
// (the protocol's internal error), so the peer never waits on it.
@ _ss_finish ServerStream st i code → v {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    ? & & == . k gone 0 < . k reset_out 0 ! . k tx_end {
        = . k reset_out code
        ( _ss_kick st k )
    } {}
    ( mutex_unlock . k m )
}

// Lock held (the loop): the stream is over for its handler — `why`: 1
// the peer reset it, 2 the connection is gone, 3 finished (its answer
// left), 4 reset by this side (its handler's sstream_reset, or a limit).
@ _ss_set_gone * SsImpl k i why → v {
    ? == . k gone 0 {
        = . k gone why
        ?? . k doneq { T a → { : i _o ( atomic_sub a 1 ) } F → {} }
    } {}
    ( waker_wake . k w )
}

// `counter` goes down by one once the stream is over — its answer sent,
// it reset, or its connection gone — however long after its handler
// returned that is. A server that counts requests under way keeps one
// counted until what it queued has left (nproxy's graceful stop), with
// no wait on the handler's fiber. A stream that is over already lowers
// it at once.
@ sstream_count_until_done ServerStream st Atomic counter → v {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    ? != . k gone 0 {
        : i _o ( atomic_sub counter 1 )
    } { = . k doneq @ ?Atomic { T ( Atomic_share counter ) } }
    ( mutex_unlock . k m )
}

// The stream no longer counts as under way (sstream_count_until_done):
// the counter goes down now, once, and not again when the stream ends. A
// tunnel says so as it opens — a graceful stop does not wait for one.
@ sstream_uncount ServerStream st → v {
    : *SsImpl k ( _ss_ptr st )
    ( mutex_lock . k m )
    // (a stream already over lowered it then: not again)
    ? == . k gone 0 { ?? . k doneq { T a → { : i _o ( atomic_sub a 1 ) } F → {} } } {}
    = . k doneq @ ?Atomic { F }
    ( mutex_unlock . k m )
}

// ── a handler many connections share ───────────────────────────────

// The function every request stream of a listener is answered by, in a
// counted block: the listener, each connection and each stream's fiber
// hold a share, so it lives as long as the last of them, and calling it
// needs no back-pointer to whoever made it.
: SsHandlerImpl { ( @ v ServerStream ) f }

: SsHandler { ( Shared SsHandlerImpl ) ctl }

// SAFETY: the closure stays as made and is run by many fibers at once: what it
// captured must be Sync, which the compiler asks where it is handed to ssh_new.
// Not derived: it lies behind an address.
% Sync SsHandler {}

@ SsHandler_share SsHandler x → SsHandler { ^ @ SsHandler { ( shared_clone [SsHandlerImpl] . x ctl ) } }

@ SsHandler_drop sink SsHandler x → v {}

@ ssh_new sink ( @ v ServerStream ) f → SsHandler {
    ^ @ SsHandler { ( shared_new [SsHandlerImpl] @ SsHandlerImpl { f } ) }
}

// Run the handler on `st` (on the stream's own fiber), then reset the
// stream with `code` if the handler left it open.
@ ssh_run SsHandler x ServerStream st i code → v {
    : *SsHandlerImpl k ( shared_ptr [SsHandlerImpl] . x ctl )
    : ( @ v ServerStream ) f . k f
    ( f st )
    ( _ss_finish st code )
}
