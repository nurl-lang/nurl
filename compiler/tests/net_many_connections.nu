// net/tcpstack.nu with hundreds of connections: a segment is matched to its
// connection by a map and the timers lie in a heap, so what one frame costs does
// not grow with the connections that are idle. Held here against the plain
// definition: after every step the stack's next timeout is the least of its
// connections' own, no matter which were opened, answered, closed, dropped on
// the way or left to retransmit; and every connection reads what its own peer
// wrote.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/net/pktbuf.nu`
$ `stdlib/net/inet.nu`
$ `stdlib/net/ipv4.nu`
$ `stdlib/net/stack.nu`
$ `stdlib/net/tcpseg.nu`
$ `stdlib/net/tcp.nu`
$ `stdlib/net/tcpstack.nu`

: i MOST 400

@ ip_a → i { ^ ( ipv4_make 10 0 0 1 ) }

@ ip_b → i { ^ ( ipv4_make 10 0 0 2 ) }

@ machine i mac i ip i seed → TcpStack {
    ^ ( tstack_new ( stack_new mac ip ( ipv4_make 255 255 255 0 ) ( ipv4_make 10 0 0 254 ) ) seed )
}

// The least of the connections' own timeouts, asked one by one.
@ least TcpStack ts i slots i now → i {
    : ~ i best -1
    : ~ i k 0
    ~ < k slots {
        ? ( tstack_conn_live ts k ( tstack_conn_gen ts k ) ) {
            : i d ( tcb_next_timeout ( tstack_conn_tcb ts k ) now )
            ? && >= d 0 || < best 0 < d best { = best d } {}
        } {}
        = k + k 1
    }
    ^ best
}

// The place in `some` of the connection with the least timeout.
@ first_due TcpStack ts ( Vec i ) some → i {
    : ~ i at 0
    : ~ i best 9223372036854775807
    : ~ i k 0
    ~ < k ( vec_len [i] some ) {
        : i d ( tcb_next_timeout ( tstack_conn_tcb ts ( vec_at [i] some k ) ) 0 )
        ? < d best { = best d = at k } {}
        = k + k 1
    }
    ^ at
}

@ roll inout u64 x i n → i {
    = x + * x 6364136223846793005 1442695040888963407
    ^ % # i >> x 33 n
}

// Give `wire` to `dst`, each frame but one in `lossy` (0: all of them).
@ carry TcpStack dst PktBuf wire i now i lossy inout u64 x PktBuf back → v {
    : i n ( pktbuf_count wire )
    : ~ i k 0
    ~ < k n {
        ? && != lossy 0 == 0 ( roll x lossy ) {} {
            : ( Vec u ) f ( vec_new [u] )
            ( pktbuf_copy_to f wire k )
            : TRx _r ( tstack_rx dst f now back )
        }
        = k + k 1
    }
}

@ settle TcpStack a TcpStack b sink PktBuf from_a sink PktBuf from_b i now i lossy inout u64 x → v {
    : ~ PktBuf to_b from_a
    : ~ PktBuf to_a from_b
    : ~ i k 0
    ~ && < k 40 || > ( pktbuf_count to_b ) 0 > ( pktbuf_count to_a ) 0 {
        : PktBuf next_a ( pktbuf_new )
        : PktBuf next_b ( pktbuf_new )
        ( carry b to_b now lossy x next_a )
        ( carry a to_a now lossy x next_b )
        = to_a next_a
        = to_b next_b
        = k + k 1
    }
}

// What a connection's send buffer takes.
unsafe @ room TcpStack ts i c → i { ^ ( vec_cap [u] . ( __Tcb_ptr ( tstack_conn_tcb ts c ) ) sndbuf ) }

@ text i k → ( Vec u ) {
    : String t ( string_from `connection ` )
    ( string_push_int t k )
    ^ ( slice_to_vec [u] ( string_bytes t ) )
}

