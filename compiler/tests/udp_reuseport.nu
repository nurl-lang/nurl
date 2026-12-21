// udp_reuseport.nu — udp_bind_opts with reuse_port (SO_REUSEPORT set
// before the bind): two sockets share one port, a socket that did not
// ask cannot join them (nor they it), every datagram sent to the port
// reaches one of the two, and one peer's datagrams all reach the same
// one. On Linux the kernel spreads 64 peers over both sockets.
// requires: live

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/sysinfo.nu`

@ say s what b ok → i {
    ( nurl_print what )
    ( nurl_println ? ok `: ok` `: FAIL` )
    ^ ? ok 0 1
}

// Every datagram waiting on `s` now; their first bytes in `firsts`.
@ drain UdpSocket s ( Vec i ) firsts → i {
    : ( Vec u ) buf ( vec_with_cap [u] 64 )
    : ( Vec u ) from ( udp_addr_new )
    : ~ i n 0
    ~ T {
        ?? ( udp_recv_into_deadline s buf from 50 ) {
            T k → { ? > k 0 { ( vec_push [i] firsts # i ( vec_at [u] buf 0 ) ) = n + n 1 } {} }
            F _ → { break }
        }
    }
    ^ n
}

@ main → i {
    : ~ i bad 0
    // The shared port is fixed, one no other corpus test binds
    // (tools/check_test_ports.py) and outside the ephemeral range: a port
    // the kernel picks for a socket that asks to share it (bind 0) may be
    // one another socket of the same user already shares, or one such a
    // socket picks later, and that socket would take datagrams too.
    : i port 18975
    : UdpBindOpts shared @ UdpBindOpts { T }
    : UdpSocket a ?? ( udp_bind_opts `127.0.0.1` port shared ) { T x → x F _ → { ( nurl_println `bind a: FAIL` ) ^ 1 } }
    : !UdpSocket NetErr rb ( udp_bind_opts `127.0.0.1` port shared )
    = bad + bad ( say `a second socket that asks shares the port` ?? rb { T _ → T F _ → F } )
    : UdpSocket b ?? rb { T x → x F _ → { ^ 1 } }
    : !UdpSocket NetErr rc ( udp_bind `127.0.0.1` port )
    = bad + bad ( say `a socket that does not ask cannot join them` ?? rc { T _ → F F _ → T } )
    // a port held by a socket that did not ask is its own (the kernel
    // picks it: a socket that does not ask shares with none)
    : UdpSocket lone ?? ( udp_bind `127.0.0.1` 0 ) { T x → x F _ → { ^ 1 } }
    : i lport ( udp_local_port lone )
    ? <= lport 0 { ( nurl_println `the port of lone: FAIL` ) ^ 1 } {}
    : !UdpSocket NetErr rd ( udp_bind_opts `127.0.0.1` lport shared )
    = bad + bad ( say `nor can they join one that did not` ?? rd { T _ → F F _ → T } )
    // 64 peers, peer k sending 4 datagrams whose first byte is k
    : ( Vec UdpSocket ) peers ( vec_new [UdpSocket] )
    : ~ i k 0
    ~ < k 64 {
        ?? ( udp_bind `127.0.0.1` 0 ) {
            T p → {
                : ~ i j 0
                ~ < j 4 {
                    : ( Vec u ) d ( vec_new [u] )
                    ( vec_push [u] d # u k )
                    ( vec_push [u] d # u j )
                    : !i NetErr _s ( udp_send_to p d `127.0.0.1` port )
                    = j + j 1
                }
                ( vec_push [UdpSocket] peers p )
            }
            F _ → {}
        }
        = k + k 1
    }
    : ( Vec i ) fa ( vec_new [i] )
    : ( Vec i ) fb ( vec_new [i] )
    : i na ( drain a fa )
    : i nb ( drain b fb )
    = bad + bad ( say `every datagram reached one of the two` == + na nb 256 )
    // a peer's datagrams: all on one socket
    : ~ b split F
    = k 0
    ~ < k 64 {
        : ~ i ia 0
        : ~ i j 0
        ~ < j ( vec_len [i] fa ) { ? == ( vec_at [i] fa j ) k { = ia + ia 1 } {} = j + j 1 }
        ? & > ia 0 < ia 4 { = split T } {}
        = k + k 1
    }
    = bad + bad ( say `one peer's datagrams all reach the same socket` ! split )
    ? == ( sys_os ) SYS_OS_LINUX {
        = bad + bad ( say `the kernel spreads the peers over both` & > na 0 > nb 0 )
    } { ( say `the kernel spreads the peers over both` T ) }
    // udp_send_batch walks the lengths as given: one past `data` is
    // refused before any byte is read, as is a negative one
    : ( Vec u ) to ?? ( udp_addr_resolve `127.0.0.1` port ) { T x → x F _ → ( udp_addr_new ) }
    : ( Vec u ) one ( vec_new [u] )
    ( vec_push [u] one # u 1 )
    : ( Vec i ) past ( vec_new [i] )
    ( vec_push [i] past 64 )
    = bad + bad ( say `a batch whose lengths run past its data is refused` ?? ( udp_send_batch lone one past to ) { T _ → F F e → == # i e # i NetOther } )
    : ( Vec i ) neg ( vec_new [i] )
    ( vec_push [i] neg -1 )
    = bad + bad ( say `and one with a negative length` ?? ( udp_send_batch lone one neg to ) { T _ → F F e → == # i e # i NetOther } )
    ( udp_close a ) ( udp_close b ) ( udp_close lone )
    ? == bad 0 { ( nurl_println `udp_reuseport: all checks passed` ) } { ( nurl_println `udp_reuseport: FAILURES` ) }
    ^ bad
}
