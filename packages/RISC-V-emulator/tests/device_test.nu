// tests/device_test.nu — the board's devices, driven as a guest drives them:
// through their registers and queues in memory, honestly and otherwise.

$ `stdlib/std/random.nu`
$ `stdlib/net/eth.nu`
$ `stdlib/net/arp.nu`
$ `stdlib/net/icmp.nu`
$ `../src/virt.nu`
$ `../src/rng.nu`
$ `../src/net.nu`
$ `../src/usernet.nu`
$ `../src/encode.nu`
$ `check.nu`

: i MB 8
: i RINGS 2147549184  // 80010000: descriptors, 80011000 driver's ring, 80012000 device's
: i BUFS 2147614720  // 80020000

@ board → Machine { ^ ( virt_new MB \ ( Vec u ) text → v {} \ → ( Vec u ) { ( vec_new [u] ) } ) }

// a store and a load as the hart makes them, 32 bits
@ reg_put Machine m i at i x → v { ( device_store m at at 4 x ) }

@ reg_at Machine m i at → i { ^ ( device_load m at at 4 ) }

// the clock the network goes by
@ mono_ms → i { ^ / ( monotonic_ns ) 1000000 }

@ ram Machine m i at i n → i { ^ ( bus_get . m bus at n ) }

@ ram_put Machine m i at i n i x → v { ( bus_put . m bus at n x ) }

// ── a driver ────────────────────────────────────────────────────

@ v_base i slot → i { ^ + VIRTIO_BASE * slot VIRTIO_SIZE }

@ v_start Machine m i base i features → v {
    ( reg_put m + base 112 0 )
    ( reg_put m + base 112 3 )
    ( reg_put m + base 36 0 ) ( reg_put m + base 32 features )
    ( reg_put m + base 36 1 ) ( reg_put m + base 32 1 )
    ( reg_put m + base 112 11 )
    ( reg_put m + base 112 15 )
}

@ v_queue Machine m i base i k i num i desc i driver i device → v {
    ( reg_put m + base 48 k )
    ( reg_put m + base 56 num )
    ( reg_put m + base 128 & desc 4294967295 ) ( reg_put m + base 132 & >> desc 32 4294967295 )
    ( reg_put m + base 144 & driver 4294967295 ) ( reg_put m + base 148 & >> driver 32 4294967295 )
    ( reg_put m + base 160 & device 4294967295 ) ( reg_put m + base 164 & >> device 32 4294967295 )
    ( reg_put m + base 68 1 )
}

@ v_desc Machine m i k i addr i len i flags i next → v {
    : i at + RINGS * k 16
    ( ram_put m at 8 addr ) ( ram_put m + at 8 4 len ) ( ram_put m + at 12 2 flags ) ( ram_put m + at 14 2 next )
}

// offer the chain that starts at descriptor `head` as number `n`
@ v_offer Machine m i n i num i head → v {
    ( ram_put m + + RINGS 4100 * 2 % n num 2 head )
    ( ram_put m + RINGS 4098 2 + n 1 )
}

@ v_used Machine m → i { ^ ( ram m + RINGS 8194 2 ) }

@ v_used_len Machine m i n → i { ^ ( ram m + + RINGS 8200 * 8 n 4 ) }

@ fresh_queue Machine m i base i num → v {
    ( bus_zero . m bus RINGS 65536 )
    ( v_start m base 0 )
    ( v_queue m base 0 num RINGS + RINGS 4096 + RINGS 8192 )
}

