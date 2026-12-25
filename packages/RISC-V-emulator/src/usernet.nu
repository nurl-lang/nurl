// src/usernet.nu — a network for a guest without any rights on the host.
//
// The guest is 10.0.2.15 on a network of its own. 10.0.2.2 is the gateway
// and stands for the host itself, 10.0.2.3 is a name server and stands for
// the host's. The gateway hands out the address over DHCP, answers ARP and
// pings, and what the guest sends elsewhere by TCP or UDP goes out through
// ordinary sockets of this process: for TCP it is the other end of the
// guest's connection (the standard library's state machine) and copies
// between the two. A forwarded port is a listening socket of the host whose
// connections are opened to the guest.
//
// Everything a guest can make this hold is counted: connections, sockets,
// frames, bytes in flight.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/net/eth.nu`
$ `stdlib/net/arp.nu`
$ `stdlib/net/ipv4.nu`
$ `stdlib/net/icmp.nu`
$ `stdlib/net/udp4.nu`
$ `stdlib/net/tcpseg.nu`
$ `stdlib/net/tcp.nu`
$ `stdlib/net/pktbuf.nu`
$ `stdlib/net/dhcp.nu`

: i UN_GUEST 167772687  // 10.0.2.15
: i UN_HOST 167772674  // 10.0.2.2
: i UN_DNS 167772675  // 10.0.2.3
: i UN_MASK 4294967040
: i LOCALHOST 2130706433
// the gateway's address on the wire, 52:55:0a:00:02:02
: i UN_MAC 90525193470466

: i UN_FLOWS 256
: i UN_TALKS 128
: i UN_FRAMES 512
// bytes held per connection and direction
: i UN_BUFFER 65536
// a UDP port nobody has used for this long is given up
: i UN_TALK_MS 120000
// the guest stands still while the host connects, for no longer than this
: i UN_CONNECT_MS 3000

// a TCP connection: the guest's end, and a socket of the host
: Flow {
    Tcb tcb
    TcpConn conn
    // what the guest has sent and the socket has not taken yet
    ( Vec u ) up
    ( Vec i ) w
}

// a flow's words: the other end's address and port as the guest knows them,
// the guest's port; what has ended
: i FL_IP 0
: i FL_PORT 1
: i FL_GUEST 2
: i FL_HOST_DONE 3  // the socket has no more to say
: i FL_GUEST_DONE 4  // the guest has not, and the socket knows
: i FL_DEAD 5

// a UDP port of the guest: a socket of the host, when it was last used
: Talk { UdpSocket sock i port ( Vec i ) used }

: Forward { TcpListener from i port }

: UserNet {
    ( Vec i ) w
    ( Vec ( Vec u ) ) frames
    ( Vec Flow ) flows
    ( Vec Talk ) talks
    ( Vec Forward ) forwards
    // the host's name server, empty when it has none
    String dns
}

// its words: the guest's address on the wire, the next packet's number, the
// next port for a connection to the guest, frames taken from `frames`
: i UW_MAC 0
: i UW_ID 1
: i UW_PORT 2
: i UW_TAKEN 3

@ usernet_new → UserNet {
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w 0 )
    ( vec_push [i] w 1 )
    ( vec_push [i] w 0 )
    ( vec_push [i] w 0 )
    ^ @ UserNet { w ( vec_new [( Vec u )] ) ( vec_new [Flow] ) ( vec_new [Talk] ) ( vec_new [Forward] ) ( __name_server ) }
}

// Have connections to `host`:`port` of the host reach the guest's `to`. F
// when the host will not listen there.
@ usernet_forward UserNet n s host i port i to → b {
    ?? ( tcp_listen host port ) {
        T l → { ( vec_push [Forward] . n forwards @ Forward { l to } ) ^ T }
        F _ → { ^ F }
    }
}

