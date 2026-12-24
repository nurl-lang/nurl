// packages/psql/tests/copy_test.nu — COPY against a live server, both ways:
// what arrives, what is refused, and that the connection is sound after every
// way a copy can end. The server is named as in live_test.nu.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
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

// It answered `want`.
@ gave ! i PgError r i want → b {
    ?? r {
        T n → { ? == n want { ^ T } {} ( nurl_print `  got ` ) ( nurl_print ( nurl_str_int n ) ) ( nurl_print `\n` ) ^ F }
        F e → { ( said e ) ^ F }
    }
}

// It failed so: the kind, or the SQLSTATE.
@ failed ! i PgError r s how → b {
    ?? r {
        T _ → { ( nurl_print `  it did not fail\n` ) ^ F }
        F e → {
            ? | ( pg_err_is e how ) != 0 ( nurl_str_eq how ( pg_err_name e ) ) { ^ T } {}
            ( said e )
            ^ F
        }
    }
}

@ num PgSession s s sql → i {
    ?? ( pg_query s sql [PgVal |] ) {
        T r → { ^ ?? ( pg_first r ) { T row → ?? ( pg_get_i row 0 ) { T o → ?? o { T x → x F → -1 } F _ → -1 } F → -1 } }
        F e → { ( said e ) ^ -2 }
    }
}

@ sound PgSession s → b { ^ & == ( pg_conn_txn_status . s conn ) 73 == ( num s `SELECT 42` ) 42 }

@ text s x → ( Slice u ) { ^ ( slice_of_str x ) }

// Read a copy out whole; how many bytes, and a sum of them.
@ drain PgTxn t s sql ( Vec u ) into → !i PgError {
    : ~ PgCopyOut o \ ( pg_copy_out t sql )
    : ~ i n 0
    ~ \ ( pg_copy_next o ) {
        : ( Slice u ) d ( pg_copy_data o )
        = n + n ( slice_len [u] d )
        ? < ( vec_len [u] into ) 4096 { ( pgw_put_slice into d ) } {}
    }
    ^ @ !i PgError { T n }
}

@ data_in PgSession s → v {
    ( ok `in: text` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp (a, b) FROM STDIN` )
        \ ( pg_copy_write c ( text `1\tone\n2\tt` ) )
        \ ( pg_copy_write c ( text `` ) )
        \ ( pg_copy_write c ( text `wo\n3\t\\N\n` ) )
        ^ ( pg_copy_end c )
    } ) 3 ) )
    ( ok `in: …is there` & == ( num s `SELECT count(*) FROM nurl_cp` ) 3 == ( num s `SELECT a FROM nurl_cp WHERE b IS NULL` ) 3 )
    ( ok `in: csv` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp (a, b) FROM STDIN (FORMAT csv, HEADER)` )
        \ ( pg_copy_write c ( text `a,b\n4,"x,\ny"\n` ) )
        ^ ( pg_copy_end c )
    } ) 1 ) )
    ( ok `in: …a quoted line break` == ( num s `SELECT length(b) FROM nurl_cp WHERE a = 4` ) 4 )
    ( ok `in: nothing` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp FROM STDIN` )
        ^ ( pg_copy_end c )
    } ) 0 ) )
    ( ok `in: one write of 6 MB` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : String big ( string_new )
        : ~ i k 0
        ~ < k 100000 { ( string_push_int big + 1000 k ) ( string_push_str big `\tsixty bytes of text sixty bytes of text sixty bytes\n` ) = k + k 1 }
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp (a, b) FROM STDIN` )
        \ ( pg_copy_write c ( string_bytes big ) )
        ^ ( pg_copy_end c )
    } ) 100000 ) )
    ( ok `in: …and the session is sound` ( sound s ) )
}

