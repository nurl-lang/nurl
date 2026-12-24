// packages/psql/src/frame.nu — the protocol's vocabulary: types, results, and the
// messages of the client but Bind.

$ `err.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/arc.nu`

// ── type OIDs (pg_type.oid) ───────────────────────────────────────
: i PG_BOOL 16
: i PG_BYTEA 17
: i PG_INT8 20
: i PG_INT2 21
: i PG_INT4 23
: i PG_TEXT 25
: i PG_OID 26
: i PG_FLOAT4 700
: i PG_FLOAT8 701
: i PG_VARCHAR 1043
: i PG_DATE 1082
: i PG_TIME 1083
: i PG_TIMESTAMP 1114
: i PG_TIMESTAMPTZ 1184
: i PG_INTERVAL 1186
: i PG_NUMERIC 1700
: i PG_UUID 2950
: i PG_JSONB 3802
: i PG_TIMESTAMPTZS 1185  // timestamptz[]
: i PG_UUIDS 2951  // uuid[]

// Microseconds and days between the Unix epoch and PostgreSQL's
// (2000-01-01), the origin of its binary date and timestamp.
: i PG_EPOCH_US 946684800000000
: i PG_EPOCH_DAYS 10957

// The most days whose first moment, in microseconds, fits 64 bits.
: i PGW_MAX_DAYS 106751991

// A typed parameter. pg_query_params sends each in the format the type
// the server inferred for its `$n` takes best: binary where the
// representation is exact (integers, floats, bool, bytea, uuid,
// timestamps, date), the text form otherwise — which the server then
// parses as that type, so `PgText` serves any type and `PgInt` a
// numeric. Never interpolated into the SQL.
: | PgVal {
    PgNull
    PgInt i
    PgFloat f
    PgBool b
    PgText String
    PgBytes ( Vec u )  // bytea; or 16 bytes for a uuid
    PgTimestamp i  // microseconds since 1970-01-01 00:00:00 UTC
    PgDate i  // days since 1970-01-01
    PgList ( Vec PgVal )  // an array
}

