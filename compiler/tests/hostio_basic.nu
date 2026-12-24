// hostio_basic.nu — stdlib/std/hostio.nu (runtime §21b) over the loopback:
// a batch of datagrams and its answers, a connection, a file, signals, and
// that a number naming nothing open, or a wrong length, is an error and
// never memory or a descriptor of somebody else. The clients are std/udp.nu
// and std/net.nu.
// requires: live

$ `stdlib/std/hostio.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

@ say s what i x → v {
    ( nurl_print what )
    ( nurl_print `=` )
    ( nurl_println_int x )
}

@ yes s what b x → v {
    ( nurl_print what )
    ( nurl_println ? x `: yes` `: NO` )
}

@ bytes i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v 0 ) = k + k 1 }
    ^ v
}

@ bytes_of s text → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ( Slice u ) t ( slice_of_str text )
    : ~ i k 0
    ~ < k ( slice_len [u] t ) { ( vec_push [u] v # u ( slice_byte t k ) ) = k + k 1 }
    ^ v
}

@ numbers i n i x → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v x ) = k + k 1 }
    ^ v
}

@ number ( Vec i ) v i k → i { ^ ?? ( vec_get [i] v k ) { T x → x F → -1 } }

@ byte ( Vec u ) v i k → i { ^ ?? ( vec_get [u] v k ) { T x → # i x F → -1 } }

// Wait until `id` has something: 1 to read, 2 to write. A poll may come back
// with nothing when a signal comes, so it is asked again.
@ wait i id i what → i {
    : ( Vec i ) ids ( numbers 1 id )
    : ( Vec i ) events ( numbers 1 what )
    : ~ i left 100
    ~ > left 0 {
        : b _w ( vec_set [i] events 0 what )
        ? > ( host_poll ids events 1 5000 ) 0 { ^ ( number events 0 ) } {}
        = left - left 1
    }
    ^ 0
}

// `n` bytes over `buf` from `off` on, or those there are before the end. A
// read may give a part of what there is, and a write take one.
@ take i id ( Vec u ) buf i off i n → i {
    : ~ i got 0
    : ~ b more T
    ~ & more < got n {
        : i r ( host_read id buf + off got - n got )
        ? == r HOST_AGAIN { : i _w ( wait id 1 ) } {}
        = more | > r 0 == r HOST_AGAIN
        ? > r 0 { = got + got r } {}
    }
    ^ got
}

@ give i id ( Vec u ) buf i off i n → i {
    : ~ i gone 0
    : ~ b more T
    ~ & more < gone n {
        : i r ( host_write id buf + off gone - n gone )
        = more > r 0
        ? more { = gone + gone r } {}
    }
    ^ gone
}

// The first `n` bytes a TCP client is sent.
@ client_takes TcpConn c i n → ( Vec u ) {
    : ( Vec u ) all ( vec_new [u] )
    : ~ b more T
    ~ & more < ( vec_len [u] all ) n {
        = more F
        ?? ( tcp_read_chunk c 100 ) {
            T b → { ~ x b { ( vec_push [u] all x ) = more T } }
            F _ → {}
        }
    }
    ^ all
}

@ client → UdpSocket {
    : UdpSocket c ?? ( udp_bind `127.0.0.1` 0 ) { T x → x F _ → ( udp_socket_none ) }
    ( udp_set_timeout c 300 )
    ^ c
}

// What was sent over the loopback before is there when this returns. macOS
// and FreeBSD hand a datagram over after the call that sent it has returned,
// but they keep the order, and this one is the last.
@ all_arrived UdpSocket w → v {
    : ~ i left 100
    ~ > left 0 {
        : !i NetErr s ( udp_send_str_to w `last` `127.0.0.1` ( udp_local_port w ) )
        = left ?? ( udp_recv_from w 10 ) { T _p → 0 F _ → - left 1 }
    }
}

// What client `c` is sent, if anything comes in time.
@ gets s who UdpSocket c → v {
    ( nurl_print who )
    ?? ( udp_recv_from c 100 ) {
        T p → {
            : String t ( string_new )
            ~ x . p data { ( string_push_char t # i x ) }
            ( nurl_print ` gets ` )
            ( nurl_println ( string_data t ) )
        }
        F _ → { ( nurl_println ` gets nothing` ) }
    }
}

@ datagrams → v {
    ( nurl_println `-- datagrams` )
    : i sk ( host_udp_open `127.0.0.1` 0 F )
    ( yes `opened` > sk 0 )
    : i port ( host_port sk )
    ( yes `a port` > port 0 )
    : i again ( host_udp_open `127.0.0.1` port F )
    ( nurl_println ( host_open_error again ) )
    : i no ( host_udp_open `localhost` port F )
    ( yes `a name is no address` < no 0 )
    : ( Vec u ) buf ( bytes 200 )
    : ( Vec i ) lens ( numbers 3 0 )
    : ( Vec u ) peers ( bytes 72 )
    ( say `nothing there` ( host_udp_recv sk buf 50 lens peers ) )
    : UdpSocket a ( client )
    : UdpSocket c ( client )
    : UdpSocket d ( client )
    : !i NetErr s1 ( udp_send_str_to a `one` `127.0.0.1` port )
    : !i NetErr s2 ( udp_send_str_to c `two two` `127.0.0.1` port )
    : !i NetErr s3 ( udp_send_str_to d `` `127.0.0.1` port )
    : !i NetErr s4 ( udp_send_str_to a `four` `127.0.0.1` port )
    ( all_arrived ( client ) )
    ( say `ready` ( wait sk 1 ) )
    // three places, so the fourth waits
    ( say `batch` ( host_udp_recv sk buf 50 lens peers ) )
    ( say `length 0` ( number lens 0 ) )
    ( say `length 1` ( number lens 1 ) )
    ( say `length 2` ( number lens 2 ) )
    ( say `first byte of 1` ( byte buf 50 ) )
    ( say `family` ( udp_addr_family peers ) )
    ( yes `the sender's port` == ( udp_addr_port peers ) ( udp_local_port a ) )
    // answers: to the first and the third, none to the second
    : ( Vec u ) out ( bytes_of `ONEempty` )
    : b _a ( vec_set [i] lens 0 3 )
    : b _b ( vec_set [i] lens 1 0 )
    : b _c ( vec_set [i] lens 2 5 )
    ( say `answered` ( host_udp_reply sk out lens ) )
    ( say `a batch is answered once` ( host_udp_reply sk out lens ) )
    ( gets `the first` a )
    ( gets `the second` c )
    ( gets `the third` d )
    ( say `the fourth` ( host_udp_recv sk buf 50 lens peers ) )
    // lengths past what `out` holds: nothing is sent
    : b _d ( vec_set [i] lens 0 9 )
    ( say `too long an answer` ( host_udp_reply sk out lens ) )
    : b _e ( vec_set [i] lens 0 -1 )
    ( say `an answer of -1 bytes` ( host_udp_reply sk out lens ) )
    ( gets `its client` a )
    : b _f ( vec_set [i] lens 0 3 )
    ( say `the batch is still there` ( host_udp_reply sk out lens ) )
    ( gets `its client` a )
    ( say `a slot of 0` ( host_udp_recv sk buf 0 lens peers ) )
    ( say `a slot larger than the buffer` ( host_udp_recv sk buf 201 lens peers ) )
    ( say `close` ( host_close sk ) )
    ( say `close again` ( host_close sk ) )
    ( say `recv when closed` ( host_udp_recv sk buf 50 lens peers ) )
}

