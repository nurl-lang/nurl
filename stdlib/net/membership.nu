// stdlib/net/membership.nu — pubkey-keyed SWIM membership for the overlay
// (§7.4 Phase 5). The §7.2 std/swim runs over raw UDP and keys members by
// host:port; over net/transport a member is a STATIC PUBLIC KEY whose
// endpoint roams, so this is a parallel membership layer keyed by pubkey and
// hardened for mobile/NAT links with the std/lifeguard mechanisms:
//
//   • suspect → dead uses a Lifeguard confirmation-scaled suspicion timeout
//     (lone suspicions wait long — a roaming blip — corroborated ones
//     converge fast), and that timeout is further scaled by this node's
//     Local Health Multiplier (a node on a bad link is slower to declare
//     anyone dead, killing false positives).
//
// This module is the membership STATE MACHINE + gossip wire codec, both pure
// and time-injected (every time-dependent call takes now_ns) → fully
// deterministic and offline-testable. The transport-driven probe loop
// (ping / ack / ping-req over net/transport) wires these onto the overlay
// and is exercised with the sim-NAT harness.
//
// A PkMemberTable is a handle: every copy (a failure detector's, a
// heartbeat loop's) is the same table, and its last owner releases it —
// pktable_free is an early release, optional. Members are PkMember values:
// the table keeps its own in a ( Vec PkMember ), and everything it hands out
// (pktable_gossip, pktable_sweep, pktable_pick_relays, pktable_self_fact) is
// an owned copy, as is a decoded PkMsg's gossip — dropping the Vec (or the
// PkMsg) releases them; pkmsg_free is an early release, optional.
//
// The table is one thread's: its state is changed in place with no lock, so
// a copy of the handle never goes to another thread. What another thread
// may need — this node's own liveness, to announce it from a heartbeat
// thread (dist/heartbeat.nu) — is pktable_liveness: a copy of the self
// pubkey and the table's incarnation counter, an Atomic every copy of which
// is the same word, so the data plane refutes and the heartbeat reads with
// no lock between them.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/std/lifeguard.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/core/marker.nu`

// ── member state ─────────────────────────────────────────────────
@ pk_alive → i { ^ 0 }

@ pk_suspect → i { ^ 1 }

@ pk_dead → i { ^ 2 }

: PkMember {
    ( Vec u ) pubkey
    i state  // 0 alive, 1 suspect, 2 dead
    i incarnation
    i last_ns  // last time we heard about this member (mono ns)
    i susp_start_ns  // when suspicion began (state == suspect)
    i susp_confirms  // independent suspicion confirmations
}

// A member fact as gossip carries it: pubkey (copied), state, incarnation.
@ __pk_fact ( Vec u ) pk i st i inc → PkMember { ^ @ PkMember { ( __pk_cpy pk ) st inc 0 0 0 } }

// An owned copy of a member, every field.
@ __pk_snap * PkMember m → PkMember {
    ^ @ PkMember { ( __pk_cpy . m pubkey ) . m state . m incarnation . m last_ns . m susp_start_ns . m susp_confirms }
}

