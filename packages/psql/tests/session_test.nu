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

    ( ok `a transaction without a value` ( did [v] ( pg_transaction [v] s \ PgTxn t → !v PgError { ^ ( pg_savepoint [v] t \ PgTxn u → !v PgError { ^ @ !v PgError { T 0 } } ) } ) ) )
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

@ made_in_stream PgPool db → !i PgError {
    : PgSession s \ ( pg_session db )
    ^ ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgRows rs \ ( pg_stream t `CREATE TEMP TABLE nurl_left AS SELECT 1 AS a` [PgVal |] )
        : b _n \ ( pg_next rs )
        ^ @ !i PgError { T 1 }
    } )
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
    // …and by a script that commits, which a rollback could not take back.
    : PgSession s4 ( twin s )
    ( ok `a COMMIT through its session, hidden` ( how [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i n \ ( put t 14 )
        ?? ( pg_script s4 `COMMIT` ) { T _ → {} F _ → {} }
        ?? ( pg_exec s4 `COMMIT` [PgVal |] ) { T _ → {} F _ → {} }
        : i m \ ( pg_exec t `SELECT 1/0` [PgVal |] )
        ^ @ !i PgError { T n }
    } ) `PgServerError` ) )
    ( ok `…commits nothing` & == ( rows db ) 6 ( idle s ) )
    ( ok `…and the session takes a script again` ( did [PgResult] ( pg_script s `SELECT 1` ) ) )

    ( ok `pool: BEGIN` ( how [i] ( pg_exec db `BEGIN` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: SET` ( how [i] ( pg_exec db ` set TimeZone = 'UTC'` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: LISTEN` ( how [i] ( pg_exec db `LISTEN x` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: COPY` ( how [i] ( pg_exec db `COPY nurl_tx FROM STDIN` [PgVal |] ) `PgMisuse` ) )
    ( ok `session: COPY` ( how [i] ( pg_exec s `COPY nurl_tx FROM STDIN` [PgVal |] ) `PgMisuse` ) )
    ( ok `pool: a temporary table` & & ( how [i] ( pg_exec db `CREATE TEMP TABLE nurl_left (a int4)` [PgVal |] ) `PgMisuse` ) ( how [i] ( pg_exec db `create or replace /* no */ local temporary view nurl_left AS SELECT 1` [PgVal |] ) `PgMisuse` ) ( did [i] ( pg_exec db `CREATE TABLE temp (a int4)` [PgVal |] ) ) )
    ( ok `…a table called temp is none` ( did [i] ( pg_exec db `DROP TABLE temp` [PgVal |] ) ) )
    // What the text does not tell is cleared before the next one gets it.
    ( ok `pool: a temporary table made out of sight is gone` & ( did [i] ( pg_exec db `DO $$ BEGIN EXECUTE 'CREATE TEMP TABLE nurl_left (a int4)'; END $$` [PgVal |] ) ) ( gone db ) )
    ( ok `pool: …by SELECT INTO` & ( did [i] ( pg_exec db `SELECT 'a\\' AS b INTO TEMP nurl_left` [PgVal |] ) ) ( gone db ) )
    ( ok `pool: …by WITH` & ( did [i] ( pg_exec db `WITH x AS (SELECT 1 AS a) SELECT a INTO TEMP nurl_left FROM x` [PgVal |] ) ) ( gone db ) )
    ( ok `pool: …in pg_temp` & ( did [i] ( pg_exec db `CREATE TABLE pg_temp.nurl_left (a int4)` [PgVal |] ) ) ( gone db ) )
    ( ok `pool: …under EXPLAIN` & ( did [i] ( pg_exec db `EXPLAIN (ANALYZE) CREATE TEMP TABLE nurl_left AS SELECT 1` [PgVal |] ) ) ( gone db ) )
    : ( Vec ( Vec PgVal ) ) none ( vec_new [( Vec PgVal )] )
    ( vec_push [( Vec PgVal )] none ( vec_new [PgVal] ) )
    ( ok `pool: …in a batch` & ( did [( Vec PgResult )] ( pg_query_many db `SELECT 1 AS a INTO TEMP nurl_left` none ) ) ( gone db ) )
    ( ok `pool: …through a stream` & ( did [i] ( made_in_stream db ) ) ( gone db ) )
    ( ok `pool: EXPLAIN of a query` ( did [i] ( pg_exec db `EXPLAIN ANALYZE SELECT 1` [PgVal |] ) ) )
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

// The rows of `sql` counted and summed by their first cell, at most `stop`.
@ drain PgTxn t s sql i stop → !i PgError {
    : ~ PgRows rs \ ( pg_stream t sql [PgVal |] )
    : ~ i n 0
    : ~ i sum 0
    ~ & < n stop \ ( pg_next rs ) {
        = n + n 1
        = sum + sum ?? \ ( pg_get_i ( pg_current rs ) 0 ) { T x → x F → 0 }
    }
    ^ @ !i PgError { T sum }
}

@ sums PgSession s s name s sql i stop i want → v {
    ?? ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( drain t sql stop ) } ) {
        T x → { ( ok name == x want ) }
        F e → { ( said e ) ( ok name F ) }
    }
}

@ cursors PgTxn t → i { ^ ( int_of ( pg_query t `SELECT count(*) FROM pg_cursors WHERE name LIKE 'nurl_p%'` [PgVal |] ) ) }

@ streams PgConfig cfg PgSession s → v {
    ( ok `stream: 200000 rows in order, each once` ?? ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgRows rs \ ( pg_stream t `SELECT g FROM generate_series(1, 200000) g` [PgVal |] )
        : ~ i n 0
        : ~ b each T
        ~ \ ( pg_next rs ) {
            = n + n 1
            = each & each == n ?? \ ( pg_get_i ( pg_current rs ) 0 ) { T x → x F → 0 }
        }
        ^ @ !i PgError { T ? each n -1 }
    } ) { T n → == n 200000 F _ → F } )
    ( sums s `stream: none` `SELECT 1 WHERE false` 1000 0 )
    ( sums s `stream: just one batch` `SELECT g FROM generate_series(1, 64) g` 1000 2080 )
    ( sums s `stream: one more than a batch` `SELECT g FROM generate_series(1, 65) g` 1000 2145 )
    ( sums s `stream: left early` `SELECT g FROM generate_series(1, 200000) g` 100 5050 )
    ( sums s `stream: wide rows` `SELECT g, repeat('x', 300000) FROM generate_series(1, 300) g` 1000 45150 )
    ( sums s `stream: a statement that returns no rows` `CREATE TEMP TABLE nurl_st AS SELECT g FROM generate_series(1, 5) g` 10 0 )
    ( sums s `stream: DELETE … RETURNING` `DELETE FROM nurl_st RETURNING g` 10 15 )
    ( ok `stream: …after them the session is idle, no portal open` ( idle s ) )
    ( ok `stream: with values, two at once, and a statement between` ( did [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgRows a \ ( pg_stream t `SELECT g FROM generate_series(1, $1::int4) g` [PgVal | ( pg_i 1000 )] )
        : ( Vec PgVal ) v ( vec_new [PgVal] )
        ( vec_push [PgVal] v ( pg_i 1000 ) )
        : ~ PgRows b \ ( pg_stream_vec t `SELECT -g FROM generate_series(1, $1::int4) g` v )
        : ~ i sum 0
        : ~ i n 0
        ~ & \ ( pg_next a ) \ ( pg_next b ) {
            = n + n 1
            = sum + sum ?? \ ( pg_get_i ( pg_current a ) 0 ) { T x → x F → 0 }
            = sum + sum ?? \ ( pg_get_i ( pg_current b ) 0 ) { T x → x F → 0 }
            ? == % n 100 0 { : PgResult r \ ( pg_query t `SELECT 1` [PgVal |] ) } {}
        }
        ( ok `stream: …each its own rows` & == n 1000 == sum 0 )
        ^ @ !i PgError { T 0 }
    } ) ) )
    ( ok `stream: closed when left early` ( did [i] ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i sum \ ( drain t `SELECT g FROM generate_series(1, 200000) g` 100 )
        ( ok `stream: …no cursor of it` == 0 ( cursors t ) )
        : i one \ ( drain t `SELECT 1` 10 )
        : i more \ ( drain t `SELECT g FROM generate_series(1, 5000) g` 10000 )
        ( ok `stream: …nor of one read to its end` == 0 ( cursors t ) )
        ^ @ !i PgError { T sum }
    } ) ) )
    ?? ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( drain t `SELECT 100 / (1500 - g) FROM generate_series(1, 2000) g` 5000 ) } ) {
        T _ → { ( ok `stream: an error among the rows` F ) }
        F e → { ( ok `stream: an error among the rows` & ( pg_err_is e `22012` ) ( idle s ) ) }
    }
    ?? ( pg_transaction [PgRows] s \ PgTxn t → !PgRows PgError { ^ ( pg_stream t `SELECT g FROM generate_series(1, 200) g` [PgVal |] ) } ) {
        T old → {
            : ~ PgRows rs old
            : ~ i n 0
            : ~ b misuse F
            ~ T { ?? ( pg_next rs ) { T more → { ? more { = n + n 1 } { break } } F e → { = misuse != 0 ( nurl_str_eq ( pg_err_name e ) `PgMisuse` ) break } } }
            ( ok `stream: kept after its transaction, it says so and does not end early` & misuse == n 64 )
        }
        F e → { ( said e ) ( ok `stream: kept after its transaction, it says so and does not end early` F ) }
    }
    // The statement is closed as soon as it has run: its portal stays.
    : ~ PgConfig bare ( pg_config_clone cfg )
    = . bare stmt_cache 0
    ?? ( pg_session bare ) { T s0 → { ( sums s0 `stream: without a statement cache` `SELECT g FROM generate_series(1, 5000) g` 10000 12502500 ) } F e → { ( said e ) ( ok `stream: without a statement cache` F ) } }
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

// An INTO that belongs to an INSERT costs no cleaning: the statement is still
// prepared for the next borrower.
@ kept_prepared PgConfig cfg → v {
    : PgPool one ( pg_pool cfg @ PoolCfg { 0 1 1000 60000 } )
    ( ok `pool: INSERT INTO in a WITH` ( did [PgResult] ( pg_query one `WITH added AS (INSERT INTO nurl_tx VALUES ($1) RETURNING a), gone AS (DELETE FROM nurl_tx WHERE a = 77) SELECT a FROM added` [PgVal | ( pg_i 77 )] ) ) )
    ( ok `…is still prepared after it` == ( int_of ( pg_query one `SELECT count(*) FROM pg_prepared_statements WHERE statement LIKE 'WITH added%'` [PgVal |] ) ) 1 )
    ( ok `…and gone from the table` ( did [i] ( pg_exec one `DELETE FROM nurl_tx WHERE a = 77` [PgVal |] ) ) )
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

// Text comes as UTF-8, or not at all.
@ encodings PgPool db → v {
    ?? ( pg_session db ) {
        T s → {
            ( ok `encoding: the same one again` & ( did [PgResult] ( pg_script s `SET client_encoding = 'UTF8'` ) ) ( is ( text_of ( pg_query s `SELECT 'äö'` [PgVal |] ) ) `äö` ) )
            ( ok `encoding: another for a while, inside one request` ( did [PgResult] ( pg_script s `BEGIN; SET LOCAL client_encoding = 'LATIN1'; COMMIT` ) ) )
            ( ok `encoding: text as before` ( is ( text_of ( pg_query s `SELECT 'äö'` [PgVal |] ) ) `äö` ) )
            ( ok `encoding: another one is refused` ( how [PgResult] ( pg_query s `SELECT 'äö', set_config('client_encoding', 'LATIN1', false)` [PgVal |] ) `PgMisuse` ) )
            ( ok `encoding: …and ends the connection` ( how [PgResult] ( pg_query s `SELECT 'äö'` [PgVal |] ) `PgConnFail` ) )
        }
        F e → { ( said e ) ( ok `encoding: a session` F ) }
    }
    ( ok `encoding: the pool has a good one` ( is ( text_of ( pg_query db `SELECT 'äö'` [PgVal |] ) ) `äö` ) )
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
            ( streams cfg s )
            ( lost db )
            ( encodings db )
            ( carried cfg )
            ( kept_prepared cfg )
            ( ok `clean up` ( did [PgResult] ( pg_script s `DROP TABLE nurl_tx; DROP FUNCTION nurl_slow()` ) ) )
        }
        F e → { ( said e ) ( ok `a session of its own` F ) }
    }
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `session: all passed\n` )
    ^ 0
}
