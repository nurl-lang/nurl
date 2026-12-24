// net_socket.nu — Phase A4.1: BSD socket semantics over the sans-IO
// stack, with no operating system anywhere in the picture.
//
// One address space, one stack, one loopback "device" — the frames a
// stack emits are the frames it receives, which is all 127.0.0.1 ever
// was. A server and a client live in the same fd table and talk to
// each other through real Ethernet frames with real checksums, under a
// clock the test supplies.
//
// What is asserted is what this layer owns and the layers below do
// not:
//
//   * the fd table: small integers, an out-of-band error per fd, and
//     an operation on a closed fd refused rather than misdirected;
//   * bind semantics — an ephemeral port that can be read back, and a
//     second listener on a taken port refused with ADDRINUSE;
//   * the errno seam: `again` for "not yet", 0 from read for the end
//     of the stream, `closed` for a peer that reset;
//   * readiness, answered without performing the operation, and
//     answering TRUE for a dead fd so a waiter wakes to find out;
//   * that nothing is queued behind ARP — the SYN waits for TCP's own
//     retransmit timer — and that seeding our own address removes that
//     wait entirely;
//   * the end of one direction: the other goes on, and what was sent
//     before the end is read even when the connection is over.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/net/pktbuf.nu`
$ `stdlib/net/inet.nu`
$ `stdlib/net/eth.nu`
$ `stdlib/net/ipv4.nu`
$ `stdlib/net/arp.nu`
$ `stdlib/net/icmp.nu`
$ `stdlib/net/udp4.nu`
$ `stdlib/net/stack.nu`
$ `stdlib/net/tcpseg.nu`
$ `stdlib/net/tcp.nu`
$ `stdlib/net/tcpstack.nu`
$ `stdlib/net/socket.nu`

@ lo_mac → i { ^ 2199023255553 }  // 02:00:00:00:00:01

@ lo_ip → i { ^ ( ipv4_make 127 0 0 1 ) }

@ lo_mask → i { ^ ( ipv4_make 255 0 0 0 ) }

: ~ i g_fail 0

@ pb s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `ok` `FAIL` )
    ( nurl_print `\n` )
    ? ! ok { = g_fail + g_fail 1 } {}
}

// Run the loopback until the stack has nothing more to say, or
// `rounds` is up. This is the whole event loop of a single-threaded
// driver: deliver what is queued, then deliver what that produced.
@ pump SockTab st i now i rounds → i {
    : ~ i total 0
    : ~ i k 0
    ~ && < k rounds > ( sock_pending_frames st ) 0 {
        = total + total ( sock_loopback st now )
        = k + k 1
    }
    ^ total
}

@ again → i { ^ - 0 ( sock_err_again ) }

// How many connections the stack keeps, of the first few it can have.
@ kept TcpStack ts → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k 8 {
        : ~ i gen 1
        ~ < gen 8 { ? ( tstack_conn_live ts k gen ) { = n + n 1 } {} = gen + gen 1 }
        = k + k 1
    }
    ^ n
}