// the first name server of the host's configuration that is an IPv4 address
@ __name_server → String {
    : String text ?? ( read_file `/etc/resolv.conf` ) { T t → t F _ → ( string_new ) }
    : ( Vec String ) lines ( string_split text `\n` )
    ~ line lines {
        : ( Vec String ) words ( string_split line ` ` )
        ? & >= ( vec_len [String] words ) 2 != 0 ( nurl_str_eq ( string_data ( vec_at [String] words 0 ) ) `nameserver` ) {
            ?? ( ipv4_parse ( string_data ( vec_at [String] words 1 ) ) ) {
                T _ → { ^ ( string_clone ( vec_at [String] words 1 ) ) }
                F _ → {}
            }
        } {}
    }
    ^ ( string_new )
}

@ __now → i { ^ / ( monotonic_ns ) 1000000 }

// ── frames to the guest ─────────────────────────────────────────

// The next frame for the guest, empty when there is none.
@ usernet_next UserNet n → ( Vec u ) {
    : i at ( vec_at [i] . n w UW_TAKEN )
    ? >= at ( vec_len [( Vec u )] . n frames ) { ^ ( vec_new [u] ) } {}
    : ( Vec u ) f ( vec_clone [u] ( vec_at [( Vec u )] . n frames at ) )
    ? == + at 1 ( vec_len [( Vec u )] . n frames ) {
        ( vec_clear [( Vec u )] . n frames )
        ( vec_put [i] . n w UW_TAKEN 0 )
    } { ( vec_put [i] . n w UW_TAKEN + at 1 ) }
    ^ f
}

@ __queue UserNet n sink ( Vec u ) frame → v {
    // a guest that does not listen loses frames, as on a wire
    ? < ( vec_len [( Vec u )] . n frames ) UN_FRAMES { ( vec_push [( Vec u )] . n frames frame ) } {}
}

// an IPv4 packet around bytes [at, at + len) of `body`
@ __packet UserNet n i src i dst i proto ( Vec u ) body i at i len → v {
    : ( Vec u ) f ( vec_new [u] )
    : i mac ( vec_at [i] . n w UW_MAC )
    ( eth_push_header f ? == dst 4294967295 ( mac_broadcast ) mac UN_MAC ( ethertype_ipv4 ) )
    : i id ( vec_at [i] . n w UW_ID )
    ( vec_put [i] . n w UW_ID & + id 1 65535 )
    ( ip4_push_header f src dst proto len id 64 T )
    ( vec_extend_range [u] f body at len )
    ( __queue n f )
}

@ __segments UserNet n i src PktBuf o → v {
    : i count ( pktbuf_count o )
    : ~ i k 0
    ~ < k count {
        ( __packet n src UN_GUEST ( ip_proto_tcp ) ( pktbuf_bytes o ) ( pktbuf_start o k ) ( pktbuf_len o k ) )
        = k + k 1
    }
    ( pktbuf_clear o )
}

// ── frames from the guest ───────────────────────────────────────

@ usernet_send UserNet n ( Vec u ) frame → v {
    : EthHdr eh ( eth_parse frame )
    ? ! . eh valid { ^ v } {}
    ( vec_put [i] . n w UW_MAC . eh src )
    ? == . eh ethertype ( ethertype_arp ) { ( __arp n ( arp_parse frame . eh payload_off . eh payload_len ) ) ^ v } {}
    ? != . eh ethertype ( ethertype_ipv4 ) { ^ v } {}
    : Ip4Hdr ip ( ip4_parse frame . eh payload_off . eh payload_len )
    ? ! . ip valid { ^ v } {}
    : i proto . ip proto
    ? == proto ( ip_proto_udp ) { ( __udp n frame ip ) ^ v } {}
    ? == proto ( ip_proto_tcp ) { ( __tcp n frame ip ) ^ v } {}
    ? & == proto ( ip_proto_icmp ) | == . ip dst UN_HOST == . ip dst UN_DNS { ( __ping n frame ip ) } {}
}

