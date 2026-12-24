// packages/psql/src/copy.nu — COPY, in a transaction.
//
//   : ~ PgCopyIn c \ ( pg_copy_rows t `public.big` `id, name` )
//   ~ … { ( pg_put_i c id ) ( pg_put_s c name ) \ ( pg_row_end c ) }
//   : i n \ ( pg_copy_end c )                     how many rows it took
//
//   : ~ PgCopyIn c \ ( pg_copy_in t `COPY big FROM STDIN (FORMAT csv)` )
//   \ ( pg_copy_write c data )                    data in that format, cut anywhere
//   : i n \ ( pg_copy_end c )
//
//   : ~ PgCopyOut o \ ( pg_copy_out t `COPY big TO STDOUT (FORMAT csv)` )
//   ~ \ ( pg_copy_next o ) { … ( pg_copy_data o ) … }
//
// Nothing is kept of a copy in without its pg_copy_end: one that is dropped
// before fails, and the transaction with it (pg_savepoint around it keeps the
// rest). While a copy is open the transaction runs nothing else. A slow reader
// or a slow server holds the other side back, so either way the memory in use
// does not grow with the data.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `err.nu`
$ `pgwire.nu`
$ `conn.nu`
$ `copyio.nu`
$ `session.nu`
$ `word.nu`

// How much is gathered before it is sent.
: i PG_COPY_CHUNK 65536

: PgCopyIn {
    PgTxn txn
    ( Vec u ) buf  // one CopyData message, its length not filled in yet
    ( Vec i ) oids  // the columns' types, for rows; empty for data
    ( Vec String ) names
    i col  // the column the next value of the row goes to
    i start  // where the row begins in `buf`
    i bad  // the first column whose value did not fit, -1 none
    b binary
    b open
}

: PgCopyOut {
    PgTxn txn
    ( Vec u ) chunk
    b open
}

% NotSend PgCopyIn {}

% NotSend PgCopyOut {}

% Drop PgCopyIn {
    @ drop PgCopyIn c → v { ? . c open { ( _pg_copy_settle . . c txn conn . . c txn now . . c txn id ) } {} }
}

% Drop PgCopyOut {
    @ drop PgCopyOut c → v { ? . c open { ( _pg_copy_settle . . c txn conn . . c txn now . . c txn id ) } {} }
}

@ __copy_twin PgTxn t → PgTxn {
    ^ @ PgTxn { ( PgConn_share . t conn ) . t id ( Atomic_share . t now ) ( Atomic_share . t last ) ( Atomic_share . t failed ) }
}

// Open the COPY `sql` in `t`; the scope is marked as its own.
@ __copy_open PgTxn t s sql i way → !v PgError {
    : s wrong ( _pg_txn_wrong t 0 )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !v PgError { F ( _pg_txn_misuse t wrong ) } } {}
    ? != ( _pg_effect sql ) 3 { ^ @ !v PgError { F ( _pg_txn_misuse t `not a COPY statement` ) } } {}
    ?? ( _pg_copy_begin . t conn sql way ) {
        T _ → { ( atomic_store . t now - 0 . t id ) ^ @ !v PgError { T 0 } }
        F e → { ^ @ !v PgError { F e } }
    }
}

@ __copy_new PgTxn t sink ( Vec i ) oids sink ( Vec String ) names b binary → PgCopyIn {
    : ( Vec u ) buf ( vec_with_cap [u] + PG_COPY_CHUNK 4096 )
    : i _at ( pgw_begin buf 100 )
    ^ @ PgCopyIn { ( __copy_twin t ) buf oids names 0 0 -1 binary T }
}

// Data of the caller's own making: `sql` is a COPY … FROM STDIN, and what
// pg_copy_write brings is in the format it names.
@ pg_copy_in PgTxn t s sql → !PgCopyIn PgError {
    ?? ( __copy_open t sql 1 ) { T _ → {} F e → { ^ @ !PgCopyIn PgError { F ( _pg_txn_error t ( pg_error_undone e ) ) } } }
    ^ @ !PgCopyIn PgError { T ( __copy_new t ( vec_new [i] ) ( vec_new [String] ) F ) }
}

