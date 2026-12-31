// packages/nurldb/src/db.nu — a database: its files, its catalog, its
// transactions, and what a crash leaves behind.
//
// A database is a directory:
//
//   lock   held (pfile_try_lock) by the one Db that has the directory open:
//          a second open — another process, or this one again — is
//          refused instead of writing the same files. The lock goes with
//          db_close, db_crash or the process.
//   data   the pages (page.nu); page 0 is the meta page
//   log    the write-ahead log (wal.nu)
//   clog   every transaction's fate as of the last checkpoint
//
// The meta page, after the common header:
//
//   32  u64 magic        "NURLDB01"
//   40  u32 version      2: a TEXT value may be kept out of line on
//                        overflow pages (ovf.nu), which version 1 —
//                        nurldb 0.1 and 0.2 — cannot read. 3: the log may
//                        say that dead row versions were taken out of a
//                        page, which an earlier nurldb does not redo. 4:
//                        its indexes were made by a nurldb that splits
//                        their nodes by bytes; one split by the number of
//                        its entries could lose some, and what an earlier
//                        nurldb wrote of it in the log may not fit. An
//                        older database is read as before, but for such
//                        records. It is marked version 4 before anything
//                        in it is changed, so that no older nurldb takes
//                        up an index that is half made, and then has its
//                        indexes made again from its tables
//   44  u32 nurldb_tables root      the catalog's own tables (heap
//   48  u32 nurldb_columns root     tables like any other, made by the
//   52  u32 nurldb_indexes root     bootstrap transaction)
//   56  u64 next xid     as of the last checkpoint
//   64  u64 redo LSN     where recovery starts: every page change before
//                        it is in the data file
//   72  u64 next object id
//   80  u32 1 while the indexes are being made again: whatever ends the
//                        process before the checkpoint after that, it is
//                        begun anew
//
// Open. An empty directory is bootstrapped. Otherwise the log's torn tail
// (a crash in the middle of an append) is cut off, every record from the
// redo LSN on is applied to a page whose LSN is below it (redo is
// idempotent), the commit and abort records update the clog, and every
// transaction the log does not see end is aborted — its versions become
// invisible, which is all a rollback has to do under MVCC. Then a
// checkpoint, and the log starts afresh.
//
// Checkpoint. Statements hold the checkpoint latch shared; a checkpoint
// takes it exclusively, so it sees no statement in flight: every dirty
// page is written (each after the log up to its LSN), the clog file is
// replaced, and the meta page records the new redo LSN. The first change
// to a page after a checkpoint logs the whole page (a full-page image),
// so a page torn by a power cut in the middle of its write is rebuilt by
// redo from that image rather than read back broken.
//
// Transaction ids are logged in blocks (R_META), and a checkpoint records
// the end of the last block as the next id: recovery hands out ids above
// every one a crashed run could have given away, even to a transaction
// that left nothing but its tuples.
//
// Dead versions. A version that no snapshot sees any more (txn.nu's
// tuple_dead) is taken out by a statement that changes the table: one it
// came across on the way to its rows or in a unique key's check, or one on
// a page the table's inserts have filled, or on the next pages of a round
// through the table (table.nu's tbl_sweep). Its index entries go first,
// then the version (db_prune), each logged in that order: after a crash an
// entry always names a version of its key. A table stays within a small
// factor of the rows it holds, unless an old snapshot stays open.
//
// Locks, in the order they are taken: a table's lock (shared by every
// statement that changes rows, exclusive for CREATE INDEX), a unique
// key's lock, a row version's writer (txn_wait_for), then page latches
// — a statement never waits for a lock while it holds a latch.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/rwlock.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/sort.nu`
$ `page.nu`
$ `wal.nu`
$ `bufpool.nu`
$ `logrec.nu`
$ `value.nu`
$ `heap.nu`
$ `txn.nu`
$ `table.nu`
$ `keys.nu`
$ `btree.nu`

: i META_MAGIC 3544395820347757646
: i META_VERSION 4
// Before this version a node could be split so that its entries did not fit: the
// indexes of such a database are made again when it is opened (__renew_indexes).
: i META_INDEXES 4
: i M_MAGIC 32
: i M_VERSION 40
: i M_TABLES 44
: i M_COLUMNS 48
: i M_INDEXES 52
: i M_NEXT_XID 56
: i M_REDO 64
: i M_NEXT_OID 72
: i M_RENEWING 80

// Ids are logged this many at a time.
: i XID_BLOCK 1024
: i RM_XID_BOUND 1

// Lock resources: a table's, a unique key's (transaction ids are the
// negative ones, txn.nu).
: i RES_TABLE 1099511627776
: i RES_KEY 2199023255552
: i RES_KEY_MASK 1099511627775

// ── the catalog ────────────────────────────────────────────────────────

: ColDef {
    String name
    i ty
    b notnull
}

: IndexDef {
    String name
    Index ix
    b primary
}

// What a statement needs of a table: shared, never changed (CREATE INDEX
// makes a new one).
: TableMeta {
    i id
    String name
    ( Vec ColDef ) cols
    ( Vec i ) types
    Table t
    ( Vec IndexDef ) indexes
}

: TableInfo { ( Arc TableMeta ) a }

@ TableInfo_share TableInfo t → TableInfo { ^ @ TableInfo { ( arc_clone [TableMeta] . t a ) } }

@ TableInfo_drop sink TableInfo t → v {}

@ ti_meta TableInfo t → TableMeta { ^ ( arc_get [TableMeta] . t a ) }

: CatState {
    ( Vec TableInfo ) tables
    ( HashMap String i ) places  // where each is among them, by name
}

// The place of the table `name`, -1 when there is none.
@ __cat_place CatState c String name → i {
    ^ ?? ( map_get [String i] . c places name \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
        T at → at
        F → -1
    }
}

// ── the database ───────────────────────────────────────────────────────

: DbImpl {
    String dir
    Store st
    TxnMgr tm
    PFile data
    ( RwLocked CatState ) cat
    // Statements shared, a checkpoint exclusive.
    ( RwLocked i ) ckpt
    // DDL, one at a time.
    Mutex ddl
    Atomic next_oid
    Atomic xid_bound
    Table sys_tables
    Table sys_columns
    Table sys_indexes
    // The directory's lock: held until db_close or db_crash lets it go.
    ( Locked ? PFile ) lock
}

: Db { ( Arc DbImpl ) a }

@ Db_share Db d → Db { ^ @ Db { ( arc_clone [DbImpl] . d a ) } }

@ Db_drop sink Db d → v {}

@ db_impl Db d → DbImpl { ^ ( arc_get [DbImpl] . d a ) }

@ db_store Db d → Store { ^ ( mem_dup . ( db_impl d ) st ) }

@ db_txnmgr Db d → TxnMgr { ^ ( mem_dup . ( db_impl d ) tm ) }

@ __path String dir s leaf → String { ^ ( string_concat ( string_clone dir ) ( string_from leaf ) ) }

// ── the system tables' rows ────────────────────────────────────────────

@ __types2 i a i b → ( Vec i ) { : ( Vec i ) t ( vec_new [i] ) ( vec_push [i] t a ) ( vec_push [i] t b ) ^ t }

@ sys_tables_types → ( Vec i ) {
    : ( Vec i ) t ( __types2 TY_INT TY_TEXT )
    ( vec_push [i] t TY_INT )
    ^ t
}