@ endings PgSession s → v {
    : i before ( num s `SELECT count(*) FROM nurl_cp` )
    ( ok `in: dropped without its end` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp (a, b) FROM STDIN` )
        \ ( pg_copy_write c ( text `9\tnine\n` ) )
        ^ @ !i PgError { T 0 }
    } ) `PgRolledBack` ) )
    ( ok `in: …keeps nothing` & ( sound s ) == before ( num s `SELECT count(*) FROM nurl_cp` ) )
    ( ok `in: a savepoint around one given up` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : !i PgError part ( pg_savepoint [i] t \ PgTxn p → !i PgError {
            : ~ PgCopyIn c \ ( pg_copy_in p `COPY nurl_cp (a, b) FROM STDIN` )
            \ ( pg_copy_write c ( text `9\tnine\n` ) )
            ^ @ !i PgError { F ( pg_error_text # PgErrKind PgMisuse `changed my mind` ) }
        } )
        ( ok `in: …its own error comes out` ( failed part `PgMisuse` ) )
        ^ ( pg_exec t `INSERT INTO nurl_cp VALUES (-1, 'kept')` [PgVal |] )
    } ) 1 ) )
    ( ok `in: …the rest is kept` & ( sound s ) == + before 1 ( num s `SELECT count(*) FROM nurl_cp` ) )
    ( ok `in: bad data is the server's error` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp (a, b) FROM STDIN` )
        \ ( pg_copy_write c ( text `x\tno number\n` ) )
        ^ ( pg_copy_end c )
    } ) `22P02` ) )
    ( ok `in: …sound` ( sound s ) )
    ( ok `in: bad data stops a long copy early` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp (a, b) FROM STDIN` )
        \ ( pg_copy_write c ( text `x\tno number\n` ) )
        : ~ i k 0
        ~ < k 100000000 { \ ( pg_copy_write c ( text `5\tfive, and some more of it to fill the line up\n` ) ) = k + k 1 }
        ^ @ !i PgError { T k }
    } ) `22P02` ) )
    ( ok `in: …sound` ( sound s ) )
    // A trigger before the statement fails when nothing was read yet: a Sync
    // sent too early would be answered, and every answer after it be another's.
    ( ok `in: fails before it reads` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp_no (a) FROM STDIN` )
        \ ( pg_copy_write c ( text `1\n` ) )
        ^ ( pg_copy_end c )
    } ) `P0001` ) )
    ( ok `in: …sound` & ( sound s ) ( sound s ) )
    // Every row makes the server talk; it reads on only when it is heard.
    ( ok `in: notices while it runs` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp_loud (a) FROM STDIN` )
        : ~ i k 0
        ~ < k 40000 { \ ( pg_copy_write c ( text `1\n` ) ) = k + k 1 }
        ^ ( pg_copy_end c )
    } ) 40000 ) )
    ( ok `in: …sound` ( sound s ) )
    ( ok `in: a statement beside it ends the closure` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp (a, b) FROM STDIN` )
        : !i PgError r ( pg_savepoint [i] t \ PgTxn p → !i PgError { ^ @ !i PgError { T 0 } } )
        ( ok `in: nothing else runs meanwhile` ( failed r `PgMisuse` ) )
        ^ ( pg_exec t `SELECT 1` [PgVal |] )
    } ) `PgMisuse` ) )
    ( ok `in: …sound` ( sound s ) )
}

