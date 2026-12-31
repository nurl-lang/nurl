// dead_test.nu — row versions no snapshot sees are taken out, and only those.
//
//   NURL_STDLIB=<repo> ../../nurl.sh tests/dead_test.nu /tmp/dt && /tmp/dt
//
// The table stays the size of what it holds: a counter row updated many
// times, rows updated without an index, a queue whose rows are deleted long
// after their page filled up, rows rolled back, a row updated many times in one
// transaction. A snapshot taken before all
// that still reads what it read. Many threads then move rows between unique
// keys of their own, so that TIDs are given out again and again: no key is
// ever refused, and at the end the heap and the indexes name each other
// exactly — after a crash too, with the log cut off at any record. Last, a
// row inserted while a CREATE INDEX held the table is in the index.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/rng.nu`
$ `stdlib/std/time.nu`
$ `src/exec.nu`

: ~ i g_pass 0
: ~ i g_fail 0

@ check s what b ok → v {
    ? ok { = g_pass + g_pass 1 ( nurl_print `  ok ` ) } { = g_fail + g_fail 1 ( nurl_print `  FAIL ` ) }
    ( nurl_println what )
    ( flush )
}

@ wipe s dir → v {
    : ( Vec String ) names ?? ( dir_list dir ) { T v → v F _ → ( vec_new [String] ) }
    ~ n names {
        : String p ( string_from dir ) ( string_push_char p 47 ) ( string_push_str p ( string_data n ) )
        ?? ( file_delete ( string_data p ) ) { T _ → {} F _ → {} }
    }
}

@ opened s dir b sync → Db {
    ^ ?? ( db_open dir @ DbOpts { 4096 sync } ) { T x → x F e → { ( nurl_println ( string_data e ) ) ( nurl_exit 1 ) ^ ( opened dir sync ) } }
}

// `q` with its `?`s replaced by `a`, `b2` and `c` in turn; "" or what it
// failed with.
@ run3 inout Session s s q i a i b2 i c → String {
    : String t ( string_new )
    : ~ i nth 0
    : ~ i k 0
    ~ < k ( nurl_str_len q ) {
        : i ch ( nurl_str_get q k )
        ? == ch 63 { ( string_push_int t ? == nth 0 a ? == nth 1 b2 c ) = nth + nth 1 } { ( string_push_char t ch ) }
        = k + k 1
    }
    ^ ?? ( session_exec s t ) { T _ → ( string_new ) F e → e }
}

@ run inout Session s s q → b { ^ == 0 ( string_len ( run3 s q 0 0 0 ) ) }

@ scalar inout Session s s q → i {
    ^ ?? ( session_exec s ( string_from q ) ) {
        T r → ? == 0 ( vec_len [( Vec Value )] . r rows ) -1 ?? ( vec_at [Value] ( vec_at [( Vec Value )] . r rows 0 ) 0 ) { VInt x → x _ → -1 }
        F _ → -1
    }
}

@ pages Db d → i { ^ ( pool_npages . ( db_store d ) pool ) }

// The versions in the heap of table `name`.
@ versions Db d s name → i {
    : TableInfo ti ?? ( db_table d ( string_from name ) ) { T t → t F → { ^ -1 } }
    : ~ i n 0
    : ( Vec i ) pids ( tbl_pages ( db_store d ) . ( ti_meta ti ) t )
    ~ pid pids {
        : Store st ( db_store d )
        : PageRead pr ( pool_read . st pool pid )
        : ( Slice u ) p ( page_bytes pr )
        : ~ i k 0
        ~ < k ( hp_nslots p ) { ? > ( slice_len [u] ( hp_tuple p k ) ) 0 { = n + n 1 } {} = k + k 1 }
    }
    ^ n
}

// Entries of the table's indexes that do not name a version of their own key,
// and versions that some index does not name. Of the latter, those that some
// snapshot sees are `lost`; the rest a crash may leave.
: Match {
    i wrong
    i lost
}

