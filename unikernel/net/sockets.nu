// unikernel/net/sockets.nu — the socket ABI, implemented in NURL.
//
// Phase A4.2. `nurl_tcp_listen`, `nurl_tcp_read`, `nurl_reactor_wait_read`
// and the rest are C functions in `stdlib/runtime_ffi.c`, which is the
// one file a freestanding target cannot have: it is sockets, poll,
// pipes, fork and pthreads. `unikernel/runtime_bare.c` supplies the
// threads and the fibers and deliberately leaves the socket surface
// ABSENT rather than stubbed — a program that needs a socket fails to
// LINK instead of quietly computing nothing.
//
// This file is what it links against instead: the same symbols, in
// NURL, over the sans-IO stack in `stdlib/net/`. Nothing above it
// changes. `stdlib/std/net.nu` still declares them as C imports and
// still calls them the same way; nurlc suppresses the declaration when
// a definition exists, which is the whole point of that rule.
//
// WHY IT LIVES HERE AND NOT IN stdlib/net/
//
// `stdlib/net/` is sans-IO and that guarantee is checked by grep: no
// FFI, no clock, no device. This file is the opposite of all three —
// it reads the clock, drives the machine, and decides what "blocking"
// means. Keeping the two apart is what lets the protocol layers be
// tested under a scripted clock and this one be tested by running the
// ordinary corpus with no libc underneath it.
//
// ── what "blocking" means with no operating system ───────────────
//
// A blocking read has to wait for something else to run. There is no
// kernel to hand the CPU to, so the wait loop IS the scheduler's
// customer: it drives the stack (deliver queued frames, expire
// timers), and when the stack has nothing to do it yields — to another
// coroutine if one is runnable, to a real sleep if a timer is armed.
//
// When neither is true, nothing can ever make this fd ready, and that
// is DECIDABLE here in a way it is not on a hosted runtime: no frames
// queued, no coroutine runnable, no timer armed, and no device that
// could deliver unprompted. The wait reports failure instead of
// spinning forever. `g_has_device` is what makes that judgement
// honest — a machine with a real NIC can receive at any moment, so
// this build (loopback only) sets it to 0 and the virtio-net build
// will set it to 1.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `stdlib/net/pktbuf.nu`
$ `stdlib/net/inet.nu`
$ `stdlib/net/eth.nu`
$ `stdlib/net/ipv4.nu`
$ `stdlib/net/arp.nu`
$ `stdlib/net/icmp.nu`
$ `stdlib/net/udp4.nu`
$ `stdlib/net/dhcp.nu`
$ `stdlib/net/stack.nu`
$ `stdlib/net/tcpseg.nu`
$ `stdlib/net/tcp.nu`
$ `stdlib/net/tcpstack.nu`
$ `stdlib/net/socket.nu`
$ `stdlib/net/dnsclient.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/hal/mmio.nu`

// The interface, whichever one this build has: netdev_virtio.nu in the
// guest, netdev_none.nu everywhere else. Two implementations of three
// functions, chosen by the build, so this file has a seam rather than
// a conditional — and so the loopback path is the same code on both.

// One coroutine step, and whether anything ran. Main context only —
// `nurl_bare_poll` answers 0 on a fiber rather than switching through
// the loop context it would have to return through.
& `c` @ nurl_bare_poll → i

// 1 when another coroutine is ready to run.
& `c` @ nurl_bare_runnable → i

// 1 when the MAIN context is parked inside the scheduler rather than
// running application code.
& `c` @ nurl_bare_blocked → i

// Milliseconds until the earliest armed timer, or -1 if none is armed.
& `c` @ nurl_bare_timer_ms → i

& `c` @ nurl_fiber_current → i

& `c` @ nurl_fiber_yield → v

& `c` @ nurl_fiber_sleep_ms i ms → i

// Park the current coroutine until it is unparked or `ms` pass
// (ms < 0 = no deadline). 1 = woken, 0 = the deadline passed, -1 = not
// on a coroutine. This is what a socket wait uses INSTEAD of polling.
& `c` @ nurl_bare_park_ms i ms → i

// Let `ms` pass on the main context, with nothing to run.
& `c` @ nurl_sleep_blocking_ms i ms → i

// A nurl_fiber_wake for this coroutine while its socket wait is a
// wakeable one (runtime_bare.c nurl_fiber_park_io_with_mutex_ms): 1 yes.
& `c` @ nurl_bare_io_woken → i

& `c` @ nurl_fiber_unpark i handle → i

// …and to the head of the run queue, for a waiter in an accept
// (Admission: nurl_reactor_wait_accept below).
& `c` @ nurl_bare_unpark_admit i handle → v

// The device poller below is a coroutine like any other; spawning one
// is the two halves of a closure handed to the runtime, exactly as
// std/async.nu does it.
& `c` @ nurl_fiber_spawn *u fn *u env → i

// A coroutine that waits for `fd`. `adm` 1 means an accept's waiter, woken
// to the head of the run queue.
: Waiter { i fd i wr i coro i adm i prev i next }

// Per fd slot, what its last read and its last write were told (-1: none yet),
// and the coroutine that write was of (IoNow.who; 0: it has read since) — see
// nurl_tcp_err_kind.
: IoSaid { ( Vec i ) r_err ( Vec i ) w_err ( Vec i ) w_by }

: Shim {
    NetStack net
    TcpStack ts
    SockTab st
    ( Vec i ) peer  // cached "ip:port" per fd slot — see nurl_tcp_peer_addr
    IoSaid said
    // The waiter registry: who is parked on which fd. The waiters of
    // one fd are a chain, first come first; so are the free places.
    ( Vec Waiter ) waiters
    ( Vec i ) w_first  // by fd: the first of its chain, -1 for none
    ( Vec i ) w_last
    i w_free  // the first free place, -1 for none
    i has_device
    i dns_ip  // the resolver: dns= cmdline key, else DHCP option 6; 0 = none
    i dns_port  // 53 unless dns=ip:port said otherwise
}

: ~ i g_shim 0

// The hosting platform's device, when there is one: the address the
// kernel command line names as `ukp.boottimer_addr=` (Unikraft Cloud
// states it; nothing else does), 0 otherwise. Read once, in __shim.
: ~ i g_ukp 0

@ __lo_mac → i { ^ 2199023255553 }  // 02:00:00:00:00:01

@ __lo_ip → i { ^ ( ipv4_make 127 0 0 1 ) }

@ __lo_mask → i { ^ ( ipv4_make 255 0 0 0 ) }

@ __ms → i { ^ / ( monotonic_ns ) 1000000 }

