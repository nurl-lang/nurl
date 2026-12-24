// packages/psql/src/row.nu — reading a row.
//
//   : PgRow row ( pg_row r k )                 row k of a result, from 0
//   ?? ( pg_first r ) { T row → … F → … }      the first one, if there is any
//
//   ?? \ ( pg_get_i row 0 ) { T id → … F → … }
//
// Every pg_get_* answers three things apart: a value, F for NULL, and an
// error (PgBadValue) for a column that is not there or a cell that is not
// what was asked for. A value that would come out wrong is an error too: a
// number that does not fit, a date beyond what an integer of microseconds
// holds, `infinity`. pg_get_s reads any cell as text.
//
// A PgRow is a view of the result: it costs no copy, and the result has to
// outlive it (the compiler sees to that).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `err.nu`
$ `pgwire.nu`

: PgRow {
    ( Slice u ) data
    ( Slice i ) spans  // offset and length of each cell; length -1 for NULL
    ( Slice PgCol ) cols
    b same  // the cells are all of the first column's type (an array's elements)
}

@ pg_row PgResult r i k → PgRow {
    ^ @ PgRow {
        ( slice_from_vec [u] . r data )
        ( slice_window [i] ( slice_from_vec [i] . r spans ) * 2 * k . r ncols * 2 . r ncols )
        ( slice_from_vec [PgCol] ( _pg_cols r ) )
        F
    }
}

@ pg_first PgResult r → ?PgRow {
    ? == . r nrows 0 { ^ @ ?PgRow { F } } {}
    ^ @ ?PgRow { T ( pg_row r 0 ) }
}

