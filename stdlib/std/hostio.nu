// stdlib/std/hostio.nu — sockets and files by number, for a server that is
// to have a certificate (`nurl --certify`).
//
// A socket or a file is an `i` that the C runtime looks up in a table of its
// own (runtime_ffi.c §21b). A number that names nothing open is an error, so
// every call here is safe for every argument, and none reaches a descriptor
// this module did not open. A certificate names each call it uses as one
// assumption about the runtime; with std/net.nu and std/udp.nu, whose handles
// carry destructors, fibers and TLS, it has to assume far more.
//
// A datagram can only be answered: `host_udp_reply` sends to the senders of
// the socket's last batch, by their place in it, from the address each of
// them asked. No call sends to an address, so a program with these calls
// alone opens no connection and sends nothing to anybody who did not ask.
//
//   ( host_udp_open     s addr i port b shared )      → i  a UDP socket
//   ( host_tcp_open     s addr i port b shared )      → i  a listener
//        `addr` is numeric ("" for every address, IPv6 and IPv4); port 0 is
//        the kernel's choice; `shared` lets several sockets have the port
//        (SO_REUSEPORT). Below 0: -(16 + kind), host_open_error says why.
//   ( host_port         i id )                        → i  the port it is bound to
//   ( host_udp_recv     i id ( Vec u ) buf i slot ( Vec i ) lens ( Vec u ) peers ) → i
//        the datagrams that are there now: datagram k at `k * slot` of
//        `buf`, its length in `lens`, its sender in 24 bytes of `peers`
//        (std/udp.nu's form: udp_addr_family, udp_addr_port). How many: at
//        most 64, `buf` / `slot`, `lens`' length and `peers`' / 24.
//   ( host_udp_reply    i id ( Vec u ) out ( Vec i ) lens ) → i
//        answers to that batch, back to back in `out`: answer k has
//        `lens[k]` bytes, 0 is none. How many went; HOST_ERR and none when
//        `out` is shorter than the lengths say. Once for a batch, and before
//        the next host_udp_recv of the socket, which forgets it.
//   ( host_accept       i id ( Vec u ) peer )         → i  a connection, its peer in 24 bytes
//   ( host_file_open    s path )                      → i  a regular file, to be read
//   ( host_read         i id ( Vec u ) buf i off i n ) → i  bytes read over `buf` from `off` on; 0: the end
//   ( host_write        i id ( Vec u ) buf i off i n ) → i  bytes of `buf` taken
//   ( host_close        i id )                        → i  0
//   ( host_poll         ( Vec i ) ids ( Vec i ) events i count i ms ) → i
//        wait for the first `count` of `ids`, each of them there once, at
//        most `ms` milliseconds (below 0: for ever) or until a signal. How
//        many can go on. `events` has bits: what to wait for (1 read,
//        2 write), and after the call those that hold, and 4 when it is
//        closed or broken. A peer that has finished sending can be read:
//        first what it sent, then 0.
//   ( host_catch_signals )                            → i  0; not beside std/signal.nu: each takes the
//        signals the other waits for
//   ( host_signal )                                   → i  1 stop (SIGINT, SIGTERM), 2 read again (SIGHUP), 0 none
//   ( host_run_as       s user )                      → i  0: the process is that user for good; to be
//        called before other threads are started
//   ( host_random )                                   → i  a number nobody outside can guess, at least 0
//
// No call waits for a peer but host_poll. Reading a file waits for its disk,
// so a server's loop is no place for it. HOST_AGAIN (-1): nothing now.
// HOST_ERR (-2): it failed, or the number names nothing open. A buffer keeps
// its length: a call writes over what is there. Windows and WASI have none of
// this: every opening call says so.

$ `stdlib/core/vec.nu`

: i HOST_AGAIN -1
: i HOST_ERR -2

& `c` @ nurl_host_udp_open in s addr i port i flags → i

& `c` @ nurl_host_tcp_open in s addr i port i flags → i

& `c` @ nurl_host_port i id → i

