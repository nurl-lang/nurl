// udp_timeout.nu — udp_set_timeout bounds each receive, on a fiber as on a
// thread (AGORA-1795: on a fiber the read waited for a datagram, however long).
//
// A socket nobody sends to, read with each of the three receives; then one
// that a datagram reaches in time; then a call with a deadline of its own,
// which leaves the socket's timeout as it was.
// requires: live fibers

$ `stdlib/std/async.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/time.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ line s where s what b ok → v {
    ( nurl_print where ) ( nurl_print `, ` ) ( nurl_print what ) ( nurl_print ? ok `: ok\n` `: WRONG\n` )
}

// Did the call that began at `t0` end by the timeout of `ms`, and not long
// after? (A loaded machine is given two seconds.)
@ in_time i t0 i ms b timeout → b {
    : i took / - ( monotonic_ns ) t0 1000000
    ^ && timeout && >= took - ms 2 < took + ms 2000
}

@ timed_out NetErr e → b { ^ ?? e { NetTimeout → T _ → F } }

@ quiet s where → v {
    : UdpSocket u ?? ( udp_bind `127.0.0.1` 0 ) { T x → x F _ → { ( line where `bind` F ) ^ } }
    : UdpSocket peer ?? ( udp_bind `127.0.0.1` 0 ) { T x → x F _ → { ( line where `bind` F ) ^ } }
    ?? ( udp_connect u `127.0.0.1` ( udp_local_port peer ) ) { T _ → {} F _ → { ( line where `connect` F ) ^ } }
    ( udp_set_timeout u 60 )
    : i a ( monotonic_ns )
    ( line where `udp_recv_from` ( in_time a 60 ?? ( udp_recv_from u 100 ) { T _ → F F e → ( timed_out e ) } ) )
    : i b ( monotonic_ns )
    ( line where `udp_recv` ( in_time b 60 ?? ( udp_recv u 100 ) { T _ → F F e → ( timed_out e ) } ) )
    : ( Vec u ) buf ( vec_with_cap [u] 100 )
    : ( Vec u ) from ( udp_addr_new )
    : i c ( monotonic_ns )
    ( line where `udp_recv_into` ( in_time c 60 ?? ( udp_recv_into u buf from ) { T _ → F F e → ( timed_out e ) } ) )
    : i d ( monotonic_ns )
    ( line where `a deadline of its own` ( in_time d 20 ?? ( udp_recv_into_deadline u buf from 20 ) { T _ → F F e → ( timed_out e ) } ) )
    : i e ( monotonic_ns )
    ( line where `the timeout after that` ( in_time e 60 ?? ( udp_recv_into u buf from ) { T _ → F F x → ( timed_out x ) } ) )
    ( udp_set_timeout u 5000 )
    : i f ( monotonic_ns )
    ( line where `a deadline long before the timeout` ( in_time f 20 ?? ( udp_recv_into_deadline u buf from 20 ) { T _ → F F x → ( timed_out x ) } ) )
    ?? ( udp_send_str_to peer `hello` `127.0.0.1` ( udp_local_port u ) ) { T _ → {} F _ → {} }
    ( line where `a datagram in time` ?? ( udp_recv_from u 100 ) { T p → == ( vec_len [u] . p data ) 5 F _ → F } )
}

@ main → i {
    ( quiet `thread` )
    ( runtime_init 2 )
    ( spawn_owned \ → v { ( quiet `fiber` ) } )
    ( runtime_run )
    ( runtime_shutdown )
    ^ 0
}