@ __arp UserNet n ArpPkt a → v {
    ? ! & . a valid == . a op ( arp_op_request ) { ^ v } {}
    ? ! | == . a target_ip UN_HOST == . a target_ip UN_DNS { ^ v } {}
    : ( Vec u ) f ( vec_new [u] )
    ( arp_push_reply f UN_MAC . a target_ip . a sender_mac . a sender_ip )
    ( __queue n f )
}

@ __ping UserNet n ( Vec u ) frame Ip4Hdr ip → v {
    : IcmpMsg q ( icmp_parse frame . ip payload_off . ip payload_len )
    ? ! & . q valid == . q mtype ( icmp_echo_request ) { ^ v } {}
    : ( Vec u ) o ( vec_new [u] )
    ( icmp_push_echo_reply o q frame )
    ( __packet n . ip dst . ip src ( ip_proto_icmp ) o 0 ( vec_len [u] o ) )
}

// ── UDP ─────────────────────────────────────────────────────────

@ __udp UserNet n ( Vec u ) frame Ip4Hdr ip → v {
    : Udp4Hdr d ( udp4_parse frame . ip payload_off . ip payload_len . ip src . ip dst )
    ? ! . d valid { ^ v } {}
    ? == . d dst_port ( dhcp_server_port ) { ( __dhcp n ( dhcp_parse frame . d payload_off . d payload_len ) ) ^ v } {}
    : i k ( __talk_for n . d src_port )
    ? < k 0 { ^ v } {}
    : String to ( __outside n . ip dst )
    ? == ( string_len to ) 0 { ^ v } {}
    : ( Vec u ) body ( vec_new [u] )
    ( vec_extend_range [u] body frame . d payload_off . d payload_len )
    ( vec_put [i] . ( vec_at [Talk] . n talks k ) used 0 ( __now ) )
    ?? ( udp_send_to . ( vec_at [Talk] . n talks k ) sock body ( string_data to ) . d dst_port ) { T _ → {} F _ → {} }
}

// how the host names an address of the guest's network; empty for none
@ __outside UserNet n i ip → String {
    ? == ip UN_HOST { ^ ( string_from `127.0.0.1` ) } {}
    ? == ip UN_DNS { ^ ( string_clone . n dns ) } {}
    // the rest of the guest's own network is empty, and neither broadcast
    // nor multicast leaves it
    ? | | == & ip UN_MASK & UN_HOST UN_MASK >= ip 3758096384 == >> ip 24 0 { ^ ( string_new ) } {}
    ^ ( ipv4_str ip )
}

@ __inside_name UserNet n String peer → i {
    ? ( string_eq peer ( string_from `127.0.0.1` ) ) { ^ UN_HOST } {}
    ? & > ( string_len . n dns ) 0 ( string_eq peer . n dns ) { ^ UN_DNS } {}
    ^ ?? ( ipv4_parse ( string_data peer ) ) { T ip → ip F _ → 0 }
}

// the socket for a UDP port of the guest, made when it has none; -1 when
// there may be no more
@ __talk_for UserNet n i port → i {
    : i count ( vec_len [Talk] . n talks )
    : ~ i k 0
    ~ < k count { ? == . ( vec_at [Talk] . n talks k ) port port { ^ k } {} = k + k 1 }
    ? >= count UN_TALKS { ^ -1 } {}
    ?? ( udp_bind `0.0.0.0` 0 ) {
        T sock → {
            ( udp_set_nonblock sock 1 )
            : ( Vec i ) used ( vec_new [i] )
            ( vec_push [i] used ( __now ) )
            ( vec_push [Talk] . n talks @ Talk { sock port used } )
            ^ count
        }
        F _ → { ^ -1 }
    }
}