// Rows of typed values into the columns `columns` of `table`. Both are SQL, as
// they would stand in a statement, quoted where they need it, and never a
// user's input.
@ pg_copy_rows PgTxn t s table s columns → !PgCopyIn PgError {
    : s wrong ( _pg_txn_wrong t 0 )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !PgCopyIn PgError { F ( _pg_txn_misuse t wrong ) } } {}
    : String ask ( string_from `SELECT ` )
    ( string_push_str ask columns )
    ( string_push_str ask ` FROM ` )
    ( string_push_str ask table )
    ? ! ( _pg_begin . t conn 0 ) { ^ @ !PgCopyIn PgError { F ( _pg_txn_error t ( _pg_not_begun ) ) } } {}
    : PgCollect shape ?? ( _pg_describe . t conn `` ( string_data ask ) ) {
        T x → x
        F e → { ^ @ !PgCopyIn PgError { F ( _pg_txn_error t ( pg_error_undone e ) ) } }
    }
    : ( Vec i ) oids ( vec_new [i] )
    : ( Vec String ) names ( vec_new [String] )
    : ~ b binary T
    : ( Vec PgCol ) cols ( _pg_cols . shape res )
    : ~ i k 0
    ~ < k ( vec_len [PgCol] cols ) {
        : PgCol col ( vec_at [PgCol] cols k )
        ( vec_push [i] oids . col oid )
        ( vec_push [String] names ( string_clone . col name ) )
        ? ! ( __copy_known . col oid ) { = binary F } {}
        = k + k 1
    }
    ? == ( vec_len [i] oids ) 0 { ^ @ !PgCopyIn PgError { F ( _pg_txn_misuse t `name the columns of the rows` ) } } {}
    : String sql ( string_from `COPY ` )
    ( string_push_str sql table )
    ( string_push_str sql ` (` )
    ( string_push_str sql columns )
    ( string_push_str sql ? binary `) FROM STDIN (FORMAT binary)` `) FROM STDIN` )
    ?? ( __copy_open t ( string_data sql ) 1 ) { T _ → {} F e → { ^ @ !PgCopyIn PgError { F ( _pg_txn_error t ( pg_error_undone e ) ) } } }
    : PgCopyIn c ( __copy_new t oids names binary )
    ? binary {
        // PGCOPY\n\377\r\n\0, no flags, no extension
        ( pgw_put_raw . c buf `PGCOPY` )
        ( pgw_put32 . c buf 184487178 )
        ( vec_push [u] . c buf # u 0 )
        ( pgw_put32 . c buf 0 )
        ( pgw_put32 . c buf 0 )
    } {}
    ^ @ !PgCopyIn PgError { T c }
}

// Why this copy cannot go on, or an empty text.
@ __copy_shut PgTxn t b open → s {
    ^ ? & open == ( atomic_load . t now ) - 0 . t id `` `this COPY has ended`
}

// Send what was gathered, when it is `least` or more.
@ __copy_flush inout PgCopyIn c i least → !v PgError {
    ? < - ( vec_len [u] . c buf ) 5 least { ^ @ !v PgError { T 0 } } {}
    ( pgw_end . c buf 1 )
    : !v PgError r ( _pg_copy_send . . c txn conn . c buf )
    ( vec_clear [u] . c buf )
    ? > ( vec_cap [u] . c buf ) * 4 PG_COPY_CHUNK { = . c buf ( vec_with_cap [u] + PG_COPY_CHUNK 4096 ) } {}
    : i _at ( pgw_begin . c buf 100 )
    ?? r {
        T _ → { ^ @ !v PgError { T 0 } }
        F e → {
            ( __copy_close c )
            ^ @ !v PgError { F ( _pg_txn_error . c txn ( pg_error_undone e ) ) }
        }
    }
}

@ __copy_close inout PgCopyIn c → v {
    = . c open F
    ( atomic_store . . c txn now . . c txn id )
}

@ pg_copy_write inout PgCopyIn c ( Slice u ) data → !v PgError {
    : s wrong ? > ( vec_len [i] . c oids ) 0 `this COPY takes rows: use pg_put_i and its kin, and pg_row_end` ( __copy_shut . c txn . c open )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !v PgError { F ( _pg_txn_misuse . c txn wrong ) } } {}
    : i n ( slice_len [u] data )
    : ~ i at 0
    ~ < at n {
        : i room - PG_COPY_CHUNK - ( vec_len [u] . c buf ) 5
        : i k ? < - n at room - n at room
        ?? ( slice_sub [u] data at + at k ) { T part → { ( pgw_put_slice . c buf part ) } F → {} }
        = at + at k
        \ ( __copy_flush c PG_COPY_CHUNK )
    }
    ^ @ !v PgError { T 0 }
}

