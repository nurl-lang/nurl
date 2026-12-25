// stdlib/std/udp.nu — UDP datagram sockets (dual-stack IPv4/IPv6).
//
// Wraps runtime §18b. Wildcard binds are AF_INET6 + IPV6_V6ONLY=0 so
// one socket handles both IPv4 and IPv6 peers; binding to an explicit
// literal honours that literal's family.
//
// API surface:
//
//   ( udp_bind             s host i port )                    → ! UdpSocket NetErr
//   ( udp_bind_any                       )                    → ! UdpSocket NetErr (wildcard, ephemeral port)
//   ( udp_bind_opts        s host i port UdpBindOpts o )      → ! UdpSocket NetErr (reuse_port: SO_REUSEPORT)
//   ( udp_connect          UdpSocket s s host i port )        → ! v NetErr
//   ( udp_send_to          UdpSocket s ( Vec u ) bytes s host i port ) → ! i NetErr
//   ( udp_send_str_to      UdpSocket s s text s host i port ) → ! i NetErr
//   ( udp_recv_from        UdpSocket s i max )                → ! UdpPacket NetErr
//   ( udp_send             UdpSocket s ( Vec u ) bytes )      → ! i NetErr
//   ( udp_recv             UdpSocket s i max )                → ! ( Vec u ) NetErr
//   ( udp_close            UdpSocket s )                      → v
//   ( udp_peer_addr        UdpSocket s )                      → s (BORROWED)
//   ( udp_local_addr       UdpSocket s )                      → String (OWNED)
//   ( udp_local_port       UdpSocket s )                      → i  the bound port (bind 0)
//   ( udp_set_timeout      UdpSocket s i ms )                 → v
//   ( udp_set_nonblock     UdpSocket s i on )                 → v
//   ( udp_set_broadcast    UdpSocket s i on )                 → ! v NetErr
//   ( udp_join_group       UdpSocket s s group s iface )      → ! v NetErr
//   ( udp_leave_group      UdpSocket s s group s iface )      → ! v NetErr
//   ( udp_set_multicast_ttl  UdpSocket s i ttl )              → ! v NetErr
//   ( udp_set_multicast_loop UdpSocket s i on  )              → ! v NetErr
//   ( udp_family           UdpSocket s )                      → i (AF_INET/AF_INET6)
//
// Address-carrying variants (no allocation, no resolver per datagram —
// the shape a packet-per-datagram transport such as QUIC needs):
//
//   ( udp_addr_new                                    )       → ( Vec u )  24 zero bytes
//   ( udp_addr_resolve     s host i port )                    → ! ( Vec u ) NetErr (once per peer)
//   ( udp_addr_format      ( Vec u ) addr )                   → String (OWNED) "ip:port" / "[ip]:port"
//   ( udp_addr_family      ( Vec u ) addr )                   → i  4 / 6 / 0
//   ( udp_addr_port        ( Vec u ) addr )                   → i
//   ( udp_addr_eq          ( Vec u ) a ( Vec u ) b )          → b
//   ( udp_recv_into        UdpSocket s ( Vec u ) buf ( Vec u ) from )            → ! i NetErr
//   ( udp_recv_into_deadline UdpSocket s ( Vec u ) buf ( Vec u ) from i ms )     → ! i NetErr (NetTimeout)
//   ( udp_send_addr        UdpSocket s ( Vec u ) bytes ( Vec u ) to )             → ! i NetErr
//   ( udp_send_batch       UdpSocket s ( Vec u ) data ( Vec i ) lens ( Vec u ) tos ) → ! i NetErr
//                          datagrams back to back in `data`, `lens` their lengths, `tos` their
//                          24-byte addresses: as few calls as the kernel allows (sendmmsg);
//                          T how many went, in order — on a fiber all of them (a full buffer is
//                          waited out); elsewhere the rest did not go. NetOther: a length
//                          negative or past the end of `data`, or `tos` too short
//   ( udp_setsockopt_int   UdpSocket s i level i opt i val )                     → ! v NetErr
//
//   `udp_recv_into` fills `buf` up to its CAPACITY (vec_with_cap sizes
//   the receive; the datagram length becomes the Vec's len) and writes
//   the sender into `from`, a 24-byte address from `udp_addr_new`.
//   Both Vecs stay owned by the caller and are reused across calls.
//
//   Address encoding (NURL's own, identical on every target):
//     [0] family 4/6 (0 = empty) · [1] 0 · [2..4) port BE ·
//     [4..20) address (IPv4 in the first 4 bytes) · [20..24) IPv6 scope
//   An IPv4 peer of a dual-stack socket is reported as family 4, never
//   as ::ffff:a.b.c.d, so `udp_addr_eq` compares peers regardless of the
//   socket that received them.
//
// Memory model:
//
//   * `UdpSocket` is a handle: every copy (`UdpSocket_share`) is the same
//     socket, and its last owner closes it — nothing to close by hand.
//     `udp_close` stops it early: every copy then sees it closed. Err
//     arms never carry a handle (the runtime frees its half before
//     returning).
//   * `udp_recv_from` returns an OWNED `UdpPacket { data peer }`.
//     Caller frees with `udp_packet_free`.
//   * `udp_send_to` / `udp_send` / `udp_send_str_to` BORROW their input
//     buffer — caller still owns the Vec[u] / `s` after the call.
//   * `udp_peer_addr` returns a BORROWED view into the handle (the
//     address of the last `recv_from` / `connect` peer). Copy via
//     `string_from` if a long-lived String is needed.
//   * `udp_local_addr` returns an owned String (the caller's) — computed
//     fresh from `getsockname` each call.
//
// Multicast `iface` argument:
//
//   * empty string ("")              default interface (INADDR_ANY / 0)
//   * IPv4 group → interface IP literal (e.g. "192.168.1.5")
//   * IPv6 group → numeric interface index (e.g. "2")
//
//   Interface-name → ifindex resolution is NOT bundled to keep Win32
//   builds free of the `-liphlpapi` link dep; NURL callers that need
//   it can layer a tiny `nurl_if_nametoindex` FFI on top.
//
// Error codes reuse the NetErr enum from `stdlib/std/net.nu` (NetBind,
// NetRead, NetWrite, NetClosed, NetTimeout, NetOther, …). NetClosed
// here means the FD has been freed (use-after-close), NOT a TCP-style
// peer EOF — UDP has no connection. NetReset is Windows saying that nobody
// listened where an earlier datagram of this socket went.