@ sys_columns_types → ( Vec i ) {
    : ( Vec i ) t ( __types2 TY_INT TY_INT )
    ( vec_push [i] t TY_TEXT ) ( vec_push [i] t TY_INT ) ( vec_push [i] t TY_BOOL )
    ^ t
}

@ sys_indexes_types → ( Vec i ) {
    : ( Vec i ) t ( __types2 TY_INT TY_INT )
    ( vec_push [i] t TY_TEXT ) ( vec_push [i] t TY_INT ) ( vec_push [i] t TY_TEXT )
    ( vec_push [i] t TY_BOOL ) ( vec_push [i] t TY_BOOL )
    ^ t
}

@ __vint Value v → i { ^ ?? v { VInt x → x _ → 0 } }

@ __vbool Value v → b { ^ ?? v { VBool x → x _ → F } }

@ __vtext Value v → String { ^ ?? v { VText s → ( string_clone s ) _ → ( string_new ) } }

// ── transactions ───────────────────────────────────────────────────────

: Txn {
    i xid
    Snapshot snap
    i cid
    b wrote
}

@ db_begin Db d → Txn {
    : DbImpl x ( db_impl d )
    : i xid ( txn_begin . x tm )
    // Ids are logged a block at a time, ahead of their use.
    ? >= xid ( atomic_load . x xid_bound ) {
        : i bound + xid XID_BLOCK
        : ( Vec u ) r ( rec_new R_META 13 )
        ( rec_u32 r RM_XID_BOUND )
        ( rec_u64 r bound )
        : i _l ( wal_append . . x st wal ( slice_from_vec [u] r ) )
        : i _m ( atomic_max . x xid_bound bound )
    } {}
    ^ @ Txn { xid ( txn_snapshot . x tm xid 0 ) 0 F }
}

// A statement of `x` begins: it sees what the earlier ones did.
@ db_statement inout Txn x → v {
    = . x cid + . x cid 1
    = . . x snap cid . x cid
}

// Commit under the checkpoint latch, shared: a checkpoint sees the commit
// whole — its record before the redo point and its clog entry in the file
// the checkpoint writes — or not at all (its record after the redo point,
// replayed). Interleaved, the record could fall before the redo point while
// the clog written still said running, and recovery aborted a commit that
// had been acknowledged.
@ db_commit Db d Txn x → v {
    : DbImpl dx ( db_impl d )
    : ( RGuard i ) g ( rw_read [i] . dx ckpt )
    ? . x wrote { ( txn_commit . dx tm . . dx st wal . x xid ) } { ( txn_finish_readonly . dx tm . x xid ) }
}

@ db_abort Db d Txn x → v {
    : DbImpl dx ( db_impl d )
    ( txn_abort . dx tm . . dx st wal . x xid )
}

@ __bt_image_db Store st PageWrite pw → v { : i _l ( log_page_image st pw ) }

@ __ctx Txn x → TxnCtx { ^ @ TxnCtx { . x xid . x cid } }

// Take `res` in `mode` for the transaction, or end the statement: the
// wait would have closed a cycle.
@ __lock Db d Txn x i res i mode → v {
    ? ! ( lock_acquire . ( db_impl d ) tm . x xid res mode ) { ( abort_deadlock ) } {}
}

// ── rows, with their indexes ───────────────────────────────────────────

