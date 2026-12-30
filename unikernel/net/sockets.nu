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
$ `stdlib/std/random.nu`
$ `stdlib/std/async_ffi.nu`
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
// guest, netdev_none.nu everywhere else. Two implementations of four
// functions, chosen by the build, so this file has a seam rather than
// a conditional — and so the loopback path is the same code on both.

// ── the bare runtime (unikernel/runtime_bare.c) ─────────────────

& `c` @ nurl_bare_poll → i

& `c` @ nurl_bare_park_ms i ms → i

& `c` @ nurl_bare_io_woken → i

& `c` @ nurl_bare_unpark_admit i handle → v

// One coroutine step, and whether anything ran. Main context only —
// `nurl_bare_poll` answers 0 on a fiber rather than switching through
// the loop context it would have to return through.
// SAFETY: a scheduler call that takes and hands back plain numbers.
unsafe @ __step → b { ^ != ( nurl_bare_poll ) 0 }

// Park the current coroutine until it is unparked or `ms` pass
// (ms < 0 = no deadline). 1 = woken, 0 = the deadline passed, -1 = not
// on a coroutine. This is what a socket wait uses INSTEAD of polling.
// SAFETY: as __step.
unsafe @ __park i ms → i { ^ ( nurl_bare_park_ms ms ) }

// Has a nurl_fiber_wake come for this coroutine while its socket wait is a
// wakeable one (runtime_bare.c nurl_fiber_park_io_with_mutex_ms)?
// SAFETY: as __step.
unsafe @ __io_woken → b { ^ != ( nurl_bare_io_woken ) 0 }

// A coroutine that waits for `fd`. `adm` 1 means an accept's waiter, woken
// to the head of the run queue.
: Waiter { i fd i wr i coro i adm i prev i next }

// Per fd slot, what its last read and its last write were told (-1: none yet),
// and the coroutine that write was of (__who; 0: it has read since) — see
// nurl_tcp_err_kind.
: IoSaid { ( Vec i ) r_err ( Vec i ) w_err ( Vec i ) w_by }

: Shim {
    NetStack net
    SockTab st
    ( Vec String ) peer  // cached "ip:port" per fd slot — see nurl_tcp_peer_addr
    IoSaid said
    // The waiter registry: who is parked on which fd. The waiters of
    // one fd are a chain, first come first; so are the free places.
    ( Vec Waiter ) waiters
    ( Vec i ) w_first  // by fd: the first of its chain, -1 for none
    ( Vec i ) w_last
}

: ~ Shim g_shim 0
: ~ b g_shim_made F

// The first free place among the waiters, -1 for none.
: ~ i g_w_free -1

// What the first __shim finds out about the machine: read these after it.

: ~ i g_has_device 0  // its interface's MAC address, 0 where it has none

// The resolver: the dns= cmdline key, else DHCP option 6; 0 = none.
: ~ i g_dns_ip 0
: ~ i g_dns_port 53  // unless dns=ip:port said otherwise

// The hosting platform's device, when there is one: the address the
// kernel command line names as `ukp.boottimer_addr=` (Unikraft Cloud
// states it; nothing else does), 0 otherwise.
: ~ i g_ukp 0

@ __lo_mac → i { ^ 2199023255553 }  // 02:00:00:00:00:01

@ __lo_ip → i { ^ ( ipv4_make 127 0 0 1 ) }

@ __lo_mask → i { ^ ( ipv4_make 255 0 0 0 ) }

@ __ms → i { ^ / ( monotonic_ns ) 1000000 }

// The machine's sockets, made by the first call that asks. What comes back
// is on loan: its Vecs and handles are the global's own, so a change made
// through them stays.
// SAFETY: `g_shim` is given its value once, here, before anything reads it,
// and is never replaced or dropped after. Nothing races on it: the machine
// runs one coroutine at a time, and they switch only where they wait.
unsafe @ __shim → Shim {
    ? ! g_shim_made {
        = g_has_device ( netdev_open )
        = g_shim ( __shim_make ( __ms ) )
        = g_shim_made T
        ( __configure )
    } {}
    ^ g_shim
}

