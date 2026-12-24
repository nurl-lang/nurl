// packages/psql/tests/session_test.nu — sessions, transactions and the pool
// against a live server: what is committed and what is not, on every way out
// of a transaction, and what a connection carries over to its next user. The
// server is named as in live_test.nu; `tests/run.sh live` starts one.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ env_or s name s dflt → String {
    ?? ( env_get name ) { T v → ^ v F → ^ ( string_from dflt ) }
}

@ said PgError e → v { ( nurl_print `  ` ) ( nurl_print ( pg_err_name e ) ) ( nurl_print `: ` ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) }

// How it ended: the error's kind, or `done`.
@ how [A] ! A PgError r s want → b {
    ?? r {
        T _ → { ^ != 0 ( nurl_str_eq want `done` ) }
        F e → {
            ? != 0 ( nurl_str_eq want ( pg_err_name e ) ) { ^ T } {}
            ( said e )
            ^ F
        }
    }
}

@ safe PgError e → b { ^ ?? ( pg_err_retry e ) { PgRetrySafe → T _ → F } }

@ unknown PgError e → b { ^ ?? ( pg_err_retry e ) { PgRetryUnknown → T _ → F } }

@ did [A] ! A PgError r → b { ^ ( how [A] r `done` ) }

// The first cell of the first row as an integer, -1 without one.
@ int_of ! PgResult PgError r → i {
    ?? r {
        T res → { ^ ?? ( pg_first res ) { T row → ?? ( pg_get_i row 0 ) { T o → ?? o { T x → x F → -1 } F _ → -1 } F → -1 } }
        F e → { ( said e ) ^ -1 }
    }
}

@ text_of ! PgResult PgError r → String {
    ?? r {
        T res → {
            ?? ( pg_first res ) {
                T row → { ?? ( pg_get_s row 0 ) { T o → { ?? o { T x → { ^ x } F → {} } } F e → { ( said e ) } } }
                F → {}
            }
        }
        F e → { ( said e ) }
    }
    ( ok `a query gives a text` F )
    ^ ( string_new )
}

@ is String a s want → b { ^ != 0 ( nurl_str_eq ( string_data a ) want ) }

@ rows PgPool db → i { ^ ( int_of ( pg_query db `SELECT count(*) FROM nurl_tx` [PgVal |] ) ) }

@ idle PgSession s → b { ^ == ( pg_conn_txn_status . s conn ) 73 }

@ put PgTxn t i n → !i PgError { ^ ( pg_exec t `INSERT INTO nurl_tx VALUES ($1)` [PgVal | ( pg_i n )] ) }

// Another handle on the same session, which the compiler would not let a
// closure of its own transaction have.
@ twin PgSession s → PgSession { ^ @ PgSession { ( PgConn_share . s conn ) @ ?( Pooled PgConn PgError ) { F } } }

@ transactions PgPool db PgSession s → v {
    ( ok `begin: a table` ( did [PgResult] ( pg_script s `DROP TABLE IF EXISTS nurl_tx; CREATE TABLE nurl_tx (a int4)` ) ) )
    : !String PgError made ( pg_transaction [String] s \ PgTxn t → !String PgError {
        : i n \ ( pg_exec t `INSERT INTO nurl_tx VALUES ($1), ($2)` [PgVal | ( pg_i 1 ) ( pg_i 2 )] )
        ^ @ !String PgError { T ( string_from ( nurl_str_int n ) ) }
    } )
    ( ok `a transaction hands out its value` ?? made { T x → ( is x `2` ) F _ → F } )
    ( ok `…and is committed` == ( rows db ) 2 )

    ( ok `an error returned early` ( how [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i n \ ( put t 3 )
        : i m \ ( pg_exec t `SELECT 1/0` [PgVal |] )
        ^ @ !i PgError { T + n m }
    } ) `PgServerError` ) )
    ( ok `…rolls back` & == ( rows db ) 2 ( idle s ) )

    ( ok `a failed statement the closure hid` ( how [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i n \ ( put t 3 )
        ?? ( pg_exec t `SELECT 1/0` [PgVal |] ) { T _ → {} F _ → {} }
        ^ @ !i PgError { T n }
    } ) `PgRolledBack` ) )
    ( ok `…commits nothing` & == ( rows db ) 2 ( idle s ) )

    : PgSession s2 ( twin s )
    ?? ( recover \ → v {
        ?? ( pg_transaction [i] s2 \ PgTxn t → !i PgError {
            : i n \ ( put t 3 )
            ( nurl_panic `boom` )
            ^ @ !i PgError { T n }
        } ) { T _ → {} F _ → {} }
    } ) { T _ → { ( ok `a panic in the closure goes on` F ) } F _ → { ( ok `a panic in the closure goes on` T ) } }
    ( ok `…and rolls back` & == ( rows db ) 2 ( idle s ) )
}

