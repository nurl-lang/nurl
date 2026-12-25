// stdlib/dist/crdt.nu — conflict-free replicated data types (§7.4 Phase 6).
// State-based CRDTs whose `merge` is commutative, associative and idempotent,
// so replicas converge by exchanging state over gossip — eventual
// consistency with NO coordination and NO consensus (no Raft/Paxos), which is
// what a churning mobile mesh needs.
//
//   PNCounter    — increment/decrement counter (per-replica G-counters).
//   LwwReg       — last-writer-wins register (value + timestamp + replica).
//   OrSet        — observed-remove set: concurrent add wins over remove.
//
// Replicas are identified by a GLOBALLY STABLE integer id derived from the node
// pubkey (dist/identity.nu's identity_stable_id) — NOT by local arrival order.
// This matters: the merge aligns replica slots BY ID, so every node must name a
// replica the same way without coordination, or distinct replicas collide into
// one slot and the value silently corrupts. Merge is the gossip primitive: on
// receiving a peer's CRDT, merge it into the local one.
//
// PNCounter and OrSet are handles: every copy is the same replica, and its
// last owner releases it (pncounter_free / orset_free are early releases,
// optional). LwwReg is a plain value.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/int.nu`

// ════════════════════════════════════════════════════════════════
// ReplicaMap — a number per replica id, that only grows: a counter's totals,
// and what a set has seen of each replica. In id order, so two states that
// say the same are alike, a lookup halves the range and a merge walks both
// once.
// ════════════════════════════════════════════════════════════════

: ReplicaNum {
    i id
    i n
}

: ReplicaMap { ( Vec ReplicaNum ) at }

@ replica_map_new → ReplicaMap { ^ @ ReplicaMap { ( vec_new [ReplicaNum] ) } }

// Index of the first entry whose id is not below `id`.
@ __rm_lower ReplicaMap m i id → i {
    : ~ i lo 0
    : ~ i hi ( vec_len [ReplicaNum] . m at )
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < . ( vec_at [ReplicaNum] . m at mid ) id id { = lo + mid 1 } { = hi mid }
    }
    ^ lo
}

// The number of replica `id`, 0 for one not seen yet.
@ replica_map_get ReplicaMap m i id → i {
    ^ ?? ( vec_get [ReplicaNum] . m at ( __rm_lower m id ) ) {
        T e → ? == . e id id . e n 0
        F → 0
    }
}

@ __rm_set ReplicaMap m i id i n → v {
    : i k ( __rm_lower m id )
    : b there ?? ( vec_get [ReplicaNum] . m at k ) { T e → == . e id id F → F }
    ? there { ( vec_set [ReplicaNum] . m at k @ ReplicaNum { id n } ) } { ( vec_insert [ReplicaNum] . m at k @ ReplicaNum { id n } ) }
}

@ __rm_sum ReplicaMap m → i {
    : ~ i sum 0
    ~ e . m at { = sum + sum . e n }
    ^ sum
}

// The larger number of each replica in `a` and `b`.
@ __rm_max ReplicaMap a ReplicaMap b → ReplicaMap {
    : i na ( vec_len [ReplicaNum] . a at )
    : i nb ( vec_len [ReplicaNum] . b at )
    : ( Vec ReplicaNum ) out ( vec_with_cap [ReplicaNum] ? > na nb na nb )
    : ~ i i 0
    : ~ i j 0
    ~ | < i na < j nb {
        : b left && < i na || >= j nb <= . ( vec_at [ReplicaNum] . a at i ) id . ( vec_at [ReplicaNum] . b at j ) id
        : ~ ReplicaNum e ? left ( vec_at [ReplicaNum] . a at i ) ( vec_at [ReplicaNum] . b at j )
        ? && left && < j nb == . ( vec_at [ReplicaNum] . b at j ) id . e id {
            : i other . ( vec_at [ReplicaNum] . b at j ) n
            ? > other . e n { = . e n other } {}
            = j + j 1
        } {}
        ? left { = i + i 1 } { = j + j 1 }
        ( vec_push [ReplicaNum] out e )
    }
    ^ @ ReplicaMap { out }
}