// ── errors ────────────────────────────────────────────────────────
@ __pg_no_col PgRow w i col → PgError {
    : String m ( string_from `there is no column ` )
    ( string_push_int m col )
    ( string_push_str m `: the row has ` )
    ( string_push_int m / ( slice_len [i] . w spans ) 2 )
    ( string_push_str m `, counted from 0` )
    ^ ( pg_error_text # PgErrKind PgBadValue ( string_data m ) )
}

// The column's name and type, and never its value: an error ends in a log.
// (Or there is no such column: a reader has one way out for both, which keeps it
// small enough to become a part of its caller.)
@ _pg_not PgRow w i col s what → PgError {
    ? ! ( __pg_has w col ) { ^ ( __pg_no_col w col ) } {}
    : PgCol c ( __pg_col w col )
    : String m ( string_from `column ` )
    ( string_push_int m col )
    ( string_push_str m ` ("` )
    ( string_append m . c name )
    ( string_push_str m `", type ` )
    ( string_push_int m . c oid )
    ( string_push_str m `) does not hold ` )
    ( string_push_str m what )
    ^ ( pg_error_text # PgErrKind PgBadValue ( string_data m ) )
}

@ __pg_has PgRow w i col → b { ^ & >= col 0 < col >> ( slice_len [i] . w spans ) 1 }

@ __pg_col PgRow w i col → PgCol { ^ ( slice_at [PgCol] . w cols ? . w same 0 col ) }

// For types.nu, of a cell that is there and not NULL.
@ _pg_cell PgRow w i col → ( Slice u ) { ^ ( slice_window [u] . w data ( __pg_off w col ) ( __pg_len w col ) ) }

@ _pg_cell_fmt PgRow w i col → i { ^ . ( __pg_col w col ) fmt }

@ _pg_cell_oid PgRow w i col → i { ^ . ( __pg_col w col ) oid }

@ __pg_off PgRow w i col → i { ^ ( slice_at [i] . w spans * 2 col ) }

@ __pg_len PgRow w i col → i { ^ ( slice_at [i] . w spans + 1 * 2 col ) }

// ── cells ─────────────────────────────────────────────────────────
@ pg_is_null PgRow w i col → !b PgError {
    ? ! ( __pg_has w col ) { ^ @ !b PgError { F ( __pg_no_col w col ) } } {}
    ^ @ !b PgError { T < ( __pg_len w col ) 0 }
}

// int2, int4, int8, oid; or a text cell (a numeric included) that is an
// integer of 64 bits.
@ pg_get_i PgRow w i col → !?i PgError {
    ? ( __pg_has w col ) {
        : i off ( __pg_off w col )
        : i n ( __pg_len w col )
        ? < n 0 { ^ @ !?i PgError { T @ ?i { F 0 } } } {}
        : PgCol c ( __pg_col w col )
        ? == . c fmt 1 {
            : i oid . c oid
            ? & == oid PG_INT4 == n 4 { ^ @ !?i PgError { T @ ?i { T ( pgw_i32 . w data off ) } } } {}
            ? & == oid PG_INT8 == n 8 { ^ @ !?i PgError { T @ ?i { T ( pgw_i64 . w data off ) } } } {}
            ? & == oid PG_INT2 == n 2 { ^ @ !?i PgError { T @ ?i { T ( pgw_i16 . w data off ) } } } {}
            ? & == oid PG_OID == n 4 { ^ @ !?i PgError { T @ ?i { T ( pgw_u32 . w data off ) } } } {}
        } {
            // (A float is none, however it came and whatever it is.)
            ? & != . c oid PG_FLOAT8 != . c oid PG_FLOAT4 {
                ?? ( pgw_parse_int ( slice_window [u] . w data off n ) ) { T x → { ^ @ !?i PgError { T @ ?i { T x } } } F → {} }
            } {}
        }
    } {}
    ^ @ !?i PgError { F ( _pg_not w col `an integer of 64 bits` ) }
}

// float4, float8; an integer or a numeric as the double nearest to it.
@ pg_get_f PgRow w i col → !?f PgError {
    ? ( __pg_has w col ) {
        : i off ( __pg_off w col )
        : i n ( __pg_len w col )
        ? < n 0 { ^ @ !?f PgError { T @ ?f { F 0.0 } } } {}
        : PgCol c ( __pg_col w col )
        ? == . c fmt 1 {
            : i oid . c oid
            ? & == oid PG_FLOAT8 == n 8 { ^ @ !?f PgError { T @ ?f { T ( bits_to_f64 ( pgw_i64 . w data off ) ) } } } {}
            ? & == oid PG_FLOAT4 == n 4 { ^ @ !?f PgError { T @ ?f { T # f ( bits_to_f32 ( pgw_u32 . w data off ) ) } } } {}
            ?? ( pg_get_i w col ) {
                T o → { ?? o { T x → { ^ @ !?f PgError { T @ ?f { T # f x } } } F → {} } }
                F _ → {}
            }
        } {
            ?? ( pgw_parse_float ( slice_window [u] . w data off n ) ) { T x → { ^ @ !?f PgError { T @ ?f { T x } } } F → {} }
        }
    } {}
    ^ @ !?f PgError { F ( _pg_not w col `a number a double can hold` ) }
}

@ pg_get_b PgRow w i col → !?b PgError {
    ? ( __pg_has w col ) {
        : i off ( __pg_off w col )
        : i n ( __pg_len w col )
        ? < n 0 { ^ @ !?b PgError { T @ ?b { F F } } } {}
        : PgCol c ( __pg_col w col )
        ? == . c fmt 1 {
            ? & == . c oid PG_BOOL == n 1 { ^ @ !?b PgError { T @ ?b { T != 0 ( slice_byte . w data off ) } } } {}
        } {
            : ( Slice u ) t ( slice_window [u] . w data off n )
            ? | ( slice_bytes_eq t ( slice_of_str `t` ) ) ( slice_bytes_eq t ( slice_of_str `true` ) ) { ^ @ !?b PgError { T @ ?b { T T } } } {}
            ? | ( slice_bytes_eq t ( slice_of_str `f` ) ) ( slice_bytes_eq t ( slice_of_str `false` ) ) { ^ @ !?b PgError { T @ ?b { T F } } } {}
        }
    } {}
    ^ @ !?b PgError { F ( _pg_not w col `a bool` ) }
}

// Any cell as text: one that came as text as it is, a binary one the way
// PostgreSQL writes its type (a timestamptz in UTC, `+00`).
@ pg_get_s PgRow w i col → !?String PgError {
    ? ! ( __pg_has w col ) { ^ @ !?String PgError { F ( __pg_no_col w col ) } } {}
    : i off ( __pg_off w col )
    : i n ( __pg_len w col )
    ? < n 0 { ^ @ !?String PgError { T @ ?String { F } } } {}
    : PgCol c ( __pg_col w col )
    : ( Slice u ) cell ( slice_window [u] . w data off n )
    ? == . c fmt 1 { ^ @ !?String PgError { T @ ?String { T ( pgw_render . c oid cell ) } } } {}
    : String out ( string_with_cap n )
    ? > n 0 { ( string_push_window out cell 0 n ) } {}
    ^ @ !?String PgError { T @ ?String { T out } }
}

// A text or bytea cell's bytes where they lie, not copied. Any other type
// comes in a form of its own; read it with its accessor.
@ pg_get_view PgRow w i col → !?( Slice u ) PgError {
    ? ( __pg_has w col ) {
        : i n ( __pg_len w col )
        ? < n 0 { ^ @ !?( Slice u ) PgError { T @ ?( Slice u ) { F ( slice_empty [u] ) } } } {}
        : PgCol c ( __pg_col w col )
        ? == == . c fmt 1 == . c oid PG_BYTEA { ^ @ !?( Slice u ) PgError { T @ ?( Slice u ) { T ( slice_window [u] . w data ( __pg_off w col ) n ) } } } {}
    } {}
    ^ @ !?( Slice u ) PgError { F ( _pg_not w col `bytes to be read in place` ) }
}

// A bytea's bytes, or the 16 of a uuid.
@ pg_get_bytes PgRow w i col → !?( Vec u ) PgError {
    ? ! ( __pg_has w col ) { ^ @ !?( Vec u ) PgError { F ( __pg_no_col w col ) } } {}
    : i off ( __pg_off w col )
    : i n ( __pg_len w col )
    ? < n 0 { ^ @ !?( Vec u ) PgError { T @ ?( Vec u ) { F } } } {}
    : PgCol c ( __pg_col w col )
    : ( Slice u ) cell ( slice_window [u] . w data off n )
    ? | == . c oid PG_BYTEA == . c oid PG_UUID {
        ? == . c fmt 1 { ^ @ !?( Vec u ) PgError { T @ ?( Vec u ) { T ( slice_to_vec [u] cell ) } } } {}
        ?? ( pgw_parse_hex cell == . c oid PG_UUID ) { T v → { ^ @ !?( Vec u ) PgError { T @ ?( Vec u ) { T v } } } F → {} }
    } {}
    ^ @ !?( Vec u ) PgError { F ( _pg_not w col `the bytes of a bytea or a uuid` ) }
}

// A timestamp or timestamptz as microseconds since 1970-01-01 00:00 UTC, a
// date as its midnight.
@ pg_get_ts PgRow w i col → !?i PgError {
    ? ! ( __pg_has w col ) { ^ @ !?i PgError { F ( __pg_no_col w col ) } } {}
    : i off ( __pg_off w col )
    : i n ( __pg_len w col )
    ? < n 0 { ^ @ !?i PgError { T @ ?i { F 0 } } } {}
    : PgCol c ( __pg_col w col )
    ? == . c fmt 1 {
        ? & | == . c oid PG_TIMESTAMP == . c oid PG_TIMESTAMPTZ == n 8 {
            : i us ( pgw_i64 . w data off )
            // Past the epochs' difference below the largest, and not the two
            // values that mean infinity.
            ? & <= us - 9223372036854775807 PG_EPOCH_US > us - -9223372036854775807 1 { ^ @ !?i PgError { T @ ?i { T + us PG_EPOCH_US } } } {}
        } {}
        ? & == . c oid PG_DATE == n 4 {
            : i days + ( pgw_i32 . w data off ) PG_EPOCH_DAYS
            ? & >= days - 0 PGW_MAX_DAYS <= days PGW_MAX_DAYS { ^ @ !?i PgError { T @ ?i { T * days 86400000000 } } } {}
        } {}
    } {
        ?? ( pgw_parse_timestamp ( slice_window [u] . w data off n ) ) { T x → { ^ @ !?i PgError { T @ ?i { T x } } } F → {} }
    }
    ^ @ !?i PgError { F ( _pg_not w col `a time that 64 bits of microseconds can hold` ) }
}

// A date as days since 1970-01-01, a timestamp as its day (in UTC).
@ pg_get_date PgRow w i col → !?i PgError {
    ? ! ( __pg_has w col ) { ^ @ !?i PgError { F ( __pg_no_col w col ) } } {}
    : PgCol c ( __pg_col w col )
    ? & & == . c fmt 1 == . c oid PG_DATE == ( __pg_len w col ) 4 {
        : i d ( pgw_i32 . w data ( __pg_off w col ) )
        ? | == d 2147483647 == d -2147483648 { ^ @ !?i PgError { F ( _pg_not w col `a finite date` ) } } {}
        ^ @ !?i PgError { T @ ?i { T + d PG_EPOCH_DAYS } }
    } {}
    ? & & == . c fmt 0 == . c oid PG_DATE >= ( __pg_len w col ) 0 {
        ?? ( pgw_parse_date ( _pg_cell w col ) ) { T d → { ^ @ !?i PgError { T @ ?i { T d } } } F → {} }
        ^ @ !?i PgError { F ( _pg_not w col `a finite date` ) }
    } {}
    ?? \ ( pg_get_ts w col ) {
        T us → { ^ @ !?i PgError { T @ ?i { T ( pgw_floor_div us 86400000000 ) } } }
        F → { ^ @ !?i PgError { T @ ?i { F 0 } } }
    }
}
