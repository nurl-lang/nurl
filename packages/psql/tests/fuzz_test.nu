// packages/psql/tests/fuzz_test.nu — a server that gets one message wrong.
//
// A relay stands between the client and a real server and changes one message of
// the server's in every connection: its length, its counts, its bytes, its type,
// its place. The client may answer anything a client can answer — but it answers,
// in time, and touches no memory that it does not own: tests/run.sh builds this
// with the sanitizers and lets no single allocation pass 64 MiB, so that a
// length taken on trust shows. What the client did get is read with every
// accessor.
//
// PSQL_FUZZ_SEED and PSQL_FUZZ_CASES (per worker) choose other changes than the
// usual ones, and more; a case that fails is named by its seed.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `src/pg.nu`

@ env_or s name s dflt → String { ^ ?? ( env_get name ) { T v → v F → ( string_from dflt ) } }

@ env_int s name i dflt → i { ^ ?? ( env_get name ) { T v → ?? ( string_to_int v ) { T x → x F _ → dflt } F → dflt } }

// ── numbers that a seed repeats ───────────────────────────────────
@ rnd inout i state i n → i {
    = state & + * state 1103515245 12345 2147483647
    ^ % >> state 8 n
}

// ── the relay ─────────────────────────────────────────────────────
// Which message of the next connection to change (-1: none), how, and how many
// messages went by.
: Plan { Atomic target Atomic seed Atomic seen }

@ plan_share Plan p → Plan { ^ @ Plan { ( Atomic_share . p target ) ( Atomic_share . p seed ) ( Atomic_share . p seen ) } }