@ main → i {
    : ~ u64 x 7
    : TcpStack a ( machine 2199023255553 ( ip_a ) 1000 )
    : TcpStack b ( machine 2199023255554 ( ip_b ) 500000 )
    : i lst ( tstack_listen b ( ip_b ) 80 1000 )
    : ~ i now 1000
    : ~ i steps 0
    : ~ i wrong 0
    : ( Vec i ) mine ( vec_new [i] )  // a's connections, -1 once let go of
    ~ < steps 3000 {
        : PktBuf wa ( pktbuf_new )
        : PktBuf wb ( pktbuf_new )
        : i what ( roll x 10 )
        ? && < what 4 < ( vec_len [i] mine ) MOST {
            ( vec_push [i] mine ( tstack_connect a ( ip_b ) 80 0 now wa ) )
        } {}
        ? && >= what 4 > ( vec_len [i] mine ) 0 {
            : i at ( roll x ( vec_len [i] mine ) )
            : i c ( vec_at [i] mine at )
            ? >= c 0 {
                ? < what 7 { : i _w ( tstack_write a c ( text at ) 0 3 now wa ) } {
                    ? == what 7 { ( tstack_close a c now wa ) ( vec_put [i] mine at -1 ) } {}
                    ? && == what 8 == 0 ( roll x 4 ) { ( tstack_abort a c now wa ) ( vec_put [i] mine at -1 ) } {}
                }
            } {}
        } {}
        ( settle a b wa wb now 9 x )
        ? != ( tstack_next_timeout a now ) ( least a MOST now ) { = wrong + wrong 1 } {}
        ? != ( tstack_next_timeout b now ) ( least b MOST now ) { = wrong + wrong 1 } {}
        = now + now ? == 0 ( roll x 50 ) 1500 ( roll x 40 )
        : PktBuf ta ( pktbuf_new )
        : PktBuf tb ( pktbuf_new )
        : i _x ( tstack_tick a now ta )
        : i _y ( tstack_tick b now tb )
        ( settle a b ta tb now 9 x )
        ? != ( tstack_next_timeout a now ) ( least a MOST now ) { = wrong + wrong 1 } {}
        ~ >= ( tstack_accept b lst ) 0 {}
        = steps + steps 1
    }
    ( nurl_print `next timeouts: ` ) ( nurl_print_int wrong ) ( nurl_print ` wrong\n` )

    // connections that begin at any time and end in any order
    : TcpStack e ( machine 2199023255557 ( ip_a ) 3000 )
    : ( Vec i ) some ( vec_new [i] )
    : ~ i late 0
    = steps 0
    ~ < steps 2000 {
        ? || < ( vec_len [i] some ) 8 && < ( vec_len [i] some ) 60 == 0 ( roll x 2 ) {
            ( vec_push [i] some ( tstack_connect e ( ip_b ) 80 0 ( roll x 100000 ) ( pktbuf_new ) ) )
        } {
            // (any of them, or the one that is due first)
            : i which ? == 0 ( roll x 2 ) ( roll x ( vec_len [i] some ) ) ( first_due e some )
            ?? ( vec_remove [i] some which ) {
                T c → ( tstack_abort e c 0 ( pktbuf_new ) )
                F _ → {}
            }
        }
        ? != ( tstack_next_timeout e 0 ) ( least e 60 0 ) { = late + late 1 } {}
        = steps + steps 1
    }
    ( nurl_print `any order: ` ) ( nurl_print_int late ) ( nurl_print ` wrong\n` )

    // two fresh machines, nothing lost: each connection's own bytes
    : TcpStack c ( machine 2199023255555 ( ip_a ) 9000 )
    : TcpStack d ( machine 2199023255556 ( ip_b ) 8000 )
    : i l2 ( tstack_listen d ( ip_b ) 80 1000 )
    : ( Vec i ) near ( vec_new [i] )
    : ~ i k 0
    ~ < k 300 {
        : PktBuf w ( pktbuf_new )
        ( vec_push [i] near ( tstack_connect c ( ip_b ) 80 0 now w ) )
        ( settle c d w ( pktbuf_new ) now 0 x )
        // (the first SYN waited for ARP: its timer sends it)
        ? == k 0 {
            = now + now 2000
            : PktBuf t ( pktbuf_new )
            : i _t ( tstack_tick c now t )
            ( settle c d t ( pktbuf_new ) now 0 x )
        } {}
        = k + k 1
    }
    = k 0
    ~ < k 300 {
        : PktBuf w ( pktbuf_new )
        : ( Vec u ) t ( text k )
        : i _w ( tstack_write c ( vec_at [i] near k ) t 0 ( vec_len [u] t ) now w )
        ( settle c d w ( pktbuf_new ) now 0 x )
        = k + k 1
    }
    : ~ i right 0
    = k 0
    ~ < k 300 {
        : i far ( tstack_accept d l2 )
        : ( Vec u ) got ( vec_new [u] )
        : PktBuf w ( pktbuf_new )
        : i _r ( tstack_read d far got 100 now w )
        ? && == ( tstack_conn_peer_port d far ) ( tstack_conn_local_port c ( vec_at [i] near k ) )
        ( slice_bytes_eq ( slice_from_vec [u] got ) ( slice_from_vec [u] ( text k ) ) ) { = right + right 1 } {}
        = k + k 1
    }
    ( nurl_print `connections that read their own: ` ) ( nurl_println_int right )

    // a four-tuple has one connection
    : i port ( tstack_conn_local_port c ( vec_at [i] near 5 ) )
    ( nurl_println ? < ( tstack_connect c ( ip_b ) 80 port now ( pktbuf_new ) ) 0 `the same four-tuple: refused` `the same four-tuple: taken twice` )
    ( nurl_println ? >= ( tstack_connect c ( ip_b ) 81 port now ( pktbuf_new ) ) 0 `another port there: taken` `another port there: refused` )

    // … and is free again once that one is gone, at both ends
    : PktBuf bye ( pktbuf_new )
    ( tstack_abort c ( vec_at [i] near 5 ) now bye )
    ( settle c d bye ( pktbuf_new ) now 0 x )
    : PktBuf again ( pktbuf_new )
    : i twice ( tstack_connect c ( ip_b ) 80 port now again )
    ( settle c d again ( pktbuf_new ) now 0 x )
    : PktBuf more ( pktbuf_new )
    : ( Vec u ) t ( text 5 )
    : i _w ( tstack_write c twice t 0 ( vec_len [u] t ) now more )
    ( settle c d more ( pktbuf_new ) now 0 x )
    : ( Vec u ) got ( vec_new [u] )
    : i _r ( tstack_read d ( tstack_accept d l2 ) got 100 now ( pktbuf_new ) )
    ( nurl_println ? == ( vec_len [u] got ) ( vec_len [u] t ) `after a reset: taken again` `after a reset: not to be had` )

    // A connection that sent much and has nothing under way holds little.
    : i busy ( vec_at [i] near 7 )
    : ( Vec u ) much ( vec_zeroed [u] 60000 )
    : PktBuf wm ( pktbuf_new )
    : i _m ( tstack_write c busy much 0 60000 now wm )
    : b was > ( room c busy ) 50000
    ( settle c d wm ( pktbuf_new ) now 0 x )
    ( nurl_println ? && was < ( room c busy ) 5000 `after 60000 bytes: the room is given back` `after 60000 bytes: it keeps the room` )

    // One that ends before it is accepted leaves the line, and its slot, taken
    // again by a connection to another door, is not offered in its place.
    : i l3 ( tstack_listen d ( ip_b ) 82 2 )
    : i l4 ( tstack_listen d ( ip_b ) 83 2 )
    : PktBuf w1 ( pktbuf_new )
    : i gone ( tstack_connect c ( ip_b ) 82 0 now w1 )
    ( settle c d w1 ( pktbuf_new ) now 0 x )
    : PktBuf w2 ( pktbuf_new )
    ( tstack_abort c gone now w2 )
    ( settle c d w2 ( pktbuf_new ) now 0 x )
    : PktBuf w3 ( pktbuf_new )
    : i other ( tstack_connect c ( ip_b ) 83 0 now w3 )
    ( settle c d w3 ( pktbuf_new ) now 0 x )
    ( nurl_println ? < ( tstack_accept d l3 ) 0 `reset before it was accepted: gone` `reset before it was accepted: somebody else's` )
    : i door ( tstack_accept d l4 )
    ( nurl_println ? && >= door 0 == ( tstack_conn_peer_port d door ) ( tstack_conn_local_port c other ) `the other door: its own` `the other door: lost` )
    // … nor does it take a place from those that wait.
    = k 0
    ~ < k 5 {
        : PktBuf w ( pktbuf_new )
        : i it ( tstack_connect c ( ip_b ) 82 0 now w )
        ( settle c d w ( pktbuf_new ) now 0 x )
        ? < k 4 {
            : PktBuf w4 ( pktbuf_new )
            ( tstack_abort c it now w4 )
            ( settle c d w4 ( pktbuf_new ) now 0 x )
        } {}
        = k + k 1
    }
    ( nurl_println ? >= ( tstack_accept d l3 ) 0 `after four that gave up: the fifth is let in` `after four that gave up: no room` )
    ^ 0
}