@ __udp_work UserNet n i now → v {
    : ~ i k 0
    ~ < k ( vec_len [Talk] . n talks ) {
        : ~ i left 16
        ~ > left 0 {
            = left - left 1
            ?? ( udp_recv_from . ( vec_at [Talk] . n talks k ) sock 2048 ) {
                T pkt → {
                    ( vec_put [i] . ( vec_at [Talk] . n talks k ) used 0 now )
                    ( __udp_back n . pkt data . pkt peer . ( vec_at [Talk] . n talks k ) port )
                }
                F _ → { = left 0 }
            }
        }
        ? > - now ( vec_at [i] . ( vec_at [Talk] . n talks k ) used 0 ) UN_TALK_MS { : ?Talk gone ( vec_remove [Talk] . n talks k ) } { = k + k 1 }
    }
}

// A datagram from "address:port" for the guest's port.
@ __udp_back UserNet n ( Vec u ) data String peer i port → v {
    // longer ones would need fragments, which the guest's stack refuses
    ? > ( vec_len [u] data ) 1472 { ^ v } {}
    : ( Vec String ) parts ( string_split peer `:` )
    ? != ( vec_len [String] parts ) 2 { ^ v } {}
    : i ip ( __inside_name n ( string_clone ( vec_at [String] parts 0 ) ) )
    : i from ?? ( string_to_int ( vec_at [String] parts 1 ) ) { T x → x F _ → 0 }
    ? == ip 0 { ^ v } {}
    : ( Vec u ) o ( vec_new [u] )
    ( udp4_push o ip UN_GUEST from port data 0 ( vec_len [u] data ) )
    ( __packet n ip UN_GUEST ( ip_proto_udp ) o 0 ( vec_len [u] o ) )
}

// ── DHCP ────────────────────────────────────────────────────────

