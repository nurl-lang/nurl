// stdlib/std/quic_server.nu — the QUIC listener: one UDP socket, one
// loop, a table of connections keyed by connection ID, and an event
// callback for the application protocol on top (HTTP/3 in
// `ext/http3_server.nu`).
//
//   ( quic_server_new sock creds alpn_prefs tp on_event ) → QuicServer
//   ( quic_server_free s )                                → v   early release (optional: the last owner
//                                                               of a QuicServer releases it)
//   ( quic_server_run s )                                 → v   the loop; returns when `quic_server_stop`
//                                                               (at once if it already runs, or was stopped)
//   ( quic_server_stop s )                                → v   from another fiber / thread
//   ( quic_server_accepted s )                            → i   connections accepted so far, from anywhere
//
// `on_event conn event` is called on the loop with the connection
// (BORROWED: an application that keeps it keeps a `QuicConn_share`) and:
// 1 = new connection (handshake confirmed, ALPN known) · 2 = streams
// readable (`quic_conn_take_readable`) · 3 = connection gone (the
// listener lets go of it right after the callback returns) · 4 = a turn
// for the application's own work: after every datagram or timer of the
// connection, and when another fiber posted for it (`quic_server_post`). What the callback
// writes to the connection's streams is sent when it returns.
//
//   ( quic_server_post s key )            → v   from any fiber or thread: wake the
//                                               loop to run event 4 for that connection
//   ( quic_server_conn_key c )            → i   the key a connection is posted by
//   ( quic_server_post_all s )            → v   …for every connection (a graceful stop)
//   ( quic_server_post_all_done s )       → b   the loop has run those turns
//
// When the loop stops (quic_server_stop), every connection still open
// gets event 3 too.
//
// A QuicServer is a handle: every copy (the thread running the loop,
// the one that stops it) is the same listener, and the last owner
// releases the connections, the routing table and the event closure.
// The socket stays the caller's.
//
// The loop is one fiber (or thread) per socket: park on the socket
// with the earliest connection deadline as the timeout, drain every
// datagram that is ready, run timers, send what became ready, reap
// closed connections. Datagrams that name no connection open one when
// they are a well-formed, 1200-byte Initial for version 1; an unknown
// version gets a Version Negotiation packet; everything else is
// dropped.

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/quic_packet.nu`
$ `stdlib/std/quic_tp.nu`
$ `stdlib/std/quic_conn.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/waker.nu`

// The routing table maps the first 8 bytes of every connection ID a
// connection answers to onto the connection (one owner per entry).
: QuicServerImpl {
    UdpSocket sock
    QuicCreds creds
    ( Vec u ) alpn_prefs
    QuicTp tp
    ( @ v QuicConn i ) on_event
    ( HashMap i QuicConn ) by_cid
    ( Vec QuicConn ) conns
    Atomic running  // 0 not yet run · 1 the loop runs · 2 stopped
    Atomic accepted
    i rejected
    // work other fibers hand the loop (quic_server_post): the keys of the
    // connections it is for, under `pm`, and the Waker the loop waits on
    // beside its socket
    Waker w
    Mutex pm
    ( Vec i ) posted
    ( HashMap i i ) pset  // the keys in `posted`, each listed once
    i all_asked  // quic_server_post_all calls so far: every connection gets a turn
    i all_taken  // …the last of them the loop has taken up
    i all_done  // …the last of them whose turns it has run
}

// A QuicServer is a handle on its state in an rcbox (stdlib/core/rcbox.nu).
: QuicServer { ( Shared QuicServerImpl ) ctl }

// Its copies are made to be used by several threads at once — the one
// running the loop, another stopping it or reading its count. That is an
// assertion, not a proof (stdlib/core/marker.nu). What backs it: the
// loop's state (the socket, the connections, their table, the event
// closure) is reached by the loop alone, and one loop runs at a time
// (quic_server_run takes `running` from 0 to 1, or returns); what other
// threads touch is Atomic.
% Sync QuicServer {}

@ QuicServer_share QuicServer h → QuicServer { ^ @ QuicServer { ( shared_clone [QuicServerImpl] . h ctl ) } }

@ QuicServer_drop sink QuicServer h → v {}

@ __QuicServer_ptr QuicServer h → *QuicServerImpl { ^ ( shared_ptr [QuicServerImpl] . h ctl ) }

// `creds` and `tp` are shared with every connection, and the socket with
// its caller (a share: the caller's stays its own); `on_event` is the
// server's own copy.
@ quic_server_new UdpSocket sock QuicCreds creds ( Vec u ) alpn_prefs QuicTp tp ( @ v QuicConn i ) on_event → QuicServer {
    : ( Shared QuicServerImpl ) s__box ( shared_zero [QuicServerImpl] )
    : *QuicServerImpl s ( shared_ptr [QuicServerImpl] s__box )
    = . s sock ( UdpSocket_share sock )
    = . s creds ( QuicCreds_share creds )
    = . s alpn_prefs ( bytes_slice alpn_prefs 0 ( vec_len [u] alpn_prefs ) )
    = . s tp ( QuicTp_share tp )
    = . s on_event on_event
    = . s by_cid ( map_new [i QuicConn] )
    = . s conns ( vec_new [QuicConn] )
    = . s running ( atomic_new 0 )
    = . s accepted ( atomic_new 0 )
    = . s rejected 0
    = . s w ( waker_new )
    = . s pm ( mutex_new )
    = . s posted ( vec_new [i] )
    = . s pset ( map_new [i i] )
    = . s all_asked 0
    = . s all_taken 0
    = . s all_done 0
    ^ @ QuicServer { s__box }
}

// Let go of `s` now rather than at the end of its owner's scope.
@ quic_server_free sink QuicServer s → v {}

@ quic_server_stop QuicServer s__h → v {
    : *QuicServerImpl s ( __QuicServer_ptr s__h )
    ( atomic_store . s running 2 )
    // (the loop sees it now, not at its next deadline)
    ( waker_wake . s w )
}

// The key the listener knows connection `c` by: what quic_server_post
// names it with.
@ quic_server_conn_key QuicConn c → i { ^ ( __qs_key ( quic_conn_cids c ) 0 ) }

// Hand the loop work for the connection with `key`, from any fiber or
// thread: the loop wakes, calls `on_event conn 4` on the loop, then sends
// what that queued. A key whose connection is gone is skipped.
@ quic_server_post QuicServer s__h i key → v {
    : *QuicServerImpl s ( __QuicServer_ptr s__h )
    : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    ( mutex_lock . s pm )
    // (each connection listed once per turn, however often it is posted)
    ? ! ( map_contains [i i] . s pset key hf ef ) {
        : ?i _o ( map_set [i i] . s pset key 1 hf ef )
        ( vec_push [i] . s posted key )
    } {}
    ( mutex_unlock . s pm )
    ( waker_wake . s w )
}

// quic_server_post for every connection the listener has: what a
// server-wide change (a graceful stop) needs each of them to act on.
@ quic_server_post_all QuicServer s__h → v {
    : *QuicServerImpl s ( __QuicServer_ptr s__h )
    ( mutex_lock . s pm )
    = . s all_asked + . s all_asked 1
    ( mutex_unlock . s pm )
    ( waker_wake . s w )
}

// Has the loop run every connection's turn for the latest
// quic_server_post_all — a pass that began after it, and ended? (F
// before any.)
@ quic_server_post_all_done QuicServer s__h → b {
    : *QuicServerImpl s ( __QuicServer_ptr s__h )
    ( mutex_lock . s pm )
    : b done & > . s all_asked 0 >= . s all_done . s all_asked
    ( mutex_unlock . s pm )
    ^ done
}

// The posted keys, each connection once, for the loop (a post after
// this is for the next turn). T in `all`: every connection was posted.
@ __qs_take_posted inout QuicServerImpl s → ( Vec i ) {
    ( mutex_lock . s pm )
    : ( Vec i ) ks ( mem_replace [( Vec i )] . s posted ( vec_new [i] ) )
    ? > ( vec_len [i] ks ) 0 { = . s pset ( map_new [i i] ) } {}
    ( mutex_unlock . s pm )
    ^ ks
}

// The post_all request a pass now takes up (0: none new).
@ __qs_take_post_all inout QuicServerImpl s → i {
    ( mutex_lock . s pm )
    : i gen ? > . s all_asked . s all_taken . s all_asked 0
    ? > gen 0 { = . s all_taken gen } {}
    ( mutex_unlock . s pm )
    ^ gen
}

@ __qs_turn inout QuicServerImpl s QuicConn c → v {
    ? < ( quic_conn_state c ) 4 {
        : ( @ v QuicConn i ) ev . s on_event
        ( ev c 4 )
        ( __qs_pump s c ( __qs_now ) )
    } {}
}

@ __qs_run_posted inout QuicServerImpl s → v {
    : i gen ( __qs_take_post_all s )
    ? > gen 0 {
        : ( Vec i ) _ks ( __qs_take_posted s )
        : ~ i a 0
        ~ < a ( vec_len [QuicConn] . s conns ) {
            ?? ( vec_get [QuicConn] . s conns a ) { T c → { ( __qs_turn s c ) } F → {} }
            = a + a 1
        }
        ( mutex_lock . s pm )
        = . s all_done gen
        ( mutex_unlock . s pm )
        ^
    } {}
    : ( Vec i ) ks ( __qs_take_posted s )
    : i n ( vec_len [i] ks )
    : ~ i k 0
    ~ < k n {
        : QuicConn c ( __qs_map_get . s by_cid ( vec_at [i] ks k ) )
        ? != 0 # i . c ctl { ( __qs_turn s c ) } {}
        = k + k 1
    }
}

@ quic_server_accepted QuicServer s__h → i {
    : *QuicServerImpl s ( __QuicServer_ptr s__h )
    ^ ( atomic_load . s accepted )
}

// The first 8 bytes of a connection id as the map key.
@ __qs_key ( Vec u ) cid i off → i {
    : ~ i k 0
    : ~ i v 0
    ~ < k 8 {
        : i b ?? ( vec_get [u] cid + off k ) { T x → # i x F → 0 }
        = v | << v 8 b
        = k + k 1
    }
    ^ v
}

// The connection `key` routes to, one more owner of it; null for none.
@ __qs_map_get ( HashMap i QuicConn ) m i key → QuicConn {
    : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    ^ ?? ( map_get [i QuicConn] m key hf ef ) { T c → ( QuicConn_share c ) F → @ QuicConn { ( shared_null [QuicConnImpl] ) } }
}

@ __qs_map_has ( HashMap i QuicConn ) m i key → b {
    : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    ^ ( map_contains [i QuicConn] m key hf ef )
}

@ __qs_map_set ( HashMap i QuicConn ) m i key QuicConn c → v {
    : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    : ?QuicConn _old ( map_set [i QuicConn] m key ( QuicConn_share c ) hf ef )
    ?? _old { T _ → {} F _ → {} }
}

@ __qs_map_del ( HashMap i QuicConn ) m i key → v {
    : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    : ?QuicConn _old ( map_remove [i QuicConn] m key hf ef )
    ?? _old { T _ → {} F _ → {} }
}

@ __qs_now → i { ^ / ( monotonic_ns ) 1000000 }

// Register every id the connection answers to (issued ids may grow),
// and forget the ones the peer retired: a stale entry would keep a
// finished connection alive. Only the id table changes (the server's
// `by_cid`), so a connection read out of the server's list stays valid.
@ __qs_register ( HashMap i QuicConn ) by_cid QuicConn c → v {
    : ( Vec u ) cids ( quic_conn_cids c )
    : ~ i off 0
    ~ < + off 8 + ( vec_len [u] cids ) 1 {
        : i key ( __qs_key cids off )
        ? ! ( __qs_map_has by_cid key ) { ( __qs_map_set by_cid key c ) } {}
        = off + off 8
    }
    : ( Vec u ) gone ( quic_conn_retired_cids c )
    ? > ( vec_len [u] gone ) 0 {
        = off 0
        ~ < + off 8 + ( vec_len [u] gone ) 1 {
            ( __qs_map_del by_cid ( __qs_key gone off ) )
            = off + off 8
        }
        ( quic_conn_clear_retired_cids c )
    } {}
}

@ __qs_unregister ( HashMap i QuicConn ) by_cid QuicConn c → v {
    : ( Vec u ) cids ( quic_conn_cids c )
    : ~ i off 0
    ~ < + off 8 + ( vec_len [u] cids ) 1 {
        ( __qs_map_del by_cid ( __qs_key cids off ) )
        = off + off 8
    }
}

@ __qs_pump inout QuicServerImpl s QuicConn c i now → v {
    : ~ i guard 0
    ~ < guard 64 {
        : ( Vec u ) d ( quic_conn_send c now )
        ? == ( vec_len [u] d ) 0 { = guard 64 } {
            : !i NetErr w ( udp_send_addr . s sock d ( quic_conn_peer c ) )
            ?? w { T _ → {} F _ → {} }
            = guard + guard 1
        }
    }
    // issued connection ids may have grown
    ( __qs_register . s by_cid c )
}

@ __qs_dispatch inout QuicServerImpl s ( Vec u ) dgram ( Vec u ) from i now → v {
    : i n ( vec_len [u] dgram )
    ? < n 1 { ^ } {}
    : QuicHdr h ( quic_hdr_parse dgram 0 ( quic_conn_scid_len ) )
    ? < . h ptype 0 { ^ } {}
    : ( Vec u ) dcid ( quic_hdr_dcid h dgram )
    : ~ QuicConn c @ QuicConn { ( shared_null [QuicConnImpl] ) }
    ? >= ( vec_len [u] dcid ) 8 { = c ( __qs_map_get . s by_cid ( __qs_key dcid 0 ) ) } {}
    ? == 0 # i . c ctl {
        ? & != . h ptype 4 != . h version 1 {
            // Version Negotiation (§6): the client's ids swapped, our versions
            ? != . h ptype 5 {
                : ( Vec u ) scid ( quic_hdr_scid h dgram )
                : ( Vec i ) vers ( vec_new [i] )
                ( vec_push [i] vers 1 )
                : ( Vec u ) vn ( quic_vn_build scid dcid vers )
                : !i NetErr w ( udp_send_addr . s sock vn from )
                ?? w { T _ → {} F _ → {} }
            } {}
        } {
            // A new connection: a client Initial of at least 1200 bytes (§14.1)
            ? & & == . h ptype 0 >= n 1200 >= ( vec_len [u] dcid ) 8 {
                : ( Vec u ) scid ( __qs_new_scid s )
                = c ( quic_conn_new_server scid dcid from . s creds . s alpn_prefs . s tp now )
                ( vec_push [QuicConn] . s conns ( QuicConn_share c ) )
                ( __qs_map_set . s by_cid ( __qs_key dcid 0 ) c )
                ( __qs_register . s by_cid c )
                : i _n ( atomic_add . s accepted 1 )
            } { = . s rejected + . s rejected 1 }
        }
    } {}
    ? == 0 # i . c ctl { ^ } {}
    : i before ( quic_conn_state c )
    ( quic_conn_recv c dgram from now )
    ( __qs_after c s now before )
}

@ __qs_new_scid inout QuicServerImpl s → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] 8 )
    : b _ok ( vec_resize_zeroed [u] v 8 )
    ~ T {
        : i r ( nurl_rand_fill # *u ( vec_data [u] v ) 8 )
        ? == r 0 { ( nurl_panic `quic: CSPRNG (nurl_rand_fill) failed` ) } {}
        ? ! ( __qs_map_has . s by_cid ( __qs_key v 0 ) ) { ^ v } {}
    }
    ^ v
}

// After input or a timer: events to the application, then output.
@ __qs_after QuicConn c inout QuicServerImpl s i now i before → v {
    : i st ( quic_conn_state c )
    : ( @ v QuicConn i ) ev . s on_event
    ? & == before 0 == st 1 { ( ev c 1 ) } {}
    ? < st 2 {
        : ( Vec i ) r ( quic_conn_take_readable c )
        ? > ( vec_len [i] r ) 0 {
            // hand the ids back so the application sees them in its own call
            ( _qc_requeue_readable c r )
            ( ev c 2 )
        } {}
        // and a turn for the application's own work: what the peer's
        // ACKs and credit just let through (event 4, as a post would)
        ( ev c 4 )
    } {}
    ( __qs_pump s c now )
}

// Closed connections leave the table (from the end, so the indexes still
// to visit stay put); a turn without one rebuilds nothing.
@ __qs_reap inout QuicServerImpl s → v {
    : ~ i k - ( vec_len [QuicConn] . s conns ) 1
    ~ >= k 0 {
        : ~ b gone F
        ?? ( vec_get [QuicConn] . s conns k ) {
            T c → {
                ? >= ( quic_conn_state c ) 4 {
                    : ( @ v QuicConn i ) ev . s on_event
                    ( ev c 3 )
                    ( __qs_unregister . s by_cid c )
                    : ( Vec u ) od ( quic_conn_odcid c )
                    ? >= ( vec_len [u] od ) 8 { ( __qs_map_del . s by_cid ( __qs_key od 0 ) ) } {}
                    = gone T
                } {}
            }
            F → {}
        }
        ? gone { : ?QuicConn _r ( vec_remove [QuicConn] . s conns k ) } {}
        = k - k 1
    }
}

@ quic_server_run QuicServer s__h → v {
    : ~ * QuicServerImpl s ( __QuicServer_ptr s__h )
    ? ! ( atomic_cas . s running 0 1 ) { ^ } {}
    : ( Vec u ) buf ( vec_with_cap [u] 65536 )
    : ( Vec u ) from ( udp_addr_new )
    ~ == ( atomic_load . s running ) 1 {
        // the earliest deadline over all connections
        : i now0 ( __qs_now )
        : ~ i wait 1000
        : ~ i k 0
        ~ < k ( vec_len [QuicConn] . s conns ) {
            ?? ( vec_get [QuicConn] . s conns k ) {
                T c → {
                    : i t ( quic_conn_next_timeout c )
                    ? > t 0 {
                        : i d - t now0
                        ? < d wait { = wait ? < d 0 0 d } {}
                    } {}
                }
                F → {}
            }
            = k + k 1
        }
        // a datagram, posted work (T -1), or the deadline
        : !i NetErr r ( udp_recv_into_wake . s sock buf from wait . s w )
        : i now ( __qs_now )
        ?? r {
            T n → { ? >= n 0 { ( __qs_dispatch . s 0 buf from now ) } {} }
            F e → {}
        }
        ( __qs_run_posted . s 0 )
        // drain what else is ready without blocking
        : ~ i more 1
        ~ != more 0 {
            : !i NetErr r2 ( udp_recv_into_deadline . s sock buf from 0 )
            ?? r2 {
                T n → { ( __qs_dispatch . s 0 buf from ( __qs_now ) ) }
                F e → { = more 0 }
            }
        }
        // timers
        : i now2 ( __qs_now )
        = k 0
        ~ < k ( vec_len [QuicConn] . s conns ) {
            ?? ( vec_get [QuicConn] . s conns k ) {
                T c → {
                    : i t ( quic_conn_next_timeout c )
                    ? & > t 0 <= t now2 {
                        : i before ( quic_conn_state c )
                        ( quic_conn_on_timeout c now2 )
                        ( __qs_after c . s 0 now2 before )
                    } {}
                }
                F → {}
            }
            = k + k 1
        }
        ( __qs_reap . s 0 )
    }
    // Stopped: the connections still open are over for their application
    // too (event 3, as a closed one gets), and leave the table.
    : ~ i r - ( vec_len [QuicConn] . s conns ) 1
    ~ >= r 0 {
        ?? ( vec_get [QuicConn] . s conns r ) {
            T c → {
                : ( @ v QuicConn i ) ev . s on_event
                ( ev c 3 )
                ( __qs_unregister . s by_cid c )
                : ( Vec u ) od ( quic_conn_odcid c )
                ? >= ( vec_len [u] od ) 8 { ( __qs_map_del . s by_cid ( __qs_key od 0 ) ) } {}
            }
            F → {}
        }
        : ?QuicConn _r ( vec_remove [QuicConn] . s conns r )
        = r - r 1
    }
}