@ refusals PgSession s → v {
    ( ok `in: of a COPY TO` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp TO STDOUT` )
        ^ ( pg_copy_end c )
    } ) `PgMisuse` ) )
    ( ok `out: of a COPY FROM` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ^ ( drain t `COPY nurl_cp FROM STDIN` ( vec_new [u] ) )
    } ) `PgMisuse` ) )
    ( ok `in: not a COPY` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `DELETE FROM nurl_cp` )
        ^ ( pg_copy_end c )
    } ) `PgMisuse` ) )
    ( ok `in: no such table` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_none FROM STDIN` )
        ^ ( pg_copy_end c )
    } ) `42P01` ) )
    ( ok `in: ended twice` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp FROM STDIN` )
        : i _n \ ( pg_copy_end c )
        ^ ( pg_copy_end c )
    } ) `PgMisuse` ) )
    ( ok `in: …sound` ( sound s ) )
    ?? ( pg_script s `SELECT 1; COPY nurl_cp FROM STDIN; SELECT 2` ) {
        T _ → { ( ok `script: COPY FROM STDIN fails, and does not hang` F ) }
        F e → { ( ok `script: COPY FROM STDIN fails, and does not hang` ( pg_err_is e `57014` ) ) }
    }
    ?? ( pg_script s `COPY nurl_cp TO STDOUT; SELECT 2` ) {
        T _ → { ( ok `script: COPY TO STDOUT is not dropped in silence` F ) }
        F e → { ( ok `script: COPY TO STDOUT is not dropped in silence` != 0 ( nurl_str_eq `PgMisuse` ( pg_err_name e ) ) ) }
    }
    ( ok `script: …sound` ( sound s ) )
}

@ rows PgSession s → v {
    ( ok `rows: binary, every type and NULL` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_ty` `b, i2, i4, i8, f4, f8, t, v, bp, js, jb, u, by, d, ts, tz` )
        ( ok `rows: …in binary` . c binary )
        : ( Vec u ) raw ( vec_new [u] )
        ( vec_push [u] raw # u 0 ) ( vec_push [u] raw # u 255 )
        ( pg_put_b c T ) ( pg_put_i c -7 ) ( pg_put_i c 70000 ) ( pg_put_i c -5000000000 ) ( pg_put_f c 1.5 ) ( pg_put_f c 0.1 ) ( pg_put_s c `a\tb\\c\n` ) ( pg_put_s c `ä` ) ( pg_put_s c `xy` ) ( pg_put_s c `{"a":1}` ) ( pg_put_s c `{"a": 2}` ) ( pg_put_s c `00112233-4455-6677-8899-aabbccddeeff` ) ( pg_put_bytes c ( slice_from_vec [u] raw ) ) ( pg_put_date c 19782 ) ( pg_put_ts c 1709210096123456 ) ( pg_put_ts c 1709210096123456 )
        \ ( pg_row_end c )
        ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c )
        \ ( pg_row_end c )
        ^ ( pg_copy_end c )
    } ) 2 ) )
    ( ok `rows: …as the server sees them` == 1 ( num s `SELECT count(*) FROM nurl_ty WHERE b AND i2 = -7 AND i4 = 70000 AND i8 = -5000000000 AND f4 = 1.5 AND f8 = 0.1 AND t = E'a\\tb\\\\c\\n' AND v = 'ä' AND bp = 'xy' AND js::text = '{"a":1}' AND jb = '{"a":2}' AND u = '00112233-4455-6677-8899-aabbccddeeff' AND by = '\\x00ff' AND d = '2024-02-29' AND ts = '2024-02-29 12:34:56.123456' AND tz = '2024-02-29 12:34:56.123456+00'` ) )
    ( ok `rows: …and the NULLs` == 1 ( num s `SELECT count(*) FROM nurl_ty WHERE nurl_ty IS NULL` ) )
    ( ok `rows: through text, for a type not known here` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_tx2` `n, iv, t, by, i, b, ts` )
        ( ok `rows: …in text` ! . c binary )
        : ( Vec u ) raw ( vec_new [u] )
        ( vec_push [u] raw # u 0 ) ( vec_push [u] raw # u 92 )
        ( pg_put_s c `12345678901234567890.123` ) ( pg_put_s c `1 day` ) ( pg_put_s c `a\tb\\c\nd\\N` ) ( pg_put_bytes c ( slice_from_vec [u] raw ) ) ( pg_put_i c 5 ) ( pg_put_b c F ) ( pg_put_ts c 1709210096123456 )
        \ ( pg_row_end c )
        ( pg_put_null c ) ( pg_put_null c ) ( pg_put_s c `` ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c ) ( pg_put_null c )
        \ ( pg_row_end c )
        ^ ( pg_copy_end c )
    } ) 2 ) )
    ( ok `rows: …as the server sees them` == 1 ( num s `SELECT count(*) FROM nurl_tx2 WHERE n = 12345678901234567890.123 AND iv = '1 day' AND t = E'a\\tb\\\\c\\nd\\\\N' AND by = '\\x005c' AND i = 5 AND NOT b AND ts = '2024-02-29 12:34:56.123456'` ) )
    ( ok `rows: …an empty text is not NULL` == 1 ( num s `SELECT count(*) FROM nurl_tx2 WHERE t = '' AND n IS NULL` ) )
    ( ok `rows: a value of another type is refused, the row left out` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_cp` `a, b` )
        ( pg_put_i c 2000001 ) ( pg_put_s c `x` )
        \ ( pg_row_end c )
        ( pg_put_s c `12` ) ( pg_put_s c `x` )
        ( ok `rows: …a text for an int` ( miss ( pg_row_end c ) ) )
        ( pg_put_i c 1 ) ( pg_put_i c 2 )
        ( ok `rows: …an int for a text` ( miss ( pg_row_end c ) ) )
        ( pg_put_i c 3000000000 ) ( pg_put_s c `x` )
        ( ok `rows: …too large for int4` ( miss ( pg_row_end c ) ) )
        ( pg_put_i c 1 )
        ( ok `rows: …too few` ( miss ( pg_row_end c ) ) )
        ( pg_put_i c 2000002 ) ( pg_put_null c )
        \ ( pg_row_end c )
        ^ ( pg_copy_end c )
    } ) 2 ) )
    ( ok `rows: an instant before the first there is` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_ty` `ts, tz` )
        ( pg_put_ts c PGW_TIME_WRAPS ) ( pg_put_null c )
        ( ok `rows: …is refused, and is not -infinity` ( miss ( pg_row_end c ) ) )
        ( pg_put_null c ) ( pg_put_ts c PGW_TIME_WRAPS )
        ( ok `rows: …with a time zone, too` ( miss ( pg_row_end c ) ) )
        ^ ( pg_copy_end c )
    } ) 0 ) )
    ( ok `rows: 200000 of them` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_many` `a, b` )
        : ~ i k 1
        ~ <= k 200000 { ( pg_put_i c k ) ( pg_put_s c `some text` ) \ ( pg_row_end c ) = k + k 1 }
        ^ ( pg_copy_end c )
    } ) 200000 ) )
    ( ok `rows: …each once` == ( num s `SELECT sum(a)::int8 FROM nurl_many` ) 20000100000 )
    ( ok `rows: too many values` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_many` `a, b` )
        ( pg_put_i c -1 ) ( pg_put_s c `x` ) ( pg_put_i c 3 )
        ( ok `rows: …the row is left out` ( miss ( pg_row_end c ) ) )
        ( pg_put_i c -2 ) ( pg_put_null c )
        \ ( pg_row_end c )
        ^ ( pg_copy_end c )
    } ) 1 ) )
    ( ok `rows: ended inside a row` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_many` `a, b` )
        ( pg_put_i c -3 ) ( pg_put_s c `x` )
        \ ( pg_row_end c )
        ( pg_put_i c -4 )
        ^ ( pg_copy_end c )
    } ) `PgMisuse` ) )
    ( ok `rows: …keeps none` == ( num s `SELECT count(*) FROM nurl_many WHERE a < 0` ) 1 )
    ( ok `rows: no columns` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_many` `` )
        ^ ( pg_copy_end c )
    } ) `PgMisuse` ) )
    ( ok `rows: …sound` ( sound s ) )
}

@ miss ! v PgError r → b { ^ ?? r { T _ → F F e → != 0 ( nurl_str_eq `PgBadValue` ( pg_err_name e ) ) } }

@ data_out PgSession s → v {
    : ( Vec u ) small ( vec_new [u] )
    ( ok `out: csv` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( drain t `COPY (SELECT g, 'x' FROM generate_series(1, 3) g) TO STDOUT (FORMAT csv)` small ) } ) 12 ) )
    ( ok `out: …byte for byte` ( slice_eq_str ( slice_from_vec [u] small ) `1,x\n2,x\n3,x\n` ) )
    : ( Vec u ) none ( vec_new [u] )
    ( ok `out: nothing` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( drain t `COPY (SELECT 1 WHERE false) TO STDOUT` none ) } ) 0 ) )
    ( ok `out: 200000 rows` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( drain t `COPY (SELECT g FROM generate_series(100001, 300000) g) TO STDOUT` ( vec_new [u] ) ) } ) 1400000 ) )
    ( ok `out: a row of 5 MB` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( drain t `COPY (SELECT repeat('x', 5000000)) TO STDOUT` ( vec_new [u] ) ) } ) 5000001 ) )
    ( ok `out: an error in the middle is not the end` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( drain t `COPY (SELECT 1 / (150000 - g) FROM generate_series(1, 200000) g) TO STDOUT` ( vec_new [u] ) ) } ) `22012` ) )
    ( ok `out: left early, the transaction goes on` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ? T {
            : ~ PgCopyOut o \ ( pg_copy_out t `COPY (SELECT g FROM generate_series(1, 200000) g) TO STDOUT` )
            : b _more \ ( pg_copy_next o )
        } {}
        ^ ( pg_exec t `INSERT INTO nurl_many VALUES (0, 'after')` [PgVal |] )
    } ) 1 ) )
    ( ok `out: …sound` ( sound s ) )
    ( ok `out and in: a table through this side` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ( Vec u ) all ( vec_new [u] )
        ? T {
            : ~ PgCopyOut o \ ( pg_copy_out t `COPY nurl_ty TO STDOUT (FORMAT binary)` )
            ~ \ ( pg_copy_next o ) { ( pgw_put_slice all ( pg_copy_data o ) ) }
        } {}
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_ty FROM STDIN (FORMAT binary)` )
        \ ( pg_copy_write c ( slice_from_vec [u] all ) )
        ^ ( pg_copy_end c )
    } ) 2 ) )
    ?? ( pg_transaction [PgCopyOut] s \ PgTxn t → !PgCopyOut PgError { ^ ( pg_copy_out t `COPY nurl_cp TO STDOUT` ) } ) {
        T old → {
            : ~ PgCopyOut o old
            ( ok `out: kept after its transaction, it says so` ?? ( pg_copy_next o ) { T _ → F F e → != 0 ( nurl_str_eq `PgMisuse` ( pg_err_name e ) ) } )
        }
        F e → { ( said e ) ( ok `out: kept after its transaction, it says so` F ) }
    }
    ( ok `out: …sound` ( sound s ) )
}

