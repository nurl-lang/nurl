// stdlib/net/tcp.nu — the TCP connection state machine, sans-IO.
//
// NAMING. The connection object is a `Tcb` — RFC 793's Transmission
// Control Block — and its operations are `tcb_*`, NOT `tcp_*`. NURL's
// namespace is flat, and `stdlib/std/net.nu` already owns `tcp_connect`
// / `tcp_listen` / `TcpConn` for the host *socket* API. Two different
// things called the same name in one flat namespace is a link-time
// collision at best and a silent link-order-dependent pick at worst.
// The protocol's own vocabulary (`tcp_syn`, `tcp_established`,
// `tcp_2msl_ms`, …) keeps the `tcp_` prefix: those name the protocol
// rather than this API, and they collide with nothing. `tcp_listen_st`
// carries its suffix for exactly this reason — the socket API owns the
// unsuffixed name.
//
// PURE. Segments in, segments out, `now` supplied by the caller:
//
//     ( tcb_connect c … now out )   client open  → emits SYN
//     ( tcb_listen  c … )           server open
//     ( tcb_input   c seg buf now out )   one received segment
//     ( tcb_write   c bytes … )     queue application data
//     ( tcb_pump    c now out )     emit what may be sent now
//     ( tcb_tick    c now out )     timers → retransmits, probes, 2MSL
//     ( tcb_read    c dst n )       drain received data
//     ( tcb_window_update c out )   advertise space a read reopened
//     ( tcb_close   c now out )     half-close (FIN)
//
// Because the clock is an argument, an RTO backoff sequence or a
// 2MSL wait is a few integer comparisons in a unit test rather than a
// minute of wall time — which is the only reason these paths get
// tested at all.
//
// MEMORY. A `Tcb` (from `tcb_new`) is a handle (rcbox): every copy is
// the same connection, and its last owner releases it, buffers and
// all. `tcb_free` is an early release (optional). Its state is read
// through accessors (`tcb_state`, `tcb_snd_nxt`, `tcb_fin_rcvd`, …).
//
// ── IN SCOPE (v1) ───────────────────────────────────────────────
//   * Full RFC 793 state machine including TIME_WAIT (2MSL).
//   * Retransmission with Jacobson/Karn RTO estimation and
//     exponential backoff; fast retransmit on 3 duplicate ACKs.
//   * Zero-window probes (persist timer).
//   * MSS clamping from the peer's option, window scaling honoured on
//     receive.
//   * RST generation and handling.
//
// ── OUT OF SCOPE, DELIBERATELY ──────────────────────────────────
//   * SACK. Not negotiated, not emitted.
//   * Out-of-order reassembly: a segment above `rcv_nxt` is dropped
//     and an immediate ACK of `rcv_nxt` is sent instead. This is
//     correct — it is exactly the duplicate ACK that drives the
//     peer's fast retransmit — and it costs throughput on a lossy
//     path, not correctness. A reassembly queue is the natural first
//     upgrade once measurements justify it.
//   * Delayed ACK: v1 acknowledges immediately. More ACK traffic,
//     never a wrong answer, and no 200 ms interaction with a peer's
//     Nagle to debug.
//   * Nagle: off. For request/response JSON-RPC (what this stack
//     carries first) coalescing only adds latency.
//   * Our *sent* window-scale factor is fixed at 0; the peer's is
//     always parsed and honoured. Those are different things, and
//     ignoring the peer's shift would misread every window it sends.
//
// ── WHY TIME_WAIT AND ZERO-WINDOW PROBES ARE NOT OPTIONAL ───────
// Without TIME_WAIT, a delayed segment from a closed connection is
// accepted into a new connection reusing the same port pair — silent
// data corruption that looks like a peer bug. Without a persist
// timer, a peer that advertises a zero window and later reopens it
// with a lost window-update deadlocks the connection forever. Both
// failure modes appear only under reconnect churn and buffer
// pressure — i.e. exactly what a long-running appliance does.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/net/inet.nu`
$ `stdlib/net/ipv4.nu`
$ `stdlib/net/pktbuf.nu`
$ `stdlib/net/tcpseg.nu`
$ `stdlib/core/rcbox.nu`

// ── states (RFC 793 §3.2) ───────────────────────────────────────

@ tcp_closed → i { ^ 0 }

@ tcp_listen_st → i { ^ 1 }

@ tcp_syn_sent → i { ^ 2 }

@ tcp_syn_rcvd → i { ^ 3 }

@ tcp_established → i { ^ 4 }

@ tcp_fin_wait_1 → i { ^ 5 }

@ tcp_fin_wait_2 → i { ^ 6 }

@ tcp_close_wait → i { ^ 7 }

@ tcp_closing → i { ^ 8 }

@ tcp_last_ack → i { ^ 9 }

@ tcp_time_wait → i { ^ 10 }

// 2·MSL. RFC 793 says MSL = 2 minutes; every real stack uses far less
// because nothing survives 4 minutes in a modern network. 30 s keeps
// the protection while bounding how long a port pair stays reserved.
@ tcp_2msl_ms → i { ^ 30000 }

@ tcp_rto_min_ms → i { ^ 200 }

