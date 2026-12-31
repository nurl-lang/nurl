// packages/nurldb/src/txn.nu — transactions: ids, the commit log,
// snapshots, visibility, and the lock manager.
//
// Multi-version concurrency control. A row's versions are tuples (heap.nu)
// stamped with the transaction that made each one (xmin) and the one that
// deleted or superseded it (xmax). A transaction reads through a
// SNAPSHOT: the set of transactions whose work it sees is fixed when the
// snapshot is taken — those that had committed by then — so readers never
// wait for writers and a query sees one consistent state of the database
// (snapshot isolation).
//
//   ( txn_begin m )                     → Txn
//   ( txn_snapshot m x cid )            → Snapshot
//   ( txn_clog m )                      → Clog
//   ( tuple_visible clog s tuple )      → b
//   ( txn_horizon m xid cid )           → Horizon   what transaction xid may take out in its statement cid
//   ( tuple_dead clog horizon tuple )   → b    no snapshot sees it any more
//   ( txn_commit m wal x )              → v    durable before it returns
//   ( txn_finish_readonly m x )         → v    one that wrote nothing
//   ( txn_abort m wal x )               → v
//
// The commit log (clog) holds each transaction's fate: 0 in progress,
// 1 committed, 2 aborted. A version made by an aborted transaction is
// invisible to everyone — rollback needs no undo.
//
// Ordering, which is the whole correctness argument:
//   * an id is handed out and entered in the active set under one lock,
//     the one a snapshot is taken under, so no snapshot sees an id that
//     is neither active nor finished;
//   * a commit is durable in the log, THEN marked committed in the clog,
//     THEN removed from the active set: a snapshot taken before the
//     removal lists it as active (invisible to that snapshot for good), one
//     taken after finds it committed — no snapshot sees a transaction's
//     work come and go.
//
// Write-write conflicts: a transaction that updates or deletes a version
// another one has claimed (xmax set by a transaction still running) waits
// for that one to finish — by asking the lock manager for the other
// transaction's id, which its owner holds exclusively until it ends. Every
// wait first checks the waits-for graph: a wait that would close a cycle
// is refused and its transaction aborted (deadlock).

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/rwlock.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`
$ `clog.nu`
$ `wal.nu`
$ `logrec.nu`
$ `heap.nu`

// The id of the bootstrap transaction: committed before anything began
// (what the catalog's first rows are stamped with).
: i XID_BOOT 1

: i LK_S 1
: i LK_X 2

: Snapshot {
    i xid  // the reader's own transaction
    i cid  // its current command: its own changes from this one on are unseen
    i xmin  // every id below it had finished when the snapshot was taken
    i xmax  // every id from it on had not begun
    ( Vec i ) active  // ids in [xmin, xmax) still running then
}

// Of the transactions running, `active` holds the ids and `lows`, at the same
// place, the lowest id that each may still find running: its own, or what its
// snapshot says (Snapshot.xmin).
: TxnState {
    i next
    ( Vec i ) active
    ( Vec i ) lows
}

: LockEntry {
    i res
    i txn
    i mode
    b granted
}

// The requests for each resource in the order they came, and by transaction
// the resources it has asked for and the one request it waits on: taking or
// releasing a lock looks at its own queue, however many locks there are.
: LockTable {
    ( Vec ( Vec LockEntry ) ) queues
    ( HashMap i i ) place  // resource → its queue's place in `queues`
    ( Vec i ) free  // the places no resource has
    ( HashMap i ( Vec i ) ) asked
    ( HashMap i i ) waits  // transaction → the resource
}

: CommitLog {
    Clog c
    i end  // no transaction from it on has finished
}

: TxnMgrImpl {
    ( Locked TxnState ) state
    ( RwLocked CommitLog ) clog
    ( Locked LockTable ) locks
    // Commits / aborts / deadlocks so far (statistics).
    Atomic commits
    Atomic aborts
    Atomic deadlocks
}

: TxnMgr { ( Arc TxnMgrImpl ) a }

@ TxnMgr_share TxnMgr m → TxnMgr { ^ @ TxnMgr { ( arc_clone [TxnMgrImpl] . m a ) } }

@ TxnMgr_drop sink TxnMgr m → v {}

// A manager whose next id is `next` and whose clog is `clog` (both from
// recovery; a fresh database starts at 2 with an empty clog).
@ txnmgr_new i next ( Vec u ) clog → TxnMgr {
    ? < ( vec_len [u] clog ) + XID_BOOT 1 { : b _r ( vec_resize_zeroed [u] clog + XID_BOOT 1 ) } {}
    ( vec_put [u] clog XID_BOOT # u XS_COMMITTED )
    ^ @ TxnMgr { ( arc_new [TxnMgrImpl] @ TxnMgrImpl {
            ( locked_new [TxnState] @ TxnState { next ( vec_new [i] ) ( vec_new [i] ) } )
            ( rw_new [CommitLog] @ CommitLog { ( clog_of_bytes clog ) ( vec_len [u] clog ) } )
            ( locked_new [LockTable] @ LockTable { ( vec_new [( Vec LockEntry )] ) ( map_new [i i] ) ( vec_new [i] ) ( map_new [i ( Vec i )] ) ( map_new [i i] ) } )
            ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 )
        } ) }
}

@ txn_commits TxnMgr m → i { ^ ( atomic_load . ( arc_get [TxnMgrImpl] . m a ) commits ) }

@ txn_aborts TxnMgr m → i { ^ ( atomic_load . ( arc_get [TxnMgrImpl] . m a ) aborts ) }

@ txn_deadlocks TxnMgr m → i { ^ ( atomic_load . ( arc_get [TxnMgrImpl] . m a ) deadlocks ) }

@ txn_next_xid TxnMgr m → i {
    ^ ( locked_apply [TxnState i] . ( arc_get [TxnMgrImpl] . m a ) state \ inout TxnState s → i { ^ . s next } )
}

// ── the commit log ─────────────────────────────────────────────────────

// The commit log for a reader that asks for many: it knows every transaction
// that has finished by now.
@ txn_clog TxnMgr m → Clog {
    : ( RGuard CommitLog ) g ( rw_read [CommitLog] . ( arc_get [TxnMgrImpl] . m a ) clog )
    ^ ( Clog_share . ( rguard_get [CommitLog] g ) c )
}

@ clog_get TxnMgr m i xid → i {
    : ( RGuard CommitLog ) g ( rw_read [CommitLog] . ( arc_get [TxnMgrImpl] . m a ) clog )
    ^ ( clog_at . ( rguard_get [CommitLog] g ) c xid )
}

@ clog_set TxnMgr m i xid i st → v {
    ( rw_update [CommitLog] . ( arc_get [TxnMgrImpl] . m a ) clog \ inout CommitLog l → v {
        ? ! ( clog_has_room . l c xid ) { = . l c ( clog_grown . l c xid ) } {}
        ( clog_mark . l c xid st )
        ? >= xid . l end { = . l end + xid 1 } {}
    } )
}

// The clog as a checkpoint writes it out.
@ clog_copy TxnMgr m → ( Vec u ) {
    : ( RGuard CommitLog ) g ( rw_read [CommitLog] . ( arc_get [TxnMgrImpl] . m a ) clog )
    : CommitLog l ( rguard_get [CommitLog] g )
    ^ ( clog_bytes . l c . l end )
}

// ── transactions ───────────────────────────────────────────────────────

// A new transaction: its id, entered in the active set, holding its own id
// exclusively in the lock manager (what a transaction waiting for it waits
// on).
@ txn_begin TxnMgr m → i {
    : TxnMgrImpl x ( arc_get [TxnMgrImpl] . m a )
    : i xid ( locked_apply [TxnState i] . x state \ inout TxnState s → i {
        : i id . s next
        = . s next + id 1
        ( vec_push [i] . s active id )
        ( vec_push [i] . s lows id )
        ^ id
    } )
    : b _g ( lock_acquire m xid - 0 xid LK_X )
    ^ xid
}

// The snapshot `xid` reads through for its command `cid`.
@ txn_snapshot TxnMgr m i xid i cid → Snapshot {
    : TxnMgrImpl x ( arc_get [TxnMgrImpl] . m a )
    ^ ( locked_apply [TxnState Snapshot] . x state \ inout TxnState s → Snapshot {
        : ( Vec i ) act ( vec_clone [i] . s active )
        : ~ i lo . s next
        ~ a act { ? < a lo { = lo a } {} }
        : i me ( __active_at s xid )
        ? & >= me 0 < lo ( vec_at [i] . s lows me ) { ( vec_put [i] . s lows me lo ) } {}
        ^ @ Snapshot { xid cid lo . s next act }
    } )
}

@ __active_at TxnState s i xid → i {
    : ~ i k 0
    ~ a . s active { ? == a xid { ^ k } {} = k + k 1 }
    ^ -1
}

@ __active_remove TxnMgr m i xid → v {
    ( locked_update [TxnState] . ( arc_get [TxnMgrImpl] . m a ) state \ inout TxnState s → v {
        : i k ( __active_at s xid )
        ? < k 0 { ^ } {}
        : i last - ( vec_len [i] . s active ) 1
        ( vec_put [i] . s active k ( vec_at [i] . s active last ) )
        ( vec_put [i] . s lows k ( vec_at [i] . s lows last ) )
        : ?i _p ( vec_pop [i] . s active )
        : ?i _q ( vec_pop [i] . s lows )
    } )
}

// Which versions nobody sees any more, for the transaction that asks.
: Horizon {
    i below  // every snapshot in use, and every one still to be taken, counts the transactions below as finished; 0: do not look
    i xid  // the one that asks, and the statement it is in
    i cid
}

@ txn_horizon TxnMgr m i xid i cid → Horizon {
    : i below ( locked_apply [TxnState i] . ( arc_get [TxnMgrImpl] . m a ) state \ inout TxnState s → i {
        : ~ i lo . s next
        ~ a . s lows { ? < a lo { = lo a } {} }
        ^ lo
    } )
    ^ @ Horizon { below xid cid }
}

// Commit: the commit record durable, then the clog, then the active set
// (the order the header gives), then the transaction's locks released.
@ txn_commit TxnMgr m Wal w i xid → v {
    : ( Vec u ) r ( rec_new R_COMMIT 9 )
    ( rec_u64 r xid )
    ( wal_flush_to w ( wal_append w ( slice_from_vec [u] r ) ) )
    ( clog_set m xid XS_COMMITTED )
    ( __active_remove m xid )
    ( lock_release_all m xid )
    ( atomic_add . ( arc_get [TxnMgrImpl] . m a ) commits 1 )
}

// End a transaction that wrote nothing: there is nothing to make durable,
// and no version of its own for anyone to see, so no log record is needed
// (recovery calls it aborted, which says the same).
@ txn_finish_readonly TxnMgr m i xid → v {
    ( clog_set m xid XS_COMMITTED )
    ( __active_remove m xid )
    ( lock_release_all m xid )
}

// Abort: its versions become invisible the moment the clog says so; the
// abort record lets recovery say the same (and need not be durable: a
// transaction the log does not see commit is aborted by recovery anyway).
@ txn_abort TxnMgr m Wal w i xid → v {
    : ( Vec u ) r ( rec_new R_ABORT 9 )
    ( rec_u64 r xid )
    : i _l ( wal_append w ( slice_from_vec [u] r ) )
    ( clog_set m xid XS_ABORTED )
    ( __active_remove m xid )
    ( lock_release_all m xid )
    ( atomic_add . ( arc_get [TxnMgrImpl] . m a ) aborts 1 )
}

// ── visibility ─────────────────────────────────────────────────────────

@ __snap_active Snapshot s i x → b {
    : ( Vec i ) act . s active
    ~ a act { ? == a x { ^ T } {} }
    ^ F
}

// Did `x` commit before the snapshot was taken? (`c` is the log from after that.)
@ snap_committed Clog c Snapshot s i x → b {
    ? == x XID_BOOT { ^ T } {}
    ? >= x . s xmax { ^ F } {}
    ? & >= x . s xmin ( __snap_active s x ) { ^ F } {}
    ^ == ( clog_at c x ) XS_COMMITTED
}

@ snap_copy Snapshot s → Snapshot { ^ @ Snapshot { . s xid . s cid . s xmin . s xmax ( vec_clone [i] . s active ) } }

// Is the version `t` (a tuple's bytes) part of what snapshot `s` sees?
@ tuple_visible Clog c Snapshot s ( Slice u ) t → b {
    : i xmin ( th_xmin t )
    ? == xmin . s xid {
        ? >= ( th_cmin t ) . s cid { ^ F } {}
    } {
        ? ! ( snap_committed c s xmin ) { ^ F } {}
    }
    : i xmax ( th_xmax t )
    ? == xmax 0 { ^ T } {}
    ? == xmax . s xid { ^ >= ( th_cmax t ) . s cid } {}
    ^ ! ( snap_committed c s xmax )
}

// Is the version `t` one that no snapshot sees, now or later? Its maker
// aborted, or the transaction that deleted it committed and is below `horizon`
// (txn_horizon). Or the transaction that asks made it and deleted it, in an
// earlier statement: whether it commits or not, no other ever sees it.
@ tuple_dead Clog c Horizon horizon ( Slice u ) t → b {
    : i xmax ( th_xmax t )
    ? & & != xmax 0 == xmax . horizon xid & == xmax ( th_xmin t ) < ( th_cmax t ) . horizon cid { ^ T } {}
    ? & != xmax 0 < xmax . horizon below { ? == ( clog_at c xmax ) XS_COMMITTED { ^ T } {} } {}
    ^ == ( clog_at c ( th_xmin t ) ) XS_ABORTED
}

// ── the lock manager ───────────────────────────────────────────────────

@ __lk_compat i a i b → b { ^ & == a LK_S == b LK_S }

@ __lk_hash i x → i { ^ ( hash_int ^^ x >> x 32 ) }

@ __lk_get ( HashMap i i ) m i k → i {
    ^ ?? ( map_get [i i] m k \ i x → i { ^ ( __lk_hash x ) } \ i a i b → b { ^ == a b } ) { T v → v F → -1 }
}

@ __lk_put ( HashMap i i ) m i k i v → v { : ?i _o ( map_set [i i] m k v \ i x → i { ^ ( __lk_hash x ) } \ i a i b → b { ^ == a b } ) }

@ __lk_del ( HashMap i i ) m i k → v { : ?i _o ( map_remove [i i] m k \ i x → i { ^ ( __lk_hash x ) } \ i a i b → b { ^ == a b } ) }

@ __lk_queue LockTable t i at → ( Vec LockEntry ) { ^ ( vec_at [( Vec LockEntry )] . t queues at ) }

// The place of the queue of `res`, an empty one when it has none yet.
@ __lk_open LockTable t i res → i {
    : i at ( __lk_get . t place res )
    ? >= at 0 { ^ at } {}
    : ~ i new ?? ( vec_pop [i] . t free ) { T k → k F → -1 }
    ? < new 0 {
        = new ( vec_len [( Vec LockEntry )] . t queues )
        ( vec_push [( Vec LockEntry )] . t queues ( vec_new [LockEntry] ) )
    } {}
    ( __lk_put . t place res new )
    ^ new
}

@ __lk_asked LockTable t i txn → ?( Vec i ) {
    ^ ( map_get [i ( Vec i )] . t asked txn \ i x → i { ^ ( __lk_hash x ) } \ i a i b → b { ^ == a b } )
}

// Whether something stands in the way of the request at place `k` of a queue: a
// holder, or a request that came before it (first come, first served), of
// another transaction and in a mode that conflicts. Each such transaction is
// put on `who` when `all`; else the first settles it.
@ __lk_blocked ( Vec LockEntry ) q i k b all ( Vec i ) who → b {
    : LockEntry me ( vec_at [LockEntry] q k )
    : ~ b any F
    : ~ i j 0
    ~ < j ( vec_len [LockEntry] q ) {
        : LockEntry e ( vec_at [LockEntry] q j )
        ? & & != . e txn . me txn | . e granted < j k ! ( __lk_compat . e mode . me mode ) {
            ? ! all { ^ T } {}
            = any T
            ( vec_push [i] who . e txn )
        } {}
        = j + j 1
    }
    ^ any
}

// The place of `txn`'s request in a queue that is not granted, or -1.
@ __lk_place ( Vec LockEntry ) q i txn → i {
    : ~ i k 0
    ~ < k ( vec_len [LockEntry] q ) {
        : LockEntry e ( vec_at [LockEntry] q k )
        ? & == . e txn txn ! . e granted { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Would `start` waiting close a cycle in the waits-for graph?
@ __lk_cycle LockTable t i start → b {
    : ( Set i ) seen ( set_new [i] )
    : ( Vec i ) todo ( vec_new [i] )
    ( vec_push [i] todo start )
    ~ > ( vec_len [i] todo ) 0 {
        : i cur ?? ( vec_pop [i] todo ) { T c → c F → -1 }
        : i res ( __lk_get . t waits cur )
        ? != res -1 {
            : ( Vec i ) who ( vec_new [i] )
            : ( Vec LockEntry ) q ( __lk_queue t ( __lk_get . t place res ) )
            : i k ( __lk_place q cur )
            ? >= k 0 { : b _b ( __lk_blocked q k T who ) } {}
            ~ w who {
                ? == w start { ^ T } {}
                ? ( set_add [i] seen w \ i x → i { ^ ( __lk_hash x ) } \ i a i b → b { ^ == a b } ) { ( vec_push [i] todo w ) } {}
            }
        } {}
    }
    ^ F
}

// One look at the request of `txn` for `res`: made if it has none yet. 1: it
// holds the lock, 0: waiting for it would deadlock (the request is withdrawn),
// none: it waits.
@ __lk_step LockTable t i txn i res i mode → ?i {
    : i at ( __lk_open t res )
    // Already held as strongly: nothing to do.
    : ( Vec LockEntry ) held ( __lk_queue t at )
    ~ e held { ? & & == . e txn txn . e granted >= . e mode mode { ^ @ ?i { T 1 } } {} }
    : ~ i mine ( __lk_place ( __lk_queue t at ) txn )
    : b first < mine 0
    ? first {
        = mine ( vec_len [LockEntry] ( __lk_queue t at ) )
        ( vec_push [LockEntry] ( __lk_queue t at ) @ LockEntry { res txn mode F } )
        ( __lk_note t txn res )
    } {}
    ? ! ( __lk_blocked ( __lk_queue t at ) mine F ( vec_new [i] ) ) {
        : LockEntry e ( vec_at [LockEntry] ( __lk_queue t at ) mine )
        ( vec_put [LockEntry] ( __lk_queue t at ) mine @ LockEntry { res txn . e mode T } )
        ? ! first { ( __lk_del . t waits txn ) } {}
        ^ @ ?i { T 1 }
    } {}
    ? first {
        ( __lk_put . t waits txn res )
        ? ( __lk_cycle t txn ) {
            : ?LockEntry _w ( vec_pop [LockEntry] ( __lk_queue t at ) )
            ( __lk_del . t waits txn )
            ^ @ ?i { T 0 }
        } {}
    } {}
    ^ @ ?i { F }
}

@ __lk_note LockTable t i txn i res → v {
    ?? ( __lk_asked t txn ) {
        T rs → ( vec_push [i] rs res )
        F → {
            : ( Vec i ) rs ( vec_new [i] )
            ( vec_push [i] rs res )
            : ?( Vec i ) _n ( map_set [i ( Vec i )] . t asked txn rs \ i x → i { ^ ( __lk_hash x ) } \ i a i b → b { ^ == a b } )
        }
    }
}

// Take every request of `txn` for `res` back, and the queue with the last one.
@ __lk_leave LockTable t i txn i res → v {
    : i at ( __lk_get . t place res )
    ? < at 0 { ^ } {}
    ( vec_retain [LockEntry] ( __lk_queue t at ) \ LockEntry e → b { ^ != . e txn txn } )
    ? == ( vec_len [LockEntry] ( __lk_queue t at ) ) 0 {
        ( __lk_del . t place res )
        ( vec_push [i] . t free at )
    } {}
}

// Take `res` in `mode` for `txn`, waiting while another transaction holds
// it in a mode that conflicts. F: the wait would deadlock — the request is
// withdrawn, and the caller aborts its transaction.
@ lock_acquire TxnMgr m i txn i res i mode → b {
    : TxnMgrImpl x ( arc_get [TxnMgrImpl] . m a )
    : i got ( locked_await [LockTable i] . x locks \ inout LockTable t → ?i { ^ ( __lk_step t txn res mode ) } )
    ? == got 0 { ( atomic_add . x deadlocks 1 ) ^ F } {}
    ^ T
}

// Release every lock `txn` holds or waits for (at its end).
@ lock_release_all TxnMgr m i txn → v {
    ( locked_update [LockTable] . ( arc_get [TxnMgrImpl] . m a ) locks \ inout LockTable t → v {
        ( __lk_del . t waits txn )
        ?? ( map_remove [i ( Vec i )] . t asked txn \ i x → i { ^ ( __lk_hash x ) } \ i a i b → b { ^ == a b } ) {
            T rs → { ~ res rs { ( __lk_leave t txn res ) } }
            F → {}
        }
    } )
}

// Wait until transaction `other` has finished (committed or aborted): ask
// for its id in shared mode — it holds it exclusively until it ends — and
// let go at once. F: the wait would deadlock.
@ txn_wait_for TxnMgr m i me i other → b {
    ? ! ( lock_acquire m me - 0 other LK_S ) { ^ F } {}
    ( locked_update [LockTable] . ( arc_get [TxnMgrImpl] . m a ) locks \ inout LockTable t → v { ( __lk_leave t me - 0 other ) } )
    ^ T
}
