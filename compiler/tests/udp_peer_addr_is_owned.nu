// udp_peer_addr_is_owned.nu — the peer's address is the caller's own text:
// what the socket receives next, from somebody else, changes nothing in it.
// requires: live
$ `stdlib/std/net.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ bound → ?UdpSocket {
    ^ ?? ( udp_bind `127.0.0.1` 0 ) { T k → @ ?UdpSocket { T k } F _ → @ ?UdpSocket { F } }
}

@ got UdpSocket at → b { ^ ?? ( udp_recv_from at 64 ) { T _ → T F _ → F } }

@ says UdpSocket from UdpSocket at s text → b {
    ^ ?? ( udp_send_str_to from text `127.0.0.1` ( udp_local_port at ) ) { T _ → ( got at ) F _ → F }
}

@ ends_in_port_of String addr UdpSocket sk → b { ^ ( string_eq addr ( udp_local_addr sk ) ) }

@ run UdpSocket at UdpSocket one UdpSocket two → v {
    ( nurl_print_int ( string_len ( udp_peer_addr at ) ) )
    ( nurl_println ` bytes before the first` )
    ? ! ( says one at `a` ) { ( nurl_println `no first datagram` ) ^ } {}
    : String first ( udp_peer_addr at )
    ? ! ( says two at `b` ) { ( nurl_println `no second datagram` ) ^ } {}
    : String second ( udp_peer_addr at )
    ( nurl_println ? ( ends_in_port_of first one ) `the first is still the first` `WRONG first` )
    ( nurl_println ? ( ends_in_port_of second two ) `the second is the second` `WRONG second` )
}

@ main → i {
    ?? ( bound ) {
        T at → {
            ( udp_set_timeout at 5000 )
            ?? ( bound ) {
                T one → { ?? ( bound ) { T two → ( run at one two ) F → ( nurl_println `no socket` ) } }
                F → ( nurl_println `no socket` )
            }
        }
        F → ( nurl_println `no socket` )
    }
    ^ 0
}
