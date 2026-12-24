// net_tcp.nu — Phase A1b test for stdlib/net/{tcpseg,tcp}.nu.
//
// Two sans-IO TCP connections wired segment-to-segment in memory under
// a scripted clock. Covers the paths that only misbehave after hours
// of real traffic — sequence wraparound, retransmission timeouts,
// zero-window deadlock, TIME_WAIT — in microseconds.
//
// The harness delivers ONE segment at a time and can drop segments on
// demand, which is how loss recovery gets tested without a network.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/net/pktbuf.nu`
$ `stdlib/net/inet.nu`
$ `stdlib/net/ipv4.nu`
$ `stdlib/net/tcpseg.nu`
$ `stdlib/net/tcp.nu`

@ pb s label b v → v { ( nurl_print label ) ( nurl_print ? v `YES\n` `NO\n` ) }

@ ip_c → i { ^ ( ipv4_make 10 0 2 15 ) }

@ ip_s → i { ^ ( ipv4_make 10 0 2 16 ) }

// Deliver segment `idx` of `from` into connection `to`. Returns how
// many bytes `to` emitted in response.
@ hand PktBuf from i idx Tcb to PktBuf reply i now i src_ip i dst_ip → i {
    : i start ( pktbuf_start from idx )
    : i len ( pktbuf_len from idx )
    : TcpSeg sg ( tcpseg_parse ( pktbuf_bytes from ) start len src_ip dst_ip )
    ? ! . sg valid { ^ -1 } {}
    ^ ( tcb_input to sg ( pktbuf_bytes from ) now reply )
}

// Deliver every segment in `from` to `to`, then clear `from`.
@ hand_all PktBuf from Tcb to PktBuf reply i now i src_ip i dst_ip → i {
    : i n ( pktbuf_count from )
    : ~ i k 0
    : ~ i bad 0
    ~ < k n {
        ? < ( hand from k to reply now src_ip dst_ip ) 0 { = bad + bad 1 } {}
        = k + k 1
    }
    ( pktbuf_clear from )
    ^ bad
}