@ connection → v {
    ( nurl_println `-- a connection` )
    : i l ( host_tcp_open `127.0.0.1` 0 F )
    ( yes `listens` > l 0 )
    : ( Vec u ) peer ( bytes 24 )
    ( say `nobody there` ( host_accept l peer ) )
    : ( Vec u ) small ( bytes 23 )
    ( say `no room for the peer` ( host_accept l small ) )
    : !TcpConn NetErr cr ( tcp_connect `127.0.0.1` ( host_port l ) )
    ?? cr {
        T c → {
            ( say `ready` ( wait l 1 ) )
            : i id ( host_accept l peer )
            ( yes `accepted` > id 0 )
            ( say `family` ( udp_addr_family peer ) )
            : ( Vec u ) buf ( bytes_of `0123456789` )
            ( say `nothing sent` ( host_read id buf 0 10 ) )
            ( say `written` ( give id buf 2 5 ) )
            ( say `written past the end` ( host_write id buf 8 5 ) )
            ( say `written from below 0` ( host_write id buf -1 3 ) )
            ( say `read past the end` ( host_read id buf 8 5 ) )
            ( say `a huge length` ( host_read id buf 8 0x7FFFFFFFFFFFFFFF ) )
            : ( Vec u ) came ( client_takes c 5 )
            ( say `the client got` ( vec_len [u] came ) )
            ( say `from` ( byte came 0 ) )
            : !v NetErr w ( tcp_write_str c `abc` )
            ( say `ready` ( wait id 1 ) )
            ( say `read` ( take id buf 4 3 ) )
            ( say `where` ( byte buf 4 ) )
            ( say `beside it` ( byte buf 7 ) )
            ( say `a datagram call on it` ( host_udp_reply id buf ( numbers 1 1 ) ) )
            ( tcp_close_conn c )
            ( say `ready` ( wait id 1 ) )
            ( say `the end` ( host_read id buf 0 10 ) )
            ( say `close` ( host_close id ) )
            : i old id
            ( say `read when closed` ( host_read old buf 0 10 ) )
        }
        F e → { ( nurl_println `no client` ) }
    }
    ( say `close` ( host_close l ) )
}