// The member at index k, in place: a view into the Vec's buffer, valid until
// the Vec grows (never held across a push). k is in range.
@ __pk_at ( Vec PkMember ) v i k → *PkMember { ^ # *PkMember + # i ( vec_data [PkMember] v ) * k Z PkMember }

@ __pk_cpy ( Vec u ) v → ( Vec u ) {
    : ( Vec u ) o ( vec_with_cap [u] ( vec_len [u] v ) )
    ( vec_extend [u] o v )
    ^ o
}

// Members come from other nodes' gossip, and whoever is in the overlay can
// gossip about members nobody has: the table holds PK_MAX_MEMBERS at most. A
// new member takes the place of a dead one then, and is not taken where none
// is dead. A name is a public key; PK_MAX_KEY bytes is the longest taken.
: i PK_MAX_MEMBERS 8192

: i PK_MAX_KEY 64

@ __pk_veq ( Vec u ) a ( Vec u ) b → b {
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

// ── member table ─────────────────────────────────────────────────

: PkMemberTableImpl {
    ( Vec u ) self_pk
    Atomic self_incarnation  // shared with pktable_liveness's holders
    ( Vec PkMember ) members  // excludes self
    ( HashMap ( Vec u ) i ) index  // a member's place in `members`, which it keeps
    ( Vec i ) dead_at  // the places of the dead, and of some who came back
    ( Vec b ) dead_listed  // is a place in `dead_at`
    i gossip_at  // where the next gossip starts
    LocalHealth health
    i suspect_min_ns  // Lifeguard suspicion floor (corroborated)
    i suspect_max_ns  // Lifeguard suspicion ceiling (lone)
    i suspect_k  // confirmations to reach the floor
    i rr  // round-robin probe cursor
}

// A PkMemberTable is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: PkMemberTable { ( Shared PkMemberTableImpl ) ctl }

// Every copy is the same table, changed in place with no lock: a copy
// moved to another thread while another stays here would race it (h319).
// What a thread may have is pktable_liveness.
% NotSend PkMemberTable {}

@ PkMemberTable_share PkMemberTable h → PkMemberTable { ^ @ PkMemberTable { ( shared_clone [PkMemberTableImpl] . h ctl ) } }

@ PkMemberTable_drop sink PkMemberTable h → v {}

@ __PkMemberTable_ptr PkMemberTable h → *PkMemberTableImpl { ^ ( shared_ptr [PkMemberTableImpl] . h ctl ) }

@ pktable_new ( Vec u ) self_pk i suspect_min_ns i suspect_max_ns i suspect_k i lhm_max → PkMemberTable {
    : ( Shared PkMemberTableImpl ) t__box ( shared_zero [PkMemberTableImpl] )
    : *PkMemberTableImpl t ( shared_ptr [PkMemberTableImpl] t__box )
    = . t self_pk ( __pk_cpy self_pk )
    = . t self_incarnation ( atomic_new 0 )
    = . t members ( vec_new [PkMember] )
    = . t index ( map_new [( Vec u ) i] )
    = . t dead_at ( vec_new [i] )
    = . t dead_listed ( vec_new [b] )
    = . t gossip_at 0
    = . t health ( local_health_new lhm_max )
    = . t suspect_min_ns suspect_min_ns
    = . t suspect_max_ns suspect_max_ns
    = . t suspect_k suspect_k
    = . t rr 0
    ^ @ PkMemberTable { t__box }
}

// Let go of `t` now rather than at the end of its owner's scope.
@ pktable_free sink PkMemberTable t → v {}

@ pktable_count PkMemberTable t__h → i {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    ^ ( vec_len [PkMember] . t members )
}

@ lh_value_of PkMemberTable t__h → i {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    ^ ( lh_value . t health )
}

@ __pk_hash ( Vec u ) k → i { ^ ( hash_untrusted_bytes ( slice_from_vec [u] k ) ) }

// Index of the member with pubkey pk, or -1.
@ __pk_find * PkMemberTableImpl t ( Vec u ) pk → i {
    ^ ?? ( map_get [( Vec u ) i] . t index pk \ ( Vec u ) x → i { ^ ( __pk_hash x ) } \ ( Vec u ) x ( Vec u ) y → b { ^ ( __pk_veq x y ) } ) {
        T at → at
        F → -1
    }
}

// The member at `at` is dead: its place may be another's. Listed once, so
// the list is no longer than the table however often one dies.
@ __pk_note_dead * PkMemberTableImpl t i at → v {
    ? ( vec_at [b] . t dead_listed at ) { ^ } {}
    ( vec_set [b] . t dead_listed at T )
    ( vec_push [i] . t dead_at at )
}

// A state changes in one place, which knows the dead.
@ __pk_set_state * PkMemberTableImpl t i at i st → v {
    : *PkMember m ( __pk_at . t members at )
    = . m state st
    ? == st 2 { ( __pk_note_dead t at ) } {}
}

// The place of a dead member, off the list, or -1.
@ __pk_take_dead * PkMemberTableImpl t → i {
    ~ T {
        : i at ?? ( vec_pop [i] . t dead_at ) { T x → x F → { ^ -1 } }
        ( vec_set [b] . t dead_listed at F )
        : *PkMember m ( __pk_at . t members at )
        ? == . m state 2 { ^ at } {}
    }
    ^ -1
}

// Take a member nobody knew. F where the table is full of living ones.
@ __pk_add * PkMemberTableImpl t sink PkMember m → b {
    : i n ( vec_len [PkMember] . t members )
    : ~ i at n
    ? >= n PK_MAX_MEMBERS {
        = at ( __pk_take_dead t )
        ? < at 0 { ^ F } {}
        ( map_remove [( Vec u ) i] . t index . ( __pk_at . t members at ) pubkey
        \ ( Vec u ) x → i { ^ ( __pk_hash x ) } \ ( Vec u ) x ( Vec u ) y → b { ^ ( __pk_veq x y ) } )
    } {}
    : b is_dead == . m state 2
    ( map_set [( Vec u ) i] . t index ( __pk_cpy . m pubkey ) at
    \ ( Vec u ) x → i { ^ ( __pk_hash x ) } \ ( Vec u ) x ( Vec u ) y → b { ^ ( __pk_veq x y ) } )
    ? == at n { ( vec_push [PkMember] . t members m ) ( vec_push [b] . t dead_listed F ) } { ( vec_set [PkMember] . t members at m ) }
    ? is_dead { ( __pk_note_dead t at ) } {}
    ^ T
}

// Look up a member's current state (-1 if unknown / self).
@ pktable_state_of PkMemberTable t__h ( Vec u ) pk → i {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : i idx ( __pk_find t pk )
    ? < idx 0 { ^ - 0 1 } {}
    : *PkMember m ( __pk_at . t members idx )
    ^ . m state
}

// Merge a (gossiped or observed) member fact with SWIM precedence:
//   * a strictly higher incarnation always wins (and resets suspicion);
//   * at equal incarnation, a WORSE state wins (alive < suspect < dead).
// Self facts are ignored here (handled via refutation), and so is a state
// that is none of the three. Returns T if changed.
@ pktable_apply PkMemberTable t__h ( Vec u ) pk i nst i inc i now_ns → b {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    ? | ( __pk_veq pk . t self_pk ) | < nst 0 > nst 2 { ^ F } {}
    : i idx ( __pk_find t pk )
    ? < idx 0 {
        ? > ( vec_len [u] pk ) PK_MAX_KEY { ^ F } {}
        : i susp ? == nst 1 now_ns 0
        ^ ( __pk_add t @ PkMember { ( __pk_cpy pk ) nst inc now_ns susp 0 } )
    } {}
    : *PkMember m ( __pk_at . t members idx )
    : ~ b changed F
    ? > inc . m incarnation {
        = . m incarnation inc
        ( __pk_set_state t idx nst )
        = . m last_ns now_ns
        ? == nst 1 { = . m susp_start_ns now_ns = . m susp_confirms 0 } { = . m susp_start_ns 0 = . m susp_confirms 0 }
        = changed T
    } {
        ? & == inc . m incarnation > nst . m state {
            ( __pk_set_state t idx nst )
            = . m last_ns now_ns
            ? == nst 1 { = . m susp_start_ns now_ns = . m susp_confirms 0 } {}
            = changed T
        } {}
    }
    ^ changed
}

// Begin suspecting an alive member (e.g. a probe went unanswered).
@ pktable_suspect PkMemberTable t__h ( Vec u ) pk i now_ns → b {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : i idx ( __pk_find t pk )
    ? < idx 0 { ^ F } {}
    : *PkMember m ( __pk_at . t members idx )
    ? == . m state 0 {
        ( __pk_set_state t idx 1 )
        = . m susp_start_ns now_ns
        = . m susp_confirms 0
        ^ T
    } {}
    ^ F
}

// Another node independently confirms a suspicion → converge to dead faster.
@ pktable_confirm_suspect PkMemberTable t__h ( Vec u ) pk → b {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : i idx ( __pk_find t pk )
    ? < idx 0 { ^ F } {}
    : *PkMember m ( __pk_at . t members idx )
    ? == . m state 1 {
        ? < . m susp_confirms . t suspect_k { = . m susp_confirms + . m susp_confirms 1 } {}
        ^ T
    } {}
    ^ F
}

// Refute a suspicion locally (we heard from the member). Returns to alive.
@ pktable_alive PkMemberTable t__h ( Vec u ) pk i inc i now_ns → b {
    ^ ( pktable_apply t__h pk ( pk_alive ) inc now_ns )
}

// A first-hand observation that a member is alive (we got a direct ack from
// it). Authoritative for suspect→alive locally without needing a higher
// incarnation; does NOT revive a dead member (that requires gossip carrying
// a higher incarnation). Returns T if the member was revived from suspect.
@ pktable_observe_alive PkMemberTable t__h ( Vec u ) pk i now_ns → b {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : i idx ( __pk_find t pk )
    ? < idx 0 { ^ F } {}
    : *PkMember m ( __pk_at . t members idx )
    = . m last_ns now_ns
    ? == . m state 1 {
        ( __pk_set_state t idx 0 )
        = . m susp_start_ns 0
        = . m susp_confirms 0
        ^ T
    } {}
    ^ F
}

// ── self liveness & refutation (§7.5 Phase 10) ──────────────────
// The non-obvious mobile/compute failure mode: a CPU-bound node misses pings,
// a peer suspects it, and the node doing real work gets ejected. Lifeguard's
// LHM protects the ACCUSER; these protect the busy ACCUSED. (Caveat per
// ASYNC.md: NURL fibers are cooperative — a handler that NEVER yields cannot
// run the heartbeat at all; the executor must yield between tasks. What this
// guarantees is that a node which yields even occasionally always wins back
// its liveness against a stale suspicion.)

@ pktable_self_incarnation PkMemberTable t__h → i {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    ^ ( atomic_load . t self_incarnation )
}

// Refute a suspicion of THIS node: bump our incarnation past `observed_inc`
// so the Alive fact our next heartbeat carries strictly outranks the stale
// Suspect/Dead and reinstates us everywhere. T if a bump happened. (One
// atomic max: a heartbeat thread reading the counter sees the old value or
// the new one.)
@ pktable_refute PkMemberTable t__h i observed_inc → b {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    ^ <= ( atomic_max . t self_incarnation + observed_inc 1 ) observed_inc
}

// Proactive "alive-but-busy" heartbeat fact: an Alive self-fact at our
// current incarnation, to gossip so peers refresh our liveness without
// probing us (and, after a refute, to carry the higher incarnation that wins
// us back). An owned PkMember.
@ pktable_self_fact PkMemberTable t__h → PkMember {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    ^ ( __pk_fact . t self_pk ( pk_alive ) ( atomic_load . t self_incarnation ) )
}

// This node's liveness, apart from the table: what a thread that announces
// the node alive needs and nothing else. `pubkey` is an owned copy;
// `incarnation` is the table's own counter (every copy of an Atomic is the
// same word), so it follows every refute. Both may cross to another thread
// — the table itself stays with its owner.
: PkLiveness {
    ( Vec u ) pubkey
    Atomic incarnation
}

@ pktable_liveness PkMemberTable t__h → PkLiveness {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    ^ @ PkLiveness { ( __pk_cpy . t self_pk ) ( Atomic_share . t self_incarnation ) }
}

// The Alive self-fact at the current incarnation, as pktable_self_fact
// gives it. An owned PkMember.
@ pk_liveness_fact PkLiveness l → PkMember {
    ^ ( __pk_fact . l pubkey ( pk_alive ) ( atomic_load . l incarnation ) )
}

// The effective suspicion deadline for a member, with the Lifeguard
// confirmation scaling AND this node's local-health scaling applied.
@ __pk_suspicion * PkMemberTableImpl t * PkMember m → Suspicion {
    : i smin ( lh_scale . t health . t suspect_min_ns )
    : i smax ( lh_scale . t health . t suspect_max_ns )
    : Suspicion s ( suspicion_new smin smax . t suspect_k . m susp_start_ns )
    : ~ Suspicion sc s
    : ~ i c 0
    ~ < c . m susp_confirms { = sc ( suspicion_confirm sc ) = c + c 1 }
    ^ sc
}

// Promote any suspected member whose suspicion has expired to dead. Returns
// the newly-dead members as owned copies (pubkey / incarnation / …).
@ pktable_sweep PkMemberTable t__h i now_ns → ( Vec PkMember ) {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : ( Vec PkMember ) dead ( vec_new [PkMember] )
    : i n ( vec_len [PkMember] . t members )
    : ~ i k 0
    ~ < k n {
        : *PkMember m ( __pk_at . t members k )
        ? == . m state 1 {
            : Suspicion s ( __pk_suspicion t m )
            ? ( suspicion_expired s now_ns ) {
                ( __pk_set_state t k 2 )
                ( vec_push [PkMember] dead ( __pk_snap m ) )
            } {}
        } {}
        = k + k 1
    }
    ^ dead
}

// Let go of pktable_sweep's result now rather than at the end of its
// owner's scope.
@ _pk_dead_free sink ( Vec PkMember ) dead → v {}

// Round-robin pick an alive member to probe (its pubkey, copied). None if no
// alive members. Advances the cursor.
@ pktable_pick_probe PkMemberTable t__h → ?( Vec u ) {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : i n ( vec_len [PkMember] . t members )
    ? == n 0 { ^ @ ?( Vec u ) { F # ( Vec u ) 0 } } {}
    : ~ ? ( Vec u ) out @ ?( Vec u ) { F # ( Vec u ) 0 }
    : ~ b got F
    : ~ i tries 0
    ~ & ! got < tries n {
        : i idx % + . t rr tries n
        : *PkMember m ( __pk_at . t members idx )
        ? == . m state 0 {
            = out @ ?( Vec u ) { T ( __pk_cpy . m pubkey ) }
            = . t rr % + idx 1 n
            = got T
        } {}
        = tries + tries 1
    }
    ^ out
}

// Pick up to k alive members (excluding `exclude`) to relay an indirect
// ping-req through. Returns owned copies.
@ pktable_pick_relays PkMemberTable t__h i k ( Vec u ) exclude → ( Vec PkMember ) {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : ( Vec PkMember ) out ( vec_new [PkMember] )
    : i n ( vec_len [PkMember] . t members )
    : ~ i idx 0
    ~ & < idx n < ( vec_len [PkMember] out ) k {
        : *PkMember m ( __pk_at . t members idx )
        ? & == . m state 0 ! ( __pk_veq . m pubkey exclude ) { ( vec_push [PkMember] out ( __pk_snap m ) ) } {}
        = idx + idx 1
    }
    ^ out
}

// Health hooks: a probe that got an ack rewards local health; a fully failed
// probe (no direct or indirect ack) penalizes it (we might be the problem).
@ pktable_on_probe_ok PkMemberTable t__h → v {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    = . t health ( lh_award . t health )
}

@ pktable_on_probe_fail PkMemberTable t__h → v {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    = . t health ( lh_penalize . t health )
}

// ── gossip message codec ─────────────────────────────────────────
@ pk_ping → i { ^ 1 }

@ pk_ack → i { ^ 2 }

@ pk_pingreq → i { ^ 3 }

: PkMsg {
    i mtype
    i seq
    ( Vec u ) target  // ping-req: pubkey to probe (empty otherwise)
    ( Vec PkMember ) gossip  // member facts piggybacked (pubkey/state/incarnation)
}

// Let go of `m` now rather than at the end of its owner's scope.
@ pkmsg_free sink PkMsg m → v {}

// wire: [mtype:1][seq:4][tlen:2][target][gcount:2]
//       [ pklen:2 pubkey  state:1  inc:4 ]*       (gossip entries)
@ pkmsg_encode PkMsg m → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( vec_push [u] b # u . m mtype )
    ( bytes_push_u32_be b # u32 . m seq )
    ( bytes_push_u16_be b # u16 ( vec_len [u] . m target ) )
    ( vec_extend [u] b . m target )
    : i gn ( vec_len [PkMember] . m gossip )
    ( bytes_push_u16_be b # u16 gn )
    : ~ i k 0
    ~ < k gn {
        : *PkMember mm ( __pk_at . m gossip k )
        ( bytes_push_u16_be b # u16 ( vec_len [u] . mm pubkey ) )
        ( vec_extend [u] b . mm pubkey )
        ( vec_push [u] b # u . mm state )
        ( bytes_push_u32_be b # u32 . mm incarnation )
        = k + k 1
    }
    ^ b
}

// Readers over `b` at the cursor `off`, which they advance. A read past the
// end says so by leaving `off` past the end, whatever it returns: the caller
// asks once, when it has read what it wants.
@ __pkc_u8 ( Vec u ) b inout i off → i { : i v ?? ( vec_get [u] b off ) { T x → # i x F → 0 } = off + off 1 ^ v }

@ __pkc_u16 ( Vec u ) b inout i off → i { : i v ?? ( bytes_read_u16_be b off ) { T x → # i x F → 0 } = off + off 2 ^ v }

@ __pkc_u32 ( Vec u ) b inout i off → i { : i v ?? ( bytes_read_u32_be b off ) { T x → # i x F → 0 } = off + off 4 ^ v }

@ __pkc_take ( Vec u ) b inout i off i n → ( Vec u ) {
    : ( Vec u ) o ( bytes_slice b off + off n )
    = off + off n
    ^ o
}

// The message in `buf`; none when it ends early. Bytes from another node:
// a message with zeros where its end is missing used to put members with an
// empty name in the table, as many as its count promised.
@ pkmsg_decode ( Vec u ) buf → ?PkMsg {
    : i len ( vec_len [u] buf )
    : ~ i off 0
    : i mtype ( __pkc_u8 buf off )
    : i seq ( __pkc_u32 buf off )
    : i tlen ( __pkc_u16 buf off )
    : ( Vec u ) target ( __pkc_take buf off tlen )
    : i gn ( __pkc_u16 buf off )
    // An entry is 7 bytes on the wire at least.
    ? > * gn 7 - len off { ^ @ ?PkMsg { F } } {}
    : ( Vec PkMember ) gossip ( vec_with_cap [PkMember] gn )
    : ~ i k 0
    ~ < k gn {
        : i plen ( __pkc_u16 buf off )
        : ( Vec u ) pk ( __pkc_take buf off plen )
        : i st ( __pkc_u8 buf off )
        : i inc ( __pkc_u32 buf off )
        ? > off len { ^ @ ?PkMsg { F } } {}
        ( vec_push [PkMember] gossip @ PkMember { pk st inc 0 0 0 } )
        = k + k 1
    }
    ^ @ ?PkMsg { T @ PkMsg { mtype seq target gossip } }
}

// Build a gossip snapshot of up to `max` members (owned copies; put it in a
// PkMsg). Each entry carries pubkey/state/incarnation. Each snapshot goes on
// where the last one ended, so every member is told about, however many
// there are.
@ pktable_gossip PkMemberTable t__h i max → ( Vec PkMember ) {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : i n ( vec_len [PkMember] . t members )
    : ~ i gn n
    ? < max gn { = gn ? < max 0 0 max } {}
    : ( Vec PkMember ) g ( vec_with_cap [PkMember] gn )
    : ~ i k 0
    ~ < k gn {
        : *PkMember m ( __pk_at . t members % + . t gossip_at k n )
        ( vec_push [PkMember] g ( __pk_fact . m pubkey . m state . m incarnation ) )
        = k + k 1
    }
    ? > n 0 { = . t gossip_at % + . t gossip_at gn n } {}
    ^ g
}

// Apply every member fact carried in a decoded message's gossip list.
@ pktable_apply_gossip PkMemberTable t__h PkMsg m i now_ns → v {
    : *PkMemberTableImpl t ( __PkMemberTable_ptr t__h )
    : i n ( vec_len [PkMember] . m gossip )
    : ~ i k 0
    ~ < k n {
        : *PkMember mm ( __pk_at . m gossip k )
        ? ( __pk_veq . mm pubkey . t self_pk ) {
            // Gossip about US. If a peer thinks we're suspect/dead (e.g. it
            // missed our pings while we were CPU-bound), REFUTE: bump our
            // incarnation past theirs so our next heartbeat reinstates us.
            ? != . mm state ( pk_alive ) { ( pktable_refute t__h . mm incarnation ) } {}
        } {
            ( pktable_apply t__h . mm pubkey . mm state . mm incarnation now_ns )
        }
        = k + k 1
    }
}
