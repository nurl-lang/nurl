// packages/nurldb/src/table.nu — rows of a table, through transactions.
//
//   ( tbl_insert st t x row full )         → i    the new version's TID
//   ( tbl_scan st tm snap t f )            → v    f gets (tid, row) for each
//                                                  version the snapshot sees;
//                                                  F from f stops the scan
//   ( tbl_fetch st tm snap t tid )         → ?( Vec Value )
//   ( tbl_update st tm x snap t tid row full ) → i  the new version's TID, or
//                                                  -1: not there to update
//   ( tbl_delete st tm x snap t tid )      → b    F: not there to delete
//
// An update or a delete first CLAIMS the version it replaces: under the
// page's write latch it sets the version's xmax to its own transaction.
// A version already claimed by a transaction that is still running is
// waited for (the latch let go first: nobody waits holding a latch), and
// then looked at again. One claimed by a transaction that committed after
// this one's snapshot was taken is a conflict this transaction cannot
// resolve under snapshot isolation: it panics with a serialization
// failure, which the statement's recover turns into an abort (db.nu). A
// wait that would close a cycle of waiting transactions is a deadlock,
// and ends the same way.
//
// A scan never calls out while it holds a latch: it copies a page, lets it
// go, and then hands the rows on it to `f` — which may itself read and
// change the table — one after the other in the same place: `f` copies what
// it keeps of one.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`
$ `page.nu`
$ `bufpool.nu`
$ `heap.nu`
$ `ovf.nu`
$ `txn.nu`
$ `value.nu`

// Where the next page for inserts comes from: pages that dead versions left
// with room, each here once, then the chain's end, which grows.
: Space {
    i end
    ( Vec i ) pages
    ( Set i ) listed
}

// Dead versions a statement does not come across again are looked for as the
// table grows: tbl_sweep looks at the chain's pages in turn, from `hand` on. A
// round that met none, with none made since it began, is the last until some
// transaction deletes, replaces or rolls back.
: Sweep {
    i hand
    i began  // `__gone` when the round began
    b met
    b idle
}

// Pages looked at each time inserts need another page.
: i SWEEP_PAGES 2

// A page goes on that list with this many bytes free.
: i ROOMY 2048

// A table as the storage layer knows it: its pages and its row shape.
// Shared by every thread working on the table.
: TableImpl {
    i id
    i root  // the first heap page
    Atomic last  // the page inserts go to
    ( Locked Space ) space
    Mutex pruning  // held while dead versions are taken out (db.nu's db_prune)
    Atomic claims  // versions deleted or replaced so far
    ( Locked Sweep ) sweep
    ( Vec i ) types  // column types, for decoding
}

: Table { ( Arc TableImpl ) a }

@ Table_share Table t → Table { ^ @ Table { ( arc_clone [TableImpl] . t a ) } }

@ Table_drop sink Table t → v {}

@ table_new i id i root i last ( Vec i ) types → Table {
    ^ @ Table { ( arc_new [TableImpl] @ TableImpl { id root ( atomic_new last ) ( locked_new [Space] @ Space { last ( vec_new [i] ) ( set_new [i] ) } ) ( mutex_new ) ( atomic_new 0 ) ( locked_new [Sweep] @ Sweep { root -1 F F } ) types } ) }
}

@ table_id Table t → i { ^ . ( arc_get [TableImpl] . t a ) id }

@ table_root Table t → i { ^ . ( arc_get [TableImpl] . t a ) root }

@ table_last Table t → i { ^ ( atomic_load . ( arc_get [TableImpl] . t a ) last ) }

// A transaction's statement: who writes, and in which command.
: TxnCtx {
    i xid
    i cid
}

// A version claim's verdict.
: i CLAIM_OK 0
: i CLAIM_MINE 1
: i CLAIM_GONE 2

// Insert `row`. `full` is called at most once, with the page inserts went to
// when the row does not fit there: it may take that page's dead versions out.
@ tbl_insert Store st Table tb TxnCtx x ( Vec Value ) row ( @ v i ) full → i {
    : TableImpl t ( arc_get [TableImpl] . tb a )
    // Long TEXT values out of line first (ovf.nu): what is left of a row
    // is larger than a page only with hundreds of columns.
    : ( Vec i ) ext ( ovf_place st row )
    : ( Vec u ) tup ( tuple_build_ext . x xid . x cid row ext )
    : ( Slice u ) tv ( slice_from_vec [u] tup )
    ? > ( slice_len [u] tv ) - - PAGE_SIZE HP_SLOTS 8 { ( panic `nurldb: a row larger than a page` ) } {}
    : ~ b asked F
    ~ T {
        : i pid ( atomic_load . t last )
        {
            : PageWrite pw ( pool_write . st pool pid )
            : i slot ( heap_put st pw tv )
            ? >= slot 0 { ^ ( tid_of pid slot ) } {}
        }
        ? asked { ( __next_page st t pid ) } { = asked T ( full pid ) }
    }
}

