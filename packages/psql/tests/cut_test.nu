// packages/psql/tests/cut_test.nu — the connection is lost at every byte.
//
// A relay stands between the client and a real server and cuts both sides after
// so many bytes, up or down: once for each byte of a login, of queries pipelined
// by four threads, of a batch, of a transaction with its COMMIT, of a COPY each
// way and of a stream. After each cut the tables are asked, on another
// connection, what was done. That has to agree with what the client said:
//
//   an answer             it is done, all of it, and the answer is this request's
//   an error, safe        nothing of it was done
//   an error, unknown     all or nothing, or a part of a batch
//
// and nobody waits for ever. The server is named as in live_test.nu; the role
// nurl_trust, when it is there, saves the time of the password.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ env_or s name s dflt → String { ^ ?? ( env_get name ) { T v → v F → ( string_from dflt ) } }

// ── the relay ─────────────────────────────────────────────────────
// How much may still pass each way, below 0 all; and what did.
: Gate { Atomic up Atomic down Atomic went_up Atomic went_down }

@ gate_share Gate g → Gate { ^ @ Gate { ( Atomic_share . g up ) ( Atomic_share . g down ) ( Atomic_share . g went_up ) ( Atomic_share . g went_down ) } }

// Pass on what `a` has sent. False when nothing more may pass or a side has ended.
@ pass TcpConn a TcpConn b2 inout i left Atomic went → b {
    ?? ( tcp_read_chunk a 65536 ) {
        F _ → { ^ F }
        T got → {
            : i n ( vec_len [u] got )
            : i m ? | < left 0 > left n n left
            ? == n 0 { ^ F } {}
            // Counted first: who gets these bytes may ask at once.
            : i _w ( atomic_add went m )
            ?? ( tcp_write_all b2 ( bytes_slice got 0 m ) ) { T _ → {} F _ → { ^ F } }
            ? < left 0 { ^ T } {}
            = left - left m
            ^ > left 0
        }
    }
}

// One client's traffic, both ways on this thread, until the cut. What may pass is
// read once, for this client: the gate may be set for the next one before this
// one's last bytes are through.
@ relay_one TcpConn client s host i port Gate g → v {
    ?? ( tcp_connect host port ) {
        F _ → {}
        T server → {
            : ~ i up ( atomic_load . g up )
            : ~ i down ( atomic_load . g down )
            : ~ b open & != 0 up != 0 down
            ~ open {
                ? > ( tcp_wait_io client T F 1 ) 0 { = open ( pass client server up . g went_up ) } {}
                ? & open > ( tcp_wait_io server T F 1 ) 0 { = open ( pass server client down . g went_down ) } {}
            }
            ( tcp_conn_shutdown server T )
        }
    }
    ( tcp_conn_shutdown client T )
}

@ port_of TcpListener l → i {
    : String a ( tcp_local_addr l )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len a ) {
        : i ch ( string_get a k )
        ? == ch 58 { = port 0 } { ? & >= ch 48 <= ch 57 { = port + * port 10 - ch 48 } {} }
        = k + k 1
    }
    ^ port
}

// ── what a client can say ─────────────────────────────────────────
: i DONE 0

: i NOT_DONE 1  // an error, and safe to do again

: i UNKNOWN 2

: i WRONG 3  // an answer that is not to this question

@ verdict PgError e → i { ^ ?? ( pg_err_retry e ) { PgRetrySafe → NOT_DONE PgRetryUnknown → UNKNOWN PgRetryNo → WRONG } }

// The scenes. Each puts rows of the key `k` into the table, `rows` of them, and
// says what it was told.
: i LOGIN 0

: i PIPELINE 1

: i BATCH 2

: i COMMIT 3

: i COPY_IN 4

: i COPY_OUT 5

: i STREAM 6

@ rows_of i scene → i { ^ ?? scene { 1 → 4 2 → 3 3 → 2 4 → 40 _ → 0 } }

@ int_at PgResult r i row → i {
    ? >= row ( pg_result_nrows r ) { ^ -1 } {}
    ^ ?? ( pg_get_i ( pg_row r row ) 0 ) { T o → ?? o { T x → x F → -1 } F _ → -1 }
}