// The most memory this program has had, in KiB; 0 where that is not told.
@ peak → i {
    : String all ?? ( read_file `/proc/self/status` ) { T x → x F _ → ^ 0 }
    : ( Slice u ) b ( string_bytes all )
    : i at ( nurl_str_find ( string_data all ) `VmHWM:` )
    ? < at 0 { ^ 0 } {}
    : ~ i k + at 6
    : ~ i n 0
    ~ & < k ( slice_len [u] b ) != ( slice_byte b k ) 10 {
        : i ch ( slice_byte b k )
        ? & >= ch 48 <= ch 57 { = n + * n 10 - ch 48 } {}
        = k + k 1
    }
    ^ n
}

// The session once more: what a closure of its own transaction can have.
@ twin PgSession s → PgSession { ^ @ PgSession { ( PgConn_share . s conn ) @ ?( Pooled PgConn PgError ) { F } } }

// While a copy is open, the session it is on refuses everything else at once.
// (It waited for the copy's end, for ever on the copy's own fiber.)
@ beside PgSession s → v {
    : PgSession same ( twin s )
    ( ok `beside a copy out: a query is refused` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyOut o \ ( pg_copy_out t `COPY (SELECT g FROM generate_series(1, 100000) g) TO STDOUT` )
        : b _more \ ( pg_copy_next o )
        ( ok `beside a copy out: …on the session` ( failed ( pg_exec same `SELECT 1` [PgVal |] ) `PgMisuse` ) )
        : ( Vec ( Vec PgVal ) ) sets ( vec_new [( Vec PgVal )] )
        ( vec_push [( Vec PgVal )] sets ( vec_new [PgVal] ) )
        ( ok `beside a copy out: …many of them` ?? ( pg_query_many same `SELECT 1` sets ) { T _ → F F e → != 0 ( nurl_str_eq `PgMisuse` ( pg_err_name e ) ) } )
        : ~ i n 0
        ~ \ ( pg_copy_next o ) { = n + n 1 }
        ^ @ !i PgError { T ? > n 0 1 0 }
    } ) 1 ) )
    : PgSession again ( twin s )
    ( ok `beside a copy in: a query is refused, the copy goes on` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_many` `a, b` )
        ( pg_put_i c -9 ) ( pg_put_null c )
        ( ok `beside a copy in: …on the session` ( failed ( pg_exec again `SELECT 1` [PgVal |] ) `PgMisuse` ) )
        \ ( pg_row_end c )
        ^ ( pg_copy_end c )
    } ) 1 ) )
    ( ok `beside: …sound` ( sound s ) )
}

// Copies begin on a connection while another thread prepares statements on it.
// A statement whose run a copy kept out is still closed: the server holds none
// that the cache does not know of.
@ overlap PgSession s → v {
    : PgConn other ( PgConn_share . s conn )
    : Atomic over ( atomic_new 0 )
    : Atomic told ( Atomic_share over )
    : Thread th ?? ( thread_spawn \ → v {
        : ~ i k 0
        ~ == ( atomic_load told ) 0 {
            : String sql ( string_from `SELECT ` )
            ( string_push_int sql k )
            ?? ( pg_query other ( string_data sql ) [PgVal |] ) { T _ → {} F _ → {} }
            = k + k 1
        }
    } ) { T x → x F _ → { ( ok `overlap: a thread` F ) ^ } }
    : ~ i copies 0
    // (One that finds a statement on its way is refused, so there are more tries
    // than copies. The thread goes on until they are through.)
    : ~ i tries 0
    ~ & < copies 300 < tries 100000 {
        = tries + tries 1
        ?? ( pg_transaction [i] s \ PgTxn t → !i PgError {
            : i _one \ ( pg_exec t `SELECT 1` [PgVal |] )
            : ~ PgCopyOut o \ ( pg_copy_out t `COPY (SELECT 1) TO STDOUT` )
            ~ \ ( pg_copy_next o ) {}
            ^ @ !i PgError { T 1 }
        } ) { T n → { = copies + copies n } F _ → {} }
    }
    ( atomic_store over 1 )
    ( thread_join th )
    ( ok `overlap: copies ran meanwhile` == copies 300 )
    ( pg_conn_set_stmt_cache . s conn 0 )
    ( ok `overlap: a query` == ( num s `SELECT 1` ) 1 )
    : i left ( num s `SELECT count(*) FROM pg_prepared_statements` )
    ( ok `overlap: no statement stays on the server` <= left 1 )
    ? > left 1 { ( nurl_print `  left: ` ) ( nurl_print ( nurl_str_int left ) ) ( nurl_print `\n` ) } {}
    ( pg_conn_set_stmt_cache . s conn 64 )
    ( ok `overlap: …sound` ( sound s ) )
}

// 300 MB that nobody reads: let go as they come.
@ waste PgSession s → v {
    : i before ( peak )
    ( ok `out: a large one left early` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ? T {
            : ~ PgCopyOut o \ ( pg_copy_out t `COPY (SELECT repeat('x', 1000) FROM generate_series(1, 300000)) TO STDOUT` )
            : b _more \ ( pg_copy_next o )
        } {}
        ^ @ !i PgError { T 1 }
    } ) 1 ) )
    : i grown - ( peak ) before
    ( ok `out: …takes no memory for it` < grown 30000 )
    ? >= grown 30000 { ( nurl_print `  grew by KiB: ` ) ( nurl_print ( nurl_str_int grown ) ) ( nurl_print `\n` ) } {}
}

@ slice_eq_str ( Slice u ) a s b → b {
    : ( Slice u ) w ( slice_of_str b )
    ? != ( slice_len [u] a ) ( slice_len [u] w ) { ^ F } {}
    : ~ i k 0
    ~ < k ( slice_len [u] w ) { ? != ( slice_byte a k ) ( slice_byte w k ) { ^ F } {} = k + k 1 }
    ^ T
}

@ end_backend PgConfig cfg i pid → i {
    ?? ( pg_session cfg ) {
        T s → { ^ ?? ( pg_exec s `SELECT pg_terminate_backend($1)` [PgVal | ( pg_i pid )] ) { T n → n F _ → 0 } }
        F _ → { ^ 0 }
    }
}

@ lost PgConfig cfg → v {
    : PgConfig other ( pg_config_clone cfg )
    ?? ( pg_session cfg ) {
        T v → {
            : i pid ( num v `SELECT pg_backend_pid()` )
            : !i PgError r ( pg_transaction [i] v \ PgTxn t → !i PgError {
                : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cp (a, b) FROM STDIN` )
                ( ok `lost: the server's process ended` == 1 ( end_backend other pid ) )
                : ~ i k 0
                ~ < k 100000000 { \ ( pg_copy_write c ( text `5\tfive, and some more of it to fill the line up\n` ) ) = k + k 1 }
                ^ ( pg_copy_end c )
            } )
            ( ok `lost: a copy in ends with an error` ?? r { T _ → F F e → { ( said e ) T } } )
            ( ok `lost: …and the connection says so` ! ( pg_conn_ok . v conn ) )
        }
        F e → { ( said e ) ( ok `lost: a second session` F ) }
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
    ( with cfg # PgSslMode PgSslDisable )
    ( with cfg # PgSslMode PgSslRequire )
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `copy: all passed\n` )
    ^ 0
}