@ files → v {
    ( nurl_println `-- a file` )
    : s path `hostio_basic.tmp`
    ?? ( write_file path `some words` ) { T _w → {} F e → { ( nurl_println `not written` ) } }
    : i f ( host_file_open path )
    ( yes `opened` > f 0 )
    : ( Vec u ) buf ( bytes 6 )
    ( say `read` ( take f buf 0 6 ) )
    ( say `read` ( take f buf 0 6 ) )
    ( say `the end` ( host_read f buf 0 6 ) )
    ( say `not to be written` ( host_write f buf 0 6 ) )
    ( say `close` ( host_close f ) )
    ( yes `a directory is no file` < ( host_file_open `.` ) 0 )
    ( yes `nor is what is not there` < ( host_file_open `hostio_basic.none` ) 0 )
    ?? ( file_delete path ) { T _r → {} F e → {} }
}

@ numbers_of_nothing → v {
    ( nurl_println `-- numbers of nothing` )
    : ( Vec u ) buf ( bytes 10 )
    : ( Vec i ) bad ( vec_new [i] )
    ( vec_push [i] bad 0 )
    ( vec_push [i] bad 1 )
    ( vec_push [i] bad 2 )
    ( vec_push [i] bad -1 )
    ( vec_push [i] bad 0x7FFFFFFFFFFFFFFF )
    ( vec_push [i] bad 0x100001 )
    : ~ i k 0
    ~ < k ( vec_len [i] bad ) {
        : i id ( number bad k )
        : i sum + + ( host_read id buf 0 10 ) ( host_write id buf 0 10 ) + ( host_close id ) ( host_port id )
        ( say `error` sum )
        = k + k 1
    }
    : ( Vec i ) events ( numbers 6 1 )
    ( say `poll of more than there are` ( host_poll bad events 7 0 ) )
    ( say `poll of none` ( host_poll bad events 0 0 ) )
    ( say `poll of empty Vecs` ( host_poll ( vec_new [i] ) ( vec_new [i] ) 0 10 ) )
}

@ others → v {
    ( nurl_println `-- signals, users, random` )
    ( say `no signal is caught yet` ( host_signal ) )
    ( say `catch` ( host_catch_signals ) )
    ( say `none came` ( host_signal ) )
    ( yes `no such user` != ( host_run_as `no-such-user-here` ) 0 )
    : i a ( host_random )
    : i b1 ( host_random )
    ( yes `random` & & >= a 0 >= b1 0 != a b1 )
}

@ main → i {
    ( datagrams )
    ( connection )
    ( files )
    ( numbers_of_nothing )
    ( others )
    ^ 0
}