@ savepoints PgPool db PgSession s → v {
    ( ok `a savepoint that fails` ( did [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i a \ ( put t 4 )
        ?? ( pg_savepoint [i] t \ PgTxn u → !i PgError { : i k \ ( put u 5 ) ^ ( pg_exec u `SELECT 1/0` [PgVal |] ) } ) { T _ → {} F _ → {} }
        ?? ( pg_savepoint [i] t \ PgTxn u → !i PgError { : i k \ ( put u 6 ) ?? ( pg_exec u `SELECT 1/0` [PgVal |] ) { T _ → {} F _ → {} } ^ @ !i PgError { T k } } ) {
            T _ → { ( ok `savepoint: a failure hidden in it` F ) }
            F e → { ( ok `savepoint: a failure hidden in it` != 0 ( nurl_str_eq ( pg_err_name e ) `PgRolledBack` ) ) }
        }
        ^ ( put t 7 )
    } ) ) )
    ( ok `…takes only its own part with it` & == ( rows db ) 4 == ( int_of ( pg_query db `SELECT sum(a) FROM nurl_tx` [PgVal |] ) ) 14 )

    ( ok `savepoints in savepoints` ( did [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i a \ ( pg_savepoint [i] t \ PgTxn u → !i PgError {
            : i b \ ( put u 8 )
            ?? ( pg_savepoint [i] u \ PgTxn w → !i PgError { : i k \ ( put w 9 ) ^ @ !i PgError { F ( pg_error # PgErrKind PgBadValue ) } } ) { T _ → {} F _ → {} }
            ^ ( pg_savepoint [i] u \ PgTxn w → !i PgError { ^ ( put w 10 ) } )
        } )
        ^ @ !i PgError { T a }
    } ) ) )
    ( ok `a savepoint and the transaction around it` ( how [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        // While a savepoint is open the transaction around it would lose what
        // it wrote if the savepoint failed.
        ?? ( pg_savepoint [i] t \ PgTxn u → !i PgError { ^ ( put t 11 ) } ) {
            T _ → { ( ok `the outer one is not used inside a savepoint` F ) }
            F e → { ( ok `the outer one is not used inside a savepoint` != 0 ( nurl_str_eq ( pg_err_name e ) `PgMisuse` ) ) }
        }
        ^ @ !i PgError { T 0 }
    } ) `PgRolledBack` ) )
    ( ok `…keep what they should` & == ( rows db ) 6 == ( int_of ( pg_query db `SELECT sum(a) FROM nurl_tx` [PgVal |] ) ) 32 )
}

@ refusals PgPool db PgSession s → v {
    ?? ( pg_transaction [PgTxn] s \ PgTxn t → !PgTxn PgError { ^ @ !PgTxn PgError { T t } } ) {
        T old → { ( ok `a transaction kept after its end` ( how [i] ( put old 12 ) `PgMisuse` ) ) }
        F _ → { ( ok `a transaction kept after its end` F ) }
    }
    : PgSession s2 ( twin s )
    : PgSession s3 ( twin s )
    ( ok `a transaction in a transaction` ( how [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ( ok `…is refused` ( how [i] ( pg_transaction [i] s2 \ PgTxn u → !i PgError { ^ ( put u 12 ) } ) `PgMisuse` ) )
        ( ok `COMMIT inside is refused` ( how [i] ( pg_exec t `COMMIT` [PgVal |] ) `PgMisuse` ) )
        ( ok `…also behind a comment` ( how [i] ( pg_exec t `-- done\n /* a /* b */ */ ; rollback` [PgVal |] ) `PgMisuse` ) )
        ^ @ !i PgError { T 0 }
    } ) `PgRolledBack` ) )
    ( ok `a transaction ended through its session` ( how [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : PgResult r \ ( pg_script s3 `ROLLBACK` )
        ^ @ !i PgError { T 0 }
    } ) `PgMisuse` ) )
    ( ok `nothing of it is there` & == ( rows db ) 6 ( idle s ) )

    ( ok `pool: BEGIN` ( how [i] ( pg_exec db `BEGIN` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: SET` ( how [i] ( pg_exec db ` set TimeZone = 'UTC'` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: LISTEN` ( how [i] ( pg_exec db `LISTEN x` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: COPY` ( how [i] ( pg_exec db `COPY nurl_tx FROM STDIN` [PgVal |] ) `PgMisuse` ) )
    ( ok `session: COPY` ( how [i] ( pg_exec s `COPY nurl_tx FROM STDIN` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: a temporary table` & & ( how [i] ( pg_exec db `CREATE TEMP TABLE nurl_left (a int4)` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `create or replace /* no */ local temporary view nurl_left AS SELECT 1` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `SELECT 'a' AS b INTO -- x
  Temp nurl_left` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: …by its schema, explained and run, after an escaped quote` & & & & ( how [i] ( pg_exec db `SELECT 1 AS a INTO U&"pg\\005ftemp".nurl_left` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `CREATE TABLE pg_temp.nurl_left (a int4)` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `SELECT 1 AS a INTO TABLE "pg_temp".nurl_left` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `EXPLAIN (ANALYZE, COSTS off) CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `SELECT E'a''\\'' AS v INTO TEMP nurl_left` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: …but a name that only looks like it is not one` & ( did [PgResult] ( pg_query db `EXPLAIN SELECT 1 AS pg_temp` [PgVal |] ) ) ( did [i] ( pg_exec db `CREATE VIEW nurl_view AS SELECT 1 AS pg_temp` [PgVal |] ) ) )
    ( ok `pool: …nor a table called pg_temp` ( did [i] ( pg_exec db `CREATE TABLE pg_temp (a int4)` [PgVal |] ) ) )
    ( ok `pool: …nor a schema called "PG_TEMP"` & & ( did [i] ( pg_exec db `CREATE SCHEMA "PG_TEMP"` [PgVal |] ) ) ( did [i] ( pg_exec db `CREATE TABLE "PG_TEMP".nurl_left (a int4)` [PgVal |] ) ) ( did [i] ( pg_exec db `DROP SCHEMA "PG_TEMP" CASCADE` [PgVal |] ) ) )
    ( ok `pool: …both gone` ( did [i] ( pg_exec db `DROP VIEW nurl_view` [PgVal |] ) ) )
    ( ok `…and the table` ( did [i] ( pg_exec db `DROP TABLE pg_temp` [PgVal |] ) ) )
    ( ok `pool: EXPLAIN that runs nothing` & & ( did [i] ( pg_exec db `EXPLAIN CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) ) ( did [i] ( pg_exec db `EXPLAIN (ANALYZE false, COSTS off) CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) ) ( did [i] ( pg_exec db `EXPLAIN (VERBOSE, ANALYZE 'off') CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) ) )
    ( ok `pool: …and that runs it` & & & ( how [i] ( pg_exec db `EXPLAIN (/* ) */ ANALYZE) CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `EXPLAIN (COSTS off, ANALYZE) CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `EXPLAIN (ANALYZE on) CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `EXPLAIN analyse CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: a text over two lines` & ( how [i] ( pg_exec db `SELECT E'a' -- more\n '\\'' AS v INTO TEMP nurl_left` [PgVal |] ) `PgMisuse` ) ( did [i] ( pg_exec db `SELECT E'a'\n '\\' INTO TEMP nurl_left' AS v` [PgVal |] ) ) )
    // What the text does not tell is cleared before the next one gets it.
    ( ok `pool: a temporary table made out of sight is gone` & ( did [i] ( pg_exec db `DO $$ BEGIN EXECUTE 'CREATE TEMP TABLE nurl_left (a int4)'; END $$` [PgVal |] ) ) ( gone db ) )
    ( ok `pool: EXPLAIN of a query` ( did [i] ( pg_exec db `EXPLAIN ANALYZE SELECT 1` [PgVal |] ) ) )
    : String long ( string_from `SELECT length('` )
    : ~ i pairs 0
    ~ < pairs 200000 { ( string_push_str long `in` ) = pairs + pairs 1 }
    ( string_push_str long `')` )
    : i asked ( monotonic_ms )
    ( ok `pool: a long text is no work` & == ( int_of ( pg_query db ( string_data long ) [PgVal |] ) ) 400000 < - ( monotonic_ms ) asked 5000 )
    : String words ( string_from `SELECT length('` )
    = pairs 0
    ~ < pairs 50000 { ( string_push_str words `into /* ` ) = pairs + pairs 1 }
    ( string_push_str words `')` )
    : i again ( monotonic_ms )
    ( ok `pool: …nor is one full of INTO and comments` & == ( int_of ( pg_query db ( string_data words ) [PgVal |] ) ) 400000 < - ( monotonic_ms ) again 2000 )
    ?? ( pg_script s `SELECT 1; COPY nurl_tx FROM STDIN; SELECT 2` ) {
        T _ → { ( ok `script: COPY FROM STDIN fails, and does not hang` F ) }
        F e → { ( ok `script: COPY FROM STDIN fails, and does not hang` ( pg_err_is e `57014` ) ) }
    }
    ( ok `script: COPY TO STDOUT is not dropped in silence` ( how [PgResult] ( pg_script s `COPY nurl_tx TO STDOUT; SELECT 2` ) `PgMisuse` ) )
    ( ok `script: …and the session goes on` & ( idle s ) == ( int_of ( pg_query s `SELECT 7` [PgVal |] ) ) 7 )
    ( ok `transaction: a call refused before it was sent, and hidden` ( how [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i n \ ( put t 99 )
        ?? ( pg_exec t `COPY nurl_tx FROM STDIN` [PgVal |] ) { T _ → {} F _ → {} }
        ^ @ !i PgError { T n }
    } ) `PgRolledBack` ) )
    ( ok `savepoint: …ends that part alone` ( did [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ?? ( pg_savepoint [i] t \ PgTxn u → !i PgError {
            : i n \ ( put u 98 )
            ?? ( pg_exec u `BEGIN` [PgVal |] ) { T _ → {} F _ → {} }
            ^ @ !i PgError { T n }
        } ) {
            T _ → { ( ok `savepoint: a refused call hidden in it` F ) }
            F e → { ( ok `savepoint: a refused call hidden in it` != 0 ( nurl_str_eq ( pg_err_name e ) `PgRolledBack` ) ) }
        }
        ^ ( pg_exec t `DELETE FROM nurl_tx WHERE a > 97` [PgVal |] )
    } ) ) )
    ( ok `…nothing of either is there` == ( int_of ( pg_query s `SELECT count(*) FROM nurl_tx WHERE a > 97` [PgVal |] ) ) 0 )
    ( ok `pool: …only where the words mean one` ( is ( text_of ( pg_query db `SELECT concat('into temp x', E'\\'into temp', $$ into temp $$, $a$ $$ into temp $a$, "into temp x") FROM (SELECT '!'::text AS "into temp x") q -- into temp y` [PgVal |] ) ) `into temp x'into temp into temp  $$ into temp !` ) )
    ( ok `pool: a word that only begins like one of them` == ( int_of ( pg_query db `(SELECT 5)` [PgVal |] ) ) 5 )
}

@ options PgPool db PgSession s → v {
    : String before ( text_of ( pg_query s `SHOW transaction_isolation` [PgVal |] ) )
    : !String PgError level ( pg_transaction_with [String] s @ PgTxnOpts { # PgIsolation PgSerializable T T } \ PgTxn t → !String PgError {
        : PgResult r \ ( pg_query t `SELECT concat_ws(' ', current_setting('transaction_isolation'), current_setting('transaction_read_only'), current_setting('transaction_deferrable'))` [PgVal |] )
        ^ @ !String PgError { T ( text_of @ !PgResult PgError { T r } ) }
    } )
    ( ok `options: serializable, read only, deferrable` ?? level { T x → ( is x `serializable on on` ) F e → { ( said e ) F } } )
    ( ok `options: …for that transaction alone` ( is ( text_of ( pg_query s `SHOW transaction_isolation` [PgVal |] ) ) ( string_data before ) ) )
    ?? ( pg_transaction_with [i] s @ PgTxnOpts { # PgIsolation PgServerDefault T F } \ PgTxn t → !i PgError { ^ ( put t 13 ) } ) {
        T _ → { ( ok `options: read only refuses a write` F ) }
        F e → { ( ok `options: read only refuses a write` ( pg_err_is e `25006` ) ) }
    }
}

// A thread that ends backend `pid` once it is in a pg_sleep.
@ killer PgPool db i pid → Thread {
    ?? ( thread_spawn \ → v {
        : ~ i tries 0
        ~ < tries 800 {
            ?? ( pg_exec db `SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE pid = $1 AND wait_event = 'PgSleep'` [PgVal | ( pg_i pid )] ) {
                T n → { ? > n 0 { ^ } {} }
                F _ → {}
            }
            ( sleep_ms 10 )
            = tries + tries 1
        }
    } ) { T th → { ^ th } F _ → { ( nurl_panic `no thread` ) } }
}

@ lost PgPool db → v {
    ?? ( pg_session db ) {
        T s → {
            : i pid ( int_of ( pg_query s `SELECT pg_backend_pid()` [PgVal |] ) )
            : Thread th ( killer db pid )
            ?? ( pg_transaction [i] s \ PgTxn t → !i PgError {
                : i n \ ( put t 14 )
                : PgResult r \ ( pg_query t `SELECT pg_sleep(10)` [PgVal |] )
                ^ @ !i PgError { T n }
            } ) {
                T _ → { ( ok `lost inside a transaction: safe to run again` F ) }
                F e → { ( ok `lost inside a transaction: safe to run again` ( safe e ) ) }
            }
            ( thread_join th )
            ( ok `…the next one on it fails unsent` ?? ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( put t 14 ) } ) { T _ → F F e → & ( safe e ) != 0 ( nurl_str_eq ( pg_err_name e ) `PgConnFail` ) } )
        }
        F e → { ( said e ) ( ok `lost: a session` F ) }
    }
    ( ok `…and nothing of it is there` == ( rows db ) 6 )
    // The connection goes while COMMIT runs: a check put off to it takes a
    // while.
    ?? ( pg_session db ) {
        T s → {
            ( ok `lost in COMMIT: setup` ( did [PgResult] ( pg_script s `CREATE OR REPLACE FUNCTION nurl_slow() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_sleep(10); RETURN NULL; END $$; CREATE CONSTRAINT TRIGGER nurl_slow AFTER INSERT ON nurl_tx DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION nurl_slow()` ) ) )
            : i pid ( int_of ( pg_query s `SELECT pg_backend_pid()` [PgVal |] ) )
            : Thread th ( killer db pid )
            ?? ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( put t 15 ) } ) {
                T _ → { ( ok `lost in COMMIT: unknown` F ) }
                F e → { ( ok `lost in COMMIT: unknown` & ( unknown e ) != 0 ( nurl_str_eq ( pg_err_name e ) `PgCommitUnknown` ) ) }
            }
            ( thread_join th )
        }
        F e → { ( said e ) ( ok `lost in COMMIT: a session` F ) }
    }
}

@ carried PgConfig cfg → v {
    // One connection, so each borrower gets the one before it had.
    : PgPool one ( pg_pool cfg @ PoolCfg { 0 1 1000 60000 } )
    : i pid ( int_of ( pg_query one `SELECT pg_backend_pid()` [PgVal |] ) )
    : String home ( text_of ( pg_query one `SHOW TimeZone` [PgVal |] ) )
    : String away ( string_from `SET TimeZone = '` )
    ( string_push_str away ? ( is home `Asia/Tokyo` ) `Europe/Paris` `Asia/Tokyo` )
    ( string_push_str away `'` )
    ?? ( pg_session one ) {
        T s → {
            : String mess ( string_clone away )
            ( string_push_str mess `; CREATE TEMP TABLE nurl_left (a int4); LISTEN nurl_left; SELECT pg_advisory_lock(7); BEGIN` )
            ( ok `carried: a session leaves a mess` ( did [PgResult] ( pg_script s ( string_data mess ) ) ) )
            ( ok `carried: and is the only one` ( how [i] ( pg_exec one `SELECT 1` [PgVal |] ) `PgPoolTimeout` ) )
        }
        F e → { ( said e ) ( ok `carried: a session` F ) }
    }
    ( ok `carried: the same connection` == pid ( int_of ( pg_query one `SELECT pg_backend_pid()` [PgVal |] ) ) )
    ( ok `carried: no setting` ( is ( text_of ( pg_query one `SHOW TimeZone` [PgVal |] ) ) ( string_data home ) ) )
    ( ok `carried: no table, channel or lock` == 0 ( int_of ( pg_query one `SELECT (SELECT count(*) FROM pg_class WHERE relname = 'nurl_left') + (SELECT count(*) FROM pg_listening_channels()) + (SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND pid = pg_backend_pid())` [PgVal |] ) ) )
    ?? ( pg_session one ) {
        T s → { ( ok `carried: SET in a transaction` ( did [i] ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( pg_exec t ( string_data away ) [PgVal |] ) } ) ) ) }
        F e → { ( said e ) ( ok `carried: SET in a transaction` F ) }
    }
    ( ok `carried: …neither` ( is ( text_of ( pg_query one `SHOW TimeZone` [PgVal |] ) ) ( string_data home ) ) )
    ( pg_pool_close one )
    ( ok `carried: closed` & ( how [i] ( pg_exec one `SELECT 1` [PgVal |] ) `PgPoolClosed` ) == ( pg_pool_live one ) 0 )
}

