// stdlib/net/relay.nu — DERP-style dumb relay for §7.4 Phase 2.
//
// When two peers can't open a direct path (symmetric NAT / CGNAT — see
// net/nat.nu's probe), they reach each other through a relay. The relay is
// deliberately DUMB: Phase 0 (net/securedgram) already encrypts end-to-end,
// so the relay only forwards OPAQUE datagrams addressed by the destination's
// public key — it never decrypts, and never needs the session keys.
//
// Both peers DIAL OUT to the relay over a long-lived TCP connection (a NAT'd
// peer can't accept inbound, but it can hold a connection open), register
// their pubkey, then send/receive {peer_pubkey, opaque_bytes} frames. The
// relay keeps a pubkey → connection table and forwards.
//
// Wire framing (length-prefixed, binary):
//   [type:1][len:4 BE][body]
//     type 1 REGISTER  body = pubkey(32)                  peer → relay
//     type 2 FORWARD   body = dest_pubkey(32) ++ payload  peer → relay
//     type 3 DELIVER   body = src_pubkey(32)  ++ payload  relay → peer
//     type 4 KEEPALIVE body = (empty)                     either way
//     type 5 GJOIN     body = group_id(32)                peer → relay
//     type 6 GLEAVE    body = group_id(32)                peer → relay
//     type 7 GSEND     body = group_id(32) ++ payload     peer → relay
//
// GROUP MULTICAST (broadcast to your own group): members JOIN a 32-byte
// group id; a GSEND fans the OPAQUE payload to every other member of that
// group as an ordinary DELIVER (src = sender's pubkey). One uplink frame,
// N downlinks — the bandwidth shape mobile audio/broadcast needs, with the
// relay still dumb (group_id → connection set, no decryption). The payload
// is whatever the app puts there: a distributed-compute task or an
// Opus-encoded audio packet, E2E-encrypted with the group key.
//
// The frame codec is pure and deterministic (offline-testable). The
// server/client wrappers add TCP I/O; the per-conn handler runs as a fiber
// (tcp_read_chunk / tcp_write_all are reactor-aware), matching the
// server_run_async idiom in ext/http_server.nu.
//
// The fibers run on the M:N runtime, so two of them can run at the same
// moment on different worker threads. Everything they share is guarded
// for that: the client and group tables by the server's mutex (held only
// for table work, never across I/O), and each connection's outbound
// stream by having exactly one writer — a fiber per registered connection
// draining that connection's queue. Every other fiber only enqueues, so
// two frames can never interleave on one socket. A queue holds
// RELAY_MAX_QUEUED bytes at most: a frame for a peer that does not read is
// dropped then, as a datagram is. Whoever can reach the port can register, so
// the tables have limits too, and a peer leaves nothing in them when its
// connection ends. Path-upgrade (start relayed,
// punch in the background, promote to direct, demote when direct goes quiet)
// is wired at the transport seam in Phase 4 — this module is the relay leg.
//
// A RelayServer is a handle: every copy is the same server, and its last
// owner releases its client and group tables (relay_server_free is an early
// release, optional). The listener is closed by relay_server_stop.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/core/rcbox.nu`

// runtime client dial (the listen/accept/read/write/close ops are nurlc
// builtins reached via std/net.nu; only the dial needs an extern decl).
& `libc` @ nurl_tcp_connect in s host i port → i

// ── frame types ──────────────────────────────────────────────────
@ relay_reg → i { ^ 1 }

@ relay_fwd → i { ^ 2 }

@ relay_del → i { ^ 3 }

@ relay_ka → i { ^ 4 }

@ relay_gjoin → i { ^ 5 }

@ relay_gleave → i { ^ 6 }

@ relay_gsend → i { ^ 7 }

@ _relay_max → i { ^ 16777216 }  // reject frames larger than this (DoS guard).
// 16 MiB: large enough to forward a compiled wasm compute kernel (a NURL→wasm
// module bundles the runtime, ~250 KB–1 MB) in one frame, while still bounding a
// single relayed message. Group/unicast audio and gossip frames are tiny; this
// is only an upper bound, so they are unaffected.

// A peer's name: a static X25519 public key.
: i RELAY_PK_LEN 32

@ __rcpy ( Vec u ) v → ( Vec u ) { ^ ( bytes_slice v 0 ( vec_len [u] v ) ) }