@ insert_one PgConn c i k i who → i {
    ?? ( pg_query c `INSERT INTO nurl_cut VALUES ($1, $2) RETURNING k * 10 + who` [PgVal | ( pg_i k ) ( pg_i who )] ) {
        T r → { ^ ? == ( int_at r 0 ) + * k 10 who DONE WRONG }
        F e → { ^ ( verdict e ) }
    }
}

// Four threads on one connection. Each checks its own row afterwards, so the
// verdicts are put together digit by digit.
@ pipeline PgConfig cfg i k → i {
    : PgConn c ?? ( pg_connect cfg ) { T x → x F _ → { ^ * 1111 NOT_DONE } }
    : Atomic all ( atomic_new 0 )
    : ( Vec Thread ) ths ( vec_new [Thread] )
    : ~ i who 0
    : ~ i place 1
    ~ < who 4 {
        : PgConn mine ( PgConn_share c )
        : i me who
        : i at place
        : Atomic sum ( Atomic_share all )
        ?? ( thread_spawn \ → v { : i _s ( atomic_add sum * at ( insert_one mine k me ) ) } ) { T t → { ( vec_push [Thread] ths t ) } F _ → {} }
        = who + who 1
        = place * place 10
    }
    ~ t ths { ( thread_join t ) }
    ^ ( atomic_load all )
}

@ batch PgConfig cfg i k → i {
    : PgConn c ?? ( pg_connect cfg ) { T x → x F _ → { ^ NOT_DONE } }
    : ( Vec ( Vec PgVal ) ) sets ( vec_new [( Vec PgVal )] )
    : ~ i who 0
    ~ < who 3 {
        : ( Vec PgVal ) one ( vec_new [PgVal] )
        ( vec_push [PgVal] one ( pg_i k ) )
        ( vec_push [PgVal] one ( pg_i who ) )
        ( vec_push [( Vec PgVal )] sets one )
        = who + who 1
    }
    ?? ( pg_query_many c `INSERT INTO nurl_cut VALUES ($1, $2) RETURNING k * 10 + who` sets ) {
        F e → { ^ ( verdict e ) }
        T rs → {
            : ~ i at 0
            ~ r rs { ? != ( int_at r 0 ) + * k 10 at { ^ WRONG } {} = at + at 1 }
            ^ ? == at 3 DONE WRONG
        }
    }
}

@ transacted PgConfig cfg i k → i {
    : PgSession s ?? ( pg_session cfg ) { T x → x F _ → { ^ NOT_DONE } }
    ?? ( pg_transaction [v] s \ PgTxn t → !v PgError {
        : i _a \ ( pg_exec t `INSERT INTO nurl_cut VALUES ($1, 0)` [PgVal | ( pg_i k )] )
        : i _b \ ( pg_exec t `INSERT INTO nurl_cut VALUES ($1, 1)` [PgVal | ( pg_i k )] )
        ^ @ !v PgError { T 0 }
    } ) { T _ → { ^ DONE } F e → { ^ ( verdict e ) } }
}