@ tcp_rto_max_ms → i { ^ 60000 }

@ tcp_rto_initial_ms → i { ^ 1000 }

// Give up on a segment after this many retransmits and reset.
@ tcp_max_rtx → i { ^ 8 }

@ tcp_default_window → i { ^ 65535 }

// ── segment output ──────────────────────────────────────────────
//
// A TCP segment carries no length field — its length comes from the
// enclosing IP datagram. Concatenating emitted segments into one flat
// buffer would therefore be irreversible: the consumer could not tell
// where one ends and the next begins. So emission records boundaries
// alongside the bytes (net/pktbuf.nu), and the IP layer wraps each
// segment in its own datagram. This is not a test convenience; it is
// what the real integration needs, and finding it out at the seam
// rather than in the driver is the point of building sans-IO.
//
// The frame path one layer down has the same problem for the same
// reason, and uses the same type.

: TcbImpl {
    i state
    i local_ip
    i local_port
    i remote_ip
    i remote_port
    // send sequence space (RFC 793 §3.2). sndbuf[snd_acked] corresponds to snd_una.
    i snd_una
    i snd_nxt
    i snd_wnd  // peer's advertised window, already scaled
    i snd_wl1
    i snd_wl2
    i iss
    // receive sequence space
    i rcv_nxt
    i rcv_wnd  // receive-buffer capacity; the window offered is at most capacity - queued
    i rcv_adv  // right edge (sequence) of the most recently advertised window
    i irs
    i mss
    i snd_wscale  // what WE send (fixed 0 in v1)
    i rcv_wscale  // the peer's shift, honoured
    ( Vec u ) sndbuf
    i snd_acked  // so many bytes at its start are acknowledged and wait to be dropped
    ( Vec u ) rcvbuf
    // timers — absolute ms deadlines; 0 means disarmed
    i rtx_deadline
    i probe_deadline
    i tw_deadline
    i rto_ms
    i rtx_count
    i srtt
    i rttvar
    i rtt_seq  // sequence being timed, -1 when no sample in flight
    i rtt_start
    i dupacks
    b fin_sent
    b fin_acked
    b fin_rcvd
    b reset
    b close_requested
    b finish_requested
}

// A Tcb is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: Tcb { ( Shared TcbImpl ) ctl }

@ Tcb_share Tcb h → Tcb { ^ @ Tcb { ( shared_clone [TcbImpl] . h ctl ) } }

@ Tcb_drop sink Tcb h → v {}

@ __Tcb_ptr Tcb h → *TcbImpl { ^ ( shared_ptr [TcbImpl] . h ctl ) }

@ tcb_new → Tcb {
    : ( Shared TcbImpl ) c__box ( shared_zero [TcbImpl] )
    : *TcbImpl c ( shared_ptr [TcbImpl] c__box )
    = . c state ( tcp_closed )
    = . c local_ip 0
    = . c local_port 0
    = . c remote_ip 0
    = . c remote_port 0
    = . c snd_una 0
    = . c snd_nxt 0
    = . c snd_wnd 0
    = . c snd_wl1 0
    = . c snd_wl2 0
    = . c iss 0
    = . c rcv_nxt 0
    = . c rcv_wnd ( tcp_default_window )
    = . c rcv_adv 0
    = . c irs 0
    = . c mss ( tcp_fallback_mss )
    = . c snd_wscale 0
    = . c rcv_wscale 0
    = . c sndbuf ( vec_new [u] )
    = . c snd_acked 0
    = . c rcvbuf ( vec_new [u] )
    = . c rtx_deadline 0
    = . c probe_deadline 0
    = . c tw_deadline 0
    = . c rto_ms ( tcp_rto_initial_ms )
    = . c rtx_count 0
    = . c srtt 0
    = . c rttvar 0
    = . c rtt_seq -1
    = . c rtt_start 0
    = . c dupacks 0
    = . c fin_sent F
    = . c fin_acked F
    = . c fin_rcvd F
    = . c reset F
    = . c close_requested F
    = . c finish_requested F
    ^ @ Tcb { c__box }
}

// Let go of `c` now rather than at the end of its owner's scope.
@ tcb_free sink Tcb c → v {}

// ── helpers ─────────────────────────────────────────────────────

// Bytes queued but not yet sent.
@ __unsent * TcbImpl c → i {
    : i inflight ( seq_diff . c snd_nxt . c snd_una )
    : i total ( __queued c )
    ^ ? > - total inflight 0 - total inflight 0
}

@ tcb_send_queue_len Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ ( __queued c )
}

// The bytes accepted for sending and not yet acknowledged.
@ __queued * TcbImpl c → i { ^ - ( vec_len [u] . c sndbuf ) . c snd_acked }

@ __drop_acked * TcbImpl c → v {
    ( bytes_drop_front . c sndbuf . c snd_acked )
    = . c snd_acked 0
}

@ tcb_recv_queue_len Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ ( vec_len [u] . c rcvbuf )
}

@ tcb_is_established Tcb c__h → b {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ == . c state ( tcp_established )
}

// A connection is "done" when it can be reaped by the owner.
@ tcb_is_closed Tcb c__h → b {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ || == . c state ( tcp_closed ) . c reset
}

