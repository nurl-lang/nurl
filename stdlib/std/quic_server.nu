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
//   ( quic_server_post_all s )            → v   …for every connection (a graceful stop):
//                                               two turns each, the second once the
//                                               first's output has gone out
//   ( quic_server_post_all_done s )       → b   the loop has run those turns
//
// Several loops on one address — one per worker, each with a UDP socket
// of its own bound with SO_REUSEPORT (udp_bind_opts), the kernel giving
// each peer's datagrams to one of them:
//
//   ( quic_steer_new n )                  → QuicSteer   n loops' meeting point
//   ( quic_server_steer s g idx )         → v           before quic_server_run: this
//                                                       loop is `idx` of `g`'s n
//   ( quic_steer_forwarded g )            → i           datagrams one loop handed another so far
//
// A steered loop's connection IDs start with its index, so every loop
// knows the owner of a datagram's destination. One the kernel gave the
// wrong loop — after the peer's address changed (a NAT rebinding: the
// kernel hashes the new 4-tuple to another socket), or before an eBPF
// steering program existed to say otherwise — is handed to its owner in
// the process (a queue and a wake), not dropped. Without that it would be
// lost, and the connection with it once the peer stopped retrying.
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
// with the earliest connection deadline as the timeout, drain the
// datagrams that are ready, run timers, send what became ready, let go of
// closed connections. Datagrams that name no connection open one when
// they are a well-formed, 1200-byte Initial for version 1; an unknown
// version gets a Version Negotiation packet; everything else is
// dropped.
//
// An Initial's source address may be forged, and a connection costs a
// handshake and is kept for the idle timeout. While QUIC_RETRY_AT
// connections wait for their peer to prove its address, an Initial opens
// none: it is answered by a Retry (RFC 9000 §8.1.2), for which nothing is
// kept. A real client comes back with the Retry's token, one round trip
// later, and gets its connection.
//
//   ( quic_server_set_retry_at s n )      → v   that many (0: always a Retry)
//   ( quic_server_retried s )             → i   Retry packets sent so far, from anywhere

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/subtle.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/quic_packet.nu`
$ `stdlib/std/quic_tp.nu`
$ `stdlib/std/quic_conn.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/waker.nu`

// A connection and when the loop has to look at it: its next deadline, 0
// once it is over. A connection changes in its own turns only, and each ends
// in __qs_pump, which puts it in its place: so a turn of the loop costs what
// the connections it touches cost, not what the open ones do.
// `unproven`: it counts among the server's `unproven` ones.
: QsSlot { QuicConn c i due b unproven }

: i __QS_NEVER 9223372036854775807

// Open connections one loop has at most: an Initial past that is dropped,
// and its client tries again.
: i QUIC_MAX_CONNS 65536

// Connections whose peer has not proved its address that a loop has before it
// answers an Initial by a Retry.
: i QUIC_RETRY_AT 1024

// How long a Retry's token is good, in milliseconds.
: i __QS_TOKEN_MS 15000

// The routing table maps the first 8 bytes of every connection ID a
// connection answers to onto the connection (one owner per entry).
: QuicServerImpl {
    UdpSocket sock
    QuicCreds creds
    ( Vec u ) alpn_prefs
    QuicTp tp
    ( @ v QuicConn i ) on_event
    ( HashMap i QuicConn ) by_cid
    ( Vec QsSlot ) conns  // a heap: the earliest deadline first
    Atomic running  // 0 not yet run · 1 the loop runs · 2 stopped
    Atomic accepted
    i rejected
    Atomic retry_at  // quic_server_set_retry_at's
    i unproven  // connections whose peer has not proved its address yet
    Atomic retried
    HmacSha256 token_key  // of this server's Retry tokens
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
    // steering (quic_server_steer): this loop's index among `steer`'s, -1
    // alone. Set under `pm` while `running` is 0, the loop's from then on.
    i idx
    QuicSteer steer
    ( Vec u ) tx  // the datagram being sent (__qs_pump), its buffer kept
    // the datagrams a turn of the loop sends, sent together at its end
    // (udp_send_batch: one sendmmsg for them where the kernel has it)
    ( Vec u ) txb
    ( Vec i ) txl
    ( Vec u ) txa
}

// One loop's inbox: datagrams another loop of the same address received
// for it, each [length u16][peer address, 24][bytes].
: QuicInboxImpl {
    Mutex m
    ( Vec u ) q
    Waker w  // the owning loop's, set when that is steered: under `m` too
}

: QuicInbox { ( Shared QuicInboxImpl ) ctl }

// SAFETY: `q` and `w` are read and changed under `m` (one loop owns the inbox,
// the others push to it). Not derived: both lie behind an address.
% Sync QuicInbox {}

@ QuicInbox_share QuicInbox h → QuicInbox { ^ @ QuicInbox { ( shared_clone [QuicInboxImpl] . h ctl ) } }

@ QuicInbox_drop sink QuicInbox h → v {}

: QuicSteerImpl {
    ( Vec QuicInbox ) boxes
    Atomic forwarded
}

// The loops of one address. It holds their inboxes, not the loops: each
// loop holds the steer, so nothing holds itself.
: QuicSteer { ( Shared QuicSteerImpl ) ctl }

// SAFETY: the list of inboxes stays as made, each of them Sync itself, and
// `forwarded` is an Atomic. Not derived: both lie behind an address.
% Sync QuicSteer {}

@ QuicSteer_share QuicSteer h → QuicSteer { ^ @ QuicSteer { ( shared_clone [QuicSteerImpl] . h ctl ) } }

@ QuicSteer_drop sink QuicSteer h → v {}

// Room for n loops (1..255: a connection ID's first byte names one).
@ quic_steer_new i n → QuicSteer {
    : ( Vec QuicInbox ) boxes ( vec_new [QuicInbox] )
    : i m ? < n 1 1 ? > n 255 255 n
    : ~ i k 0
    ~ < k m {
        ( vec_push [QuicInbox] boxes @ QuicInbox { ( shared_new [QuicInboxImpl] @ QuicInboxImpl { ( mutex_new ) ( vec_new [u] ) ( waker_new ) } ) } )
        = k + k 1
    }
    ^ @ QuicSteer { ( shared_new [QuicSteerImpl] @ QuicSteerImpl { boxes ( atomic_new 0 ) } ) }
}

@ quic_steer_forwarded QuicSteer g → i {
    ? == 0 ( shared_addr [QuicSteerImpl] . g ctl ) { ^ 0 } {}
    ^ ( atomic_load . ( shared_ptr [QuicSteerImpl] . g ctl ) forwarded )
}

@ __qsteer_n QuicSteer g → i {
    ? == 0 ( shared_addr [QuicSteerImpl] . g ctl ) { ^ 0 } {}
    ^ ( vec_len [QuicInbox] . ( shared_ptr [QuicSteerImpl] . g ctl ) boxes )
}

@ __qsteer_box QuicSteer g i k → *QuicInboxImpl {
    ^ ( shared_ptr [QuicInboxImpl] . ( vec_at [QuicInbox] . ( shared_ptr [QuicSteerImpl] . g ctl ) boxes k ) ctl )
}

// Loop `idx` of `g`: its connection IDs start with `idx`, datagrams for
// the others go to them, and theirs for it come in through its inbox
// (whose Waker is the one its socket waits beside). Before
// quic_server_run: it panics once the loop runs. The other loops of `g` may be
// running already.
@ quic_server_steer QuicServer s__h QuicSteer g i idx → v {
    : *QuicServerImpl s ( __QuicServer_ptr s__h )
    ? | < idx 0 >= idx ( __qsteer_n g ) { ^ } {}
    ( mutex_lock . s pm )
    : i state ( atomic_load . s running )
    ? == state 0 {
        = . s idx idx
        = . s steer ( QuicSteer_share g )
    } {}
    ( mutex_unlock . s pm )
    ? == state 1 { ( nurl_panic `quic_server_steer: the server runs already` ) } {}
    ? != state 0 { ^ } {}
    : *QuicInboxImpl b ( __qsteer_box g idx )
    : Waker mine ( Waker_share . s w )
    ( mutex_lock . b m )
    : Waker _was ( mem_replace [Waker] . b w mine )
    ( mutex_unlock . b m )
}

// Hand a datagram to loop `k` (lock held there only for the push).
@ __qs_forward inout QuicServerImpl s i k ( Vec u ) dgram ( Vec u ) from → v {
    : *QuicInboxImpl b ( __qsteer_box . s steer k )
    : i n ( vec_len [u] dgram )
    ( mutex_lock . b m )
    // a loop that is far behind sheds what it cannot take (QUIC resends)
    : b took < ( vec_len [u] . b q ) 4194304
    ? took {
        ( vec_push [u] . b q # u >> n 8 )
        ( vec_push [u] . b q # u & n 255 )
        ( bytes_extend_bytes . b q from )
        ( bytes_extend_bytes . b q dgram )
    } {}
    : Waker owner ( Waker_share . b w )
    ( mutex_unlock . b m )
    ? took {
        : i _f ( atomic_add . ( shared_ptr [QuicSteerImpl] . . s steer ctl ) forwarded 1 )
        ( waker_wake owner )
    } {}
}

// What the other loops handed this one: dispatched as if received here.
@ __qs_take_inbox inout QuicServerImpl s → v {
    ? < . s idx 0 { ^ } {}
    : *QuicInboxImpl b ( __qsteer_box . s steer . s idx )
    ( mutex_lock . b m )
    : ( Vec u ) q ( mem_replace [( Vec u )] . b q ( vec_new [u] ) )
    ( mutex_unlock . b m )
    : i total ( vec_len [u] q )
    : ~ i off 0
    ~ <= + off 26 total {
        : i n | << # i ( vec_at [u] q off ) 8 # i ( vec_at [u] q + off 1 )
        : ( Vec u ) from ( bytes_slice q + off 2 + off 26 )
        : ( Vec u ) d ( bytes_slice q + off 26 + + off 26 n )
        ( __qs_dispatch s d from ( __qs_now ) F )
        = off + + off 26 n
    }
}

// A QuicServer is a handle on its state in an rcbox (stdlib/core/rcbox.nu).
: QuicServer { ( Shared QuicServerImpl ) ctl }

// SAFETY: the loop's state (the connections, their table, the socket, which
// quic_server_new takes with every owner, `tp`, a copy, and `idx` and `steer`)
// is reached by the loop alone once it runs, and it runs once: quic_server_run
// takes `running` from 0 to 1. What other threads reach is Atomic, a Waker, or
// under `pm`. Not derived: the state lies behind an address.
% Sync QuicServer {}

@ QuicServer_share QuicServer h → QuicServer { ^ @ QuicServer { ( shared_clone [QuicServerImpl] . h ctl ) } }

@ QuicServer_drop sink QuicServer h → v {}

@ __QuicServer_ptr QuicServer h → *QuicServerImpl { ^ ( shared_ptr [QuicServerImpl] . h ctl ) }

// The socket is the server's from here on: a copy of it left with the caller,
// who would use it beside the loop, is a panic. `creds` stays shared, so that
// its certificates can be renewed (quic_creds_set_sites); `tp` and `on_event`
// are copies.
@ quic_server_new sink UdpSocket sock QuicCreds creds ( Vec u ) alpn_prefs QuicTp tp ( @ v QuicConn i ) on_event → QuicServer {
    ( mem_send_check [UdpSocket] sock `quic_server_new` )
    : ( Shared QuicServerImpl ) s__box ( shared_zero [QuicServerImpl] )
    : *QuicServerImpl s ( shared_ptr [QuicServerImpl] s__box )
    = . s sock sock
    = . s creds ( QuicCreds_share creds )
    = . s alpn_prefs ( bytes_slice alpn_prefs 0 ( vec_len [u] alpn_prefs ) )
    = . s tp ( quic_tp_copy tp )
    = . s on_event on_event
    = . s by_cid ( map_new [i QuicConn] )
    = . s conns ( vec_new [QsSlot] )
    = . s running ( atomic_new 0 )
    = . s accepted ( atomic_new 0 )
    = . s rejected 0
    = . s retry_at ( atomic_new QUIC_RETRY_AT )
    = . s unproven 0
    = . s retried ( atomic_new 0 )
    = . s token_key ( hmac_sha256_key ( rand_bytes 32 ) )
    = . s w ( waker_new )
    = . s pm ( mutex_new )
    = . s posted ( vec_new [i] )
    = . s pset ( map_new [i i] )
    = . s all_asked 0
    = . s all_taken 0
    = . s all_done 0
    = . s idx -1
    // (a datagram, and the AEAD's scratch past its end: aes_gcm_seal_in)
    = . s tx ( vec_with_cap [u] 4096 )
    = . s txb ( vec_with_cap [u] 65536 )
    = . s txl ( vec_with_cap [i] 64 )
    = . s txa ( vec_with_cap [u] 1536 )
    = . s steer @ QuicSteer { ( shared_null [QuicSteerImpl] ) }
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
    : ( @ i i ) hf \ i x → i { ^ ( hash_untrusted_int x ) }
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
        // Two passes: in the first each connection acts on the change (a
        // GOAWAY written) and its output goes out; the second lets it see
        // what went out. Without it, a connection learnt that only on its
        // next datagram or timer — from a peer gone silent, whose
        // retransmission timer had backed off, seconds later — and a stop
        // waiting for every GOAWAY to be out waited that long.
        : ~ i pass 0
        ~ < pass 2 {
            // (from a list of its own: a turn moves its connection in the heap)
            : ( Vec QuicConn ) all ( vec_with_cap [QuicConn] ( vec_len [QsSlot] . s conns ) )
            ~ e . s conns { ( vec_push [QuicConn] all ( QuicConn_share . e c ) ) }
            ~ c all { ( __qs_turn s c ) }
            = pass + pass 1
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

@ quic_server_set_retry_at QuicServer s__h i n → v {
    : *QuicServerImpl s ( __QuicServer_ptr s__h )
    ( atomic_store . s retry_at n )
}

@ quic_server_retried QuicServer s__h → i {
    : *QuicServerImpl s ( __QuicServer_ptr s__h )
    ^ ( atomic_load . s retried )
}

// ── Retry tokens (RFC 9000 §8.1.2, §17.2.5) ──────────────────────
//
// [32 bytes of HMAC-SHA-256][time, 8][the client's first DCID]. The MAC, under
// a key only this server has, is over the client's address, the SCID the Retry
// gave it and the rest of the token: so a token is good for the client it was
// sent to, for the one connection that uses that SCID, and for a while.

@ __qs_token_mac HmacSha256 key ( Vec u ) addr ( Vec u ) rscid ( Slice u ) said → ( Vec u ) {
    : ( Vec u ) m ( vec_with_cap [u] 96 )
    ( bytes_extend_bytes m addr )
    ( vec_push [u] m # u ( vec_len [u] rscid ) )
    ( bytes_extend_bytes m rscid )
    ( bytes_extend_slice m said )
    ^ ( hmac_sha256_mac key m )
}

@ _quic_token_make HmacSha256 key ( Vec u ) addr ( Vec u ) rscid ( Vec u ) odcid i now → ( Vec u ) {
    : ( Vec u ) said ( vec_with_cap [u] 32 )
    ( bytes_push_u64_be said # u64 now )
    ( bytes_extend_bytes said odcid )
    : ( Vec u ) token ( __qs_token_mac key addr rscid ( slice_from_vec [u] said ) )
    ( bytes_extend_bytes token said )
    ^ token
}

// What a token says: the client's first DCID, or F for one this server did not
// make for `addr` and `rscid`, or made too long ago.
@ _quic_token_open HmacSha256 key ( Vec u ) addr ( Vec u ) rscid ( Vec u ) token i now → ?( Vec u ) {
    : i n ( vec_len [u] token )
    ? | < n 48 > n 60 { ^ @ ?( Vec u ) { F ( vec_new [u] ) } } {}
    : ( Slice u ) said ( slice_window [u] ( slice_from_vec [u] token ) 32 - n 32 )
    ? ! ( constant_time_eq_vec ( bytes_slice token 0 32 ) ( __qs_token_mac key addr rscid said ) ) { ^ @ ?( Vec u ) { F ( vec_new [u] ) } } {}
    : i age - now ?? ( bytes_read_u64_be token 32 ) { T t → # i t F → 0 }
    ? | < age 0 > age __QS_TOKEN_MS { ^ @ ?( Vec u ) { F ( vec_new [u] ) } } {}
    ^ @ ?( Vec u ) { T ( bytes_slice token 40 n ) }
}

// Answer the client's Initial, which came to `dcid`, by a Retry.
@ __qs_retry inout QuicServerImpl s QuicHdr h ( Vec u ) dgram ( Vec u ) dcid ( Vec u ) from i now → v {
    : ( Vec u ) rscid ( __qs_new_scid s )
    : ( Vec u ) token ( _quic_token_make . s token_key from rscid dcid now )
    : ( Vec u ) packet ( quic_retry_build ( quic_hdr_scid h dgram ) rscid dcid token )
    : i _n ( atomic_add . s retried 1 )
    ?? ( udp_send_addr . s sock packet from ) { T _ → {} F _ → {} }
}

// The first 8 bytes of a connection id as the map key. The client chooses
// the first id of a connection, so the map hashes it under a key of the
// process's own (std/hash_keyed.nu).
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
    : ( @ i i ) hf \ i x → i { ^ ( hash_untrusted_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    ^ ?? ( map_get [i QuicConn] m key hf ef ) { T c → ( QuicConn_share c ) F → @ QuicConn { ( shared_null [QuicConnImpl] ) } }
}

@ __qs_map_has ( HashMap i QuicConn ) m i key → b {
    : ( @ i i ) hf \ i x → i { ^ ( hash_untrusted_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    ^ ( map_contains [i QuicConn] m key hf ef )
}

@ __qs_map_set ( HashMap i QuicConn ) m i key QuicConn c → v {
    : ( @ i i ) hf \ i x → i { ^ ( hash_untrusted_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    : ?QuicConn _old ( map_set [i QuicConn] m key ( QuicConn_share c ) hf ef )
    ?? _old { T _ → {} F _ → {} }
}

@ __qs_map_del ( HashMap i QuicConn ) m i key → v {
    : ( @ i i ) hf \ i x → i { ^ ( hash_untrusted_int x ) }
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

// ── The deadline heap ──────────────────────────────────────────────

@ __qs_due inout QuicServerImpl s i k → i { ^ . ( vec_at [QsSlot] . s conns k ) due }

@ __qs_swap inout QuicServerImpl s i a i b → v {
    ( vec_swap [QsSlot] . s conns a b )
    ( _quic_conn_set_place . ( vec_at [QsSlot] . s conns a ) c a )
    ( _quic_conn_set_place . ( vec_at [QsSlot] . s conns b ) c b )
}

// Slot `k` to where its deadline belongs.
@ __qs_sift inout QuicServerImpl s i k → v {
    : i n ( vec_len [QsSlot] . s conns )
    : ~ i at k
    ~ & > at 0 < ( __qs_due s at ) ( __qs_due s / - at 1 2 ) {
        ( __qs_swap s at / - at 1 2 )
        = at / - at 1 2
    }
    : ~ b more T
    ~ more {
        : i l + 1 * 2 at
        : ~ i m at
        ? & < l n < ( __qs_due s l ) ( __qs_due s m ) { = m l } {}
        ? & < + l 1 n < ( __qs_due s + l 1 ) ( __qs_due s m ) { = m + l 1 } {}
        ? == m at { = more F } { ( __qs_swap s at m ) = at m }
    }
}

// Is every connection due no later than those below it, and does each know
// its place? For a test, from inside the loop (an event).
@ _quic_server_heap_ok QuicServer s__h → b {
    : ~ * QuicServerImpl s ( __QuicServer_ptr s__h )
    : ~ i k 0
    ~ < k ( vec_len [QsSlot] . s conns ) {
        ? != k ( _quic_conn_place . ( vec_at [QsSlot] . s conns k ) c ) { ^ F } {}
        ? & > k 0 < ( __qs_due . s 0 k ) ( __qs_due . s 0 / - k 1 2 ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// After a turn of `c`: when the loop has to look at it next.
@ __qs_reschedule inout QuicServerImpl s QuicConn c → v {
    : i t ? >= ( quic_conn_state c ) 4 0 ( quic_conn_next_timeout c )
    : i due ? & == t 0 < ( quic_conn_state c ) 4 __QS_NEVER t
    : i k ( _quic_conn_place c )
    : b was . ( vec_at [QsSlot] . s conns k ) unproven
    : b waits && was ! ( quic_conn_validated c )
    ? != was waits { = . s unproven - . s unproven 1 } {}
    ? && == due ( __qs_due s k ) == was waits { ^ } {}
    ( vec_set [QsSlot] . s conns k @ QsSlot { ( QuicConn_share c ) due waits } )
    ( __qs_sift s k )
}

@ __qs_add inout QuicServerImpl s QuicConn c → v {
    : i k ( vec_len [QsSlot] . s conns )
    ( _quic_conn_set_place c k )
    ? ! ( quic_conn_validated c ) { = . s unproven + . s unproven 1 } {}
    ( vec_push [QsSlot] . s conns @ QsSlot { ( QuicConn_share c ) __QS_NEVER ! ( quic_conn_validated c ) } )
}

// The connection at the heap's top is over: event 3 to its application,
// then out of the tables.
@ __qs_drop_top inout QuicServerImpl s → v {
    : QuicConn c ( QuicConn_share . ( vec_at [QsSlot] . s conns 0 ) c )
    : ( @ v QuicConn i ) ev . s on_event
    ( ev c 3 )
    ( __qs_unregister . s by_cid c )
    : ( Vec u ) od ( quic_conn_odcid c )
    ? >= ( vec_len [u] od ) 8 { ( __qs_map_del . s by_cid ( __qs_key od 0 ) ) } {}
    : i last - ( vec_len [QsSlot] . s conns ) 1
    ? > last 0 { ( __qs_swap s 0 last ) } {}
    ?? ( vec_pop [QsSlot] . s conns ) {
        T gone → { ? . gone unproven { = . s unproven - . s unproven 1 } {} }
        F _ → {}
    }
    ? > last 1 { ( __qs_sift s 0 ) } {}
}

// The batch out, then empty. What the socket would not take is dropped:
// QUIC resends it, as it would one a full buffer refused alone.
@ __qs_flush inout QuicServerImpl s → v {
    ? == ( vec_len [i] . s txl ) 0 { ^ } {}
    : !i NetErr _w ( udp_send_batch . s sock . s txb . s txl . s txa )
    ( vec_clear [u] . s txb )
    ( vec_clear [i] . s txl )
    ( vec_clear [u] . s txa )
}

@ __qs_pump inout QuicServerImpl s QuicConn c i now → v {
    : ~ i guard 0
    ~ < guard 64 {
        ( vec_clear [u] . s tx )
        ( quic_conn_send_into c now . s tx )
        ? == ( vec_len [u] . s tx ) 0 { = guard 64 } {
            ( bytes_extend_bytes . s txb . s tx )
            ( vec_push [i] . s txl ( vec_len [u] . s tx ) )
            ( bytes_extend_bytes . s txa ( quic_conn_peer c ) )
            ? >= ( vec_len [i] . s txl ) 64 { ( __qs_flush s ) } {}
            = guard + guard 1
        }
    }
    // a graceful stop counts what has gone out (a GOAWAY's bytes QUIC has
    // sent): from its start, sent means submitted, not batched for the
    // turn's end (only this loop writes all_taken)
    ? > . s all_taken 0 { ( __qs_flush s ) } {}
    // issued connection ids may have grown, and the deadline moved
    ( __qs_register . s by_cid c )
    ( __qs_reschedule s c )
}

// `fwd`: a datagram with no connection here goes to the loop its
// destination names (F for one another loop already handed over).
@ __qs_dispatch inout QuicServerImpl s ( Vec u ) dgram ( Vec u ) from i now b fwd → v {
    : i n ( vec_len [u] dgram )
    ? < n 1 { ^ } {}
    : QuicHdr h ( quic_hdr_parse dgram 0 ( quic_conn_scid_len ) )
    ? < . h ptype 0 { ^ } {}
    // (the destination's first 8 bytes route it: read where they lie)
    : i dlen . h dcid_len
    : i doff . h dcid_off
    : ~ QuicConn c @ QuicConn { ( shared_null [QuicConnImpl] ) }
    ? >= dlen 8 { = c ( __qs_map_get . s by_cid ( __qs_key dgram doff ) ) } {}
    // another loop's connection (a Handshake or 1-RTT packet carries the
    // ID that loop issued): to it
    ? & & & fwd == 0 # i . c ctl >= . s idx 0 & >= dlen 8 | == . h ptype 2 == . h ptype 4 {
        : i owner # i ( vec_at [u] dgram doff )
        ? & != owner . s idx < owner ( __qsteer_n . s steer ) {
            ( __qs_forward s owner dgram from )
            ^
        } {}
    } {}
    ? == 0 # i . c ctl {
        // no connection: a new one, or a version to negotiate
        : ( Vec u ) dcid ( quic_hdr_dcid h dgram )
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
            ? & & & == . h ptype 0 >= n 1200 >= ( vec_len [u] dcid ) 8 < ( vec_len [QsSlot] . s conns ) QUIC_MAX_CONNS {
                : ?( Vec u ) first ( _quic_token_open . s token_key from dcid ( quic_hdr_token h dgram ) now )
                : b proved ?? first { T _ → T F _ → F }
                ? && ! proved >= . s unproven ( atomic_load . s retry_at ) {
                    ( __qs_retry s h dgram dcid from now )
                    ^
                } {}
                : ( Vec u ) scid ( __qs_new_scid s )
                = c ?? first {
                    T odcid → ( quic_conn_new_server_retried scid dcid odcid from . s creds . s alpn_prefs . s tp now )
                    F _ → ( quic_conn_new_server scid dcid from . s creds . s alpn_prefs . s tp now )
                }
                ? >= . s idx 0 { ( quic_conn_set_cid_lead c . s idx ) } {}
                ( __qs_add s c )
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
        // a steered loop's IDs name it (quic_server_steer)
        ? >= . s idx 0 { : b _set ( vec_set [u] v 0 # u . s idx ) } {}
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

@ quic_server_run QuicServer s__h → v {
    : ~ * QuicServerImpl s ( __QuicServer_ptr s__h )
    // (Under `pm`, as quic_server_steer: what that sets is whole by now.)
    ( mutex_lock . s pm )
    : b first_run ( atomic_cas . s running 0 1 )
    ( mutex_unlock . s pm )
    ? ! first_run { ^ } {}
    : ( Vec u ) buf ( vec_with_cap [u] 65536 )
    : ( Vec u ) from ( udp_addr_new )
    ~ == ( atomic_load . s running ) 1 {
        // until the earliest deadline, or a second
        : i now0 ( __qs_now )
        : i first ? > ( vec_len [QsSlot] . s conns ) 0 ( __qs_due . s 0 0 ) __QS_NEVER
        : i wait ? <= first now0 0 ? < first + now0 1000 - first now0 1000
        // a datagram, posted work (T -1), or the deadline
        : !i NetErr r ( udp_recv_into_wake . s sock buf from wait . s w )
        : i now ( __qs_now )
        ?? r {
            T n → { ? >= n 0 { ( __qs_dispatch . s 0 buf from now T ) } {} }
            F e → {}
        }
        ( __qs_take_inbox . s 0 )
        ( __qs_run_posted . s 0 )
        // drain what else is ready without blocking, up to a bound: under a
        // flood the timers and the output below still get their turn
        : ~ i more 1024
        ~ > more 0 {
            = more - more 1
            : !i NetErr r2 ( udp_recv_into_deadline . s sock buf from 0 )
            ?? r2 {
                T n → { ( __qs_dispatch . s 0 buf from ( __qs_now ) T ) }
                F e → { = more 0 }
            }
        }
        // timers, and the connections that are over
        : i now2 ( __qs_now )
        : ~ i left + 1 ( vec_len [QsSlot] . s conns )
        ~ & & > left 0 > ( vec_len [QsSlot] . s conns ) 0 <= ( __qs_due . s 0 0 ) now2 {
            = left - left 1
            : QuicConn c ( QuicConn_share . ( vec_at [QsSlot] . s conns 0 ) c )
            : i before ( quic_conn_state c )
            ? >= before 4 { ( __qs_drop_top . s 0 ) } {
                ( quic_conn_on_timeout c now2 )
                ( __qs_after c . s 0 now2 before )
            }
        }
        // what this turn sent, out together
        ( __qs_flush . s 0 )
    }
    // Stopped: the connections still open are over for their application
    // too (event 3, as a closed one gets), and leave the table.
    ~ > ( vec_len [QsSlot] . s conns ) 0 { ( __qs_drop_top . s 0 ) }
}