@ put32 ( Vec u ) v i at i x → v {
    : ~ i k 0
    ~ < k 4 { : b _s ( vec_set [u] v + at k # u & >> x - 24 * 8 k 255 ) = k + k 1 }
}

// One of the numbers that a careless reader trips over.
@ odd_number inout i r i near → i {
    ^ ?? ( rnd r 12 ) {
        0 → 0
        1 → -1
        2 → -2
        3 → 2147483647
        4 → -2147483648
        5 → 2147483643
        6 → - near 1
        7 → + near 1
        8 → + near 4
        9 → * near 2
        10 → 65535
        _ → ( rnd r 70 )
    }
}

// Server messages that a client knows, by type.
@ some_type inout i r → i {
    : ( Slice u ) all ( slice_of_str `RSKZTDCEnt123IGHWdcsNAvX` )
    ^ ( slice_byte all ( rnd r ( slice_len [u] all ) ) )
}

@ noise ( Vec u ) out inout i r i n → v {
    : ~ i k 0
    ~ < k n { ( vec_push [u] out # u ( rnd r 256 ) ) = k + k 1 }
}

// Message `m` (type, length, body) as it goes on instead of itself: into `out`.
// Answers T to hold it back until the next one has gone.
@ change ( Vec u ) out ( Vec u ) m i seed → b {
    : ~ i r seed
    : i _warm ( rnd r 2 )
    : i n ( vec_len [u] m )
    : i body - n 5
    ?? ( rnd r 11 ) {
        0 → { ( put32 m 1 ( odd_number r - n 1 ) ) ( bytes_extend_bytes out m ) }
        1 → {
            : ~ i k + 1 ( rnd r 4 )
            ~ & > k 0 > body 0 {
                : i at + 5 ( rnd r body )
                : b _s ( vec_set [u] m at # u ( rnd r 256 ) )
                = k - k 1
            }
            ( bytes_extend_bytes out m )
        }
        2 → {
            ? > body 1 {
                : i at + 5 ( rnd r - body 1 )
                : i x ( odd_number r 2 )
                : b _a ( vec_set [u] m at # u & >> x 8 255 )
                : b _b ( vec_set [u] m + at 1 # u & x 255 )
            } {}
            ( bytes_extend_bytes out m )
        }
        3 → {
            ? > body 3 { ( put32 m + 5 ( rnd r - body 3 ) ( odd_number r body ) ) } {}
            ( bytes_extend_bytes out m )
        }
        4 → {
            : i keep ? > body 0 ( rnd r body ) 0
            ( put32 m 1 + 4 keep )
            ( bytes_extend_bytes out ( bytes_slice m 0 + 5 keep ) )
        }
        5 → {
            : i more + 1 ( rnd r 40 )
            ( put32 m 1 + - n 1 more )
            ( bytes_extend_bytes out m )
            ( noise out r more )
        }
        6 → {}
        7 → { ( bytes_extend_bytes out m ) ( bytes_extend_bytes out m ) }
        8 → { ^ T }
        9 → { : b _s ( vec_set [u] m 0 # u ( some_type r ) ) ( bytes_extend_bytes out m ) }
        _ → {
            : i more ( rnd r 40 )
            ( vec_push [u] out # u ( some_type r ) )
            : i at ( vec_len [u] out )
            ( vec_push [u] out # u 0 ) ( vec_push [u] out # u 0 ) ( vec_push [u] out # u 0 ) ( vec_push [u] out # u 0 )
            ( put32 out at + 4 more )
            ( noise out r more )
            ( bytes_extend_bytes out m )
        }
    }
    ^ F
}

// A connection's traffic, on this thread. Once a message was changed the two may
// wait for each other for good, as with any server that says too little: a silence
// of 25 ms ends the connection then.
@ relay_one TcpConn client s host i port Plan plan → v {
    ?? ( tcp_connect host port ) {
        F _ → {}
        T server → {
            : i target ( atomic_load . plan target )
            : ~ ( Vec u ) in ( vec_new [u] )
            : ( Vec u ) held ( vec_new [u] )
            : ~ i count 0
            : ~ i quiet 0
            : ~ b open T
            ~ open {
                = quiet + quiet 1
                ? > ( tcp_wait_io client T F 1 ) 0 {
                    = quiet 0
                    ?? ( tcp_read_chunk client 65536 ) {
                        T got → {
                            ? == ( vec_len [u] got ) 0 { = open F } {}
                            ?? ( tcp_write_all server got ) { T _ → {} F _ → { = open F } }
                        }
                        F _ → { = open F }
                    }
                } {}
                ? & open > ( tcp_wait_io server T F 1 ) 0 {
                    = quiet 0
                    ?? ( tcp_read_chunk server 65536 ) {
                        F _ → { = open F }
                        T got → {
                            ? == ( vec_len [u] got ) 0 { = open F } {}
                            ( bytes_extend_bytes in got )
                            : ( Vec u ) out ( vec_new [u] )
                            : ~ i at 0
                            : ~ b more T
                            ~ more {
                                : i have - ( vec_len [u] in ) at
                                : i n ? < have 5 0 + 1 ( pgw_i32 ( slice_from_vec [u] in ) + at 1 )
                                ? | < have 5 < have n { = more F } {
                                    : ( Vec u ) m ( bytes_slice in at + at n )
                                    ? == count target {
                                        ? ( change out m ( atomic_load . plan seed ) ) { ( bytes_extend_bytes held m ) } {}
                                    } {
                                        ( bytes_extend_bytes out m )
                                        ( bytes_extend_bytes out held )
                                        ( vec_clear [u] held )
                                    }
                                    = count + count 1
                                    = at + at n
                                }
                            }
                            = in ( bytes_slice in at ( vec_len [u] in ) )
                            ?? ( tcp_write_all client out ) { T _ → {} F _ → { = open F } }
                        }
                    }
                } {}
                ? & & >= target 0 > count target > quiet 12 { = open F } {}
            }
            ( atomic_store . plan seen count )
            ( tcp_conn_shutdown server T )
        }
    }
    ( tcp_conn_shutdown client T )
}

@ port_of TcpListener l → i {
    : String a ( tcp_local_addr l )
    ^ ?? ( string_index_of a `:` ) {
        T at → ?? ( pgw_parse_int ( string_bytes ( string_substr a + at 1 ( string_len a ) ) ) ) { T x → x F → 0 }
        F → 0
    }
}

// ── what the client does with it ──────────────────────────────────
@ chew_row PgRow w i ncols b deep → v {
    : ~ i c 0
    ~ < c ncols {
        : !b PgError _null ( pg_is_null w c )
        : !?i PgError _i ( pg_get_i w c )
        : !?f PgError _f ( pg_get_f w c )
        : !?b PgError _b ( pg_get_b w c )
        : !?String PgError _s ( pg_get_s w c )
        : !?( Vec u ) PgError _y ( pg_get_bytes w c )
        : !?i PgError _ts ( pg_get_ts w c )
        : !?i PgError _d ( pg_get_date w c )
        : !?Decimal PgError _n ( pg_get_dec w c )
        : !?PgInterval PgError _iv ( pg_get_interval w c )
        : !i PgError _inf ( pg_infinity w c )
        ? deep {
            : !?PgArray PgError got ( pg_get_array w c )
            ?? got {
                T o → {
                    ?? o {
                        T a → {
                            : ~ i d -1
                            ~ <= d ( pg_array_ndims a ) { : i _n2 ( pg_array_dim a d ) = d + d 1 }
                            : i n ( pg_array_len a )
                            ( chew_row ( pg_elems a ) ? > n 50 50 n F )
                        }
                        F → {}
                    }
                }
                F _ → {}
            }
        } {}
        = c + c 1
    }
}

@ chew PgResult r → v {
    : i cols ( pg_result_ncols r )
    : i ncols ? > cols 40 40 cols
    : ~ i c -1
    ~ <= c ncols {
        : String _n ( pg_result_col r c )
        : i _t ( pg_result_col_type r c )
        : i _f ( pg_result_col_fmt r c )
        = c + c 1
    }
    : ?i _x ( pg_result_col_index r `a` )
    : String _tag ( pg_result_tag r )
    : i _aff ( pg_result_affected r )
    : ~ i k 0
    ~ & < k ( pg_result_nrows r ) < k 30 { ( chew_row ( pg_row r k ) ncols T ) = k + k 1 }
}

@ chew_error PgError e → v {
    : String _t ( pg_err_text e )
    : s _n ( pg_err_name e )
    : PgRetry _r ( pg_err_retry e )
}

@ chewed ! PgResult PgError r → v { ?? r { T x → { ( chew x ) } F e → { ( chew_error e ) } } }

: s TYPES `SELECT $1::int8 AS a, 7::int2 AS b, 1.5::float8, true, 'x'::text, '12.340'::numeric, 'NaN'::numeric, '\\x00ff'::bytea, '2026-12-24 08:00:00+00'::timestamptz, 'infinity'::timestamp, '2026-12-24'::date, '1 mon -2 days 3.5 sec'::interval, '{"a":[1,2]}'::jsonb, ARRAY[1,NULL,3]::int4[], ARRAY[['a','b'],[NULL,'d']], NULL::text, '11111111-2222-3333-4444-555555555555'::uuid, ARRAY[1.5,2]::numeric[] FROM generate_series(1, 3)`

@ sets_of i n → ( Vec ( Vec PgVal ) ) {
    : ( Vec ( Vec PgVal ) ) sets ( vec_new [( Vec PgVal )] )
    : ~ i k 0
    ~ < k n {
        : ( Vec PgVal ) one ( vec_new [PgVal] )
        ( vec_push [PgVal] one ( pg_i k ) )
        ( vec_push [( Vec PgVal )] sets one )
        = k + k 1
    }
    ^ sets
}

@ on_conn PgConfig cfg i scene → v {
    ?? ( pg_connect cfg ) {
        F e → { ( chew_error e ) }
        T c → {
            ? == scene 0 {
                ( chewed ( pg_query c TYPES [PgVal | ( pg_i 1 )] ) )
                ( chewed ( pg_query c TYPES [PgVal | ( pg_i 2 )] ) )
            } {
                ?? ( pg_query_many c `SELECT $1::int8 AS a, 'b'` ( sets_of 4 ) ) {
                    T rs → { ~ r rs { ( chew r ) } }
                    F e → { ( chew_error e ) }
                }
            }
            ( chewed ( pg_query c `SELECT 1` [PgVal |] ) )
        }
    }
}

@ in_txn PgTxn t i scene → !v PgError {
    ? == scene 2 {
        : i _a \ ( pg_exec t `CREATE TEMP TABLE IF NOT EXISTS fz (a int8, b text) ON COMMIT DELETE ROWS` [PgVal |] )
        : i _b \ ( pg_exec t `INSERT INTO fz VALUES ($1, $2)` [PgVal | ( pg_i 1 ) ( pg_s `x` )] )
        : !v PgError inner ( pg_savepoint [v] t \ PgTxn u → !v PgError { : i _c \ ( pg_exec u `SELECT 1/0` [PgVal |] ) ^ @ !v PgError { T 0 } } )
        : PgResult rows \ ( pg_query t `SELECT * FROM fz` [PgVal |] )
        ( chew rows )
        ^ @ !v PgError { T 0 }
    } {}
    ? == scene 3 {
        : i _a \ ( pg_exec t `CREATE TEMP TABLE IF NOT EXISTS fz (a int8, b text) ON COMMIT DELETE ROWS` [PgVal |] )
        : ~ PgCopyIn c \ ( pg_copy_rows t `fz` `a, b` )
        : ~ i k 0
        ~ < k 20 { ( pg_put_i c k ) ( pg_put_s c `text` ) \ ( pg_row_end c ) = k + k 1 }
        : i _n \ ( pg_copy_end c )
        ^ @ !v PgError { T 0 }
    } {}
    ? == scene 4 {
        : ~ PgCopyOut c \ ( pg_copy_out t `COPY (SELECT g, 'row' FROM generate_series(1, 20) g) TO STDOUT` )
        ~ \ ( pg_copy_next c ) { : i _n ( slice_len [u] ( pg_copy_data c ) ) }
        ^ @ !v PgError { T 0 }
    } {}
    : ~ PgRows rs \ ( pg_stream t `SELECT g AS a, ARRAY[g, g], g::numeric FROM generate_series(1, 20) g` [PgVal |] )
    : PgResult _shape ( pg_stream_shape rs )
    ~ \ ( pg_next rs ) { ( chew_row ( pg_current rs ) 3 T ) }
    ^ @ !v PgError { T 0 }
}

@ on_session PgConfig cfg i scene → v {
    ?? ( pg_session cfg ) {
        F e → { ( chew_error e ) }
        T s → {
            ? == scene 6 {
                ( chewed ( pg_script s `SELECT 1 AS a; SELECT 2, 'x'; DO $$ BEGIN RAISE NOTICE 'n'; END $$; SELECT 1/0` ) )
            } {
                ?? ( pg_transaction [v] s \ PgTxn t → !v PgError { ^ ( in_txn t scene ) } ) { T _ → {} F e → { ( chew_error e ) } }
            }
            ( chewed ( pg_query s `SELECT 1` [PgVal |] ) )
        }
    }
}

@ on_listener PgConfig cfg PgConn truth → v {
    ?? ( pg_listen cfg [s | `fz`] ) {
        F e → { ( chew_error e ) }
        T l0 → {
            : ~ PgListener l l0
            : !PgResult PgError _n ( pg_query truth `SELECT pg_notify('fz', 'hello')` [PgVal |] )
            : ~ i k 0
            ~ < k 2 {
                ?? ( pg_wait l 20 ) {
                    T ev → { ?? ev { PgNotify n → {} _ → {} } }
                    F e → { ( chew_error e ) = k 2 }
                }
                = k + k 1
            }
        }
    }
}

: i SCENES 9

@ play i scene PgConfig cfg PgConn truth → v {
    ?? scene {
        0 → { ( on_conn cfg 0 ) }
        1 → { ( on_conn cfg 1 ) }
        7 → { ( on_listener cfg truth ) }
        8 → {
            // (With a password: the login of the configuration's own user.)
            : PgConfig pw ( pg_config_clone cfg )
            ( on_conn pw 1 )
        }
        _ → { ( on_session cfg scene ) }
    }
}

: Tally { Atomic cases Atomic slow Atomic worst }

@ tally_share Tally t → Tally { ^ @ Tally { ( Atomic_share . t cases ) ( Atomic_share . t slow ) ( Atomic_share . t worst ) } }

@ work PgConfig real i worker i seed i cases Tally tally → v {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { : i _s ( atomic_add . tally slow 1 ) ^ } }
    : PgConn truth ?? ( pg_connect real ) { T x → x F _ → { : i _s ( atomic_add . tally slow 1 ) ^ } }
    : ~ PgConfig cfg ( pg_config_clone real )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port ( port_of l )
    : ~ PgConfig trusted ( pg_config_clone cfg )
    ? == ( pg_result_nrows ?? ( pg_query truth `SELECT 1 FROM pg_roles WHERE rolname = 'nurl_trust'` [PgVal |] ) { T r → r F _ → ( pg_result_empty ) } ) 1 {
        = . trusted user ( string_from `nurl_trust` )
    } {}
    : Plan plan @ Plan { ( atomic_new -1 ) ( atomic_new 0 ) ( atomic_new 0 ) }
    : Plan plan2 ( plan_share plan )
    : TcpListener l2 ( TcpListener_share l )
    : String host ( string_clone . real host )
    : i port . real port
    : Thread th ?? ( thread_spawn \ → v {
        ~ T { ?? ( tcp_accept l2 ) { T c → { ( relay_one c ( string_data host ) port plan2 ) } F _ → { ^ v } } }
    } ) { T x → x F _ → { : i _s ( atomic_add . tally slow 1 ) ^ } }
    : ( Vec i ) sizes ( vec_new [i] )
    : ~ i r + * seed 1000003 worker
    : ~ i k 0
    ~ < k + SCENES cases {
        : i scene ? < k SCENES k ( rnd r SCENES )
        : i own + * + * seed 100 worker 1000000 k
        : i target ? < k SCENES -1 ( rnd r + 1 ( vec_at [i] sizes scene ) )
        ( atomic_store . plan target target )
        ( atomic_store . plan seed own )
        : i t0 ( monotonic_ms )
        ? == scene 8 { ( play scene cfg truth ) } { ( play scene trusted truth ) }
        : i ms - ( monotonic_ms ) t0
        ? < k SCENES {
            // (The relay ends a moment after the client.)
            : ~ i w 0
            ~ & == ( atomic_load . plan seen ) 0 < w 1000 { ( sleep_ms 1 ) = w + w 1 }
            ( vec_push [i] sizes ( atomic_load . plan seen ) )
            ( atomic_store . plan seen 0 )
        } {}
        : i _c ( atomic_add . tally cases 1 )
        ? > ms ( atomic_load . tally worst ) { ( atomic_store . tally worst ms ) } {}
        ? > ms 5000 {
            : i _s ( atomic_add . tally slow 1 )
            : String line ( string_from `  too slow: scene ` )
            ( string_push_int line scene ) ( string_push_str line `, message ` ) ( string_push_int line target )
            ( string_push_str line `, seed ` ) ( string_push_int line own )
            ( string_push_str line `, ms ` ) ( string_push_int line ms ) ( string_push_str line `\n` )
            ( nurl_print ( string_data line ) )
        } {}
        = k + k 1
    }
    ( tcp_close_listener l )
    ( thread_join th )
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ( env_int `PSQL_TEST_PORT` 5432 )
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    = . cfg sslmode # PgSslMode PgSslDisable
    : i seed ( env_int `PSQL_FUZZ_SEED` 1 )
    : i cases ( env_int `PSQL_FUZZ_CASES` 400 )
    : Tally tally @ Tally { ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) }
    : ( Vec Thread ) ths ( vec_new [Thread] )
    : ~ i w 0
    ~ < w 8 {
        : i me w
        : PgConfig mine ( pg_config_clone cfg )
        : Tally t2 ( tally_share tally )
        ?? ( thread_spawn \ → v { ( work mine me seed cases t2 ) } ) { T t → { ( vec_push [Thread] ths t ) } F _ → {} }
        = w + w 1
    }
    ~ t ths { ( thread_join t ) }
    : i want * 8 + SCENES cases
    : b good & == ( atomic_load . tally slow ) 0 == ( atomic_load . tally cases ) want
    ( nurl_print ? good `ok   ` `FAIL ` )
    ( nurl_print ( nurl_str_int ( atomic_load . tally cases ) ) )
    ( nurl_print ` connections with a message changed, each answered; the longest took ms ` )
    ( nurl_print ( nurl_str_int ( atomic_load . tally worst ) ) )
    ( nurl_print ? good `\nfuzz: all passed\n` `\nFAILED\n` )
    ^ ? good 0 1
}
