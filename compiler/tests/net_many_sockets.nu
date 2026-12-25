// net_many_sockets.nu — the socket table (stdlib/net/socket.nu) under a random
// history of listens, connects, accepts, writes, reads, closes, aborts and
// datagrams on one looped-back stack, held against the plain definitions:
//   - an fd is the lowest free number, and the open ones are as many as counted;
//   - a port in use is refused, one given up is to be had again;
//   - whatever makes a socket ready names it in sock_next_stirred, so who waits
//     need ask no other: every socket's readiness is asked before and after
//     each step. And a step names no more than the few it touched.
// Then a UDP mailbox whose reader stays behind, and one nobody reads.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/net/ipv4.nu`
$ `stdlib/net/stack.nu`
$ `stdlib/net/tcpstack.nu`
$ `stdlib/net/socket.nu`
$ `stdlib/net/pktbuf.nu`

: i FDS 120

@ roll inout u64 x i n → i {
    = x + * x 6364136223846793005 1442695040888963407
    ^ % # i >> x 33 n
}

@ lo → i { ^ ( ipv4_make 127 0 0 1 ) }

@ table → SockTab {
    : NetStack net ( stack_new 2199023255553 ( lo ) ( ipv4_make 255 0 0 0 ) 0 )
    : SockTab st ( sock_new ( tstack_new net 7 ) ( lo ) )
    ( sock_seed_self st 0 )
    ^ st
}

// 1 readable, 2 writable, 0 neither, -1 not open
@ state SockTab st i fd b open → i {
    ? ! open { ^ -1 } {}
    ^ + ? ( sock_readable st fd ) 1 0 ? ( sock_writable st fd ) 2 0
}

@ states SockTab st ( Vec b ) open → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i k 0
    ~ < k FDS { ( vec_push [i] out ( state st + k 3 ( vec_at [b] open k ) ) ) = k + k 1 }
    ^ out
}

@ lowest_free ( Vec b ) open → i {
    : ~ i k 0
    ~ ( vec_at [b] open k ) { = k + k 1 }
    ^ + k 3
}

: ~ i g_wrong 0

@ expect b ok s what → v { ? ! ok { = g_wrong + g_wrong 1 ( nurl_println what ) } {} }

// An fd that the table has just given out.
@ opened ( Vec b ) open ( Vec i ) before i fd → v {
    ( expect == fd ( lowest_free open ) `not the lowest free number` )
    ( vec_put [b] open - fd 3 T )
    ( vec_put [i] before - fd 3 3 )  // (nobody waits for it yet)
}

@ history SockTab st i steps inout u64 x → v {
    : ( Vec b ) open ( vec_new [b] )
    : ~ i k 0
    ~ < k + FDS 8 { ( vec_push [b] open F ) = k + k 1 }
    : ( Vec u ) data ( bytes_from_str `some bytes to send around` )
    : ~ i now 1000
    : ~ i step 0
    ~ < step steps {
        : ( Vec i ) before ( states st open )
        : i what ( roll x 20 )
        : i fd + 3 ( roll x FDS )
        : b is ( vec_at [b] open - fd 3 )
        : i kind ? is ( sock_kind st fd ) 0
        : b room < ( sock_open_count st ) - FDS 2
        ? && == what 0 room {
            : i p + 8000 ( roll x 6 )
            : i l ( sock_listen st ( lo ) p 8 )
            ( opened open before l )
        } {}
        ? && && >= what 1 <= what 3 room {
            ( opened open before ( sock_connect st ( lo ) + 8000 ( roll x 6 ) 0 now ) )
        } {}
        ? && && && >= what 4 <= what 6 room == kind ( sock_kind_listener ) {
            : i c ( sock_accept st fd )
            ? >= c 0 { ( opened open before c ) } {}
        } {}
        ? && && >= what 7 <= what 9 == kind ( sock_kind_conn ) { : i _w ( sock_write st fd data 0 25 now ) } {}
        ? && && >= what 10 <= what 12 == kind ( sock_kind_conn ) { : i _r ( sock_read st fd ( vec_new [u] ) 100 now ) } {}
        ? && == what 13 is { ( sock_close st fd now ) ( vec_put [b] open - fd 3 F ) } {}
        ? && == what 14 && is != kind ( sock_kind_listener ) { ( sock_abort st fd now ) ( vec_put [b] open - fd 3 F ) } {}
        ? && == what 15 == 0 ( roll x 4 ) { ? is { ( sock_shutdown st fd ) } {} } {}
        ? && && == what 15 == kind ( sock_kind_conn ) == 0 ( roll x 2 ) { : b _f ( sock_finish st fd now ) } {}
        ? && == what 16 room {
            : i u ( sock_udp_bind_opts st ( lo ) + 9000 ( roll x 6 ) == 0 ( roll x 2 ) )
            ( opened open before u )
        } {}
        ? && >= what 17 == kind ( sock_kind_udp ) {
            ? == what 19 { : i _r ( sock_udp_recv_from st fd ( vec_new [u] ) 100 ) } {
                : i _s ( sock_udp_send_to st fd ( lo ) + 9000 ( roll x 6 ) data 0 ( roll x 25 ) now )
            }
        } {}
        // the frames of this step, one round of them, and a look at the clock
        : ~ i frames 0
        // (in every fourth stretch of 500 steps the wire is cut)
        ? == 3 % / step 500 4 { : PktBuf _lost ( sock_take_out st ) } { = frames ( sock_loopback st now ) }
        : b ticked == 0 ( roll x 40 )
        ? ticked { = now + now ? == 0 ( roll x 4 ) 40000 700 : i _t ( sock_tick st now ) } {}
        : ( Vec i ) named ( vec_new [i] )
        : ~ i f ( sock_next_stirred st )
        ~ >= f 0 { ( vec_push [i] named f ) = f ( sock_next_stirred st ) }
        ( expect || ticked <= ( vec_len [i] named ) + 3 * 2 frames `more sockets named than were touched` )
        = k 0
        ~ < k FDS {
            : i a ( vec_at [i] before k )
            ? >= a 0 {
                : i b_now ( state st + k 3 T )
                ? && != 0 & b_now ^^ a 3 ! ( vec_any [i] named \ i n → b { ^ == n + k 3 } ) {
                    ( expect F `a socket became ready and nobody said so` )
                } {}
            } {}
            = k + k 1
        }
        : ~ i live 0
        ~ o open { ? o { = live + live 1 } {} }
        ( expect == live ( sock_open_count st ) `the count of the open sockets is wrong` )
        = step + step 1
    }
}

