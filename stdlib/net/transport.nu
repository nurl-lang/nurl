// stdlib/net/transport.nu — the flat pubkey-addressed overlay (§7.4 Phase 4).
//
// THE SEAM. Everything above (SWIM, dchannel, cluster-RPC, a group-audio
// app) addresses peers by their static public key and calls:
//
//     transport_send(t, peer_pubkey, payload)     unicast
//     transport_broadcast(t, group_id, payload)   broadcast to a group
//     transport_recv(t, max) → (src_pubkey, payload)
//
// …with no knowledge of NAT, relays, endpoints, or roaming. The payload is
// arbitrary opaque bytes — a distributed-compute task or an Opus audio
// packet — already E2E-encrypted by the layers below.
//
// Underneath, each peer rides one of two legs:
//   • DIRECT  — net/securedgram (encrypted UDP, roams across wifi↔cellular;
//               chunks big messages itself, so the two legs carry the same
//               16 MiB payloads — the MTU no longer picks the leg)
//   • RELAY   — net/relay (DERP-style dumb forwarder, opaque by pubkey)
//
// PATH POLICY (per peer): start RELAYED for instant connectivity, try a
// direct path in the background (hole punch + securedgram handshake), PROMOTE
// to direct the moment direct data arrives, and DEMOTE back to relay if the
// direct path goes quiet for too long (a mobile path dropped). That policy is
// a pure state machine (transport_note_direct / transport_tick / transport_pick)
// — deterministically testable — and the I/O wrappers just dispatch on it.
//
// Broadcast uses the relay's group multicast (one uplink → N downlinks), the
// bandwidth shape group audio needs.
//
// A Transport is a handle: every copy (a job node's, a membership loop's) is
// the same transport, and its last owner releases it — transport_free is an
// early release, optional. It owns the legs it was opened over (taken by
// `sink` in transport_open): its last owner's drop releases them. A leg's
// connection closes when its last share goes, so one the caller still
// shares (a copy of the leg, or of its connection) stays open.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/crypto.nu`
$ `stdlib/net/securedgram.nu`
$ `stdlib/net/relay.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`

// ── path modes ───────────────────────────────────────────────────
@ mode_none → i { ^ 0 }

@ mode_relay → i { ^ 1 }

@ mode_direct → i { ^ 2 }

@ __tcpy ( Vec u ) v → ( Vec u ) {
    : ( Vec u ) o ( vec_with_cap [u] ( vec_len [u] v ) )
    ( vec_extend [u] o v )
    ^ o
}

// ── per-peer path state ──────────────────────────────────────────

: PeerPath {
    ( Vec u ) pubkey
    i mode  // 0 none, 1 relay, 2 direct
    i direct_known  // 1 once a direct session has delivered data
    i idle  // consecutive direct-idle ticks
}

// ── pure path-policy state machine (deterministically testable) ──

// A direct datagram from this peer arrived → promote to direct, reset idle.
@ transport_note_direct inout PeerPath pp → v {
    = . pp direct_known 1
    = . pp mode 2
    = . pp idle 0
}

// One policy tick. `saw_direct` = 1 if direct traffic was seen since the last
// tick. After `idle_limit` silent ticks on a direct path, demote to relay —
// the direct (often mobile) path has gone quiet; relay re-establishes reach.
@ transport_tick inout PeerPath pp i saw_direct i idle_limit → v {
    ? == . pp mode 2 {
        ? == saw_direct 1 { = . pp idle 0 } {
            = . pp idle + . pp idle 1
            ? >= . pp idle idle_limit {
                = . pp mode 1
                = . pp direct_known 0
                = . pp idle 0
            } {}
        }
    } {}
}

// Which leg to send on right now (given whether a relay is configured).
@ transport_pick PeerPath pp i has_relay → i {
    ? == . pp mode 2 { ^ 2 } {}
    ? == has_relay 1 { ^ 1 } {}
    ^ 0
}

// A peer's path state as it starts: on the relay leg when there is one.
@ peer_path_new ( Vec u ) pubkey i mode → PeerPath {
    ^ @ PeerPath { ( __tcpy pubkey ) mode 0 0 }
}