// ── what a connection's owner may look at ───────────────────────
// Read-only views of the state machine, for the table above it (net/
// tcpstack.nu), the socket layer, and tests. Sequence numbers are the
// raw 32-bit values; deadlines are absolute ms, 0 when disarmed.
@ tcb_state Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c state
}

@ tcb_snd_nxt Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c snd_nxt
}

@ tcb_rcv_nxt Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c rcv_nxt
}

@ tcb_snd_wnd Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c snd_wnd
}

@ tcb_rcv_wnd Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c rcv_wnd
}

@ tcb_mss Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c mss
}

@ tcb_srtt Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c srtt
}

@ tcb_rto_ms Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c rto_ms
}

@ tcb_rtt_seq Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c rtt_seq
}

@ tcb_rtx_count Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c rtx_count
}

@ tcb_rtx_deadline Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c rtx_deadline
}

@ tcb_probe_deadline Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c probe_deadline
}

@ tcb_fin_sent Tcb c__h → b {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c fin_sent
}

// Will tcb_write take no more, because the end of what it took has been said?
@ tcb_write_ended Tcb c__h → b {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ | . c finish_requested . c fin_sent
}

@ tcb_fin_rcvd Tcb c__h → b {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c fin_rcvd
}

@ tcb_was_reset Tcb c__h → b {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ^ . c reset
}

// A listening Tcb answers a SYN from the address and with the ISS its
// owner gives it here (tcb_connect takes both as arguments; a passive
// open has nowhere else to learn them — a TcpSeg carries no addresses).
@ tcb_set_iss Tcb c__h i x → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    = . c iss x
}

@ tcb_set_remote_ip Tcb c__h i x → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    = . c remote_ip x
}

@ tcb_set_remote_port Tcb c__h i x → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    = . c remote_port x
}

// Force the peer's window or the persist deadline — how a scripted test
// reaches the zero-window paths without a peer that misbehaves on cue.
@ tcb_set_snd_wnd Tcb c__h i x → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    = . c snd_wnd x
}

@ tcb_set_probe_deadline Tcb c__h i x → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    = . c probe_deadline x
}

// Space an incoming segment may still occupy. `rcv_wnd` is the fixed
// receive-buffer capacity; advertising it unchanged while bytes wait for
// the application lets a fast peer grow rcvbuf without bound and never
// experiences TCP back-pressure.
@ __rcv_available * TcbImpl c → i {
    : i queued ( vec_len [u] . c rcvbuf )
    ^ ? > - . c rcv_wnd queued 0 - . c rcv_wnd queued 0
}

// Receiver silly-window avoidance (RFC 1122 §4.2.3.3): the right edge
// moves only by at least min(MSS, capacity/2). Offering every byte a
// small read frees invites the peer to send segments of that size.
@ __rcv_sws * TcbImpl c → i {
    : i half / . c rcv_wnd 2
    ^ ? < . c mss half . c mss half
}

// How far the right edge could advance past what the peer was told.
@ __rcv_opened * TcbImpl c → i {
    ^ ( seq_diff ( seq_add . c rcv_nxt ( __rcv_available c ) ) . c rcv_adv )
}

// Start the advertised edge at the full capacity, for when rcv_nxt is
// first learned from the peer's SYN.
@ __rcv_seed * TcbImpl c → v {
    = . c rcv_adv ( seq_add . c rcv_nxt ( __rcv_available c ) )
}

// The window to put on an outgoing segment. The edge never moves left
// (a probe byte accepted past it pins it at rcv_nxt: a zero window),
// and moves right only by a silly-window-safe step.
@ __rcv_advertise * TcbImpl c → i {
    ? >= ( __rcv_opened c ) ( __rcv_sws c ) {
        = . c rcv_adv ( seq_add . c rcv_nxt ( __rcv_available c ) )
    } {
        ? ( seq_lt . c rcv_adv . c rcv_nxt ) { = . c rcv_adv . c rcv_nxt } {}
    }
    ^ ( seq_diff . c rcv_adv . c rcv_nxt )
}

@ __emit * TcbImpl c PktBuf out i flags i seq i ack ( Vec u ) payload i pay_off i pay_len → v {
    : i advertised ( __rcv_advertise c )
    ( tcpseg_push ( pktbuf_bytes out ) . c local_ip . c remote_ip . c local_port . c remote_port
    seq ack flags advertised . c mss . c snd_wscale payload pay_off pay_len )
    ( pktbuf_mark out )
}

@ __emit_empty * TcbImpl c PktBuf out i flags i seq i ack → v {
    : ( Vec u ) none ( vec_new [u] )
    ( __emit c out flags seq ack none 0 0 )
}

// Jacobson/Karn RTO update. Karn's rule — never sample a retransmitted
// segment — is enforced by the caller clearing rtt_seq on retransmit.
@ __rtt_update * TcbImpl c i sample → v {
    ? <= sample 0 { ^ } {}
    ? == . c srtt 0 {
        = . c srtt sample
        = . c rttvar / sample 2
    } {
        : i err - sample . c srtt
        : i abserr ? < err 0 - 0 err err
        = . c rttvar / + * 3 . c rttvar abserr 4
        = . c srtt / + * 7 . c srtt sample 8
    }
    : i rto + . c srtt * 4 . c rttvar
    = . c rto_ms ? < rto ( tcp_rto_min_ms ) ( tcp_rto_min_ms ) ? > rto ( tcp_rto_max_ms ) ( tcp_rto_max_ms ) rto
}