// The values of a row, one call for each column in their order, and then
// pg_row_end. They mirror row.nu's pg_get_i and its kin. A value has to be of
// its column's type; one that is not is told by pg_row_end.
@ pg_put_i inout PgCopyIn c i x → v {
    : i oid ( __put_col c )
    ? & . c binary == oid PG_INT8 {
        ( pgw_put32 . c buf 8 )
        ( pgw_put64 . c buf x )
        ^
    } {}
    ? & & . c binary == oid PG_INT4 & >= x -2147483648 <= x 2147483647 {
        ( pgw_put32 . c buf 4 )
        ( pgw_put32 . c buf x )
        ^
    } {}
    ( __put_val c @ PgVal { PgInt x } oid )
}

@ pg_put_f inout PgCopyIn c f x → v {
    : i oid ( __put_col c )
    ? & . c binary == oid PG_FLOAT8 {
        ( pgw_put32 . c buf 8 )
        ( pgw_put64 . c buf ( f64_to_bits x ) )
        ^
    } {}
    ( __put_val c @ PgVal { PgFloat x } oid )
}

@ pg_put_b inout PgCopyIn c b x → v { ( __put_val c @ PgVal { PgBool x } ( __put_col c ) ) }

@ pg_put_s inout PgCopyIn c s x → v { ( pg_put_view c ( slice_of_str x ) ) }

// A text, or what a type not known here is written as (`12.50`, `1 day`): a
// String's by string_bytes, a cell's of another result as pg_get_view gives it.
@ pg_put_view inout PgCopyIn c ( Slice u ) x → v {
    : i oid ( __put_col c )
    ? & . c binary ( __copy_texty oid ) {
        ( pgw_put32 . c buf ( slice_len [u] x ) )
        ( pgw_put_slice . c buf x )
        ^
    } {}
    : String t ( string_with_cap ( slice_len [u] x ) )
    ( string_push_window t x 0 ( slice_len [u] x ) )
    ( __put_val c @ PgVal { PgText t } oid )
}

// A bytea, or the 16 bytes of a uuid.
@ pg_put_bytes inout PgCopyIn c ( Slice u ) x → v { ( __put_val c @ PgVal { PgBytes ( slice_to_vec [u] x ) } ( __put_col c ) ) }

// Microseconds since 1970-01-01 00:00:00 UTC.
@ pg_put_ts inout PgCopyIn c i us → v {
    : i oid ( __put_col c )
    // (An instant the binary form cannot hold would arrive as `-infinity`.)
    ? & & . c binary > us PGW_TIME_WRAPS | == oid PG_TIMESTAMPTZ == oid PG_TIMESTAMP {
        ( pgw_put32 . c buf 8 )
        ( pgw_put64 . c buf - us PG_EPOCH_US )
        ^
    } {}
    ( __put_val c @ PgVal { PgTimestamp us } oid )
}

// Days since 1970-01-01.
@ pg_put_date inout PgCopyIn c i days → v { ( __put_val c @ PgVal { PgDate days } ( __put_col c ) ) }

@ pg_put_null inout PgCopyIn c → v { ( __put_val c @ PgVal { PgNull } ( __put_col c ) ) }

// Any other value: a numeric by pg_dec, an interval, an array.
@ pg_put inout PgCopyIn c PgVal x → v { ( __put_val c x ( __put_col c ) ) }

// The type of the column the next value goes to, 0 past the last one; the
// column is taken with it.
@ __put_col inout PgCopyIn c → i {
    : i k . c col
    = . c col + k 1
    : i n ( vec_len [i] . c oids )
    ? == k 0 {
        = . c start ( vec_len [u] . c buf )
        ? . c binary { ( pgw_put16 . c buf n ) } {}
    } {}
    ? >= k n { ^ 0 } {}
    ^ ( vec_at [i] . c oids k )
}