// ── transport handle ─────────────────────────────────────────────

// The direct leg (a SecureNode, none for a relay-only peer), the relay leg
// (none for a direct-only one), and each peer's path state.
: TransportImpl {
    ? SecureNode node
    ? RelayClient relay
    ( Vec PeerPath ) peers
    ( HashMap ( Vec u ) i ) places  // where each peer is among them, by pubkey
}

// A Transport is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: Transport { ( Shared TransportImpl ) ctl }

@ Transport_share Transport h → Transport { ^ @ Transport { ( shared_clone [TransportImpl] . h ctl ) } }

@ Transport_drop sink Transport h → v {}

@ __Transport_ptr Transport h → *TransportImpl { ^ ( shared_ptr [TransportImpl] . h ctl ) }

: TransportMsg {
    ( Vec u ) src
    ( Vec u ) payload
}

// Let go of `m` now rather than at the end of its owner's scope.
@ transport_msg_free sink TransportMsg m → v {}

// Open over the legs given: a direct one (`node`), a relay one (`relay`),
// either of them none. The transport takes each leg over: a leg's handle
// is one state changed in place with no lock (a TcpConn, a socket), so a
// copy the caller kept would be a second owner the transport's thread
// crossings refuse (docs/MEMORY.md 6.5). Its drop closes the legs.
@ transport_open sink ? SecureNode node sink ? RelayClient relay → Transport {
    ^ @ Transport { ( shared_new [TransportImpl] @ TransportImpl { node relay ( vec_new [PeerPath] ) ( map_new [( Vec u ) i] ) } ) }
}

// Open over the relay leg alone (no direct UDP path), taking it over.
@ transport_open_relay sink RelayClient relay → Transport {
    ^ ( transport_open @ ?SecureNode { F } @ ?RelayClient { T relay } )
}

// No transport: for a node whose messages ride another bus (dist/sim's
// simulator, an offline test) and which never sends through this one. It
// has no leg: every send through it reports an error.
@ transport_none → Transport {
    ^ ( transport_open @ ?SecureNode { F } @ ?RelayClient { F } )
}

// 1 when the transport has a relay leg.
@ __tp_has_relay ? RelayClient relay → i { ^ ?? relay { T _r → 1 F → 0 } }

// The index of the peer with public key `pk` in `peers`, -1 for none.
@ __tp_hash ( Vec u ) pk → i { ^ ( hash_untrusted_bytes ( slice_from_vec [u] pk ) ) }