@ with PgConfig base PgSslMode mode → v {
    : ~ PgConfig cfg ( pg_config_clone base )
    = . cfg sslmode mode
    ?? ( pg_session cfg ) {
        T s → {
            : String made ( string_from `DROP TABLE IF EXISTS nurl_cp, nurl_cp_no, nurl_cp_loud, nurl_ty, nurl_tx2, nurl_many; CREATE TABLE nurl_cp (a int4, b text); CREATE TABLE nurl_many (a int8, b varchar); CREATE TABLE nurl_cp_no (a int4); CREATE TABLE nurl_cp_loud (a int4); CREATE TABLE nurl_ty (b bool, i2 int2, i4 int4, i8 int8, f4 float4, f8 float8, t text, v varchar(9), bp char(4), js json, jb jsonb, u uuid, by bytea, d date, ts timestamp, tz timestamptz); CREATE TABLE nurl_tx2 (n numeric, iv interval, t text, by bytea, i int4, b bool, ts timestamp);` )
            ( string_push_str made `CREATE OR REPLACE FUNCTION nurl_no() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''no''; END'; CREATE TRIGGER no BEFORE INSERT ON nurl_cp_no FOR EACH STATEMENT EXECUTE FUNCTION nurl_no(); CREATE OR REPLACE FUNCTION nurl_loud() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE NOTICE ''%'', repeat(''loud '', 100); RETURN NEW; END'; CREATE TRIGGER loud BEFORE INSERT ON nurl_cp_loud FOR EACH ROW EXECUTE FUNCTION nurl_loud();` )
            ( ok `tables` ?? ( pg_script s ( string_data made ) ) { T _ → T F e → { ( said e ) F } } )
            ( data_in s )
            ( endings s )
            ( refusals s )
            ( rows s )
            ( data_out s )
            ( beside s )
            ( overlap s )
            ( waste s )
            ( lost cfg )
            ( ok `clean up` ?? ( pg_script s `DROP TABLE nurl_cp, nurl_cp_no, nurl_cp_loud, nurl_ty, nurl_tx2, nurl_many; DROP FUNCTION nurl_no(), nurl_loud()` ) { T _ → T F e → { ( said e ) F } } )
        }
        F e → { ( said e ) ( ok `a session` F ) }
    }
}