@ __put_val inout PgCopyIn c PgVal x i oid → v {
    : i k - . c col 1
    ? | >= k ( vec_len [i] . c oids ) >= . c bad 0 { ^ } {}
    : b fits ? . c binary ( __copy_put . c buf x oid ) ( __copy_put_text . c buf x oid ? == k 0 0 9 )
    ? ! fits { = . c bad k } {}
}

// The row is whole. One with a value of another type, or with too few or too
// many of them, is an error; it is left out then, and the copy goes on.
@ pg_row_end inout PgCopyIn c → !v PgError {
    : i n ( vec_len [i] . c oids )
    : i got . c col
    : i bad . c bad
    = . c col 0
    = . c bad -1
    : s wrong ? == n 0 `this COPY takes data: use pg_copy_write` ( __copy_shut . c txn . c open )
    ? | | > ( nurl_str_len wrong ) 0 >= bad 0 != got n {
        ? > got 0 { : b _cut ( vec_truncate [u] . c buf . c start ) } {}
        ? > ( nurl_str_len wrong ) 0 { ^ @ !v PgError { F ( _pg_txn_misuse . c txn wrong ) } } {}
        ? >= bad 0 { ^ @ !v PgError { F ( __copy_unfit ( vec_at [String] . c names bad ) ( vec_at [i] . c oids bad ) ) } } {}
        ^ @ !v PgError { F ( __copy_width got n ) }
    } {}
    ? ! . c binary { ( vec_push [u] . c buf # u 10 ) } {}
    ^ ( __copy_flush c PG_COPY_CHUNK )
}

// All of it is sent: the rows are in the table when this answers, and there
// for others when the transaction commits. How many they were.
@ pg_copy_end inout PgCopyIn c → !i PgError {
    : s wrong ( __copy_shut . c txn . c open )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !i PgError { F ( _pg_txn_misuse . c txn wrong ) } } {}
    // Values without their pg_row_end: whether they were to be a row is not
    // for this to guess, so nothing of the copy is kept.
    ? > . c col 0 {
        ( _pg_copy_settle . . c txn conn . . c txn now . . c txn id )
        = . c open F
        ^ @ !i PgError { F ( _pg_txn_misuse . c txn `the last row has no pg_row_end` ) }
    } {}
    ? . c binary { ( pgw_put16 . c buf 65535 ) } {}
    ( pgw_end . c buf 1 )
    : !i PgError r ( _pg_copy_finish . . c txn conn . c buf )
    ( __copy_close c )
    ?? r { T n → { ^ @ !i PgError { T n } } F e → { ^ @ !i PgError { F ( _pg_txn_error . c txn ( pg_error_undone e ) ) } } }
}

// ── out ───────────────────────────────────────────────────────────

// `sql` is a COPY … TO STDOUT.
@ pg_copy_out PgTxn t s sql → !PgCopyOut PgError {
    ?? ( __copy_open t sql 2 ) { T _ → {} F e → { ^ @ !PgCopyOut PgError { F ( _pg_txn_error t ( pg_error_undone e ) ) } } }
    : PgTxn own @ PgTxn { ( PgConn_share . t conn ) . t id ( Atomic_share . t now ) ( Atomic_share . t last ) ( Atomic_share . t failed ) }
    ^ @ !PgCopyOut PgError { T @ PgCopyOut { own ( vec_new [u] ) T } }
}

// On to the next piece of the data: F when all of it has been read. An error
// is not the end of the data: what was read is not all there is.
@ pg_copy_next inout PgCopyOut c → !b PgError {
    ( vec_clear [u] . c chunk )
    ? ! . c open { ^ @ !b PgError { T F } } {}
    : s wrong ( __copy_shut . c txn T )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !b PgError { F ( _pg_txn_misuse . c txn wrong ) } } {}
    ?? ( _pg_copy_receive . . c txn conn . c chunk ) {
        T more → {
            ? more { ^ @ !b PgError { T T } } {}
            = . c open F
            ( atomic_store . . c txn now . . c txn id )
            ^ @ !b PgError { T F }
        }
        F e → {
            = . c open F
            ( atomic_store . . c txn now . . c txn id )
            ( vec_clear [u] . c chunk )
            ^ @ !b PgError { F ( _pg_txn_error . c txn ( pg_error_undone e ) ) }
        }
    }
}

// The piece pg_copy_next went to, a view until the next one. Where it ends has
// nothing to do with where a row does.
@ pg_copy_data PgCopyOut c → ( Slice u ) { ^ ( slice_from_vec [u] . c chunk ) }