@ __rveq ( Vec u ) a ( Vec u ) b → b {
    : i n ( vec_len [u] a )
    ? != n ( vec_len [u] b ) { ^ F } {}
    : ~ b e T : ~ i k 0
    ~ & e < k n {
        : i x ?? ( vec_get [u] a k ) { T t → # i t F → -1 }
        : i y ?? ( vec_get [u] b k ) { T t → # i t F → -2 }
        ? != x y { = e F } {}
        = k + k 1
    }
    ^ e
}

// ── frame codec ──────────────────────────────────────────────────

: RelayFrame {
    i ftype
    ( Vec u ) body
}

// Let go of `fr` now rather than at the end of its owner's scope.
@ relay_frame_free sink RelayFrame fr → v {}

@ __frame i ftype ( Vec u ) body → ( Vec u ) {
    : ( Vec u ) f ( vec_new [u] )
    ( vec_push [u] f # u ftype )
    ( bytes_push_u32_be f # u32 ( vec_len [u] body ) )
    ( vec_extend [u] f body )
    ^ f
}

@ relay_build_register ( Vec u ) pubkey → ( Vec u ) { ^ ( __frame ( relay_reg ) pubkey ) }

@ relay_build_keepalive → ( Vec u ) {
    : ( Vec u ) empty ( vec_new [u] )
    : ( Vec u ) f ( __frame ( relay_ka ) empty )
    ^ f
}

@ __frame_addressed i ftype ( Vec u ) pk ( Vec u ) payload → ( Vec u ) {
    : ( Vec u ) body ( vec_new [u] )
    ( vec_extend [u] body pk )
    ( vec_extend [u] body payload )
    : ( Vec u ) f ( __frame ftype body )
    ^ f
}

@ relay_build_forward ( Vec u ) dest_pk ( Vec u ) payload → ( Vec u ) { ^ ( __frame_addressed ( relay_fwd ) dest_pk payload ) }

@ relay_build_deliver ( Vec u ) src_pk ( Vec u ) payload → ( Vec u ) { ^ ( __frame_addressed ( relay_del ) src_pk payload ) }

@ relay_build_group_join ( Vec u ) group_id → ( Vec u ) { ^ ( __frame ( relay_gjoin ) group_id ) }

@ relay_build_group_leave ( Vec u ) group_id → ( Vec u ) { ^ ( __frame ( relay_gleave ) group_id ) }

// A GROUP-SEND body is length-delimited: [gidlen:2 BE][gid][payload]. Group
// ids are variable length — GJOIN/GLEAVE carry the raw id as the whole body —
// so unlike a FORWARD/DELIVER pubkey (a fixed 32 bytes), the gid here must be
// framed explicitly. The previous encoding reused the 32-byte pubkey split,
// which silently dropped the fanout for any gid that was not exactly 32 bytes.
@ relay_build_group_send ( Vec u ) group_id ( Vec u ) payload → ( Vec u ) {
    : ( Vec u ) body ( vec_new [u] )
    ( bytes_push_u16_be body # u16 ( vec_len [u] group_id ) )
    ( vec_extend [u] body group_id )
    ( vec_extend [u] body payload )
    : ( Vec u ) f ( __frame ( relay_gsend ) body )
    ^ f
}

// gid of a length-delimited GROUP-SEND body.
@ relay_gsend_gid ( Vec u ) body → ( Vec u ) {
    : i glen ?? ( bytes_read_u16_be body 0 ) { T x → # i x F → 0 }
    ^ ( bytes_slice body 2 + 2 glen )
}

// payload of a length-delimited GROUP-SEND body (everything past the gid).
@ relay_gsend_payload ( Vec u ) body → ( Vec u ) {
    : i glen ?? ( bytes_read_u16_be body 0 ) { T x → # i x F → 0 }
    ^ ( bytes_slice body + 2 glen ( vec_len [u] body ) )
}

// First 32 bytes of a FORWARD/DELIVER body = the peer pubkey.
@ relay_body_pk ( Vec u ) body → ( Vec u ) {
    ^ ( bytes_slice body 0 RELAY_PK_LEN )
}
// Remaining bytes = the opaque payload.
@ relay_body_payload ( Vec u ) body → ( Vec u ) {
    ^ ( bytes_slice body RELAY_PK_LEN ( vec_len [u] body ) )
}

// Parse one frame from the front of a buffer. None if incomplete / oversize.
@ relay_parse ( Vec u ) buf → ?RelayFrame {
    : i n ( vec_len [u] buf )
    ? < n 5 { ^ @ ?RelayFrame { F # RelayFrame 0 } } {}
    : i ftype ?? ( vec_get [u] buf 0 ) { T x → # i x F → -1 }
    : i len ?? ( bytes_read_u32_be buf 1 ) { T x → # i x F → -1 }
    ? > len ( _relay_max ) { ^ @ ?RelayFrame { F # RelayFrame 0 } } {}
    ? < n + 5 len { ^ @ ?RelayFrame { F # RelayFrame 0 } } {}
    ^ @ ?RelayFrame { T @ RelayFrame { ftype ( bytes_slice buf 5 + 5 len ) } }
}

// ── streaming frame reader (TcpConn) ─────────────────────────────

// Read EXACTLY `n` bytes, or fail. On a blocking socket with SO_RCVTIMEO
// (the relay client sets one), a recv TIMEOUT mid-frame does NOT mean the
// peer is gone — it means the rest of the frame has not arrived yet, and a
// multi-megabyte frame routinely takes more than one recv window. Treating
// that timeout as failure dropped the partial frame AND desynced the stream
// (its unread body was misread as the next header). So: a NetTimeout with
// bytes still outstanding is RETRIED; a timeout with nothing yet read means
// "no frame available" and returns None (the caller polls again); a real
// close/error always fails. A generous retry bound stops a peer that dies
// mid-frame from spinning forever.
@ __read_exact TcpConn c i n → ?( Vec u ) {
    // (The length is the peer's word: room for the first bytes, not for 16 MiB.)
    : ( Vec u ) buf ( vec_with_cap [u] ? < n 65536 n 65536 )
    : ~ b fail F
    : ~ i got 0
    : ~ i idle 0
    ~ & ! fail < got n {
        : !( Vec u ) NetErr r ( tcp_read_chunk c - n got )
        ?? r {
            T chunk → {
                : i cn ( vec_len [u] chunk )
                ? == cn 0 { = fail T } { ( vec_extend [u] buf chunk ) = got + got cn = idle 0 }
            }
            F e → {
                // NetTimeout mid-frame: the peer is still connected and more
                // bytes are coming — wait. With nothing read, there is simply
                // no frame right now: report that (do not spin).
                ? & ( net_is_timeout e ) > got 0 {
                    = idle + idle 1
                    ? > idle 2400 { = fail T } {}
                } { = fail T }
            }
        }
    }
    ? fail { ^ @ ?( Vec u ) { F # ( Vec u ) 0 } } {}
    ^ @ ?( Vec u ) { T buf }
}

@ relay_read_frame TcpConn c → ?RelayFrame {
    : ~ ? RelayFrame out @ ?RelayFrame { F # RelayFrame 0 }
    : ?( Vec u ) hdr ( __read_exact c 5 )
    ?? hdr {
        T h → {
            : i ftype ?? ( vec_get [u] h 0 ) { T x → # i x F → -1 }
            : i len ?? ( bytes_read_u32_be h 1 ) { T x → # i x F → -1 }
            ? & >= len 0 <= len ( _relay_max ) {
                : ?( Vec u ) bd ( __read_exact c len )
                ?? bd {
                    T body → { = out @ ?RelayFrame { T @ RelayFrame { ftype body } } }
                    F → {}
                }
            } {}
        }
        F → {}
    }
    ^ out
}

// ════════════════════════════════════════════════════════════════
// Relay SERVER — pubkey → connection table, opaque forwarding.
// ════════════════════════════════════════════════════════════════

: i RELAY_MAX_CLIENTS 16384  // registered connections

: i RELAY_MAX_PER_KEY 16  // connections registered under one pubkey

: i RELAY_MAX_GROUPS 256  // groups one connection is in

: i RELAY_MAX_GID 256  // bytes of a group id

: i RELAY_MAX_QUEUED 67108864  // bytes waiting for one connection

// One registered connection. Its reader and its writer each hold it, and the
// tables do for as long as it is live.
: RelayEntry {
    i id  // the server's number for the connection
    ( Vec u ) pubkey  // written by the reader, under the table lock
    TcpConn conn
    Atomic live  // 1 = registered + connected, 0 = gone
    ( Channel RelayOut ) outq  // frames for this conn; its writer fiber is the only reader
    Atomic queued  // bytes in outq
    ( Vec i ) groups  // the groups it is in, by number (under the table lock)
    ( Vec i ) places  // …and where in each
}

// A frame on its way out. One frame may wait in many queues, so they share
// its bytes, which nobody changes.
: RelayOut { ( Shared RelayBytes ) frame }

: RelayBytes { ( Vec u ) bytes }

// Connections under a name: those registered with one pubkey, first come
// first, or a group's, in no order. A room has a number for as long as it is
// open, and the number of one that has shut is given out again. The rooms
// whose names have the hash of one of the `doors`, a power of two of them,
// are behind it one after another.
: RelayRoom {
    ( Vec u ) name
    ( Vec ( Shared RelayEntry ) ) members
}

: RelayRooms {
    ( Vec RelayRoom ) rooms
    ( Vec i ) after  // per room: the next one behind its door, or -1; of a shut one, the next shut
    ( Vec i ) doors  // the first room behind each, or -1
    ( Vec i ) n  // how many are open, and the first shut one, or -1
}

: RelayServerImpl {
    TcpListener lst
    RelayRooms clients
    RelayRooms groups
    i nclients
    i next_id
    Atomic verbose  // 1 = log peer connect/disconnect to stdout
    Mutex tlock  // guards the tables and the counts
}

// A RelayServer is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same server, and the last owner releases it.
: RelayServer { ( Shared RelayServerImpl ) ctl }

// SAFETY: the tables and the counts are read and changed under `tlock`, `verbose`
// is an Atomic, and the listener is Sync. A connection's entry is its reader's,
// but for what the tables hold of it (`tlock`), its Atomics and its Channel. Not
// derived: the state lies behind an address.
% Sync RelayServer {}

@ RelayServer_share RelayServer h → RelayServer { ^ @ RelayServer { ( shared_clone [RelayServerImpl] . h ctl ) } }

@ RelayServer_drop sink RelayServer h → v {}

@ __RelayServer_ptr RelayServer h → *RelayServerImpl { ^ ( shared_ptr [RelayServerImpl] . h ctl ) }

@ relay_server_start s host i port → !RelayServer NetErr {
    : !TcpListener NetErr lr ( tcp_listen host port )
    ^ ?? lr {
        T l → @ !RelayServer NetErr { T @ RelayServer { ( shared_new [RelayServerImpl] @ RelayServerImpl {
                    l ( __rooms_new ) ( __rooms_new ) 0 0 ( atomic_new 0 ) ( mutex_new ) } ) } }
        F e → @ !RelayServer NetErr { F e }
    }
}

// Enable/disable connect/disconnect logging (off by default).
@ relay_server_set_verbose RelayServer rs__h i v → v {
    : *RelayServerImpl rs ( __RelayServer_ptr rs__h )
    ( atomic_store . rs verbose v )
}

// The connections registered now, and the groups that have a member.
@ relay_server_clients RelayServer rs__h → i {
    : *RelayServerImpl rs ( __RelayServer_ptr rs__h )
    ( mutex_lock . rs tlock )
    : i n . rs nclients
    ( mutex_unlock . rs tlock )
    ^ n
}

@ relay_server_groups RelayServer rs__h → i {
    : *RelayServerImpl rs ( __RelayServer_ptr rs__h )
    ( mutex_lock . rs tlock )
    : i n ( vec_at [i] . . rs groups n 0 )
    ( mutex_unlock . rs tlock )
    ^ n
}

// The port the server listens on (the one the system chose for port 0).
@ relay_server_port RelayServer rs__h → i {
    : *RelayServerImpl rs ( __RelayServer_ptr rs__h )
    ^ ( tcp_local_port . rs lst )
}

// Log a short, readable peer id (first 4 pubkey bytes as hex) with a sign.
@ __relay_log s sign ( Vec u ) pk → v {
    : i n ? < ( vec_len [u] pk ) 4 ( vec_len [u] pk ) 4
    : ( Vec u ) head ( bytes_slice pk 0 n )
    : String hex ( bytes_to_hex head )
    ( nurl_print `relay: ` ) ( nurl_print sign ) ( nurl_print ` peer ` )
    ( nurl_print ( string_data hex ) ) ( nurl_print `\n` )
}

@ __rooms_new → RelayRooms {
    : ( Vec i ) doors ( vec_new [i] )
    : ( Vec i ) n ( vec_new [i] )
    ( vec_push [i] n 0 )
    ( vec_push [i] n -1 )
    : RelayRooms r @ RelayRooms { ( vec_new [RelayRoom] ) ( vec_new [i] ) doors n }
    ( __rooms_doors r 16 )
    ^ r
}

// The door of the room `name`. (A name is bytes a stranger chose.)
@ __rooms_door RelayRooms r ( Vec u ) name → i {
    ^ & ( hash_untrusted_bytes ( slice_from_vec [u] name ) ) - ( vec_len [i] . r doors ) 1
}

// `many` doors, and every room behind its own.
@ __rooms_doors RelayRooms r i many → v {
    ( vec_clear [i] . r doors )
    ~ < ( vec_len [i] . r doors ) many { ( vec_push [i] . r doors -1 ) }
    : ~ i at 0
    ~ < at ( vec_len [RelayRoom] . r rooms ) {
        : i door ( __rooms_door r . ( vec_at [RelayRoom] . r rooms at ) name )
        ( vec_put [i] . r after at ( vec_at [i] . r doors door ) )
        ( vec_put [i] . r doors door at )
        = at + at 1
    }
}

// The number of the room `name`, or -1.
@ __rooms_find RelayRooms r ( Vec u ) name → i {
    : ~ i at ( vec_at [i] . r doors ( __rooms_door r name ) )
    ~ && >= at 0 ! ( __rveq . ( vec_at [RelayRoom] . r rooms at ) name name ) { = at ( vec_at [i] . r after at ) }
    ^ at
}

// The same, opened when there is none.
@ __rooms_open RelayRooms r ( Vec u ) name → i {
    : i there ( __rooms_find r name )
    ? >= there 0 { ^ there } {}
    ( vec_put [i] . r n 0 + ( vec_at [i] . r n 0 ) 1 )
    : RelayRoom room @ RelayRoom { ( __rcpy name ) ( vec_new [( Shared RelayEntry )] ) }
    : ~ i at ( vec_at [i] . r n 1 )
    ? >= at 0 {
        ( vec_put [i] . r n 1 ( vec_at [i] . r after at ) )
        ( vec_put [RelayRoom] . r rooms at room )
    } {
        = at ( vec_len [RelayRoom] . r rooms )
        ( vec_push [RelayRoom] . r rooms room )
        ( vec_push [i] . r after -1 )
        // (No room is shut now, so all of them have a door.)
        ? > at ( vec_len [i] . r doors ) { ( __rooms_doors r * 2 ( vec_len [i] . r doors ) ) ^ at } {}
    }
    : i door ( __rooms_door r name )
    ( vec_put [i] . r after at ( vec_at [i] . r doors door ) )
    ( vec_put [i] . r doors door at )
    ^ at
}

@ __rooms_in RelayRooms r i at → ( Vec ( Shared RelayEntry ) ) { ^ . ( vec_at [RelayRoom] . r rooms at ) members }

// A room with nobody left goes.
@ __rooms_left RelayRooms r i at → v {
    ? > ( vec_len [( Shared RelayEntry )] ( __rooms_in r at ) ) 0 { ^ } {}
    : i door ( __rooms_door r . ( vec_at [RelayRoom] . r rooms at ) name )
    : ~ i before ( vec_at [i] . r doors door )
    ? == before at { ( vec_put [i] . r doors door ( vec_at [i] . r after at ) ) } {
        ~ != at ( vec_at [i] . r after before ) { = before ( vec_at [i] . r after before ) }
        ( vec_put [i] . r after before ( vec_at [i] . r after at ) )
    }
    ( vec_put [RelayRoom] . r rooms at @ RelayRoom { ( vec_new [u] ) ( vec_new [( Shared RelayEntry )] ) } )
    ( vec_put [i] . r after at ( vec_at [i] . r n 1 ) )
    ( vec_put [i] . r n 1 at )
    ( vec_put [i] . r n 0 - ( vec_at [i] . r n 0 ) 1 )
}

@ __relay_ent ( Shared RelayEntry ) e → *RelayEntry { ^ ( shared_ptr [RelayEntry] e ) }

// Everything from here to __relay_group_leave reads or edits the tables:
// callers hold the table lock.

// Register `e` under `pk`. F when the key has no room.
@ __relay_bind * RelayServerImpl rs ( Shared RelayEntry ) e ( Vec u ) pk → b {
    : ( Vec ( Shared RelayEntry ) ) same ( __rooms_in . rs clients ( __rooms_open . rs clients pk ) )
    ? >= ( vec_len [( Shared RelayEntry )] same ) RELAY_MAX_PER_KEY { ^ F } {}
    ( vec_push [( Shared RelayEntry )] same ( shared_clone [RelayEntry] e ) )
    = . ( __relay_ent e ) pubkey ( __rcpy pk )
    ^ T
}

@ __relay_unbind * RelayServerImpl rs ( Shared RelayEntry ) e → v {
    : *RelayEntry me ( __relay_ent e )
    : i at ( __rooms_find . rs clients . me pubkey )
    ? < at 0 { ^ } {}
    : ( Vec ( Shared RelayEntry ) ) same ( __rooms_in . rs clients at )
    : ~ i k 0
    ~ < k ( vec_len [( Shared RelayEntry )] same ) {
        ? == . ( __relay_ent ( vec_at [( Shared RelayEntry )] same k ) ) id . me id {
            : ?( Shared RelayEntry ) _gone ( vec_remove [( Shared RelayEntry )] same k )
            ( __rooms_left . rs clients at )
            ^
        } {}
        = k + k 1
    }
}

// The live connection registered longest under `pk`.
@ __relay_find * RelayServerImpl rs ( Vec u ) pk → ?( Shared RelayEntry ) {
    : i at ( __rooms_find . rs clients pk )
    ? >= at 0 {
        : ( Vec ( Shared RelayEntry ) ) same ( __rooms_in . rs clients at )
        ~ e same {
            ? == 1 ( atomic_load . ( __relay_ent e ) live ) { ^ @ ?( Shared RelayEntry ) { T ( shared_clone [RelayEntry] e ) } } {}
        }
    } {}
    ^ @ ?( Shared RelayEntry ) { F }
}

// Which of its groups the group numbered `at` is for this connection, or -1.
@ __relay_which * RelayEntry me i at → i {
    : ~ i k - ( vec_len [i] . me groups ) 1
    ~ && >= k 0 != at ( vec_at [i] . me groups k ) { = k - k 1 }
    ^ k
}

// F when it is one group too many for this connection.
@ __relay_group_join * RelayServerImpl rs ( Shared RelayEntry ) e ( Vec u ) gid → b {
    : *RelayEntry me ( __relay_ent e )
    : i there ( __rooms_find . rs groups gid )
    ? && >= there 0 >= ( __relay_which me there ) 0 { ^ T } {}
    ? >= ( vec_len [i] . me groups ) RELAY_MAX_GROUPS { ^ F } {}
    : i at ( __rooms_open . rs groups gid )
    : ( Vec ( Shared RelayEntry ) ) members ( __rooms_in . rs groups at )
    ( vec_push [i] . me groups at )
    ( vec_push [i] . me places ( vec_len [( Shared RelayEntry )] members ) )
    ( vec_push [( Shared RelayEntry )] members ( shared_clone [RelayEntry] e ) )
    ^ T
}

// Out of its group `k`. The group's last member takes the place, and is told;
// so does the last of the connection's groups.
@ __relay_group_part * RelayServerImpl rs * RelayEntry me i k → v {
    : i at ( vec_at [i] . me groups k )
    : i place ( vec_at [i] . me places k )
    : ( Vec ( Shared RelayEntry ) ) members ( __rooms_in . rs groups at )
    ?? ( vec_pop [( Shared RelayEntry )] members ) {
        T other → {
            ? < place ( vec_len [( Shared RelayEntry )] members ) {
                ( vec_put [i] . ( __relay_ent other ) places ( __relay_which ( __relay_ent other ) at ) place )
                ( vec_put [( Shared RelayEntry )] members place other )
            } {}
        }
        F → {}
    }
    : i last - ( vec_len [i] . me groups ) 1
    ( vec_put [i] . me groups k ( vec_at [i] . me groups last ) )
    ( vec_put [i] . me places k ( vec_at [i] . me places last ) )
    : ?i _g ( vec_pop [i] . me groups )
    : ?i _p ( vec_pop [i] . me places )
    ( __rooms_left . rs groups at )
}

@ __relay_group_leave * RelayServerImpl rs ( Shared RelayEntry ) e ( Vec u ) gid → v {
    : *RelayEntry me ( __relay_ent e )
    : i at ( __rooms_find . rs groups gid )
    ? < at 0 { ^ } {}
    : i k ( __relay_which me at )
    ? >= k 0 { ( __relay_group_part rs me k ) } {}
}

// The payload from byte `from` of `body` on, as a DELIVER from `src`. None
// when no peer would take the frame (a GSEND with a short group id has room
// for a payload that is longer than a DELIVER may be).
@ __relay_deliver ( Vec u ) src ( Vec u ) body i from → ?RelayOut {
    : i n - ( vec_len [u] body ) from
    ? | < n 0 > + ( vec_len [u] src ) n ( _relay_max ) { ^ @ ?RelayOut { F } } {}
    : ( Vec u ) f ( vec_with_cap [u] + + 5 ( vec_len [u] src ) n )
    ( vec_push [u] f # u ( relay_del ) )
    ( bytes_push_u32_be f # u32 + ( vec_len [u] src ) n )
    ( vec_extend [u] f src )
    ( vec_extend_range [u] f body from n )
    ^ @ ?RelayOut { T @ RelayOut { ( shared_new [RelayBytes] @ RelayBytes { f } ) } }
}

@ __relay_out_bytes RelayOut o → ( Vec u ) { ^ . ( shared_ptr [RelayBytes] . o frame ) bytes }

// What a queued frame counts for: its bytes, and the place it takes.
@ __relay_cost RelayOut o → i { ^ + 256 ( vec_len [u] ( __relay_out_bytes o ) ) }

// Queue a frame for a destination conn. Never blocks and never writes:
// the destination's writer fiber does the I/O, so a slow receiver cannot
// stall the sender's read loop, and frames to one conn stay whole and in
// order. A frame for a conn that has since gone, or whose queue is full, is
// dropped.
@ __relay_enqueue * RelayEntry de RelayOut o → v {
    ? == 0 ( atomic_load . de live ) { ^ } {}
    : i cost ( __relay_cost o )
    ? > + cost ( atomic_add . de queued cost ) RELAY_MAX_QUEUED {
        ( atomic_sub . de queued cost )
        ^
    } {}
    ( chan_send [RelayOut] . de outq @ RelayOut { ( shared_clone [RelayBytes] . o frame ) } )
}

// The one writer of a registered conn: drains its queue onto the socket
// until the reader side closes the queue, then closes the conn. After a
// failed write the conn is marked gone and the rest of the queue is
// discarded (the reader sees the close and ends the session).
@ __relay_writer * RelayEntry de → v {
    : ~ b more T
    ~ more {
        ?? ( chan_recv [RelayOut] . de outq ) {
            T o → {
                ? == 1 ( atomic_load . de live ) {
                    ?? ( tcp_write_all . de conn ( __relay_out_bytes o ) ) {
                        T _ → {}
                        F _ → ( atomic_store . de live 0 )
                    }
                } {}
                ( atomic_sub . de queued ( __relay_cost o ) )
            }
            F → { = more F }
        }
    }
    ( tcp_close_conn . de conn )
}

// The first REGISTER of a connection: its entry, and its writer's start.
@ __relay_register * RelayServerImpl rs TcpConn c ( Vec u ) pk → ?( Shared RelayEntry ) {
    ( mutex_lock . rs tlock )
    ? >= . rs nclients RELAY_MAX_CLIENTS { ( mutex_unlock . rs tlock ) ^ @ ?( Shared RelayEntry ) { F } } {}
    = . rs next_id + . rs next_id 1
    : ( Shared RelayEntry ) e ( shared_new [RelayEntry] @ RelayEntry {
        . rs next_id ( vec_new [u] ) c ( atomic_new 1 ) ( chan_new [RelayOut] ) ( atomic_new 0 ) ( vec_new [i] ) ( vec_new [i] ) } )
    : b ok ( __relay_bind rs e pk )
    ? ok { = . rs nclients + . rs nclients 1 } {}
    ( mutex_unlock . rs tlock )
    ? ! ok { ^ @ ?( Shared RelayEntry ) { F } } {}
    : ( Shared RelayEntry ) mine ( shared_clone [RelayEntry] e )
    ( spawn \ → v { ( __relay_writer ( __relay_ent mine ) ) } )
    ^ @ ?( Shared RelayEntry ) { T e }
}

// Another REGISTER on the same connection renames it: a second entry would
// mean a second writer on the same socket.
@ __relay_rename * RelayServerImpl rs ( Shared RelayEntry ) e ( Vec u ) pk → b {
    ( mutex_lock . rs tlock )
    ( __relay_unbind rs e )
    : b ok ( __relay_bind rs e pk )
    ( mutex_unlock . rs tlock )
    ^ ok
}

// The connection has ended: out of every table.
@ __relay_retire * RelayServerImpl rs ( Shared RelayEntry ) e → v {
    : *RelayEntry me ( __relay_ent e )
    ( atomic_store . me live 0 )
    ( mutex_lock . rs tlock )
    ( __relay_unbind rs e )
    ~ > ( vec_len [i] . me groups ) 0 { ( __relay_group_part rs me - ( vec_len [i] . me groups ) 1 ) }
    = . rs nclients - . rs nclients 1
    ( mutex_unlock . rs tlock )
    ? == 1 ( atomic_load . rs verbose ) { ( __relay_log `-` . me pubkey ) } {}
    // The writer drains what is queued, then closes the conn.
    ( chan_close [RelayOut] . me outq )
}

// One frame of a registered connection. F ends the session.
@ __relay_serve * RelayServerImpl rs ( Shared RelayEntry ) e RelayFrame f → b {
    : *RelayEntry me ( __relay_ent e )
    : i ft . f ftype
    ? == ft ( relay_reg ) { ^ & == RELAY_PK_LEN ( vec_len [u] . f body ) ( __relay_rename rs e . f body ) } {}
    ? == ft ( relay_fwd ) {
        ?? ( __relay_deliver . me pubkey . f body RELAY_PK_LEN ) {
            T out → {
                : ( Vec u ) dst ( relay_body_pk . f body )
                ( mutex_lock . rs tlock )
                : ?( Shared RelayEntry ) to ( __relay_find rs dst )
                ( mutex_unlock . rs tlock )
                ?? to { T de → ( __relay_enqueue ( __relay_ent de ) out ) F → {} }
            }
            F → {}
        }
        ^ T
    } {}
    ? | == ft ( relay_gjoin ) == ft ( relay_gleave ) {
        ? > ( vec_len [u] . f body ) RELAY_MAX_GID { ^ F } {}
        ( mutex_lock . rs tlock )
        : ~ b ok T
        ? == ft ( relay_gjoin ) { = ok ( __relay_group_join rs e . f body ) } { ( __relay_group_leave rs e . f body ) }
        ( mutex_unlock . rs tlock )
        ^ ok
    } {}
    ? == ft ( relay_gsend ) {
        // To every live member but the sender, one frame shared by all.
        : ( Vec u ) gid ( relay_gsend_gid . f body )
        ?? ( __relay_deliver . me pubkey . f body + 2 ( vec_len [u] gid ) ) {
            T out → {
                ( mutex_lock . rs tlock )
                : i at ( __rooms_find . rs groups gid )
                ? >= at 0 {
                    : ( Vec ( Shared RelayEntry ) ) members ( __rooms_in . rs groups at )
                    ~ de members { ? != . ( __relay_ent de ) id . me id { ( __relay_enqueue ( __relay_ent de ) out ) } {} }
                } {}
                ( mutex_unlock . rs tlock )
            }
            F → {}
        }
    } {}
    ^ T
}

// One connection's reader. The conn is written only by its writer fiber,
// started at registration, which also closes it. A conn that never
// registered has no writer and is closed here; what it sends before its
// REGISTER goes nowhere.
@ __relay_handle_conn * RelayServerImpl rs TcpConn c → v {
    ~ T {
        ?? ( relay_read_frame c ) {
            T f → {
                ? == . f ftype ( relay_reg ) {
                    ? != RELAY_PK_LEN ( vec_len [u] . f body ) { ( tcp_close_conn c ) ^ } {}
                    ?? ( __relay_register rs c . f body ) {
                        T e → {
                            ? == 1 ( atomic_load . rs verbose ) { ( __relay_log `+` . f body ) } {}
                            ( __relay_session rs e )
                            ^
                        }
                        F → { ( tcp_close_conn c ) ^ }
                    }
                } {}
            }
            F → { ( tcp_close_conn c ) ^ }
        }
    }
}

@ __relay_session * RelayServerImpl rs ( Shared RelayEntry ) e → v {
    : ~ b more T
    ~ more {
        = more ?? ( relay_read_frame . ( __relay_ent e ) conn ) { T f → ( __relay_serve rs e f ) F → F }
    }
    ( __relay_retire rs e )
}

@ __relay_accept_loop * RelayServerImpl rs → v {
    : TcpListener lst . rs lst
    : ~ b done F
    ~ ! done {
        : !TcpConn NetErr cr ( tcp_accept lst )
        ?? cr {
            T c → { ( spawn \ → v { ( __relay_handle_conn rs c ) } ) }
            F e → { = done T }
        }
    }
}

// Run the relay: one accept fiber, a handler fiber per connection. Blocks
// in runtime_run until the listener is closed (relay_server_stop) and every
// in-flight conn fiber drains.
@ relay_server_run RelayServer rs__h → v {
    : *RelayServerImpl rs ( __RelayServer_ptr rs__h )
    ( tcp_listener_retain . rs lst )
    : ( @ v ) accept_fiber \ → v { ( __relay_accept_loop rs ) }
    ( spawn accept_fiber )
    ( runtime_run )
    ( tcp_listener_release . rs lst )
}

@ relay_server_stop RelayServer rs__h → v {
    : *RelayServerImpl rs ( __RelayServer_ptr rs__h )
    ( tcp_close_listener . rs lst )
}

// Let go of `rs` now rather than at the end of its owner's scope.
@ relay_server_free sink RelayServer rs → v {}

// ════════════════════════════════════════════════════════════════
// Relay CLIENT — dial, register, send/recv opaque datagrams.
// ════════════════════════════════════════════════════════════════

: RelayClient {
    TcpConn conn
}

: RelayMsg {
    ( Vec u ) src
    ( Vec u ) payload
}

// Let go of `m` now rather than at the end of its owner's scope.
@ relay_msg_free sink RelayMsg m → v {}

@ relay_dial s host i port → !RelayClient NetErr {
    : i raw ( nurl_tcp_connect host port )
    ? == raw 0 { ^ @ !RelayClient NetErr { F # NetErr NetOther } } {}
    : i ek ( nurl_tcp_err_kind raw )
    ? != ek 0 {
        ( nurl_tcp_close raw )
        ^ @ !RelayClient NetErr { F ( _net_err_of ek ) }
    } {}
    : TcpConn c ( tcp_conn_adopt raw )
    ^ @ !RelayClient NetErr { T @ RelayClient { c } }
}

@ relay_register RelayClient rc ( Vec u ) pubkey → !v NetErr {
    : ( Vec u ) f ( relay_build_register pubkey )
    : !v NetErr r ( tcp_write_all . rc conn f )
    ^ r
}

@ relay_send RelayClient rc ( Vec u ) dest_pk ( Vec u ) payload → !v NetErr {
    : ( Vec u ) f ( relay_build_forward dest_pk payload )
    : !v NetErr r ( tcp_write_all . rc conn f )
    ^ r
}

// Join / leave a 32-byte group on the relay (server fans GSEND to members).
@ relay_group_join RelayClient rc ( Vec u ) group_id → !v NetErr {
    : ( Vec u ) f ( relay_build_group_join group_id )
    : !v NetErr r ( tcp_write_all . rc conn f )
    ^ r
}

@ relay_group_leave RelayClient rc ( Vec u ) group_id → !v NetErr {
    : ( Vec u ) f ( relay_build_group_leave group_id )
    : !v NetErr r ( tcp_write_all . rc conn f )
    ^ r
}

// Broadcast an opaque payload to every other member of a group. One uplink
// frame; the relay fans it out. Payload is whatever the app sends — a
// distributed-compute task or an Opus audio packet (E2E group-key encrypted).
@ relay_broadcast RelayClient rc ( Vec u ) group_id ( Vec u ) payload → !v NetErr {
    : ( Vec u ) f ( relay_build_group_send group_id payload )
    : !v NetErr r ( tcp_write_all . rc conn f )
    ^ r
}

@ relay_keepalive RelayClient rc → !v NetErr {
    : ( Vec u ) f ( relay_build_keepalive )
    : !v NetErr r ( tcp_write_all . rc conn f )
    ^ r
}

// Block until a DELIVER frame arrives; returns its {src_pubkey, payload}.
// Non-DELIVER frames (keepalive echoes) are skipped. None on disconnect.
@ relay_recv RelayClient rc → ?RelayMsg {
    : ~ ? RelayMsg out @ ?RelayMsg { F # RelayMsg 0 }
    : ~ b done F
    ~ ! done {
        : ?RelayFrame fr ( relay_read_frame . rc conn )
        ?? fr {
            T f → {
                ? == . f ftype ( relay_del ) {
                    : ( Vec u ) src ( relay_body_pk . f body )
                    : ( Vec u ) pl ( relay_body_payload . f body )
                    = out @ ?RelayMsg { T @ RelayMsg { src pl } }
                    = done T
                } {}
            }
            F → { = done T }
        }
    }
    ^ out
}

@ relay_set_timeout RelayClient rc i ms → v { ( tcp_set_timeout . rc conn ms ) }

@ relay_close RelayClient rc → v { ( tcp_close_conn . rc conn ) }