// Make `row` fit the table: one value per column, of the column's type (an
// INT given for a REAL column becomes one), NOT NULL kept.
@ db_coerce_row TableMeta m ( Vec Value ) row → ( Vec Value ) {
    : i n ( vec_len [ColDef] . m cols )
    ? != ( vec_len [Value] row ) n {
        ( panic_with ( string_concat ( string_from `nurldb: ` ) ( string_concat ( string_clone . m name ) ( string_from ` has a different number of columns` ) ) ) )
    } {}
    : ( Vec Value ) out ( vec_with_cap [Value] n )
    : ~ i k 0
    ~ < k n {
        : ColDef c ( vec_at [ColDef] . m cols k )
        : Value v ( vec_at [Value] row k )
        : i vt ( val_type v )
        ? == vt 0 {
            ? . c notnull {
                ( panic_with ( string_concat ( string_from `nurldb: NULL in the NOT NULL column ` ) ( string_clone . c name ) ) )
            } {}
            ( vec_push [Value] out @ Value { VNull } )
        } {
            ? == vt . c ty { ( vec_push [Value] out ( val_clone v ) ) } {
                ? & == vt TY_INT == . c ty TY_REAL {
                    ( vec_push [Value] out @ Value { VReal # f ( __vint v ) } )
                } {
                    ( panic_with ( string_concat ( string_concat ( string_from `nurldb: a ` ) ( string_from ( ty_name vt ) ) ) ( string_concat ( string_from ` value for the column ` ) ( string_concat ( string_clone . c name ) ( string_concat ( string_from ` of type ` ) ( string_from ( ty_name . c ty ) ) ) ) ) ) )
                }
            }
        }
        = k + k 1
    }
    ^ out
}

// The bytes of `key` that name its columns (all but the TID).
@ __key_prefix ( Vec u ) key → ( Slice u ) { ^ ( slice_prefix [u] ( slice_from_vec [u] key ) - ( vec_len [u] key ) 8 ) }

@ __key_hash ( Slice u ) b i salt → i {
    : ~ i h ^^ -3750763034362895579 salt
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        = h * ^^ h ( slice_byte b k ) 1099511628211
        = k + k 1
    }
    ^ h
}

// A unique index may hold `key` for `x` only when no other version with
// the same columns is live or may yet be. Every insert of a key takes the
// key's lock until its transaction ends, so no other running transaction
// is inserting it; a version another one is deleting is waited for — it
// is back if that one aborts.
//
// The scan reads a copy of the index page: by the time the version an entry
// names is looked at, it may have been taken out and its TID given to another
// row. So a version that would refuse the key, or be waited for, is asked for
// its own key first.
@ __check_unique Db d Txn x TableMeta m IndexDef idef ( Vec u ) key → v {
    : DbImpl dx ( db_impl d )
    : ( Slice u ) pre ( __key_prefix key )
    : i res | RES_KEY & ( __key_hash pre ( index_id . idef ix ) ) RES_KEY_MASK
    ( __lock d x res LK_X )
    : ( Vec i ) dead ( vec_new [i] )
    ~ T {
        ( vec_clear [i] dead )
        : ~ i wait_for 0
        : ~ b dup F
        : ( Vec u ) lo ( key_lo pre )
        : ( Vec u ) hi ( key_hi pre )
        ( bt_scan . dx st . idef ix ( slice_from_vec [u] lo ) ( slice_from_vec [u] hi ) \ ( Slice u ) k → b {
            : i tid ( key_tid k )
            : PageRead pr ( pool_read . . dx st pool ( tid_pid tid ) )
            : ( Slice u ) tup ( hp_tuple ( page_bytes pr ) ( tid_slot tid ) )
            ? == ( slice_len [u] tup ) 0 { ^ T } {}
            : i xmin ( th_xmin tup )
            : i xmax ( th_xmax tup )
            : i smin ? == xmin . x xid XS_COMMITTED ( clog_get . dx tm xmin )
            ? == smin XS_ABORTED { ( vec_push [i] dead tid ) ^ T } {}
            ? & == xmin . x xid == xmax . x xid {
                ? < ( th_cmax tup ) . x cid { ( vec_push [i] dead tid ) } {}
                ^ T
            } {}
            ? & != smin XS_RUNNING == xmax . x xid { ^ T } {}
            : i smax ? | == smin XS_RUNNING == xmax 0 XS_ABORTED ( clog_get . dx tm xmax )
            ? == smax XS_COMMITTED { ( vec_push [i] dead tid ) ^ T } {}
            ? ! ( slice_bytes_eq ( slice_from_vec [u] ( index_key . idef ix ( tuple_row_full . dx st tup ( index_reads . idef ix . m types ) ) tid ) ) k ) { ^ T } {}
            ? == smin XS_RUNNING { = wait_for xmin ^ F } {}
            ? == smax XS_RUNNING { = wait_for xmax ^ F } {}
            = dup T
            ^ F
        } )
        ? dup {
            ( panic_with ( string_concat ( string_from `nurldb: duplicate key in the unique index ` ) ( string_clone . idef name ) ) )
        } {}
        ? == wait_for 0 { ( db_prune d x m dead ) ^ } {}
        ? ! ( txn_wait_for . dx tm . x xid wait_for ) { ( abort_deadlock ) } {}
    }
}

// Take the versions `tids` that no snapshot sees any more out of the table:
// their entries out of every index first, then the versions, so that no
// entry ever names a free TID. The rest of `tids` stay. The caller holds the
// table's lock (db_writable) and no latch: `m` has every index there is.
//
// One thread at a time per table: a TID freed by one could else be given to
// a new version, of the same key, whose entry another then took out.
@ db_prune Db d Txn x TableMeta m ( Vec i ) tids → v {
    ? == ( vec_len [i] tids ) 0 { ^ } {}
    ( tbl_pruning . m t \ → v { ( __prune d x m tids ) } )
}

@ __prune Db d Txn x TableMeta m ( Vec i ) tids → v {
    : DbImpl dx ( db_impl d )
    : Horizon horizon ( txn_horizon . dx tm . x xid . x cid )
    : Clog clog ( txn_clog . dx tm )
    : i n ( vec_len [i] tids )
    : ~ i k 0
    ~ < k n {
        // The ones that follow each other on one page.
        : i pid ( tid_pid ( vec_at [i] tids k ) )
        : ( Vec i ) slots ( vec_new [i] )
        : ( Vec ( Vec u ) ) keys ( vec_new [( Vec u )] )
        {
            : PageRead pr ( pool_read . . dx st pool pid )
            ~ & < k n == ( tid_pid ( vec_at [i] tids k ) ) pid {
                : i tid ( vec_at [i] tids k )
                : ( Slice u ) tup ( hp_tuple ( page_bytes pr ) ( tid_slot tid ) )
                ? > ( slice_len [u] tup ) 0 {
                    ? ( tuple_dead clog horizon tup ) {
                        ( vec_push [i] slots ( tid_slot tid ) )
                        ? > ( vec_len [IndexDef] . m indexes ) 0 {
                            : ( Vec Value ) row ( tuple_row_full . dx st tup . m types )
                            ~ idef . m indexes { ( vec_push [( Vec u )] keys ( index_key . idef ix row tid ) ) }
                        } {}
                    } {}
                } {}
                = k + k 1
            }
        }
        ? > ( vec_len [i] slots ) 0 {
            : ~ i j 0
            ~ < j ( vec_len [( Vec u )] keys ) {
                : IndexDef idef ( vec_at [IndexDef] . m indexes % j ( vec_len [IndexDef] . m indexes ) )
                : b _was ( bt_delete . dx st . idef ix ( slice_from_vec [u] ( vec_at [( Vec u )] keys j ) ) )
                = j + j 1
            }
            : ~ i room 0
            {
                : PageWrite pw ( pool_write . . dx st pool pid )
                ( heap_free . dx st pw slots )
                = room ( hp_room ( page_bytes_mut pw ) )
            }
            ( tbl_has_room . m t pid room )
        } {}
    }
}

// Page `pid` of the table is full, and inserts need another: take the dead
// versions out of it, and out of the next pages of the table's round.
@ __make_room Db d Txn x TableMeta m i pid → v {
    : DbImpl dx ( db_impl d )
    : Horizon horizon ( txn_horizon . dx tm . x xid . x cid )
    ( db_prune d x m . ( tbl_look . dx st . dx tm pid horizon ) dead )
    ( db_prune d x m ( tbl_sweep . dx st . dx tm . m t horizon ) )
}

// Add the entries of the version `row` at `tid` to every index of the
// table.
@ __index_row Db d Txn x TableMeta m ( Vec Value ) row i tid → v {
    : DbImpl dx ( db_impl d )
    ~ idef . m indexes {
        : ( Vec u ) key ( index_key . idef ix row tid )
        ? ( index_unique . idef ix ) { ( __check_unique d x m idef key ) } {}
        ( bt_insert . dx st . idef ix ( slice_from_vec [u] key ) )
    }
}

// Insert `row` (already coerced) into the table: its TID.
@ db_insert Db d inout Txn x TableInfo ti ( Vec Value ) row → i {
    : DbImpl dx ( db_impl d )
    : TableMeta m ( ti_meta ti )
    ( __lock d x + RES_TABLE . m id LK_S )
    = . x wrote T
    : i tid ( tbl_insert . dx st . m t ( __ctx x ) row \ i pid → v { ( __make_room d x m pid ) } )
    ( __index_row d x m row tid )
    ^ tid
}

// Replace the version at `tid` with `row`: the new version's TID, or -1
// when this statement already replaced it.
@ db_update Db d inout Txn x TableInfo ti i tid ( Vec Value ) row → i {
    : DbImpl dx ( db_impl d )
    : TableMeta m ( ti_meta ti )
    ( __lock d x + RES_TABLE . m id LK_S )
    = . x wrote T
    : i nt ( tbl_update . dx st . dx tm ( __ctx x ) . x snap . m t tid row \ i pid → v { ( __make_room d x m pid ) } )
    ? >= nt 0 { ( __index_row d x m row nt ) } {}
    ^ nt
}

@ db_delete Db d inout Txn x TableInfo ti i tid → b {
    : DbImpl dx ( db_impl d )
    : TableMeta m ( ti_meta ti )
    ( __lock d x + RES_TABLE . m id LK_S )
    = . x wrote T
    ^ ( tbl_delete . dx st . dx tm ( __ctx x ) . x snap . m t tid )
}

// ── catalog lookups ────────────────────────────────────────────────────

@ db_table Db d String name → ?TableInfo {
    : ( RGuard CatState ) g ( rw_read [CatState] . ( db_impl d ) cat )
    : CatState c ( rguard_get [CatState] g )
    ^ ?? ( vec_get [TableInfo] . c tables ( __cat_place c name ) ) {
        T t → @ ?TableInfo { T ( TableInfo_share t ) }
        F → @ ?TableInfo { F }
    }
}

// The table a statement of `x` is to change, with its lock held until `x`
// ends: every index the table has is in what comes back, and none is added
// before then (one CREATE INDEX made while this waited is there).
@ db_writable Db d Txn x String name → ?TableInfo {
    ?? ( db_table d name ) {
        T t → { ( __lock d x + RES_TABLE . ( ti_meta t ) id LK_S ) }
        F → { ^ @ ?TableInfo { F } }
    }
    ^ ( db_table d name )
}

@ db_table_names Db d → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( RGuard CatState ) g ( rw_read [CatState] . ( db_impl d ) cat )
    : CatState c ( rguard_get [CatState] g )
    ~ t . c tables { ( vec_push [String] out ( string_clone . ( ti_meta t ) name ) ) }
    ^ out
}