@ main → i {
    // ── sequence arithmetic, including wraparound ────────────────
    ( pb `seq_lt basic: ` ( seq_lt 100 200 ) )
    ( pb `seq_gt basic: ` ( seq_gt 200 100 ) )
    ( pb `seq_lt not reflexive: ` ! ( seq_lt 100 100 ) )
    ( pb `seq_leq reflexive: ` ( seq_leq 100 100 ) )
    // Across the 2^32 wrap: 0xFFFFFFF0 precedes 0x00000010.
    ( pb `wrap: ffffff f0 < 10: ` ( seq_lt 4294967280 16 ) )
    ( pb `wrap: 10 > fffffff0: ` ( seq_gt 16 4294967280 ) )
    ( pb `wrap add crosses zero: ` == ( seq_add 4294967280 32 ) 16 )
    ( pb `wrap diff is small: ` == ( seq_diff 16 4294967280 ) 32 )
    ( pb `wrap diff negative: ` == ( seq_diff 4294967280 16 ) -32 )
    // Half-space boundary: exactly 2^31 apart is "greater" one way.
    ( pb `half-space boundary: ` ( seq_lt 0 2147483647 ) )
    ( pb `beyond half-space flips: ` ( seq_gt 0 2147483649 ) )
    ( pb `in window basic: ` ( seq_in_window 105 100 10 ) )
    ( pb `window excludes end: ` ! ( seq_in_window 110 100 10 ) )
    ( pb `window includes start: ` ( seq_in_window 100 100 10 ) )
    ( pb `zero window holds nothing: ` ! ( seq_in_window 100 100 0 ) )
    ( pb `window wraps: ` ( seq_in_window 5 4294967290 16 ) )

    // ── segment codec ────────────────────────────────────────────
    : ( Vec u ) buf ( vec_new [u] )
    : ( Vec u ) pay ( vec_new [u] )
    ( bytes_extend_str pay `GET / HTTP/1.1` )
    ( tcpseg_push buf ( ip_c ) ( ip_s ) 12345 80 1000 2000 | ( tcp_ack ) ( tcp_psh ) 65535 1460 0 pay 0 14 )
    : TcpSeg ps ( tcpseg_parse buf 0 ( vec_len [u] buf ) ( ip_c ) ( ip_s ) )
    ( pb `segment parses: ` . ps valid )
    ( pb `src port: ` == . ps src_port 12345 )
    ( pb `dst port: ` == . ps dst_port 80 )
    ( pb `seq: ` == . ps seq 1000 )
    ( pb `ack: ` == . ps ack 2000 )
    ( pb `payload len: ` == . ps payload_len 14 )
    ( pb `no options on non-SYN: ` == . ps data_off 20 )
    ( pb `seq_len counts payload: ` == ( tcpseg_seq_len ps ) 14 )
    // Corrupting a payload byte must break the checksum.
    : b _cp ( vec_set [u] buf 25 # u 0 )
    ( pb `corrupt segment rejected: ` ! . ( tcpseg_parse buf 0 ( vec_len [u] buf ) ( ip_c ) ( ip_s ) ) valid )

    // SYN carries MSS + window scale.
    : ( Vec u ) synbuf ( vec_new [u] )
    : ( Vec u ) empty ( vec_new [u] )
    ( tcpseg_push synbuf ( ip_c ) ( ip_s ) 12345 80 5000 0 ( tcp_syn ) 65535 1460 7 empty 0 0 )
    : TcpSeg syn ( tcpseg_parse synbuf 0 ( vec_len [u] synbuf ) ( ip_c ) ( ip_s ) )
    ( pb `SYN parses: ` . syn valid )
    ( pb `SYN carries options: ` == . syn data_off 28 )
    ( pb `MSS option read: ` == . syn mss 1460 )
    ( pb `window scale read: ` == . syn wscale 7 )
    ( pb `SYN occupies 1 seq: ` == ( tcpseg_seq_len syn ) 1 )
    ( pb `absent wscale is -1, not 0: ` == . ps wscale -1 )

    // ── three-way handshake ──────────────────────────────────────
    : Tcb cl ( tcb_new )
    : Tcb sv ( tcb_new )
    : PktBuf oc ( pktbuf_new )
    : PktBuf os ( pktbuf_new )
    ( tcb_listen sv ( ip_s ) 80 )
    ( tcb_set_iss sv 700000 )
    ( tcb_set_remote_ip sv ( ip_c ) )
    ( tcb_connect cl ( ip_c ) 12345 ( ip_s ) 80 100000 0 oc )
    ( pb `client sends one SYN: ` == ( pktbuf_count oc ) 1 )
    ( pb `client is SYN_SENT: ` == ( tcb_state cl ) ( tcp_syn_sent ) )

    : i _h1 ( hand_all oc sv os 1 ( ip_c ) ( ip_s ) )
    ( pb `server is SYN_RCVD: ` == ( tcb_state sv ) ( tcp_syn_rcvd ) )
    ( pb `server sends SYN-ACK: ` == ( pktbuf_count os ) 1 )
    ( pb `server learned client MSS: ` == ( tcb_mss sv ) 1460 )

    : i _h2 ( hand_all os cl oc 2 ( ip_s ) ( ip_c ) )
    ( pb `client is ESTABLISHED: ` ( tcb_is_established cl ) )
    ( pb `client ACKs the SYN-ACK: ` == ( pktbuf_count oc ) 1 )

    : i _h3 ( hand_all oc sv os 3 ( ip_c ) ( ip_s ) )
    ( pb `server is ESTABLISHED: ` ( tcb_is_established sv ) )
    ( pb `handshake produced an RTT sample: ` > ( tcb_srtt cl ) 0 )

    // ── data transfer ────────────────────────────────────────────
    : ( Vec u ) msg ( vec_new [u] )
    ( bytes_extend_str msg `hello from the unikernel` )
    ( pb `write accepts all 24 bytes: ` == ( tcb_write cl msg 0 24 65536 ) 24 )
    : i _p1 ( tcb_pump cl 10 oc )
    ( pb `one data segment emitted: ` == ( pktbuf_count oc ) 1 )
    : i _d1 ( hand_all oc sv os 10 ( ip_c ) ( ip_s ) )
    ( pb `server queued 24 bytes: ` == ( tcb_recv_queue_len sv ) 24 )
    : ( Vec u ) got ( vec_new [u] )
    ( pb `read drains 24: ` == ( tcb_read sv got 100 ) 24 )
    ( pb `receive queue now empty: ` == ( tcb_recv_queue_len sv ) 0 )
    : ~ b same T
    : ~ i k 0
    ~ < k 24 {
        : i a ?? ( vec_get [u] got k ) { T x → # i x F → -1 }
        : i b ?? ( vec_get [u] msg k ) { T x → # i x F → -2 }
        ? != a b { = same F } {}
        = k + k 1
    }
    ( pb `bytes arrive intact: ` same )
    // The server's ACK releases the client's send buffer.
    : i _a1 ( hand_all os cl oc 12 ( ip_s ) ( ip_c ) )
    ( pb `client send queue drained by ACK: ` == ( tcb_send_queue_len cl ) 0 )
    ( pb `retransmit timer disarmed: ` == ( tcb_rtx_deadline cl ) 0 )

    // ── retransmission after loss ────────────────────────────────
    ( pb `write 10 more: ` == ( tcb_write cl msg 0 10 65536 ) 10 )
    : i _p2 ( tcb_pump cl 100 oc )
    ( pb `data segment emitted: ` == ( pktbuf_count oc ) 1 )
    ( pb `rtx timer armed on send: ` > ( tcb_rtx_deadline cl ) 0 )
    // DROP it: clear the buffer without delivering.
    ( pktbuf_clear oc )
    // Bind the timing to the connection's own RTO — a hard-coded
    // millisecond here would only be testing the test's guess about
    // Jacobson's estimator, not the retransmit logic.
    : i deadline ( tcb_rtx_deadline cl )
    : i rto_before ( tcb_rto_ms cl )
    : i srtt_before_loss ( tcb_srtt cl )
    ( pb `nothing retransmits before RTO: ` == ( tcb_tick cl - deadline 1 oc ) 0 )
    : i rtx ( tcb_tick cl deadline oc )
    ( pb `RTO fires a retransmit: ` > rtx 0 )
    ( pb `retransmit count incremented: ` == ( tcb_rtx_count cl ) 1 )
    ( pb `RTO doubled on backoff: ` == ( tcb_rto_ms cl ) * rto_before 2 )
    ( pb `RTO respects the 200ms floor: ` >= rto_before ( tcp_rto_min_ms ) )
    // This time let it through.
    : i _d2 ( hand_all oc sv os deadline ( ip_c ) ( ip_s ) )
    ( pb `server got the retransmitted data: ` == ( tcb_recv_queue_len sv ) 10 )
    : i _a2 ( hand_all os cl oc deadline ( ip_s ) ( ip_c ) )
    ( pb `client queue drained after recovery: ` == ( tcb_send_queue_len cl ) 0 )
    ( pb `rtx count reset by good ACK: ` == ( tcb_rtx_count cl ) 0 )
    : i _dr ( tcb_read sv got 100 )

    // Karn's rule: the ACK that finally arrives after a retransmit
    // must NOT feed the RTT estimator — its timing is ambiguous (was
    // it the original or the copy that got through?). Sampling it
    // inflates SRTT without bound on a lossy path.
    ( pb `retransmit cleared the RTT sample: ` == ( tcb_rtt_seq cl ) -1 )
    ( pb `SRTT unchanged by ambiguous ACK: ` == ( tcb_srtt cl ) srtt_before_loss )

    // ── zero window → persist probe ──────────────────────────────
    // Force the peer's advertised window to zero, then queue data: it
    // must not be sent, and a probe must eventually go out.
    ( tcb_set_snd_wnd cl 0 )
    ( pb `write while window is zero: ` == ( tcb_write cl msg 0 8 65536 ) 8 )
    ( pktbuf_clear oc )
    : i _p3 ( tcb_pump cl 3000 oc )
    ( pb `zero window blocks transmission: ` == ( pktbuf_count oc ) 0 )
    ( tcb_set_probe_deadline cl 3500 )
    : i probe ( tcb_tick cl 3600 oc )
    ( pb `persist timer emits a probe: ` > probe 0 )
    ( pb `probe is exactly one byte: ` == ( tcpseg_seq_len ( tcpseg_parse ( pktbuf_bytes oc ) ( pktbuf_start oc 0 ) ( pktbuf_len oc 0 ) ( ip_c ) ( ip_s ) ) ) 1 )
    ( pb `probe interval backs off: ` > ( tcb_probe_deadline cl ) 3600 )
    ( pktbuf_clear oc )
    // Window reopens → the queued data flows.
    ( tcb_set_snd_wnd cl 65535 )
    : i _p4 ( tcb_pump cl 4000 oc )
    ( pb `reopened window releases data: ` == ( pktbuf_count oc ) 1 )

    // ── out-of-window segment is ACKed, not swallowed ────────────
    : ( Vec u ) oldbuf ( vec_new [u] )
    ( tcpseg_push oldbuf ( ip_s ) ( ip_c ) 80 12345 ( seq_sub ( tcb_rcv_nxt cl ) 5000 ) ( tcb_snd_nxt cl ) ( tcp_ack ) 65535 0 0 empty 0 0 )
    : TcpSeg oldseg ( tcpseg_parse oldbuf 0 ( vec_len [u] oldbuf ) ( ip_s ) ( ip_c ) )
    ( pktbuf_clear oc )
    : i oldn ( tcb_input cl oldseg oldbuf 5000 oc )
    ( pb `stale segment answered with an ACK: ` > oldn 0 )
    ( pb `stale segment did not close us: ` ( tcb_is_established cl ) )

    // ── RST on an ESTABLISHED connection ─────────────────────────
    // Distinct code path from the SYN_SENT reset above: this one goes
    // through the synchronised-state handler.
    : ( Vec u ) rst2 ( vec_new [u] )
    ( tcpseg_push rst2 ( ip_s ) ( ip_c ) 80 12345 ( tcb_rcv_nxt cl ) ( tcb_snd_nxt cl ) | ( tcp_rst ) ( tcp_ack ) 0 0 0 empty 0 0 )
    : TcpSeg rseg2 ( tcpseg_parse rst2 0 ( vec_len [u] rst2 ) ( ip_s ) ( ip_c ) )
    ( pb `established connection is up before RST: ` ( tcb_is_established cl ) )
    ( pktbuf_clear oc )
    : i _rs ( tcb_input cl rseg2 rst2 5100 oc )
    ( pb `in-window RST tears it down: ` ( tcb_is_closed cl ) )
    ( pb `RST is not answered with a segment: ` == ( pktbuf_count oc ) 0 )

    // ── malformed TCP option must not hang the parser ────────────
    // A length byte below 2 does not advance the option cursor. A
    // parser that trusts it loops forever on a hostile SYN — a remote
    // hang, reachable before any connection exists.
    : ( Vec u ) badopt ( vec_new [u] )
    ( tcpseg_push badopt ( ip_c ) ( ip_s ) 12345 80 5000 0 ( tcp_syn ) 65535 1460 3 empty 0 0 )
    : b _o1 ( vec_set [u] badopt 20 # u 2 )  // kind = MSS
    : b _o2 ( vec_set [u] badopt 21 # u 0 )  // length = 0 → must stop
    // recompute the checksum so this is an OPTION test, not a
    // checksum test
    : b _o3 ( vec_set [u] badopt 16 # u 0 )
    : b _o4 ( vec_set [u] badopt 17 # u 0 )
    : i bs ( inet_sum_add ( ip4_pseudo_sum ( ip_c ) ( ip_s ) ( ip_proto_tcp ) ( vec_len [u] badopt ) ) badopt 0 ( vec_len [u] badopt ) )
    : i bck ( inet_finish bs )
    : b _o5 ( vec_set [u] badopt 16 # u & >> bck 8 255 )
    : b _o6 ( vec_set [u] badopt 17 # u & bck 255 )
    : TcpSeg bseg ( tcpseg_parse badopt 0 ( vec_len [u] badopt ) ( ip_c ) ( ip_s ) )
    ( pb `zero-length option terminates the walk: ` && . bseg valid == . bseg mss 0 )

    // ── stale window update must not shrink the window ───────────
    // A reordered ACK carrying an old, smaller window would otherwise
    // stall the sender permanently (RFC 793 SND.WL1/WL2 rule).
    : Tcb w ( tcb_new )
    : PktBuf ow ( pktbuf_new )
    : Tcb wp ( tcb_new )
    : PktBuf owp ( pktbuf_new )
    ( tcb_listen wp ( ip_s ) 80 )
    ( tcb_set_iss wp 950000 )
    ( tcb_set_remote_ip wp ( ip_c ) )
    ( tcb_connect w ( ip_c ) 8888 ( ip_s ) 80 250000 0 ow )
    : i _w1 ( hand_all ow wp owp 1 ( ip_c ) ( ip_s ) )
    : i _w2 ( hand_all owp w ow 2 ( ip_s ) ( ip_c ) )
    : i _w3 ( hand_all ow wp owp 3 ( ip_c ) ( ip_s ) )
    // Fresh window update: large.
    : ( Vec u ) big ( vec_new [u] )
    ( tcpseg_push big ( ip_s ) ( ip_c ) 80 8888 ( tcb_rcv_nxt w ) ( tcb_snd_nxt w ) ( tcp_ack ) 60000 0 0 empty 0 0 )
    : i _wb ( tcb_input w ( tcpseg_parse big 0 ( vec_len [u] big ) ( ip_s ) ( ip_c ) ) big 10 ow )
    ( pb `window update applied: ` == ( tcb_snd_wnd w ) 60000 )
    // Now a STALE segment (older seq, older ack) advertising a tiny
    // window arrives late. It must be ignored for window purposes.
    : ( Vec u ) stale ( vec_new [u] )
    // NOTE: seq must equal rcv_nxt so the segment is *acceptable* —
    // otherwise it is rejected before the window rule is ever reached
    // and this would test nothing. What makes it stale is the older ACK.
    ( tcpseg_push stale ( ip_s ) ( ip_c ) 80 8888 ( tcb_rcv_nxt w ) ( seq_sub ( tcb_snd_nxt w ) 1 ) ( tcp_ack ) 1 0 0 empty 0 0 )
    : i _ws ( tcb_input w ( tcpseg_parse stale 0 ( vec_len [u] stale ) ( ip_s ) ( ip_c ) ) stale 11 ow )
    ( pb `stale ACK does not shrink the window: ` == ( tcb_snd_wnd w ) 60000 )
    ( tcb_free w ) ( tcb_free wp ) ( pktbuf_free ow ) ( pktbuf_free owp )
    ( vec_free [u] big ) ( vec_free [u] stale )

    // ── receive-window back-pressure and reopening ──────────────
    // A peer may queue at most the advertised receive capacity. Once
    // the application has drained a silly-window-safe amount (one MSS
    // here), a window-update ACK carries the reopened capacity back and
    // the remaining byte can move.
    : Tcb fc ( tcb_new )
    : Tcb fr ( tcb_new )
    : PktBuf ofc ( pktbuf_new )
    : PktBuf ofr ( pktbuf_new )
    ( tcb_listen fr ( ip_s ) 80 )
    ( tcb_set_iss fr 975000 )
    ( tcb_set_remote_ip fr ( ip_c ) )
    ( tcb_connect fc ( ip_c ) 9999 ( ip_s ) 80 275000 0 ofc )
    : i _fc1 ( hand_all ofc fr ofr 1 ( ip_c ) ( ip_s ) )
    : i _fc2 ( hand_all ofr fc ofc 2 ( ip_s ) ( ip_c ) )
    : i _fc3 ( hand_all ofc fr ofr 3 ( ip_c ) ( ip_s ) )
    : ( Vec u ) fill ( vec_with_cap [u] 65536 )
    : ~ i fi 0
    ~ < fi 65536 { ( vec_push [u] fill # u & fi 255 ) = fi + fi 1 }
    ( pb `full-window write queues one byte beyond capacity: ` == ( tcb_write fc fill 0 65536 65536 ) 65536 )
    : i _fcp ( tcb_pump fc 20 ofc )
    : i _fcd ( hand_all ofc fr ofr 20 ( ip_c ) ( ip_s ) )
    ( pb `receive queue stops at its advertised capacity: ` == ( tcb_recv_queue_len fr ) ( tcb_rcv_wnd fr ) )
    : i _fca ( hand_all ofr fc ofc 21 ( ip_s ) ( ip_c ) )
    ( pb `sender sees a zero window with one byte pending: ` && == ( tcb_snd_wnd fc ) 0 == ( tcb_send_queue_len fc ) 1 )
    : ( Vec u ) drained ( vec_new [u] )
    : i _fcr ( tcb_read fr drained 32 )
    ( pb `a small read keeps the zero window shut: ` && ! ( tcb_window_update_due fr ) == ( tcb_window_update fr ofr ) 0 )
    : i _fcr2 ( tcb_read fr drained ( tcb_mss fr ) )
    ( pb `an MSS of reopened space is due: ` ( tcb_window_update_due fr ) )
    : i _fcw ( tcb_window_update fr ofr )
    ( pb `and leaves as one window update: ` == ( pktbuf_count ofr ) 1 )
    : i _fca2 ( hand_all ofr fc ofc 30 ( ip_s ) ( ip_c ) )
    : i _fcp2 ( hand_all ofc fr ofr 31 ( ip_c ) ( ip_s ) )
    : i _fca3 ( hand_all ofr fc ofc 32 ( ip_s ) ( ip_c ) )
    ( pb `window update releases the pending byte: ` && > ( tcb_snd_wnd fc ) 0 == ( tcb_send_queue_len fc ) 0 )
    // A FIN riding on the last data segment is taken together with it,
    // not dropped to be retransmitted after an RTO.
    : ( Vec u ) finpay ( vec_new [u] )
    ( bytes_extend_str finpay `bye!` )
    : ( Vec u ) finbuf ( vec_new [u] )
    : i fin_seq ( tcb_rcv_nxt fr )
    : i fin_q ( tcb_recv_queue_len fr )
    ( tcpseg_push finbuf ( ip_c ) ( ip_s ) 9999 80 fin_seq ( tcb_snd_nxt fr ) | | ( tcp_ack ) ( tcp_psh ) ( tcp_fin ) 65535 0 0 finpay 0 4 )
    : TcpSeg finseg ( tcpseg_parse finbuf 0 ( vec_len [u] finbuf ) ( ip_c ) ( ip_s ) )
    ( pktbuf_clear ofr )
    : i _fin ( tcb_input fr finseg finbuf 40 ofr )
    ( pb `data+FIN queues the data: ` == ( tcb_recv_queue_len fr ) + fin_q 4 )
    ( pb `and takes the FIN: ` && ( tcb_fin_rcvd fr ) == ( tcb_state fr ) ( tcp_close_wait ) )
    ( pb `acknowledging both: ` == ( tcb_rcv_nxt fr ) ( seq_add fin_seq 5 ) )
    ( tcb_free fc ) ( tcb_free fr ) ( pktbuf_free ofc ) ( pktbuf_free ofr )
    ( vec_free [u] fill ) ( vec_free [u] drained )

    // ── graceful close: FIN → TIME_WAIT → CLOSED ────────────────
    : Tcb a ( tcb_new )
    : Tcb b ( tcb_new )
    : PktBuf oa ( pktbuf_new )
    : PktBuf ob ( pktbuf_new )
    ( tcb_listen b ( ip_s ) 80 )
    ( tcb_set_iss b 900000 )
    ( tcb_set_remote_ip b ( ip_c ) )
    ( tcb_connect a ( ip_c ) 5555 ( ip_s ) 80 200000 0 oa )
    : i _c1 ( hand_all oa b ob 1 ( ip_c ) ( ip_s ) )
    : i _c2 ( hand_all ob a oa 2 ( ip_s ) ( ip_c ) )
    : i _c3 ( hand_all oa b ob 3 ( ip_c ) ( ip_s ) )
    ( pb `second pair established: ` && ( tcb_is_established a ) ( tcb_is_established b ) )

    ( pktbuf_clear oa ) ( pktbuf_clear ob )
    ( tcb_close a 100 oa )
    ( pb `active close sends FIN: ` == ( pktbuf_count oa ) 1 )
    ( pb `closer is FIN_WAIT_1: ` == ( tcb_state a ) ( tcp_fin_wait_1 ) )
    : i _f1 ( hand_all oa b ob 100 ( ip_c ) ( ip_s ) )
    ( pb `peer is CLOSE_WAIT: ` == ( tcb_state b ) ( tcp_close_wait ) )
    ( pb `peer saw the FIN: ` ( tcb_fin_rcvd b ) )
    : i _f2 ( hand_all ob a oa 100 ( ip_s ) ( ip_c ) )
    ( pb `closer is FIN_WAIT_2: ` == ( tcb_state a ) ( tcp_fin_wait_2 ) )
    ( pktbuf_clear ob )
    ( tcb_close b 200 ob )
    ( pb `peer sends its FIN: ` == ( pktbuf_count ob ) 1 )
    ( pb `peer is LAST_ACK: ` == ( tcb_state b ) ( tcp_last_ack ) )
    : i _f3 ( hand_all ob a oa 200 ( ip_s ) ( ip_c ) )
    ( pb `closer is TIME_WAIT: ` == ( tcb_state a ) ( tcp_time_wait ) )
    : i _f4 ( hand_all oa b ob 200 ( ip_c ) ( ip_s ) )
    ( pb `peer is CLOSED: ` == ( tcb_state b ) ( tcp_closed ) )
    // TIME_WAIT must persist for 2MSL, then reap itself.
    : i _t1 ( tcb_tick a 210 oa )
    ( pb `TIME_WAIT holds before 2MSL: ` == ( tcb_state a ) ( tcp_time_wait ) )
    : i _t2 ( tcb_tick a 40000 oa )
    ( pb `TIME_WAIT expires after 2MSL: ` == ( tcb_state a ) ( tcp_closed ) )

    // ── the end of one direction ─────────────────────────────────
    // `h` has said all it has to; `j` answers, and only then ends too.
    : Tcb h ( tcb_new )
    : Tcb j ( tcb_new )
    : PktBuf oh ( pktbuf_new )
    : PktBuf oj ( pktbuf_new )
    ( tcb_listen j ( ip_s ) 81 )
    ( tcb_set_remote_ip j ( ip_c ) )
    ( tcb_set_remote_port j 5555 )
    ( tcb_connect h ( ip_c ) 5555 ( ip_s ) 81 500000 0 oh )
    : i _h1 ( hand_all oh j oj 1 ( ip_c ) ( ip_s ) )
    : i _h2 ( hand_all oj h oh 2 ( ip_s ) ( ip_c ) )
    : i _h3 ( hand_all oh j oj 3 ( ip_c ) ( ip_s ) )
    : ( Vec u ) words ( bytes_from_str `the answer` )
    ( tcb_write h words 0 3 1000 )
    ( tcb_finish h 10 oh )
    ( pb `finish sends what is queued, then FIN: ` & == ( tcb_state h ) ( tcp_fin_wait_1 ) == ( pktbuf_count oh ) 2 )
    : i _h4 ( hand_all oh j oj 11 ( ip_c ) ( ip_s ) )
    ( pb `peer has it and the end: ` & == ( tcb_recv_queue_len j ) 3 ( tcb_fin_rcvd j ) )
    ( tcb_write j words 0 10 1000 )
    : i _h5 ( tcb_pump j 12 oj )
    : i _h6 ( hand_all oj h oh 13 ( ip_s ) ( ip_c ) )
    : ( Vec u ) answer ( vec_new [u] )
    ( tcb_read h answer 100 )
    ( pb `the answer still arrives: ` & ! ( tcb_was_reset h ) ( bytes_eq answer words ) )
    : ( Vec u ) heard ( vec_new [u] )
    ( tcb_read j heard 100 )
    : i _h7 ( hand_all oh j oj 14 ( ip_c ) ( ip_s ) )
    ( tcb_close j 15 oj )
    : i _h8 ( hand_all oj h oh 16 ( ip_s ) ( ip_c ) )
    : i _h9 ( hand_all oh j oj 17 ( ip_c ) ( ip_s ) )
    ( pb `both ends are over: ` & == ( tcb_state h ) ( tcp_time_wait ) == ( tcb_state j ) ( tcp_closed ) )

    // More is queued than the peer has room for, so the FIN waits; nothing
    // gets in ahead of it.
    : Tcb w ( tcb_new )
    : Tcb x ( tcb_new )
    ( pktbuf_clear oh )
    ( pktbuf_clear oj )
    ( tcb_listen x ( ip_s ) 82 )
    ( tcb_set_remote_ip x ( ip_c ) )
    ( tcb_set_remote_port x 5556 )
    ( tcb_connect w ( ip_c ) 5556 ( ip_s ) 82 600000 0 oh )
    : i _w1 ( hand_all oh x oj 1 ( ip_c ) ( ip_s ) )
    : i _w2 ( hand_all oj w oh 2 ( ip_s ) ( ip_c ) )
    : i _w3 ( hand_all oh x oj 3 ( ip_c ) ( ip_s ) )
    : i much ( tcb_write w ( vec_zeroed [u] 400000 ) 0 400000 400000 )
    ( tcb_finish w 10 oh )
    ( pb `the end waits for what is queued: ` & == much 400000 == ( tcb_state w ) ( tcp_established ) )
    ( pb `and nothing is queued behind it: ` == ( tcb_write w words 0 3 800000 ) 0 )

    // ── RST tears the connection down ────────────────────────────
    : Tcb r ( tcb_new )
    : PktBuf orr ( pktbuf_new )
    ( tcb_connect r ( ip_c ) 6666 ( ip_s ) 80 300000 0 orr )
    : ( Vec u ) rstbuf ( vec_new [u] )
    ( tcpseg_push rstbuf ( ip_s ) ( ip_c ) 80 6666 0 ( seq_add 300000 1 ) | ( tcp_rst ) ( tcp_ack ) 0 0 0 empty 0 0 )
    : TcpSeg rseg ( tcpseg_parse rstbuf 0 ( vec_len [u] rstbuf ) ( ip_s ) ( ip_c ) )
    : i _r1 ( tcb_input r rseg rstbuf 10 orr )
    ( pb `RST to SYN_SENT closes it: ` ( tcb_is_closed r ) )

    // ── give-up: endless retransmits eventually reset ────────────
    : Tcb g ( tcb_new )
    : PktBuf og ( pktbuf_new )
    ( tcb_connect g ( ip_c ) 7777 ( ip_s ) 80 400000 0 og )
    : ~ i t 1000
    : ~ i guard 0
    ~ && ! ( tcb_is_closed g ) < guard 40 {
        : i _tk ( tcb_tick g t og )
        = t + t 120000
        = guard + guard 1
    }
    ( pb `unanswered SYN gives up eventually: ` ( tcb_is_closed g ) )
    ( pb `gave up within max retries: ` <= ( tcb_rtx_count g ) + ( tcp_max_rtx ) 1 )

    ( tcb_free cl ) ( tcb_free sv ) ( tcb_free a ) ( tcb_free b )
    ( tcb_free r ) ( tcb_free g )
    ( pktbuf_free oc ) ( pktbuf_free os ) ( pktbuf_free oa )
    ( pktbuf_free ob ) ( pktbuf_free orr ) ( pktbuf_free og )
    ( vec_free [u] buf ) ( vec_free [u] pay ) ( vec_free [u] synbuf )
    ( vec_free [u] empty ) ( vec_free [u] msg ) ( vec_free [u] got )
    ( vec_free [u] oldbuf ) ( vec_free [u] rstbuf )
    ( vec_free [u] rst2 ) ( vec_free [u] badopt )
    ^ 0
}