// A statement's values as the caller gave them: a slice literal, or a Vec
// built at run time.
: | PgArgs {
    PgArgList [PgVal
    PgArgVec ( Vec PgVal )
}

@ pgw_args_count PgArgs a → i { ^ ?? a { PgArgList xs → . xs length PgArgVec v → ( vec_len [PgVal] v ) } }

// A result column: its name, its type, and the format its cells came in
// (0 text, 1 binary).
: PgCol {
    String name
    i oid
    i fmt
}

// Row-major result table. Cell (r, c) is the span at index 2*(r*ncols+c)
// in `spans`: an offset into `data` and a length, -1 for NULL. The
// columns are shared, frozen, with the statement that made them — every
// result of a cached statement holds the one description — and the
// CommandComplete tag is a span of `data` too: a result is its two
// buffers and nothing else to allocate.
: PgResult {
    i ncols
    i nrows
    ( Arc ( Vec PgCol ) ) cols
    ( Vec u ) data
    ( Vec i ) spans
    i tag_off  // CommandComplete's tag (e.g. "SELECT 3", "INSERT 0 1"):
    i tag_len  // bytes [tag_off, tag_off + tag_len) of data
}

@ pg_result_empty → PgResult {
    ^ ( pgw_result_with ( arc_new [( Vec PgCol )] ( vec_new [PgCol] ) ) )
}

// An empty result whose rows will come in these columns (one share more
// of them, not a copy).
@ pgw_result_with ( Arc ( Vec PgCol ) ) cols → PgResult {
    : i n ( vec_len [PgCol] ( arc_get [( Vec PgCol )] cols ) )
    ^ @ PgResult { n 0 ( arc_clone [( Vec PgCol )] cols ) ( vec_new [u] ) ( vec_new [i] ) 0 0 }
}

// The result's columns, lent.
@ _pg_cols PgResult r → ( Vec PgCol ) { ^ ( arc_get [( Vec PgCol )] . r cols ) }

// ── byte helpers ──────────────────────────────────────────────────
@ pgw_put16 ( Vec u ) v i n → v { ( bytes_push_u16_be v # u16 & n 65535 ) }

@ pgw_put32 ( Vec u ) v i n → v { ( bytes_push_u32_be v # u32 & n 4294967295 ) }

@ pgw_put64 ( Vec u ) v i n → v { ( bytes_push_u64_be v # u64 n ) }

@ pgw_put_slice ( Vec u ) v ( Slice u ) b → v { ( bytes_extend_slice v b ) }

@ pgw_put_raw ( Vec u ) v s raw → v { ( pgw_put_slice v ( slice_of_str raw ) ) }

@ pgw_put_cstr ( Vec u ) v s raw → v {
    ( pgw_put_raw v raw )
    ( vec_push [u] v # u 0 )
}

// Big-endian reads off a view; 0 past its end, like slice_byte.
@ pgw_u16 ( Slice u ) b i off → i {
    ^ | << ( slice_byte b off ) 8 ( slice_byte b + off 1 )
}

// (Read as one word and turned round. One that is not whole reads as 0.)
@ pgw_u32 ( Slice u ) b i off → i {
    ? | < off 0 > off - ( slice_len [u] b ) 4 { ^ 0 } {}
    : i x # i ( slice_u32_le b off )
    ^ | | << & x 255 24 << & x 65280 8 | & >> x 8 65280 & >> x 24 255
}

@ pgw_i16 ( Slice u ) b i off → i {
    : i x ( pgw_u16 b off )
    ^ ? >= x 32768 - x 65536 x
}

@ pgw_i32 ( Slice u ) b i off → i {
    : i x ( pgw_u32 b off )
    ^ ? >= x 2147483648 - x 4294967296 x
}

@ pgw_i64 ( Slice u ) b i off → i {
    ^ | << ( pgw_u32 b off ) 32 ( pgw_u32 b + off 4 )
}

// The bytes [from, to) of a view as a String.
@ _pgw_str ( Slice u ) b i from i to → String {
    : i n ? > to from - to from 0
    : String out ( string_with_cap n )
    ? > n 0 { ( string_push_window out b from n ) } {}
    ^ out
}

// The NUL that ends the C string at `off`, or `end` when there is none.
@ _pgw_cstr_end ( Slice u ) b i off i end → i {
    : ~ i e off
    ~ & < e end != ( slice_byte b e ) 0 { = e + e 1 }
    ^ e
}

// ── frontend messages ─────────────────────────────────────────────
// A message is its type byte, a length word counting itself and the
// body, and the body: begin writes the first two (the length a
// placeholder), end patches the length once the body is in.
@ pgw_begin ( Vec u ) out i mtype → i {
    ( vec_push [u] out # u mtype )
    : i at ( vec_len [u] out )
    ( pgw_put32 out 0 )
    ^ at
}

@ pgw_end ( Vec u ) out i at → v {
    : i n - ( vec_len [u] out ) at
    : b _a ( vec_set [u] out at # u & >> n 24 255 )
    : b _b ( vec_set [u] out + at 1 # u & >> n 16 255 )
    : b _c ( vec_set [u] out + at 2 # u & >> n 8 255 )
    : b _d ( vec_set [u] out + at 3 # u & n 255 )
}

// Query: the simple protocol — any number of statements, text results.
@ pgw_query ( Vec u ) out s sql → v {
    : i at ( pgw_begin out 81 )
    ( pgw_put_cstr out sql )
    ( pgw_end out at )
}

// Parse a named statement ("" = the unnamed one), letting the server
// infer every parameter's type (no OIDs given).
@ pgw_parse ( Vec u ) out s name s sql → v {
    : i at ( pgw_begin out 80 )
    ( pgw_put_cstr out name )
    ( pgw_put_cstr out sql )
    ( pgw_put16 out 0 )
    ( pgw_end out at )
}

// The unnamed statement, its parameters of the types `oids`.
@ pgw_parse_typed ( Vec u ) out s sql ( Vec i ) oids → v {
    : i at ( pgw_begin out 80 )
    ( pgw_put_cstr out `` )
    ( pgw_put_cstr out sql )
    ( pgw_put16 out ( vec_len [i] oids ) )
    ~ o oids { ( pgw_put32 out o ) }
    ( pgw_end out at )
}

// Describe (kind 83 'S' a statement: ParameterDescription + RowDescription
// or NoData; kind 80 'P' a portal: RowDescription or NoData).
@ pgw_describe ( Vec u ) out i kind s name → v {
    : i at ( pgw_begin out 68 )
    ( vec_push [u] out # u kind )
    ( pgw_put_cstr out name )
    ( pgw_end out at )
}

// Close a statement (83 'S') or a portal (80 'P').
@ pgw_close ( Vec u ) out i kind s name → v {
    : i at ( pgw_begin out 67 )
    ( vec_push [u] out # u kind )
    ( pgw_put_cstr out name )
    ( pgw_end out at )
}

@ pgw_execute ( Vec u ) out s portal i max_rows → v {
    : i at ( pgw_begin out 69 )
    ( pgw_put_cstr out portal )
    ( pgw_put32 out max_rows )
    ( pgw_end out at )
}

@ pgw_sync ( Vec u ) out → v {
    ( vec_push [u] out # u 83 )
    ( pgw_put32 out 4 )
}

// What came so far is to be sent, though no Sync ends it.
@ pgw_flush ( Vec u ) out → v {
    ( vec_push [u] out # u 72 )
    ( pgw_put32 out 4 )
}

@ pgw_copy_done ( Vec u ) out → v {
    ( vec_push [u] out # u 99 )
    ( pgw_put32 out 4 )
}

@ pgw_copy_fail ( Vec u ) out s reason → v {
    : i at ( pgw_begin out 102 )
    ( pgw_put_cstr out reason )
    ( pgw_end out at )
}

: i PGW_SSL_REQUEST 80877103

// CancelRequest, on a connection of its own; `key` is what BackendKeyData said.
@ pgw_cancel ( Vec u ) out ( Vec u ) key → v {
    ( pgw_put32 out + 8 ( vec_len [u] key ) )
    ( pgw_put32 out 80877102 )
    ( bytes_extend_bytes out key )
}

@ pgw_terminate ( Vec u ) out → v {
    ( vec_push [u] out # u 88 )
    ( pgw_put32 out 4 )
}

// ── framing ───────────────────────────────────────────────────────
// The largest backend message accepted: a 1 GiB field (the most a
// PostgreSQL value holds) plus room for its row.
: i PGW_MAX_MSG 1090519040

// How many bytes the backend message starting at `off` takes, once all
// of it is in `buf`: 0 while it is not, -1 when its length word is not a
// length (fewer than 4, or past PGW_MAX_MSG — the stream is lost).
@ pgw_frame ( Vec u ) buf i off → i {
    : i have - ( vec_len [u] buf ) off
    ? < have 5 { ^ 0 } {}
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i len ( pgw_u32 b + off 1 )
    ? | < len 4 > len PGW_MAX_MSG { ^ -1 } {}
    ? < have + len 1 { ^ 0 } {}
    ^ + len 1
}
