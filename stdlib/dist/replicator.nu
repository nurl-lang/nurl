// stdlib/dist/replicator.nu — CRDT gossip wiring (§7.4 Phase 6). Turns the
// dist/crdt types into something that travels: each CRDT serializes to an
// opaque byte payload that rides net/transport (transport_send to a peer or
// transport_broadcast to the group), and `*_merge_bytes` decodes a received
// payload and merges it into the local replica. Because the merge is a CRDT
// merge, repeated anti-entropy exchanges converge with no coordination.
//
// Pure (no transport import) so the codecs + convergence are deterministically
// testable; the live loop is a thin adapter (gossip local state on a timer,
// merge_bytes on receipt — see examples/replicated_counter.nu).
//
// Wire: integers are 8-byte big-endian (i64 bit pattern via u64), counts are
// 4-byte big-endian.
//   PNCounter : totals(inc) ++ totals(dec);  totals = u32 n, (i64 replica,
//               i64 amount)*n by ascending replica
//   LwwReg    : i64 value, i64 ts, i64 replica
//   OrSet     : totals(seen) ++ u32 n, (i64 elem, i64 replica, i64 seq)*n by
//               ascending element and replica
// The order makes an encoding CANONICAL: two replicas with the same state,
// however they came by it, send the same bytes, so crdt_digest compares equal
// when they are in sync.
//
// A payload comes from the network: `*_decode` answers None for one that is
// cut short, has bytes left over or is out of order, and `*_merge_bytes`
// leaves the replica as it is.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/dist/crdt.nu`
$ `stdlib/dist/ring.nu`