// ════════════════════════════════════════════════════════════════
// PNCounter — per-replica increments and decrements; value = Σinc − Σdec.
// Each replica's two totals only grow, so a merge takes the larger one.
// ════════════════════════════════════════════════════════════════

: PNCounterImpl {
    ReplicaMap inc
    ReplicaMap dec
}

// A PNCounter is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: PNCounter { ( Shared PNCounterImpl ) ctl }

@ PNCounter_share PNCounter h → PNCounter { ^ @ PNCounter { ( shared_clone [PNCounterImpl] . h ctl ) } }

@ PNCounter_drop sink PNCounter h → v {}

@ __PNCounter_ptr PNCounter h → *PNCounterImpl { ^ ( shared_ptr [PNCounterImpl] . h ctl ) }

@ pncounter_new → PNCounter { ^ ( pncounter_of ( replica_map_new ) ( replica_map_new ) ) }

// A counter with these totals, and the totals of one, lent: what
// dist/replicator.nu reads from a peer and sends.
@ pncounter_of sink ReplicaMap inc sink ReplicaMap dec → PNCounter {
    ^ @ PNCounter { ( shared_new [PNCounterImpl] @ PNCounterImpl { inc dec } ) }
}

@ pncounter_incs PNCounter c__h → ReplicaMap {
    : *PNCounterImpl c ( __PNCounter_ptr c__h )
    ^ . c inc
}

@ pncounter_decs PNCounter c__h → ReplicaMap {
    : *PNCounterImpl c ( __PNCounter_ptr c__h )
    ^ . c dec
}

// Let go of `c` now rather than at the end of its owner's scope.
@ pncounter_free sink PNCounter c → v {}

@ pncounter_inc PNCounter c__h i replica i amt → v {
    : *PNCounterImpl c ( __PNCounter_ptr c__h )
    ( __rm_set . c inc replica + ( replica_map_get . c inc replica ) amt )
}

@ pncounter_dec PNCounter c__h i replica i amt → v {
    : *PNCounterImpl c ( __PNCounter_ptr c__h )
    ( __rm_set . c dec replica + ( replica_map_get . c dec replica ) amt )
}

@ pncounter_value PNCounter c__h → i {
    : *PNCounterImpl c ( __PNCounter_ptr c__h )
    ^ - ( __rm_sum . c inc ) ( __rm_sum . c dec )
}

// Merge a peer's counter into this one (idempotent, commutative).
@ pncounter_merge PNCounter a__h PNCounter b__h → v {
    : *PNCounterImpl a ( __PNCounter_ptr a__h )
    : *PNCounterImpl b ( __PNCounter_ptr b__h )
    = . a inc ( __rm_max . a inc . b inc )
    = . a dec ( __rm_max . a dec . b dec )
}

// ════════════════════════════════════════════════════════════════
// LwwReg — last-writer-wins register. Higher timestamp wins; ties broken
// deterministically by replica id, and by value where one replica wrote twice
// at one time, so all replicas pick the same winner.
// ════════════════════════════════════════════════════════════════

: LwwReg {
    i value
    i ts
    i replica
}

@ lww_new → LwwReg { ^ @ LwwReg { 0 0 - 0 1 } }  // ts 0, replica -1 = "unset"
@ lww_set LwwReg r i value i ts i replica → LwwReg { ^ @ LwwReg { value ts replica } }

@ lww_value LwwReg r → i { ^ . r value }

@ lww_ts LwwReg r → i { ^ . r ts }

@ lww_merge LwwReg a LwwReg b → LwwReg {
    ? != . a ts . b ts { ^ ? > . a ts . b ts a b } {}
    ? != . a replica . b replica { ^ ? > . a replica . b replica a b } {}
    ^ ? >= . a value . b value a b
}