@ __pid_hash i x → i { ^ ( hash_int x ) }

// Page `pid` is full: give inserts another, unless another thread just did.
@ __next_page Store st TableImpl t i pid → v {
    ( locked_update [Space] . t space \ inout Space s → v {
        ? != ( atomic_load . t last ) pid { ^ } {}
        ?? ( vec_pop [i] . s pages ) {
            T p → {
                : b _r ( set_remove [i] . s listed p \ i x → i { ^ ( __pid_hash x ) } \ i a i b → b { ^ == a b } )
                ( atomic_store . t last p )
                ^
            }
            F → {}
        }
        : PageWrite np ( heap_new_page st )
        : i npid ( page_write_pid np )
        {
            : PageWrite old ( pool_write . st pool . s end )
            ( heap_link st old npid )
        }
        = . s end npid
        ( atomic_store . t last npid )
    } )
}

// Dead versions were taken out of page `pid`, and it has `room` bytes free.
@ tbl_has_room Table tb i pid i room → v {
    : TableImpl t ( arc_get [TableImpl] . tb a )
    ? < room ROOMY { ^ } {}
    ( locked_update [Space] . t space \ inout Space s → v {
        ? == ( atomic_load . t last ) pid { ^ } {}
        ? ( set_add [i] . s listed pid \ i x → i { ^ ( __pid_hash x ) } \ i a i b → b { ^ == a b } ) { ( vec_push [i] . s pages pid ) } {}
    } )
}

// Run `f` while no other thread takes versions out of the table.
@ tbl_pruning Table tb ( @ v ) f → v { ( mutex_with . ( arc_get [TableImpl] . tb a ) pruning f ) }

// The page `pid` of a table into `copy`, and the page after it (NO_PAGE at the end
// of the chain): what is on it can then be looked at with no latch held. (The
// overflow pages that its tuples name are never changed.)
@ tbl_page_copy Store st i pid ( Vec u ) copy → i {
    : PageRead pr ( pool_read . st pool pid )
    : ( Slice u ) p ( page_bytes pr )
    ( vec_resize_zeroed [u] copy PAGE_SIZE )
    ( slice_copy [u] ( slice_from_vec [u] copy ) p )
    ^ ( pg_next p )
}

// A page of a table and the versions on it that a snapshot sees, one after the
// other. A row is read into `row`, the same one each time: one that nobody keeps
// costs no memory.
: PageRows {
    Store st
    Clog clog
    Snapshot snap
    Horizon horizon  // below 0: the versions no snapshot sees are not looked for…
    ( Vec i ) dead  // …else their TIDs go here
    ( Vec u ) page
    i pid
    i at  // the slot of the version
    i slots
    ( Vec i ) outs
    ( Vec Value ) row
}

// (`width` is how many columns the table has.)
@ page_rows_new Store st TxnMgr tm Snapshot snap Horizon horizon i width → PageRows {
    ^ @ PageRows { ( Store_share st ) ( txn_clog tm ) snap horizon ( vec_new [i] ) ( vec_new [u] ) NO_PAGE 0 0 ( vec_new [i] ) ( nulls width ) }
}

// (A scan that does not look for the versions no snapshot sees.)
@ no_horizon → Horizon { ^ @ Horizon { 0 0 0 } }

// Go to the page `pid`; the one after it comes back.
@ rows_go inout PageRows r i pid → i {
    : i nx ( tbl_page_copy . r st pid . r page )
    = . r pid pid
    = . r at -1
    = . r slots ( hp_nslots ( slice_from_vec [u] . r page ) )
    ^ nx
}

// To the next version; F at the end of the page.
@ rows_step inout PageRows r → b {
    ~ T {
        = . r at + . r at 1
        ? >= . r at . r slots { ^ F } {}
        : ( Slice u ) tup ( hp_tuple ( slice_from_vec [u] . r page ) . r at )
        ? > ( slice_len [u] tup ) 0 {
            ? ( tuple_visible . r clog . r snap tup ) { ^ T } {}
            ? && != . . r horizon below 0 ( tuple_dead . r clog . r horizon tup ) { ( vec_push [i] . r dead ( rows_tid r ) ) } {}
        } {}
    }
}

@ rows_tid PageRows r → i { ^ ( tid_of . r pid . r at ) }