@ __tp_find * TransportImpl t ( Vec u ) pk → i {
    ^ ?? ( map_get [( Vec u ) i] . t places pk \ ( Vec u ) k → i { ^ ( __tp_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } ) {
        T at → at
        F → -1
    }
}

// Register a peer; it starts on the relay leg (or none if no relay).
@ transport_add_peer Transport t__h ( Vec u ) pubkey → v {
    : *TransportImpl t ( __Transport_ptr t__h )
    ? >= ( __tp_find t pubkey ) 0 { ^ v } {}
    : ?i _none ( map_set [( Vec u ) i] . t places ( vec_clone [u] pubkey ) ( vec_len [PeerPath] . t peers ) \ ( Vec u ) k → i { ^ ( __tp_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } )
    ( vec_push [PeerPath] . t peers ( peer_path_new pubkey ( __tp_has_relay . t relay ) ) )
}

// Begin a direct path to a peer at a known endpoint (e.g. a candidate from
// the rendezvous service): register it with securedgram and start the
// handshake. Stays on relay until the first direct datagram promotes it.
@ transport_try_direct Transport t__h ( Vec u ) pubkey s host i port → !v NetErr {
    : *TransportImpl t ( __Transport_ptr t__h )
    ?? . t node {
        T node → {
            ( securedgram_add_peer node pubkey host port )
            ^ ( securedgram_connect node pubkey )
        }
        F → { ^ @ !v NetErr { F # NetErr NetOther } }
    }
}

// Send an opaque payload to a peer over whichever leg is currently chosen.
@ transport_send Transport t__h ( Vec u ) pubkey ( Vec u ) payload → !v NetErr {
    : *TransportImpl t ( __Transport_ptr t__h )
    : i hr ( __tp_has_relay . t relay )
    : i k ( __tp_find t pubkey )
    // Unknown peer: no direct path is known (it was never added / no
    // candidate), so reach it over the relay if one is configured. The seam's
    // contract is "address ANY pubkey" — requiring transport_add_peer first
    // would break sending to a peer learned at runtime (e.g. a job submitter
    // replying to a result, or dispatch to a key's current owner).
    : ~ i leg ? < k 0 ? == hr 1 1 0 ?? ( vec_get [PeerPath] . t peers k ) { T p → ( transport_pick p hr ) F → 0 }
    // SIZE picks the leg too, not just liveness. The direct leg is
    // datagrams with no retransmission: it chunks under the MTU, but
    // one lost chunk loses the message, so past securedgram_max_msg a
    // direct send is a bad bet the relay leg (TCP — segmentation and
    // retransmission included) simply does not make. Routing it there
    // is a decision, not a failure; with no relay the direct leg still
    // gets the attempt and refuses it honestly.
    ? & & == leg 2 == hr 1
    > ( vec_len [u] payload ) ( securedgram_max_msg ) { = leg 1 } {}
    ? == leg 2 {
        ?? . t node {
            T node → { ^ ( securedgram_send node pubkey payload ) }
            F → {}
        }
    } {}
    ? == leg 1 {
        ?? . t relay {
            T r → { ^ ( relay_send r pubkey payload ) }
            F → {}
        }
    } {}
    ^ @ !v NetErr { F # NetErr NetOther }
}

// Broadcast to a group via the relay's multicast fanout (one uplink → N).
@ transport_broadcast Transport t__h ( Vec u ) group_id ( Vec u ) payload → !v NetErr {
    : *TransportImpl t ( __Transport_ptr t__h )
    ?? . t relay {
        T r → { ^ ( relay_broadcast r group_id payload ) }
        F → { ^ @ !v NetErr { F # NetErr NetOther } }
    }
}

// Join / leave a multicast group on the relay.
@ transport_group_join Transport t__h ( Vec u ) group_id → !v NetErr {
    : *TransportImpl t ( __Transport_ptr t__h )
    ?? . t relay {
        T r → { ^ ( relay_group_join r group_id ) }
        F → { ^ @ !v NetErr { F # NetErr NetOther } }
    }
}

@ transport_group_leave Transport t__h ( Vec u ) group_id → !v NetErr {
    : *TransportImpl t ( __Transport_ptr t__h )
    ?? . t relay {
        T r → { ^ ( relay_group_leave r group_id ) }
        F → { ^ @ !v NetErr { F # NetErr NetOther } }
    }
}

// Receive one message, polling the direct leg first (promoting the peer's
// path on direct data) then the relay leg. None if neither had a message
// this round — callers loop.
@ transport_recv Transport t__h i max → ?TransportMsg {
    : *TransportImpl t ( __Transport_ptr t__h )
    ?? . t node {
        T node → {
            ?? ( securedgram_recv node max ) {
                T rd → {
                    : i k ( __tp_find t . rd peer_pubkey )
                    ? >= k 0 { : b _u ( vec_update [PeerPath] . t peers k \ inout PeerPath p → v { ( transport_note_direct p ) } ) } {}
                    ^ @ ?TransportMsg { T @ TransportMsg { ( __tcpy . rd peer_pubkey ) ( __tcpy . rd data ) } }
                }
                F → {}
            }
        }
        F → {}
    }
    ?? . t relay {
        T r → {
            ?? ( relay_recv r ) {
                T rm → { ^ @ ?TransportMsg { T @ TransportMsg { ( __tcpy . rm src ) ( __tcpy . rm payload ) } } }
                F → {}
            }
        }
        F → {}
    }
    ^ @ ?TransportMsg { F }
}

// Let go of `t` now rather than at the end of its owner's scope.
@ transport_free sink Transport t → v {}