@ match_up Db d s name → Match {
    : Store st ( db_store d )
    : TxnMgr tm ( db_txnmgr d )
    : TableInfo ti ?? ( db_table d ( string_from name ) ) { T t → t F → { ^ @ Match { -1 -1 } } }
    : TableMeta m ( ti_meta ti )
    : ~ i wrong 0
    : ~ i lost 0
    : Horizon horizon ( txn_horizon tm 0 0 )
    ~ idef . m indexes {
        : ( Vec u ) lo ( vec_new [u] )
        : ( Vec u ) hi ( vec_new [u] )
        ~ < ( vec_len [u] hi ) 64 { ( vec_push [u] hi # u 255 ) }
        : ( Vec ( Vec u ) ) keys ( vec_new [( Vec u )] )
        ( bt_scan st . idef ix ( slice_from_vec [u] lo ) ( slice_from_vec [u] hi ) \ ( Slice u ) k → b { ( vec_push [( Vec u )] keys ( slice_to_vec [u] k ) ) ^ T } )
        ~ k keys {
            : i tid ( key_tid ( slice_from_vec [u] k ) )
            : PageRead pr ( pool_read . st pool ( tid_pid tid ) )
            : ( Slice u ) tup ( hp_tuple ( page_bytes pr ) ( tid_slot tid ) )
            ? == ( slice_len [u] tup ) 0 { = wrong + wrong 1 } {
                ? ! ( slice_bytes_eq ( slice_from_vec [u] ( index_key . idef ix ( tuple_row_full st tup . m types ) tid ) ) ( slice_from_vec [u] k ) ) { = wrong + wrong 1 } {}
            }
        }
        : ( Vec i ) pids ( tbl_pages st . m t )
        ~ pid pids {
            : ( Vec ( Vec u ) ) want ( vec_new [( Vec u )] )
            {
                : PageRead pr ( pool_read . st pool pid )
                : ( Slice u ) p ( page_bytes pr )
                : ~ i s 0
                ~ < s ( hp_nslots p ) {
                    : ( Slice u ) tup ( hp_tuple p s )
                    ? > ( slice_len [u] tup ) 0 {
                        ? ! ( tuple_dead ( txn_clog tm ) horizon tup ) { ( vec_push [( Vec u )] want ( index_key . idef ix ( tuple_row_full st tup . m types ) ( tid_of pid s ) ) ) } {}
                    } {}
                    = s + s 1
                }
            }
            ~ w want {
                : ~ b there F
                ( bt_scan st . idef ix ( slice_from_vec [u] w ) ( slice_from_vec [u] w ) \ ( Slice u ) k → b { = there T ^ F } )
                ? ! there { = lost + lost 1 } {}
            }
        }
    }
    ^ @ Match { wrong lost }
}

@ matches Db d s name → b {
    : Match x ( match_up d name )
    ? | != . x wrong 0 != . x lost 0 {
        ( nurl_print `  (entries of no version: ` ) ( nurl_print_int . x wrong ) ( nurl_print `, versions without an entry: ` ) ( nurl_print_int . x lost ) ( nurl_println `)` )
        ^ F
    } {}
    ^ T
}

// ── the size of a table ────────────────────────────────────────────────

@ sizes s dir → v {
    ( wipe dir )
    : Db d ( opened dir F )
    : ~ Session s ( session_new d )
    : ~ Session old ( session_new d )
    : b _a ( run s `CREATE TABLE c (id INT PRIMARY KEY, n INT, t TEXT)` )
    : b _b ( run s `CREATE INDEX c_n ON c (n)` )
    : b _c ( run s `INSERT INTO c VALUES (1, 0, 'one')` )
    : i before ( pages d )
    : ~ i k 0
    ~ < k 5000 { : b _u ( run s `UPDATE c SET n = n + 1 WHERE id = 1` ) = k + k 1 }
    ( check `5,000 updates of a row: its value` == ( scalar s `SELECT n FROM c WHERE id = 1` ) 5000 )
    ( check `  no page more, two versions at most` & == ( pages d ) before <= ( versions d `c` ) 2 )

    // A snapshot from before the next ones: all of them stay while it runs.
    : b _d ( run old `BEGIN` )
    ( check `a transaction reads the row` == ( scalar old `SELECT n FROM c WHERE id = 1` ) 5000 )
    = k 0
    ~ < k 1000 { : b _u ( run s `UPDATE c SET n = n + 1 WHERE id = 1` ) = k + k 1 }
    ( check `1,000 updates later it reads the same, by either index and by none`
    & & == ( scalar old `SELECT n FROM c WHERE id = 1` ) 5000 == ( scalar old `SELECT id FROM c WHERE n = 5000` ) 1 == ( scalar old `SELECT COUNT(*) FROM c WHERE t = 'one'` ) 1 )
    ( check `  and a new one the new` == ( scalar s `SELECT n FROM c WHERE id = 1` ) 6000 )
    : b _e ( run old `COMMIT` )
    : b _f ( run s `UPDATE c SET n = n + 1 WHERE id = 1` )
    ( check `once it has ended the versions go` <= ( versions d `c` ) 2 )
    ( check `heap and indexes agree` ( matches d `c` ) )

    // The same within one transaction: what it made and replaced itself goes at
    // once, and what was there before stays, for others and for a rollback.
    : i was ( pages d )
    : b _k ( run s `BEGIN` )
    : ~ i most_own 0
    = k 0
    ~ < k 5000 {
        : b _u ( run s `UPDATE c SET n = n + 1 WHERE id = 1` )
        ? == % k 500 0 { : i v ( versions d `c` ) ? > v most_own { = most_own v } {} } {}
        = k + k 1
    }
    ( check `5,000 updates of a row in one transaction: its value` == ( scalar s `SELECT n FROM c WHERE id = 1` ) 11001 )
    ( check `  no page more, four versions at most` & == ( pages d ) was <= most_own 4 )
    ( check `  another reads the row as it was, by either index and by none`
    & & == ( scalar old `SELECT n FROM c WHERE id = 1` ) 6001 == ( scalar old `SELECT id FROM c WHERE n = 6001` ) 1 == ( scalar old `SELECT SUM(n) FROM c WHERE t = 'one'` ) 6001 )
    : b _l ( run s `ROLLBACK` )
    ( check `  and so do all once it is rolled back` & == ( scalar s `SELECT n FROM c WHERE id = 1` ) 6001 == ( scalar s `SELECT COUNT(*) FROM c` ) 1 )
    : b _m ( run s `UPDATE c SET n = 7 WHERE id = 1` )
    ( check `  heap and indexes agree` ( matches d `c` ) )

    : b _g ( run s `CREATE TABLE plain (id INT, n INT)` )
    : b _h ( run s `INSERT INTO plain VALUES (1, 0), (2, 0), (3, 0)` )
    : i at ( pages d )
    = k 0
    ~ < k 1000 { : b _u ( run s `UPDATE plain SET n = n + 1` ) = k + k 1 }
    ( check `1,000 updates of three rows without an index` & == ( scalar s `SELECT SUM(n) FROM plain` ) 3000 == ( pages d ) at )

    // A queue: each row goes 3,000 inserts after it came.
    : b _i ( run s `CREATE TABLE q (id INT PRIMARY KEY, t TEXT)` )
    : ~ i most 0
    = k 0
    ~ < k 12000 {
        : String _u ( run3 s `INSERT INTO q VALUES (?, 'something to do')` k 0 0 )
        ? >= k 3000 { : String _v ( run3 s `DELETE FROM q WHERE id = ?` - k 3000 0 0 ) } {}
        : i v ? == % k 500 0 ( versions d `q` ) 0
        ? > v most { = most v } {}
        = k + k 1
    }
    ( check `a queue of 3,000: at most 7,500 versions at any time` & > most 3000 <= most 7500 )
    ( nurl_print `  (most: ` ) ( nurl_print_int most ) ( nurl_println `)` )
    ( check `  and what is in it is there` & == ( scalar s `SELECT COUNT(*) FROM q` ) 3000 == ( scalar s `SELECT MIN(id) FROM q` ) 9000 )
    ( check `  heap and index agree` ( matches d `q` ) )

    // Rows rolled back.
    : b _j ( run s `CREATE TABLE r (id INT PRIMARY KEY, t TEXT)` )
    : i r0 ( pages d )
    = k 0
    ~ < k 5000 {
        : b _x ( run s `BEGIN` )
        : String _y ( run3 s `INSERT INTO r VALUES (?, 'never here')` k 0 0 )
        : b _z ( run s `ROLLBACK` )
        = k + k 1
    }
    ( check `5,000 inserts rolled back: five pages at most` & == ( scalar s `SELECT COUNT(*) FROM r` ) 0 <= - ( pages d ) r0 5 )
    ( check `  heap and index agree` ( matches d `r` ) )
    ( session_close s )
    ( session_close old )
    ( db_close d )
}

// ── many at once ───────────────────────────────────────────────────────

: i KEYS 24

// `n` steps of one worker: rows of its own keys (k % 8 is `me`) come, move to
// another of them, change and go. With `per` other than 0 that many of them are
// one transaction, and each third is rolled back.
@ worker Db d i me i n i per Atomic refused → v {
    : ~ Session s ( session_new d )
    : Rng g ( rng_seed + 77 * me 7919 )
    : ~ ( Vec i ) have ( vec_new [i] )
    ~ < ( vec_len [i] have ) KEYS { ( vec_push [i] have 0 ) }
    : ~ ( Vec i ) kept ( vec_clone [i] have )
    : ~ i k 0
    ~ < k n {
        ? & > per 0 == % k per 0 {
            : b _x ( run s `BEGIN` )
            = kept ( vec_clone [i] have )
        } {}
        : i a ( rng_below g KEYS )
        : i to ( rng_below g KEYS )
        : i ka + * a 8 me
        : i kt + * to 8 me
        : ~ String e ( string_new )
        ? == ( vec_at [i] have a ) 0 {
            = e ( run3 s `INSERT INTO w VALUES (?, ?, 'a row')` ka k 0 )
            ? == 0 ( string_len e ) { ( vec_put [i] have a 1 ) } {}
        } {
            ? & == % k 3 0 == ( vec_at [i] have to ) 0 {
                = e ( run3 s `UPDATE w SET id = ? WHERE id = ?` kt ka 0 )
                ? == 0 ( string_len e ) { ( vec_put [i] have a 0 ) ( vec_put [i] have to 1 ) } {}
            } {
                ? == % k 3 1 {
                    = e ( run3 s `DELETE FROM w WHERE id = ?` ka 0 0 )
                    ? == 0 ( string_len e ) { ( vec_put [i] have a 0 ) } {}
                } { = e ( run3 s `UPDATE w SET n = ? WHERE id = ?` k ka 0 ) }
            }
        }
        ? > ( string_len e ) 0 {
            ? == ( atomic_add refused 1 ) 0 { ( nurl_print ( nurl_str_cat3 `  (` ( string_data e ) `)\n` ) ) } {}
        } {}
        ? & > per 0 == % k per - per 1 {
            ? == % / k per 3 2 {
                : b _x ( run s `ROLLBACK` )
                = have ( vec_clone [i] kept )
            } { : b _x ( run s `COMMIT` ) }
        } {}
        = k + k 1
    }
    ( session_close s )
}

@ rows_of Db d s name → i { : ~ Session s ( session_new d ) ^ ( scalar s ( nurl_str_cat `SELECT COUNT(*) FROM ` name ) ) }

@ many s dir → v {
    ( wipe dir )
    : Db d ( opened dir F )
    : ~ Session s ( session_new d )
    : b _a ( run s `CREATE TABLE w (id INT PRIMARY KEY, n INT, t TEXT)` )
    : b _b ( run s `CREATE INDEX w_n ON w (n)` )
    : Atomic refused ( atomic_new 0 )
    : Atomic stop ( atomic_new 0 )
    : Atomic unlike ( atomic_new 0 )
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i t 0
    ~ < t 8 {
        : i me t
        ?? ( thread_spawn \ → v { ( worker d me 4000 ? == % me 2 0 0 16 refused ) } ) { T h → { ( vec_push [Thread] ts h ) } F _ → {} }
        = t + t 1
    }
    // A reader counts twice in each of its transactions, by the heap and by
    // the index.
    : !Thread ThreadErr rd ( thread_spawn \ → v {
        : ~ Session rs ( session_new d )
        ~ == ( atomic_load stop ) 0 {
            : b _x ( run rs `BEGIN` )
            : i a ( scalar rs `SELECT COUNT(*) FROM w` )
            ( sleep_ms 2 )
            : i b2 ( scalar rs `SELECT COUNT(*) FROM w WHERE id >= 0` )
            : b _y ( run rs `COMMIT` )
            ? != a b2 { ( atomic_add unlike 1 ) } {}
        }
    } )
    ~ h ts { ( thread_join h ) }
    ( atomic_store stop 1 )
    ?? rd { T h → { ( thread_join h ) } F _ → {} }
    ( check `8 threads, 32,000 changes: no key was refused` == ( atomic_load refused ) 0 )
    ( check `each snapshot saw one state, by heap and by index` == ( atomic_load unlike ) 0 )
    ( check `heap and indexes agree` ( matches d `w` ) )
    ( check `at most 192 rows, in 8 heap pages at most` & <= ( rows_of d `w` ) 192 <= ( vec_len [i] ( tbl_pages ( db_store d ) . ( ti_meta ?? ( db_table d ( string_from `w` ) ) { T x → x F → { ^ } } ) t ) ) 8 )
    ( session_close s )
    ( db_close d )
}

// ── a crash at any record ──────────────────────────────────────────────

@ copy_db s from s to i cut → v {
    ( wipe to ) ?? ( dir_create_all to ) { T _ → {} F _ → {} }
    : ( Vec String ) names ?? ( dir_list from ) { T v → v F _ → ( vec_new [String] ) }
    ~ n names {
        ? ( nurl_str_eq ( string_data n ) `lock` ) { continue } {}
        : ( Vec u ) all ?? ( read_file_bytes ( nurl_str_cat3 from `/` ( string_data n ) ) ) { T v → v F _ → ( vec_new [u] ) }
        ? & != ( nurl_str_eq ( string_data n ) `log` ) 0 < cut ( vec_len [u] all ) { : b _t ( vec_truncate [u] all cut ) } {}
        ?? ( write_file_bytes ( nurl_str_cat3 to `/` ( string_data n ) ) all ) { T _ → {} F _ → { ( check `the copy is written` F ) } }
    }
}

@ crashes s dir s copy → v {
    ( wipe dir )
    : Db d ( opened dir F )
    : ~ Session s ( session_new d )
    : b _a ( run s `CREATE TABLE w (id INT PRIMARY KEY, n INT, t TEXT)` )
    : b _b ( run s `CREATE INDEX w_n ON w (n)` )
    // The pages as they are now are in the data file: what follows is only in
    // the log.
    : b _c ( run s `CHECKPOINT` )
    : i from ?? ( file_size ( nurl_str_cat dir `/log` ) ) { T n → n F _ → 0 }
    : Atomic refused ( atomic_new 0 )
    ( worker d 0 1500 0 refused )
    ( worker d 1 1500 20 refused )
    ( session_close s )
    ( db_crash d )
    : i end ?? ( file_size ( nurl_str_cat dir `/log` ) ) { T n → n F _ → 0 }
    : Rng g ( rng_seed 5 )
    : ~ i bad 0
    : ~ i k 0
    ~ < k 60 {
        : i cut ? == k 0 end + from ( rng_below g - end from )
        ( copy_db dir copy cut )
        : Db c ( opened copy F )
        ? ! ( matches c `w` ) { = bad + bad 1 } {}
        // And it goes on from there.
        ( worker2 c refused )
        ? ! ( matches c `w` ) { = bad + bad 1 } {}
        ( db_close c )
        = k + k 1
    }
    ( check `the log cut off at 60 places: heap and indexes agree, then and later` & == bad 0 == ( atomic_load refused ) 0 )
}

// After a crash nobody knows which rows there are: keys of a worker of its own.
@ worker2 Db d Atomic refused → v { ( worker d 2 200 10 refused ) }

// ── a row inserted while an index is made ──────────────────────────────

@ index_race s dir → v {
    ( wipe dir )
    : Db d ( opened dir F )
    : ~ Session a ( session_new d )
    : b _a ( run a `CREATE TABLE w (id INT PRIMARY KEY, n INT)` )
    : b _b ( run a `BEGIN` )
    : b _c ( run a `INSERT INTO w VALUES (1, 10)` )
    // The index waits for `a`, and the insert behind it waits for the index.
    : !Thread ThreadErr t1 ( thread_spawn \ → v { : ~ Session s ( session_new d ) : b _x ( run s `CREATE INDEX w_n ON w (n)` ) } )
    ( sleep_ms 100 )
    : !Thread ThreadErr t2 ( thread_spawn \ → v { : ~ Session s ( session_new d ) : b _x ( run s `INSERT INTO w VALUES (2, 20)` ) } )
    ( sleep_ms 100 )
    : b _d ( run a `COMMIT` )
    ?? t1 { T h → { ( thread_join h ) } F _ → {} }
    ?? t2 { T h → { ( thread_join h ) } F _ → {} }
    ( check `a row that waited for CREATE INDEX is in the index` & == ( scalar a `SELECT id FROM w WHERE n = 20` ) 2 == ( scalar a `SELECT id FROM w WHERE n = 10` ) 1 )
    ( check `heap and indexes agree` ( matches d `w` ) )
    ( session_close a )
    ( db_close d )
}

// ── an entry that names another row ────────────────────────────────────

// What a scan's copy of an index page can hold: an entry whose TID has since
// been freed and given to another row. It refuses no key.
@ stale_entry s dir → v {
    ( wipe dir )
    : Db d ( opened dir F )
    : ~ Session s ( session_new d )
    : b _a ( run s `CREATE TABLE w (id INT PRIMARY KEY, n INT)` )
    : b _b ( run s `INSERT INTO w VALUES (1, 10)` )
    ?? ( db_table d ( string_from `w` ) ) {
        T ti → {
            : TableMeta m ( ti_meta ti )
            : Index ix . ( vec_at [IndexDef] . m indexes 0 ) ix
            : ( Vec Value ) other ( vec_new [Value] )
            ( vec_push [Value] other @ Value { VInt 7 } ) ( vec_push [Value] other @ Value { VInt 70 } )
            : ( Vec u ) stale ( index_key ix other ( tid_of ( table_root . m t ) 0 ) )
            ( bt_insert ( db_store d ) ix ( slice_from_vec [u] stale ) )
            ( check `an entry of a TID given to another row refuses no key` ( run s `INSERT INTO w VALUES (7, 70)` ) )
            ( check `  and a key that is there is refused` ! ( run s `INSERT INTO w VALUES (1, 11)` ) )
            : b _g ( bt_delete ( db_store d ) ix ( slice_from_vec [u] stale ) )
        }
        F → {}
    }
    ( session_close s )
    ( db_close d )
}

@ main → i {
    ( stale_entry `/tmp/nurldb_dead_test` )
    ( sizes `/tmp/nurldb_dead_test` )
    ( many `/tmp/nurldb_dead_test` )
    ( crashes `/tmp/nurldb_dead_test` `/tmp/nurldb_dead_copy` )
    ( index_race `/tmp/nurldb_dead_test` )
    ( wipe `/tmp/nurldb_dead_test` )
    ( wipe `/tmp/nurldb_dead_copy` )
    ( nurl_print `dead_test: ` ) ( nurl_print_int g_pass ) ( nurl_print ` passed, ` ) ( nurl_print_int g_fail ) ( nurl_println ` failed` )
    ^ ? == g_fail 0 0 1
}