@ __shim_make i now → Shim {
    : b have != g_has_device 0
    // With an interface the machine's MAC is the DEVICE's — the one in
    // its config space, which the hypervisor's filters and the peer's
    // ARP table already know. Inventing one makes every frame we send
    // unanswerable.
    : i mac ? have g_has_device ( __lo_mac )
    // …and its address is whatever DHCP says, which is not known yet.
    // Loopback works throughout regardless: 127.0.0.0/8 is ours before
    // any interface has an address (net/stack.nu).
    : NetStack net ( stack_new mac ? have 0 ( __lo_ip ) ? have 0 ( __lo_mask ) 0 )
    // The ISS seed is the clock. RFC 793 wants a clock-driven initial
    // sequence number so an old duplicate from a previous incarnation
    // cannot be mistaken for live data, and a machine that boots into
    // the same program every time has no other source of variety.
    : TcpStack ts ( tstack_new net & now 4294967295 )
    : SockTab st ( sock_new ts ( __lo_ip ) )
    // An interface knows its own MAC. Without this the first connect
    // to 127.0.0.1 ARPs for itself and waits a retransmit timeout for
    // the answer.
    ( sock_seed_addr st ( __lo_ip ) now )
    ( sock_seed_self st now )
    ^ @ Shim {
        net
        st
        ( vec_new [String] )
        @ IoSaid { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
        ( vec_new [Waiter] )
        ( vec_new [i] )
        ( vec_new [i] )
    }
}

// What the command line or the network says about this machine.
@ __configure → v {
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
    ? != g_has_device 0 {
        ? ( __ip_cmdline ) {} { ( __dhcp_configure ) }
    } {}
    // `dns=ip[:port]` on the kernel command line overrides whatever
    // DHCP said — the same contract as wallclock=: the host states a
    // fact the guest cannot discover. Stated but unparseable is a
    // configuration error and panics like a bad wallclock would,
    // rather than quietly resolving against the wrong server.
    ( __dns_cmdline_override )
    ? != g_has_device 0 { ( __start_poller ) } {}
}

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
    ( __platform_note | | << ( __bswap32 ip ) 32 << port_be 16 cmd )
}

// SAFETY: `g_ukp` is the address the platform gave this machine for the device
// (`ukp.boottimer_addr`, set once at start), 0 where there is none.
unsafe @ __platform_note i word → v { ? != g_ukp 0 { ( mmio_write64 g_ukp word ) } {} }

// Where `c` stands last in `v`, -1 where it does not.
@ __last_of s v i c → i {
    : ( Slice u ) b ( slice_of_str v )
    : ~ i k - ( slice_len [u] b ) 1
    ~ && >= k 0 != ( slice_byte b k ) c { = k - k 1 }
    ^ k
}

// A key of the command line that says what cannot be: the machine stops.
@ __bad_key s why → v {
    ( nurl_print why )
    ( nurl_flush_stdout )
    ( nurl_exit 127 )
}