// ════════════════════════════════════════════════════════════════
// OrSet — observed-remove set of integers (the caller maps its elements).
//
// Each add makes a tag no other add has, (replica, seq): the replica counts
// its own adds. The set keeps the tags that make an element present, and of
// every replica the highest seq it has seen. It has seen every tag up to
// there, because a state always travels whole. So a tag a state has seen and
// does not hold was removed, which needs no record of the removal: the state
// is as large as what is in the set, however many elements came and went.
// (The set without tombstones of Bieniusa et al., "An optimized conflict-free
// replicated set", 2012.)
//
// A merge keeps a tag that both hold, or that one holds and the other has not
// seen. An add the remover had not seen is therefore kept: a concurrent add
// WINS over a remove.
//
// A replica that lost its state takes a new id. Under the old one it would
// count from 0, or from what a peer has seen of it, and the others would take
// its new tags for old ones.
// ════════════════════════════════════════════════════════════════

: OrTag {
    i elem
    i replica
    i seq
}

// An element's tag from one replica: the latest is the one that counts.
: OrKey {
    i elem
    i replica
}

: OrSetImpl {
    ( BTree OrKey i ) live  // the seq of each tag that holds an element
    ReplicaMap seen
}

// An OrSet is a handle on its state (stdlib/core/rcbox.nu): every copy is
// the same state, and the last owner releases it (the tags with it).
: OrSet { ( Shared OrSetImpl ) ctl }

@ OrSet_share OrSet h → OrSet { ^ @ OrSet { ( shared_clone [OrSetImpl] . h ctl ) } }

@ OrSet_drop sink OrSet h → v {}

@ __OrSet_ptr OrSet h → *OrSetImpl { ^ ( shared_ptr [OrSetImpl] . h ctl ) }

@ orset_new → OrSet {
    ^ @ OrSet { ( shared_new [OrSetImpl] @ OrSetImpl { ( btree_new [OrKey i] ) ( replica_map_new ) } ) }
}

// Let go of `s` now rather than at the end of its owner's scope.
@ orset_free sink OrSet s → v {}

@ __or_order OrKey a OrKey b → i {
    ? != . a elem . b elem { ^ ? < . a elem . b elem -1 1 } {}
    ? != . a replica . b replica { ^ ? < . a replica . b replica -1 1 } {}
    ^ 0
}

// The first tag of `elem`, by replica.
@ __or_first ( BTree OrKey i ) live i elem → ?OrKey {
    ^ ?? ( btree_key_from [OrKey i] live @ OrKey { elem INT_MIN } \ OrKey a OrKey b → i { ^ ( __or_order a b ) } ) {
        T k → ? == . k elem elem @ ?OrKey { T k } @ ?OrKey { F }
        F → @ ?OrKey { F }
    }
}

@ __or_put ( BTree OrKey i ) live i elem i replica i seq → v {
    : ?i _old ( btree_set [OrKey i] live @ OrKey { elem replica } seq \ OrKey a OrKey b → i { ^ ( __or_order a b ) } )
}

@ __or_take ( BTree OrKey i ) live OrKey k → v {
    : ?i _old ( btree_remove [OrKey i] live k \ OrKey a OrKey b → i { ^ ( __or_order a b ) } )
}

// Add an element under this replica's id. The new tag stands for those of
// the element the set has: whoever sees it has seen them.
@ orset_add OrSet s__h i replica i elem → v {
    : *OrSetImpl s ( __OrSet_ptr s__h )
    ( orset_remove s__h elem )
    : i seq + ( replica_map_get . s seen replica ) 1
    ( __rm_set . s seen replica seq )
    ( __or_put . s live elem replica seq )
}

// Remove an element: every tag of it that this set has.
@ orset_remove OrSet s__h i elem → v {
    : *OrSetImpl s ( __OrSet_ptr s__h )
    : ~ b more T
    ~ more {
        ?? ( __or_first . s live elem ) {
            T k → { ( __or_take . s live k ) }
            F → { = more F }
        }
    }
}