$ `stdlib/std/waker.nu`
$ `stdlib/core/marker.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/async_ffi.nu`

// ── Runtime FFI bridge (§18b) ──────────────────────────────────────

& `c` @ nurl_udp_bind in s host i port → i

// SO_REUSEPORT (flags bit 1, as nurl_tcp_listen_opts) is set before the bind.
& `c` @ nurl_udp_bind_opts in s host i port i flags → i

unsafe & `c` @ nurl_udp_connect i handle s host i port → i

unsafe & `c` @ nurl_udp_send_to i handle *u buf i n s host i port → i

unsafe & `c` @ nurl_udp_recv_from i handle *u buf i n → i

unsafe & `c` @ nurl_udp_send i handle *u buf i n → i

unsafe & `c` @ nurl_udp_recv i handle *u buf i n → i

unsafe & `c` @ nurl_udp_peer_addr i handle → s

unsafe & `c` @ nurl_udp_local_addr i handle → sink s

unsafe & `c` @ nurl_udp_err_kind i handle → i

unsafe & `c` @ nurl_udp_get_fd i handle → i

unsafe & `c` @ nurl_udp_family i handle → i

unsafe & `c` @ nurl_udp_set_nonblock i handle i on → v

unsafe & `c` @ nurl_udp_set_timeout i handle i ms → v

unsafe & `c` @ nurl_udp_close i handle → v

unsafe & `c` @ nurl_udp_shutdown i handle → v

unsafe & `c` @ nurl_udp_set_broadcast i handle i on → i

unsafe & `c` @ nurl_udp_join_group i handle s group s iface → i

unsafe & `c` @ nurl_udp_leave_group i handle s group s iface → i

unsafe & `c` @ nurl_udp_set_multicast_ttl i handle i ttl → i

unsafe & `c` @ nurl_udp_set_multicast_loop i handle i on → i

unsafe & `c` @ nurl_udp_recv_into i handle *u buf i cap *u addr_out → i

unsafe & `c` @ nurl_udp_send_addr i handle *u buf i n *u addr → i

unsafe & `c` @ nurl_udp_send_batch i handle *u buf *i lens *u addrs i count → i

& `c` @ nurl_udp_addr_resolve in s host i port *u addr_out → i

& `c` @ nurl_udp_addr_format in *u addr → sink s

unsafe & `c` @ nurl_udp_setsockopt_int i handle i level i opt i val → i

// ── Public types ───────────────────────────────────────────────────

// The socket's state: the runtime handle. An early udp_close stops it
// (closes the fd); the last owner releases the handle.
// Sealed (`raw`): `raw` is the runtime socket record its drop frees.
raw : UdpSocketImpl {
    i raw
    i wait_ms  // udp_set_timeout's, 0: none
    i nb  // the mode the socket is in (udp_set_nonblock, the async paths): 1 non-blocking
}

% Drop UdpSocketImpl {
    @ drop UdpSocketImpl u → v { ( nurl_udp_close . u raw ) }
}

// A socket is a handle: every copy is the same socket, and the last owner
// closes it. It used to be the bare runtime pointer with a close by hand:
// a socket never closed leaked its record and its fd, and one read after
// its close read freed memory.
: UdpSocket { ( Shared UdpSocketImpl ) ctl }

// Its drop closes something the outside world sees (stdlib/core/marker.nu).
% Resource UdpSocket {}

@ UdpSocket_share UdpSocket h → UdpSocket { ^ @ UdpSocket { ( shared_clone [UdpSocketImpl] . h ctl ) } }

@ UdpSocket_drop sink UdpSocket h → v {}

// The runtime handle behind a socket (0: none).
@ __udp_raw UdpSocket sk → i { ^ . ( shared_ptr [UdpSocketImpl] . sk ctl ) raw }

@ __udp_make i raw → UdpSocket { ^ @ UdpSocket { ( shared_new [UdpSocketImpl] @ UdpSocketImpl { raw 0 0 } ) } }