@ __dhcp UserNet n DhcpMsg q → v {
    ? ! & . q valid == . q op ( dhcp_op_request ) { ^ v } {}
    : i kind ? == . q msg_type ( dhcp_msg_discover ) ( dhcp_msg_offer ) ? == . q msg_type ( dhcp_msg_request ) ( dhcp_msg_ack ) 0
    ? == kind 0 { ^ v } {}
    : ( Vec u ) m ( vec_new [u] )
    // a reply, for Ethernet
    ( vec_push [u] m # u ( dhcp_op_reply ) ) ( vec_push [u] m # u 1 ) ( vec_push [u] m # u 6 ) ( vec_push [u] m # u 0 )
    ( bytes_push_u32_be m # u32 . q xid )
    ( bytes_push_u32_be m # u32 32768 )
    ( bytes_push_u32_be m # u32 0 )
    ( bytes_push_u32_be m # u32 UN_GUEST )
    ( bytes_push_u32_be m # u32 UN_HOST )
    ( bytes_push_u32_be m # u32 0 )
    ( eth_push_mac m . q chaddr_mac )
    : ~ i k 0
    ~ < k 202 { ( vec_push [u] m # u 0 ) = k + k 1 }
    ( bytes_push_u32_be m # u32 ( dhcp_magic ) )
    ( vec_push [u] m # u ( dhcp_opt_msg_type ) ) ( vec_push [u] m # u 1 ) ( vec_push [u] m # u kind )
    ( __option m ( dhcp_opt_server_id ) UN_HOST )
    ( __option m ( dhcp_opt_lease ) 86400 )
    ( __option m ( dhcp_opt_subnet ) UN_MASK )
    ( __option m ( dhcp_opt_router ) UN_HOST )
    ( __option m ( dhcp_opt_dns ) UN_DNS )
    ( vec_push [u] m # u ( dhcp_opt_end ) )
    : ( Vec u ) o ( vec_new [u] )
    ( udp4_push o UN_HOST 4294967295 ( dhcp_server_port ) ( dhcp_client_port ) m 0 ( vec_len [u] m ) )
    ( __packet n UN_HOST 4294967295 ( ip_proto_udp ) o 0 ( vec_len [u] o ) )
}

@ __option ( Vec u ) m i code i x → v {
    ( vec_push [u] m # u code )
    ( vec_push [u] m # u 4 )
    ( bytes_push_u32_be m # u32 x )
}

// ── TCP ─────────────────────────────────────────────────────────

@ __fw Flow f i k → i { ^ ( vec_at [i] . f w k ) }

@ __fw_set Flow f i k i x → v { ( vec_put [i] . f w k x ) }

@ __flow Tcb tcb TcpConn conn i ip i port i guest → Flow {
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w ip )
    ( vec_push [i] w port )
    ( vec_push [i] w guest )
    ( vec_push [i] w 0 )
    ( vec_push [i] w 0 )
    ( vec_push [i] w 0 )
    ( tcp_set_nonblock_conn conn 1 )
    ^ @ Flow { tcb conn ( vec_new [u] ) w }
}

// an initial sequence number nobody can guess
@ __iss → i { ^ & ( rand_u64 ) 4294967295 }

@ __tcp UserNet n ( Vec u ) frame Ip4Hdr ip → v {
    : TcpSeg seg ( tcpseg_parse frame . ip payload_off . ip payload_len . ip src . ip dst )
    ? ! . seg valid { ^ v } {}
    : i now ( __now )
    : PktBuf o ( pktbuf_new )
    : i count ( vec_len [Flow] . n flows )
    : ~ i k 0
    ~ < k count {
        : Flow f ( vec_at [Flow] . n flows k )
        ? & & == ( __fw f FL_IP ) . ip dst == ( __fw f FL_PORT ) . seg dst_port == ( __fw f FL_GUEST ) . seg src_port {
            ( tcb_input . f tcb seg frame now o )
            ( __pass f now o )
            ( __segments n . ip dst o )
            ^ v
        } {}
        = k + k 1
    }
    ? != & . seg flags | | ( tcp_syn ) ( tcp_ack ) ( tcp_rst ) ( tcp_syn ) { ( __refuse n seg ip ) ^ v } {}
    : String to ( __outside n . ip dst )
    ? | == ( string_len to ) 0 >= count UN_FLOWS { ( __refuse n seg ip ) ^ v } {}
    ?? ( tcp_connect_timeout ( string_data to ) . seg dst_port UN_CONNECT_MS ) {
        T conn → {
            : Tcb tcb ( tcb_new )
            ( tcb_listen tcb . ip dst . seg dst_port )
            ( tcb_set_remote_ip tcb . ip src )
            ( tcb_set_remote_port tcb . seg src_port )
            ( tcb_set_iss tcb ( __iss ) )
            ( tcb_input tcb seg frame ( __now ) o )
            ( __segments n . ip dst o )
            ( vec_push [Flow] . n flows ( __flow tcb conn . ip dst . seg dst_port . seg src_port ) )
        }
        F _ → { ( __refuse n seg ip ) }
    }
}

// Nobody is there: say so, unless that is what the segment says itself.
@ __refuse UserNet n TcpSeg s Ip4Hdr ip → v {
    ? != 0 & . s flags ( tcp_rst ) { ^ v } {}
    : ( Vec u ) o ( vec_new [u] )
    : ( Vec u ) none ( vec_new [u] )
    : b acks != 0 & . s flags ( tcp_ack )
    : i flags ? acks ( tcp_rst ) | ( tcp_rst ) ( tcp_ack )
    : i ack ? acks 0 ( seq_add . s seq ( tcpseg_seq_len s ) )
    ( tcpseg_push o . ip dst . ip src . s dst_port . s src_port ? acks . s ack 0 ack flags 0 0 -1 none 0 0 )
    ( __packet n . ip dst . ip src ( ip_proto_tcp ) o 0 ( vec_len [u] o ) )
}

// Move what can be moved between the two ends of a connection; segments for
// the guest go to `o`.
@ __pass Flow f i now PktBuf o → v {
    // the guest's bytes to the socket
    ? < ( vec_len [u] . f up ) UN_BUFFER { ( tcb_read . f tcb . f up UN_BUFFER ) } {}
    ? > ( vec_len [u] . f up ) 0 {
        ?? ( tcp_try_write_wire . f conn . f up 0 ) {
            T sent → { ? > sent 0 { ( bytes_drop_front . f up sent ) } {} }
            F _ → { ( tcb_abort . f tcb o ) ( __fw_set f FL_DEAD 1 ) }
        }
    } {}
    : b drained & == ( vec_len [u] . f up ) 0 == ( tcb_recv_queue_len . f tcb ) 0
    ? & & drained ( tcb_fin_rcvd . f tcb ) == ( __fw f FL_GUEST_DONE ) 0 {
        : b said ( tcp_finish . f conn )
        ( __fw_set f FL_GUEST_DONE 1 )
    } {}
    ( tcb_window_update . f tcb o )
    // the socket's bytes to the guest, when it can take them
    : i st ( tcb_state . f tcb )
    : b takes | == st ( tcp_established ) == st ( tcp_close_wait )
    : i room - UN_BUFFER ( tcb_send_queue_len . f tcb )
    ? & & takes > room 0 == ( __fw f FL_HOST_DONE ) 0 {
        : ( Vec u ) got ( vec_new [u] )
        ?? ( tcp_try_read_into . f conn got ? < room 16384 room 16384 ) {
            T k → { ? > k 0 { ( tcb_write . f tcb got 0 k + UN_BUFFER 16384 ) } {} }
            F e → { ?? e { NetClosed → { ( __fw_set f FL_HOST_DONE 1 ) } _ → { ( tcb_abort . f tcb o ) ( __fw_set f FL_DEAD 1 ) } } }
        }
    } {}
    ? & & == ( __fw f FL_HOST_DONE ) 1 takes == ( __fw f FL_DEAD ) 0 { ( tcb_finish . f tcb now o ) ( __fw_set f FL_HOST_DONE 2 ) } {}
    ( tcb_pump . f tcb now o )
    ( tcb_tick . f tcb now o )
    // nothing is lost between here and the guest, so an end needs no wait
    ? | | ( tcb_is_closed . f tcb ) ( tcb_was_reset . f tcb ) == ( tcb_state . f tcb ) ( tcp_time_wait ) { ( __fw_set f FL_DEAD 1 ) } {}
}

// Connections from the host to forwarded ports.
@ __forward_work UserNet n i now → v {
    : i count ( vec_len [Forward] . n forwards )
    : ~ i k 0
    ~ < k count {
        ? & & == ( tcp_listener_pending . ( vec_at [Forward] . n forwards k ) from 0 ) 1 < ( vec_len [Flow] . n flows ) UN_FLOWS != ( vec_at [i] . n w UW_MAC ) 0 {
            ?? ( tcp_accept . ( vec_at [Forward] . n forwards k ) from ) {
                T conn → { ( __open_to_guest n conn . ( vec_at [Forward] . n forwards k ) port now ) }
                F _ → {}
            }
        } {}
        = k + k 1
    }
}

@ __open_to_guest UserNet n TcpConn conn i to i now → v {
    : i port + 49152 & ( vec_at [i] . n w UW_PORT ) 16383
    ( vec_put [i] . n w UW_PORT + ( vec_at [i] . n w UW_PORT ) 1 )
    : Tcb tcb ( tcb_new )
    : PktBuf o ( pktbuf_new )
    ( tcb_connect tcb UN_HOST port UN_GUEST to ( __iss ) now o )
    ( __segments n UN_HOST o )
    ( vec_push [Flow] . n flows ( __flow tcb conn UN_HOST port to ) )
}

// Time has passed.
@ usernet_work UserNet n → v {
    : i now ( __now )
    ( __forward_work n now )
    : PktBuf o ( pktbuf_new )
    : ~ i k 0
    ~ < k ( vec_len [Flow] . n flows ) {
        ( __pass ( vec_at [Flow] . n flows k ) now o )
        ( __segments n ( __fw ( vec_at [Flow] . n flows k ) FL_IP ) o )
        ? != ( __fw ( vec_at [Flow] . n flows k ) FL_DEAD ) 0 { : ?Flow gone ( vec_remove [Flow] . n flows k ) } { = k + k 1 }
    }
    ( __udp_work n now )
}