// The end of one direction: said by one side, then by both. A stack of its
// own, whose clock runs far ahead.
@ one_direction → v {
    : NetStack net ( stack_new ( lo_mac ) ( lo_ip ) ( lo_mask ) 0 )
    : TcpStack ts ( tstack_new net 1000 )
    : SockTab st ( sock_new ts ( lo_ip ) )
    : i l0 ( sock_listen st 0 0 4 )
    : i lp ( sock_local_port st l0 )
    : ( Vec u ) req ( bytes_from_str `GET /` )
    : i c7 ( sock_connect st ( lo_ip ) lp 0 3000 )
    ( pb `a connection that is not up has no end to say: ` ! ( sock_finish st c7 3000 ) )
    ( pump st 3000 8 )
    ( sock_tick st 4500 )
    ( pump st 4500 12 )
    : i s7 ( sock_accept st l0 )
    ( sock_write st c7 req 0 4 4510 )
    ( pb `the client says that nothing follows: ` ( sock_finish st c7 4510 ) )
    ( pb `a write after that fails, and not with "again": ` == ( sock_write st c7 req 0 4 4510 ) - 0 ( sock_err_write ) )
    ( pb `and one that waits to write is told: ` ( sock_writable st c7 ) )
    ( pump st 4510 12 )
    : ( Vec u ) half ( vec_new [u] )
    ( pb `the server reads what came before the end: ` == ( sock_read st s7 half 64 4510 ) 4 )
    ( pb `then the end: ` == ( sock_read st s7 half 64 4510 ) 0 )
    // An answer of several windows, with the clock standing still: no timer
    // helps out, the reader's own segments have to reopen the window.
    : ( Vec u ) long ( vec_zeroed [u] 200000 )
    : ( Vec u ) heard ( vec_new [u] )
    : ~ i told 0
    : ~ i round 0
    ~ & < round 400 < ( vec_len [u] heard ) 200000 {
        : i w ( sock_write st s7 long told - 200000 told 4520 )
        ? > w 0 { = told + told w } {}
        ( pump st 4520 200 )
        : i _r ( sock_read st c7 heard 200000 4520 )
        ( pump st 4520 200 )
        = round + round 1
    }
    ( pb `the client still reads a long answer, and waits for no timer: ` == ( vec_len [u] heard ) 200000 )
    ( pb `the server ends its side, too: ` ( sock_finish st s7 4530 ) )
    ( pump st 4530 12 )
    ( pb `the client reads that end: ` == ( sock_read st c7 heard 64 4530 ) 0 )
    ( sock_tick st 900000 )
    ( pb `and still does when the connection is long over: ` && == ( sock_read st c7 heard 64 900000 ) 0 == ( sock_status st c7 ) ( sock_conn_ready ) )
    ( sock_close st c7 900000 )
    ( sock_close st s7 900000 )

    // Both ends said before anybody has read: what was sent is not lost.
    : i c8 ( sock_connect st ( lo_ip ) lp 0 1000000 )
    ( pump st 1000000 8 )
    ( sock_tick st 1001100 )
    ( pump st 1001100 12 )
    : i s8 ( sock_accept st l0 )
    ( sock_write st c8 req 0 4 1001100 )
    ( sock_finish st c8 1001100 )
    ( pump st 1001100 12 )
    ( sock_finish st s8 1001100 )
    ( pump st 1001100 12 )
    ( pb `the server's connection is over: ` == ( sock_state st s8 ) ( tcp_closed ) )
    ( pb `it has no end to say any more: ` ! ( sock_finish st s8 1001100 ) )
    ( pb `what the client sent is still there: ` == ( sock_read st s8 half 64 1001100 ) 4 )
    ( pb `and its end behind it: ` == ( sock_read st s8 half 64 1001100 ) 0 )
    ( sock_tick st 2000000 )
    ( pb `a connection that is over wakes nobody: ` == ( sock_next_timeout st 2000000 ) -1 )
    // The next one from the same port is found by its segments, this one not.
    : i again ( tstack_connect ts ( lo_ip ) lp ( sock_local_port st c8 ) 2000000 ( sock_out st ) )
    ( pb `and is not in the way of the next: ` >= again 0 )
    ( pump st 2000000 8 )
    ( sock_tick st 2001100 )
    ( pump st 2001100 12 )
    ( pb `which is established: ` == ( tstack_conn_state ts again ) ( tcp_established ) )
    ( tstack_abort ts again 2001100 ( sock_out st ) )
    ( pump st 2001100 12 )
    ( sock_close st c8 2001200 )
    ( sock_close st s8 2001200 )
    ( pb `once both have closed, no connection is kept: ` == ( kept ts ) 0 )

    // Closed while the stack still waits for stray segments: nobody is left
    // to read, so the connection goes when the wait is over.
    : i c9 ( sock_connect st ( lo_ip ) lp 0 2002000 )
    ( pump st 2002000 8 )
    ( sock_tick st 2003100 )
    ( pump st 2003100 12 )
    : i s9 ( sock_accept st l0 )
    ( sock_finish st c9 2003100 )
    ( pump st 2003100 12 )
    ( sock_finish st s9 2003100 )
    ( pump st 2003100 12 )
    ( pb `the side that ended first waits: ` == ( sock_state st c9 ) ( tcp_time_wait ) )
    ( sock_close st c9 2003200 )
    ( sock_close st s9 2003200 )
    ( pb `only that wait keeps a connection: ` == ( kept ts ) 1 )
    ( sock_tick st 2900000 )
    ( pb `and when it is over, none is kept: ` == ( kept ts ) 0 )
    ( sock_close st l0 2900000 )
    ( pb `and no socket is left: ` == ( sock_open_count st ) 0 )
}