// The socket's mode, set and remembered (a call that flips it for itself
// puts back what was there).
@ __udp_nb UdpSocket sk i on → v {
    : *UdpSocketImpl p ( shared_ptr [UdpSocketImpl] . sk ctl )
    ( nurl_udp_set_nonblock . p raw on )
    = . p nb on
}

// How long a call may wait that was given `ms` milliseconds: below 0, as long as
// the socket's own timeout says; -1 for as long as it takes.
@ __udp_most UdpSocket sk i ms → i {
    : i own . ( shared_ptr [UdpSocketImpl] . sk ctl ) wait_ms
    ^ ? >= ms 0 ms ? > own 0 own -1
}

// On a fiber, wait until the socket is ready (`events` 1 to read, 2 to write):
// 1 it is, else see __udp_unready. The call has `ms` milliseconds (__udp_most)
// from its first wait on; `end`, 0 before that, keeps the moment they are over.
@ __udp_await UdpSocket sk i events i ms inout i end → i {
    : i fd ( nurl_udp_get_fd ( __udp_raw sk ) )
    : i most ( __udp_most sk ms )
    ? < most 0 { ^ ( nurl_reactor_wait_io fd events -1 ) } {}
    : i now ( nurl_monotonic_ns )
    ? == end 0 { = end + now * most 1000000 } {}
    ? >= now end { ^ 0 } {}
    ^ ( nurl_reactor_wait_io fd events / + - end now 999999 1000000 )
}