& `c` @ nurl_host_udp_recv i id *u buf i n i slot *i lens i nlens *u peers i npeers → i

& `c` @ nurl_host_udp_reply i id in *u buf i n in *i lens i nlens → i

& `c` @ nurl_host_accept i id *u peer i n → i

& `c` @ nurl_host_file_open in s path → i

& `c` @ nurl_host_read i id *u buf i n i off i len → i

& `c` @ nurl_host_write i id in *u buf i n i off i len → i

& `c` @ nurl_host_close i id → i

& `c` @ nurl_host_poll in *i ids i nids *i events i nevents i count i ms → i

& `c` @ nurl_host_catch_signals → i

& `c` @ nurl_host_signal → i

& `c` @ nurl_host_run_as in s user → i

& `c` @ nurl_host_random → i

// Why an opening call answered `id`, below 0.
@ host_open_error i id → s {
    : i kind - - 0 id 16
    ? == kind 1 { ^ `the address cannot be bound (not one of this host's, a port that needs more rights, or no address)` } {}
    ? == kind 2 { ^ `the address is in use` } {}
    ^ `it cannot be opened on this system`
}

@ host_udp_open s addr i port b shared → i { ^ ( nurl_host_udp_open addr port ? shared 1 0 ) }

@ host_tcp_open s addr i port b shared → i { ^ ( nurl_host_tcp_open addr port ? shared 1 0 ) }

@ host_port i id → i { ^ ( nurl_host_port id ) }

// SAFETY: each address goes with the length of its own Vec, all three
// borrowed for the call; the runtime takes no more datagrams than fit in
// every one of them, and refuses a slot below 1.
unsafe @ host_udp_recv i id ( Vec u ) buf i slot ( Vec i ) lens ( Vec u ) peers → i {
    ^ ( nurl_host_udp_recv id ( vec_data [u] buf ) ( vec_len [u] buf ) slot ( vec_data [i] lens ) ( vec_len [i] lens ) ( vec_data [u] peers ) ( vec_len [u] peers ) )
}

// SAFETY: as host_udp_recv; the runtime refuses lengths that are negative or
// run past `out`.
unsafe @ host_udp_reply i id ( Vec u ) out ( Vec i ) lens → i {
    ^ ( nurl_host_udp_reply id ( vec_data [u] out ) ( vec_len [u] out ) ( vec_data [i] lens ) ( vec_len [i] lens ) )
}

// SAFETY: as host_udp_recv; the runtime refuses a `peer` shorter than 24
// bytes.
unsafe @ host_accept i id ( Vec u ) peer → i {
    ^ ( nurl_host_accept id ( vec_data [u] peer ) ( vec_len [u] peer ) )
}

@ host_file_open s path → i { ^ ( nurl_host_file_open path ) }

// SAFETY: as host_udp_recv; the runtime refuses an `off` and `n` that are not
// inside `buf`, without a sum that could wrap.
unsafe @ host_read i id ( Vec u ) buf i off i n → i {
    ^ ( nurl_host_read id ( vec_data [u] buf ) ( vec_len [u] buf ) off n )
}

// SAFETY: as host_read.
unsafe @ host_write i id ( Vec u ) buf i off i n → i {
    ^ ( nurl_host_write id ( vec_data [u] buf ) ( vec_len [u] buf ) off n )
}

@ host_close i id → i { ^ ( nurl_host_close id ) }

// SAFETY: as host_udp_recv; the runtime refuses a `count` below 0 or past the
// end of either Vec.
unsafe @ host_poll ( Vec i ) ids ( Vec i ) events i count i ms → i {
    ^ ( nurl_host_poll ( vec_data [i] ids ) ( vec_len [i] ids ) ( vec_data [i] events ) ( vec_len [i] events ) count ms )
}

@ host_catch_signals → i { ^ ( nurl_host_catch_signals ) }

@ host_signal → i { ^ ( nurl_host_signal ) }

@ host_run_as s user → i { ^ ( nurl_host_run_as user ) }

@ host_random → i { ^ ( nurl_host_random ) }