unsafe @ __shim → *Shim {
    ? != g_shim 0 { ^ # *Shim g_shim } {}
    : *Shim sh # *Shim ( nurl_alloc Z Shim )
    : i now ( __ms )
    : i have ( netdev_open )
    // With an interface the machine's MAC is the DEVICE's — the one in
    // its config space, which the hypervisor's filters and the peer's
    // ARP table already know. Inventing one makes every frame we send
    // unanswerable.
    : i mac ? != have 0 ( netdev_mac ) ( __lo_mac )
    // …and its address is whatever DHCP says, which is not known yet.
    // Loopback works throughout regardless: 127.0.0.0/8 is ours before
    // any interface has an address (net/stack.nu).
    = . sh net ( stack_new mac ? != have 0 0 ( __lo_ip ) ? != have 0 0 ( __lo_mask ) 0 )
    // The ISS seed is the clock. RFC 793 wants a clock-driven initial
    // sequence number so an old duplicate from a previous incarnation
    // cannot be mistaken for live data, and a machine that boots into
    // the same program every time has no other source of variety.
    = . sh ts ( tstack_new . sh net & now 4294967295 )
    = . sh st ( sock_new . sh ts ( __lo_ip ) )
    = . sh peer ( vec_new [i] )
    = . sh said @ IoSaid { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
    = . sh waiters ( vec_new [Waiter] )
    = . sh w_first ( vec_new [i] )
    = . sh w_last ( vec_new [i] )
    = . sh w_free -1
    = . sh has_device have
    // nurl_alloc Z is sizeof-and-malloc, NOT calloc — a recycled block
    // arrives holding the last one's bytes, so every field is written.
    = . sh dns_ip 0
    = . sh dns_port 53
    // An interface knows its own MAC. Without this the first connect
    // to 127.0.0.1 ARPs for itself and waits a retransmit timeout for
    // the answer.
    ( sock_seed_addr . sh st ( __lo_ip ) now )
    ( sock_seed_self . sh st now )
    = g_shim # i sh
    // boot/platform_x86.c already refused a malformed address before
    // main (boot/cmdenv.c nl_parse_addr); this reads it by the same
    // rule. In NURL rather than through that C function: the Linux
    // nolibc builds link this file without the guest's boot objects.
    = g_ukp ( __parse_addr ( getenv `ukp.boottimer_addr` ) )
    // The address comes from the network, and it has to be there
    // before the first bind: a listener with a source address of
    // 0.0.0.0 checksums every segment against the wrong pseudo-header
    // and goes unanswered.
    // Told, or asked — in that order. `ip=` is the host stating a fact,
    // and a machine that was told does not then go and ask.
    ? != have 0 {
        ? ( __ip_cmdline sh ) {} { ( __dhcp_configure sh ) }
    } {}
    // `dns=ip[:port]` on the kernel command line overrides whatever
    // DHCP said — the same contract as wallclock=: the host states a
    // fact the guest cannot discover. Stated but unparseable is a
    // configuration error and panics like a bad wallclock would,
    // rather than quietly resolving against the wrong server.
    ( __dns_cmdline_override sh )
    ? != have 0 { ( __start_poller ) } {}
    ^ sh
}

& `c` @ getenv s name → s

// `0x` and one to sixteen hex digits, nothing else; 0 for anything
// malformed or absent (boot/cmdenv.c nl_parse_addr's rule).
@ __parse_addr s text → i {
    ? == # i text 0 { ^ 0 } {}
    : ( Slice u ) v ( slice_of_str text )
    : i n ( nurl_str_len text )
    ? | < n 3 > n 18 { ^ 0 } {}
    ? | != ( slice_byte v 0 ) 48 & != ( slice_byte v 1 ) 120 != ( slice_byte v 1 ) 88 { ^ 0 } {}
    : ~ i acc 0
    : ~ i k 2
    ~ < k n {
        : i c ( slice_byte v k )
        : ~ i d -1
        ? & >= c 48 <= c 57 { = d - c 48 } {}
        ? & >= c 97 <= c 102 { = d - c 87 } {}
        ? & >= c 65 <= c 70 { = d - c 55 } {}
        ? < d 0 { ^ 0 } {}
        = acc | << acc 4 d
        = k + k 1
    }
    ^ acc
}

// ── telling the platform which ports are open ───────────────────
//
// Unikraft Cloud routes nothing to a guest port until the guest says
// the port is open: its edge answers a client by connecting to the
// instance, and an instance that never announced a listener gets no
// connection at all — not a refused one, none. A Linux guest there
// announces from inside the kernel, on listen(); this is the same
// announcement, from the one place this machine listens.
//
// The note is one 64-bit store at the device's offset 0 (read from the
// platform's Linux driver, 2026-12-13):
//
//   bits 63..32  the address, in network byte order (as it sits in a
//                struct in_addr); a wildcard listener gives the
//                machine's own address, never 0.0.0.0
//   bits 31..16  the port, in network byte order
//   bit  10      UDP (unset: TCP)
//   bit   8      closed (unset: opened)
//   bits  7..0   124 — the command; 123, a byte, is "booted"
//
// TCP only. The platform's edge carries TCP; a UDP note has nothing
// to route. Loopback listeners are no one else's business.
@ __bswap32 i x → i {
    ^ | | | << & x 255 24 << & >> x 8 255 16 << & >> x 16 255 8 & >> x 24 255
}

@ __platform_port SockTab st i fd b closed → v {
    ? == g_ukp 0 { ^ } {}
    ? != ( sock_kind st fd ) ( sock_kind_listener ) { ^ } {}
    : i bound ( sock_local_ip st fd )
    ? == bound ( __lo_ip ) { ^ } {}
    : i ip ? == bound 0 ( sock_our_ip st ) bound
    : i port ( sock_local_port st fd )
    : i port_be | << & port 255 8 & >> port 8 255
    : i cmd ? closed 380 124
    ( mmio_write64 g_ukp | | << ( __bswap32 ip ) 32 << port_be 16 cmd )
}

unsafe @ __dns_cmdline_override * Shim sh → v {
    : s v ( getenv `dns` )
    ? == # i v 0 { ^ } {}
    : i n ( nurl_str_len v )
    : ~ i colon -1
    : ~ i k 0
    ~ < k n { ? == ( nurl_str_get v k ) 58 { = colon k } {} = k + k 1 }
    : ~ s ip_part v
    : ~ i port 53
    ? >= colon 0 {
        : s ipbuf ( nurl_alloc + colon 1 )
        ( nurl_memcpy ipbuf v colon )
        : *u zp # *u + # i ipbuf colon
        = . zp 0 # u 0
        = ip_part ipbuf
        = port ( nurl_str_to_int # s + # i v + colon 1 )
    } {}
    : ~ i ok 0
    ?? ( ipv4_parse ip_part ) {
        T a → { ? && > port 0 < port 65536 { = . sh dns_ip a = . sh dns_port port = ok 1 } {} }
        F → {}
    }
    ? >= colon 0 { ( nurl_free ip_part ) } {}
    ? == ok 0 {
        ( nurl_print `nurl: dns= on the kernel command line is not ip[:port]\n` )
        ( nurl_flush_stdout )
        ( nurl_exit 127 )
    } {}
}

// A device needs somebody to ask it. Every socket wait drives the
// machine while it waits, which is enough for a program that is always
// waiting for something — and not enough for a server whose every
// coroutine is parked: then nobody is left to call `netdev_rx`, the run
// queue is empty, no timer is armed, and the runtime correctly concludes
// that nothing can ever happen and aborts. It is wrong only because the
// world is bigger than this program, and the machine has an interface
// the world can knock on.
//
// So the interface gets a coroutine of its own: drive, then sleep a
// millisecond, forever. It costs one 68 KiB stack and a 1 kHz tick on a
// machine that polls its driver anyway, and it exists ONLY when there is
// a device — a loopback-only program keeps the deadlock detector's proof
// intact, because for it "nothing runnable, no timer" really is the end.
unsafe @ __poll_forever → v {
    // Adaptive cadence: 1 ms while traffic moves, backing off to
    // 16 ms when nothing has for a while. The backoff is what lets
    // the tickless idle actually idle — a fixed 1 ms poll is a
    // thousand wakeups a second whether or not a frame has arrived
    // all day — and the price is bounded and stated: the FIRST frame
    // after a quiet spell waits at most 16 ms before the machine
    // notices; everything after it is back at 1 ms. A parked TCP
    // handshake retransmits in seconds, so 16 ms is noise there.
    : ~ i cadence 1
    ~ T {
        : i moved ( __drive ( __ms ) )
        ? != moved 0 { = cadence 1 } {
            ? < cadence 16 { = cadence * cadence 2 } {}
        }
        ( nurl_fiber_sleep_ms cadence )
    }
}

unsafe @ __start_poller → v {
    : ( @ v ) body \ → v { ( __poll_forever ) }
    : *u fnp # *u body 0
    : *u env # *u body 1
    : i _f ( nurl_fiber_spawn fnp env )
}

// Put every frame the stack built onto the wire, then empty the buffer.
unsafe @ __flush_frames PktBuf out → v {
    : i n ( pktbuf_count out )
    : ~ i k 0
    ~ < k n {
        : ( Vec u ) f ( vec_new [u] )
        ( pktbuf_copy_to f out k )
        : i _t ( netdev_tx # s ( vec_data [u] f ) ( vec_len [u] f ) )
        = k + k 1
    }
    ( pktbuf_clear out )
}

// Ask for the gateway's MAC while the boot is still in `main`.
//
// The machine's first outbound frame to an unresolved next hop is not
// the frame — it is an ARP request, and the frame is the caller's to
// send again. For a server the first one is the SYN-ACK of the first
// connection it ever accepts, and the caller that sends it again is
// TCP's retransmit timer: the first client of a freshly booted machine
// waited a full second to be answered by a machine that had been
// listening for forty milliseconds. Off-subnet clients — which through
// a hypervisor's user-mode network is all of them — all route via the
// gateway, so one resolution covers them.
//
// Bounded and best-effort: a network with no gateway, or one that does
// not answer, costs the deadline once and nothing afterwards. The
// address still works; the first client just pays the second again.
unsafe @ __arp_warm * Shim sh → v {
    : NetStack net . sh net
    : i gw ( stack_gateway net )
    ? == gw 0 { ^ v } {}
    : PktBuf out ( pktbuf_new )
    : i deadline + ( __ms ) 250
    : ~ b done F
    ~ && ! done < ( __ms ) deadline {
        = done ( stack_arp_prime net gw ( __ms ) out )
        ? ! done {
            ( __flush_frames out )
            : ( Vec u ) in ( vec_with_cap [u] 2048 )
            ( vec_set_len [u] in 2048 )
            : i len ( netdev_rx # s ( vec_data [u] in ) 2048 )
            ? > len 0 {
                ( vec_set_len [u] in len )
                : RxResult _r ( stack_rx net in ( __ms ) out )
                ( __flush_frames out )
            } {}
        } {}
    }
}

// `ip=A.B.C.D/prefix` (with optional `gw=A.B.C.D`) on the kernel
// command line: a machine told what it is, instead of asking. Answers T
// when it configured the stack, F when the key is absent.
//
// This is not a convenience alternative to DHCP. It is what a machine
// needs on a network that has no DHCP server — a Firecracker tap with
// three static addresses on it, for instance — and it exists because
// measuring the stack's own behaviour means removing everything that
// answers on its behalf. Stated but unparseable panics like a bad
// `dns=` does, rather than quietly falling back to asking.
unsafe @ __ip_cmdline * Shim sh → b {
    : s v ( getenv `ip` )
    ? == # i v 0 { ^ F } {}
    : i n ( nurl_str_len v )
    : ~ i slash -1
    : ~ i k 0
    ~ < k n { ? == ( nurl_str_get v k ) 47 { = slash k } {} = k + k 1 }
    : ~ i ok 0
    : ~ i addr 0
    : ~ i mask 0
    ? >= slash 0 {
        : s ipbuf ( nurl_alloc + slash 1 )
        ( nurl_memcpy ipbuf v slash )
        : *u zp # *u + # i ipbuf slash
        = . zp 0 # u 0
        : i bits ( nurl_str_to_int # s + # i v + slash 1 )
        ?? ( ipv4_parse ipbuf ) {
            T a → {
                ? && && > bits 0 <= bits 32 ( ipv4_is_assignable a ) {
                    = addr a
                    = mask ( ipv4_mask_from_prefix bits )
                    = ok 1
                } {}
            }
            F → {}
        }
        ( nurl_free ipbuf )
    } {}
    ? == ok 0 {
        ( nurl_print `nurl: ip= on the kernel command line is not A.B.C.D/prefix\n` )
        ( nurl_flush_stdout )
        ( nurl_exit 127 )
    } {}
    // A gateway is optional: a machine whose peers are all on its own
    // subnet needs none, and inventing one would send its first
    // off-subnet packet to a host that is not there.
    : ~ i gw 0
    : s gv ( getenv `gw` )
    ? != # i gv 0 {
        ?? ( ipv4_parse gv ) {
            T g → = gw g
            F → {
                ( nurl_print `nurl: gw= on the kernel command line is not A.B.C.D\n` )
                ( nurl_flush_stdout )
                ( nurl_exit 127 )
            }
        }
    } {}
    ( stack_set_address . sh net addr mask gw )
    ( sock_set_our_ip . sh st addr )
    ( sock_seed_addr . sh st addr ( __ms ) )
    ? != gw 0 { ( __arp_warm sh ) } {}
    ^ T
}

// Run the DHCP client — the same state machine `net/dhcp.nu` covers
// with 62 host assertions — until it holds a lease or the deadline
// passes. Bounded by the CLOCK, not by a round count: the retransmit
// backoff is measured in seconds and a busy loop gets through a
// hundred thousand rounds in the time a server takes to answer once.
unsafe @ __dhcp_configure * Shim sh → v {
    : NetStack net . sh net
    : DhcpClient c ( dhcp_client_new ( stack_our_mac net ) & ( __ms ) 4294967295 )
    : i deadline + ( __ms ) 10000
    ~ && ! ( dhcp_bound c ) < ( __ms ) deadline {
        ( __dhcp_turn sh c ( __ms ) )
    }
    ? ( dhcp_bound c ) {
        ( stack_set_address net ( dhcp_our_ip c ) ( dhcp_subnet c ) ( dhcp_router c ) )
        ( sock_set_our_ip . sh st ( dhcp_our_ip c ) )
        ( sock_seed_addr . sh st ( dhcp_our_ip c ) ( __ms ) )
        // Option 6 — the resolver this network says to use. Kept on
        // the shim: name resolution is a socket-layer service here,
        // exactly where getaddrinfo keeps it on a hosted machine.
        = . sh dns_ip ( dhcp_dns c )
        ( __arp_warm sh )
    } {}
}

unsafe @ __dhcp_turn * Shim sh DhcpClient c i now → v {
    : PktBuf out ( pktbuf_new )
    : i want ( dhcp_tick c now )
    ? != want 0 {
        : ( Vec u ) msg ( vec_new [u] )
        ( dhcp_push_message msg want ( dhcp_xid c ) ( dhcp_mac c ) 0
        ? == want ( dhcp_msg_request ) ( dhcp_our_ip c ) 0
        ? == want ( dhcp_msg_request ) ( dhcp_server_id c ) 0 )
        : i _n ( stack_tx_udp_broadcast . sh net ( dhcp_src_ip c ) ( dhcp_client_port )
        ( dhcp_server_port ) ( dhcp_dest_ip c ) msg 0 ( vec_len [u] msg ) out )
        ( __flush_frames out )
    } {}
    : ~ b more T
    ~ more {
        : ( Vec u ) in ( vec_with_cap [u] 2048 )
        ( vec_set_len [u] in 2048 )
        : i len ( netdev_rx # s ( vec_data [u] in ) 2048 )
        ? > len 0 {
            ( vec_set_len [u] in len )
            : RxResult r ( stack_rx . sh net in now out )
            ? && == . r kind ( rx_udp ) == . r dst_port ( dhcp_client_port ) {
                : DhcpMsg m ( dhcp_parse in . r payload_off . r payload_len )
                ? . m valid { : b _h ( dhcp_handle c m now ) } {}
            } {}
        } { = more F }
    }
}

unsafe @ __tab → SockTab { ^ . ( __shim ) st }

// ── the waiter registry ──────────────────────────────────────────
//
// A coroutine waiting on an fd PARKS, and whoever moves the stack wakes
// it. The alternative — polling — is what this file did first, and the
// cost is not efficiency: a polling waiter is RUNNABLE, so the
// scheduler can never say "nothing can run", which is the one statement
// this runtime exists to be able to make. Two pollers then each
// conclude the other is making progress and neither ever gives up.

unsafe @ __waiter_add i fd i for_write i admit → i {
    : *Shim sh ( __shim )
    : i me ( nurl_fiber_current )
    ? == me 0 { ^ -1 } {}  // the main context cannot park inside itself
    ~ <= ( vec_len [i] . sh w_first ) fd {
        ( vec_push [i] . sh w_first -1 )
        ( vec_push [i] . sh w_last -1 )
    }
    : i last ( vec_at [i] . sh w_last fd )
    : Waiter w @ Waiter { fd for_write me admit last -1 }
    : ~ i slot . sh w_free
    ? < slot 0 {
        = slot ( vec_len [Waiter] . sh waiters )
        ( vec_push [Waiter] . sh waiters w )
    } {
        = . sh w_free . ( vec_at [Waiter] . sh waiters slot ) next
        ( vec_put [Waiter] . sh waiters slot w )
    }
    ? < last 0 { ( vec_put [i] . sh w_first fd slot ) } { ( __waiter_link . sh waiters last slot ) }
    ( vec_put [i] . sh w_last fd slot )
    ^ slot
}

// `next` (-1: nobody) comes after the waiter in place `slot`.
@ __waiter_link ( Vec Waiter ) all i slot i next → v {
    : ~ Waiter w ( vec_at [Waiter] all slot )
    = . w next next
    ( vec_put [Waiter] all slot w )
}

unsafe @ __waiter_del i slot → v {
    ? < slot 0 { ^ } {}
    : *Shim sh ( __shim )
    : Waiter w ( vec_at [Waiter] . sh waiters slot )
    ? < . w prev 0 { ( vec_put [i] . sh w_first . w fd . w next ) } { ( __waiter_link . sh waiters . w prev . w next ) }
    ? < . w next 0 { ( vec_put [i] . sh w_last . w fd . w prev ) } {
        : ~ Waiter n ( vec_at [Waiter] . sh waiters . w next )
        = . n prev . w prev
        ( vec_put [Waiter] . sh waiters . w next n )
    }
    ( vec_put [Waiter] . sh waiters slot @ Waiter { 0 0 0 0 -1 . sh w_free } )
    = . sh w_free slot
}

// Wake every parked waiter whose fd has become ready. Called after
// anything that can change readiness — frames delivered, a timer fired,
// a shutdown — and asks only the waiters of the sockets that it touched
// (sock_next_stirred). Unparking a coroutine that is not parked is banked
// as a permit by the runtime, so waking one that is mid-check is harmless.
// Of the coroutines that wait to accept on one listener, as many as there
// are connections for (AGORA-1733), the driving one among them; all of them
// when it is shut.
unsafe @ __wake_ready → v {
    : *Shim sh ( __shim )
    : i me ( nurl_fiber_current )
    : ~ i fd ( sock_next_stirred . sh st )
    ~ >= fd 0 {
        : ~ i k ? < fd ( vec_len [i] . sh w_first ) ( vec_at [i] . sh w_first fd ) -1
        // (0 connections and yet ready: shut, and nobody is counted)
        : i waiting ? < k 0 0 ( sock_accepts_waiting . sh st fd )
        : ~ i left ? > waiting 0 waiting -1
        ~ >= k 0 {
            : Waiter w ( vec_at [Waiter] . sh waiters k )
            ? ( __ready fd . w wr ) {
                ? == . w adm 0 { ? != . w coro me { : i _w ( nurl_fiber_unpark . w coro ) } {} } {
                    ? != left 0 {
                        = left - left 1
                        ? != . w coro me { ( nurl_bare_unpark_admit . w coro ) } {}
                    } {}
                }
            } {}
            = k . w next
        }
        = fd ( sock_next_stirred . sh st )
    }
}

// ── driving the machine ──────────────────────────────────────────

// One turn of the event loop: deliver what the stack has queued, then
// let its timers run. Returns 1 if anything happened.
// Where a frame goes. A frame addressed to our own MAC is a frame for
// us — that is what `net/stack.nu` routes 127.0.0.0/8 and our own
// address to — and it never reaches the wire. Everything else does.
//
// One interface plus loopback, decided per frame by the destination
// MAC, is the whole routing table. It is enough because it is the
// truth about this machine.
unsafe @ __frame_is_local ( Vec u ) f → b {
    : *Shim sh ( __shim )
    : EthHdr eh ( eth_parse f )
    ? ! . eh valid { ^ T } {}
    ^ == . eh dst ( stack_our_mac . sh net )
}

unsafe @ __drive i now → i {
    : *Shim sh ( __shim )
    : SockTab st . sh st
    : ~ i moved 0

    // Out first: whatever the stack queued goes to the wire or back
    // through the door, one frame at a time.
    : PktBuf w ( sock_take_out st )
    : i n ( pktbuf_count w )
    : ~ i k 0
    : ( Vec u ) f ( vec_new [u] )
    ~ < k n {
        ( vec_clear [u] f )
        ( pktbuf_copy_to f w k )
        ? ( __frame_is_local f ) {
            : i _r ( sock_rx st f now )
        } {
            : i _t ( netdev_tx # s ( vec_data [u] f ) ( vec_len [u] f ) )
        }
        = moved + moved 1
        = k + k 1
    }

    // Then in: everything the device has for us.
    ? != . sh has_device 0 {
        : ~ b more T
        : ( Vec u ) in ( vec_with_cap [u] 2048 )
        ~ more {
            ( vec_set_len [u] in 2048 )
            : i len ( netdev_rx # s ( vec_data [u] in ) 2048 )
            ? > len 0 {
                ( vec_set_len [u] in len )
                : i _r ( sock_rx st in now )
                = moved + moved 1
            } { = more F }
        }
    } {}

    ? > moved 0 { ( __wake_ready ) ^ 1 } {}
    ? > ( sock_tick st now ) 0 { ( __wake_ready ) ^ 1 } {}
    ^ 0
}

@ __ready i fd i for_write → b {
    : SockTab st ( __tab )
    ? == for_write 2 { ^ | ( sock_readable st fd ) ( sock_writable st fd ) } {}
    ? != for_write 0 { ^ ( sock_writable st fd ) } {}
    ^ ( sock_readable st fd )
}

// How long may this waiter park? The earliest of the stack's own next
// deadline (a retransmit, a persist probe, TIME_WAIT) and whatever is
// left of the caller's timeout. -1 = neither: park until woken, and if
// nobody ever does, the scheduler's own detector says so — with every
// waiter parked and no timer armed, "nothing is runnable" is a proof
// again rather than a symptom.
@ __park_ms i now i timeout_ms i start → i {
    : i tmo ( sock_next_timeout ( __tab ) now )
    : ~ i d -1
    ? >= tmo 0 { = d ? > tmo 0 tmo 1 } {}
    ? > timeout_ms 0 {
        : i left - timeout_ms - now start
        : i l ? > left 0 left 0
        ? || < d 0 < l d { = d l } {}
    } {}
    ^ d
}

// Wait until `fd` is ready. The REACTOR contract, same as the hosted
// runtime_ffi.c reactor: timeout_ms > 0 is a deadline, timeout_ms < 0
// waits for ever, and timeout_ms == 0 is a POLL — answer "is it ready
// right now" and return without waiting. 1 = ready, 0 = the deadline
// passed (or a poll found nothing), -1 = nothing can ever make it
// ready (see the header), which a wait with a deadline never says: it
// takes its time, as a kernel's does.
//
// The zero case is load-bearing, not a degenerate deadline: callers
// probe readiness with 0 to decide whether a read would block (the
// HTTP/2 pump drains frames while `wait_read(fd, 0)` says yes). Before
// it was distinguished, 0 fell into "no deadline" — and the probe
// blocked. Nobody noticed while nothing else armed a timer: with the
// machine fully idle the deadlock detector answered -1, which reads as
// "not readable" and let the pump continue by accident. The moment a
// peer's read parked WITH a deadline, the probe really waited — for the
// peer's whole timeout — and both sides starved each other into it.
//
// On a coroutine this PARKS: it registers on the fd, and whoever moves
// the stack wakes it. On the main context — which cannot park inside
// the scheduler it is — it drives the scheduler a step at a time, and a
// step that runs nothing, with no frames queued and no device, is the
// end of the road for this wait. Either way it blocks only once its own
// drives have left no frame queued.
//
// `admit` 1 is an accept's wait: woken, it runs ahead of everything
// queued (nurl_reactor_wait_accept).
@ __wait i fd i for_write i timeout_ms → i { ^ ( __wait_k fd for_write timeout_ms 0 ) }

unsafe @ __wait_k i fd i for_write i timeout_ms i admit → i {
    ? == timeout_ms 0 {
        // A poll still drives once: readiness on this machine only
        // changes when someone moves the stack, so "right now" means
        // "after delivering what is already queued".
        ? ( __ready fd for_write ) { ^ 1 } {}
        : i _m ( __drive ( __ms ) )
        ^ ? ( __ready fd for_write ) 1 0
    } {}
    : i start ( __ms )
    // (Joined where the wait first blocks: a number that names no socket is
    // ready at once, and the list has a place for every number below its last.)
    : ~ i slot -1
    : ~ i rc -1
    : ~ b again T
    ~ again {
        // a wakeable wait woken (runtime_bare.c): it ends, ready or not
        ? != 0 ( nurl_bare_io_woken ) { = rc 2 = again F continue } {}
        ? ( __ready fd for_write ) { = rc 1 = again F } {
            : i now ( __ms )
            : i moved ( __drive now )
            ? ( __ready fd for_write ) { = rc 1 = again F } {
                // Block only on a quiet stack. Delivering a frame queues
                // the answer to it: the ACK a segment is owed, the data
                // a window update releases. Those frames are what can
                // make this fd ready, and blocking with them queued
                // sleeps until the next TIMER while they wait for a
                // drive nobody else will make. Measured (Agora #143):
                // every window of a loopback bulk send then waited for
                // the sender's park to run out. Each RTT sample held that
                // wait, so the RTO, and with it the next wait, grew 1.6×
                // a window: 13 s for a 4 MB send that takes 0.2 s hosted.
                ? == 0 ( sock_pending_frames ( __tab ) ) {
                    ? < slot 0 { = slot ( __waiter_add fd for_write admit ) } {}
                    ? >= slot 0 {
                        : i unused ( nurl_bare_park_ms ( __park_ms now timeout_ms start ) )
                    } {
                        ? && == ( nurl_bare_poll ) 0 == 0 . ( __shim ) has_device {
                            // Nobody will make it ready. A wait with a
                            // deadline takes that long all the same, or a
                            // loop around it spins.
                            ? > timeout_ms 0 {
                                : i _s ( nurl_sleep_blocking_ms ( __park_ms ( __ms ) timeout_ms start ) )
                            } {
                                = rc -1
                                = again F
                            }
                        } {}
                    }
                } {}
                ? && again > timeout_ms 0 {
                    ? >= - ( __ms ) start timeout_ms { = rc 0 = again F } {}
                } {}
            }
        }
    }
    ( __waiter_del slot )
    ^ rc
}

// A socket's timeout in `__wait`'s reactor vocabulary: `sock_timeout`
// says 0 for "none set", which to a blocking socket means "wait for
// ever" — the reactor spells that -1, and its 0 means "do not wait at
// all". Translate here, once, so no caller hands the reactor a poll
// when it meant a block.
@ __block_ms i tmo → i { ^ ? > tmo 0 tmo - 0 1 }

// The blocking/non-blocking decision, in one place. Returns 1 when the
// caller should retry the operation, 0 when it should report `err`.
@ __should_retry i fd i for_write → i {
    : SockTab st ( __tab )
    ? ( sock_is_nonblock st fd ) { ^ 0 } {}
    : i tmo ? != for_write 0 ( sock_write_wait_ms st fd ( monotonic_ns ) ) ( __block_ms ( sock_timeout st fd ) )
    ? == tmo 0 { ^ 0 } {}
    : i r ( __wait fd for_write tmo )
    ? == r 1 { ^ 1 } {}
    // A deadline that passed is SO_RCVTIMEO firing, which the socket
    // ABI reports as NetTimeout — the same code as EAGAIN, and the
    // caller above already knows the difference from context.
    ^ 0
}

// ── the ABI ──────────────────────────────────────────────────────

// What the calls were told, and the running coroutine (the main context
// included; never 0).
: IoNow { IoSaid said i who }

unsafe @ __io_now → IoNow { ^ @ IoNow { . ( __shim ) said + ( nurl_fiber_current ) 1 } }

// What went wrong is asked for after the call, by the coroutine that made it,
// while another may read from or write to the same connection: a caller is told
// of its own call, as errno is a thread's.
@ nurl_tcp_err_kind i handle → i {
    : IoNow io ( __io_now )
    : i slot - handle 3
    ? && >= slot 0 < slot ( vec_len [i] . . io said w_by ) {
        ? == ( vec_at [i] . . io said w_by slot ) . io who { ^ ( vec_at [i] . . io said w_err slot ) } {}
        ? >= ( vec_at [i] . . io said r_err slot ) 0 { ^ ( vec_at [i] . . io said r_err slot ) } {}
    } {}
    ^ ( sock_err ( __tab ) handle )
}

// The place of `conn`, made if there is none; -1 for no connection's number.
@ __io_slot IoSaid said i conn → i {
    : i slot - conn 3
    // (closed while its reader was parked: the number is the next socket's)
    ? || < slot 0 == ( sock_kind ( __tab ) conn ) ( sock_kind_free ) { ^ -1 } {}
    ~ <= ( vec_len [i] . said w_by ) slot {
        ( vec_push [i] . said r_err -1 )
        ( vec_push [i] . said w_err -1 )
        ( vec_push [i] . said w_by 0 )
    }
    ^ slot
}

// A read of `conn` ends with `err` (0: none), and `answer` is what it answers.
@ __read_ends i conn i err i answer → i {
    : IoNow io ( __io_now )
    : i slot ( __io_slot . io said conn )
    ? >= slot 0 {
        : b _e ( vec_set [i] . . io said r_err slot err )
        // (only its own: another may write meanwhile)
        ? == ( vec_at [i] . . io said w_by slot ) . io who { : b _w ( vec_set [i] . . io said w_by slot 0 ) } {}
    } {}
    ^ answer
}

// … a write.
@ __write_ends i conn i err i answer → i {
    : IoNow io ( __io_now )
    : i slot ( __io_slot . io said conn )
    ? >= slot 0 {
        : b _e ( vec_set [i] . . io said w_err slot err )
        : b _w ( vec_set [i] . . io said w_by slot . io who )
    } {}
    ^ answer
}

@ nurl_tcp_get_fd i handle → i { ^ handle }

@ nurl_tcp_set_nonblock i handle i on → v {
    ( sock_set_nonblock ( __tab ) handle != on 0 )
}

@ nurl_tcp_set_timeout i handle i ms → v { ( sock_set_timeout ( __tab ) handle ms ) }

// This provider owns its bounded TCP queues; it has no native SO_SNDBUF.
@ nurl_tcp_set_send_buffer i handle i bytes → i { ^ 8 }

// What a read on this socket should wait for, in ms; 0 = for ever. The
// fiber path in std/net.nu asks, because it parks on the reactor rather
// than on SO_RCVTIMEO and has to be told the deadline.
@ nurl_tcp_timeout_ms i handle → i { ^ ( sock_timeout ( __tab ) handle ) }

@ nurl_tcp_set_write_deadline i handle i ns → v {
    ( sock_set_write_deadline ( __tab ) handle ns )
}

@ nurl_tcp_write_deadline i handle → i {
    ^ ( sock_write_deadline ( __tab ) handle )
}

@ nurl_tcp_write_wait_ms i handle → i {
    ^ ( sock_write_wait_ms ( __tab ) handle ( monotonic_ns ) )
}

@ nurl_tcp_ref i handle → v { ( sock_ref ( __tab ) handle ) }

@ nurl_tcp_unref i handle → v { ( nurl_tcp_close handle ) }

// A connection shut from another context (the HTTP server's drain): the
// same shut as a listener's, and the same wake; with `both` the peer is told
// the end first, after what was written.
@ nurl_tcp_conn_shutdown i handle i both → v {
    ? != both 0 { : b _f ( sock_finish ( __tab ) handle ( __ms ) ) ( __drive ( __ms ) ) } {}
    ( sock_shutdown ( __tab ) handle )
    ( __wake_ready )
}

// The end of what this side sends. A writer parked on the connection has to
// wake and find that out.
@ nurl_tcp_finish i handle → i {
    ? ! ( sock_finish ( __tab ) handle ( __ms ) ) { ^ 0 } {}
    ( __drive ( __ms ) )
    ( __wake_ready )
    ^ 1
}

@ nurl_tcp_shutdown i handle → v {
    ( sock_shutdown ( __tab ) handle )
    // A shut fd reports itself ready so a waiter wakes and finds the
    // error — but only if something wakes it. Nothing else will: this
    // path emits no frames.
    ( __wake_ready )
}

unsafe @ nurl_tcp_close i handle → v {
    : *Shim sh ( __shim )
    ( __platform_port . sh st handle T )
    ( __peer_forget sh handle )
    ( sock_close . sh st handle ( __ms ) )
    // Anyone parked on this fd has to wake and find it gone. Closing a
    // listener from another context IS how a server is stopped — the
    // workers are parked in accept and nothing else is going to move
    // the stack on their behalf.
    ( __wake_ready )
    // Give the FIN a chance to leave and be answered. A close that
    // returns before its own frames are on the wire would strand the
    // peer on a connection this side has already forgotten — on a
    // hosted socket the kernel does this after the process is gone.
    : ~ i k 0
    ~ && < k 8 > ( sock_pending_frames . sh st ) 0 {
        ( __drive ( __ms ) )
        = k + k 1
    }
}

// The address to bind or connect to. This machine has exactly one
// address, so anything that is neither it nor the wildcard is not
// reachable from here — and saying so is better than binding
// something the caller did not ask for.
@ __resolve s host → i {
    ?? ( ipv4_parse host ) {
        T a → a
        F → -1
    }
}

@ nurl_tcp_listen s host i port i backlog → i {
    : SockTab st ( __tab )
    : i ip ( __resolve host )
    ? < ip 0 { ^ ( sock_err_fd st ( sock_err_bind ) ) } {}
    ? && != ip 0 != ip ( __lo_ip ) { ^ ( sock_err_fd st ( sock_err_bind ) ) } {}
    : i fd ( sock_listen st ip port backlog )
    ? >= fd 0 { ( __platform_port st fd F ) } {}
    ^ fd
}

// One stack, one socket per port: SO_REUSEPORT has nothing to spread
// across, so the options are ignored.
@ nurl_tcp_listen_opts s host i port i backlog i flags → i {
    ^ ( nurl_tcp_listen host port backlog )
}

@ nurl_tcp_accept i listener → i {
    : SockTab st ( __tab )
    ~ T {
        : i fd ( sock_accept st listener )
        ? >= fd 0 { ^ fd } {}
        : i err - 0 fd
        ? != err ( sock_err_again ) { ^ ( sock_err_fd st err ) } {}
        ? == ( __should_retry listener 0 ) 0 {
            ^ ( sock_err_fd st ( sock_err_again ) )
        } {}
    }
    ^ ( sock_err_fd st ( sock_err_other ) )
}

// Blocking connect: the handle comes back either connected or
// carrying the error, which is the contract every caller of
// `tcp_connect` is written against.
@ nurl_tcp_connect s host i port → i {
    ^ ( nurl_tcp_connect_ms host port 0 )
}

// Milliseconds left until the absolute `deadline` (`__ms` clock), never
// below 0 — which `__wait` reads as "do not wait", i.e. timed out.
@ __left_ms i deadline → i {
    : i l - deadline ( __ms )
    ^ ? > l 0 l 0
}

// One connect to one address: the connected fd, or the error as a
// NEGATIVE number with nothing left allocated — so trying the next
// address leaks no handle, and only the final answer becomes an error fd.
@ __connect_one SockTab st i ip i port i ms i deadline → i {
    : i fd ( sock_connect st ip port 0 ( __ms ) )
    : i e0 ( sock_err st fd )
    ? != e0 0 {
        ( sock_close st fd ( __ms ) )
        ^ - 0 e0
    } {}
    ~ T {
        : i s ( sock_status st fd )
        ? == s ( sock_conn_ready ) { ^ fd } {}
        ? == s ( sock_conn_failed ) {
            ( sock_close st fd ( __ms ) )
            ^ - 0 ( sock_err_closed )
        } {}
        // Not there yet. A pending connection becomes writable exactly
        // when it is established, so the ordinary wait does the job.
        : i r ( __wait fd 1 ? > ms 0 ( __left_ms deadline ) ( __block_ms ( sock_timeout st fd ) ) )
        ? != r 1 {
            ( sock_close st fd ( __ms ) )
            ^ - 0 ? == r 0 ( sock_err_again ) ( sock_err_closed )
        } {}
    }
    ^ - 0 ( sock_err_other )
}

// Where a connect goes. The hosted runtime's connect takes a NAME as
// readily as an address (getaddrinfo inside), and std/net hands the
// caller's host straight through — so here a name is resolved too, by
// the same resolver nurl_dns_resolve answers from. Every address it
// answers is tried in order, as the hosted contract says (std/net.nu),
// and the lookup is inside the caller's deadline: a resolver that does
// not answer is a NetTimeout, not a NetOther three seconds later.
@ __resolve_all s host i deadline → ( Vec i ) {
    : ( Vec i ) ips ( vec_new [i] )
    : s answers ( __dns_resolve_names host deadline )
    : ( Slice u ) av ( slice_of_str answers )
    : i n ( nurl_str_len answers )
    : ~ String one ( string_new )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte av k )
        ? == c 10 {
            ?? ( ipv4_parse ( string_data one ) ) { T a → { ( vec_push [i] ips a ) } F → {} }
            = one ( string_new )
        } { ( string_push_char one c ) }
        = k + k 1
    }
    ^ ips
}

// `nurl_tcp_connect` with a deadline over the whole call (`ms` <= 0 =
// none): the hosted runtime's contract, a timed-out connect reports
// NetTimeout (`sock_err_again`). Waiting here already lets every other
// coroutine run — the wait loop is the scheduler's customer.
@ nurl_tcp_connect_ms s host i port i ms → i {
    : i deadline ? > ms 0 + ( __ms ) ms 0
    : SockTab st ( __tab )
    : i lit ( __resolve host )
    : ~ ( Vec i ) ips ( vec_new [i] )
    ? >= lit 0 { ( vec_push [i] ips lit ) } { = ips ( __resolve_all host deadline ) }
    : i nips ( vec_len [i] ips )
    ? == nips 0 {
        ? & > deadline 0 >= ( __ms ) deadline { ^ ( sock_err_fd st ( sock_err_again ) ) } {}
        ^ ( sock_err_fd st ( sock_err_other ) )
    } {}
    : ~ i last ( sock_err_other )
    : ~ i k 0
    ~ < k nips {
        ? & > deadline 0 >= ( __ms ) deadline { ^ ( sock_err_fd st ( sock_err_again ) ) } {}
        : i r ( __connect_one st ( vec_at [i] ips k ) port ms deadline )
        ? >= r 0 { ^ r } {}
        = last - 0 r
        = k + k 1
    }
    ^ ( sock_err_fd st last )
}

unsafe @ nurl_tcp_read i conn s buf i cap → i {
    : SockTab st ( __tab )
    ? <= cap 0 { ^ 0 } {}
    ~ T {
        : ( Vec u ) tmp ( vec_new [u] )
        : i n ( sock_read st conn tmp cap ( __ms ) )
        ? > n 0 {
            ( nurl_memcpy buf # s ( vec_data [u] tmp ) n )
            ^ ( __read_ends conn 0 n )
        } {}
        ? == n 0 { ^ ( __read_ends conn 0 0 ) } {}
        : i err - 0 n
        ? != err ( sock_err_again ) { ^ ( __read_ends conn err -1 ) } {}
        ? == ( __should_retry conn 0 ) 0 { ^ ( __read_ends conn err -1 ) } {}
    }
    ^ -1
}

unsafe @ nurl_tcp_write i conn * u buf i len → i {
    : SockTab st ( __tab )
    ? <= len 0 { ^ 0 } {}
    : ( Vec u ) src ( vec_new [u] )
    ( bytes_extend_raw src buf len )
    // A BLOCKING write writes everything. The socket layer accepts what
    // fits in the send queue and says so, which is right for a
    // non-blocking fd — but `tcp_write_all`'s synchronous path issues
    // exactly one call and treats what comes back as the whole thing,
    // because that is what send(2) on a blocking socket does. A short
    // count there is not a slow write, it is silent data loss, and a
    // 64 KB send buffer makes it reachable with one ordinary HTTP body.
    //
    // No early `^` inside the loop: the Vec built above has one owner
    // and one release, and NURL has no `break` to jump to it from.
    : ~ i sent 0
    : ~ i rc -1
    : ~ i told 0
    : ~ b again T
    ~ again {
        ? == ( sock_write_wait_ms st conn ( monotonic_ns ) ) 0 {
            = told ( sock_err_again )
            = rc ? > sent 0 sent -1
            = again F
        } {
            : i n ( sock_write st conn src sent - len sent ( __ms ) )
            ? > n 0 {
                = sent + sent n
                // Push what was queued out of the door: the caller's next
                // act is usually to wait for the answer, and the peer
                // cannot answer bytes that never left.
                ( __drive ( __ms ) )
                ? >= sent len { = rc sent = again F } {
                    ? ( sock_is_nonblock st conn ) { = rc sent = again F } {}
                }
            } {
                : i err - 0 n
                ? != err ( sock_err_again ) {
                    = told err
                    = rc ? > sent 0 sent -1
                    = again F
                } {
                    ? == ( __should_retry conn 1 ) 0 {
                        = told err
                        = rc ? > sent 0 sent -1
                        = again F
                    } {}
                }
            }
        }
    }
    ^ ( __write_ends conn told rc )
}

unsafe @ nurl_tcp_read_nowait i conn * u buf i len → i {
    : SockTab st ( __tab )
    : b previous ( sock_is_nonblock st conn )
    ( sock_set_nonblock st conn T )
    : i got ( nurl_tcp_read conn buf len )
    ( sock_set_nonblock st conn previous )
    ^ got
}

unsafe @ nurl_tcp_write_nowait i conn * u buf i len → i {
    : SockTab st ( __tab )
    ? == ( sock_write_wait_ms st conn ( monotonic_ns ) ) 0 { ^ ( __write_ends conn ( sock_err_again ) -1 ) } {}
    : b previous ( sock_is_nonblock st conn )
    ( sock_set_nonblock st conn T )
    : i written ( nurl_tcp_write conn buf len )
    ( sock_set_nonblock st conn previous )
    ^ written
}

@ nurl_tcp_wait_io i fd i events i timeout_ms → i {
    ? == & events 3 0 { ^ -1 } {}
    : ~ i wait timeout_ms
    ? != & events 2 0 {
        : i remaining ( sock_write_wait_ms ( __tab ) fd ( monotonic_ns ) )
        ? == remaining 0 { ^ 0 } {}
        ? & >= remaining 0 | < wait 0 < remaining wait { = wait remaining } {}
    } {}
    : i direction ? == & events 3 3 2 ? != & events 2 0 1 0
    ^ ( __wait fd direction wait )
}

unsafe @ nurl_reactor_wait_io i fd i events i timeout_ms → i {
    ^ ( nurl_tcp_wait_io fd events timeout_ms )
}

// Two-segment write (std/net.nu's `tcp_write_all2` → head + body in one
// call). The sans-IO stack has no scatter/gather send, so it is two
// writes under nurl_tcp_write2's contract: the count spans both
// segments, head first, and a short head is a short total.
unsafe @ nurl_tcp_write2 i conn * u b1 i n1 * u b2 i n2 → i {
    ? <= n1 0 { ^ ( nurl_tcp_write conn b2 n2 ) } {}
    : i w1 ( nurl_tcp_write conn b1 n1 )
    ? | < w1 n1 <= n2 0 { ^ w1 } {}
    : i w2 ( nurl_tcp_write conn b2 n2 )
    ^ ? < w2 0 w1 + w1 w2
}

// No kernel to hand TLS to and no page cache to send from: the kTLS
// entry points answer "not here" (std/tls.nu keeps its own record layer,
// tls_ktls reports 0) and a sendfile is unsupported (-2), so
// std/net.nu's tcp_sendfile reads the file and writes it instead.
@ nurl_ktls_supported → i { ^ 0 }

unsafe @ nurl_ktls_set i conn i dir i cipher * u key * u iv i seq → i { ^ -1 }

unsafe @ nurl_ktls_send i conn i rtype * u buf i n → i { ^ -1 }

unsafe @ nurl_ktls_recv i conn * u buf i n i nowait → i { ^ -1 }

@ nurl_ktls_rtype i conn → i { ^ 0 }

@ nurl_tcp_sendfile i conn i fd i off i n → i { ^ -2 }

@ nurl_reactor_wait_read i fd i timeout_ms → i { ^ ( __wait fd 0 timeout_ms ) }

// An accept's wait: the read wait, and the waiter, once its listener is
// ready, runs ahead of everything queued (Admission, stdlib/runtime_ffi.c
// under "Service order"). Accepting is how a connection enters the run
// queue; at the tail of the queue it waited a whole pass first.
@ nurl_reactor_wait_accept i fd i timeout_ms → i { ^ ( __wait_k fd 0 timeout_ms 1 ) }

@ nurl_reactor_wait_write i fd i timeout_ms → i { ^ ( __wait fd 1 timeout_ms ) }

// Whether a connection waits in `listener`'s accept queue, taking none:
// 1 yes, 0 not within `timeout_ms` (< 0 waits for ever, 0 answers after
// one drive of the stack). An accept's readiness wait, without the
// accept and without admission (stdlib/runtime_ffi.c has the hosted one).
@ nurl_tcp_listener_pending i listener i timeout_ms → i {
    ^ ? > ( __wait_k listener 0 timeout_ms 0 ) 0 1 0
}

// ── addresses ────────────────────────────────────────────────────

@ __addr_string i ip i port → s {
    : String s1 ( ipv4_str ip )
    : s a ( nurl_str_cat3 ( string_data s1 ) `:` ( nurl_str_int port ) )
    ^ a
}

// OWNED "ip:port" — the caller frees it. The counterpart of binding
// port 0: the stack picked the port and this is how the program that
// asked finds out.
@ nurl_tcp_local_addr i handle → s {
    : SockTab st ( __tab )
    ^ ( __addr_string ( sock_local_ip st handle ) ( sock_local_port st handle ) )
}

// "ip:port" as a pointer the compiler does NOT track, for a cache that
// outlives the call that filled it.
//
// This is the one place the distinction matters. `__addr_string`
// returns a TRACKED owned string, and auto-drop releases it when the
// function that made it returns — which is exactly right when the
// value is returned, and exactly wrong when it is stashed in a table as
// an integer, where the compiler cannot see that ownership moved. The
// first version of the UDP cache did the second thing and handed
// callers a pointer to freed memory: `peer=0Tp#~` where an address
// belonged.
unsafe @ __addr_own i ip i port → i {
    : s a ( __addr_string ip port )
    : i n ( nurl_str_len a )
    : s p # s ( nurl_alloc + n 1 )
    ( nurl_memcpy p a + n 1 )
    ^ # i p
}

// BORROWED — the contract says the view lives as long as the
// connection does, so the string is cached per fd and released by
// close. A fresh allocation per call would leak on every caller that
// (correctly, per that contract) does not free it.
unsafe @ nurl_tcp_peer_addr i conn → s {
    : *Shim sh ( __shim )
    : i slot - conn 3
    ? < slot 0 { ^ `` } {}
    ~ <= ( vec_len [i] . sh peer ) slot { ( vec_push [i] . sh peer 0 ) }
    : i cached ?? ( vec_get [i] . sh peer slot ) { T x → x F → 0 }
    ? != cached 0 { ^ # s cached } {}
    : i a ( __addr_own ( sock_peer_ip . sh st conn ) ( sock_peer_port . sh st conn ) )
    : b _ok ( vec_set [i] . sh peer slot a )
    ^ # s a
}

// What is kept beside a number whose socket closes: the next one of that number
// has read and written nothing yet.
unsafe @ __peer_forget * Shim sh i conn → v {
    : i slot - conn 3
    ? && >= slot 0 < slot ( vec_len [i] . . sh said w_by ) {
        : b _r ( vec_set [i] . . sh said r_err slot -1 )
        : b _w ( vec_set [i] . . sh said w_by slot 0 )
    } {}
    ? || < slot 0 >= slot ( vec_len [i] . sh peer ) { ^ } {}
    : i cached ?? ( vec_get [i] . sh peer slot ) { T x → x F → 0 }
    ? == cached 0 { ^ } {}
    ( nurl_free # s cached )
    : b _ok ( vec_set [i] . sh peer slot 0 )
}

// ── UDP ──────────────────────────────────────────────────────────
//
// Same shape as the TCP half: the socket layer answers `again` and
// this file decides what waiting means. A datagram socket has less to
// wait for — there is no handshake and no window — so only the receive
// side ever blocks.

// Both entry points bind here. Neither calls the other: each is an FFI
// name to a program that links this shim, and a safe function may not
// call one.
@ __udp_bind_at s host i port b reuse_port → i {
    : SockTab st ( __tab )
    : i ip ( __resolve host )
    // An empty host means "any address", the way `udp_bind \`\` 0` spells
    // a wildcard bind.
    : i want ? < ip 0 ? == 0 ( nurl_str_len host ) 0 -1 ip
    ? < want 0 { ^ ( sock_err_fd st ( sock_err_bind ) ) } {}
    ? && != want 0 != want ( __lo_ip ) { ^ ( sock_err_fd st ( sock_err_bind ) ) } {}
    ^ ( sock_udp_bind_opts st want port reuse_port )
}

@ nurl_udp_bind s host i port → i { ^ ( __udp_bind_at host port F ) }

// SO_REUSEPORT is flags bit 1 (std/udp.nu): sockets that all ask share
// the port, and the stack spreads its datagrams over them by peer.
@ nurl_udp_bind_opts s host i port i flags → i { ^ ( __udp_bind_at host port != & flags 1 0 ) }

// `udp_close`: the socket stops (its reads answer closed) and keeps its
// slot, which its last owner frees with nurl_udp_close — freed here, the
// slot could be another socket's by the time that owner closed it.
unsafe @ nurl_udp_shutdown i handle → v {
    ( sock_shutdown ( __tab ) handle )
    ( __wake_ready )
}

unsafe @ nurl_udp_close i handle → v {
    : *Shim sh ( __shim )
    ( __peer_forget sh handle )
    ( sock_close . sh st handle ( __ms ) )
    ( __wake_ready )
}

@ nurl_udp_err_kind i handle → i { ^ ( sock_err ( __tab ) handle ) }

@ nurl_udp_get_fd i handle → i { ^ handle }

// IPv4 only, and it says so rather than guessing: this stack has no
// IPv6 and a caller that branches on the family should take the branch
// that is true.
@ nurl_udp_family i handle → i { ^ 4 }

@ nurl_udp_set_nonblock i handle i on → v {
    ( sock_set_nonblock ( __tab ) handle != on 0 )
}

@ nurl_udp_set_timeout i handle i ms → v { ( sock_set_timeout ( __tab ) handle ms ) }

@ nurl_udp_connect i handle s host i port → i {
    : SockTab st ( __tab )
    : i ip ( __resolve host )
    ? < ip 0 { ^ -1 } {}
    ? < ( sock_udp_connect st handle ip port ) 0 { ^ -1 } {}
    ^ 0
}

unsafe @ __udp_send SockTab st i handle i ip i port * u buf i n → i {
    // NOT `n <= 0 → 0`. A zero-length datagram is a datagram: it is
    // sent, it arrives, and the receiver reads 0 bytes — which is a
    // different fact from "nothing has arrived yet". Short-circuiting
    // here sent nothing and reported success, so the peer's receive
    // timed out with no explanation on either side.
    ? < n 0 { ^ -1 } {}
    : ( Vec u ) src ( vec_new [u] )
    ( bytes_extend_raw src buf n )
    : i r ? >= ip 0 ( sock_udp_send_to st handle ip port src 0 n ( __ms ) )
    ( sock_udp_send st handle src 0 n ( __ms ) )
    // Whatever went out is on the wire before this returns: on
    // loopback the datagram IS delivered by the same call chain, and a
    // send that left frames queued would make the peer's next receive
    // depend on somebody else moving the stack.
    ( __drive ( __ms ) )
    ? < r 0 { ^ -1 } {}
    ^ r
}

unsafe @ nurl_udp_send_to i handle * u buf i n s host i port → i {
    : SockTab st ( __tab )
    : i ip ( __resolve host )
    ? < ip 0 {
        ^ -1
    } {}
    ^ ( __udp_send st handle ip port buf n )
}

unsafe @ nurl_udp_send i handle * u buf i n → i {
    ^ ( __udp_send ( __tab ) handle -1 0 buf n )
}

unsafe @ __udp_recv i handle s buf i n → i {
    : SockTab st ( __tab )
    ? <= n 0 { ^ 0 } {}
    ~ T {
        : ( Vec u ) tmp ( vec_new [u] )
        : i got ( sock_udp_recv_from st handle tmp n )
        ? > got 0 {
            ( nurl_memcpy buf # s ( vec_data [u] tmp ) got )
            ( __udp_cache_peer handle )
            ^ got
        } {}
        // A zero-length datagram is a datagram: it must be delivered,
        // not mistaken for "nothing arrived". That is the difference
        // between UDP and a stream, and the test that pins it sends an
        // empty payload on purpose.
        ? == got 0 {
            ( __udp_cache_peer handle )
            ^ 0
        } {}
        : i err - 0 got
        ? != err ( sock_err_again ) { ^ -1 } {}
        ? == ( __should_retry handle 0 ) 0 { ^ -1 } {}
    }
    ^ -1
}

unsafe @ nurl_udp_recv_from i handle * u buf i n → i { ^ ( __udp_recv handle buf n ) }

// ── address-carrying UDP (§18b-ii) ───────────────────────────────
//
// The 24-byte NurlUdpAddr the hosted runtime documents in
// runtime_ffi.c: [0] family · [2..4) port BE · [4..8) IPv4 octets.
// This stack is IPv4-only, so family is always 4 on the way out and
// anything but 4 is refused on the way in.

unsafe @ __udp_addr_put s addr i ip i port → v {
    ( nurl_memset addr 0 24 )
    : *u ap # *u addr
    = . ap 0 # u 4
    = . ap 2 # u & >> port 8 255
    = . ap 3 # u & port 255
    = . ap 4 # u ( ipv4_octet ip 0 )
    = . ap 5 # u ( ipv4_octet ip 1 )
    = . ap 6 # u ( ipv4_octet ip 2 )
    = . ap 7 # u ( ipv4_octet ip 3 )
}

unsafe @ __udp_addr_ip s addr → i {
    // Raw byte reads: `nurl_str_get` is a C-string accessor that stops
    // at the first NUL, and byte 1 of an address is always 0.
    : *u ap # *u addr
    ? != # i . ap 0 4 { ^ -1 } {}
    ^ ( ipv4_make # i . ap 4 # i . ap 5 # i . ap 6 # i . ap 7 )
}

unsafe @ __udp_addr_port s addr → i {
    : *u ap # *u addr
    ^ | << # i . ap 2 8 # i . ap 3
}

unsafe @ nurl_udp_recv_into i handle * u buf i cap * u addr_out → i {
    : i got ( __udp_recv handle buf cap )
    ? < got 0 { ^ got } {}
    ? != # i addr_out 0 {
        : SockTab st ( __tab )
        ( __udp_addr_put addr_out ( sock_udp_last_ip st handle ) ( sock_udp_last_port st handle ) )
    } {}
    ^ got
}

unsafe @ nurl_udp_send_addr i handle * u buf i n * u addr → i {
    : i ip ( __udp_addr_ip addr )
    ? < ip 0 { ^ -1 } {}
    ^ ( __udp_send ( __tab ) handle ip ( __udp_addr_port addr ) buf n )
}

// One send a datagram: the batch is a loop of them (the stack has no
// batching call to make).
unsafe @ nurl_udp_send_batch i handle * u buf * i lens * u addrs i count → i {
    : ~ i done 0
    : ~ i off 0
    ~ < done count {
        : i n . lens done
        ? < ( nurl_udp_send_addr handle # *u + # i buf off n # *u + # i addrs * 24 done ) 0 { ^ ? > done 0 done -1 } {}
        = off + off n
        = done + done 1
    }
    ^ done
}

unsafe @ nurl_udp_addr_resolve s host i port s addr_out → i {
    ( nurl_memset addr_out 0 24 )
    : i ip ( __resolve host )
    ? < ip 0 { ^ -1 } {}
    ? || < port 0 > port 65535 { ^ -1 } {}
    ( __udp_addr_put addr_out ip port )
    ^ 0
}

@ __udp_hex_push String out i v → v {
    // Lower-case hex without leading zeros (RFC 5952 §4.1), "0" for 0.
    ? == v 0 { ( string_push_str out `0` ) ^ } {}
    : ~ i shift 12
    : ~ b started F
    ~ >= shift 0 {
        : i nib & >> v shift 15
        ? || started != nib 0 {
            = started T
            ( string_push_char out ? < nib 10 + 48 nib + 87 nib )
        } {}
        = shift - shift 4
    }
}

// OWNED "ip:port" (IPv4) / "[ip]:port" (IPv6, RFC 5952 text); "" for an
// empty address. Formatting is text, not transport: this stack cannot
// SEND to an IPv6 address, but an address handed to it (built by hand,
// or received on a hosted build and logged here) prints the same way
// on every runtime.
unsafe @ nurl_udp_addr_format s addr → s {
    : *u ap # *u addr
    : i fam # i . ap 0
    : i port ( __udp_addr_port addr )
    ? == fam 4 { ^ ( __addr_string ( __udp_addr_ip addr ) port ) } {}
    ? != fam 6 {
        : s e # s ( nurl_zalloc 1 )
        ^ e
    } {}
    : String out ( string_from `[` )
    // v4-mapped ::ffff:a.b.c.d keeps its dotted tail.
    : ~ b mapped T
    : ~ i k 0
    ~ < k 10 { ? != # i . ap + 4 k 0 { = mapped F } {} = k + k 1 }
    ? && mapped && == # i . ap 14 255 == # i . ap 15 255 {
        ( string_push_str out `::ffff:` )
        : String v4 ( ipv4_str ( ipv4_make # i . ap 16 # i . ap 17 # i . ap 18 # i . ap 19 ) )
        ( string_push_str out ( string_data v4 ) )
    } {
        // Longest run (≥ 2) of zero groups becomes "::".
        : ~ i best -1
        : ~ i bestlen 0
        : ~ i cur -1
        : ~ i curlen 0
        : ~ i g 0
        ~ < g 8 {
            : i v | << # i . ap + 4 * 2 g 8 # i . ap + 5 * 2 g
            ? == v 0 {
                ? < cur 0 { = cur g = curlen 0 } {}
                = curlen + curlen 1
                ? > curlen bestlen { = best cur = bestlen curlen } {}
            } { = cur -1 }
            = g + g 1
        }
        ? < bestlen 2 { = best -1 } {}
        = g 0
        ~ < g 8 {
            ? == g best {
                ( string_push_str out `::` )
                = g + g bestlen
            } {
                : i v | << # i . ap + 4 * 2 g 8 # i . ap + 5 * 2 g
                ( __udp_hex_push out v )
                ? && < g 7 != + g 1 best { ( string_push_str out `:` ) } {}
                = g + g 1
            }
        }
    }
    ( string_push_str out `]:` )
    ( string_push_int out port )
    : s a ( string_data out )
    : i n ( nurl_str_len a )
    : s p # s ( nurl_alloc + n 1 )
    ( nurl_memcpy p a + n 1 )
    ^ p
}

// No socket options exist on this stack; refusing is the honest answer
// (the caller treats a failed reuseport/GSO opt-in as "not available").
@ nurl_udp_setsockopt_int i handle i level i opt i val → i { ^ -1 }

unsafe @ nurl_udp_recv i handle * u buf i n → i { ^ ( __udp_recv handle buf n ) }

// The address the last received datagram came from, cached per fd so
// the borrowed view outlives the call the way the ABI promises.
unsafe @ __udp_cache_peer i handle → v {
    : *Shim sh ( __shim )
    ( __peer_forget sh handle )
    : i slot - handle 3
    ? < slot 0 { ^ } {}
    ~ <= ( vec_len [i] . sh peer ) slot { ( vec_push [i] . sh peer 0 ) }
    : i a ( __addr_own ( sock_udp_last_ip . sh st handle ) ( sock_udp_last_port . sh st handle ) )
    : b _ok ( vec_set [i] . sh peer slot a )
}

unsafe @ nurl_udp_peer_addr i handle → s {
    : *Shim sh ( __shim )
    : i slot - handle 3
    ? < slot 0 { ^ `` } {}
    ? >= slot ( vec_len [i] . sh peer ) { ^ `` } {}
    : i cached ?? ( vec_get [i] . sh peer slot ) { T x → x F → 0 }
    ? == cached 0 { ^ `` } {}
    ^ # s cached
}

@ nurl_udp_local_addr i handle → s {
    : SockTab st ( __tab )
    ^ ( __addr_string ( sock_local_ip st handle ) ( sock_local_port st handle ) )
}

// Socket options this build records rather than performs — see
// `sock_udp_setopt`. Bit per option so a driver can read back what it
// was asked for instead of being told nothing was.
@ nurl_udp_set_broadcast i handle i on → i { ^ ( sock_udp_setopt ( __tab ) handle 1 ) }

@ nurl_udp_set_multicast_ttl i handle i ttl → i { ^ ( sock_udp_setopt ( __tab ) handle 2 ) }

@ nurl_udp_set_multicast_loop i handle i on → i { ^ ( sock_udp_setopt ( __tab ) handle 4 ) }

// Joining a group needs a driver that can accept multicast frames, and
// this build has one interface that receives exactly what it sent.
// Refusing is the honest answer: a join that silently succeeds is a
// receiver that never receives, debugged much later.
@ nurl_udp_join_group i handle s group s iface → i { ^ -1 }

@ nurl_udp_leave_group i handle s group s iface → i { ^ -1 }

// ── name resolution ──────────────────────────────────────────────
//
// There is no resolver on a machine whose only interface is a
// loopback: no DNS server is reachable, and inventing an answer would
// be worse than saying so. What CAN be answered is answered — an
// address literal, and the one name every hosts file agrees on — and
// everything else returns empty, which std/dns.nu turns into an error
// the caller already handles.
//
// A real `net/dnsclient` over UDP is A1a's stub resolver, and it plugs
// into the same seam: the socket half it needs now exists.

// An IPv6 literal, syntactically. This stack has no IPv6 and never
// will answer a NAME with one — but a literal is already an address,
// and `getaddrinfo` hands it straight back. Refusing it here would
// make a program that merely PARSES `::1` fail at the parse.
@ __dns_is_v6_literal s host → b {
    : ( Slice u ) host_v ( slice_of_str host )
    : i n ( nurl_str_len host )
    ? == n 0 { ^ F } {}
    : ~ b colon F
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte host_v k )
        ? == c 58 { = colon T } {}
        ? ! || || == c 58 || == c 46 && >= c 48 <= c 57
        || && >= c 97 <= c 102 && >= c 65 <= c 70 { ^ F } {}
        = k + k 1
    }
    ^ colon
}

@ __dns_is_local s host → b {
    ? ( nurl_str_eq host `localhost` ) { ^ T } {}
    ? ( nurl_str_eq host `localhost.localdomain` ) { ^ T } {}
    ^ F
}

// The query id must be unpredictable — it is the only thing an
// off-path attacker has to guess to poison an answer — and this
// machine's entropy rule is "a real source or a panic", so the id is
// as good as the machine's RDRAND / virtio-rng.
& `c` @ nurl_rand_fill *u buf i n → i

// Ask the DHCP-announced resolver for `host`'s A records over UDP.
// Returns the "ip\n"-joined list the resolve ABI speaks, or an empty
// string when there is no resolver, no answer inside the deadline, or
// the response refuses/garbles (net/dnsclient.nu owns that judgement —
// including that a TC-bit answer is an error, not a TCP retry).
// Two attempts with a fresh id each: one lost datagram should not turn
// a resolvable name into a refusal, but this is a stub resolver, not a
// retry ladder — the second timeout is the answer.
// `limit`: an absolute `__ms` time the lookup must not run past (a
// connect's deadline), 0 for none. The socket is CONNECTED to the
// resolver, so a datagram from anyone else is not read at all — before,
// any host that guessed the id and the port could answer, and a
// `tcp_connect` by name would have gone where it said.
unsafe @ __dns_query * Shim sh s host i limit → s {
    : i dns . sh dns_ip
    ? == dns 0 { ^ ( nurl_str_cat `` `` ) } {}
    : SockTab st . sh st
    : i fd ( sock_udp_bind st 0 0 )
    ? < fd 0 { ^ ( nurl_str_cat `` `` ) } {}
    : i _c ( sock_udp_connect st fd dns . sh dns_port )
    : ~ s out ( nurl_str_cat `` `` )
    : ~ i attempt 0
    : ~ b answered F
    ~ && && < attempt 2 ! answered | == limit 0 < ( __ms ) limit {
        : s idb ( nurl_alloc 2 )
        : i _r ( nurl_rand_fill # *u idb 2 )
        : *u up # *u idb
        : i id | << & # i . up 0 255 8 & # i . up 1 255
        ( nurl_free idb )
        ?? ( dns_build_query id host ) {
            F e → { = attempt 2 }
            T q → {
                : i _s ( sock_udp_send_to st fd dns . sh dns_port q 0 ( vec_len [u] q ) ( __ms ) )
                ? < _s 0 {
                    // The first send can fail with `again` while the
                    // gateway's ARP entry is still resolving — nothing
                    // will answer a query that never left, so do not
                    // spend the listen window on it: pause a beat and
                    // let the next attempt resend.
                    : i _z ( nurl_fiber_sleep_ms 100 )
                } {
                    // recv first, wait on `again` — the same discipline as
                    // __udp_recv, so the answer that raced ahead of the
                    // first wait is picked up rather than waited past.
                    : i soft + ( __ms ) 1500
                    : i deadline ? & > limit 0 < limit soft limit soft
                    : ~ b waiting T
                    ~ waiting {
                        : ( Vec u ) resp ( vec_new [u] )
                        : i got ( sock_udp_recv_from st fd resp 512 )
                        ? > got 0 {
                            ?? ( dns_parse_a resp id host ) {
                                T ips → {
                                    : ~ i k 0
                                    : i n ( vec_len [i] ips )
                                    ~ < k n {
                                        : String one ( ipv4_str ?? ( vec_get [i] ips k ) { T x → x F → 0 } )
                                        // reassigning a tracked owned `s`
                                        // already drops the superseded
                                        // buffer — a manual free here is
                                        // the documented double-free trap
                                        = out ( nurl_str_cat3 out ( string_data one ) `\n` )
                                        = k + k 1
                                    }
                                    = answered T
                                    = waiting F
                                }
                                F e → {
                                    // a wrong-id datagram may be a stale
                                    // answer racing a retry — keep
                                    // listening; anything else ends this
                                    // attempt
                                    ? == ( nurl_str_eq ( dns_err_name e ) `wrong-id` ) 0 { = waiting F } {}
                                }
                            }
                        } {}
                        ? && waiting ! answered {
                            : i left - deadline ( __ms )
                            ? <= left 0 { = waiting F } {
                                ? != ( __wait fd 0 left ) 1 { = waiting F } {}
                            }
                        } {}
                    }
                }
            }
        }
        = attempt + attempt 1
    }
    ( sock_close st fd ( __ms ) )
    ^ out
}

// The resolver behind both the ABI name and `tcp_connect` (__resolve_all).
// Not called by its ABI name from inside this file: a program that also
// imports std/dns.nu sees `nurl_dns_resolve` as that file's FFI
// declaration, which a safe function may not call.
unsafe @ __dns_resolve_names s host i limit → s {
    ? ( __dns_is_local host ) { ^ ( nurl_str_cat `127.0.0.1` `\n` ) } {}
    ? ( __dns_is_v6_literal host ) { ^ ( nurl_str_cat host `\n` ) } {}
    ?? ( ipv4_parse host ) {
        T _a → { ^ ( nurl_str_cat host `\n` ) }
        F → {}
    }
    // A NAME, on a machine with an interface: ask the resolver the
    // network announced (DHCP option 6) — net/dnsclient over the same
    // UDP sockets everything else uses. No resolver, no answer, or a
    // refused response all come back empty, which std/dns.nu turns
    // into the error the caller already handles.
    ^ ( __dns_query ( __shim ) host limit )
}

@ nurl_dns_resolve s host → s { ^ ( __dns_resolve_names host 0 ) }

unsafe @ nurl_dns_resolve_port s host i port → s {
    : s base ( __dns_resolve_names host 0 )
    : ( Slice u ) base_v ( slice_of_str base )
    ? == 0 ( nurl_str_len base ) { ^ base } {}
    // "ip:port\n" — and "[v6]:port", because a colon inside the
    // address and the colon before the port are the same character,
    // and only the brackets tell them apart. Built from the answer
    // already in hand rather than resolved a second time.
    : b v6 ( __dns_is_v6_literal host )
    : String out ( string_new )
    : i n ( nurl_str_len base )
    : ~ i k 0
    ? v6 { ( string_push_char out 91 ) } {}
    ~ < k n {
        : i c ( slice_byte base_v k )
        ? == c 10 {
            ? v6 { ( string_push_char out 93 ) } {}
            ( string_push_char out 58 )
            ( string_push_int out port )
        } {}
        ( string_push_char out c )
        = k + k 1
    }
    : s r ( nurl_str_cat ( string_data out ) `` )
    ^ r
}

@ nurl_dns_reverse s ip → s {
    ?? ( ipv4_parse ip ) {
        T a → ? == a ( __lo_ip ) ( nurl_str_cat `localhost` `\n` ) ( nurl_str_cat `` `` )
        F → ( nurl_str_cat `` `` )
    }
}