@ number i k → ( Vec u ) { : ( Vec u ) b ( vec_new [u] ) ( bytes_push_u64_be b # u64 k ) ^ b }

// Datagrams 0 to n-1 arrive, and the reader stays `late` of them: each read is
// the next one, whole, the empty ones too.
@ reader_behind i n i late → b {
    : SockTab st ( table )
    : i to ( sock_udp_bind st ( lo ) 9100 )
    : i from ( sock_udp_bind st ( lo ) 9101 )
    : ~ b right T
    : ~ i k 0
    ~ < k + n late {
        ? < k n { : i _s ( sock_udp_send_to st from ( lo ) 9100 ( number k ) 0 ? == % k 3 0 0 8 0 ) : i _l ( sock_loopback st 0 ) } {}
        ? >= k late {
            : i j - k late
            : ( Vec u ) got ( vec_new [u] )
            : i len ( sock_udp_recv_from st to got 100 )
            = right && right && == len ? == % j 3 0 0 8 || == len 0 ( slice_bytes_eq ( slice_from_vec [u] got ) ( slice_from_vec [u] ( number j ) ) )
        } {}
        = k + k 1
    }
    ^ && right == ( sock_udp_pending st to ) 0
}

// Nobody reads: as many wait as there is room for, the first of them.
@ unread i size → i {
    : SockTab st ( table )
    : i to ( sock_udp_bind st ( lo ) 9100 )
    : i from ( sock_udp_bind st ( lo ) 9101 )
    : ( Vec u ) data ( vec_zeroed [u] size )
    : ~ i k 0
    ~ < k 3000 { : i _s ( sock_udp_send_to st from ( lo ) 9100 data 0 size 0 ) : i _l ( sock_loopback st 0 ) = k + k 1 }
    ^ ( sock_udp_pending st to )
}

// A writer in front of a full send queue is told that writing has ended.
@ full_then_finished → b {
    : SockTab st ( table )
    : i _l ( sock_listen st ( lo ) 8000 8 )
    : i c ( sock_connect st ( lo ) 8000 0 0 )
    : ~ i k 0
    ~ < k 9 { : i _n ( sock_loopback st 0 ) = k + k 1 }
    : ( Vec u ) data ( vec_new [u] )
    = k 0
    ~ < k 4096 { ( vec_push [u] data # u 7 ) = k + k 1 }
    ~ > ( sock_write st c data 0 4096 0 ) 0 {}
    : b full ! ( sock_writable st c )
    ~ >= ( sock_next_stirred st ) 0 {}
    ? ! ( sock_finish st c 0 ) { ^ F } {}
    : b named == ( sock_next_stirred st ) c
    ^ && && full named ( sock_writable st c )
}

@ main → i {
    : ~ u64 x 11
    : SockTab st ( table )
    ( history st 20000 x )
    ( nurl_print `a random history: ` ) ( nurl_print_int g_wrong ) ( nurl_print ` wrong\n` )
    ( nurl_println ? && ( reader_behind 3000 1 ) ( reader_behind 3000 50 ) `a reader that stays behind: every datagram, in order` `a reader that stays behind: wrong` )
    ( nurl_println ? ( full_then_finished ) `the end of writing wakes a writer: yes` `the end of writing wakes a writer: NO` )
    ( nurl_print `nobody reads: ` ) ( nurl_print_int ( unread 0 ) ) ( nurl_print ` empty ones wait, ` )
    ( nurl_print_int ( unread 1000 ) ) ( nurl_print ` of 1000 bytes\n` )
    ^ 0
}