// ── a value in its column's type ──────────────────────────────────

// char(n), name, json, xml and a type not settled: text to the server, in
// binary too.
@ __copy_texty i oid → b {
    ^ | | == oid PG_TEXT == oid PG_VARCHAR | | == oid 1042 == oid 19 | | == oid 114 == oid 142 == oid 705
}

// The types whose binary form is written here. A table with another one takes
// its rows as text.
@ __copy_known i oid → b {
    ? | ( __copy_texty oid ) | == oid PG_JSONB == oid PG_UUID { ^ T } {}
    ? | | == oid PG_INT8 == oid PG_INT4 | == oid PG_INT2 == oid PG_OID { ^ T } {}
    ? | | == oid PG_BOOL == oid PG_BYTEA | == oid PG_FLOAT8 == oid PG_FLOAT4 { ^ T } {}
    ^ | == oid PG_DATE | == oid PG_TIMESTAMP == oid PG_TIMESTAMPTZ
}

// The value in binary, its length before it; F, and nothing written, when it
// is not of the type.
@ __copy_put ( Vec u ) out PgVal x i oid → b {
    ? == ( pgw_param_fmt x oid ) 1 { ( pgw_put_param out x oid ) ^ T } {}
    ?? x {
        PgNull → { ( pgw_put32 out -1 ) ^ T }
        PgText t → {
            ? ( __copy_texty oid ) { ( pgw_put_param out x oid ) ^ T } {}
            ? == oid PG_JSONB {
                ( pgw_put32 out + ( string_len t ) 1 )
                ( vec_push [u] out # u 1 )
                ( pgw_put_slice out ( string_bytes t ) )
                ^ T
            } {}
            ? == oid PG_UUID {
                ?? ( pgw_parse_hex ( string_bytes t ) T ) {
                    T id → { ( pgw_put32 out 16 ) ( bytes_extend_bytes out id ) ^ T }
                    F → { ^ F }
                }
            } {}
            ^ F
        }
        _ → { ^ F }
    }
}

// The value as COPY's text, after `gap` when that is not 0.
@ __copy_put_text ( Vec u ) out PgVal x i oid i gap → b {
    : b null ?? x { PgNull → T _ → F }
    : b bytes ?? x { PgBytes _ → T _ → F }
    : ( Vec u ) form ( vec_new [u] )
    // Held to the types that are known as closely as in binary.
    ? | ( __copy_known oid ) bytes { ? ! ( __copy_put form x oid ) { ^ F } {} } {}
    ? != gap 0 { ( vec_push [u] out # u gap ) } {}
    ? null { ( pgw_put_raw out `\\N` ) ^ T } {}
    ? bytes {
        ? == oid PG_BYTEA { ( pgw_put_raw out `\\\\x` ) } {}
        ( bytes_drop_front form 4 )
        : String hex ( bytes_to_hex form )
        ( pgw_put_slice out ( string_bytes hex ) )
        ^ T
    } {}
    ( vec_clear [u] form )
    ( pgw_put_as_text form x oid )
    : ( Slice u ) b ( slice_from_vec [u] form )
    : i n ( slice_len [u] b )
    : ~ i k 4
    ~ < k n {
        : i ch ( slice_byte b k )
        ? | | == ch 92 == ch 9 | == ch 10 == ch 13 {
            ( vec_push [u] out # u 92 )
            ( vec_push [u] out # u ? == ch 9 116 ? == ch 10 110 ? == ch 13 114 92 )
        } { ( vec_push [u] out # u ch ) }
        = k + k 1
    }
    ^ T
}

@ __copy_unfit String name i oid → PgError {
    : String m ( string_from `the value for column "` )
    ( string_push_str m ( string_data name ) )
    ( string_push_str m `" is not one its type (oid ` )
    ( string_push_int m oid )
    ( string_push_str m `) takes` )
    ^ ( pg_error_text # PgErrKind PgBadValue ( string_data m ) )
}

@ __copy_width i got i want → PgError {
    : String m ( string_from `a row of ` )
    ( string_push_int m got )
    ( string_push_str m ` values for ` )
    ( string_push_int m want )
    ( string_push_str m ` columns` )
    ^ ( pg_error_text # PgErrKind PgBadValue ( string_data m ) )
}