// Read the version's columns into `r.row`: those whose type in `types` has no minus
// (value.nu's row_decode_into).
@ rows_read inout PageRows r ( Vec i ) types → v {
    ( tuple_row_into . r st ( hp_tuple ( slice_from_vec [u] . r page ) . r at ) types . r outs . r row )
}

// Read the version at `tid`, on any page of the table, the same way; F when the
// snapshot does not see it.
@ rows_fetch inout PageRows r i tid ( Vec i ) types → b {
    : PageRead pr ( pool_read . . r st pool ( tid_pid tid ) )
    : ( Slice u ) tup ( hp_tuple ( page_bytes pr ) ( tid_slot tid ) )
    ? == ( slice_len [u] tup ) 0 { ^ F } {}
    ? ( tuple_visible . r clog . r snap tup ) { ( tuple_row_into . r st tup types . r outs . r row ) ^ T } {}
    ? && != . . r horizon below 0 ( tuple_dead . r clog . r horizon tup ) { ( vec_push [i] . r dead tid ) } {}
    ^ F
}

// The row `r.row`, for who keeps it.
@ rows_take inout PageRows r → ( Vec Value ) { ^ ( mem_replace [( Vec Value )] . r row ( nulls ( vec_len [Value] . r row ) ) ) }

// What page `pid` holds for db.nu's db_prune.
: PageLook {
    ( Vec i ) dead  // the versions no snapshot sees
    b dying  // some that a snapshot may still see are deleted
    i next
}

@ tbl_look Store st TxnMgr tm i pid Horizon horizon → PageLook {
    : ( Vec i ) dead ( vec_new [i] )
    : ~ b dying F
    : Clog clog ( txn_clog tm )
    : PageRead pr ( pool_read . st pool pid )
    : ( Slice u ) p ( page_bytes pr )
    : i ns ( hp_nslots p )
    : ~ i k 0
    ~ < k ns {
        : ( Slice u ) tup ( hp_tuple p k )
        ? > ( slice_len [u] tup ) 0 {
            ? ( tuple_dead clog horizon tup ) { ( vec_push [i] dead ( tid_of pid k ) ) } {
                ? != ( th_xmax tup ) 0 { ? != ( clog_at clog ( th_xmax tup ) ) XS_ABORTED { = dying T } {} } {}
            }
        } {}
        = k + k 1
    }
    ^ @ PageLook { dead dying ( pg_next p ) }
}

@ __gone TxnMgr tm TableImpl t → i { ^ + ( atomic_load . t claims ) ( txn_aborts tm ) }

// The dead versions of the next SWEEP_PAGES pages of the round, none when the
// last round left nothing to look for.
@ tbl_sweep Store st TxnMgr tm Table tb Horizon horizon → ( Vec i ) {
    : TableImpl t ( arc_get [TableImpl] . tb a )
    ^ ( locked_apply [Sweep ( Vec i )] . t sweep \ inout Sweep s → ( Vec i ) {
        : ( Vec i ) out ( vec_new [i] )
        : i now ( __gone tm t )
        ? & . s idle == now . s began { ^ out } {}
        : ~ i k 0
        ~ < k SWEEP_PAGES {
            ? == . s hand . t root {
                = . s idle & ! . s met == now . s began
                = . s began now
                = . s met F
                ? . s idle { ^ out } {}
            } {}
            : PageLook l ( tbl_look st tm . s hand horizon )
            ? | . l dying > ( vec_len [i] . l dead ) 0 { = . s met T } {}
            ( vec_append [i] out . l dead )
            = . s hand ? == . l next NO_PAGE . t root . l next
            = k + k 1
        }
        ^ out
    } )
}

// Every page of the chain, in order (a parallel scan deals them out).
@ tbl_pages Store st Table tb → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i pid ( table_root tb )
    ~ != pid NO_PAGE {
        ( vec_push [i] out pid )
        : PageRead pr ( pool_read . st pool pid )
        = pid ( pg_next ( page_bytes pr ) )
    }
    ^ out
}

@ table_types Table tb → ( Vec i ) { ^ ( vec_clone [i] . ( arc_get [TableImpl] . tb a ) types ) }

// Call `f` with each version of `t` that `snap` sees, page by page.
@ tbl_scan Store st TxnMgr tm Snapshot snap Table tb ( @ b i ( Vec Value ) ) f → v {
    : ( Vec i ) types ( table_types tb )
    : ~ PageRows r ( page_rows_new st tm ( snap_copy snap ) ( no_horizon ) ( vec_len [i] types ) )
    : ~ i next ( table_root tb )
    ~ != next NO_PAGE {
        = next ( rows_go r next )
        ~ ( rows_step r ) {
            ( rows_read r types )
            ? ! ( f ( rows_tid r ) . r row ) { ^ } {}
        }
    }
}

