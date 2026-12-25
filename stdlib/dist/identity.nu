// stdlib/dist/identity.nu — stable replica identity (§7.5 Phase 9.1).
//
// dist/crdt replicas are keyed by a small integer id. If those ids are handed
// out naively (e.g. "position in the member list") then churn SILENTLY
// corrupts state: a departed node's id gets reused by a new pubkey, and that
// new node inherits the retired node's PNCounter slot or its OR-Set
// `(replica, seq)` tag space. The merge stays mathematically valid but the
// VALUES are wrong, with no error anywhere.
//
// This registry removes that hazard. It maps each peer's static public key to
// a MONOTONIC, NEVER-REUSED replica id:
//
//   * a pubkey seen for the first time gets the next id (a high-water mark
//     that only ever increases);
//   * the same pubkey across leave → rejoin resolves to the SAME id (it
//     resumes its own slot);
//   * a new pubkey NEVER inherits a retired id.
//
// Retired ids are tombstoned (kept, marked not-live) so stale gossip that
// still references a dead replica can be interpreted, and so a rejoin revives
// the original binding.
//
// IMPORTANT — two different "ids" with two different jobs:
//   * identity_of(pubkey)        — a LOCAL, monotonic, never-reused slot id for
//     this node's bookkeeping (liveness, tombstones, dense local tables). It is
//     assigned in arrival order, so it is NOT comparable across nodes.
//   * identity_stable_id(pubkey) — a GLOBALLY consistent id derived purely from
//     the pubkey (FNV-1a/64), identical on every node with no coordination.
//     Feed dist/crdt.nu / dist/replicator.nu REPLICA IDS FROM THIS: a CRDT
//     merge aligns replicas by id, so two nodes that meet peers in different
//     orders must still agree on each replica's id or the value corrupts.
//
// An IdRegistry is a handle: every copy is the same registry, and its last
// owner releases it (identity_free is an early release, optional).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`

: IdRegistryImpl {
    ( Vec ( Vec u ) ) pubkeys  // by id: an id is a place here, never given again
    ( Vec b ) live  // by id; F = retired (tombstone: the id stays bound)
    ( HashMap ( Vec u ) i ) ids  // the id of each pubkey
}

// An IdRegistry is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: IdRegistry { ( Shared IdRegistryImpl ) ctl }

@ IdRegistry_share IdRegistry h → IdRegistry { ^ @ IdRegistry { ( shared_clone [IdRegistryImpl] . h ctl ) } }

@ IdRegistry_drop sink IdRegistry h → v {}

@ __IdRegistry_ptr IdRegistry h → *IdRegistryImpl { ^ ( shared_ptr [IdRegistryImpl] . h ctl ) }

@ identity_new → IdRegistry {
    ^ @ IdRegistry { ( shared_new [IdRegistryImpl] @ IdRegistryImpl { ( vec_new [( Vec u )] ) ( vec_new [b] ) ( map_new [( Vec u ) i] ) } ) }
}

// Let go of `r` now rather than at the end of its owner's scope.
@ identity_free sink IdRegistry r → v {}

@ identity_count IdRegistry r__h → i {
    : *IdRegistryImpl r ( __IdRegistry_ptr r__h )
    ^ ( vec_len [( Vec u )] . r pubkeys )
}

// A globally STABLE replica id derived purely from the pubkey (FNV-1a/64). No
// registry, no coordination: every node computes the SAME id for a given
// pubkey, so CRDT replicas land in the same slot everywhere and merges align by
// identity instead of by local arrival order. Collision probability ~ n²/2^65 —
// negligible for any real cluster, and the same FNV-1a/64 identity hash
// dist/ring already trusts for ownership. This is what dist/crdt replica ids
// should come from (NOT identity_of, which is a local arrival-ordered slot).
@ identity_stable_id ( Vec u ) pubkey → i {
    : ~ i h 0xcbf29ce484222325
    : i n ( vec_len [u] pubkey )
    : ~ i k 0
    ~ < k n {
        : i bj ?? ( vec_get [u] pubkey k ) { T x → # i x F → 0 }
        = h ^^ h & bj 255
        = h * h 0x100000001b3
        = k + k 1
    }
    ^ h
}

@ __id_hash ( Vec u ) pubkey → i { ^ ( hash_untrusted_bytes ( slice_from_vec [u] pubkey ) ) }

// The id of `pubkey`, -1 for one never seen.
@ __id_find * IdRegistryImpl r ( Vec u ) pubkey → i {
    ^ ?? ( map_get [( Vec u ) i] . r ids pubkey \ ( Vec u ) k → i { ^ ( __id_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } ) {
        T id → id
        F → -1
    }
}

// The stable replica id for a pubkey. Allocates the next id on first sight;
// a known pubkey (even a retired one) returns its existing id and is marked
// live again (a rejoin resumes its own slot). A new pubkey never reuses a
// retired id.
@ identity_of IdRegistry r__h ( Vec u ) pubkey → i {
    : *IdRegistryImpl r ( __IdRegistry_ptr r__h )
    : i known ( __id_find r pubkey )
    ? >= known 0 {
        ( vec_set [b] . r live known T )
        ^ known
    } {}
    : i id ( vec_len [( Vec u )] . r pubkeys )
    ( vec_push [( Vec u )] . r pubkeys ( vec_clone [u] pubkey ) )
    ( vec_push [b] . r live T )
    : ?i _none ( map_set [( Vec u ) i] . r ids ( vec_clone [u] pubkey ) id \ ( Vec u ) k → i { ^ ( __id_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } )
    ^ id
}

// Has this pubkey ever been assigned an id (without allocating one)?
@ identity_known IdRegistry r__h ( Vec u ) pubkey → b {
    : *IdRegistryImpl r ( __IdRegistry_ptr r__h )
    ^ >= ( __id_find r pubkey ) 0
}

// Reverse lookup: the pubkey bound to a replica id (copied), or None. Resolves
// retired (tombstoned) ids too, so stale gossip remains interpretable.
@ identity_pubkey IdRegistry r__h i id → ?( Vec u ) {
    : *IdRegistryImpl r ( __IdRegistry_ptr r__h )
    ^ ?? ( vec_get [( Vec u )] . r pubkeys id ) {
        T pk → @ ?( Vec u ) { T ( vec_clone [u] pk ) }
        F → @ ?( Vec u ) { F }
    }
}

// Retire a pubkey's slot (it left). The binding is kept as a tombstone — the
// id is never reassigned, and a later identity_of on the same pubkey revives
// it. No-op for an unknown pubkey.
@ identity_retire IdRegistry r__h ( Vec u ) pubkey → v {
    : *IdRegistryImpl r ( __IdRegistry_ptr r__h )
    : b _known ( vec_set [b] . r live ( __id_find r pubkey ) F )
}

// Is the id currently live (not retired)? Unknown ids report not-live.
@ identity_is_live IdRegistry r__h i id → b {
    : *IdRegistryImpl r ( __IdRegistry_ptr r__h )
    ^ ?? ( vec_get [b] . r live id ) { T live → live F → F }
}