@ test_virtio Tally t → v {
    : Machine m ( board )
    ( system_attach m ( rng_new 0 \ i n → ( Vec u ) { : ( Vec u ) o ( vec_new [u] ) ~ < ( vec_len [u] o ) n { ( vec_push [u] o # u 170 ) } ^ o } ) )
    : i b ( v_base 0 )
    ( eq t `magic` ( reg_at m b ) 1953655158 )
    ( eq t `version` ( reg_at m + b 4 ) 2 )
    ( eq t `device` ( reg_at m + b 8 ) 4 )

    // a feature nobody offered: FEATURES_OK does not stay
    ( reg_put m + b 112 3 ) ( reg_put m + b 36 0 ) ( reg_put m + b 32 1 ) ( reg_put m + b 36 1 ) ( reg_put m + b 32 1 ) ( reg_put m + b 112 11 )
    ( eq t `refused features` & ( reg_at m + b 112 ) 8 0 )

    ( fresh_queue m b 8 )
    ( eq t `the driver is up` ( reg_at m + b 112 ) 15 )
    // two parts, 5 and 3 bytes, with something behind each
    ( ram_put m + BUFS 5 1 7 ) ( ram_put m + BUFS 259 1 7 )
    ( v_desc m 0 BUFS 5 3 1 ) ( v_desc m 1 + BUFS 256 3 2 0 )
    ( v_offer m 0 8 0 )
    ( reg_put m + b 80 0 )
    ( eq t `a chain is given back` ( v_used m ) 1 )
    ( eq t `with its length` ( v_used_len m 0 ) 8 )
    ( eq t `the first part` ( ram m BUFS 8 ) 8429589146282 )
    ( eq t `the second part` ( ram m + BUFS 256 4 ) 128625322 )
    ( eq t `its interrupt` ( reg_at m + b 96 ) 1 )
    ( reg_put m + b 100 1 )
    ( eq t `acknowledged` ( reg_at m + b 96 ) 0 )

    // asked not to interrupt
    ( ram_put m + RINGS 4096 2 1 )
    ( v_offer m 1 8 1 )
    ( reg_put m + b 80 0 )
    ( eq t `the next chain` ( v_used m ) 2 )
    ( eq t `without an interrupt` ( reg_at m + b 96 ) 0 )

    // a restart of the device forgets everything
    ( reg_put m + b 112 0 )
    ( v_offer m 2 8 0 )
    ( reg_put m + b 80 0 )
    ( eq t `a device that was reset is silent` ( v_used m ) 2 )
}

// Chains and rings that make no sense: nothing is written where the driver
// did not say, nothing hangs, and the chain comes back.
@ test_hostile_rings Tally t → v {
    : Machine m ( board )
    ( system_attach m ( rng_new 0 \ i n → ( Vec u ) { : ( Vec u ) o ( vec_new [u] ) ~ < ( vec_len [u] o ) n { ( vec_push [u] o # u 170 ) } ^ o } ) )
    : i b ( v_base 0 )
    : i end + RAM_BASE * MB 1048576

    ( fresh_queue m b 8 )
    ( v_desc m 0 BUFS 4 3 0 )  // a chain that is its own next
    ( v_offer m 0 8 0 )
    ( reg_put m + b 80 0 )
    ( eq t `a circle ends` ( v_used m ) 1 )
    ( eq t `after as many parts as the queue has` ( v_used_len m 0 ) 32 )

    ( fresh_queue m b 8 )
    ( v_desc m 0 - end 4 8 2 0 )  // half behind the end of memory
    ( v_offer m 0 8 0 )
    ( reg_put m + b 80 0 )
    ( eq t `a part that leaves memory` ( v_used_len m 0 ) 0 )
    ( eq t `is not begun` ( ram m - end 4 4 ) 0 )

    ( fresh_queue m b 8 )
    ( v_desc m 0 BUFS 4 3 9 )  // the next one is no descriptor
    ( v_offer m 0 8 0 )
    ( reg_put m + b 80 0 )
    ( eq t `up to a next that is none` ( v_used_len m 0 ) 4 )

    ( fresh_queue m b 8 )
    ( v_desc m 0 -8 16 2 0 )  // around the end of the address space
    ( v_desc m 1 UART_BASE 4 2 0 )  // a device's registers
    ( v_desc m 2 BUFS 4294967295 2 0 )
    ( v_offer m 0 8 0 ) ( v_offer m 1 8 1 ) ( v_offer m 2 8 2 ) ( v_offer m 3 8 77 )
    ( reg_put m + b 80 0 )
    ( eq t `four chains of nonsense` ( v_used m ) 4 )
    ( eq t `the first` ( v_used_len m 0 ) 0 )
    ( eq t `the second` ( v_used_len m 1 ) 0 )
    ( eq t `the third` ( v_used_len m 2 ) 0 )
    ( eq t `the fourth` ( v_used_len m 3 ) 0 )

    // more on offer than the queue holds
    ( fresh_queue m b 8 )
    ( ram_put m + RINGS 4098 2 9 )
    ( reg_put m + b 80 0 )
    ( eq t `too many at once` ( v_used m ) 0 )

    // rings that are not in memory, or no queue at all
    : [i odd [i | 0 -1 -4096 268435456 9223372036854775807 - end 2 - RAM_BASE 2]
    ~ at odd {
        ( fresh_queue m b 8 )
        ( v_queue m b 0 8 at at at )
        ( v_offer m 0 8 0 )
        ( reg_put m + b 80 0 )
    }
    ( v_queue m b 0 0 RINGS + RINGS 4096 + RINGS 8192 ) ( reg_put m + b 80 0 )
    ( v_queue m b 77 8 RINGS + RINGS 4096 + RINGS 8192 ) ( reg_put m + b 80 77 ) ( reg_put m + b 80 4294967295 )
    ( reg_put m + b 56 4096 )
    ( check t `still there` == ( reg_at m b ) 1953655158 )
}

// Any register with any value, over memory of any content.
@ test_any_register Tally t → v {
    : Machine m ( board )
    : ( Rc ( Vec i ) ) seen ( rc_new [( Vec i )] ( vec_new [i] ) )
    ( system_attach m ( rng_new 0 \ i n → ( Vec u ) { ( rand_bytes n ) } ) )
    ( system_attach m ( net_new 1 90525193470467 \ ( Vec u ) f → v { ( vec_push [i] ( rc_get [( Vec i )] seen ) ( vec_len [u] f ) ) } \ → ( Vec u ) { ( rand_bytes 60 ) } \ → v {} ) )
    : ~ i k 0
    ~ < k 65536 { ( ram_put m + RINGS k 8 ? == & k 24 0 + BUFS & ( rand_u64 ) 65535 & ( rand_u64 ) 34359738367 ) = k + k 8 }
    = k 0
    ~ < k 60000 {
        : i r & ( rand_u64 ) 1152921504606846975
        // a virtio slot most often, and at times one set up as it should be
        : i slot & r 1
        : i base ( v_base slot )
        ? == % r 97 0 { ( v_start m base 0 ) ( v_queue m base & >> r 8 1 + 1 & >> r 9 255 RINGS + RINGS 4096 + RINGS 8192 ) } {}
        : i at ?? & >> r 4 7 {
            0 → + UART_BASE & >> r 8 7
            1 → + PLIC_BASE & >> r 8 6291452
            2 → + CLINT_BASE & >> r 8 65532
            _ → + base * 4 & >> r 8 63
        }
        : i x ?? & >> r 20 3 { 0 → & >> r 22 15 1 → + RINGS * 4096 & >> r 22 7 2 → 1 _ → & >> r 22 4294967295 }
        : i n ? < at + UART_BASE 8 1 4
        ? & >= at UART_BASE < at + UART_BASE 8 { ( device_store m at at 1 x ) ( device_load m at at 1 ) } { ( reg_put m at x ) ( reg_at m at ) }
        ? == & r 1023 5 { ( ram_put m + RINGS & >> r 30 65528 8 >> r 7 ) ( devices_poll m ) } {}
        = k + k 1
    }
    : ( Vec i ) lengths ( rc_get [( Vec i )] seen )
    ~ len lengths { ( check t `a frame's length` & >= len 14 <= len NET_FRAME ) }
    ( eq t `still a machine` ( reg_at m ( v_base 1 ) ) 1953655158 )
    ( check t `not turned off by any of it` == ( cg . . m bus wires BUS_OFF ) 0 )
}

// ── what a device writes and what was made from memory ──────────

@ test_code_from_device Tally t → v {
    : Machine m ( board )
    ( machine_jit m )
    // addi a0, a0, 1; and a jump back to it
    ( ram_put m RAM_BASE 4 ( encode OP_ADDI 10 10 0 1 ) )
    ( ram_put m + RAM_BASE 4 4 ( encode OP_JAL 0 0 0 -4 ) )
    ( bus_settle m )
    ( system_run m 4000 )
    ( eq t `the loop ran` ( hg . m hart 10 ) 2000 )
    ( ram_put m RAM_BASE 4 ( encode OP_ADDI 10 10 0 2 ) )
    ( bus_settle m )
    ( system_run m 4000 )
    ( eq t `and as the device left it` ( hg . m hart 10 ) 6000 )

    // LR, then a device writes, then SC, which has to fail
    ( ram_put m + RAM_BASE 64 4 ( encode OP_LR_D 11 12 0 0 ) )
    ( ram_put m + RAM_BASE 68 4 ( encode OP_SC_D 13 12 11 0 ) )
    ( bus_settle m )
    ( reg_set m 12 BUFS )
    ( reg_pc_set m + RAM_BASE 64 )
    ( system_run m 1 )
    ( ram_put m BUFS 8 1 )
    ( bus_settle m )
    ( system_run m 1 )
    ( eq t `no reservation outlasts it` ( reg_get m 13 ) 1 )
    ( reg_pc_set m + RAM_BASE 64 )
    ( system_run m 2 )
    ( eq t `left alone it holds` ( reg_get m 13 ) 0 )
}

// ── interrupts, the serial port, the timer, the switch ──────────

@ test_plic Tally t → v {
    : Machine m ( board )
    : Cells p . m plic
    ( reg_put m + PLIC_BASE 12 3 ) ( reg_put m + PLIC_BASE 20 5 ) ( reg_put m + PLIC_BASE 24 5 )
    ( reg_put m + PLIC_BASE 8320 -1 )  // the supervisor hears of all
    ( plic_line p 3 T ) ( plic_line p 5 T ) ( plic_line p 6 T )
    ( eq t `pending` ( reg_at m + PLIC_BASE 4096 ) 104 )
    ( check t `machine mode hears nothing` ! ( plic_raises p 0 ) )
    ( check t `supervisor mode does` ( plic_raises p 1 ) )
    : i claim + PLIC_BASE 2101252
    ( eq t `the highest, the lowest number first` ( reg_at m claim ) 5 )
    ( eq t `then its equal` ( reg_at m claim ) 6 )
    ( reg_put m - claim 4 7 )
    ( check t `none above the threshold` ! ( plic_raises p 1 ) )
    ( eq t `but one to claim` ( reg_at m claim ) 3 )
    ( eq t `and no more` ( reg_at m claim ) 0 )
    ( reg_put m - claim 4 0 )
    ( reg_put m claim 5 )
    ( eq t `a line that is still up comes again` ( reg_at m claim ) 5 )
    ( plic_line p 5 F )
    ( reg_put m claim 5 )
    ( eq t `one that is down does not` ( reg_at m claim ) 0 )
}

@ test_uart Tally t → v {
    : ( Rc ( Vec u ) ) sent ( rc_new [( Vec u )] ( vec_new [u] ) )
    : ( Rc ( Vec i ) ) asked ( rc_new [( Vec i )] ( vec_zeroed [i] 1 ) )
    : Machine m ( virt_new MB
    \ ( Vec u ) text → v { ( vec_extend [u] ( rc_get [( Vec u )] sent ) text ) }
    \ → ( Vec u ) {
        : ( Vec u ) o ( vec_new [u] )
        ? == ( vec_at [i] ( rc_get [( Vec i )] asked ) 0 ) 0 { ( vec_push [u] o # u 104 ) ( vec_push [u] o # u 105 ) } {}
        ( vec_put [i] ( rc_get [( Vec i )] asked ) 0 1 )
        ^ o
    } )
    : i U UART_BASE
    ( device_store m U U 1 65 )
    ( eq t `a character waits for the line's end` ( vec_len [u] ( rc_get [( Vec u )] sent ) ) 0 )
    ( device_store m U U 1 10 )
    ( eq t `and is sent with it` ( vec_len [u] ( rc_get [( Vec u )] sent ) ) 2 )
    ( device_store m U + U 1 1 1 )
    ( eq t `nothing to read` ( device_load m U + U 5 1 ) 96 )
    ( devices_poll m )
    ( eq t `now there is` ( device_load m U + U 5 1 ) 97 )
    ( eq t `it says why` & ( device_load m U + U 2 1 ) 15 4 )
    ( eq t `h` ( device_load m U U 1 ) 104 )
    ( eq t `i` ( device_load m U U 1 ) 105 )
    ( eq t `no more` & ( device_load m U + U 2 1 ) 15 1 )
}

@ test_clint_and_power Tally t → v {
    : Machine m ( board )
    : i C + CLINT_BASE 16384
    ( reg_put m C 5 ) ( reg_put m + C 4 1 )
    ( eq t `the timer compare in halves` ( device_load m C C 8 ) 4294967301 )
    ( eq t `its high half` ( reg_at m + C 4 ) 1 )
    ( device_store m C C 8 -1 )
    ( eq t `and whole` ( hg . m hart H_MTIMECMP ) -1 )
    ( reg_put m CLINT_BASE 3 )
    ( eq t `the software interrupt is one bit` ( reg_at m CLINT_BASE ) 1 )
    ( reg_put m POWER_BASE 471859 )  // 7 << 16 | 0x3333
    ( check t `off with a status` ?? ( system_run m 10 ) { PowerOff status → == status 7 _ → F } )
}

// Every node that begins ends, and the tree is as long as it says.
@ test_tree Tally t → v {
    : Machine m ( board )
    : ( Vec u ) kernel ( vec_zeroed [u] 16 )
    ( check t `it boots` ?? ( virt_boot m kernel ( vec_new [u] ) `console=ttyS0` F ) { T _ → T F _ → F } )
    : i at ( hg . m hart 11 )
    ( eq t `the hart's number` ( hg . m hart 10 ) 0 )
    : ( @ i i ) be \ i a → i { : ~ i x 0 : ~ i k 0 ~ < k 4 { = x | << x 8 ( bus_get . m bus + a k 1 ) = k + k 1 } x }
    ( eq t `the tree's magic` ( be at ) 3490578157 )
    : i total ( be + at 4 )
    : ~ i p + at ( be + at 8 )
    : ~ i depth 0
    : ~ i nodes 0
    : ~ b on T
    ~ & on < p + at total {
        : i token ( be p )
        = p + p 4
        ?? token {
            1 → {
                ~ != ( bus_get . m bus p 1 ) 0 { = p + p 1 }
                = p & + p 4 -4
                = depth + depth 1
                = nodes + nodes 1
            }
            2 → { = depth - depth 1 }
            3 → { = p & + + p 11 ( be p ) -4 }
            _ → { ( eq t `the tree ends` token 9 ) = on F }
        }
    }
    ( eq t `at the top` depth 0 )
    ( check t `with nodes` > nodes 12 )
}

// ── the network ─────────────────────────────────────────────────

: i GUEST_MAC 90525193470467

@ frame_of i src i dst i proto ( Vec u ) body → ( Vec u ) {
    : ( Vec u ) f ( vec_new [u] )
    ( eth_push_header f UN_MAC GUEST_MAC ( ethertype_ipv4 ) )
    ( ip4_push_header f src dst proto ( vec_len [u] body ) 1 64 T )
    ( vec_extend [u] f body )
    ^ f
}

@ ip_in ( Vec u ) f → Ip4Hdr { : EthHdr e ( eth_parse f ) ^ ( ip4_parse f . e payload_off . e payload_len ) }

@ test_gateway Tally t → v {
    : UserNet n ( usernet_new )
    : ( Vec u ) ask ( vec_new [u] )
    ( arp_push_request ask GUEST_MAC UN_GUEST UN_HOST )
    ( usernet_send n ask )
    : ( Vec u ) told ( usernet_next n )
    : EthHdr e ( eth_parse told )
    : ArpPkt a ( arp_parse told . e payload_off . e payload_len )
    ( check t `the gateway answers ARP` & & . a valid == . a sender_mac UN_MAC == . a sender_ip UN_HOST )
    ( eq t `one answer` ( vec_len [u] ( usernet_next n ) ) 0 )

    : ( Vec u ) d ( vec_new [u] )
    ( dhcp_push_message d ( dhcp_msg_discover ) 4711 GUEST_MAC 0 0 0 )
    : ( Vec u ) du ( vec_new [u] )
    ( udp4_push du 0 4294967295 ( dhcp_client_port ) ( dhcp_server_port ) d 0 ( vec_len [u] d ) )
    ( usernet_send n ( frame_of 0 4294967295 ( ip_proto_udp ) du ) )
    : ( Vec u ) offer ( usernet_next n )
    : Ip4Hdr oi ( ip_in offer )
    : Udp4Hdr ou ( udp4_parse offer . oi payload_off . oi payload_len . oi src . oi dst )
    ( check t `an offer comes` & . oi valid . ou valid )
    : DhcpMsg o ( dhcp_parse offer . ou payload_off . ou payload_len )
    ( check t `it is one` & . o valid == . o msg_type ( dhcp_msg_offer ) )
    ( eq t `for this question` . o xid 4711 )
    ( eq t `with the address` . o yiaddr UN_GUEST )

    : ( Vec u ) hello ( bytes_from_str `hello` )
    : ( Vec u ) ping ( vec_new [u] )
    ( icmp_push ping ( icmp_echo_request ) 0 7 1 hello 0 5 )
    ( usernet_send n ( frame_of UN_GUEST UN_HOST ( ip_proto_icmp ) ping ) )
    : ( Vec u ) pong ( usernet_next n )
    : Ip4Hdr pi ( ip_in pong )
    : IcmpMsg pm ( icmp_parse pong . pi payload_off . pi payload_len )
    ( check t `the gateway answers a ping` & & . pm valid == . pm mtype ( icmp_echo_reply ) == . pi src UN_HOST )
}

// The guest's end of a connection, by the standard library's own machine:
// it says hello to a listener of the host, hears it said back, and closes.
@ test_connection Tally t → v {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( check t `a port to listen on` F ) ^ v } }
    : UserNet n ( usernet_new )
    : Tcb g ( tcb_new )
    : PktBuf o ( pktbuf_new )
    ( tcb_connect g UN_GUEST 40000 UN_HOST ( tcp_local_port l ) 1000 ( mono_ms ) o )
    ( to_net n o )
    ( from_net n g o )
    ( check t `connected` ( tcb_is_established g ) )
    : TcpConn host ?? ( tcp_accept l ) { T c → c F _ → { ( check t `the host sees it` F ) ^ v } }
    : ( Vec u ) hello ( bytes_from_str `hello, host` )
    ( tcb_write g hello 0 11 65536 )
    ( tcb_pump g ( mono_ms ) o )
    ( to_net n o )
    : ( Vec u ) got ( vec_new [u] )
    ( check t `the connection lives` ( heard n g o host got ) )
    ( check t `what the guest said` == ( vec_len [u] got ) 11 )
    ?? ( tcp_write_all host got ) { T _ → {} F _ → {} }
    : ( Vec u ) back ( vec_new [u] )
    : ~ i left 200
    ~ & > left 0 < ( vec_len [u] back ) 11 {
        ( usernet_work n )
        ( from_net n g o )
        ( tcb_read g back 100 )
        ( sleep_ms 1 )
        = left - left 1
    }
    ( check t `comes back` ( bytes_eq back hello ) )
    // the host has said all it wants to, and still hears the guest
    ( check t `the host's end` ( tcp_finish host ) )
    = left 200
    ~ & > left 0 ! ( tcb_fin_rcvd g ) { ( usernet_work n ) ( from_net n g o ) ( sleep_ms 1 ) = left - left 1 }
    ( check t `reaches the guest` ( tcb_fin_rcvd g ) )
    ( tcb_write g hello 0 5 65536 )
    ( tcb_close g ( mono_ms ) o )
    ( to_net n o )
    : ( Vec u ) last ( vec_new [u] )
    ( check t `it still lives` ( heard n g o host last ) )
    ( eq t `the guest's last words` ( vec_len [u] last ) 5 )
    ( check t `and its end` ! ( heard n g o host last ) )
    ( eq t `in this order` ( vec_len [u] last ) 5 )
    = left 200
    ~ & > left 0 > ( vec_len [Flow] . n flows ) 0 { ( usernet_work n ) ( from_net n g o ) ( sleep_ms 1 ) = left - left 1 }
    ( eq t `and nothing is kept` ( vec_len [Flow] . n flows ) 0 )
}

// What the guest says arrives at the host's end, `into` it, before a while
// has passed; F when that is the end of the stream.
@ heard UserNet n Tcb g PktBuf o TcpConn host ( Vec u ) into → b {
    : ~ i left 500
    ~ > left 0 {
        ?? ( tcp_try_read_into host into 100 ) { T k → { ? > k 0 { ^ T } {} } F _ → { ^ F } }
        ( usernet_work n )
        ( from_net n g o )
        ( sleep_ms 1 )
        = left - left 1
    }
    ( nurl_println `nothing was heard` )
    ^ T
}

// the guest's segments, as frames, into the network
@ to_net UserNet n PktBuf o → v {
    : i count ( pktbuf_count o )
    : ~ i k 0
    ~ < k count {
        : ( Vec u ) body ( vec_new [u] )
        ( vec_extend_range [u] body ( pktbuf_bytes o ) ( pktbuf_start o k ) ( pktbuf_len o k ) )
        ( usernet_send n ( frame_of UN_GUEST UN_HOST ( ip_proto_tcp ) body ) )
        = k + k 1
    }
    ( pktbuf_clear o )
}

// what the network has for the guest, into its machine, and the answers back
@ from_net UserNet n Tcb g PktBuf o → v {
    : ~ i left 64
    ~ > left 0 {
        = left - left 1
        : ( Vec u ) f ( usernet_next n )
        ? == ( vec_len [u] f ) 0 { ^ v } {}
        : Ip4Hdr ip ( ip_in f )
        : TcpSeg s ( tcpseg_parse f . ip payload_off . ip payload_len . ip src . ip dst )
        ? . s valid { ( tcb_input g s f ( mono_ms ) o ) ( to_net n o ) } {}
    }
}

// Frames that are cut short or bent, and connections to nobody.
@ test_bent_frames Tally t → v {
    : UserNet n ( usernet_new )
    : ( Vec u ) d ( vec_new [u] )
    ( dhcp_push_message d ( dhcp_msg_discover ) 4711 GUEST_MAC 0 0 0 )
    : ( Vec u ) du ( vec_new [u] )
    ( udp4_push du 0 4294967295 ( dhcp_client_port ) ( dhcp_server_port ) d 0 ( vec_len [u] d ) )
    : ( Vec u ) good ( frame_of 0 4294967295 ( ip_proto_udp ) du )
    : ~ i k 0
    ~ < k ( vec_len [u] good ) {
        : ( Vec u ) cut ( vec_new [u] )
        ( vec_extend_range [u] cut good 0 k )
        ( usernet_send n cut )
        : ( Vec u ) bent ( vec_clone [u] good )
        ( vec_put [u] bent k # u ^^ # i ( vec_at [u] bent k ) 255 )
        ( usernet_send n bent )
        = k + k 1
    }
    = k 0
    ~ < k 3000 {
        // never TCP or UDP with a good checksum, so nothing leaves the host
        ( usernet_send n ( rand_bytes % k 200 ) )
        = k + k 1
    }
    ( check t `no more frames held than may be` <= ( vec_len [( Vec u )] . n frames ) UN_FRAMES )
    ( eq t `no connection` ( vec_len [Flow] . n flows ) 0 )

    // a port of the host nobody listens on
    : UserNet q ( usernet_new )
    : Tcb g ( tcb_new )
    : PktBuf o ( pktbuf_new )
    ( tcb_connect g UN_GUEST 40000 UN_HOST 1 1000 ( mono_ms ) o )
    ( to_net q o )
    ( from_net q g o )
    ( check t `refused` ( tcb_was_reset g ) )
}

@ main → i {
    : ( Vec i ) n ( vec_zeroed [i] 2 )
    : Tally t @ Tally { n }
    ( test_virtio t )
    ( test_hostile_rings t )
    ( test_any_register t )
    ( test_code_from_device t )
    ( test_plic t )
    ( test_uart t )
    ( test_clint_and_power t )
    ( test_tree t )
    ( test_gateway t )
    ( test_connection t )
    ( test_bent_frames t )
    : i all ( vec_at [i] . t n 0 )
    : i bad ( vec_at [i] . t n 1 )
    ( nurl_println ( nurl_str_cat4 `device_test: ` ( nurl_str_int - all bad ) ` of ` ( nurl_str_cat ( nurl_str_int all ) ` checks pass` ) ) )
    ^ ? == bad 0 0 1
}