// Call `f` with every version in `t` whose maker did not abort, seen or
// not by any snapshot: what an index built now must hold (a transaction
// still running may commit its versions). `types` as rows_read's.
@ tbl_scan_all Store st TxnMgr tm Table tb ( Vec i ) types ( @ b i ( Vec Value ) ) f → v {
    : Clog clog ( txn_clog tm )
    : ~ ( Vec u ) page ( vec_new [u] )
    : ~ ( Vec i ) outs ( vec_new [i] )
    : ~ ( Vec Value ) row ( nulls ( vec_len [i] . ( arc_get [TableImpl] . tb a ) types ) )
    : ~ i next ( table_root tb )
    ~ != next NO_PAGE {
        : i pid next
        = next ( tbl_page_copy st pid page )
        : ( Slice u ) p ( slice_from_vec [u] page )
        : i ns ( hp_nslots p )
        : ~ i k 0
        ~ < k ns {
            : ( Slice u ) tup ( hp_tuple p k )
            ? && > ( slice_len [u] tup ) 0 != ( clog_at clog ( th_xmin tup ) ) XS_ABORTED {
                ( tuple_row_into st tup types outs row )
                ? ! ( f ( tid_of pid k ) row ) { ^ } {}
            } {}
            = k + k 1
        }
    }
}

// The row at `tid` if `snap` sees that version.
@ tbl_fetch Store st TxnMgr tm Snapshot snap Table tb i tid → ?( Vec Value ) {
    : ( Vec i ) types ( table_types tb )
    : ~ PageRows r ( page_rows_new st tm ( snap_copy snap ) ( no_horizon ) ( vec_len [i] types ) )
    ? ( rows_fetch r tid types ) { ^ @ ?( Vec Value ) { T ( rows_take r ) } } {}
    ^ @ ?( Vec Value ) { F }
}

@ abort_serialization → v {
    ( panic `nurldb: could not serialize access due to a concurrent update` )
}

@ abort_deadlock → v {
    ( panic `nurldb: deadlock detected — this transaction was chosen to abort` )
}

// Claim the version at `tid` for `x` (set its xmax): CLAIM_OK, CLAIM_MINE
// when this statement's own transaction already did, or CLAIM_GONE when the
// version is not there. Waits out a running claimant; panics on a
// conflict that snapshot isolation cannot resolve.
@ tbl_claim Store st TxnMgr tm TxnCtx x Snapshot snap Table tb i tid → i {
    ~ T {
        : ~ i holder 0
        {
            : PageWrite pw ( pool_write . st pool ( tid_pid tid ) )
            : ( Slice u ) p ( page_bytes_mut pw )
            : ( Slice u ) tup ( hp_tuple p ( tid_slot tid ) )
            ? == ( slice_len [u] tup ) 0 { ^ CLAIM_GONE } {}
            : i xmax ( th_xmax tup )
            ? == xmax . x xid { ^ CLAIM_MINE } {}
            : i st0 ? == xmax 0 XS_ABORTED ( clog_get tm xmax )
            ? == st0 XS_ABORTED {
                ( heap_set_x st pw ( tid_slot tid ) . x xid . x cid 0 )
                ( atomic_add . ( arc_get [TableImpl] . tb a ) claims 1 )
                ^ CLAIM_OK
            } {}
            ? == st0 XS_COMMITTED {
                // Gone before this snapshot: not there for it at all.
                ? ( snap_committed ( txn_clog tm ) snap xmax ) { ^ CLAIM_GONE } {}
                ( abort_serialization )
            } {}
            = holder xmax
        }
        // Running: wait for it to end, holding no latch, then look again.
        ? ! ( txn_wait_for tm . x xid holder ) { ( abort_deadlock ) } {}
    }
}

@ tbl_delete Store st TxnMgr tm TxnCtx x Snapshot snap Table t i tid → b {
    ^ == ( tbl_claim st tm x snap t tid ) CLAIM_OK
}

// Replace the row at `tid` with `row`: the old version claimed, a new one
// inserted (`full` as for tbl_insert). CLAIM_MINE (this statement already replaced it — reached again
// through an index, say) and CLAIM_GONE leave it be: -1.
@ tbl_update Store st TxnMgr tm TxnCtx x Snapshot snap Table t i tid ( Vec Value ) row ( @ v i ) full → i {
    ? != ( tbl_claim st tm x snap t tid ) CLAIM_OK { ^ -1 } {}
    ^ ( tbl_insert st t x row full )
}