@ __rc_put ( Vec u ) b i n → v { ( bytes_push_u64_be b # u64 n ) }

// The integer at `off`, which moves past it.
@ __rc_get ( Vec u ) b inout i off → i { : i v ?? ( bytes_read_u64_be b off ) { T x → # i x F → 0 } = off + off 8 ^ v }

// The count at `off` of entries of `size` bytes: -1 where the buffer does not
// hold them all.
@ __rc_count ( Vec u ) b inout i off i size → i {
    : i n ?? ( bytes_read_u32_be b off ) { T x → # i x F → -1 }
    = off + off 4
    ^ ? > n / - ( vec_len [u] b ) off size -1 n
}

@ __rc_totals_put ( Vec u ) b ReplicaMap m → v {
    ( bytes_push_u32_be b # u32 ( vec_len [ReplicaNum] . m at ) )
    ~ e . m at { ( __rc_put b . e id ) ( __rc_put b . e n ) }
}

@ __rc_totals_get ( Vec u ) b inout i off → ?ReplicaMap {
    : i n ( __rc_count b off 16 )
    ? < n 0 { ^ @ ?ReplicaMap { F } } {}
    : ( Vec ReplicaNum ) at ( vec_with_cap [ReplicaNum] n )
    : ~ b ok T
    : ~ i last 0
    : ~ i k 0
    ~ < k n {
        : i id ( __rc_get b off )
        ? && > k 0 <= id last { = ok F } {}
        ( vec_push [ReplicaNum] at @ ReplicaNum { id ( __rc_get b off ) } )
        = last id
        = k + k 1
    }
    ^ ? ok @ ?ReplicaMap { T @ ReplicaMap { at } } @ ?ReplicaMap { F }
}

// ── PNCounter ────────────────────────────────────────────────────
@ pncounter_encode PNCounter c → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( __rc_totals_put b ( pncounter_incs c ) )
    ( __rc_totals_put b ( pncounter_decs c ) )
    ^ b
}

@ pncounter_decode ( Vec u ) buf → ?PNCounter {
    : ~ i off 0
    : ReplicaMap inc \ ( __rc_totals_get buf off )
    : ReplicaMap dec \ ( __rc_totals_get buf off )
    ? != off ( vec_len [u] buf ) { ^ @ ?PNCounter { F } } {}
    ^ @ ?PNCounter { T ( pncounter_of inc dec ) }
}

// Decode a peer's encoded counter and merge it into this one. Answers whether
// the payload was one.
@ pncounter_merge_bytes PNCounter c ( Vec u ) buf → b {
    ^ ?? ( pncounter_decode buf ) {
        T o → { ( pncounter_merge c o ) T }
        F → F
    }
}

// ── LwwReg ───────────────────────────────────────────────────────
@ lww_encode LwwReg r → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( __rc_put b . r value )
    ( __rc_put b . r ts )
    ( __rc_put b . r replica )
    ^ b
}

@ lww_decode ( Vec u ) buf → ?LwwReg {
    ? != ( vec_len [u] buf ) 24 { ^ @ ?LwwReg { F } } {}
    : ~ i off 0
    : i v ( __rc_get buf off )
    : i ts ( __rc_get buf off )
    ^ @ ?LwwReg { T @ LwwReg { v ts ( __rc_get buf off ) } }
}

// The winner of `r` and the peer's register in `buf`; `r` where there is none.
@ lww_merge_bytes LwwReg r ( Vec u ) buf → LwwReg { ^ ?? ( lww_decode buf ) { T o → ( lww_merge r o ) F → r } }

// ── OrSet ────────────────────────────────────────────────────────
@ orset_encode OrSet s → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( __rc_totals_put b ( orset_seen s ) )
    : ( Vec OrTag ) tags ( orset_tags s )
    ( bytes_push_u32_be b # u32 ( vec_len [OrTag] tags ) )
    ~ t tags { ( __rc_put b . t elem ) ( __rc_put b . t replica ) ( __rc_put b . t seq ) }
    ^ b
}

@ orset_decode ( Vec u ) buf → ?OrSet {
    : OrSet s ( orset_new )
    ^ ? ( orset_merge_bytes s buf ) @ ?OrSet { T s } @ ?OrSet { F }
}

// Decode a peer's encoded set and merge it into this one. Answers whether the
// payload was one.
@ orset_merge_bytes OrSet s ( Vec u ) buf → b {
    : ~ i off 0
    : ReplicaMap seen ?? ( __rc_totals_get buf off ) { T m → m F → { ^ F } }
    : i n ( __rc_count buf off 24 )
    ? < n 0 { ^ F } {}
    : ( Vec OrTag ) tags ( vec_with_cap [OrTag] n )
    : ~ i k 0
    ~ < k n {
        : i elem ( __rc_get buf off )
        : i replica ( __rc_get buf off )
        : OrTag t @ OrTag { elem replica ( __rc_get buf off ) }
        ? && > k 0 ! ( ortag_before ( vec_at [OrTag] tags - k 1 ) t ) { ^ F } {}
        ? > . t seq ( replica_map_get seen replica ) { ^ F } {}
        ( vec_push [OrTag] tags t )
        = k + k 1
    }
    ? != off ( vec_len [u] buf ) { ^ F } {}
    ( orset_merge_tags s tags seen )
    ^ T
}

// ════════════════════════════════════════════════════════════════
// Ownership-scoped anti-entropy (§7.5 Phase 9.2).
//
// Whole-group CRDT broadcast is O(N) per delta and makes the ring decorative.
// Scope gossip to the ring instead: a key's state lives only on its replica
// set `ring_owners(key, R)`. On a local update the encoded delta is sent only
// to those R replicas (not the whole group); a non-replica never receives — or
// stores — a key's delta. Periodic anti-entropy compares a cheap DIGEST of the
// encoded state between replicas and transfers only on mismatch — so a node
// that newly joins a key's replica set (after a ring change) converges by
// pulling, without flooding. This is the same sharding the Phase 11 work
// dispatch reuses: `ring_owner(key)` runs the task, `ring_owners(key, R)` hold
// its result.
// ════════════════════════════════════════════════════════════════

// A compact divergence summary of an encoded CRDT (FNV-1a/64). Two replicas
// with equal digests are in sync and skip the transfer; differing digests
// trigger a pull. Cheap to gossip in an anti-entropy digest round.
@ crdt_digest ( Vec u ) bytes → i {
    : ~ i h 0xcbf29ce484222325
    ~ x bytes { = h * ^^ h # i x 0x100000001b3 }
    ^ h
}

// Is `self_pk` in the replica set for `key` (the R members clockwise from the
// key's position)? A node uses this to decide whether to store / accept a
// key's state.
@ is_replica Ring r ( Vec u ) key i nrep ( Vec u ) self_pk → b { ^ ( ring_is_owner r key nrep self_pk ) }

// How many replicas a key actually has (≤ nrep, ≤ distinct members) — the
// fan-out of a delta. O(R), independent of cluster size N.
@ replica_fanout Ring r ( Vec u ) key i nrep → i { ^ ( ring_owner_count r key nrep ) }

// Do two encoded states agree? (Anti-entropy: skip the pull when they do.)
@ crdt_in_sync ( Vec u ) a ( Vec u ) b → b { ^ == ( crdt_digest a ) ( crdt_digest b ) }