// Why a call gives up whose wait did not end in 1: 0, its time is over; below,
// the reactor could not take the wait on.
@ __udp_unready i ready → NetErr { ^ ? == ready 0 # NetErr NetTimeout # NetErr NetOther }

// A socket that is none, for a place a bind fills later: every operation
// on it reports an error.
@ udp_socket_none → UdpSocket { ^ ( __udp_make 0 ) }

: UdpPacket {
    ( Vec u ) data
    String peer
}

// ── Lifecycle ──────────────────────────────────────────────────────

// Bind on host:port. Empty host → dual-stack wildcard. port=0 → kernel
// picks an ephemeral port (read it back with `udp_local_addr`).
@ udp_bind s host i port → !UdpSocket NetErr {
    : i raw ( nurl_udp_bind host port )
    ? == raw 0 { ^ @ !UdpSocket NetErr { F # NetErr NetOther } } {}
    : i ek ( nurl_udp_err_kind raw )
    ? != ek 0 {
        ( nurl_udp_close raw )
        ^ @ !UdpSocket NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !UdpSocket NetErr { T ( __udp_make raw ) }
}

// Bind options:
//   reuse_port  SO_REUSEPORT: several sockets may bind the same address
//               (each must ask, the first included), and the kernel
//               spreads the datagrams across them by their peer — one
//               peer's always to the same socket — so one receive loop per
//               worker can share a port. Linux and the BSDs; on Windows
//               the sockets share the port and one of them gets the
//               datagrams; the unikernel's stack shares and spreads the
//               same way Linux does; the wasm host takes no options (a
//               second bind of the port is refused there).
: UdpBindOpts { b reuse_port }

@ udp_bind_opts_default → UdpBindOpts { ^ @ UdpBindOpts { F } }

// udp_bind with `o` (UdpBindOpts).
@ udp_bind_opts s host i port UdpBindOpts o → !UdpSocket NetErr {
    : i raw ( nurl_udp_bind_opts host port ? . o reuse_port 1 0 )
    ? == raw 0 { ^ @ !UdpSocket NetErr { F # NetErr NetOther } } {}
    : i ek ( nurl_udp_err_kind raw )
    ? != ek 0 {
        ( nurl_udp_close raw )
        ^ @ !UdpSocket NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !UdpSocket NetErr { T ( __udp_make raw ) }
}

// Convenience — wildcard bind with the kernel choosing the port.
@ udp_bind_any → !UdpSocket NetErr {
    ^ ( udp_bind `` 0 )
}

// Switch the socket into "connected UDP" mode — only this peer's
// datagrams will be delivered, and `udp_send`/`udp_recv` may be used
// instead of the explicit sendto/recvfrom variants. Also wires up the
// kernel to report ICMP unreachables synchronously on the next call.
@ udp_connect UdpSocket sk s host i port → !v NetErr {
    : i raw ( __udp_raw sk )
    : i rc ( nurl_udp_connect raw host port )
    ? != rc 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !v NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !v NetErr { T 0 }
}

// Stop the socket now rather than with its last owner: every copy sees it
// closed (NetClosed). The last owner releases the rest.
@ udp_close UdpSocket sk → v { ( nurl_udp_shutdown ( __udp_raw sk ) ) }

// ── Address accessors ──────────────────────────────────────────────

// BORROWED view of the last-peer address ("ip:port" for IPv4,
// "[ip]:port" for IPv6). Empty until the first recv_from / connect.
@ udp_peer_addr UdpSocket sk → s {
    : i raw ( __udp_raw sk )
    ^ ( nurl_udp_peer_addr raw )
}

// OWNED String of the locally-bound endpoint (computed fresh from
// getsockname). After binding with port=0 this is how the caller
// discovers which port the kernel actually picked. Caller frees
// with `string_free`.
@ udp_local_addr UdpSocket sk → String {
    : i raw ( __udp_raw sk )
    ^ ( string_adopt ( nurl_udp_local_addr raw ) )
}

// The port a socket is bound to: the number after the last `:` of
// `udp_local_addr` ("127.0.0.1:41234", "[::1]:41234"). Bind port 0 and
// read the kernel's pick here; 0 when the address names no port.
@ udp_local_port UdpSocket sk → i {
    : String a ( udp_local_addr sk )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len a ) {
        : i ch ( string_get a k )
        ? == ch 58 { = port 0 } { ? & >= ch 48 <= ch 57 { = port + * port 10 - ch 48 } {} }
        = k + k 1
    }
    ^ port
}

@ udp_family UdpSocket sk → i {
    : i raw ( __udp_raw sk )
    ^ ( nurl_udp_family raw )
}

@ udp_get_fd UdpSocket sk → i {
    : i raw ( __udp_raw sk )
    ^ ( nurl_udp_get_fd raw )
}

// ── Socket options ─────────────────────────────────────────────────

// How long one receive, or one send that finds no room, may wait, on a thread
// and on a fiber: NetTimeout after `ms` milliseconds. 0: as long as it takes,
// as a new socket does. A call with a deadline of its own keeps to that one.
@ udp_set_timeout UdpSocket sk i ms → v {
    : *UdpSocketImpl p ( shared_ptr [UdpSocketImpl] . sk ctl )
    = . p wait_ms ? > ms 0 ms 0
    ( nurl_udp_set_timeout . p raw ms )
}

@ udp_set_nonblock UdpSocket sk i on → v {
    : i raw ( __udp_raw sk )
    ( __udp_nb sk on )
}

@ udp_set_broadcast UdpSocket sk i on → !v NetErr {
    : i raw ( __udp_raw sk )
    : i rc ( nurl_udp_set_broadcast raw on )
    ? != rc 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !v NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !v NetErr { T 0 }
}

// ── Multicast ──────────────────────────────────────────────────────

@ udp_join_group UdpSocket sk s group s iface → !v NetErr {
    : i raw ( __udp_raw sk )
    : i rc ( nurl_udp_join_group raw group iface )
    ? != rc 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !v NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !v NetErr { T 0 }
}

@ udp_leave_group UdpSocket sk s group s iface → !v NetErr {
    : i raw ( __udp_raw sk )
    : i rc ( nurl_udp_leave_group raw group iface )
    ? != rc 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !v NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !v NetErr { T 0 }
}

@ udp_set_multicast_ttl UdpSocket sk i ttl → !v NetErr {
    : i raw ( __udp_raw sk )
    : i rc ( nurl_udp_set_multicast_ttl raw ttl )
    ? != rc 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !v NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !v NetErr { T 0 }
}

@ udp_set_multicast_loop UdpSocket sk i on → !v NetErr {
    : i raw ( __udp_raw sk )
    : i rc ( nurl_udp_set_multicast_loop raw on )
    ? != rc 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !v NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !v NetErr { T 0 }
}

// ── UdpPacket helpers ──────────────────────────────────────────────

// Let go of `p` now rather than at the end of its owner's scope.
@ udp_packet_free sink UdpPacket p → v {}

// ── Send / Receive ─────────────────────────────────────────────────

// Send a Vec[u] datagram to a specific host:port. UDP is message-
// oriented; if the request exceeds the link MTU it'll be IP-fragmented
// (or dropped on a DF-set v6 path). Returns the bytes actually sent.
@ udp_send_to UdpSocket sk ( Vec u ) bytes s host i port → !i NetErr {
    // Context-aware dispatch — see tcp_read_chunk's note.
    : i fcur ( nurl_fiber_current )
    ? != fcur 0 { ^ ( udp_send_to_async sk bytes host port ) } {}
    : i raw ( __udp_raw sk )
    : i n ( vec_len [u] bytes )
    ? <= n 0 {
        // Allow zero-length datagrams — pass NULL buffer through.
        : i sent ( nurl_udp_send_to raw `` 0 host port )
        ? < sent 0 {
            : i ek ( nurl_udp_err_kind raw )
            ^ @ !i NetErr { F ( _net_err_of ek ) }
        } {}
        ^ @ !i NetErr { T sent }
    } {}
    : *u p ( vec_data [u] bytes )
    : s pbuf # s p
    : i sent ( nurl_udp_send_to raw pbuf n host port )
    ? < sent 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !i NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !i NetErr { T sent }
}

// String convenience — sends bytes [0..nurl_str_len) of `text`.
@ udp_send_str_to UdpSocket sk s text s host i port → !i NetErr {
    : i raw ( __udp_raw sk )
    : i n ( nurl_str_len text )
    : i sent ( nurl_udp_send_to raw text n host port )
    ? < sent 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !i NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !i NetErr { T sent }
}

// Receive one datagram (up to `max` bytes). Returns OWNED UdpPacket
// with the source address. Truncation: if the actual datagram is
// larger than `max`, the kernel silently discards the excess; sizing
// `max` to 65 535 covers any IPv4/IPv6 payload.
@ udp_recv_from UdpSocket sk i max → !UdpPacket NetErr {
    : i fcur ( nurl_fiber_current )
    ? != fcur 0 { ^ ( udp_recv_from_async sk max ) } {}
    : i raw ( __udp_raw sk )
    ? <= max 0 {
        : ( Vec u ) v0 ( vec_new [u] )
        : String p0 ( string_new )
        ^ @ !UdpPacket NetErr { T @ UdpPacket { v0 p0 } }
    } {}
    : ( Vec u ) v ( vec_with_cap [u] max )
    : *u p ( vec_data [u] v )
    : s pbuf # s p
    : i n ( nurl_udp_recv_from raw pbuf max )
    ? < n 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !UdpPacket NetErr { F ( _net_err_of ek ) }
    } {}
    ( vec_set_len [u] v n )
    : s peer_raw ( nurl_udp_peer_addr raw )
    : String peer ( string_from peer_raw )
    ^ @ !UdpPacket NetErr { T @ UdpPacket { v peer } }
}

// Connected-mode send (after `udp_connect`).
@ udp_send UdpSocket sk ( Vec u ) bytes → !i NetErr {
    : i fcur ( nurl_fiber_current )
    ? != fcur 0 { ^ ( udp_send_async sk bytes ) } {}
    : i raw ( __udp_raw sk )
    : i n ( vec_len [u] bytes )
    ? <= n 0 {
        : i sent ( nurl_udp_send raw `` 0 )
        ? < sent 0 {
            : i ek ( nurl_udp_err_kind raw )
            ^ @ !i NetErr { F ( _net_err_of ek ) }
        } {}
        ^ @ !i NetErr { T sent }
    } {}
    : *u p ( vec_data [u] bytes )
    : s pbuf # s p
    : i sent ( nurl_udp_send raw pbuf n )
    ? < sent 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !i NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !i NetErr { T sent }
}

// Connected-mode receive — only datagrams from the connected peer are
// delivered. Returns the OWNED payload; use `udp_peer_addr` to recover
// the source address.
@ udp_recv UdpSocket sk i max → !( Vec u ) NetErr {
    : i fcur ( nurl_fiber_current )
    ? != fcur 0 { ^ ( udp_recv_async sk max ) } {}
    : i raw ( __udp_raw sk )
    ? <= max 0 {
        : ( Vec u ) v0 ( vec_new [u] )
        ^ @ !( Vec u ) NetErr { T v0 }
    } {}
    : ( Vec u ) v ( vec_with_cap [u] max )
    : *u p ( vec_data [u] v )
    : s pbuf # s p
    : i n ( nurl_udp_recv raw pbuf max )
    ? < n 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !( Vec u ) NetErr { F ( _net_err_of ek ) }
    } {}
    ( vec_set_len [u] v n )
    ^ @ !( Vec u ) NetErr { T v }
}

// ── Fiber-aware async variants ────────────────────────────────────
//
// Mirror the sync entry points one-to-one. Inside a fiber, an
// EAGAIN/EWOULDBLOCK from the kernel is converted into a reactor
// park; the worker pthread stays free. From outside any fiber the
// reactor returns -1 and we fall back to the blocking variant
// transparently (see context-aware dispatch above).
//
// First call on a socket flips it to O_NONBLOCK; subsequent sync
// calls on the SAME handle will start surfacing NetTimeout on
// no-data — mixing sync + async on one socket is not supported.

@ udp_recv_from_async UdpSocket sk i max → !UdpPacket NetErr {
    : i raw ( __udp_raw sk )
    ( __udp_nb sk 1 )
    : ~ i end 0
    ? <= max 0 {
        : ( Vec u ) v0 ( vec_new [u] )
        : String p0 ( string_new )
        ^ @ !UdpPacket NetErr { T @ UdpPacket { v0 p0 } }
    } {}
    : ( Vec u ) v ( vec_with_cap [u] max )
    : *u p ( vec_data [u] v )
    : s pbuf # s p
    ~ T {
        : i n ( nurl_udp_recv_from raw pbuf max )
        ? >= n 0 {
            ( vec_set_len [u] v n )
            : s peer_raw ( nurl_udp_peer_addr raw )
            : String peer ( string_from peer_raw )
            ^ @ !UdpPacket NetErr { T @ UdpPacket { v peer } }
        } {}
        : i ek ( nurl_udp_err_kind raw )
        ? == ek 7 {
            : i ready ( __udp_await sk 1 -1 end )
            ? != ready 1 {
                ^ @ !UdpPacket NetErr { F ( __udp_unready ready ) }
            } {}
        } {
            ^ @ !UdpPacket NetErr { F ( _net_err_of ek ) }
        }
    }
    ^ @ !UdpPacket NetErr { F # NetErr NetOther }
}

@ udp_recv_async UdpSocket sk i max → !( Vec u ) NetErr {
    : i raw ( __udp_raw sk )
    ( __udp_nb sk 1 )
    : ~ i end 0
    ? <= max 0 {
        : ( Vec u ) v0 ( vec_new [u] )
        ^ @ !( Vec u ) NetErr { T v0 }
    } {}
    : ( Vec u ) v ( vec_with_cap [u] max )
    : *u p ( vec_data [u] v )
    : s pbuf # s p
    ~ T {
        : i n ( nurl_udp_recv raw pbuf max )
        ? >= n 0 {
            ( vec_set_len [u] v n )
            ^ @ !( Vec u ) NetErr { T v }
        } {}
        : i ek ( nurl_udp_err_kind raw )
        ? == ek 7 {
            : i ready ( __udp_await sk 1 -1 end )
            ? != ready 1 {
                ^ @ !( Vec u ) NetErr { F ( __udp_unready ready ) }
            } {}
        } {
            ^ @ !( Vec u ) NetErr { F ( _net_err_of ek ) }
        }
    }
    ^ @ !( Vec u ) NetErr { F # NetErr NetOther }
}

@ udp_send_to_async UdpSocket sk ( Vec u ) bytes s host i port → !i NetErr {
    : i raw ( __udp_raw sk )
    ( __udp_nb sk 1 )
    : ~ i end 0
    : i n ( vec_len [u] bytes )
    : *u p ( vec_data [u] bytes )
    : s pbuf # s p
    ~ T {
        : i sent ? <= n 0
        ( nurl_udp_send_to raw `` 0 host port )
        ( nurl_udp_send_to raw pbuf n host port )
        ? >= sent 0 { ^ @ !i NetErr { T sent } } {}
        : i ek ( nurl_udp_err_kind raw )
        ? == ek 7 {
            : i ready ( __udp_await sk 2 -1 end )
            ? != ready 1 { ^ @ !i NetErr { F ( __udp_unready ready ) } } {}
        } {
            ^ @ !i NetErr { F ( _net_err_of ek ) }
        }
    }
    ^ @ !i NetErr { F # NetErr NetOther }
}

@ udp_send_async UdpSocket sk ( Vec u ) bytes → !i NetErr {
    : i raw ( __udp_raw sk )
    ( __udp_nb sk 1 )
    : ~ i end 0
    : i n ( vec_len [u] bytes )
    : *u p ( vec_data [u] bytes )
    : s pbuf # s p
    ~ T {
        : i sent ? <= n 0
        ( nurl_udp_send raw `` 0 )
        ( nurl_udp_send raw pbuf n )
        ? >= sent 0 { ^ @ !i NetErr { T sent } } {}
        : i ek ( nurl_udp_err_kind raw )
        ? == ek 7 {
            : i ready ( __udp_await sk 2 -1 end )
            ? != ready 1 { ^ @ !i NetErr { F ( __udp_unready ready ) } } {}
        } {
            ^ @ !i NetErr { F ( _net_err_of ek ) }
        }
    }
    ^ @ !i NetErr { F # NetErr NetOther }
}

// ── Address-carrying variants ─────────────────────────────────────
//
// The entry points above were shaped for request/response tools: one
// fresh Vec + one peer String per received datagram, one name
// resolution per sent one. A transport that handles a datagram per
// packet (QUIC) cannot pay any of those per packet, so these variants
// move the buffer and the address to the caller and keep both across
// calls. They are fiber-aware like the rest of the file: inside a
// fiber EAGAIN parks on the reactor (with a deadline, for the
// `_deadline` form), outside one the socket blocks.

// A fresh, empty 24-byte address.
@ udp_addr_new → ( Vec u ) {
    : ( Vec u ) a ( vec_with_cap [u] 24 )
    : b _ok ( vec_resize_zeroed [u] a 24 )
    ^ a
}

@ __udp_addr_ptr ( Vec u ) a → s {
    // Callers hand in whatever they like; a short Vec is grown to the
    // 24 bytes the runtime writes/reads so no call ever runs past it.
    ? < ( vec_len [u] a ) 24 { : b _ok ( vec_resize_zeroed [u] a 24 ) } {}
    : *u p ( vec_data [u] a )
    ^ # s p
}

// host:port → address. A numeric literal never touches a resolver; a
// name costs one lookup — call this once per peer, not per packet.
@ udp_addr_resolve s host i port → !( Vec u ) NetErr {
    : ( Vec u ) a ( udp_addr_new )
    : i rc ( nurl_udp_addr_resolve host port ( __udp_addr_ptr a ) )
    ? < rc 0 {
        ^ @ !( Vec u ) NetErr { F # NetErr NetOther }
    } {}
    ^ @ !( Vec u ) NetErr { T a }
}

// OWNED "ip:port" (IPv4) / "[ip]:port" (IPv6); "" for an empty address.
@ udp_addr_format ( Vec u ) a → String {
    ^ ( string_adopt ( nurl_udp_addr_format ( __udp_addr_ptr a ) ) )
}

@ udp_addr_family ( Vec u ) a → i {
    ? < ( vec_len [u] a ) 24 { ^ 0 } {}
    ^ # i ?? ( vec_get [u] a 0 ) { T x → x F → 0 }
}

@ udp_addr_port ( Vec u ) a → i {
    ? < ( vec_len [u] a ) 24 { ^ 0 } {}
    : i hi # i ?? ( vec_get [u] a 2 ) { T x → x F → 0 }
    : i lo # i ?? ( vec_get [u] a 3 ) { T x → x F → 0 }
    ^ | << hi 8 lo
}

@ udp_addr_eq ( Vec u ) a ( Vec u ) b → b {
    ^ ( bytes_eq a b )
}

@ __udp_recv_into_raw i raw ( Vec u ) buf ( Vec u ) from → i {
    : i cap ( vec_cap [u] buf )
    : *u p ( vec_data [u] buf )
    : s pbuf # s p
    : i n ( nurl_udp_recv_into raw pbuf cap ( __udp_addr_ptr from ) )
    ? >= n 0 { : b _ok ( vec_set_len [u] buf n ) } {}
    ^ n
}

// Receive one datagram into `buf` (its capacity is the maximum; its
// length becomes the datagram size) and the sender into `from`.
// `deadline_ms` < 0 waits as long as the socket's timeout says
// (udp_set_timeout), for ever without one; otherwise Err(NetTimeout) when
// nothing arrived in time. Outside a fiber the deadline is applied as
// the socket's receive timeout (SO_RCVTIMEO) for the duration of the
// call, so the same contract holds on a plain OS thread.
@ udp_recv_into_deadline UdpSocket sk ( Vec u ) buf ( Vec u ) from i deadline_ms → !i NetErr {
    : i raw ( __udp_raw sk )
    ? <= ( vec_cap [u] buf ) 0 { ^ @ !i NetErr { F # NetErr NetRead } } {}
    : i fcur ( nurl_fiber_current )
    ? == fcur 0 {
        // 0: what is there now, without waiting (SO_RCVTIMEO cannot say
        // that — its 0 is "forever" — and a 1 ms timeout in its place
        // cost every drain of a socket that had nothing left a whole
        // millisecond: the HTTP/3 client's request took 2 ms on loopback)
        ? == deadline_ms 0 {
            : i was . ( shared_ptr [UdpSocketImpl] . sk ctl ) nb
            ( __udp_nb sk 1 )
            : i n0 ( __udp_recv_into_raw raw buf from )
            ( __udp_nb sk was )
            ? < n0 0 {
                : i ek0 ( nurl_udp_err_kind raw )
                ^ @ !i NetErr { F ? == ek0 7 # NetErr NetTimeout ( _net_err_of ek0 ) }
            } {}
            ^ @ !i NetErr { T n0 }
        } {}
        ? > deadline_ms 0 { ( nurl_udp_set_timeout raw deadline_ms ) } {}
        : i n ( __udp_recv_into_raw raw buf from )
        ? > deadline_ms 0 { ( nurl_udp_set_timeout raw . ( shared_ptr [UdpSocketImpl] . sk ctl ) wait_ms ) } {}
        ? < n 0 {
            : i ek ( nurl_udp_err_kind raw )
            ^ @ !i NetErr { F ( _net_err_of ek ) }
        } {}
        ^ @ !i NetErr { T n }
    } {}
    ( __udp_nb sk 1 )
    : ~ i end 0
    ~ T {
        : i n ( __udp_recv_into_raw raw buf from )
        ? >= n 0 { ^ @ !i NetErr { T n } } {}
        : i ek ( nurl_udp_err_kind raw )
        ? != ek 7 { ^ @ !i NetErr { F ( _net_err_of ek ) } } {}
        : i ready ( __udp_await sk 1 deadline_ms end )
        ? != ready 1 { ^ @ !i NetErr { F ( __udp_unready ready ) } } {}
    }
    ^ @ !i NetErr { F # NetErr NetOther }
}

// udp_recv_into_deadline that a waker_wake of `w` (stdlib/std/waker.nu)
// ends too: T n a datagram of n bytes, T -1 woken (no datagram), F
// NetTimeout at the deadline. The loop that owns a socket waits here for
// datagrams and for work other fibers hand it at once. Off a fiber it is
// udp_recv_into_deadline, and a wake is seen by the next call.
@ udp_recv_into_wake UdpSocket sk ( Vec u ) buf ( Vec u ) from i deadline_ms Waker w → !i NetErr {
    ? == ( nurl_fiber_current ) 0 { ^ ( udp_recv_into_deadline sk buf from deadline_ms ) } {}
    : i raw ( __udp_raw sk )
    ? <= ( vec_cap [u] buf ) 0 { ^ @ !i NetErr { F # NetErr NetRead } } {}
    ( __udp_nb sk 1 )
    : i fd ( nurl_udp_get_fd raw )
    : i most ( __udp_most sk deadline_ms )
    : i t0 ( nurl_monotonic_ns )
    ~ T {
        : i n ( __udp_recv_into_raw raw buf from )
        ? >= n 0 { ^ @ !i NetErr { T n } } {}
        : i ek ( nurl_udp_err_kind raw )
        ? != ek 7 { ^ @ !i NetErr { F ( _net_err_of ek ) } } {}
        : ~ i wait most
        ? >= most 0 {
            : i spent / - ( nurl_monotonic_ns ) t0 1000000
            = wait - most spent
            ? <= wait 0 { ^ @ !i NetErr { F # NetErr NetTimeout } } {}
        } {}
        : i rc ( waker_wait_fd w fd 1 wait )
        ? == rc 2 { ^ @ !i NetErr { T -1 } } {}
        ? == rc 0 { ^ @ !i NetErr { F # NetErr NetTimeout } } {}
        ? < rc 0 { ^ @ !i NetErr { F # NetErr NetOther } } {}
    }
    ^ @ !i NetErr { F # NetErr NetOther }
}

@ udp_recv_into UdpSocket sk ( Vec u ) buf ( Vec u ) from → !i NetErr {
    ^ ( udp_recv_into_deadline sk buf from - 0 1 )
}

// Send `bytes` to an address obtained from `udp_recv_into` or
// `udp_addr_resolve`. No resolver involved.
@ udp_send_addr UdpSocket sk ( Vec u ) bytes ( Vec u ) to → !i NetErr {
    : i raw ( __udp_raw sk )
    : i n ( vec_len [u] bytes )
    : *u p ( vec_data [u] bytes )
    : s pbuf ? <= n 0 `` # s p
    : s pa ( __udp_addr_ptr to )
    : i fcur ( nurl_fiber_current )
    ? == fcur 0 {
        : i sent ( nurl_udp_send_addr raw pbuf n pa )
        ? < sent 0 {
            : i ek ( nurl_udp_err_kind raw )
            ^ @ !i NetErr { F ( _net_err_of ek ) }
        } {}
        ^ @ !i NetErr { T sent }
    } {}
    ( __udp_nb sk 1 )
    : ~ i end 0
    ~ T {
        : i sent ( nurl_udp_send_addr raw pbuf n pa )
        ? >= sent 0 { ^ @ !i NetErr { T sent } } {}
        : i ek ( nurl_udp_err_kind raw )
        ? != ek 7 { ^ @ !i NetErr { F ( _net_err_of ek ) } } {}
        : i ready ( __udp_await sk 2 -1 end )
        ? != ready 1 { ^ @ !i NetErr { F ( __udp_unready ready ) } } {}
    }
    ^ @ !i NetErr { F # NetErr NetOther }
}

@ udp_send_batch UdpSocket sk ( Vec u ) data ( Vec i ) lens ( Vec u ) tos → !i NetErr {
    : i count ( vec_len [i] lens )
    ? == count 0 { ^ @ !i NetErr { T 0 } } {}
    ? < ( vec_len [u] tos ) * 24 count { ^ @ !i NetErr { F # NetErr NetOther } } {}
    // the lengths must lie inside `data`: the runtime walks them as given
    : ~ i total 0
    : ~ i k 0
    ~ < k count {
        : i l ?? ( vec_get [i] lens k ) { T x → x F → -1 }
        ? | < l 0 > l - ( vec_len [u] data ) total { ^ @ !i NetErr { F # NetErr NetOther } } {}
        = total + total l
        = k + k 1
    }
    : i raw ( __udp_raw sk )
    ? == ( nurl_fiber_current ) 0 {
        : s pbuf ? <= ( vec_len [u] data ) 0 `` # s ( vec_data [u] data )
        : i sent ( nurl_udp_send_batch raw pbuf ( vec_data [i] lens ) # s ( vec_data [u] tos ) count )
        ? < sent 0 { ^ @ !i NetErr { F ( _net_err_of ( nurl_udp_err_kind raw ) ) } } {}
        ^ @ !i NetErr { T sent }
    } {}
    ( __udp_nb sk 1 )
    : ~ i end 0
    // on a fiber all of them go: a full buffer is waited out, and the
    // datagrams after those sent go next (as udp_send_addr's one does), as
    // long as the socket's timeout allows
    : ~ i done 0
    : ~ i off 0
    ~ < done count {
        : s pbuf ? >= off ( vec_len [u] data ) `` # s ( slice_data [u] ( slice_window [u] ( slice_from_vec [u] data ) off - ( vec_len [u] data ) off ) )
        : *i pl ( slice_data [i] ( slice_window [i] ( slice_from_vec [i] lens ) done - count done ) )
        : s pa # s ( slice_data [u] ( slice_window [u] ( slice_from_vec [u] tos ) * 24 done * 24 - count done ) )
        : i sent ( nurl_udp_send_batch raw pbuf pl pa - count done )
        ? > sent 0 {
            : ~ i j 0
            ~ < j sent { = off + off ?? ( vec_get [i] lens + done j ) { T x → x F → 0 } = j + j 1 }
            = done + done sent
        } {
            ? < sent 0 {
                : i ek ( nurl_udp_err_kind raw )
                ? != ek 7 { ^ @ !i NetErr { F ( _net_err_of ek ) } } {}
            } {}
            : i ready ( __udp_await sk 2 -1 end )
            ? != ready 1 { ^ ? > done 0 @ !i NetErr { T done } @ !i NetErr { F ( __udp_unready ready ) } } {}
        }
    }
    ^ @ !i NetErr { T done }
}

// setsockopt with an int value. `level` and `opt` come from
// `posix_const` (SOL_SOCKET, SO_REUSEPORT, IPPROTO_UDP, UDP_SEGMENT,
// IP_TOS, …); a name the platform lacks resolves to -1 and is refused
// here rather than handed to the kernel as a number.
@ udp_setsockopt_int UdpSocket sk i level i opt i val → !v NetErr {
    : i raw ( __udp_raw sk )
    : i rc ( nurl_udp_setsockopt_int raw level opt val )
    ? < rc 0 {
        : i ek ( nurl_udp_err_kind raw )
        ^ @ !v NetErr { F ( _net_err_of ek ) }
    } {}
    ^ @ !v NetErr { T }
}