@ __arm_rtx * TcbImpl c i now → v {
    = . c rtx_deadline + now . c rto_ms
}

// ── open ────────────────────────────────────────────────────────

@ tcb_listen Tcb c__h i local_ip i local_port → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    = . c local_ip local_ip
    = . c local_port local_port
    = . c state ( tcp_listen_st )
}

// Active open. `iss` is the initial send sequence — the caller
// supplies it because a good ISS needs entropy this layer must not
// invent (RFC 6528); a predictable ISS is a connection-hijack vector.
@ tcb_connect Tcb c__h i local_ip i local_port i remote_ip i remote_port i iss i now PktBuf out → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    = . c local_ip local_ip
    = . c local_port local_port
    = . c remote_ip remote_ip
    = . c remote_port remote_port
    = . c iss iss
    = . c snd_una iss
    = . c snd_nxt ( seq_add iss 1 )
    = . c state ( tcp_syn_sent )
    = . c mss ( tcp_default_mss )
    = . c rtt_seq iss
    = . c rtt_start now
    ( __emit_empty c out ( tcp_syn ) iss 0 )
    ( __arm_rtx c now )
}

// ── application data ────────────────────────────────────────────

// Queue bytes for transmission. Returns how many were accepted — the
// send buffer is bounded, and reporting a short write is how
// back-pressure reaches the application instead of the heap. None are after
// tcb_finish.
@ tcb_write Tcb c__h ( Vec u ) data i off i len i max_queue → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ? . c finish_requested { ^ 0 } {}
    ? || . c reset ! || == . c state ( tcp_established ) == . c state ( tcp_close_wait ) { ^ 0 } {}
    : i have ( __queued c )
    : i room ? > - max_queue have 0 - max_queue have 0
    : i take ? < len room len room
    // (the acknowledged bytes make room before the buffer grows)
    ? > + ( vec_len [u] . c sndbuf ) take ( vec_cap [u] . c sndbuf ) { ( __drop_acked c ) } {}
    ( inet_push_range . c sndbuf data off take )
    ^ take
}

// Drain up to `n` received bytes into `dst`. Returns how many moved.
// The space this frees reaches the peer only on a segment: see
// tcb_window_update.
@ tcb_read Tcb c__h ( Vec u ) dst i n → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    : i have ( vec_len [u] . c rcvbuf )
    : i take ? < n have n have
    ( vec_extend_range [u] dst . c rcvbuf 0 take )
    // Shift the remainder down in place. A ring buffer would avoid the
    // memmove; for v1 the simple form is worth more.
    ( bytes_drop_front . c rcvbuf take )
    ( __give_back . c rcvbuf . c fin_rcvd )
    ^ take
}

// Reads have reopened enough receive space that the peer should hear
// of it now — from a zero window, rather than at its next persist
// probe. Only ESTABLISHED: after our close, data is answered with RST,
// and after the peer's FIN no more is coming. Cheap, so a caller can
// test it before it builds an output buffer.
@ tcb_window_update_due Tcb c__h → b { ^ ( __window_update_due ( __Tcb_ptr c__h ) ) }

@ __window_update_due * TcbImpl c → b {
    // The peer sends for as long as its own end has not come, ours or not.
    ? ! || || == . c state ( tcp_established ) == . c state ( tcp_fin_wait_1 ) == . c state ( tcp_fin_wait_2 ) { ^ F } {}
    ^ >= ( __rcv_opened c ) ( __rcv_sws c )
}

// Emit the window-update ACK when one is due. Returns bytes emitted.
@ tcb_window_update Tcb c__h PktBuf out → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ? ! ( __window_update_due c ) { ^ 0 } {}
    : i before ( vec_len [u] ( pktbuf_bytes out ) )
    ( __emit_empty c out ( tcp_ack ) . c snd_nxt . c rcv_nxt )
    ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
}

// ── transmit ────────────────────────────────────────────────────

// Emit whatever may legally be sent right now: new data within the
// peer's window, and a FIN once the queue has drained.
@ tcb_pump Tcb c__h i now PktBuf out → i { ^ ( __tcb_pump ( __Tcb_ptr c__h ) now out ) }

