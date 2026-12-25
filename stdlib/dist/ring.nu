// stdlib/dist/ring.nu — consistent-hash ring over pubkey-addressed members
// (§7.4 Phase 6). Maps keys to the live member that OWNS them — the basis for
// sharding distributed work/state across the SWIM cluster (net/membership)
// with minimal disruption on churn.
//
// Each member is placed at `vnodes` pseudo-random points on a 64-bit ring
// (virtual nodes → even load + smooth rebalancing). A key hashes onto the
// ring and is owned by the next member clockwise; the n distinct members
// clockwise are its replica set. Removing a member only re-homes the keys it
// owned (the consistent-hashing property), not the whole keyspace.
//
// Hashing is FNV-1a/64 over raw bytes (native `^^` XOR + wrapping `*`),
// deterministic and well-distributed; ring points are kept sorted so lookup
// is a binary search. Pure + offline-testable; the caller rebuilds the ring
// from membership on join/leave (hysteresis to damp churn is a follow-up).
//
// A Ring is a handle: every copy is the same ring, and its last owner
// releases it (ring_free is an early release, optional).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/std/sort.nu`

// FNV-1a 64-bit over bytes (wraps in i64 two's complement), from the state
// `h` on.
@ __ring_hash_on i h ( Slice u ) data → i {
    : ~ i at h
    : i n ( slice_len [u] data )
    : ~ i k 0
    ~ < k n { = at * ^^ at # i ( slice_at [u] data k ) 0x100000001b3 = k + k 1 }
    ^ at
}

@ __ring_hash ( Vec u ) data → i { ^ ( __ring_hash_on 0xcbf29ce484222325 ( slice_from_vec [u] data ) ) }

: RingPoint {
    i hash
    i member  // its owner's place among the members
}

: RingImpl {
    ( Vec ( Vec u ) ) members  // their pubkeys
    ( HashMap ( Vec u ) i ) places  // …and where each is
    ( Vec RingPoint ) points
    i settled  // so many points, the first, are in ascending order of hash
}

// A Ring is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: Ring { ( Shared RingImpl ) ctl }

@ Ring_share Ring h → Ring { ^ @ Ring { ( shared_clone [RingImpl] . h ctl ) } }

@ Ring_drop sink Ring h → v {}

@ __Ring_ptr Ring h → *RingImpl { ^ ( shared_ptr [RingImpl] . h ctl ) }

@ ring_new → Ring {
    ^ @ Ring { ( shared_new [RingImpl] @ RingImpl { ( vec_new [( Vec u )] ) ( map_new [( Vec u ) i] ) ( vec_new [RingPoint] ) 0 } ) }
}

// Let go of `r` now rather than at the end of its owner's scope.
@ ring_free sink Ring r → v {}

@ ring_point_count Ring r__h → i {
    : *RingImpl r ( __Ring_ptr r__h )
    ^ ( vec_len [RingPoint] . r points )
}

@ __ring_member_hash ( Vec u ) pubkey → i { ^ ( hash_untrusted_bytes ( slice_from_vec [u] pubkey ) ) }

// The place of a member, -1 for a pubkey that is none.
@ __ring_place * RingImpl r ( Vec u ) pubkey → i {
    ^ ?? ( map_get [( Vec u ) i] . r places pubkey \ ( Vec u ) k → i { ^ ( __ring_member_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } ) {
        T at → at
        F → -1
    }
}

@ __ring_set_place * RingImpl r ( Vec u ) pubkey i at → v {
    : ?i _old ( map_set [( Vec u ) i] . r places ( vec_clone [u] pubkey ) at \ ( Vec u ) k → i { ^ ( __ring_member_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } )
}

// Place a member at `vnodes` points on the ring. One that is there already is
// placed anew.
@ ring_add_member Ring r__h ( Vec u ) pubkey i vnodes → v {
    : *RingImpl r ( __Ring_ptr r__h )
    ( ring_remove_member r__h pubkey )
    : i at ( vec_len [( Vec u )] . r members )
    ( vec_push [( Vec u )] . r members ( vec_clone [u] pubkey ) )
    ( __ring_set_place r pubkey at )
    // Point `v` is the hash of the pubkey and `v` in four bytes.
    : i head ( __ring_hash pubkey )
    : ~ i v 0
    ~ < v vnodes {
        : ( Vec u ) tail ( vec_with_cap [u] 4 )
        ( bytes_push_u32_be tail # u32 v )
        ( vec_push [RingPoint] . r points @ RingPoint { ( __ring_hash_on head ( slice_from_vec [u] tail ) ) at } )
        = v + v 1
    }
}

@ __ring_sort ( Vec RingPoint ) points → v {
    ( sort_by [RingPoint] points \ RingPoint a RingPoint b → i { ^ ? < . a hash . b hash -1 ? > . a hash . b hash 1 0 } )
}

// Bring the points in order: those added since the last lookup are sorted by
// themselves and merged in, so members that join one after another are sorted
// once.
@ __ring_settle * RingImpl r → v {
    : ( Vec RingPoint ) points . r points
    : i n ( vec_len [RingPoint] points )
    : i old . r settled
    ? == old n { ^ } {}
    : ( Vec RingPoint ) added ( vec_with_cap [RingPoint] - n old )
    : ~ i k old
    ~ < k n { ( vec_push [RingPoint] added ( vec_at [RingPoint] points k ) ) = k + k 1 }
    ( __ring_sort added )
    // From the end: each point goes where nothing unread lies.
    : ~ i left - old 1
    : ~ i right - - n old 1
    = k - n 1
    ~ >= right 0 {
        ? && >= left 0 > . ( vec_at [RingPoint] points left ) hash . ( vec_at [RingPoint] added right ) hash {
            ( vec_set [RingPoint] points k ( vec_at [RingPoint] points left ) )
            = left - left 1
        } {
            ( vec_set [RingPoint] points k ( vec_at [RingPoint] added right ) )
            = right - right 1
        }
        = k - k 1
    }
    = . r settled n
}

// Remove all of a member's points (keys it owned re-home clockwise). The last
// member takes its place.
@ ring_remove_member Ring r__h ( Vec u ) pubkey → v {
    : *RingImpl r ( __Ring_ptr r__h )
    : i gone ( __ring_place r pubkey )
    ? < gone 0 { ^ } {}
    ( __ring_settle r )
    : i last - ( vec_len [( Vec u )] . r members ) 1
    : ( Vec RingPoint ) points . r points
    : ~ i keep 0
    : ~ i k 0
    ~ < k ( vec_len [RingPoint] points ) {
        : RingPoint p ( vec_at [RingPoint] points k )
        ? != . p member gone {
            ( vec_set [RingPoint] points keep @ RingPoint { . p hash ? == . p member last gone . p member } )
            = keep + keep 1
        } {}
        = k + k 1
    }
    : b _cut ( vec_truncate [RingPoint] points keep )
    = . r settled keep
    : ?i _place ( map_remove [( Vec u ) i] . r places pubkey \ ( Vec u ) k → i { ^ ( __ring_member_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } )
    ?? ( vec_pop [( Vec u )] . r members ) {
        T moved → {
            ? != gone last {
                ( __ring_set_place r moved gone )
                ( vec_set [( Vec u )] . r members gone moved )
            } {}
        }
        F → {}
    }
}

// First point index with hash >= kh (binary search), wrapping to 0.
@ __ring_first_idx * RingImpl r i kh → i {
    ( __ring_settle r )
    : i n ( vec_len [RingPoint] . r points )
    : ~ i lo 0
    : ~ i hi n
    ~ < lo hi {
        : i mid + lo / - hi lo 2
        ? < . ( vec_at [RingPoint] . r points mid ) hash kh { = lo + mid 1 } { = hi mid }
    }
    ^ ? >= lo n 0 lo
}

// Owner pubkey for `key`, copied (the caller's). None on an empty ring.
@ ring_owner_pk Ring r__h ( Vec u ) key → ?( Vec u ) {
    : *RingImpl r ( __Ring_ptr r__h )
    ^ ?? ( vec_get [RingPoint] . r points ( __ring_first_idx r ( __ring_hash key ) ) ) {
        T p → @ ?( Vec u ) { T ( vec_clone [u] ( vec_at [( Vec u )] . r members . p member ) ) }
        F → @ ?( Vec u ) { F }
    }
}

// The places of up to `nrep` DISTINCT members clockwise from `key`.
@ __ring_places * RingImpl r ( Vec u ) key i nrep → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i n ( vec_len [RingPoint] . r points )
    : i start ( __ring_first_idx r ( __ring_hash key ) )
    : ~ i steps 0
    ~ && < steps n < ( vec_len [i] out ) nrep {
        : i at . ( vec_at [RingPoint] . r points % + start steps n ) member
        : ~ b have F
        ~ x out { ? == x at { = have T } {} }
        ? have {} { ( vec_push [i] out at ) }
        = steps + steps 1
    }
    ^ out
}

// The replica set for `key`: the pubkeys, copied, of up to `nrep` DISTINCT
// owners clockwise from the primary.
@ ring_owners Ring r__h ( Vec u ) key i nrep → ( Vec ( Vec u ) ) {
    : *RingImpl r ( __Ring_ptr r__h )
    : ( Vec ( Vec u ) ) out ( vec_new [( Vec u )] )
    : ( Vec i ) places ( __ring_places r key nrep )
    ~ at places { ( vec_push [( Vec u )] out ( vec_clone [u] ( vec_at [( Vec u )] . r members at ) ) ) }
    ^ out
}

// Is `pubkey` in the replica set for `key`? Copies nothing.
@ ring_is_owner Ring r__h ( Vec u ) key i nrep ( Vec u ) pubkey → b {
    : *RingImpl r ( __Ring_ptr r__h )
    : i want ( __ring_place r pubkey )
    : ~ b found F
    : ( Vec i ) places ( __ring_places r key nrep )
    ~ at places { ? == at want { = found T } {} }
    ^ found
}

// How many distinct owners the replica set for `key` has.
@ ring_owner_count Ring r__h ( Vec u ) key i nrep → i {
    : *RingImpl r ( __Ring_ptr r__h )
    ^ ( vec_len [i] ( __ring_places r key nrep ) )
}
