// stdlib/dist/lease.nu — fencing for side-effecting tasks (§7.5 Phase 12).
//
// During membership convergence two nodes can BRIEFLY both believe they own a
// key. For CRDT state that's harmless — merges commute. But an external side
// effect (write a file, call an API, charge money) executed twice is not.
//
// The fix is the standard fencing-token discipline, enforced at the resource:
//
//   * Ownership EPOCHS — a monotonic epoch per key, bumped on every ring
//     change; a dispatched task carries the epoch it was issued under.
//   * FENCE — the resource remembers the highest epoch it has admitted for a
//     key and REFUSES any execution carrying a lower (stale) epoch. So an old
//     owner that kept dispatching under a stale epoch is fenced out once the
//     new owner (higher epoch) has acted.
//   * IDEMPOTENCY KEYS — the resource also dedups by the task's idempotency
//     key (its task_id), so the SAME task can't fire its effect twice even
//     when the old owner happened to act first and the new owner retries.
//
// Fence (epoch monotonicity) + idempotency (task_id) together give AT-MOST-ONCE
// across a split-ownership window in either ordering. Pure (no side effect)
// handlers never call this and pay zero overhead — they declare themselves
// pure to the job executor.
//
// Idempotency keys are i64 (dist/job task_ids are i64); resource keys are
// opaque bytes (the same key dist/ring shards on). Pure + deterministic.
//
// A LeaseTable is a handle: every copy is the same table, and its last owner
// releases it (lease_free is an early release, optional).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`

: LeaseTableImpl {
    ( HashMap ( Vec u ) i ) places  // of each resource key: where its entries are
    ( Vec i ) tokens  // by place: the highest epoch admitted for the key
    ( HashMap LeaseTask b ) applied  // the tasks admitted, each for its key
}

: LeaseTask {
    i place
    i idem  // idempotency key (task_id)
}

// A LeaseTable is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: LeaseTable { ( Shared LeaseTableImpl ) ctl }

@ LeaseTable_share LeaseTable h → LeaseTable { ^ @ LeaseTable { ( shared_clone [LeaseTableImpl] . h ctl ) } }

@ LeaseTable_drop sink LeaseTable h → v {}

@ __LeaseTable_ptr LeaseTable h → *LeaseTableImpl { ^ ( shared_ptr [LeaseTableImpl] . h ctl ) }

@ lease_new → LeaseTable {
    ^ @ LeaseTable { ( shared_new [LeaseTableImpl] @ LeaseTableImpl { ( map_new [( Vec u ) i] ) ( vec_new [i] ) ( map_new [LeaseTask b] ) } ) }
}

// Let go of `t` now rather than at the end of its owner's scope.
@ lease_free sink LeaseTable t → v {}

@ __lease_hash ( Vec u ) key → i { ^ ( hash_untrusted_bytes ( slice_from_vec [u] key ) ) }

// The place of `key`, -1 for one never admitted.
@ __lease_find * LeaseTableImpl t ( Vec u ) key → i {
    ^ ?? ( map_get [( Vec u ) i] . t places key \ ( Vec u ) k → i { ^ ( __lease_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } ) {
        T at → at
        F → -1
    }
}

// The current (highest admitted) epoch for a key; 0 if never seen.
@ lease_token LeaseTable t__h ( Vec u ) key → i {
    : *LeaseTableImpl t ( __LeaseTable_ptr t__h )
    ^ ?? ( vec_get [i] . t tokens ( __lease_find t key ) ) { T token → token F → 0 }
}

// Record that task `idem` was admitted at `place`; F when it was before.
@ __lease_apply * LeaseTableImpl t i place i idem → b {
    ^ ?? ( map_set [LeaseTask b] . t applied @ LeaseTask { place idem } T \ LeaseTask k → i { ^ ( hash_untrusted_int ^^ . k idem ( hash_untrusted_int . k place ) ) } \ LeaseTask a LeaseTask b → b { ^ && == . a place . b place == . a idem . b idem } ) {
        T _ → F
        F → T
    }
}

// Admit a side-effecting execution for (key, epoch) with idempotency key
// `idem`. Returns T iff the effect should be performed:
//   * REFUSE if `epoch` is older than the highest epoch admitted for the key
//     (a stale owner, fenced out by a newer one);
//   * else advance the key's epoch to `epoch`, and REFUSE if `idem` was
//     already admitted (duplicate delivery / the same task already ran);
//   * else record `idem` and admit (T).
@ lease_admit LeaseTable t__h ( Vec u ) key i epoch i idem → b {
    : *LeaseTableImpl t ( __LeaseTable_ptr t__h )
    : i place ( __lease_find t key )
    ? < place 0 {
        : i new ( vec_len [i] . t tokens )
        : ?i _none ( map_set [( Vec u ) i] . t places ( vec_clone [u] key ) new \ ( Vec u ) k → i { ^ ( __lease_hash k ) } \ ( Vec u ) a ( Vec u ) b → b { ^ ( bytes_eq a b ) } )
        ( vec_push [i] . t tokens epoch )
        ^ ( __lease_apply t new idem )
    } {}
    ? < epoch ( vec_at [i] . t tokens place ) { ^ F } {}  // stale epoch — fenced out
    ( vec_set [i] . t tokens place epoch )  // advance (epoch >= token)
    ^ ( __lease_apply t place idem )  // F for a duplicate — already ran
}