@ copied_in PgConfig cfg i k → i {
    : PgSession s ?? ( pg_session cfg ) { T x → x F _ → { ^ NOT_DONE } }
    ?? ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_cut` `k, who` )
        : ~ i n 0
        ~ < n 40 { ( pg_put_i c k ) ( pg_put_i c n ) \ ( pg_row_end c ) = n + n 1 }
        ^ ( pg_copy_end c )
    } ) { T n → { ^ ? == n 40 DONE WRONG } F e → { ^ ( verdict e ) } }
}

@ copied_out PgConfig cfg → i {
    : PgSession s ?? ( pg_session cfg ) { T x → x F _ → { ^ NOT_DONE } }
    ?? ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyOut c \ ( pg_copy_out t `COPY (SELECT g FROM generate_series(1, 60) g) TO STDOUT` )
        : ~ i sum 0
        : ~ i n 0
        ~ \ ( pg_copy_next c ) {
            : ( Slice u ) data ( pg_copy_data c )
            : ~ i at 0
            ~ < at ( slice_len [u] data ) {
                : i x ( slice_byte data at )
                ? == x 10 { = sum + sum n = n 0 } { = n + * n 10 - x 48 }
                = at + at 1
            }
        }
        ^ @ !i PgError { T sum }
    } ) { T n → { ^ ? == n 1830 DONE WRONG } F e → { ^ ? == ( verdict e ) WRONG WRONG NOT_DONE } }
}

@ streamed PgConfig cfg → i {
    : PgSession s ?? ( pg_session cfg ) { T x → x F _ → { ^ NOT_DONE } }
    : ~ i bad 0
    ?? ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgRows rs \ ( pg_stream t `SELECT g FROM generate_series(1, 60) g` [PgVal |] )
        : ~ i seen 0
        ~ \ ( pg_next rs ) {
            : ?i g \ ( pg_get_i ( pg_current rs ) 0 )
            = seen + seen 1
            ? != seen ?? g { T x → x F → -1 } { ^ @ !i PgError { T -1 } } {}
        }
        ^ @ !i PgError { T seen }
    } ) { T n → { ^ ? == n 60 DONE WRONG } F e → { ^ ? == ( verdict e ) WRONG WRONG NOT_DONE } }
}

@ play i scene PgConfig cfg i k → i {
    ^ ?? scene {
        0 → ?? ( pg_connect cfg ) { T _ → DONE F _ → NOT_DONE }
        1 → ( pipeline cfg k )
        2 → ( batch cfg k )
        3 → ( transacted cfg k )
        4 → ( copied_in cfg k )
        5 → ( copied_out cfg )
        _ → ( streamed cfg )
    }
}

// What the tables say of `k`, against what the client was told.
@ agrees PgConn truth i scene i k i told → b {
    ? == scene PIPELINE {
        : PgResult r ?? ( pg_query truth `SELECT who FROM nurl_cut WHERE k = $1` [PgVal | ( pg_i k )] ) { T x → x F _ → { ^ F } }
        : ~ i who 0
        : ~ i rest told
        ~ < who 4 {
            : ~ i there 0
            : ~ i row 0
            ~ < row ( pg_result_nrows r ) { ? == ( int_at r row ) who { = there + there 1 } {} = row + row 1 }
            : i said % rest 10
            ? | == said WRONG > there 1 { ^ F } {}
            ? & == said DONE == there 0 { ^ F } {}
            ? & == said NOT_DONE == there 1 { ^ F } {}
            = rest / rest 10
            = who + who 1
        }
        ^ T
    } {}
    ? == told WRONG { ^ F } {}
    : i all ( rows_of scene )
    ? == all 0 { ^ T } {}
    : i there ?? ( pg_query truth `SELECT count(*) FROM nurl_cut WHERE k = $1` [PgVal | ( pg_i k )] ) { T r → ( int_at r 0 ) F _ → -1 }
    ? == told DONE { ^ == there all } {}
    ? == told NOT_DONE { ^ == there 0 } {}
    ^ | == scene BATCH | == there 0 == there all
}

// What each play was told, to be asked once more at the end: a server may finish
// a statement after its client is gone.
: Told { i scene i k i told }

// How many of the statements of a play were told `what`.
@ count_of i scene i told i what → i {
    ? != scene PIPELINE { ^ ? == told what 1 0 } {}
    : ~ i n 0
    : ~ i rest told
    : ~ i who 0
    ~ < who 4 { ? == % rest 10 what { = n + n 1 } {} = rest / rest 10 = who + who 1 }
    ^ n
}

// Every byte of one direction from `from` to `to`.
@ cut_at_each PgConn truth i scene PgConfig cfg Gate g b up i to inout i k ( Vec Told ) log → b {
    : ~ b good T
    : ~ i n 0
    : ~ i unknown 0
    : ~ i done 0
    ~ <= n to {
        ( atomic_store . g up ? up n -1 )
        ( atomic_store . g down ? up -1 n )
        = k + k 1
        : i t0 ( monotonic_ms )
        : i told ( play scene cfg k )
        : i ms - ( monotonic_ms ) t0
        ? | > ms 8000 ! ( agrees truth scene k told ) {
            = good F
            ( nurl_print `  scene ` ) ( nurl_print ( nurl_str_int scene ) )
            ( nurl_print ? up `, up, byte ` `, down, byte ` ) ( nurl_print ( nurl_str_int n ) )
            ( nurl_print `: told ` ) ( nurl_print ( nurl_str_int told ) )
            ( nurl_print ` in ` ) ( nurl_print ( nurl_str_int ms ) ) ( nurl_print ` ms\n` )
        } {}
        ( vec_push [Told] log @ Told { scene k told } )
        = done + done ( count_of scene told DONE )
        = unknown + unknown ( count_of scene told UNKNOWN )
        = n + n 1
    }
    ( nurl_print `  ` ) ( nurl_print ( nurl_str_int + to 1 ) ) ( nurl_print ` cuts, ` )
    ( nurl_print ( nurl_str_int done ) ) ( nurl_print ` done, ` )
    ( nurl_print ( nurl_str_int unknown ) ) ( nurl_print ` unknown\n` )
    ^ good
}

@ scene_name i scene → s {
    ^ ?? scene {
        0 → `a login`
        1 → `four threads on one connection`
        2 → `a batch`
        3 → `a transaction and its COMMIT`
        4 → `a COPY in`
        5 → `a COPY out`
        _ → `a stream`
    }
}

@ all_scenes PgConn truth PgConfig cfg Gate g ( Vec Told ) log → v {
    : ~ i k 0
    : ~ i scene 0
    ~ <= scene STREAM {
        // Once with the gate open: how many bytes go each way.
        ( atomic_store . g up -1 ) ( atomic_store . g down -1 )
        : i up0 ( atomic_load . g went_up )
        : i down0 ( atomic_load . g went_down )
        = k + k 1
        : i told ( play scene cfg k )
        : i ups - ( atomic_load . g went_up ) up0
        : i downs - ( atomic_load . g went_down ) down0
        : String name ( string_from ( scene_name scene ) )
        ( ok ( string_data name ) & == told DONE ( agrees truth scene k told ) )
        : String a ( string_clone name )
        ( string_push_str a `, cut on the way up` )
        ( ok ( string_data a ) ( cut_at_each truth scene cfg g T ups k log ) )
        : String d ( string_clone name )
        ( string_push_str d `, cut on the way down` )
        ( ok ( string_data d ) ( cut_at_each truth scene cfg g F downs k log ) )
        = scene + scene 1
    }
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ?? ( string_to_int ( env_or `PSQL_TEST_PORT` `5432` ) ) { T x → x F _ → 5432 }
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    = . cfg sslmode # PgSslMode PgSslDisable
    : PgSession s ?? ( pg_session cfg ) { T x → x F e → { ( nurl_print ( string_data ( pg_err_text e ) ) ) ( ok `connect` F ) ^ 1 } }
    ( ok `a table` ?? ( pg_script s `DROP TABLE IF EXISTS nurl_cut; CREATE UNLOGGED TABLE nurl_cut (k int8, who int8); CREATE INDEX ON nurl_cut (k); GRANT ALL ON nurl_cut TO PUBLIC` ) { T _ → T F _ → F } )
    : PgConn truth ( PgConn_share . s conn )

    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( ok `a listener` F ) ^ 1 } }
    : ~ PgConfig through ( pg_config_clone cfg )
    = . through host ( string_from `127.0.0.1` )
    = . through port ( port_of l )
    ? == ( pg_result_nrows ?? ( pg_query truth `SELECT 1 FROM pg_roles WHERE rolname = 'nurl_trust'` [PgVal |] ) { T r → r F _ → ( pg_result_empty ) } ) 1 {
        = . through user ( string_from `nurl_trust` )
        = . through database ( string_clone . cfg database )
    } {}
    : Gate g @ Gate { ( atomic_new -1 ) ( atomic_new -1 ) ( atomic_new 0 ) ( atomic_new 0 ) }
    : Gate g2 ( gate_share g )
    : TcpListener l2 ( TcpListener_share l )
    : String host ( string_clone . cfg host )
    : i port . cfg port
    : Thread th ?? ( thread_spawn \ → v {
        ~ T { ?? ( tcp_accept l2 ) { T c → { ( relay_one c ( string_data host ) port g2 ) } F _ → { ^ v } } }
    } ) { T x → x F _ → { ( ok `a thread` F ) ^ 1 } }
    : ( Vec Told ) log ( vec_new [Told] )
    ( all_scenes truth through g log )
    : ~ b still T
    ~ t log { ? ( agrees truth . t scene . t k . t told ) {} { = still F } }
    ( ok `the same at the end` & still > ( vec_len [Told] log ) 1000 )
    ( tcp_close_listener l )
    ( thread_join th )
    ( ok `clean up` ?? ( pg_script s `DROP TABLE nurl_cut` ) { T _ → T F _ → F } )
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `cut: all passed\n` )
    ^ 0
}