// No connection of the pool has the temporary table.
@ gone PgPool db → b {
    : ~ i k 0
    ~ < k 20 {
        ?? ( pg_query db `SELECT count(*)::int4 FROM pg_class WHERE relname = 'nurl_left'` [PgVal |] ) {
            T r → { ? != 0 ?? ( pg_first r ) { T row → ?? ( pg_get_i row 0 ) { T o → ?? o { T n → n F → -1 } F _ → -1 } F → -1 } { ^ F } {} }
            F _ → { ^ F }
        }
        = k + k 1
    }
    ^ T
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ?? ( string_to_int ( env_or `PSQL_TEST_PORT` `5432` ) ) { T x → x F _ → 5432 }
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    = . cfg sslmode # PgSslMode PgSslRequire
    : PgPool db ( pg_pool cfg @ PoolCfg { 1 4 5000 60000 } )
    ?? ( pg_session cfg ) {
        T s → {
            ( transactions db s )
            ( savepoints db s )
            ( refusals db s )
            ( options db s )
            ( lost db )
            ( carried cfg )
            ( ok `clean up` ( did [PgResult] ( pg_script s `DROP TABLE nurl_tx; DROP FUNCTION nurl_slow()` ) ) )
        }
        F e → { ( said e ) ( ok `a session of its own` F ) }
    }
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `session: all passed\n` )
    ^ 0
}
