// packages/psql/src/stream.nu — a result read row by row, however long it is.
//
//   : ~ PgRows rs \ ( pg_stream t `SELECT id, name FROM big` [ PgVal | ] )
//   ~ \ ( pg_next rs ) {
//       : PgRow row ( pg_current rs )
//       … ( pg_get_i row 0 ) …
//   }
//
// The rows come from the server in batches, and the next batch is asked for
// when the last one has been read: a slow reader holds the server back, and
// the memory in use is a batch, whatever the length of the result: 64 rows at
// first, then as many as make some 256 KiB when they are as wide as the last
// ones. (The protocol limits rows, not bytes: 64 rows of 1 MB are 64 MB.) A row is a
// view that the next pg_next ends; the compiler refuses to use it after that.
//
// It reads in a transaction, as a cursor does. Other statements may run on the
// transaction between two rows. Dropping the PgRows, read to the end or not,
// closes it on the server.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `err.nu`
$ `pgwire.nu`
$ `conn.nu`
$ `row.nu`
$ `session.nu`
$ `word.nu`

// About how many bytes a batch holds, and the most rows. Only the first batch
// is of a fixed number of rows: how wide they are is not known before it.
: i PG_STREAM_BYTES 262144
: i PG_STREAM_ROWS 10000
: i PG_STREAM_FIRST 64

: PgRows {
    PgTxn txn
    String portal
    PgResult page
    i at  // the current row of `page`, -1 before the first
    i want  // how many rows `page` was to hold
    b more  // the server has not said that it was the last
    b open  // the portal is on the server, read to its end or not
}

% NotSend PgRows {}

% Drop PgRows {
    @ drop PgRows r → v {
        // A transaction that has ended has closed it.
        ? & . r open > ( atomic_load . . r txn now ) 0 { ( _pg_close_portal . . r txn conn ( string_data . r portal ) ) } {}
    }
}

@ pg_stream PgTxn t s sql sink [PgVal values → !PgRows PgError { ^ ( __pg_stream t sql @ PgArgs { PgArgList values } ) }

// The same with the values in a Vec.
@ pg_stream_vec PgTxn t s sql sink ( Vec PgVal ) values → !PgRows PgError { ^ ( __pg_stream t sql @ PgArgs { PgArgVec values } ) }

@ __pg_stream PgTxn t s sql PgArgs args → !PgRows PgError {
    : i effect ( _pg_effect sql )
    : s wrong ( _pg_txn_wrong t effect )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !PgRows PgError { F ( _pg_txn_misuse t wrong ) } } {}
    ? != effect 0 { ( _pg_mark . t conn ) } {}
    : String portal ( string_from `nurl_p` )
    ( string_push_int portal ( _pg_txn_id t ) )
    ?? ( _pg_open . t conn ( string_data portal ) PG_STREAM_FIRST sql args ) {
        T page → {
            : b more & == . page tag_len 0 == . page nrows PG_STREAM_FIRST
            : PgTxn own @ PgTxn { ( PgConn_share . t conn ) . t id ( Atomic_share . t now ) ( Atomic_share . t last ) ( Atomic_share . t failed ) }
            ^ @ !PgRows PgError { T @ PgRows { own portal page -1 PG_STREAM_FIRST more T } }
        }
        F e → { ^ @ !PgRows PgError { F ( _pg_txn_error t ( pg_error_undone e ) ) } }
    }
}

// On to the next row: F when there is none. An error is not the end of the
// rows: what was read is not all there is.
@ pg_next inout PgRows r → !b PgError {
    ? < . r at . . r page nrows { = . r at + . r at 1 } {}
    ? >= . r at . . r page nrows {
        ? ! . r more { ^ @ !b PgError { T F } } {}
        : s wrong ( _pg_txn_wrong . r txn 0 )
        ? > ( nurl_str_len wrong ) 0 { ^ @ !b PgError { F ( _pg_txn_misuse . r txn wrong ) } } {}
        : i width + 1 / ( vec_len [u] . . r page data ) . . r page nrows
        : i fit / PG_STREAM_BYTES width
        // Not more than four times the last batch: a few narrow rows say
        // little of the ones after them.
        : i most ? < * . r want 4 PG_STREAM_ROWS * . r want 4 PG_STREAM_ROWS
        = . r want ? < fit 1 1 ? > fit most most fit
        ?? ( _pg_fetch . . r txn conn ( string_data . r portal ) . r want . . r page cols ) {
            T page → {
                = . r more & == . page tag_len 0 == . page nrows . r want
                = . r page page
                = . r at 0
            }
            F e → {
                // (With an error the transaction has failed, and it is gone.)
                = . r more F
                = . r open F
                ^ @ !b PgError { F ( _pg_txn_error . r txn ( pg_error_undone e ) ) }
            }
        }
        ^ @ !b PgError { T > . . r page nrows 0 }
    } {}
    ^ @ !b PgError { T T }
}

// The row pg_next went to. Before the first and after the last it has no
// columns, and reading one is an error.
@ pg_current PgRows r → PgRow {
    ? | < . r at 0 >= . r at . . r page nrows { ^ @ PgRow { ( slice_empty [u] ) ( slice_empty [i] ) ( slice_empty [PgCol] ) } } {}
    ^ ( pg_row . r page . r at )
}

// The columns of the rows, for their names and types: pg_result_col and its
// kin on it.
@ pg_stream_shape PgRows r → PgResult { ^ . r page }