@ orset_contains OrSet s__h i elem → b {
    : *OrSetImpl s ( __OrSet_ptr s__h )
    ^ ?? ( __or_first . s live elem ) { T _ → T F → F }
}

// The elements, each once, in ascending order.
@ orset_elems OrSet s__h → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec OrTag ) tags ( orset_tags s__h )
    ~ t tags {
        : i n ( vec_len [i] out )
        ? || == n 0 != ( vec_at [i] out - n 1 ) . t elem { ( vec_push [i] out . t elem ) } {}
    }
    ^ out
}

// The highest seq this set has seen of each replica, lent.
@ orset_seen OrSet s__h → ReplicaMap {
    : *OrSetImpl s ( __OrSet_ptr s__h )
    ^ . s seen
}

// The tags that hold the elements, by element and replica. With orset_seen
// that is the set: what dist/replicator.nu sends.
@ orset_tags OrSet s__h → ( Vec OrTag ) {
    : *OrSetImpl s ( __OrSet_ptr s__h )
    : ( Vec OrTag ) out ( vec_with_cap [OrTag] ( btree_len [OrKey i] . s live ) )
    ( btree_each [OrKey i] . s live \ OrKey k i seq → v { ( vec_push [OrTag] out @ OrTag { . k elem . k replica seq } ) } )
    ^ out
}

// Merge a peer's set (idempotent, commutative): in proportion to the two.
@ orset_merge OrSet a__h OrSet b__h → v {
    : *OrSetImpl b ( __OrSet_ptr b__h )
    : ( Vec OrTag ) theirs ( orset_tags b__h )
    ( orset_merge_tags a__h theirs . b seen )
}

// …the peer's set given as its tags, in the order of orset_tags, and what it
// has seen.
@ orset_merge_tags OrSet a__h ( Vec OrTag ) theirs ReplicaMap seen → v {
    : *OrSetImpl a ( __OrSet_ptr a__h )
    : ( Vec OrTag ) mine ( orset_tags a__h )
    : ( Vec OrTag ) gone ( vec_new [OrTag] )
    : ( Vec OrTag ) fresh ( vec_new [OrTag] )
    : i na ( vec_len [OrTag] mine )
    : i nb ( vec_len [OrTag] theirs )
    : ~ i i 0
    : ~ i j 0
    ~ | < i na < j nb {
        : i side ? >= i na 1 ? >= j nb -1 ( __or_order ( __or_key ( vec_at [OrTag] mine i ) ) ( __or_key ( vec_at [OrTag] theirs j ) ) )
        : b both && == side 0 == . ( vec_at [OrTag] mine i ) seq . ( vec_at [OrTag] theirs j ) seq
        ? && ! both <= side 0 {
            : OrTag t ( vec_at [OrTag] mine i )
            ? <= . t seq ( replica_map_get seen . t replica ) { ( vec_push [OrTag] gone t ) } {}
        } {}
        ? && ! both >= side 0 {
            : OrTag t ( vec_at [OrTag] theirs j )
            ? > . t seq ( replica_map_get . a seen . t replica ) { ( vec_push [OrTag] fresh t ) } {}
        } {}
        ? <= side 0 { = i + i 1 } {}
        ? >= side 0 { = j + j 1 } {}
    }
    ~ t gone { ( __or_take . a live ( __or_key t ) ) }
    ~ t fresh { ( __or_put . a live . t elem . t replica . t seq ) }
    = . a seen ( __rm_max . a seen seen )
}

@ __or_key OrTag t → OrKey { ^ @ OrKey { . t elem . t replica } }

// Does `a` come before `b` in the order of orset_tags?
@ ortag_before OrTag a OrTag b → b { ^ < ( __or_order ( __or_key a ) ( __or_key b ) ) 0 }