// tcb_pump's body, for the paths that already hold the state open
// (tcb_input, tcb_close): one open per public call.
@ __tcb_pump * TcbImpl c i now PktBuf out → i {
    ? . c reset { ^ 0 } {}
    : i before ( vec_len [u] ( pktbuf_bytes out ) )
    : ~ b sent_any F
    ? || == . c state ( tcp_established ) || == . c state ( tcp_close_wait ) == . c state ( tcp_fin_wait_1 ) {
        : ~ b more T
        ~ more {
            : i inflight ( seq_diff . c snd_nxt . c snd_una )
            : i unsent ( __unsent c )
            // Usable window: what the peer allows minus what is
            // already in flight.
            : i usable ? > - . c snd_wnd inflight 0 - . c snd_wnd inflight 0
            : ~ i chunk ? < unsent usable unsent usable
            ? > chunk . c mss { = chunk . c mss } {}
            ? <= chunk 0 { = more F } {
                : i off inflight
                ( __emit c out | ( tcp_ack ) ( tcp_psh ) . c snd_nxt . c rcv_nxt . c sndbuf + . c snd_acked off chunk )
                // Start an RTT sample if none is in flight (Karn).
                ? < . c rtt_seq 0 {
                    = . c rtt_seq . c snd_nxt
                    = . c rtt_start now
                } {}
                = . c snd_nxt ( seq_add . c snd_nxt chunk )
                = sent_any T
                ? == . c rtx_deadline 0 { ( __arm_rtx c now ) } {}
            }
        }
    } {}
    // FIN goes out once everything queued has been sent.
    ? && && || . c close_requested . c finish_requested ! . c fin_sent == ( __unsent c ) 0 {
        ? || || == . c state ( tcp_established ) == . c state ( tcp_close_wait ) F {
            ( __emit_empty c out | ( tcp_fin ) ( tcp_ack ) . c snd_nxt . c rcv_nxt )
            = . c fin_sent T
            = . c snd_nxt ( seq_add . c snd_nxt 1 )
            = . c state ? == . c state ( tcp_close_wait ) ( tcp_last_ack ) ( tcp_fin_wait_1 )
            = sent_any T
            ( __arm_rtx c now )
        } {}
    } {}
    ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
}

// Abort the connection through an already-open TcbImpl. Both the
// public abort operation and close-with-unread-data use this path, so
// they cannot drift on the exact RST sequence numbers or terminal state.
@ __tcb_abort * TcbImpl c PktBuf out → v {
    ? || == . c state ( tcp_closed ) == . c state ( tcp_listen_st ) {
        = . c state ( tcp_closed )
        ^
    } {}
    ( __emit_empty c out ( tcp_rst ) . c snd_nxt . c rcv_nxt )
    = . c state ( tcp_closed )
    = . c reset T
}

// Ask for a graceful close. The FIN itself leaves via tcb_pump once
// the send queue drains — a close must never truncate queued data.
// Unread receive data is different: the application has discarded bytes
// the peer was entitled to believe it delivered, so RFC 9293 CLOSE sends
// RST instead of falsely acknowledging an orderly end of stream.
@ tcb_close Tcb c__h i now PktBuf out → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ? > ( vec_len [u] . c rcvbuf ) 0 { ( __tcb_abort c out ) ^ } {}
    = . c close_requested T
    ? == . c state ( tcp_listen_st ) { = . c state ( tcp_closed ) ^ } {}
    ? == . c state ( tcp_syn_sent ) { = . c state ( tcp_closed ) ^ } {}
    : i _n ( __tcb_pump c now out )
}

// Say that no more bytes follow, and go on receiving: the end of one
// direction, where tcb_close ends both. The FIN leaves once the send queue
// drains, and tcb_write takes nothing more meanwhile; what the peer still
// sends is accepted until its own FIN. The owner calls tcb_close or tcb_abort
// when it is done with the connection.
@ tcb_finish Tcb c__h i now PktBuf out → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    = . c finish_requested T
    : i _n ( __tcb_pump c now out )
}

// Abort: send RST and drop the connection.
@ tcb_abort Tcb c__h PktBuf out → v {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ( __tcb_abort c out )
}

// ── timers ──────────────────────────────────────────────────────

// Returns bytes emitted. Drives retransmission, the persist timer and
// the 2MSL wait.
// When does this connection next need attention, in milliseconds from
// `now`, or -1 if it is waiting on the peer alone?
//
// A Tcb keeps three absolute deadlines and `tcb_tick` acts on whichever
// have passed. That is all a scripted test needs, but an event loop
// needs the other direction: with nothing runnable, how long may it
// sleep? Without this it can only poll, which on a guest with one vCPU
// is the difference between idling and burning it. Deadlines already
// past answer 0 — there is work now.
@ tcb_next_timeout Tcb c__h i now → i {
    : i d ( tcb_deadline c__h )
    ^ ? == d 0 -1 ? > d now - d now 0
}

// The earliest of the three, 0 when none is armed: before it `tcb_tick` has
// nothing to do.
@ tcb_deadline Tcb c__h → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    : ~ i d . c rtx_deadline
    ? && != . c probe_deadline 0 || == d 0 < . c probe_deadline d { = d . c probe_deadline } {}
    ? && != . c tw_deadline 0 || == d 0 < . c tw_deadline d { = d . c tw_deadline } {}
    ^ d
}