@ __cat_put Db d TableInfo ti → v {
    : ( WGuard CatState ) g ( rw_write [CatState] . ( db_impl d ) cat )
    ( wguard_update [CatState] g \ inout CatState c → v {
        // (A table keeps its name for life.)
        : String name . ( ti_meta ti ) name
        : i at ( __cat_place c name )
        ? >= at 0 {
            ( vec_put [TableInfo] . c tables at ( TableInfo_share ti ) )
        } {
            : ?i _none ( map_set [String i] . c places ( string_clone name ) ( vec_len [TableInfo] . c tables ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
            ( vec_push [TableInfo] . c tables ( TableInfo_share ti ) )
        }
    } )
}

// ── DDL ────────────────────────────────────────────────────────────────

@ __next_oid Db d → i { ^ ( atomic_add . ( db_impl d ) next_oid 1 ) }

// Persist the meta page's object counter (logged with the DDL's rows).
@ __meta_set_oid Db d → v {
    : DbImpl x ( db_impl d )
    : PageWrite pw ( pool_write . . x st pool 0 )
    ( slice_put_u64_le ( page_bytes_mut pw ) M_NEXT_OID ( atomic_load . x next_oid ) )
    ( __bt_image_db . x st pw )
}

@ db_find_col TableMeta m String name → i {
    : ~ i k 0
    ~ < k ( vec_len [ColDef] . m cols ) {
        ? ( string_eq . ( vec_at [ColDef] . m cols k ) name name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// What `body` does in a transaction of its own, which it commits. When it
// fails, by its result or by a panic, the transaction is rolled back: its
// locks would stay for good, and whoever writes to the table wait for ever.
@ __ddl Db d ( @ !i String Txn ) body → !i String {
    : ~ Txn x ( db_begin d )
    ( db_statement x )
    = . x wrote T
    : ~ ! i String out @ !i String { F ( string_new ) }
    : !v PanicInfo r ( recover \ → v { = out ( body x ) } )
    ?? r { T _ → {} F p → { = out @ !i String { F ( string_clone . p msg ) } ( panic_info_free p ) } }
    ?? out { T _ → {} F _ → { ( db_abort d x ) } }
    ^ out
}

// CREATE TABLE: its id. `pk`: the columns of its primary key (a unique
// index named <table>_pkey), none when empty.
@ db_create_table Db d String name ( Vec ColDef ) cols ( Vec String ) pk → !i String {
    : DbImpl dx ( db_impl d )
    ( mutex_lock . dx ddl )
    : ~ ! i String out @ !i String { F ( string_from `nurldb: CREATE TABLE failed` ) }
    : !v PanicInfo r ( recover \ → v {
        = out ( __create_table d name cols pk )
    } )
    ?? r { T _ → {} F p → { = out @ !i String { F ( string_clone . p msg ) } ( panic_info_free p ) } }
    ( mutex_unlock . dx ddl )
    ^ out
}

@ __create_table Db d String name ( Vec ColDef ) cols ( Vec String ) pk → !i String {
    ?? ( db_table d name ) { T _ → { ^ @ !i String { F ( string_concat ( string_from `nurldb: the table already exists: ` ) ( string_clone name ) ) } } F → {} }
    // (its columns before the table is there, which the index comes after)
    ~ k pk {
        : ~ b there F
        ~ c cols { ? ( string_eq . c name k ) { = there T } {} }
        ? ! there { ^ @ !i String { F ( string_concat ( string_from `nurldb: no such column: ` ) ( string_clone k ) ) } } {}
    }
    ?? ( __ddl d \ Txn x → !i String { ^ ( __create_table_in d x name cols ) } ) {
        T id → {
            ? > ( vec_len [String] pk ) 0 {
                ?? ( __create_index d ( string_concat ( string_clone name ) ( string_from `_pkey` ) ) name pk T T ) {
                    T _ → {}
                    F e → { ^ @ !i String { F e } }
                }
            } {}
            ^ @ !i String { T id }
        }
        F e → { ^ @ !i String { F e } }
    }
}

@ __create_table_in Db d Txn x String name ( Vec ColDef ) cols → !i String {
    : DbImpl dx ( db_impl d )
    : i id ( __next_oid d )
    : i root {
        : PageWrite pw ( heap_new_page . dx st )
        ( page_write_pid pw )
    }
    : ( Vec Value ) trow ( vec_new [Value] )
    ( vec_push [Value] trow @ Value { VInt id } ) ( vec_push [Value] trow @ Value { VText ( string_clone name ) } ) ( vec_push [Value] trow @ Value { VInt root } )
    : i _t ( tbl_insert . dx st . dx sys_tables ( __ctx x ) trow \ i _p → v {} )
    : ( Vec i ) types ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [ColDef] cols ) {
        : ColDef c ( vec_at [ColDef] cols k )
        : ( Vec Value ) crow ( vec_new [Value] )
        ( vec_push [Value] crow @ Value { VInt id } ) ( vec_push [Value] crow @ Value { VInt k } )
        ( vec_push [Value] crow @ Value { VText ( string_clone . c name ) } ) ( vec_push [Value] crow @ Value { VInt . c ty } )
        ( vec_push [Value] crow @ Value { VBool . c notnull } )
        : i _c ( tbl_insert . dx st . dx sys_columns ( __ctx x ) crow \ i _p → v {} )
        ( vec_push [i] types . c ty )
        = k + k 1
    }
    : ( Vec ColDef ) cdefs ( vec_new [ColDef] )
    ~ c cols { ( vec_push [ColDef] cdefs @ ColDef { ( string_clone . c name ) . c ty . c notnull } ) }
    : TableInfo ti @ TableInfo { ( arc_new [TableMeta] @ TableMeta {
            id ( string_clone name ) cdefs ( vec_clone [i] types ) ( table_new id root root ( vec_clone [i] types ) ) ( vec_new [IndexDef] )
        } ) }
    ( __meta_set_oid d )
    ( db_commit d x )
    ( __cat_put d ti )
    ^ @ !i String { T id }
}

// CREATE [UNIQUE] INDEX: its id. Every version in the table goes in (a
// transaction still running may commit it); a unique index refuses a
// table with two live versions of a key.
@ db_create_index Db d String name String table ( Vec String ) cols b unique → !i String {
    : DbImpl dx ( db_impl d )
    ( mutex_lock . dx ddl )
    : ~ ! i String out @ !i String { F ( string_from `nurldb: CREATE INDEX failed` ) }
    : !v PanicInfo r ( recover \ → v {
        = out ( __create_index d name table cols unique F )
    } )
    ?? r { T _ → {} F p → { = out @ !i String { F ( string_clone . p msg ) } ( panic_info_free p ) } }
    ( mutex_unlock . dx ddl )
    ^ out
}

@ __create_index Db d String name String table ( Vec String ) cols b unique b primary → !i String {
    ^ ( __ddl d \ Txn x → !i String { ^ ( __create_index_in d x name table cols unique primary ) } )
}

@ __create_index_in Db d Txn x String name String table ( Vec String ) cols b unique b primary → !i String {
    : DbImpl dx ( db_impl d )
    : TableInfo ti ?? ( db_table d table ) { T t → t F → { ^ @ !i String { F ( string_concat ( string_from `nurldb: no such table: ` ) ( string_clone table ) ) } } }
    : TableMeta m ( ti_meta ti )
    : ( Vec i ) pos ( vec_new [i] )
    : ( Vec i ) types ( vec_new [i] )
    : String collist ( string_new )
    ~ cn cols {
        : i k ( db_find_col m cn )
        ? < k 0 { ^ @ !i String { F ( string_concat ( string_from `nurldb: no such column: ` ) ( string_clone cn ) ) } } {}
        ( vec_push [i] pos k )
        ( vec_push [i] types . ( vec_at [ColDef] . m cols k ) ty )
        ? > ( string_len collist ) 0 { ( string_push_char collist 44 ) } {}
        ( string_push_int collist k )
    }
    // Writers to the table wait (and are waited for).
    ( __lock d x + RES_TABLE . m id LK_X )
    : i id ( __next_oid d )
    : i anchor ( bt_create . dx st )
    : Index ix ( index_new id . m id anchor ( bt_anchor_root . dx st anchor ) pos types unique )
    : IndexDef idef @ IndexDef { ( string_clone name ) ( Index_share ix ) primary }
    // Every version, checked for uniqueness by the same rule as an insert.
    ( tbl_scan_all . dx st . dx tm . m t ( index_reads ix . m types ) \ i tid ( Vec Value ) row → b {
        : ( Vec u ) key ( index_key ix row tid )
        ? unique { ( __check_unique_build d x idef key tid ) } {}
        ( bt_insert . dx st ix ( slice_from_vec [u] key ) )
        ^ T
    } )
    : ( Vec Value ) irow ( vec_new [Value] )
    ( vec_push [Value] irow @ Value { VInt id } ) ( vec_push [Value] irow @ Value { VInt . m id } )
    ( vec_push [Value] irow @ Value { VText ( string_clone name ) } ) ( vec_push [Value] irow @ Value { VInt anchor } )
    ( vec_push [Value] irow @ Value { VText collist } ) ( vec_push [Value] irow @ Value { VBool unique } )
    ( vec_push [Value] irow @ Value { VBool primary } )
    : i _i ( tbl_insert . dx st . dx sys_indexes ( __ctx x ) irow \ i _p → v {} )
    ( __meta_set_oid d )
    // The table with the index added: statements that start from now on
    // maintain it.
    : ( Vec IndexDef ) idx ( vec_new [IndexDef] )
    ~ e . m indexes { ( vec_push [IndexDef] idx @ IndexDef { ( string_clone . e name ) ( Index_share . e ix ) . e primary } ) }
    ( vec_push [IndexDef] idx idef )
    : ( Vec ColDef ) cdefs ( vec_new [ColDef] )
    ~ c . m cols { ( vec_push [ColDef] cdefs @ ColDef { ( string_clone . c name ) . c ty . c notnull } ) }
    : TableInfo nti @ TableInfo { ( arc_new [TableMeta] @ TableMeta { . m id ( string_clone . m name ) cdefs ( vec_clone [i] . m types ) ( Table_share . m t ) idx } ) }
    // Before the commit lets the table's lock go: a writer that waited for it
    // finds the index in the catalog.
    ( __cat_put d nti )
    ( db_commit d x )
    ^ @ !i String { T id }
}

// The build's uniqueness check: among the versions already in the index,
// is there another live one of the same key? (The build holds the table
// exclusively: nothing changes under it but transactions finishing.)
@ __check_unique_build Db d Txn x IndexDef idef ( Vec u ) key i tid → v {
    : DbImpl dx ( db_impl d )
    : TxnMgr tm . dx tm
    // Only a live version can collide.
    ? ! ( __version_live d tid ) { ^ } {}
    : ( Slice u ) pre ( __key_prefix key )
    : ~ b dup F
    : ( Vec u ) lo ( key_lo pre )
    : ( Vec u ) hi ( key_hi pre )
    ( bt_scan . dx st . idef ix ( slice_from_vec [u] lo ) ( slice_from_vec [u] hi ) \ ( Slice u ) k → b {
        ? ( __version_live d ( key_tid k ) ) { = dup T ^ F } {}
        ^ T
    } )
    ? dup { ( panic_with ( string_concat ( string_from `nurldb: duplicate key in the unique index ` ) ( string_clone . idef name ) ) ) } {}
}

// Is the version at `tid` committed and not deleted by a committed
// transaction (live for every new snapshot)?
@ __version_live Db d i tid → b {
    : DbImpl dx ( db_impl d )
    : PageRead pr ( pool_read . . dx st pool ( tid_pid tid ) )
    : ( Slice u ) tup ( hp_tuple ( page_bytes pr ) ( tid_slot tid ) )
    ? == ( slice_len [u] tup ) 0 { ^ F } {}
    ? != ( clog_get . dx tm ( th_xmin tup ) ) XS_COMMITTED { ^ F } {}
    : i xmax ( th_xmax tup )
    ^ | == xmax 0 != ( clog_get . dx tm xmax ) XS_COMMITTED
}

// ── open, recovery, checkpoint ─────────────────────────────────────────

: DbOpts {
    i frames  // the buffer pool's size, in pages
    b sync  // fdatasync the log at each commit
}

@ db_default_opts → DbOpts { ^ @ DbOpts { 4096 T } }

@ __meta_write_header ( Slice u ) p i tables i columns i indexes → v {
    ( slice_put_u64_le p M_MAGIC META_MAGIC )
    ( slice_put_u32_le p M_VERSION META_VERSION )
    ( slice_put_u32_le p M_TABLES tables )
    ( slice_put_u32_le p M_COLUMNS columns )
    ( slice_put_u32_le p M_INDEXES indexes )
}

// What recovery learned from the log.
: Replay {
    i applied
    i xid_max
    i end
}

// Apply the log from `from` to the pages of `st`; commits and aborts to
// `clog`. `sound`: what it says of an index fits (else what does not is left
// out, for all of them are made again).
@ __redo Store st String lpath b sound i from ( Vec u ) clog → !Replay String {
    : ~ i applied 0
    : ~ i xid_max 0
    : !i String rr ( wal_replay ( string_data lpath ) from \ i lsn ( Slice u ) r → v {
        : i kind ( rec_kind r )
        ? | == kind R_COMMIT == kind R_ABORT {
            : i xid ( slice_u64_le r 1 )
            ? >= xid ( vec_len [u] clog ) { : b _g ( vec_resize_zeroed [u] clog + xid 4096 ) } {}
            ( vec_put [u] clog xid # u ? == kind R_COMMIT XS_COMMITTED XS_ABORTED )
            ? > xid xid_max { = xid_max xid } {}
            ^
        } {}
        ? == kind R_META {
            ? == ( slice_u32_le r 1 ) RM_XID_BOUND {
                : i b ( slice_u64_le r 5 )
                ? > b xid_max { = xid_max b } {}
            } {}
            ^
        } {}
        ? | == kind R_CHECKPOINT == kind 0 { ^ } {}
        // A page record.
        : i pid ( rec_pid r )
        ( pool_ensure_npages . st pool + pid 1 )
        : PageWrite pw ( pool_write . st pool pid )
        : ( Slice u ) p ( page_bytes_mut pw )
        ? < ( pg_lsn p ) lsn {
            ? | == kind R_BT_INSERT == kind R_BT_DELETE {
                ? || sound ( bt_redo_fits p r ) { ( bt_redo p r ) } {}
            } { ( heap_redo p r ) }
            ( pg_set_lsn p lsn )
            = applied + applied 1
        } {}
    } )
    ?? rr {
        T end → { ^ @ !Replay String { T @ Replay { applied xid_max end } } }
        F e → { ^ @ !Replay String { F e } }
    }
}

// Open (or create) the database in directory `dir`: recovery first when
// it was not closed cleanly (always, in fact: after a clean close the log
// holds nothing to redo), then the log starts afresh.
@ db_open s dir DbOpts o → !Db String {
    ? ! ( file_exists dir ) {
        ?? ( dir_create_all dir ) { T _ → {} F _ → { ^ @ !Db String { F ( string_from `nurldb: cannot create the database directory` ) } } }
    } {}
    : String dirs ( string_from dir )
    // The lock before anything else is read: recovery from a log another
    // Db is still appending to would replay half of its work.
    : String kpath ( __path dirs `/lock` )
    : PFile lk ?? ( pfile_open ( string_data kpath ) PFILE_CREATE ) { T h → h F _ → { ^ @ !Db String { F ( string_from `nurldb: cannot open the database's lock file` ) } } }
    ?? ( pfile_try_lock lk ) {
        T mine → { ? mine {} { ^ @ !Db String { F ( string_from `nurldb: the database is already open (by another process, or another db_open in this one)` ) } } }
        F _ → { ^ @ !Db String { F ( string_from `nurldb: cannot lock the database directory` ) } }
    }
    : String dpath ( __path dirs `/data` )
    : String lpath ( __path dirs `/log` )
    ? ( file_exists ( string_data dpath ) ) {
        : i end ?? ( __recover dirs o ) { T e → e F e → { ^ @ !Db String { F e } } }
        ?? ( wal_reset ( string_data lpath ) end ) { T _ → {} F e → { ^ @ !Db String { F e } } }
        ^ ( __open dirs o F lk )
    } {}
    ^ ( __open dirs o T lk )
}

// The meta page's fields, read once.
: Meta {
    i version
    i troot
    i croot
    i iroot
    i next_xid
    i redo
    i next_oid
    b renewing
}

// Whether the indexes of the database are to be made again.
@ __to_renew Meta m → b { ^ || . m renewing < . m version META_INDEXES }

@ __read_meta Store st → !Meta String {
    : PageRead meta ( pool_read . st pool 0 )
    : ( Slice u ) mp ( page_bytes meta )
    ? != ( slice_u64_le mp M_MAGIC ) META_MAGIC { ^ @ !Meta String { F ( string_from `nurldb: not a nurldb database` ) } } {}
    ? > ( slice_u32_le mp M_VERSION ) META_VERSION { ^ @ !Meta String { F ( string_from `nurldb: the database was written by a newer nurldb` ) } } {}
    ^ @ !Meta String { T @ Meta {
            ( slice_u32_le mp M_VERSION )
            ( slice_u32_le mp M_TABLES ) ( slice_u32_le mp M_COLUMNS ) ( slice_u32_le mp M_INDEXES )
            ( slice_u64_le mp M_NEXT_XID ) ( slice_u64_le mp M_REDO ) ( slice_u64_le mp M_NEXT_OID )
            != 0 ( slice_u32_le mp M_RENEWING )
        } }
}

// Recovery, on its own pool and log: cut the torn tail, redo from the
// meta page's redo LSN, abort what did not end, checkpoint. The log's end
// comes back — everything before it is in the data file now.
@ __recover String dirs DbOpts o → !i String {
    : String dpath ( __path dirs `/data` )
    : String lpath ( __path dirs `/log` )
    : String cpath ( __path dirs `/clog` )
    : !i String sc ( wal_replay ( string_data lpath ) 0 \ i lsn ( Slice u ) r → v {} )
    ?? sc {
        T end → { ?? ( wal_truncate_to ( string_data lpath ) end ) { T _ → {} F e → { ^ @ !i String { F e } } } }
        F e → { ^ @ !i String { F e } }
    }
    : PFile df ?? ( pfile_open ( string_data dpath ) PFILE_RW ) { T h → h F _ → { ^ @ !i String { F ( string_from `nurldb: cannot open the data file` ) } } }
    : Wal w ?? ( wal_open ( string_data lpath ) . o sync ) { T x → x F e → { ^ @ !i String { F e } } }
    : Store st @ Store { ( pool_new ( mem_dup df ) ( mem_dup w ) . o frames ) ( mem_dup w ) }
    ( pool_set_recovering . st pool T )
    : Meta m ?? ( __read_meta st ) { T x → x F e → { ( wal_close w ) ^ @ !i String { F e } } }
    : ( Vec u ) clog ?? ( read_file_bytes ( string_data cpath ) ) { T v → v F _ → ( vec_new [u] ) }
    : Replay rp ?? ( __redo st lpath ! ( __to_renew m ) . m redo clog ) { T x → x F e → { ( wal_close w ) ^ @ !i String { F e } } }
    : ~ i next_xid . m next_xid
    ? >= . rp xid_max next_xid { = next_xid + . rp xid_max 1 } {}
    // A transaction the log did not see end: aborted.
    ? < ( vec_len [u] clog ) next_xid { : b _g ( vec_resize_zeroed [u] clog next_xid ) } {}
    : ~ i k + XID_BOOT 1
    ~ < k next_xid {
        ? == # i ( vec_at [u] clog k ) XS_RUNNING { ( vec_put [u] clog k # u XS_ABORTED ) } {}
        = k + k 1
    }
    ( pool_set_recovering . st pool F )
    : TxnMgr tm ( txnmgr_new next_xid clog )
    ( __ckpt_write st tm df dirs . m version . m renewing . m next_oid next_xid )
    : i end ( wal_next . st wal )
    ( wal_close w )
    ^ @ !i String { T end }
}

// Open the files for use (after recovery, or a new database).
@ __open String dirs DbOpts o b fresh PFile lk → !Db String {
    : String dpath ( __path dirs `/data` )
    : String lpath ( __path dirs `/log` )
    : String cpath ( __path dirs `/clog` )
    : PFile df ?? ( pfile_open ( string_data dpath ) PFILE_CREATE ) { T h → h F _ → { ^ @ !Db String { F ( string_from `nurldb: cannot open the data file` ) } } }
    : Wal w ?? ( wal_open ( string_data lpath ) . o sync ) { T x → x F e → { ^ @ !Db String { F e } } }
    : Store st @ Store { ( pool_new ( mem_dup df ) ( mem_dup w ) . o frames ) ( mem_dup w ) }
    ? fresh {
        : PageWrite meta ( pool_new_page . st pool PT_META )
        : PageWrite t ( heap_new_page st )
        : PageWrite c ( heap_new_page st )
        : PageWrite ix ( heap_new_page st )
        : ( Slice u ) mp ( page_bytes_mut meta )
        ( __meta_write_header mp ( page_write_pid t ) ( page_write_pid c ) ( page_write_pid ix ) )
        ( slice_put_u64_le mp M_NEXT_XID 2 )
        ( slice_put_u64_le mp M_NEXT_OID 1 )
        ( __bt_image_db st meta )
    } {}
    : Meta m ?? ( __read_meta st ) { T x → x F e → { ( wal_close w ) ^ @ !Db String { F e } } }
    : ( Vec u ) clog ?? ( read_file_bytes ( string_data cpath ) ) { T v → v F _ → ( vec_new [u] ) }
    ( pool_set_redo . st pool ( wal_next . st wal ) )
    : TxnMgr tm ( txnmgr_new . m next_xid clog )
    : Table st_t ( table_new 0 . m troot ( __chain_last st . m troot ) ( sys_tables_types ) )
    : Table st_c ( table_new 0 . m croot ( __chain_last st . m croot ) ( sys_columns_types ) )
    : Table st_i ( table_new 0 . m iroot ( __chain_last st . m iroot ) ( sys_indexes_types ) )
    : Db d @ Db { ( arc_new [DbImpl] @ DbImpl {
            ( string_clone dirs ) st tm df
            ( rw_new [CatState] @ CatState { ( vec_new [TableInfo] ) ( map_new [String i] ) } )
            ( rw_new [i] 0 ) ( mutex_new )
            ( atomic_new . m next_oid ) ( atomic_new . m next_xid )
            st_t st_c st_i
            ( locked_new [? PFile] @ ?PFile { T lk } )
        } ) }
    ( __load_catalog d )
    : b old & ! fresh ( __to_renew m )
    ? old {
        : DbImpl dx ( db_impl d )
        ( __ckpt_write . dx st . dx tm . dx data . dx dir META_VERSION T ( atomic_load . dx next_oid ) ( atomic_load . dx xid_bound ) )
        ( __renew_indexes d )
    } {}
    ? | fresh old { ( db_checkpoint d ) } {}
    ^ @ !Db String { T d }
}

// Every index anew, from the versions its table holds. A unique one that has lost
// entries (version 4, above) may have let a key in twice: that is said, and nothing
// is refused, for the rows are all there and only whoever knows them can tell which
// of two is to go.
@ __renew_indexes Db d → v {
    : DbImpl dx ( db_impl d )
    : ( Vec TableInfo ) tables ( vec_new [TableInfo] )
    {
        : ( RGuard CatState ) g ( rw_read [CatState] . dx cat )
        ~ t . ( rguard_get [CatState] g ) tables { ( vec_push [TableInfo] tables ( TableInfo_share t ) ) }
    }
    ~ t tables {
        : TableMeta m ( ti_meta t )
        ~ idef . m indexes {
            ( bt_renew . dx st . idef ix )
            ( tbl_scan_all . dx st . dx tm . m t ( index_reads . idef ix . m types ) \ i tid ( Vec Value ) row → b {
                ( bt_insert . dx st . idef ix ( slice_from_vec [u] ( index_key . idef ix row tid ) ) )
                ^ T
            } )
            : i twice ? ( index_unique . idef ix ) ( db_keys_twice d idef ) 0
            ? > twice 0 {
                : String said ( string_from `nurldb: the unique index ` )
                ( string_push_str said ( string_data . idef name ) )
                ( string_push_str said ` of the table ` )
                ( string_push_str said ( string_data . m name ) )
                ( string_push_str said ` holds ` )
                ( string_push_int said twice )
                ( string_push_str said ` rows whose key an earlier row has: an earlier nurldb let them in` )
                ( nurl_eprintln ( string_data said ) )
            } {}
        }
    }
}

// How many live rows of a unique index have the key of another one before them.
@ db_keys_twice Db d IndexDef idef → i {
    : DbImpl dx ( db_impl d )
    : ~ i twice 0
    : ~ b live F  // a row of the key `last` is
    : ( Vec u ) last ( vec_new [u] )
    : ( Vec u ) hi ( key_hi ( slice_from_vec [u] ( vec_new [u] ) ) )
    ( bt_scan . dx st . idef ix ( slice_from_vec [u] ( vec_new [u] ) ) ( slice_from_vec [u] hi ) \ ( Slice u ) k → b {
        : ( Slice u ) pre ( slice_prefix [u] k - ( slice_len [u] k ) 8 )
        ? ! ( slice_bytes_eq pre ( slice_from_vec [u] last ) ) {
            ( vec_clear [u] last )
            ( bytes_extend_slice last pre )
            = live F
        } {}
        ? ( __version_live d ( key_tid k ) ) { ? live { = twice + twice 1 } { = live T } } {}
        ^ T
    } )
    ^ twice
}

// The last page of the chain that starts at `root`.
@ __chain_last Store st i root → i {
    : ~ i pid root
    ~ T {
        : PageRead r ( pool_read . st pool pid )
        : i nx ( pg_next ( page_bytes r ) )
        ? == nx NO_PAGE { ^ pid } {}
        = pid nx
    }
}

// Which of `rows` name each table's id in column `col`, in their order.
@ __rows_by_table ( Vec ( Vec Value ) ) rows i col → ( HashMap i ( Vec i ) ) {
    : ( HashMap i ( Vec i ) ) out ( map_new [i ( Vec i )] )
    : ~ i k 0
    ~ < k ( vec_len [( Vec Value )] rows ) {
        : i id ( __vint ( vec_at [Value] ( vec_at [( Vec Value )] rows k ) col ) )
        ?? ( map_get [i ( Vec i )] out id \ i x → i { ^ ( hash_int x ) } \ i a i b → b { ^ == a b } ) {
            T of → { ( vec_push [i] of k ) }
            F → {
                : ( Vec i ) of ( vec_new [i] )
                ( vec_push [i] of k )
                : ?( Vec i ) _none ( map_set [i ( Vec i )] out id of \ i x → i { ^ ( hash_int x ) } \ i a i b → b { ^ == a b } )
            }
        }
        = k + k 1
    }
    ^ out
}

@ __rows_of ( HashMap i ( Vec i ) ) by i id → ( Vec i ) {
    ^ ?? ( map_get [i ( Vec i )] by id \ i x → i { ^ ( hash_int x ) } \ i a i b → b { ^ == a b } ) {
        T of → ( vec_clone [i] of )
        F → ( vec_new [i] )
    }
}

// Rebuild the in-memory catalog from the system tables.
@ __load_catalog Db d → v {
    : DbImpl dx ( db_impl d )
    : Txn x ( db_begin d )
    : ( Vec ( Vec Value ) ) trows ( vec_new [( Vec Value )] )
    : ( Vec ( Vec Value ) ) crows ( vec_new [( Vec Value )] )
    : ( Vec ( Vec Value ) ) irows ( vec_new [( Vec Value )] )
    ( tbl_scan . dx st . dx tm . x snap . dx sys_tables \ i tid ( Vec Value ) row → b { ( vec_push [( Vec Value )] trows ( vec_clone_with [Value] row \ Value v → Value { ^ ( val_clone v ) } ) ) ^ T } )
    ( tbl_scan . dx st . dx tm . x snap . dx sys_columns \ i tid ( Vec Value ) row → b { ( vec_push [( Vec Value )] crows ( vec_clone_with [Value] row \ Value v → Value { ^ ( val_clone v ) } ) ) ^ T } )
    ( tbl_scan . dx st . dx tm . x snap . dx sys_indexes \ i tid ( Vec Value ) row → b { ( vec_push [( Vec Value )] irows ( vec_clone_with [Value] row \ Value v → Value { ^ ( val_clone v ) } ) ) ^ T } )
    ( db_commit d x )
    : ( HashMap i ( Vec i ) ) columns_of ( __rows_by_table crows 0 )
    : ( HashMap i ( Vec i ) ) indexes_of ( __rows_by_table irows 1 )
    ~ tr trows {
        : i id ( __vint ( vec_at [Value] tr 0 ) )
        : i root ( __vint ( vec_at [Value] tr 2 ) )
        // Its columns, in order.
        : ( Vec i ) mine ( __rows_of columns_of id )
        ( sort_by [i] mine \ i a i b → i { ^ - ( __vint ( vec_at [Value] ( vec_at [( Vec Value )] crows a ) 1 ) ) ( __vint ( vec_at [Value] ( vec_at [( Vec Value )] crows b ) 1 ) ) } )
        : ( Vec ColDef ) cols ( vec_new [ColDef] )
        : ( Vec i ) types ( vec_new [i] )
        ~ at mine {
            : ( Vec Value ) cr ( vec_at [( Vec Value )] crows at )
            ( vec_push [ColDef] cols @ ColDef { ( __vtext ( vec_at [Value] cr 2 ) ) ( __vint ( vec_at [Value] cr 3 ) ) ( __vbool ( vec_at [Value] cr 4 ) ) } )
            ( vec_push [i] types ( __vint ( vec_at [Value] cr 3 ) ) )
        }
        : ( Vec IndexDef ) idx ( vec_new [IndexDef] )
        : ( Vec i ) its_indexes ( __rows_of indexes_of id )
        ~ at its_indexes {
            : ( Vec Value ) ir ( vec_at [( Vec Value )] irows at )
            : i iid ( __vint ( vec_at [Value] ir 0 ) )
            : i anchor ( __vint ( vec_at [Value] ir 3 ) )
            : ( Vec i ) pos ( __parse_cols ( __vtext ( vec_at [Value] ir 4 ) ) )
            : ( Vec i ) itypes ( vec_new [i] )
            ~ ps pos { ( vec_push [i] itypes ( vec_at [i] types ps ) ) }
            : Index ix ( index_new iid id anchor ( bt_anchor_root . dx st anchor ) pos itypes ( __vbool ( vec_at [Value] ir 5 ) ) )
            ( vec_push [IndexDef] idx @ IndexDef { ( __vtext ( vec_at [Value] ir 2 ) ) ix ( __vbool ( vec_at [Value] ir 6 ) ) } )
        }
        : TableInfo ti @ TableInfo { ( arc_new [TableMeta] @ TableMeta {
                id ( __vtext ( vec_at [Value] tr 1 ) ) cols ( vec_clone [i] types )
                ( table_new id root ( __chain_last . dx st root ) types ) idx
            } ) }
        ( __cat_put d ti )
    }
}

@ __parse_cols String s → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Slice u ) b ( string_bytes s )
    : ~ i cur 0
    : ~ b any F
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ? == c 44 { ( vec_push [i] out cur ) = cur 0 = any F } { = cur + * cur 10 - c 48 = any T }
        = k + k 1
    }
    ? any { ( vec_push [i] out cur ) } {}
    ^ out
}

// Write every dirty page and the clog, and move the redo point to the
// log's end: recovery starts there.
@ db_checkpoint Db d → v {
    : DbImpl dx ( db_impl d )
    : ( WGuard i ) g ( rw_write [i] . dx ckpt )
    ( __ckpt_write . dx st . dx tm . dx data . dx dir META_VERSION F ( atomic_load . dx next_oid ) ( atomic_load . dx xid_bound ) )
}

// `xid_floor`: the ids handed out without a record of their own — those
// below the last block logged (db_begin) — end below it.
@ __ckpt_write Store st TxnMgr tm PFile data String dir i version b renewing i next_oid i xid_floor → v {
    : i redo ( wal_next . st wal )
    ( pool_flush_all . st pool )
    // The clog, replaced whole.
    : ( Vec u ) cl ( clog_copy tm )
    : String tmp ( __path dir `/clog.tmp` )
    : String cpath ( __path dir `/clog` )
    ?? ( write_file_bytes ( string_data tmp ) cl ) { T _ → {} F _ → { ( panic `nurldb: cannot write the clog` ) } }
    ?? ( fs_rename ( string_data tmp ) ( string_data cpath ) ) { T _ → {} F _ → { ( panic `nurldb: cannot replace the clog` ) } }
    {
        : PageWrite meta ( pool_write . st pool 0 )
        : ( Slice u ) mp ( page_bytes_mut meta )
        // The first id recovery may hand out: above every one the blocks
        // logged before this checkpoint cover, for redo starts after those
        // records. A transaction given one of them may have left nothing in
        // the log but its tuples; recovery gave its id to a new transaction,
        // whose commit brought them back (a transfer half done after a crash).
        : i nx ( txn_next_xid tm )
        ( slice_put_u64_le mp M_NEXT_XID ? > xid_floor nx xid_floor nx )
        ( slice_put_u64_le mp M_REDO redo )
        ( slice_put_u64_le mp M_NEXT_OID next_oid )
        // What is written from now on, an earlier nurldb cannot read.
        ( slice_put_u32_le mp M_VERSION version )
        ( slice_put_u32_le mp M_RENEWING ? renewing 1 0 )
        ( __bt_image_db st meta )
    }
    ( wal_flush_all . st wal )
    ( pool_flush_all . st pool )
    ?? ( pfile_sync data ) { T _ → {} F _ → {} }
    ( pool_set_redo . st pool ( wal_next . st wal ) )
}

// Let go of the database: a checkpoint, the log flusher stopped, and the
// directory's lock let go — the directory may be opened again, by this
// process too, while copies of this handle are still around (they must not
// be used).
@ db_close Db d → v {
    ( db_checkpoint d )
    ( wal_close . . ( db_impl d ) st wal )
    ( locked_set [? PFile] . ( db_impl d ) lock @ ?PFile { F } )
}

// The database as a killed process leaves it: the log's flusher writes
// what it was handed and stops, nothing is checkpointed, and the pages
// the buffer pool holds dirty are never written. db_open on the
// directory then recovers from the log, as after a crash — inside one
// process, for a test that crashes a server on a simulated network
// (std/net_sim.nu's netsim_crash) and restarts it. Consumes this handle;
// no session may still be using a copy (serve_on returns only once its
// connections have ended).
@ db_crash sink Db d → v {
    ( wal_close . . ( db_impl d ) st wal )
    // A killed process's lock goes with it.
    ( locked_set [? PFile] . ( db_impl d ) lock @ ?PFile { F } )
}

// Statements run under the checkpoint latch, shared.
@ db_stmt_latch Db d → ( RGuard i ) { ^ ( rw_read [i] . ( db_impl d ) ckpt ) }