@ __dns_cmdline_override → v {
    : s v ( getenv `dns` )
    ? == # i v 0 { ^ } {}
    : i n ( nurl_str_len v )
    : i colon ( __last_of v 58 )
    : i port ? < colon 0 53 ( nurl_str_to_int ( nurl_str_slice v + colon 1 n ) )
    ?? ( ipv4_parse ( nurl_str_slice v 0 ? < colon 0 n colon ) ) {
        T a → ? && > port 0 < port 65536 {
            = g_dns_ip a
            = g_dns_port port
            ^
        } {}
        F → {}
    }
    ( __bad_key `nurl: dns= on the kernel command line is not ip[:port]\n` )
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
@ __poll_forever → v {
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

// SAFETY: `body` captures nothing, so it has no environment that could end
// before the coroutine does.
unsafe @ __start_poller → v {
    : ( @ v ) body \ → v { ( __poll_forever ) }
    : *u fnp # *u body 0
    : *u env # *u body 1
    : i _f ( nurl_fiber_spawn fnp env )
}

// Put every frame the stack built onto the wire, then empty the buffer.
@ __flush_frames PktBuf out → v {
    : i n ( pktbuf_count out )
    : ~ i k 0
    ~ < k n {
        : ( Vec u ) f ( vec_new [u] )
        ( pktbuf_copy_to f out k )
        : i _t ( netdev_tx f )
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
@ __arp_warm → v {
    : Shim sh ( __shim )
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
            : ( Vec u ) in ( vec_new [u] )
            ? > ( netdev_rx in ) 0 {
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
@ __ip_cmdline → b {
    : s v ( getenv `ip` )
    ? == # i v 0 { ^ F } {}
    : i n ( nurl_str_len v )
    : i slash ( __last_of v 47 )
    : ~ i addr 0
    : i bits ? < slash 0 0 ( nurl_str_to_int ( nurl_str_slice v + slash 1 n ) )
    ? && > bits 0 <= bits 32 {
        ?? ( ipv4_parse ( nurl_str_slice v 0 slash ) ) {
            T a → ? ( ipv4_is_assignable a ) { = addr a } {}
            F → {}
        }
    } {}
    ? == addr 0 { ( __bad_key `nurl: ip= on the kernel command line is not A.B.C.D/prefix\n` ) } {}
    // A gateway is optional: a machine whose peers are all on its own
    // subnet needs none, and inventing one would send its first
    // off-subnet packet to a host that is not there.
    : ~ i gw 0
    : s gv ( getenv `gw` )
    ? != # i gv 0 {
        ?? ( ipv4_parse gv ) {
            T g → = gw g
            F → ( __bad_key `nurl: gw= on the kernel command line is not A.B.C.D\n` )
        }
    } {}
    ( __set_address addr ( ipv4_mask_from_prefix bits ) gw )
    ^ T
}

// The machine's address is known.
@ __set_address i addr i mask i gw → v {
    : Shim sh ( __shim )
    ( stack_set_address . sh net addr mask gw )
    ( sock_set_our_ip . sh st addr )
    ( sock_seed_addr . sh st addr ( __ms ) )
    ? != gw 0 { ( __arp_warm ) } {}
}

// Run the DHCP client — the same state machine `net/dhcp.nu` covers
// with 62 host assertions — until it holds a lease or the deadline
// passes. Bounded by the CLOCK, not by a round count: the retransmit
// backoff is measured in seconds and a busy loop gets through a
// hundred thousand rounds in the time a server takes to answer once.
@ __dhcp_configure → v {
    : Shim sh ( __shim )
    : DhcpClient c ( dhcp_client_new ( stack_our_mac . sh net ) & ( __ms ) 4294967295 )
    : i deadline + ( __ms ) 10000
    ~ && ! ( dhcp_bound c ) < ( __ms ) deadline {
        ( __dhcp_turn . sh net c ( __ms ) )
    }
    ? ( dhcp_bound c ) {
        // Option 6 — the resolver this network says to use. Kept beside
        // the shim: name resolution is a socket-layer service here,
        // exactly where getaddrinfo keeps it on a hosted machine.
        = g_dns_ip ( dhcp_dns c )
        ( __set_address ( dhcp_our_ip c ) ( dhcp_subnet c ) ( dhcp_router c ) )
    } {}
}

@ __dhcp_turn NetStack net DhcpClient c i now → v {
    : PktBuf out ( pktbuf_new )
    : i want ( dhcp_tick c now )
    ? != want 0 {
        : ( Vec u ) msg ( vec_new [u] )
        ( dhcp_push_message msg want ( dhcp_xid c ) ( dhcp_mac c ) 0
        ? == want ( dhcp_msg_request ) ( dhcp_our_ip c ) 0
        ? == want ( dhcp_msg_request ) ( dhcp_server_id c ) 0 )
        : i _n ( stack_tx_udp_broadcast net ( dhcp_src_ip c ) ( dhcp_client_port )
        ( dhcp_server_port ) ( dhcp_dest_ip c ) msg 0 ( vec_len [u] msg ) out )
        ( __flush_frames out )
    } {}
    : ~ b more T
    ~ more {
        : ( Vec u ) in ( vec_new [u] )
        ? > ( netdev_rx in ) 0 {
            : RxResult r ( stack_rx net in now out )
            ? && == . r kind ( rx_udp ) == . r dst_port ( dhcp_client_port ) {
                : DhcpMsg m ( dhcp_parse in . r payload_off . r payload_len )
                ? . m valid { : b _h ( dhcp_handle c m now ) } {}
            } {}
        } { = more F }
    }
}

@ __tab → SockTab { ^ . ( __shim ) st }

// ── the waiter registry ──────────────────────────────────────────
//
// A coroutine waiting on an fd PARKS, and whoever moves the stack wakes
// it. The alternative — polling — is what this file did first, and the
// cost is not efficiency: a polling waiter is RUNNABLE, so the
// scheduler can never say "nothing can run", which is the one statement
// this runtime exists to be able to make. Two pollers then each
// conclude the other is making progress and neither ever gives up.

@ __waiter_add i fd i for_write i admit → i {
    : Shim sh ( __shim )
    : i me ( nurl_fiber_current )
    ? == me 0 { ^ -1 } {}  // the main context cannot park inside itself
    ~ <= ( vec_len [i] . sh w_first ) fd {
        ( vec_push [i] . sh w_first -1 )
        ( vec_push [i] . sh w_last -1 )
    }
    : i last ( vec_at [i] . sh w_last fd )
    : Waiter w @ Waiter { fd for_write me admit last -1 }
    : ~ i slot g_w_free
    ? < slot 0 {
        = slot ( vec_len [Waiter] . sh waiters )
        ( vec_push [Waiter] . sh waiters w )
    } {
        = g_w_free . ( vec_at [Waiter] . sh waiters slot ) next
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

@ __waiter_del i slot → v {
    ? < slot 0 { ^ } {}
    : Shim sh ( __shim )
    : Waiter w ( vec_at [Waiter] . sh waiters slot )
    ? < . w prev 0 { ( vec_put [i] . sh w_first . w fd . w next ) } { ( __waiter_link . sh waiters . w prev . w next ) }
    ? < . w next 0 { ( vec_put [i] . sh w_last . w fd . w prev ) } {
        : ~ Waiter n ( vec_at [Waiter] . sh waiters . w next )
        = . n prev . w prev
        ( vec_put [Waiter] . sh waiters . w next n )
    }
    ( vec_put [Waiter] . sh waiters slot @ Waiter { 0 0 0 0 -1 g_w_free } )
    = g_w_free slot
}

// Unpark the coroutine in place `slot`, an accept's (Admission:
// nurl_reactor_wait_accept) to the head of the run queue.
// SAFETY: a coroutine is in the registry only while it is in __wait_k, so the
// handle is a live one; a free place holds 0, which names none.
unsafe @ __wake_at i slot → v {
    : Shim sh ( __shim )
    ?? ( vec_get [Waiter] . sh waiters slot ) {
        T w → ? == . w adm 0 { : i _w ( nurl_fiber_unpark . w coro ) } { ( nurl_bare_unpark_admit . w coro ) }
        F → {}
    }
}

// Wake every parked waiter whose fd has become ready. Called after
// anything that can change readiness — frames delivered, a timer fired,
// a shutdown — and asks only the waiters of the sockets that it touched
// (sock_next_stirred). Unparking a coroutine that is not parked is banked
// as a permit by the runtime, so waking one that is mid-check is harmless.
// Of the coroutines that wait to accept on one listener, as many as there
// are connections for (AGORA-1733), the driving one among them; all of them
// when it is shut.
@ __wake_ready → v {
    : Shim sh ( __shim )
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
                ? | == . w adm 0 != left 0 {
                    ? != . w adm 0 { = left - left 1 } {}
                    ? != . w coro me { ( __wake_at k ) } {}
                } {}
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
@ __frame_is_local ( Vec u ) f → b {
    : Shim sh ( __shim )
    : EthHdr eh ( eth_parse f )
    ? ! . eh valid { ^ T } {}
    ^ == . eh dst ( stack_our_mac . sh net )
}

@ __drive i now → i {
    : Shim sh ( __shim )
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
            : i _t ( netdev_tx f )
        }
        = moved + moved 1
        = k + k 1
    }

    // Then in: everything the device has for us.
    ? != g_has_device 0 {
        : ~ b more T
        : ( Vec u ) in ( vec_with_cap [u] 2048 )
        ~ more {
            ( vec_clear [u] in )
            ? > ( netdev_rx in ) 0 {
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

@ __wait_k i fd i for_write i timeout_ms i admit → i {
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
        ? ( __io_woken ) { = rc 2 = again F continue } {}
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
                        : i unused ( __park ( __park_ms now timeout_ms start ) )
                    } {
                        ? && ! ( __step ) == 0 g_has_device {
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

// The running coroutine, the main context included; never 0.
@ __who → i { ^ + ( nurl_fiber_current ) 1 }

// What went wrong is asked for after the call, by the coroutine that made it,
// while another may read from or write to the same connection: a caller is told
// of its own call, as errno is a thread's.
@ nurl_tcp_err_kind i handle → i {
    : Shim sh ( __shim )
    : i slot - handle 3
    ? && >= slot 0 < slot ( vec_len [i] . . sh said w_by ) {
        ? == ( vec_at [i] . . sh said w_by slot ) ( __who ) { ^ ( vec_at [i] . . sh said w_err slot ) } {}
        ? >= ( vec_at [i] . . sh said r_err slot ) 0 { ^ ( vec_at [i] . . sh said r_err slot ) } {}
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
    : Shim sh ( __shim )
    : i slot ( __io_slot . sh said conn )
    ? >= slot 0 {
        : b _e ( vec_set [i] . . sh said r_err slot err )
        // (only its own: another may write meanwhile)
        ? == ( vec_at [i] . . sh said w_by slot ) ( __who ) { : b _w ( vec_set [i] . . sh said w_by slot 0 ) } {}
    } {}
    ^ answer
}

// … a write.
@ __write_ends i conn i err i answer → i {
    : Shim sh ( __shim )
    : i slot ( __io_slot . sh said conn )
    ? >= slot 0 {
        : b _e ( vec_set [i] . . sh said w_err slot err )
        : b _w ( vec_set [i] . . sh said w_by slot ( __who ) )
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

@ nurl_tcp_close i handle → v {
    : Shim sh ( __shim )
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

// Where the ABI's raw buffers end: everything between these two and the
// stack is a Vec.

// SAFETY: requires that `buf` has room for `cap` bytes.
raw @ __hand_out * u buf i cap ( Vec u ) from → v {
    : i n ? < ( vec_len [u] from ) cap ( vec_len [u] from ) cap
    ? > n 0 { ( nurl_memcpy # s buf # s ( vec_data [u] from ) n ) } {}
}

// A view of the caller's bytes, empty for a count below 1.
// SAFETY: requires that `buf` holds `n` bytes, for as long as the view is used.
raw @ __lent * u buf i n → ( Vec u ) { ^ ( vec_borrow_raw [u] buf ? > n 0 n 0 ) }

// Up to `cap` bytes of the stream appended to `into`: how many, 0 at its
// end, -1 where there is an error to ask for.
@ __read_some i conn ( Vec u ) into i cap → i {
    : SockTab st ( __tab )
    ? <= cap 0 { ^ 0 } {}
    ~ T {
        : i n ( sock_read st conn into cap ( __ms ) )
        ? >= n 0 { ^ ( __read_ends conn 0 n ) } {}
        : i err - 0 n
        ? != err ( sock_err_again ) { ^ ( __read_ends conn err -1 ) } {}
        ? == ( __should_retry conn 0 ) 0 { ^ ( __read_ends conn err -1 ) } {}
    }
    ^ -1
}

// SAFETY: requires that `buf` has room for `cap` bytes.
raw @ nurl_tcp_read i conn s buf i cap → i {
    : ( Vec u ) got ( vec_new [u] )
    : i n ( __read_some conn got cap )
    ( __hand_out # *u buf cap got )
    ^ n
}

// SAFETY: requires that `buf` holds `len` bytes until the call returns.
raw @ nurl_tcp_write i conn * u buf i len → i { ^ ( __write_all conn ( __lent buf len ) ) }

@ __write_all i conn ( Vec u ) src → i {
    : SockTab st ( __tab )
    : i len ( vec_len [u] src )
    ? == len 0 { ^ 0 } {}
    // A BLOCKING write writes everything. The socket layer accepts what
    // fits in the send queue and says so, which is right for a
    // non-blocking fd — but `tcp_write_all`'s synchronous path issues
    // exactly one call and treats what comes back as the whole thing,
    // because that is what send(2) on a blocking socket does. A short
    // count there is not a slow write, it is silent data loss, and a
    // 64 KB send buffer makes it reachable with one ordinary HTTP body.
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

// SAFETY: requires that `buf` has room for `len` bytes.
raw @ nurl_tcp_read_nowait i conn * u buf i len → i {
    : SockTab st ( __tab )
    : b previous ( sock_is_nonblock st conn )
    ( sock_set_nonblock st conn T )
    : i got ( nurl_tcp_read conn # s buf len )
    ( sock_set_nonblock st conn previous )
    ^ got
}

// SAFETY: requires that `buf` holds `len` bytes until the call returns.
raw @ nurl_tcp_write_nowait i conn * u buf i len → i {
    : SockTab st ( __tab )
    ? == ( sock_write_wait_ms st conn ( monotonic_ns ) ) 0 { ^ ( __write_ends conn ( sock_err_again ) -1 ) } {}
    : b previous ( sock_is_nonblock st conn )
    ( sock_set_nonblock st conn T )
    : i written ( nurl_tcp_write conn buf len )
    ( sock_set_nonblock st conn previous )
    ^ written
}

@ nurl_tcp_wait_io i fd i events i timeout_ms → i { ^ ( __wait_io fd events timeout_ms ) }

@ nurl_reactor_wait_io i fd i events i timeout_ms → i { ^ ( __wait_io fd events timeout_ms ) }

// Both entry points wait here. Neither calls the other: each is an FFI
// name to a program that links this shim, and a safe function may not
// call one.
@ __wait_io i fd i events i timeout_ms → i {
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

// Two-segment write (std/net.nu's `tcp_write_all2` → head + body in one
// call). The sans-IO stack has no scatter/gather send, so it is two
// writes under nurl_tcp_write2's contract: the count spans both
// segments, head first, and a short head is a short total.
// SAFETY: requires that `b1` holds `n1` bytes and `b2` `n2`, until the call returns.
raw @ nurl_tcp_write2 i conn * u b1 i n1 * u b2 i n2 → i {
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

@ nurl_ktls_set i conn i dir i cipher * u key * u iv i seq → i { ^ -1 }

@ nurl_ktls_send i conn i rtype * u buf i n → i { ^ -1 }

@ nurl_ktls_recv i conn * u buf i n i nowait → i { ^ -1 }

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
// one drive of the stack), -1 where it is no listener, or one that was shut
// while this waited. An accept's readiness wait, without the
// accept and without admission (stdlib/runtime_ffi.c has the hosted one).
@ nurl_tcp_listener_pending i listener i timeout_ms → i {
    : b ready > ( __wait_k listener 0 timeout_ms 0 ) 0
    : SockTab st ( __tab )
    ? || != ( sock_kind st listener ) ( sock_kind_listener ) ( sock_is_shutdown st listener ) { ^ -1 } {}
    ^ ? ready 1 0
}

// ── addresses ────────────────────────────────────────────────────

// "ip:port" after what `out` holds.
@ __addr_push String out i ip i port → v {
    : ~ i k 0
    ~ < k 4 {
        ( string_push_int out ( ipv4_octet ip k ) )
        ( string_push_char out ? < k 3 46 58 )
        = k + k 1
    }
    ( string_push_int out port )
}

@ __addr_string i ip i port → s {
    : String out ( string_new )
    ( __addr_push out ip port )
    ^ ( nurl_str_cat ( string_data out ) `` )
}

// OWNED "ip:port" — the caller frees it. The counterpart of binding
// port 0: the stack picked the port and this is how the program that
// asked finds out.
@ nurl_tcp_local_addr i handle → s {
    : SockTab st ( __tab )
    ^ ( __addr_string ( sock_local_ip st handle ) ( sock_local_port st handle ) )
}

// The place of socket `fd`'s peer as text, made if there is none; -1 for a
// number that names no socket. The text is empty until it is asked for or a
// datagram says so: a String made once per number, with room for the longest
// "255.255.255.255:65535", and only ever written in place.
@ __peer_slot i fd → i {
    : Shim sh ( __shim )
    : i slot - fd 3
    ? | < slot 0 == ( sock_kind . sh st fd ) ( sock_kind_free ) { ^ -1 } {}
    ~ <= ( vec_len [String] . sh peer ) slot { ( vec_push [String] . sh peer ( string_with_cap 24 ) ) }
    ^ slot
}

@ __peer_write i slot i ip i port → v {
    : Shim sh ( __shim )
    : String text ( vec_at [String] . sh peer slot )
    ( string_clear text )
    ( __addr_push text ip port )
}

// BORROWED — the contract of nurl_tcp_peer_addr and nurl_udp_peer_addr says
// the view lives as long as the connection does, so the text is kept per
// number. "" for place -1.
// SAFETY: the bytes behind the view are never freed or moved (above). Once the
// socket closes, or its next datagram arrives, they say something else.
unsafe @ __peer_view i slot → s {
    ? < slot 0 { ^ `` } {}
    ^ ( string_data ( vec_at [String] . g_shim peer slot ) )
}

@ nurl_tcp_peer_addr i conn → s {
    : i slot ( __peer_slot conn )
    ? && >= slot 0 == 0 ( nurl_str_len ( __peer_view slot ) ) {
        : SockTab st ( __tab )
        ( __peer_write slot ( sock_peer_ip st conn ) ( sock_peer_port st conn ) )
    } {}
    ^ ( __peer_view slot )
}

// What is kept beside a number whose socket closes: the next one of that number
// has read and written nothing yet.
@ __peer_forget Shim sh i conn → v {
    : i slot - conn 3
    ? < slot 0 { ^ } {}
    ? < slot ( vec_len [i] . . sh said w_by ) {
        : b _r ( vec_set [i] . . sh said r_err slot -1 )
        : b _w ( vec_set [i] . . sh said w_by slot 0 )
    } {}
    ? < slot ( vec_len [String] . sh peer ) { ( string_clear ( vec_at [String] . sh peer slot ) ) } {}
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
@ nurl_udp_shutdown i handle → v {
    ( sock_shutdown ( __tab ) handle )
    ( __wake_ready )
}

@ nurl_udp_close i handle → v {
    : Shim sh ( __shim )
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

// `ip` -1: to the peer it is connected to.
@ __udp_send i handle i ip i port ( Vec u ) src → i {
    // A zero-length datagram is a datagram: it is sent, it arrives, and
    // the receiver reads 0 bytes — which is a different fact from
    // "nothing has arrived yet".
    : SockTab st ( __tab )
    : i n ( vec_len [u] src )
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

// SAFETY: requires that `buf` holds `n` bytes until the call returns.
raw @ nurl_udp_send_to i handle * u buf i n s host i port → i {
    : i ip ( __resolve host )
    ? | < n 0 < ip 0 { ^ -1 } {}
    ^ ( __udp_send handle ip port ( __lent buf n ) )
}

// SAFETY: requires that `buf` holds `n` bytes until the call returns.
raw @ nurl_udp_send i handle * u buf i n → i {
    ? < n 0 { ^ -1 } {}
    ^ ( __udp_send handle -1 0 ( __lent buf n ) )
}

// One datagram's first `max` bytes appended to `into`: how many, -1 where
// there is an error to ask for.
@ __udp_recv i handle ( Vec u ) into i max → i {
    : SockTab st ( __tab )
    ? <= max 0 { ^ 0 } {}
    ~ T {
        : i got ( sock_udp_recv_from st handle into max )
        // A zero-length datagram is a datagram: it must be delivered,
        // not mistaken for "nothing arrived". That is the difference
        // between UDP and a stream, and the test that pins it sends an
        // empty payload on purpose.
        ? >= got 0 {
            : i slot ( __peer_slot handle )
            ? >= slot 0 { ( __peer_write slot ( sock_udp_last_ip st handle ) ( sock_udp_last_port st handle ) ) } {}
            ^ got
        } {}
        ? != - 0 got ( sock_err_again ) { ^ -1 } {}
        ? == ( __should_retry handle 0 ) 0 { ^ -1 } {}
    }
    ^ -1
}

// SAFETY: requires that `buf` has room for `n` bytes.
raw @ nurl_udp_recv_from i handle * u buf i n → i {
    : ( Vec u ) got ( vec_new [u] )
    : i r ( __udp_recv handle got n )
    ( __hand_out buf n got )
    ^ r
}

// ── address-carrying UDP (§18b-ii) ───────────────────────────────
//
// The 24-byte NurlUdpAddr the hosted runtime documents in
// runtime_ffi.c: [0] family · [2..4) port BE · [4..8) IPv4 octets.
// This stack is IPv4-only, so family is always 4 on the way out and
// anything but 4 is refused on the way in.
@ __udp_addr_len → i { ^ 24 }

@ __udp_addr i ip i port → ( Vec u ) {
    : ( Vec u ) a ( vec_zeroed [u] ( __udp_addr_len ) )
    ( vec_put [u] a 0 # u 4 )
    ( vec_put [u] a 2 # u & >> port 8 255 )
    ( vec_put [u] a 3 # u & port 255 )
    : ~ i k 0
    ~ < k 4 { ( vec_put [u] a + 4 k # u ( ipv4_octet ip k ) ) = k + k 1 }
    ^ a
}

@ __at ( Vec u ) a i k → i { ^ # i ( vec_at [u] a k ) }

@ __udp_addr_ip ( Vec u ) a → i {
    ? != ( __at a 0 ) 4 { ^ -1 } {}
    ^ ( ipv4_make ( __at a 4 ) ( __at a 5 ) ( __at a 6 ) ( __at a 7 ) )
}

@ __udp_addr_port ( Vec u ) a → i { ^ | << ( __at a 2 ) 8 ( __at a 3 ) }

// SAFETY: requires that `buf` has room for `cap` bytes, and `addr_out` for an address, or
// it is null.
raw @ nurl_udp_recv_into i handle * u buf i cap * u addr_out → i {
    : i got ( nurl_udp_recv_from handle buf cap )
    ? | < got 0 == # i addr_out 0 { ^ got } {}
    : SockTab st ( __tab )
    ( __hand_out addr_out ( __udp_addr_len ) ( __udp_addr ( sock_udp_last_ip st handle ) ( sock_udp_last_port st handle ) ) )
    ^ got
}

// SAFETY: requires that `buf` holds `n` bytes and `addr` an address, until the call returns.
raw @ nurl_udp_send_addr i handle * u buf i n * u addr → i {
    : ( Vec u ) to ( __lent addr ( __udp_addr_len ) )
    : i ip ( __udp_addr_ip to )
    ? | < n 0 < ip 0 { ^ -1 } {}
    ^ ( __udp_send handle ip ( __udp_addr_port to ) ( __lent buf n ) )
}

// One send a datagram: the batch is a loop of them (the stack has no
// batching call to make).
// SAFETY: requires that `lens` and `addrs` hold `count` lengths and addresses, and `buf`
// as many bytes as the lengths add up to, until the call returns.
raw @ nurl_udp_send_batch i handle * u buf * i lens * u addrs i count → i {
    : ~ i done 0
    : ~ i off 0
    ~ < done count {
        : i n . lens done
        ? < ( nurl_udp_send_addr handle # *u + # i buf off n # *u + # i addrs * ( __udp_addr_len ) done ) 0 { ^ ? > done 0 done -1 } {}
        = off + off n
        = done + done 1
    }
    ^ done
}

// SAFETY: requires that `addr_out` has room for an address.
raw @ nurl_udp_addr_resolve s host i port s addr_out → i {
    : i ip ( __resolve host )
    : b ok && >= ip 0 && >= port 0 <= port 65535
    ( __hand_out # *u addr_out ( __udp_addr_len ) ? ok ( __udp_addr ip port ) ( vec_zeroed [u] ( __udp_addr_len ) ) )
    ^ ? ok 0 -1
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

// SAFETY: requires that `addr` holds an address.
raw @ nurl_udp_addr_format s addr → s { ^ ( __udp_addr_text ( __lent # *u addr ( __udp_addr_len ) ) ) }

// OWNED "ip:port" (IPv4) / "[ip]:port" (IPv6, RFC 5952 text); "" for an
// empty address. Formatting is text, not transport: this stack cannot
// SEND to an IPv6 address, but an address handed to it (built by hand,
// or received on a hosted build and logged here) prints the same way
// on every runtime.
@ __udp_addr_text ( Vec u ) a → s {
    : i fam ( __at a 0 )
    : i port ( __udp_addr_port a )
    ? == fam 4 { ^ ( __addr_string ( __udp_addr_ip a ) port ) } {}
    ? != fam 6 { ^ ( nurl_str_cat `` `` ) } {}
    : String out ( string_from `[` )
    // v4-mapped ::ffff:a.b.c.d keeps its dotted tail.
    : ~ b mapped T
    : ~ i k 0
    ~ < k 10 { ? != ( __at a + 4 k ) 0 { = mapped F } {} = k + k 1 }
    ? && mapped && == ( __at a 14 ) 255 == ( __at a 15 ) 255 {
        ( string_push_str out `::ffff:` )
        : String v4 ( ipv4_str ( ipv4_make ( __at a 16 ) ( __at a 17 ) ( __at a 18 ) ( __at a 19 ) ) )
        ( string_push_str out ( string_data v4 ) )
    } {
        // Longest run (≥ 2) of zero groups becomes "::".
        : ~ i best -1
        : ~ i bestlen 0
        : ~ i cur -1
        : ~ i curlen 0
        : ~ i g 0
        ~ < g 8 {
            : i v | << ( __at a + 4 * 2 g ) 8 ( __at a + 5 * 2 g )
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
                : i v | << ( __at a + 4 * 2 g ) 8 ( __at a + 5 * 2 g )
                ( __udp_hex_push out v )
                ? && < g 7 != + g 1 best { ( string_push_str out `:` ) } {}
                = g + g 1
            }
        }
    }
    ( string_push_str out `]:` )
    ( string_push_int out port )
    ^ ( nurl_str_cat ( string_data out ) `` )
}

// No socket options exist on this stack; refusing is the honest answer
// (the caller treats a failed reuseport/GSO opt-in as "not available").
@ nurl_udp_setsockopt_int i handle i level i opt i val → i { ^ -1 }

// SAFETY: requires that `buf` has room for `n` bytes.
raw @ nurl_udp_recv i handle * u buf i n → i { ^ ( nurl_udp_recv_from handle buf n ) }

// The address the last received datagram came from, "" before the first.
@ nurl_udp_peer_addr i handle → s { ^ ( __peer_view ( __peer_slot handle ) ) }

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
@ __dns_query s host i limit → s {
    : SockTab st ( __tab )
    // (after __tab, which is what finds the resolver on the first call)
    : i dns g_dns_ip
    ? == dns 0 { ^ ( nurl_str_cat `` `` ) } {}
    : i fd ( sock_udp_bind st 0 0 )
    ? < fd 0 { ^ ( nurl_str_cat `` `` ) } {}
    : i _c ( sock_udp_connect st fd dns g_dns_port )
    : ~ s out ( nurl_str_cat `` `` )
    : ~ i attempt 0
    : ~ b answered F
    ~ && && < attempt 2 ! answered | == limit 0 < ( __ms ) limit {
        // The query id must be unpredictable — it is the only thing an
        // off-path attacker has to guess to poison an answer — and this
        // machine's entropy rule is "a real source or a panic", so the id
        // is as good as the machine's RDRAND / virtio-rng.
        : i id & ( rand_u64 ) 65535
        ?? ( dns_build_query id host ) {
            F e → { = attempt 2 }
            T q → {
                : i _s ( sock_udp_send_to st fd dns g_dns_port q 0 ( vec_len [u] q ) ( __ms ) )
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
@ __dns_resolve_names s host i limit → s {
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
    ^ ( __dns_query host limit )
}

@ nurl_dns_resolve s host → s { ^ ( __dns_resolve_names host 0 ) }

@ nurl_dns_resolve_port s host i port → s {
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