@ tcb_tick Tcb c__h i now PktBuf out → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    : i before ( vec_len [u] ( pktbuf_bytes out ) )
    // TIME_WAIT expiry
    ? && == . c state ( tcp_time_wait ) && != . c tw_deadline 0 >= now . c tw_deadline {
        = . c state ( tcp_closed )
        = . c tw_deadline 0
        ^ 0
    } {}
    ? . c reset { ^ 0 } {}
    // Zero-window persist probe: one byte beyond the window, which the
    // peer must answer with an ACK carrying its current window. This
    // is what breaks the deadlock when a window update is lost.
    ? && && == . c snd_wnd 0 > ( __unsent c ) 0 && != . c probe_deadline 0 >= now . c probe_deadline {
        : i off ( seq_diff . c snd_nxt . c snd_una )
        ( __emit c out ( tcp_ack ) . c snd_nxt . c rcv_nxt . c sndbuf + . c snd_acked off 1 )
        // Back off the probe interval, but never stop probing.
        = . c rto_ms ? >= * . c rto_ms 2 ( tcp_rto_max_ms ) ( tcp_rto_max_ms ) * . c rto_ms 2
        = . c probe_deadline + now . c rto_ms
        ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
    } {}
    // Retransmission
    ? && != . c rtx_deadline 0 >= now . c rtx_deadline {
        = . c rtx_count + . c rtx_count 1
        ? > . c rtx_count ( tcp_max_rtx ) {
            ( __emit_empty c out ( tcp_rst ) . c snd_nxt . c rcv_nxt )
            = . c state ( tcp_closed )
            = . c reset T
            ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
        } {}
        // Karn: a retransmitted segment yields no RTT sample.
        = . c rtt_seq -1
        // Exponential backoff.
        = . c rto_ms ? >= * . c rto_ms 2 ( tcp_rto_max_ms ) ( tcp_rto_max_ms ) * . c rto_ms 2
        ? == . c state ( tcp_syn_sent ) {
            ( __emit_empty c out ( tcp_syn ) . c iss 0 )
        } {
            ? == . c state ( tcp_syn_rcvd ) {
                ( __emit_empty c out | ( tcp_syn ) ( tcp_ack ) . c iss . c rcv_nxt )
            } {
                : i inflight ( seq_diff . c snd_nxt . c snd_una )
                : i have ( __queued c )
                : i n ? < inflight have inflight have
                ? > n 0 {
                    : i chunk ? > n . c mss . c mss n
                    // Go-back-N: resume from snd_una.
                    ( __emit c out | ( tcp_ack ) ( tcp_psh ) . c snd_una . c rcv_nxt . c sndbuf . c snd_acked chunk )
                    = . c snd_nxt ( seq_add . c snd_una chunk )
                } {
                    ? . c fin_sent {
                        ( __emit_empty c out | ( tcp_fin ) ( tcp_ack ) ( seq_sub . c snd_nxt 1 ) . c rcv_nxt )
                    } {}
                }
            }
        }
        ( __arm_rtx c now )
        ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
    } {}
    ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
}

// ── receive path ────────────────────────────────────────────────

@ __accept_data * TcbImpl c TcpSeg s ( Vec u ) buf → i {
    : i room ( __rcv_available c )
    : i n ? < . s payload_len room . s payload_len room
    ? <= n 0 { ^ 0 } {}
    ( inet_push_range . c rcvbuf buf . s payload_off n )
    = . c rcv_nxt ( seq_add . c rcv_nxt n )
    ^ n
}

// Process an ACK: advance snd_una, release acknowledged bytes, update
// RTT/RTO, and count duplicates for fast retransmit.
// An empty buffer that was large once is given back, so that a connection with
// nothing under way holds little: after a large answer it may be idle for
// hours, or wait out its 2MSL. `last` (nothing will be put there any more):
// one of any size.
@ __give_back ( Vec u ) buf b last → v {
    ? && == ( vec_len [u] buf ) 0 || last > ( vec_cap [u] buf ) 4096 { ( vec_shrink_to_fit [u] buf ) } {}
}

@ __process_ack * TcbImpl c TcpSeg s i now → v {
    : i ack . s ack
    ? ( seq_gt ack . c snd_nxt ) { ^ } {}
    ? ( seq_lt ack . c snd_una ) { ^ } {}
    ? == ack . c snd_una {
        // A pure duplicate ACK — no new data, no window change.
        ? && == . s payload_len 0 == . c snd_wnd << . s window . c rcv_wscale {
            = . c dupacks + . c dupacks 1
            ^
        } {}
        ^
    } {}
    : i acked ( seq_diff ack . c snd_una )
    = . c dupacks 0
    // Release acknowledged bytes from the send buffer. A FIN occupies
    // one sequence number but no buffer byte, so cap by what is there.
    : i have ( __queued c )
    : i drop ? > acked have have acked
    = . c snd_acked + . c snd_acked drop
    // What stays is moved, so they go when they are a quarter of that.
    ? >= * 4 . c snd_acked ( __queued c ) { ( __drop_acked c ) } {}
    = . c snd_una ack
    ? && . c fin_sent ( seq_geq ack . c snd_nxt ) { = . c fin_acked T } {}
    ( __give_back . c sndbuf . c fin_acked )
    // RTT sample (Karn: only when this ACK covers the timed segment
    // and that segment was never retransmitted).
    ? && >= . c rtt_seq 0 ( seq_gt ack . c rtt_seq ) {
        ( __rtt_update c - now . c rtt_start )
        = . c rtt_seq -1
    } {}
    = . c rtx_count 0
    // Everything acknowledged → stop the retransmit timer.
    ? ( seq_geq . c snd_una . c snd_nxt ) {
        = . c rtx_deadline 0
    } { ( __arm_rtx c now ) }
}