@ main → i {
    : NetStack net ( stack_new ( lo_mac ) ( lo_ip ) ( lo_mask ) 0 )
    : TcpStack ts ( tstack_new net 1000 )
    : SockTab st ( sock_new ts ( lo_ip ) )
    : ( Vec u ) scratch ( vec_new [u] )

    // ── bind ─────────────────────────────────────────────────────
    : i l0 ( sock_listen st 0 0 4 )
    : i lp ( sock_local_port st l0 )
    ( pb `an ephemeral bind picks a port: ` > lp 0 )
    ( pb `and reports no error: ` == 0 ( sock_err st l0 ) )
    ( pb `the fd is a listener: ` == ( sock_kind st l0 ) ( sock_kind_listener ) )

    : i dup ( sock_listen st 0 lp 4 )
    ( pb `a second listener on that port is refused: ` == ( sock_err st dup ) ( sock_err_addr_in_use ) )
    ( sock_close st dup 0 )

    : i bad ( sock_listen st 0 70000 4 )
    ( pb `an impossible port is a bind error: ` == ( sock_err st bad ) ( sock_err_bind ) )
    ( sock_close st bad 0 )

    ( pb `accept with nothing pending says "again": ` == ( sock_accept st l0 ) ( again ) )
    ( pb `and the listener is not readable: ` ! ( sock_readable st l0 ) )
    ( pb `a listener is never writable: ` ! ( sock_writable st l0 ) )

    // ── connect: ARP first, and nothing is queued behind it ──────
    : i c ( sock_connect st ( lo_ip ) lp 0 1000 )
    ( pb `connect returns an fd: ` > c 0 )
    ( pb `one frame is out — the ARP request, not the SYN: ` && == 1 ( sock_pending_frames st ) == 42 ( pktbuf_len ( sock_out st ) 0 ) )
    ( pb `the connection is pending: ` == ( sock_status st c ) ( sock_conn_pending ) )
    ( pb `a pending connection is not writable: ` ! ( sock_writable st c ) )
    ( pb `writing to it says "again": ` == ( sock_write st c scratch 0 4 1000 ) ( again ) )

    ( pump st 1000 8 )
    ( pb `ARP resolved against ourselves: ` ?? ( arp_cache_lookup ( stack_arp net ) ( lo_ip ) 1000 ) { T m → == m ( lo_mac ) F → F } )
    ( pb `but the SYN still has not gone: ` == ( sock_status st c ) ( sock_conn_pending ) )
    ( pb `nothing was queued waiting for it: ` == 0 ( sock_pending_frames st ) )

    // TCP's retransmit timer is what sends it — the reason the layer
    // below refuses to grow a second queue with its own drop policy.
    ( sock_tick st 2100 )
    ( pb `the RTO sent the SYN: ` > ( sock_pending_frames st ) 0 )
    ( pump st 2100 12 )
    ( pb `the connection is established: ` == ( sock_status st c ) ( sock_conn_ready ) )
    ( pb `and now it is writable: ` ( sock_writable st c ) )
    ( pb `the listener has something to accept: ` ( sock_readable st l0 ) )

    : i s0 ( sock_accept st l0 )
    ( pb `accept produced a connection fd: ` > s0 0 )
    ( pb `it is a connection, not a listener: ` == ( sock_kind st s0 ) ( sock_kind_conn ) )
    ( pb `the server sees the client's port: ` == ( sock_peer_port st s0 ) ( sock_local_port st c ) )
    ( pb `the client sees the server's port: ` == ( sock_peer_port st c ) lp )
    ( pb `the listener is back to empty: ` == ( sock_accept st l0 ) ( again ) )

    // ── data ─────────────────────────────────────────────────────
    ( pb `a fresh connection has nothing to read: ` == ( sock_read st s0 scratch 8 2990 ) ( again ) )
    ( pb `and is not readable: ` ! ( sock_readable st s0 ) )

    : ( Vec u ) req ( vec_new [u] )
    ( bytes_extend_str req `GET /unikernel HTTP/1.0\r\n\r\n` )
    : i wn ( sock_write st c req 0 ( vec_len [u] req ) 3000 )
    ( pb `the client wrote the whole request: ` == wn ( vec_len [u] req ) )
    ( pump st 3000 12 )
    ( pb `the server can read it: ` ( sock_readable st s0 ) )

    : ( Vec u ) got ( vec_new [u] )
    : i rn ( sock_read st s0 got ( vec_len [u] req ) 3000 )
    ( pb `and reads exactly what was sent: ` && == rn ( vec_len [u] req ) ( bytes_eq got req ) )
    ( pb `after which there is nothing left: ` == ( sock_read st s0 got 8 3000 ) ( again ) )
    ( pb `the send queue drained: ` == 0 ( sock_send_queue st c ) )

    : ( Vec u ) resp ( vec_new [u] )
    ( bytes_extend_str resp `HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\nhi` )
    ( sock_write st s0 resp 0 ( vec_len [u] resp ) 3100 )
    ( pump st 3100 12 )
    : ( Vec u ) got2 ( vec_new [u] )
    : i rn2 ( sock_read st c got2 ( vec_len [u] resp ) 3100 )
    ( pb `the client reads the response: ` && == rn2 ( vec_len [u] resp ) ( bytes_eq got2 resp ) )

    // A short read is a read, not an error: ask for less than is
    // there and the rest stays queued.
    ( sock_write st s0 resp 0 8 3200 )
    ( pump st 3200 12 )
    : ( Vec u ) part ( vec_new [u] )
    ( pb `a short read takes what it asked for: ` == 3 ( sock_read st c part 3 3200 ) )
    ( pb `and the rest is still there: ` == 5 ( sock_read st c part 99 3200 ) )

    // ── end of stream ────────────────────────────────────────────
    ( sock_close st s0 3300 )
    ( pump st 3300 12 )
    ( pb `the client is readable at EOF: ` ( sock_readable st c ) )
    ( pb `read answers 0, which is not an error: ` == 0 ( sock_read st c got2 64 3300 ) )
    ( pb `and keeps answering 0: ` == 0 ( sock_read st c got2 64 3300 ) )
    ( pb `the connection is still alive for writing: ` != ( sock_state st c ) ( tcp_closed ) )
    ( sock_close st c 3400 )
    ( pump st 3400 12 )
    ( pb `an operation on a closed fd is refused: ` == ( sock_read st c got2 8 3400 ) - 0 ( sock_err_other ) )

    // ── a peer that resets ───────────────────────────────────────
    : i c2 ( sock_connect st ( lo_ip ) lp 0 4000 )
    ( pump st 4000 12 )
    ( pb `the second connection is established: ` == ( sock_status st c2 ) ( sock_conn_ready ) )
    : i s2 ( sock_accept st l0 )
    ( pb `and was accepted: ` > s2 0 )

    ( sock_abort st s2 4100 )
    ( pump st 4100 12 )
    ( pb `the reset peer reads as closed: ` == ( sock_read st c2 got2 8 4100 ) - 0 ( sock_err_closed ) )
    ( pb `the error is on the fd too: ` == ( sock_err st c2 ) ( sock_err_closed ) )
    ( pb `a reset connection is readable — the waiter must wake: ` ( sock_readable st c2 ) )
    ( pb `writing to it fails, and not with "again": ` == ( sock_write st c2 req 0 4 4100 ) - 0 ( sock_err_closed ) )
    ( sock_close st c2 4200 )

    // close() with unread receive data is an abort, not an orderly FIN:
    // the discarded bytes must turn into a reset visible to the sender.
    : i c5 ( sock_connect st ( lo_ip ) lp 0 4300 )
    ( pump st 4300 12 )
    : i s5 ( sock_accept st l0 )
    ( pb `unread-close pair is established: ` && == ( sock_status st c5 ) ( sock_conn_ready ) > s5 0 )
    ( sock_write st c5 req 0 4 4310 )
    ( pump st 4310 12 )
    ( pb `the peer has unread data before close: ` ( sock_readable st s5 ) )
    ( sock_close st s5 4320 )
    ( pump st 4320 12 )
    ( pb `close with unread data resets the sender: ` == ( sock_write st c5 req 0 4 4330 ) - 0 ( sock_err_closed ) )
    ( sock_close st c5 4340 )

    // A clean close can send FIN, but payload already in flight may arrive
    // after the fd is gone. That data gets RST rather than an ACK for bytes
    // no application can consume.
    : i c6 ( sock_connect st ( lo_ip ) lp 0 4400 )
    ( pump st 4400 12 )
    : i s6 ( sock_accept st l0 )
    ( pb `post-close-data pair is established: ` && == ( sock_status st c6 ) ( sock_conn_ready ) > s6 0 )
    ( sock_close st s6 4410 )
    ( pb `data can be queued before the FIN reaches its peer: ` == ( sock_write st c6 req 0 4 4410 ) 4 )
    ( pump st 4410 16 )
    ( pb `data arriving after close resets the sender: ` == ( sock_write st c6 req 0 4 4420 ) - 0 ( sock_err_closed ) )
    ( sock_close st c6 4430 )

    // ── backlog, and two connections at once ─────────────────────
    : i c3 ( sock_connect st ( lo_ip ) lp 0 5000 )
    : i c4 ( sock_connect st ( lo_ip ) lp 0 5000 )
    ( pump st 5000 24 )
    ( pb `both connections came up: ` && == ( sock_status st c3 ) ( sock_conn_ready ) == ( sock_status st c4 ) ( sock_conn_ready ) )
    : i s3 ( sock_accept st l0 )
    : i s4 ( sock_accept st l0 )
    ( pb `both were accepted, as distinct fds: ` && && > s3 0 > s4 0 != s3 s4 )
    ( pb `with distinct peer ports: ` != ( sock_peer_port st s3 ) ( sock_peer_port st s4 ) )

    // The four-tuple is what demultiplexes: two connections from the
    // same address to the same port must not cross their streams.
    : ( Vec u ) m3 ( vec_new [u] )
    ( bytes_extend_str m3 `three` )
    : ( Vec u ) m4 ( vec_new [u] )
    ( bytes_extend_str m4 `four` )
    ( sock_write st c3 m3 0 5 5100 )
    ( sock_write st c4 m4 0 4 5100 )
    ( pump st 5100 24 )
    : ( Vec u ) r3 ( vec_new [u] )
    : ( Vec u ) r4 ( vec_new [u] )
    : i n3 ( sock_read st s3 r3 32 5100 )
    : i n4 ( sock_read st s4 r4 32 5100 )
    // s3 and s4 arrived in accept order, which is connect order.
    ( pb `each stream landed on its own connection: ` && && == n3 5 == n4 4 && ( bytes_eq r3 m3 ) ( bytes_eq r4 m4 ) )

    // ── shutdown wakes an accept ─────────────────────────────────
    ( sock_shutdown st l0 )
    ( pb `accept on a shut listener fails rather than waiting: ` == ( sock_accept st l0 ) - 0 ( sock_err_accept ) )
    ( pb `and a shut fd reports itself readable: ` ( sock_readable st l0 ) )

    // ── reference counting ───────────────────────────────────────
    ( sock_ref st s3 )
    ( sock_close st s3 6000 )
    ( pb `a referenced fd survives one close: ` == ( sock_kind st s3 ) ( sock_kind_conn ) )
    ( sock_close st s3 6000 )
    ( pb `and is gone after the second: ` == ( sock_kind st s3 ) ( sock_kind_free ) )

    // ── UDP: a mailbox, not a stream ─────────────────────────────
    // Same fd semantics as TCP — ephemeral bind, ADDRINUSE, `again` on
    // an empty mailbox — over a protocol with none of TCP's machinery.
    : i us ( sock_udp_bind st ( lo_ip ) 0 )
    : i uc ( sock_udp_bind st ( lo_ip ) 0 )
    : i usp ( sock_local_port st us )
    ( pb `a UDP bind picks a port: ` && > usp 0 != usp ( sock_local_port st uc ) )
    ( pb `an empty mailbox says "again": ` == ( sock_udp_recv_from st us scratch 64 ) ( again ) )
    ( pb `and is not readable: ` ! ( sock_readable st us ) )
    ( pb `but a datagram socket is always writable: ` ( sock_writable st us ) )
    : i udup ( sock_udp_bind st ( lo_ip ) usp )
    ( pb `a second bind on a taken UDP port is refused: ` == ( sock_err st udup ) ( sock_err_addr_in_use ) )
    ( sock_close st udup 8000 )
    // …and TCP's port space is a different one: the same number is
    // free for a listener.
    : i tsame ( sock_listen st ( lo_ip ) usp 1 )
    ( pb `the same number is free for TCP: ` == 0 ( sock_err st tsame ) )
    ( sock_close st tsame 8000 )

    : ( Vec u ) ping ( vec_new [u] )
    ( bytes_extend_str ping `ping` )
    ( pb `send_to reports what it sent: ` == 4 ( sock_udp_send_to st uc ( lo_ip ) usp ping 0 4 8000 ) )
    ( pump st 8000 8 )
    ( pb `the datagram arrived: ` == 1 ( sock_udp_pending st us ) )
    ( pb `and the socket is readable: ` ( sock_readable st us ) )
    : ( Vec u ) ugot ( vec_new [u] )
    ( pb `recv_from returns the payload: ` == 4 ( sock_udp_recv_from st us ugot 64 ) )
    ( pb `with the bytes intact: ` ( bytes_eq ugot ping ) )
    ( pb `and the sender's port: ` == ( sock_udp_last_port st us ) ( sock_local_port st uc ) )
    ( pb `the mailbox is empty again: ` == ( sock_udp_recv_from st us ugot 64 ) ( again ) )

    // Datagram boundaries are the point: two sends are two receives,
    // never one concatenation, and a short read truncates the rest of
    // THAT datagram rather than leaving it queued.
    ( sock_udp_send_to st uc ( lo_ip ) usp ping 0 4 8100 )
    ( sock_udp_send_to st uc ( lo_ip ) usp ping 0 2 8100 )
    ( pump st 8100 8 )
    ( pb `two sends are two datagrams: ` == 2 ( sock_udp_pending st us ) )
    : ( Vec u ) u1 ( vec_new [u] )
    ( pb `a short read truncates its own datagram: ` == 2 ( sock_udp_recv_from st us u1 2 ) )
    ( pb `and the next read is the NEXT datagram: ` == 2 ( sock_udp_recv_from st us u1 64 ) )
    ( pb `not the remainder of the first: ` == 0 ( sock_udp_pending st us ) )

    // connect() on a datagram socket records a default peer.
    ( sock_udp_connect st uc ( lo_ip ) usp )
    ( pb `connect records a peer: ` ( sock_udp_is_connected st uc ) )
    ( pb `send with no address uses it: ` == 4 ( sock_udp_send st uc ping 0 4 8200 ) )
    ( pump st 8200 8 )
    ( pb `and it arrives: ` == 1 ( sock_udp_pending st us ) )
    ( sock_udp_recv_from st us u1 64 )
    ( pb `send without a peer is an error, not a silent drop: ` == ( sock_udp_send st us ping 0 4 8300 ) - 0 ( sock_err_write ) )

    // ── UDP: an SO_REUSEPORT group sharing one port ──────────────
    // Members that all asked share the port; one that did not ask
    // cannot join. A member connected to the sender takes that
    // sender's datagrams, one connected elsewhere takes none of the
    // others', and a stopped member takes nothing.
    : i g1 ( sock_udp_bind_opts st ( lo_ip ) 0 T )
    : i gport ( sock_local_port st g1 )
    : i g2 ( sock_udp_bind_opts st ( lo_ip ) gport T )
    ( pb `a socket that asks shares the port: ` == 0 ( sock_err st g2 ) )
    : i glone ( sock_udp_bind st ( lo_ip ) gport )
    ( pb `one that does not ask cannot join: ` == ( sock_err st glone ) ( sock_err_addr_in_use ) )
    ( sock_close st glone 8400 )
    ( sock_udp_connect st g2 ( lo_ip ) ( sock_local_port st uc ) )
    ( sock_udp_send_to st uc ( lo_ip ) gport ping 0 4 8400 )
    ( sock_udp_send_to st uc ( lo_ip ) gport ping 0 4 8400 )
    ( sock_udp_send_to st us ( lo_ip ) gport ping 0 4 8400 )
    ( pump st 8400 8 )
    ( pb `the member connected to the sender takes its datagrams: ` == 2 ( sock_udp_pending st g2 ) )
    ( pb `and no one else's: ` == 1 ( sock_udp_pending st g1 ) )
    : i g3 ( sock_udp_bind_opts st ( lo_ip ) gport T )
    ( sock_shutdown st g1 )
    ( sock_udp_send_to st us ( lo_ip ) gport ping 0 4 8500 )
    ( sock_udp_send_to st us ( lo_ip ) gport ping 0 4 8500 )
    ( pump st 8500 8 )
    ( pb `a stopped member takes nothing: ` == 1 ( sock_udp_pending st g1 ) )
    ( pb `its live sibling takes it all: ` == 2 ( sock_udp_pending st g3 ) )
    ( sock_close st g1 8600 ) ( sock_close st g2 8600 ) ( sock_close st g3 8600 )

    ( sock_close st us 8600 )
    ( sock_close st uc 8600 )
    ( vec_free [u] ping ) ( vec_free [u] ugot ) ( vec_free [u] u1 )

    // ── a stack that knows its own address ───────────────────────
    // Everything above resolved 127.0.0.1 by asking the wire for it and
    // waiting a retransmit timeout for the answer. An interface knows
    // its own MAC without asking, and a second stack — cache empty,
    // seeded instead — completes a connect in the same millisecond.
    : NetStack net2 ( stack_new ( lo_mac ) ( lo_ip ) ( lo_mask ) 0 )
    : TcpStack ts2 ( tstack_new net2 7000 )
    : SockTab st2 ( sock_new ts2 ( lo_ip ) )
    ( sock_seed_self st2 7000 )
    : i l2 ( sock_listen st2 0 8443 4 )
    : i k2 ( sock_connect st2 ( lo_ip ) 8443 0 7000 )
    ( pb `the seeded stack sends the SYN, not an ARP request: ` > ( pktbuf_len ( sock_out st2 ) 0 ) 42 )
    ( pump st2 7000 12 )
    ( pb `and connects with no retransmit at all: ` == ( sock_status st2 k2 ) ( sock_conn_ready ) )
    : i a2 ( sock_accept st2 l2 )
    ( pb `the far end accepted it: ` > a2 0 )
    ( sock_close st2 a2 7000 ) ( sock_close st2 k2 7000 ) ( sock_close st2 l2 7000 )
    ( pump st2 7000 12 )
    ( sock_free st2 )
    ( tstack_free ts2 )
    ( stack_free net2 )

    // ── UDP: a connected socket hears only its peer ──────────────
    // On a stack whose interface has an address other than loopback, a
    // datagram to 127.0.0.1 from a socket bound to the wildcard leaves
    // from 127.0.0.1, as on Linux, so the reply a server sends back to
    // where it came from reaches a socket connected to 127.0.0.1; any
    // other sender's datagram does not (AGORA-1240).
    : NetStack net5 ( stack_new ( lo_mac ) ( ipv4_make 10 0 2 15 ) ( ipv4_make 255 255 255 0 ) 0 )
    : TcpStack ts5 ( tstack_new net5 9000 )
    : SockTab st5 ( sock_new ts5 ( ipv4_make 10 0 2 15 ) )
    ( sock_seed_self st5 9000 )
    ( sock_seed_addr st5 ( lo_ip ) 9000 )
    : ( Vec u ) hi ( vec_new [u] )
    ( bytes_extend_str hi `hi` )
    : ( Vec u ) got5 ( vec_new [u] )
    : i vs ( sock_udp_bind st5 0 0 )
    : i vc ( sock_udp_bind st5 0 0 )
    : i vx ( sock_udp_bind st5 0 0 )
    ( sock_udp_connect st5 vc ( lo_ip ) ( sock_local_port st5 vs ) )
    ( sock_udp_send st5 vc hi 0 2 9000 )
    ( pump st5 9000 8 )
    ( pb `a connected send reaches the server: ` == 2 ( sock_udp_recv_from st5 vs got5 64 ) )
    ( pb `from 127.0.0.1, not the interface's address: ` == ( sock_udp_last_ip st5 vs ) ( lo_ip ) )
    ( sock_udp_send_to st5 vs ( sock_udp_last_ip st5 vs ) ( sock_udp_last_port st5 vs ) hi 0 2 9100 )
    ( pump st5 9100 8 )
    ( pb `the server's reply reaches the connected socket: ` == 1 ( sock_udp_pending st5 vc ) )
    ( sock_udp_send_to st5 vx ( lo_ip ) ( sock_local_port st5 vc ) hi 0 2 9200 )
    ( sock_udp_send_to st5 vx ( ipv4_make 10 0 2 15 ) ( sock_local_port st5 vc ) hi 0 2 9200 )
    ( sock_udp_send_to st5 vs ( ipv4_make 10 0 2 15 ) ( sock_local_port st5 vc ) hi 0 2 9200 )
    ( pump st5 9200 8 )
    ( pb `another sender's datagrams do not: ` == 1 ( sock_udp_pending st5 vc ) )
    ( pb `nothing strays to the third socket: ` == 0 ( sock_udp_pending st5 vx ) )
    ( sock_udp_send_to st5 vc ( lo_ip ) ( sock_local_port st5 vx ) hi 0 2 9300 )
    ( pump st5 9300 8 )
    ( pb `(and the connected one can still send_to it): ` == 1 ( sock_udp_pending st5 vx ) )
    : i k5 ( sock_connect st5 ( lo_ip ) 9443 0 9300 )
    ( pb `a TCP connect to loopback is from loopback too: ` == ( sock_local_ip st5 k5 ) ( lo_ip ) )
    ( sock_close st5 k5 9300 )
    ( sock_close st5 vs 9300 ) ( sock_close st5 vc 9300 ) ( sock_close st5 vx 9300 )
    ( pump st5 9300 24 )
    ( sock_tick st5 + 9300 ( tcp_2msl_ms ) )
    ( vec_free [u] hi ) ( vec_free [u] got5 )
    ( sock_free st5 )
    ( tstack_free ts5 )
    ( stack_free net5 )

    // ── the ceiling on open sockets ──────────────────────────────
    //
    // A hosted program gets this from the kernel whether it asks or
    // not: past RLIMIT_NOFILE, `accept` answers EMFILE and the server
    // keeps serving what it already has. This layer had no such limit,
    // so the fd table grew for every concurrent connection and a peer
    // that opened enough of them did not get refused — it got the
    // machine. Three things are asserted: that the refusal happens,
    // that it does NOT consume the pending connection (which would
    // orphan an established one nobody holds an fd for), and that the
    // same accept succeeds once an fd is free.
    : NetStack net3 ( stack_new ( lo_mac ) ( lo_ip ) ( lo_mask ) 0 )
    : TcpStack ts3 ( tstack_new net3 7000 )
    : SockTab st3 ( sock_new ts3 ( lo_ip ) )
    ( sock_seed_self st3 7000 )
    ( pb `the default ceiling is a POSIX-shaped 1024: ` == ( sock_max_fds st3 ) 1024 )

    : i l3 ( sock_listen st3 0 9100 8 )
    : i k3 ( sock_connect st3 ( lo_ip ) 9100 0 7000 )
    ( pump st3 7000 12 )
    // Two fds are open (the listener and the client); a ceiling of two
    // means the next accept has nowhere to put the connection.
    ( sock_set_max_fds st3 2 )
    : i refused ( sock_accept st3 l3 )
    ( pb `accept past the ceiling is refused: ` == refused - 0 ( sock_err_accept ) )
    ( pb `and the pending connection is still pending: ` == ( tstack_pending_count ts3 0 ) 1 )
    ( pb `an established connection was not orphaned: ` == ( sock_open_count st3 ) 2 )

    // Room again, and the same connection is accepted — nothing about
    // it was consumed by the refusal.
    ( sock_set_max_fds st3 8 )
    : i a3 ( sock_accept st3 l3 )
    ( pb `with room, the same connection accepts: ` > a3 0 )
    ( pb `the pending queue drained: ` == ( tstack_pending_count ts3 0 ) 0 )

    // The ceiling applies to what a program opens for itself, too.
    ( sock_set_max_fds st3 3 )
    : i denied ( sock_listen st3 0 9200 4 )
    ( pb `listen past the ceiling reports an error: ` != ( sock_err st3 denied ) 0 )
    ( sock_close st3 denied 7000 )
    ( sock_set_max_fds st3 0 )
    ( pb `a ceiling of 0 means no ceiling: ` ( sock_can_open st3 ) )

    ( sock_close st3 a3 7000 ) ( sock_close st3 k3 7000 ) ( sock_close st3 l3 7000 )
    ( pump st3 7000 24 )
    ( sock_tick st3 + 7000 ( tcp_2msl_ms ) )
    ( sock_free st3 )
    ( tstack_free ts3 )
    ( stack_free net3 )

    // ── teardown ─────────────────────────────────────────────────
    // Every handle here is manually managed and this stack is bound
    // for a machine with no process exit to sweep up after it, so the
    // test is held leak-clean from its first commit (CI runs it under
    // LSan).
    ( sock_close st s4 6100 )
    ( sock_close st c3 6100 )
    ( sock_close st c4 6100 )
    ( sock_close st l0 6100 )
    ( pump st 6100 24 )
    ( sock_tick st + 6100 ( tcp_2msl_ms ) )
    ( pb `no fd is left open: ` == 0 ( sock_open_count st ) )

    ( vec_free [u] scratch )
    ( vec_free [u] req ) ( vec_free [u] got ) ( vec_free [u] got2 )
    ( vec_free [u] resp ) ( vec_free [u] part )
    ( vec_free [u] m3 ) ( vec_free [u] m4 )
    ( vec_free [u] r3 ) ( vec_free [u] r4 )
    ( sock_free st )
    ( tstack_free ts )
    ( stack_free net )

    ( one_direction )

    ( nurl_print ? == g_fail 0 `net_socket: all ok\n` `net_socket: FAILURES\n` )
    ^ ? == g_fail 0 0 1
}