@ __update_window * TcbImpl c TcpSeg s → v {
    : i w << . s window . c rcv_wscale
    // RFC 793: only accept a window update from a segment that is not
    // older than the last one used, or the window can go backwards on
    // a reordered ACK and stall the sender.
    // RFC 793 §3.7 SND.WL1/WL2. Note there is deliberately no
    // "wl1 == 0 means uninitialised" sentinel: 0 is a perfectly legal
    // sequence number after a wrap, and such a sentinel would re-enable
    // stale window updates exactly once per 4 GB — the kind of bug that
    // only ever reproduces in production. wl1/wl2 are seeded when the
    // connection synchronises instead.
    ? || ( seq_lt . c snd_wl1 . s seq ) && == . c snd_wl1 . s seq ( seq_leq . c snd_wl2 . s ack ) {
        = . c snd_wnd w
        = . c snd_wl1 . s seq
        = . c snd_wl2 . s ack
    } {}
}

// Feed one parsed segment. `buf` is the buffer it was parsed from.
// Returns bytes emitted into `out`.
@ tcb_input Tcb c__h TcpSeg s ( Vec u ) buf i now PktBuf out → i {
    : *TcbImpl c ( __Tcb_ptr c__h )
    ? ! . s valid { ^ 0 } {}
    : i before ( vec_len [u] ( pktbuf_bytes out ) )
    : b has_rst == & . s flags 4 4
    : b has_syn == & . s flags 2 2
    : b has_ack == & . s flags 16 16
    : b has_fin == & . s flags 1 1

    // ── CLOSED / LISTEN ──
    ? == . c state ( tcp_closed ) { ^ 0 } {}
    ? == . c state ( tcp_listen_st ) {
        ? has_rst { ^ 0 } {}
        // An ACK to a LISTEN socket is bogus — RST it (RFC 793 §3.4).
        // The comment said so; the body assigned a field to itself and
        // returned, so the peer got silence and kept retransmitting into
        // a socket that was never going to answer.
        ? has_ack {
            ( __emit_empty c out ( tcp_rst ) . s ack 0 )
            ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
        } {}
        ? has_syn {
            = . c remote_port . s src_port
            = . c irs . s seq
            = . c rcv_nxt ( seq_add . s seq 1 )
            ( __rcv_seed c )
            = . c rcv_wscale ? >= . s wscale 0 . s wscale 0
            = . c mss ? > . s mss 0 ? < . s mss ( tcp_default_mss ) . s mss ( tcp_default_mss ) ( tcp_fallback_mss )
            = . c snd_una . c iss
            = . c snd_nxt ( seq_add . c iss 1 )
            = . c snd_wnd << . s window . c rcv_wscale
            = . c snd_wl1 . s seq
            = . c snd_wl2 . s ack
            = . c state ( tcp_syn_rcvd )
            ( __emit_empty c out | ( tcp_syn ) ( tcp_ack ) . c iss . c rcv_nxt )
            ( __arm_rtx c now )
            ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
        } {}
        ^ 0
    } {}

    // ── SYN_SENT ──
    ? == . c state ( tcp_syn_sent ) {
        ? has_ack {
            // The ACK must acknowledge exactly our SYN.
            ? || ( seq_leq . s ack . c iss ) ( seq_gt . s ack . c snd_nxt ) {
                ? ! has_rst { ( __emit_empty c out ( tcp_rst ) . s ack 0 ) } {}
                ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
            } {}
        } {}
        ? has_rst {
            ? has_ack { = . c state ( tcp_closed ) = . c reset T } {}
            ^ 0
        } {}
        ? has_syn {
            = . c irs . s seq
            = . c rcv_nxt ( seq_add . s seq 1 )
            ( __rcv_seed c )
            = . c rcv_wscale ? >= . s wscale 0 . s wscale 0
            = . c mss ? > . s mss 0 ? < . s mss ( tcp_default_mss ) . s mss ( tcp_default_mss ) ( tcp_fallback_mss )
            ? has_ack {
                = . c snd_una . s ack
                // Seed the window-update guard before the first update.
                = . c snd_wnd << . s window . c rcv_wscale
                = . c snd_wl1 . s seq
                = . c snd_wl2 . s ack
                = . c state ( tcp_established )
                = . c rtx_deadline 0
                ? && >= . c rtt_seq 0 ( seq_gt . s ack . c rtt_seq ) {
                    ( __rtt_update c - now . c rtt_start )
                    = . c rtt_seq -1
                } {}
                ( __emit_empty c out ( tcp_ack ) . c snd_nxt . c rcv_nxt )
            } {
                // Simultaneous open.
                = . c state ( tcp_syn_rcvd )
                ( __emit_empty c out | ( tcp_syn ) ( tcp_ack ) . c iss . c rcv_nxt )
            }
            ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
        } {}
        ^ 0
    } {}

    // ── all synchronised states: acceptability test first ──
    // A segment outside the receive window is old or forged; the reply
    // is an ACK of what we actually expect, never silence — silence is
    // what turns one lost ACK into a stalled connection.
    : i seglen ( tcpseg_seq_len s )
    : i rcv_available ( __rcv_available c )
    : b acceptable ? == seglen 0 {
        ? == rcv_available 0 { == . s seq . c rcv_nxt } { ( seq_in_window . s seq . c rcv_nxt rcv_available ) }
    } {
        ? == rcv_available 0 { F } {
            || ( seq_in_window . s seq . c rcv_nxt rcv_available )
            ( seq_in_window ( seq_add . s seq - seglen 1 ) . c rcv_nxt rcv_available )
        }
    }
    ? ! acceptable {
        ? ! has_rst { ( __emit_empty c out ( tcp_ack ) . c snd_nxt . c rcv_nxt ) } {}
        ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
    } {}

    ? has_rst {
        = . c state ( tcp_closed )
        = . c reset T
        ^ 0
    } {}

    // A SYN inside the window on an established connection is a
    // protocol violation (or an injection attempt) — reset.
    ? has_syn {
        ( __emit_empty c out ( tcp_rst ) . c snd_nxt . c rcv_nxt )
        = . c state ( tcp_closed )
        = . c reset T
        ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
    } {}

    // close() releases the application's receive side. Data arriving
    // after that point cannot be delivered, including in FIN_WAIT,
    // CLOSING and TIME_WAIT, so acknowledge it with RST rather than an
    // ACK that promises bytes the application will never read.
    ? && . c close_requested > . s payload_len 0 {
        ( __tcb_abort c out )
        ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
    } {}

    ? ! has_ack { ^ 0 } {}

    // SYN_RCVD: the handshake's third segment completes the open.
    ? == . c state ( tcp_syn_rcvd ) {
        ? && ( seq_leq . c snd_una . s ack ) ( seq_leq . s ack . c snd_nxt ) {
            = . c snd_una . s ack
            ( __update_window c s )
            = . c state ( tcp_established )
            = . c rtx_deadline 0
            = . c rtx_count 0
        } {
            ( __emit_empty c out ( tcp_rst ) . s ack 0 )
            ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
        }
    } {
        ( __process_ack c s now )
        ( __update_window c s )
    }

    // FIN_WAIT_1 → FIN_WAIT_2 once our FIN is acknowledged.
    ? && == . c state ( tcp_fin_wait_1 ) . c fin_acked { = . c state ( tcp_fin_wait_2 ) } {}
    ? && == . c state ( tcp_closing ) . c fin_acked {
        = . c state ( tcp_time_wait )
        = . c tw_deadline + now ( tcp_2msl_ms )
    } {}
    ? && == . c state ( tcp_last_ack ) . c fin_acked {
        = . c state ( tcp_closed )
        ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
    } {}

    // ── data ──
    : ~ b need_ack F
    ? > . s payload_len 0 {
        ? == . s seq . c rcv_nxt {
            : i _n ( __accept_data c s buf )
            = need_ack T
        } {
            // Out of order (or a duplicate). v1 keeps no reassembly
            // queue: drop it and ACK rcv_nxt. That duplicate ACK is
            // precisely what triggers the peer's fast retransmit.
            = need_ack T
        }
    } {}

    // ── FIN ──
    // The FIN sits after the payload, so it counts only once every byte
    // before it has been taken — a FIN riding on the last data segment
    // must not cost the peer a retransmission timeout.
    ? && has_fin == ( seq_add . s seq . s payload_len ) . c rcv_nxt {
        = . c fin_rcvd T
        ( __give_back . c rcvbuf T )
        = . c rcv_nxt ( seq_add . c rcv_nxt 1 )
        = need_ack T
        ? == . c state ( tcp_established ) { = . c state ( tcp_close_wait ) } {}
        ? == . c state ( tcp_fin_wait_1 ) {
            = . c state ? . c fin_acked ( tcp_time_wait ) ( tcp_closing )
            ? . c fin_acked { = . c tw_deadline + now ( tcp_2msl_ms ) } {}
        } {}
        ? == . c state ( tcp_fin_wait_2 ) {
            = . c state ( tcp_time_wait )
            = . c tw_deadline + now ( tcp_2msl_ms )
        } {}
    } {}

    // Arm or disarm the persist timer as the peer's window changes.
    ? && == . c snd_wnd 0 > ( __unsent c ) 0 {
        ? == . c probe_deadline 0 { = . c probe_deadline + now . c rto_ms } {}
    } { = . c probe_deadline 0 }

    ? need_ack { ( __emit_empty c out ( tcp_ack ) . c snd_nxt . c rcv_nxt ) } {}

    // Fast retransmit: three duplicate ACKs mean a hole the peer has
    // been staring at for three segments. Do not wait for the RTO.
    ? >= . c dupacks 3 {
        = . c dupacks 0
        : i have ( __queued c )
        ? > have 0 {
            : i chunk ? > have . c mss . c mss have
            ( __emit c out | ( tcp_ack ) ( tcp_psh ) . c snd_una . c rcv_nxt . c sndbuf . c snd_acked chunk )
            ( __arm_rtx c now )
        } {}
    } {}

    : i _p ( __tcb_pump c now out )
    ^ - ( vec_len [u] ( pktbuf_bytes out ) ) before
}
