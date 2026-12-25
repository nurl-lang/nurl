// packages/psql/src/pgwire.nu — the PostgreSQL v3 protocol as messages.
//
// The codec, with no socket and no lock in it: frontend messages are
// appended to a byte buffer, backend messages are framed and decoded out
// of one, and a collector folds the messages answering one request (up
// to its ReadyForQuery) into a result. pg.nu runs it over a connection;
// a writer that coalesces several requests into one write and a reader
// that hands each Sync-delimited answer to the request that sent it can
// run the same functions.
//
//   frontend   pgw_query  pgw_parse  pgw_describe  pgw_bind  pgw_execute
//              pgw_close  pgw_sync  pgw_terminate         → append to a ( Vec u )
//   framing    ( pgw_frame buf off )        → i   bytes of the complete message
//                                                  at off, 0 = need more, -1 = bad
//   answer     ( pgw_collect_new )  ( pgw_collect_feed c type buf off end )
//              → PgCollect: the result, the server's error, the
//                transaction status, done at ReadyForQuery
//   values     PgVal (a typed parameter) → binary or text per the type the
//              server inferred; a result cell ← text or binary per column
//
// Results are a flat table: every DataRow's payload is appended to one
// byte buffer as it arrived, and each cell is an (offset, length) span
// into it (length -1 = NULL) — one copy per row, nothing per cell. The
// typed accessors (pg_row_i, pg_row_f, pg_row_b, pg_row_s, …) decode a
// span in the column's format; a NULL, or a value the accessor's type
// does not hold, is F.

$ `err.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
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

@ pgw_u32 ( Slice u ) b i off → i {
    ^ | | << ( slice_byte b off ) 24 << ( slice_byte b + off 1 ) 16 | << ( slice_byte b + off 2 ) 8 ( slice_byte b + off 3 )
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
@ __pgw_str ( Slice u ) b i from i to → String {
    : i n ? > to from - to from 0
    : String out ( string_with_cap n )
    ? > n 0 { ( string_push_window out b from n ) } {}
    ^ out
}

// The NUL that ends the C string at `off`, or `end` when there is none.
@ __pgw_cstr_end ( Slice u ) b i off i end → i {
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

@ pgw_terminate ( Vec u ) out → v {
    ( vec_push [u] out # u 88 )
    ( pgw_put32 out 4 )
}

// Bind `params` to statement `stmt` as portal `portal`. `oids` are the
// parameter types the server inferred (ParameterDescription); each value
// goes in the format pgw_param_fmt picks for it. `rfmts` are the result
// columns' formats: none = all text, one = all that format, else one per
// column.
@ pgw_bind ( Vec u ) out s portal s stmt PgArgs args ( Vec i ) oids ( Vec i ) rfmts → v {
    ?? args {
        PgArgList xs → {
            : i at ( __pgw_bind_open out portal stmt . xs length )
            : ~ i k 0
            ~ x xs { ( pgw_put16 out ( pgw_param_fmt x ( __pgw_oid oids k ) ) ) = k + k 1 }
            ( pgw_put16 out . xs length )
            = k 0
            ~ x xs { ( pgw_put_param out x ( __pgw_oid oids k ) ) = k + k 1 }
            ( __pgw_bind_close out at rfmts )
        }
        PgArgVec v → { ( pgw_bind_vec out portal stmt v oids rfmts ) }
    }
}

// The same with the values in a Vec.
@ pgw_bind_vec ( Vec u ) out s portal s stmt ( Vec PgVal ) xs ( Vec i ) oids ( Vec i ) rfmts → v {
    : i np ( vec_len [PgVal] xs )
    : i at ( __pgw_bind_open out portal stmt np )
    : ~ i k 0
    ~ < k np { ( pgw_put16 out ( pgw_param_fmt ( vec_at [PgVal] xs k ) ( __pgw_oid oids k ) ) ) = k + k 1 }
    ( pgw_put16 out np )
    = k 0
    ~ < k np { ( pgw_put_param out ( vec_at [PgVal] xs k ) ( __pgw_oid oids k ) ) = k + k 1 }
    ( __pgw_bind_close out at rfmts )
}

@ __pgw_oid ( Vec i ) oids i k → i { ^ ?? ( vec_get [i] oids k ) { T o → o F → 0 } }

@ __pgw_bind_open ( Vec u ) out s portal s stmt i np → i {
    : i at ( pgw_begin out 66 )
    ( pgw_put_cstr out portal )
    ( pgw_put_cstr out stmt )
    ( pgw_put16 out np )
    ^ at
}

@ __pgw_bind_close ( Vec u ) out i at ( Vec i ) rfmts → v {
    : i nr ( vec_len [i] rfmts )
    ( pgw_put16 out nr )
    : ~ i k 0
    ~ < k nr { ( pgw_put16 out ( vec_at [i] rfmts k ) ) = k + k 1 }
    ( pgw_end out at )
}

// Up to here, a time since 1970 is before the first one that is counted since
// 2000 in 64 bits, or is that first one, which means `-infinity`.
: i PGW_TIME_WRAPS -9222425352054775808

// ── parameter encoding ────────────────────────────────────────────
// 1 (binary) where the value's own representation is exactly what the
// type's binary form holds, 0 (its text form, which the server parses
// as the inferred type) everywhere else.
@ pgw_param_fmt PgVal v i oid → i {
    ^ ?? v {
        PgNull → 0
        PgInt n → ? | | | == oid PG_INT8 == oid PG_FLOAT8 == oid PG_FLOAT4 | | == oid PG_BOOL & == oid PG_INT4 & >= n -2147483648 <= n 2147483647 | & == oid PG_INT2 & >= n -32768 <= n 32767 & == oid PG_OID & >= n 0 <= n 4294967295 1 0
        PgFloat x → ? | == oid PG_FLOAT8 == oid PG_FLOAT4 1 0
        PgBool x → ? == oid PG_BOOL 1 0
        PgText t → 0
        PgBytes bs → ? | == oid PG_BYTEA & == oid PG_UUID == ( vec_len [u] bs ) 16 1 0
        // (What the binary form cannot hold goes as text, and the server says why.)
        PgTimestamp us → ? | == oid PG_DATE & | == oid PG_TIMESTAMP == oid PG_TIMESTAMPTZ > us PGW_TIME_WRAPS 1 0
        PgDate d → ? | & == oid PG_DATE & > d -2147000000 < d 2147000000 & | == oid PG_TIMESTAMP == oid PG_TIMESTAMPTZ & >= - d PG_EPOCH_DAYS - 0 PGW_MAX_DAYS <= - d PG_EPOCH_DAYS PGW_MAX_DAYS 1 0
        PgList xs → 0
    }
}

// Days (since 1970) holding the instant `us` (µs since 1970): floor.
@ pgw_floor_div i a i b → i {
    : i q / a b
    ^ ? & != * q b a < a 0 - q 1 q
}

// The value's length word and bytes, in the format pgw_param_fmt picked.
@ pgw_put_param ( Vec u ) out PgVal v i oid → v {
    : i fmt ( pgw_param_fmt v oid )
    ?? v {
        PgNull → { ( pgw_put32 out -1 ) }
        PgInt n → {
            ? == fmt 1 {
                ? == oid PG_INT2 { ( pgw_put32 out 2 ) ( pgw_put16 out n ) ^ } {}
                ? | == oid PG_INT4 == oid PG_OID { ( pgw_put32 out 4 ) ( pgw_put32 out n ) ^ } {}
                ? == oid PG_BOOL { ( pgw_put32 out 1 ) ( vec_push [u] out # u ? != n 0 1 0 ) ^ } {}
                ? == oid PG_FLOAT8 { ( pgw_put32 out 8 ) ( pgw_put64 out ( f64_to_bits # f n ) ) ^ } {}
                ? == oid PG_FLOAT4 { ( pgw_put32 out 4 ) ( pgw_put32 out ( f32_to_bits # f32 # f n ) ) ^ } {}
                ( pgw_put32 out 8 ) ( pgw_put64 out n )
            } {
                : String t ( string_with_cap 24 )
                ( string_push_int t n )
                ( __pgw_put_text out t )
            }
        }
        PgFloat x → {
            ? == fmt 1 {
                ? == oid PG_FLOAT4 { ( pgw_put32 out 4 ) ( pgw_put32 out ( f32_to_bits # f32 x ) ) } { ( pgw_put32 out 8 ) ( pgw_put64 out ( f64_to_bits x ) ) }
            } {
                ( __pgw_put_text out ( pgw_float_text x ) )
            }
        }
        PgBool x → {
            ? == fmt 1 { ( pgw_put32 out 1 ) ( vec_push [u] out # u ? x 1 0 ) } {
                : String t ( string_from ? x `true` `false` )
                ( __pgw_put_text out t )
            }
        }
        PgText t → { ( __pgw_put_text out t ) }
        PgBytes bs → {
            ( pgw_put32 out ( vec_len [u] bs ) )
            ( bytes_extend_bytes out bs )
        }
        PgTimestamp us → {
            ? == fmt 1 {
                ? == oid PG_DATE {
                    ( pgw_put32 out 4 ) ( pgw_put32 out - ( pgw_floor_div us 86400000000 ) PG_EPOCH_DAYS )
                } { ( pgw_put32 out 8 ) ( pgw_put64 out - us PG_EPOCH_US ) }
            } {
                : String t ( string_with_cap 32 )
                // With its offset: without one the server takes a text for a
                // time in the session's zone. (A timestamp ignores it.)
                : i day ( pgw_floor_div us 86400000000 )
                ( __pgw_push_moment t - day PG_EPOCH_DAYS % + % us 86400000000 86400000000 86400000000 T )
                ( __pgw_put_text out t )
            }
        }
        PgDate d → {
            ? == fmt 1 {
                ? == oid PG_DATE { ( pgw_put32 out 4 ) ( pgw_put32 out - d PG_EPOCH_DAYS ) } {
                    ( pgw_put32 out 8 ) ( pgw_put64 out * - d PG_EPOCH_DAYS 86400000000 )
                }
            } {
                : String t ( string_with_cap 16 )
                ( pgw_push_date t - d PG_EPOCH_DAYS )
                ( __pgw_put_text out t )
            }
        }
        PgList xs → {
            : String t ( string_new )
            ( pgw_push_array t xs oid )
            ( __pgw_put_text out t )
        }
    }
}

// The value's length word and its text, whatever its type `oid` takes in binary.
@ pgw_put_as_text ( Vec u ) out PgVal v i oid → v {
    ?? v {
        PgDate d → {
            ? == oid PG_TIMESTAMPTZ {
                // The day's first moment in UTC, as in binary, and not in the
                // session's zone.
                : String t ( string_with_cap 32 )
                ( __pgw_push_moment t - d PG_EPOCH_DAYS 0 T )
                ( __pgw_put_text out t )
                ^
            } {}
        }
        PgList _ → { ( pgw_put_param out v oid ) ^ }
        _ → {}
    }
    ( pgw_put_param out v 0 )
}

// An array as text, `{1,NULL,"a \"b\""}`. A text is always in quotes, so that one
// that reads NULL, or has a brace in it, is what it says. `oid`: the array's type,
// 0 when it is not known.
@ pgw_push_array String out ( Vec PgVal ) xs i oid → v {
    ( string_push_char out 123 )
    : ~ b first T
    ~ x xs {
        ? ! first { ( string_push_char out 44 ) } {}
        = first F
        ?? x {
            PgNull → { ( string_push_str out `NULL` ) }
            PgList inner → { ( pgw_push_array out inner oid ) }
            PgBytes b → {
                // `\x…`, its backslash escaped as in any quoted element.
                // A uuid is its digits alone.
                ( string_push_char out 34 )
                ? != oid PG_UUIDS { ( string_push_char out 92 ) ( string_push_char out 92 ) ( string_push_char out 120 ) } {}
                ( string_append out ( bytes_to_hex b ) )
                ( string_push_char out 34 )
            }
            _ → {
                : ( Vec u ) form ( vec_new [u] )
                ( pgw_put_as_text form x ? == oid PG_TIMESTAMPTZS PG_TIMESTAMPTZ 0 )
                : ( Slice u ) b ( slice_from_vec [u] form )
                : i n ( slice_len [u] b )
                ( string_push_char out 34 )
                : ~ i k 4
                ~ < k n {
                    : i ch ( slice_byte b k )
                    ? | == ch 34 == ch 92 { ( string_push_char out 92 ) } {}
                    ( string_push_char out ch )
                    = k + k 1
                }
                ( string_push_char out 34 )
            }
        }
    }
    ( string_push_char out 125 )
}

@ __pgw_put_text ( Vec u ) out String t → v {
    ( pgw_put32 out ( string_len t ) )
    ( pgw_put_slice out ( string_bytes t ) )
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

// ── backend message bodies ────────────────────────────────────────
// The fields that say where: the position in the SQL, and the names of what
// a constraint or a type was violated in.
@ __pgw_notice_place inout PgNotice n i field String val → v {
    ? == field 80 { = . n position ?? ( pgw_parse_int ( string_bytes val ) ) { T x → x F → 0 } ^ } {}
    ? == field 115 { = . n schema ( string_clone val ) ^ } {}
    ? == field 116 { = . n table ( string_clone val ) ^ } {}
    ? == field 99 { = . n column ( string_clone val ) ^ } {}
    ? == field 110 { = . n constraint ( string_clone val ) } {}
}

// ErrorResponse / NoticeResponse: (code byte, C string)* then a 0.
@ pgw_notice ( Vec u ) buf i off i end → PgNotice {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ~ PgNotice n ( pgw_notice_empty )
    : ~ i k off
    ~ < k end {
        : i field ( slice_byte b k )
        ? == field 0 { break } {}
        : i e ( __pgw_cstr_end b + k 1 end )
        : String val ( __pgw_str b + k 1 e )
        ? == field 86 { = . n severity val } {
            ? & == field 83 == ( string_len . n severity ) 0 { = . n severity val } {
                ? == field 67 { = . n code val } {
                    ? == field 77 { = . n message val } {
                        ? == field 68 { = . n detail val } {
                            ? == field 72 { = . n hint val } { ( __pgw_notice_place n field val ) }
                        }
                    }
                }
            }
        }
        = k + e 1
    }
    ^ n
}

// Whether this ErrorResponse says that the server no longer has a prepared
// statement as it was described: it was deallocated (26000), or a table it reads
// changed shape under it (0A000, "cached plan must not change result type"). A
// function can raise both codes, and a domain's check does so as early as Bind;
// what it did would be done twice. So the server's own routine is asked for, `R`,
// which no user can set and no language changes. (A PgBouncer that has lost the
// statement names no routine.)
@ __pgw_says_stale ( Vec u ) buf i off i end s code → b {
    : b gone != 0 ( nurl_str_eq code `26000` )
    ? | gone != 0 ( nurl_str_eq code `0A000` ) {} { ^ F }
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ~ i k off
    ~ < k end {
        : i field ( slice_byte b k )
        ? == field 0 { break } {}
        : i e ( __pgw_cstr_end b + k 1 end )
        ? == field 82 { ^ ( slice_bytes_eq ( slice_window [u] b + k 1 - e + k 1 ) ( slice_of_str ? gone `FetchPreparedStatement` `RevalidateCachedQuery` ) ) } {}
        = k + e 1
    }
    ^ gone
}

// RowDescription: the columns, with the format each will arrive in.
@ pgw_row_desc ( Vec u ) buf i off i end → ( Vec PgCol ) {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i n ( pgw_u16 b off )
    : ( Vec PgCol ) cols ( vec_with_cap [PgCol] n )
    : ~ i k + off 2
    : ~ i c 0
    ~ & < c n < k end {
        : i e ( __pgw_cstr_end b k end )
        : String name ( __pgw_str b k e )
        // after the name: table oid(4) column(2) type oid(4) size(2) modifier(4) format(2)
        : i oid ( pgw_u32 b + e 7 )
        : i fmt ( pgw_u16 b + e 17 )
        ( vec_push [PgCol] cols @ PgCol { name oid fmt } )
        = k + e 19
        = c + c 1
    }
    ^ cols
}

// ParameterDescription: the type the server inferred for each `$n`.
@ pgw_param_desc ( Vec u ) buf i off i end → ( Vec i ) {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i n ( pgw_u16 b off )
    : ( Vec i ) oids ( vec_with_cap [i] n )
    : ~ i k 0
    ~ & < k n <= + off + 2 * + k 1 4 end {
        ( vec_push [i] oids ( pgw_u32 b + off + 2 * k 4 ) )
        = k + k 1
    }
    ^ oids
}

// NotificationResponse.
: PgNote {
    String channel
    String payload
    i pid  // of the server process that sent it
}

@ pgw_notification ( Vec u ) buf i off i end → ?PgNote {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    ? < - end off 6 { ^ @ ?PgNote { F } } {}
    : i name ( __pgw_cstr_end b + off 4 end )
    ? >= name - end 1 { ^ @ ?PgNote { F } } {}
    : i text ( __pgw_cstr_end b + name 1 end )
    ? != text - end 1 { ^ @ ?PgNote { F } } {}
    ^ @ ?PgNote { T @ PgNote { ( __pgw_str b + off 4 name ) ( __pgw_str b + name 1 text ) ( pgw_i32 b off ) } }
}

// ── the answer to one request ─────────────────────────────────────
// What the backend says between a request and its ReadyForQuery, folded
// as it arrives. rc: 0 ok, 3 the server reported an error (`err`), 1 the
// stream broke (a message out of place, a row of the wrong width). What
// only some answers carry — an error, a statement's parameter types — is
// absent until one does, so an answer costs its result's buffers alone.
: PgCollect {
    PgResult res
    ? ( Vec i ) param_oids  // ParameterDescription (a Describe of a statement)
    b described  // a RowDescription or NoData answered a Describe
    i rc
    ? PgNotice err  // the ErrorResponse, when rc is 3
    i txn  // ReadyForQuery's status: 73 'I' idle, 84 'T' in a transaction, 69 'E' failed one
    b done
    i ended  // statements completed: 0 none, 1 some, 2 one whose work a rollback leaves in place, too (__pgw_stays)
    i copy  // a COPY began: 0 none, 1 from this side, 2 from the server
    b bound  // a BindComplete came: the statement may have run
    b stale  // the server found the prepared statement gone or out of date, and ran nothing
    i cut  // it was to be cut short: 0 no, 1 its time was up, 2 it was told to stop
}

// Whether the statement with this command tag did what a later rollback does
// not undo: it committed, or made or dropped a prepared statement.
@ __pgw_stays ( Slice u ) b i off i len → b {
    : ( Slice u ) tag ( slice_window [u] b off len )
    ? | == len 6 == len 19 { ^ | ( slice_bytes_eq tag ( slice_of_str `COMMIT` ) ) ( slice_bytes_eq tag ( slice_of_str `PREPARE TRANSACTION` ) ) } {}
    ? | | == len 7 == len 10 == len 14 { ^ | | ( slice_bytes_eq tag ( slice_of_str `PREPARE` ) ) ( slice_bytes_eq tag ( slice_of_str `DEALLOCATE` ) ) ( slice_bytes_eq tag ( slice_of_str `DEALLOCATE ALL` ) ) } {}
    ^ F
}

// A SELECT that answered without columns: SELECT … INTO, which made a table —
// or a query that selects nothing, which nobody writes.
@ _pgw_made_table PgCollect c → b {
    ? | != . . c res ncols 0 < . . c res tag_len 6 { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] ( slice_from_vec [u] . . c res data ) . . c res tag_off 6 ) ( slice_of_str `SELECT` ) )
}

@ pgw_collect_new → PgCollect { ^ ( pgw_collect_for ( pg_result_empty ) ) }

// An answer whose rows come in the columns `res` already has — a cached
// statement, executed without a Describe (pgw_result_with) — or in the
// columns its own RowDescription will say.
@ pgw_collect_for sink PgResult res → PgCollect {
    ^ @ PgCollect { res @ ?( Vec i ) { F # ( Vec i ) 0 } F 0 @ ?PgNotice { F # PgNotice 0 } 0 F 0 0 F F 0 }
}

// One backend message, type `mtype`, body [off, end) of `buf`.
@ pgw_collect_feed inout PgCollect c i mtype ( Vec u ) buf i off i end → v {
    ? == mtype 68 {
        ( __pgw_data_row c buf off end )
        ^
    } {}
    ? == mtype 84 {
        // RowDescription: a new result set (the simple protocol runs each
        // statement of a script in turn; the last one's rows are kept).
        = . c res ( pgw_result_with ( arc_new [( Vec PgCol )] ( pgw_row_desc buf off end ) ) )
        = . c described T
        ^
    } {}
    ? == mtype 67 {
        // The tag goes onto the table's buffer, after the rows it counts.
        : i e ( __pgw_cstr_end ( slice_from_vec [u] buf ) off end )
        = . . c res tag_off ( vec_len [u] . . c res data )
        = . . c res tag_len - e off
        ( vec_extend_range [u] . . c res data buf off - e off )
        = . c ended ? | == . c ended 2 ( __pgw_stays ( slice_from_vec [u] buf ) off - e off ) 2 1
        ^
    } {}
    ? == mtype 90 {
        = . c txn ( slice_byte ( slice_from_vec [u] buf ) off )
        = . c done T
        ^
    } {}
    ? == mtype 69 {
        : PgNotice n ( pgw_notice buf off end )
        = . c stale & ! . c bound ( __pgw_says_stale buf off end ( string_data . n code ) )
        = . c err @ ?PgNotice { T n }
        = . c rc 3
        ^
    } {}
    ? == mtype 116 { = . c param_oids @ ?( Vec i ) { T ( pgw_param_desc buf off end ) } ^ } {}
    ? == mtype 50 { = . c bound T ^ } {}
    ? == mtype 110 { = . c described T ^ } {}
    ? == mtype 71 { = . c copy 1 ^ } {}
    ? == mtype 72 { = . c copy 2 ^ } {}
    // 49 ParseComplete, 51 CloseComplete, 73
    // EmptyQueryResponse, 115 PortalSuspended, 78 NoticeResponse, 83
    // ParameterStatus, 65 NotificationResponse, 75 BackendKeyData: nothing
    // to fold.
}

// DataRow: the payload goes onto the table's buffer as one copy, and each
// field's span is read off the message.
@ __pgw_data_row inout PgCollect c ( Vec u ) buf i off i end → v {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i nf ( pgw_u16 b off )
    ? != nf . . c res ncols {
        // (A row of another width than its RowDescription: a stream out of step.)
        ? == . c rc 0 { = . c rc 1 } {}
        ^
    } {}
    : i base ( vec_len [u] . . c res data )
    ( vec_extend_range [u] . . c res data buf off - end off )
    : ~ i k + off 2
    : ~ i f 0
    ~ < f nf {
        : i len ( pgw_i32 b k )
        ? < len 0 {
            ( vec_push [i] . . c res spans 0 )
            ( vec_push [i] . . c res spans -1 )
            = k + k 4
        } {
            ? > + + k 4 len end {
                ? == . c rc 0 { = . c rc 1 } {}
                ^
            } {}
            ( vec_push [i] . . c res spans + base - + k 4 off )
            ( vec_push [i] . . c res spans len )
            = k + + k 4 len
        }
        = f + f 1
    }
    = . . c res nrows + . . c res nrows 1
}

// ── result accessors ──────────────────────────────────────────────
@ pg_result_ncols PgResult r → i { ^ . r ncols }

@ pg_result_nrows PgResult r → i { ^ . r nrows }

// CommandComplete's tag ("SELECT 3", "UPDATE 2", …).
@ pg_result_tag PgResult r → String {
    : String out ( string_with_cap . r tag_len )
    ? > . r tag_len 0 { ( string_push_window out ( slice_from_vec [u] . r data ) . r tag_off . r tag_len ) } {}
    ^ out
}

// The rows a command touched or returned — the tag's last number, 0 when
// it has none (CREATE TABLE).
@ pg_result_affected PgResult r → i {
    : ( Slice u ) b ( slice_window [u] ( slice_from_vec [u] . r data ) . r tag_off . r tag_len )
    : i n ( slice_len [u] b )
    : ~ i k n
    ~ & > k 0 & >= ( slice_byte b - k 1 ) 48 <= ( slice_byte b - k 1 ) 57 { = k - k 1 }
    ? == k n { ^ 0 } {}
    ^ ( slice_parse_int ( slice_window [u] b k - n k ) )
}

@ pg_result_col PgResult r i col → String {
    ?? ( vec_get [PgCol] ( _pg_cols r ) col ) { T c → ^ ( string_clone . c name ) F → ^ ( string_new ) }
}

// The column's type OID (PG_INT4, PG_TEXT, …), 0 out of range.
@ pg_result_col_type PgResult r i col → i {
    ?? ( vec_get [PgCol] ( _pg_cols r ) col ) { T c → ^ . c oid F → ^ 0 }
}

// The format the column's cells came in: 0 text, 1 binary (-1 out of range).
@ pg_result_col_fmt PgResult r i col → i {
    ?? ( vec_get [PgCol] ( _pg_cols r ) col ) { T c → ^ . c fmt F → ^ -1 }
}

// The index of the column called `name`, F when there is none.
@ pg_result_col_index PgResult r s name → ?i {
    : ( Vec PgCol ) cols ( _pg_cols r )
    : i n ( vec_len [PgCol] cols )
    : ~ i k 0
    ~ < k n {
        ? ( nurl_str_eq ( string_data . ( vec_at [PgCol] cols k ) name ) name ) { ^ @ ?i { T k } } {}
        = k + k 1
    }
    ^ @ ?i { F 0 }
}

// ── text forms ────────────────────────────────────────────────────
// A whole view that is a decimal integer (an optional sign, digits) of 64
// bits. F for any other, one that does not fit included.
@ pgw_parse_int ( Slice u ) b → ?i {
    : i n ( slice_len [u] b )
    : ~ i k 0
    ? & > n 0 | == ( slice_byte b 0 ) 45 == ( slice_byte b 0 ) 43 { = k 1 } {}
    ? >= k n { ^ @ ?i { F 0 } } {}
    : b neg == ( slice_byte b 0 ) 45
    // Summed below zero, where the range is one longer. The last digit -(2^63)
    // / 10 leaves room for is 8 below zero, and 7 above it.
    : i last ? neg 8 7
    : ~ i x 0
    : ~ i j k
    ~ < j n {
        : i d - ( slice_byte b j ) 48
        ? | < d 0 > d 9 { ^ @ ?i { F 0 } } {}
        ? | < x -922337203685477580 & == x -922337203685477580 > d last { ^ @ ?i { F 0 } } {}
        = x - * x 10 d
        = j + j 1
    }
    ^ @ ?i { T ? neg x - 0 x }
}

// How many decimal digits stand at `k`.
@ __pgw_digit_run ( Slice u ) b i k → i {
    : i n ( slice_len [u] b )
    : ~ i j k
    ~ & < j n & >= ( slice_byte b j ) 48 <= ( slice_byte b j ) 57 { = j + j 1 }
    ^ - j k
}

// A whole view that is a number: a sign, digits with an optional point, an
// exponent; or NaN, Infinity, -Infinity as PostgreSQL spells them. F for
// any other, and for a number too large for a double.
@ pgw_parse_float ( Slice u ) b → ?f {
    : i n ( slice_len [u] b )
    : ~ i k 0
    ? & > n 0 | == ( slice_byte b 0 ) 45 == ( slice_byte b 0 ) 43 { = k 1 } {}
    : ( Slice u ) rest ( slice_window [u] b k - n k )
    ? | ( slice_bytes_eq rest ( slice_of_str `Infinity` ) ) & == k 0 ( slice_bytes_eq rest ( slice_of_str `NaN` ) ) { ^ @ ?f { T ( slice_parse_float b ) } } {}
    : i whole ( __pgw_digit_run b k )
    = k + k whole
    : ~ i part 0
    ? & < k n == ( slice_byte b k ) 46 {
        = part ( __pgw_digit_run b + k 1 )
        = k + + k 1 part
    } {}
    ? == + whole part 0 { ^ @ ?f { F 0.0 } } {}
    ? & < k n | == ( slice_byte b k ) 101 == ( slice_byte b k ) 69 {
        = k + k 1
        ? & < k n | == ( slice_byte b k ) 45 == ( slice_byte b k ) 43 { = k + k 1 } {}
        : i e ( __pgw_digit_run b k )
        ? == e 0 { ^ @ ?f { F 0.0 } } {}
        = k + k e
    } {}
    ? < k n { ^ @ ?f { F 0.0 } } {}
    : f x ( slice_parse_float b )
    ? | > x 1.7976931348623157e308 < x -1.7976931348623157e308 { ^ @ ?f { F 0.0 } } {}
    ^ @ ?f { T x }
}

// Bytes from hex digits: a bytea as `\\x…`, or a uuid with its dashes.
@ pgw_parse_hex ( Slice u ) b b uuid → ?( Vec u ) {
    : i n ( slice_len [u] b )
    ? & ! uuid | < n 2 | != ( slice_byte b 0 ) 92 != ( slice_byte b 1 ) 120 { ^ @ ?( Vec u ) { F } } {}
    ? & uuid != n 36 { ^ @ ?( Vec u ) { F } } {}
    : ( Vec u ) out ( vec_with_cap [u] / n 2 )
    : ~ i k ? uuid 0 2
    ~ < k n {
        ? & uuid | | == k 8 == k 13 | == k 18 == k 23 {
            ? != ( slice_byte b k ) 45 { ^ @ ?( Vec u ) { F } } {}
            = k + k 1
        } {}
        ? >= + k 1 n { ^ @ ?( Vec u ) { F } } {}
        : i hi ( __pgw_unhex ( slice_byte b k ) )
        : i lo ( __pgw_unhex ( slice_byte b + k 1 ) )
        ? | < hi 0 < lo 0 { ^ @ ?( Vec u ) { F } } {}
        ( vec_push [u] out # u | << hi 4 lo )
        = k + k 2
    }
    ^ @ ?( Vec u ) { T out }
}

// `x` in `n` digits or more (zero-padded).
@ __pgw_push_digits String out i x i n → v {
    : ~ i d 1
    : ~ i k 1
    ~ | < k n >= / x d 10 { = d * d 10 = k + k 1 }
    : ~ i v x
    ~ > d 0 {
        ( string_push_char out + 48 / v d )
        = v % v d
        = d / d 10
    }
}

// The civil date of `days` since 2000-01-01 (H. Hinnant's algorithm,
// proleptic Gregorian): year, month, day.
: PgCivil { i y i m i d }

@ pgw_civil i days → PgCivil {
    : i z + days + PG_EPOCH_DAYS 719468
    : i era / ? >= z 0 z - z 146096 146097
    : i doe - z * era 146097
    : i yoe / - - + doe / doe 36524 / doe 1460 / doe 146096 365
    : i doy - doe - + * 365 yoe / yoe 4 / yoe 100
    : i mp / + * 5 doy 2 153
    : i d + - doy / + * 153 mp 2 5 1
    : i m ? < mp 10 + mp 3 - mp 9
    : i y + + yoe * era 400 ? <= m 2 1 0
    ^ @ PgCivil { y m d }
}

// Days since 2000-01-01 of a civil date.
@ pgw_days_from_civil i y0 i m i d → i {
    : i y - y0 ? <= m 2 1 0
    : i era / ? >= y 0 y - y 399 400
    : i yoe - y * era 400
    : i mp ? > m 2 - m 3 + m 9
    : i doy - + / + * 153 mp 2 5 d 1
    : i doe - + + * yoe 365 / yoe 4 doy / yoe 100
    ^ - - + * era 146097 doe 719468 PG_EPOCH_DAYS
}

// YYYY-MM-DD (a year before 1 as PostgreSQL writes it: `… BC`).
@ pgw_push_date String out i pgdays → v {
    : PgCivil c ( pgw_civil pgdays )
    : b bc <= . c y 0
    ( __pgw_push_digits out ? bc - 1 . c y . c y 4 )
    ( string_push_char out 45 )
    ( __pgw_push_digits out . c m 2 )
    ( string_push_char out 45 )
    ( __pgw_push_digits out . c d 2 )
    ? bc { ( string_push_str out ` BC` ) } {}
}

// HH:MM:SS[.ffffff] (trailing zeros of the fraction dropped).
@ pgw_push_time String out i us0 → v {
    : i us % us0 86400000000
    : i secs / us 1000000
    : i frac % us 1000000
    ( __pgw_push_digits out / secs 3600 2 )
    ( string_push_char out 58 )
    ( __pgw_push_digits out % / secs 60 60 2 )
    ( string_push_char out 58 )
    ( __pgw_push_digits out % secs 60 2 )
    ? > frac 0 {
        ( string_push_char out 46 )
        : ~ i f frac
        : ~ i w 6
        ~ == % f 10 0 { = f / f 10 = w - w 1 }
        ( __pgw_push_digits out f w )
    } {}
}

// A timestamp, `us` since 2000-01-01: date and time, `+00` for a
// timestamptz; ±infinity as PostgreSQL writes them.
@ pgw_push_timestamp String out i us b tz → v {
    ? == us 9223372036854775807 { ( string_push_str out `infinity` ) ^ } {}
    ? == us - -9223372036854775807 1 { ( string_push_str out `-infinity` ) ^ } {}
    : i days ( pgw_floor_div us 86400000000 )
    ( __pgw_push_moment out days - us * days 86400000000 tz )
}

// The day (since 2000-01-01), and the time of it in microseconds.
@ __pgw_push_moment String out i days i rest b tz → v {
    : PgCivil c ( pgw_civil days )
    : b bc <= . c y 0
    ( __pgw_push_digits out ? bc - 1 . c y . c y 4 )
    ( string_push_char out 45 )
    ( __pgw_push_digits out . c m 2 )
    ( string_push_char out 45 )
    ( __pgw_push_digits out . c d 2 )
    ( string_push_char out 32 )
    ( pgw_push_time out rest )
    ? tz { ( string_push_str out `+00` ) } {}
    ? bc { ( string_push_str out ` BC` ) } {}
}

// `n` decimal digits at `k`, or -1.
@ __pgw_digits_at ( Slice u ) b i k i n → i {
    ? > + k n ( slice_len [u] b ) { ^ -1 } {}
    : ~ i v 0
    : ~ i j 0
    ~ < j n {
        : i ch ( slice_byte b + k j )
        ? | < ch 48 > ch 57 { ^ -1 } {}
        = v + * v 10 - ch 48
        = j + j 1
    }
    ^ v
}

// `:NN` at `k` with NN below 60: NN, or -1.
@ __pgw_sixty ( Slice u ) b i k → i {
    ? | >= k ( slice_len [u] b ) != ( slice_byte b k ) 58 { ^ -1 } {}
    : i v ( __pgw_digits_at b + k 1 2 )
    ^ ? > v 59 -1 v
}

// YYYY-MM-DD[ BC] → days since 1970, for all the days PostgreSQL has: more than
// 64 bits of microseconds hold. F for `infinity`.
@ pgw_parse_date ( Slice u ) b → ?i {
    : ~ i n ( slice_len [u] b )
    : b bc & > n 3 ( slice_bytes_eq ( slice_window [u] b - n 3 3 ) ( slice_of_str ` BC` ) )
    ? bc { = n - n 3 } {}
    : i yd ( __pgw_digit_run b 0 )
    ? | < yd 4 | > yd 7 != n + yd 6 { ^ @ ?i { F 0 } } {}
    : i yr ( __pgw_digits_at b 0 yd )
    : i mo ( __pgw_digits_at b + yd 1 2 )
    : i d ( __pgw_digits_at b + yd 4 2 )
    ? | | != ( slice_byte b yd ) 45 != ( slice_byte b + yd 3 ) 45 | < yr 1 | < mo 1 < d 1 { ^ @ ?i { F 0 } } {}
    : i y ? bc - 1 yr yr
    : i days ( pgw_days_from_civil y mo d )
    : PgCivil back ( pgw_civil days )
    ? | != . back y y | != . back m mo != . back d d { ^ @ ?i { F 0 } } {}
    ^ @ ?i { T + days PG_EPOCH_DAYS }
}

// YYYY-MM-DD[( |T)HH:MM[:SS[.ffffff]][Z|±HH[:MM[:SS]]]][ BC], the server's
// ISO style, → µs since 1970 UTC. All of the view has to be the time: F for
// anything else, `infinity` and a time past 64 bits included.
@ pgw_parse_timestamp ( Slice u ) b → ?i {
    : ?i bad @ ?i { F 0 }
    : ~ i n ( slice_len [u] b )
    : b bc & > n 3 ( slice_bytes_eq ( slice_window [u] b - n 3 3 ) ( slice_of_str ` BC` ) )
    ? bc { = n - n 3 } {}
    : i yd ( __pgw_digit_run b 0 )
    ? | < yd 4 | > yd 6 < n + yd 6 { ^ bad } {}
    : i yr ( __pgw_digits_at b 0 yd )
    : i mo ( __pgw_digits_at b + yd 1 2 )
    : i d ( __pgw_digits_at b + yd 4 2 )
    ? | != ( slice_byte b yd ) 45 != ( slice_byte b + yd 3 ) 45 { ^ bad } {}
    ? | < yr 1 | < mo 1 < d 1 { ^ bad } {}
    : i y ? bc - 1 yr yr
    : i pgdays ( pgw_days_from_civil y mo d )
    // A day that is not in the calendar comes back as another one.
    : PgCivil back ( pgw_civil pgdays )
    ? | != . back y y | != . back m mo != . back d d { ^ bad } {}
    : i days + pgdays PG_EPOCH_DAYS
    // (The first day has no midnight in 64 bits, but a part of it is there.)
    ? | < days - -1 PGW_MAX_DAYS > days PGW_MAX_DAYS { ^ bad } {}
    // A midnight, UTC, and what comes on top: before 1970 the midnight is the
    // one after the day.
    : i day * ? < days 0 + days 1 days 86400000000
    : ~ i us ? < days 0 -86400000000 0
    : ~ i k + yd 6
    ? == k n { ^ ( __pgw_sum day us ) } {}
    ? & != ( slice_byte b k ) 32 != ( slice_byte b k ) 84 { ^ bad } {}
    : i hh ( __pgw_digits_at b + k 1 2 )
    : i mi ( __pgw_sixty b + k 3 )
    ? | | < hh 0 > hh 23 < mi 0 { ^ bad } {}
    = us + us * + * hh 60 mi 60000000
    = k + k 6
    ? & < k n == ( slice_byte b k ) 58 {
        : i ss ( __pgw_sixty b k )
        ? < ss 0 { ^ bad } {}
        = us + us * ss 1000000
        = k + k 3
        ? & < k n == ( slice_byte b k ) 46 {
            : i fd ( __pgw_digit_run b + k 1 )
            ? | == fd 0 > fd 6 { ^ bad } {}
            : ~ i frac ( __pgw_digits_at b + k 1 fd )
            : ~ i w fd
            ~ < w 6 { = frac * frac 10 = w + w 1 }
            = us + us frac
            = k + + k 1 fd
        } {}
    } {}
    ? < k n {
        : i sg ( slice_byte b k )
        ? == sg 90 { = k + k 1 } {
            ? & != sg 43 != sg 45 { ^ bad } {}
            : i oh ( __pgw_digits_at b + k 1 2 )
            // (The server's own bound is 15:59:59.)
            ? | < oh 0 > oh 15 { ^ bad } {}
            = k + k 3
            : ~ i shift * oh 3600
            ? & < k n == ( slice_byte b k ) 58 {
                : i om ( __pgw_sixty b k )
                ? < om 0 { ^ bad } {}
                = shift + shift * om 60
                = k + k 3
                ? & < k n == ( slice_byte b k ) 58 {
                    : i os ( __pgw_sixty b k )
                    ? < os 0 { ^ bad } {}
                    = shift + shift os
                    = k + k 3
                } {}
            } {}
            = us ? == sg 43 - us * shift 1000000 + us * shift 1000000
        }
    } {}
    ? != k n { ^ bad } {}
    ^ ( __pgw_sum day us )
}

// The two together, if 64 bits hold them.
@ __pgw_sum i a i b → ?i {
    ? | & > b 0 > a - 9223372036854775807 b & < b 0 < a - - -9223372036854775807 1 b { ^ @ ?i { F 0 } } {}
    ^ @ ?i { T + a b }
}

@ __pgw_hex i nib → i { ^ ? < nib 10 + 48 nib + 87 nib }

@ __pgw_unhex i ch → i {
    ? & >= ch 48 <= ch 57 { ^ - ch 48 } {}
    ? & >= ch 97 <= ch 102 { ^ - ch 87 } {}
    ? & >= ch 65 <= ch 70 { ^ - ch 55 } {}
    ^ -1
}

// A double as PostgreSQL writes one: the shortest digits that round-trip,
// NaN / Infinity / -Infinity spelled its way.
@ pgw_float_text f x → String {
    : String out ( string_with_cap 24 )
    ? != x x { ( string_push_str out `NaN` ) ^ out } {}
    ? > x 1.7976931348623157e308 { ( string_push_str out `Infinity` ) ^ out } {}
    ? < x -1.7976931348623157e308 { ( string_push_str out `-Infinity` ) ^ out } {}
    ( string_push_float out x )
    ^ out
}

// The shortest decimal (at most 9 significant digits) that reads back as
// the same single-precision float.
@ __pgw_float4_text i bits → String {
    : f32 v ( bits_to_f32 bits )
    : f x # f v
    ? | != x x | > x 3.4028234663852886e38 < x -3.4028234663852886e38 { ^ ( pgw_float_text x ) } {}
    ? == x 0.0 { ^ ( pgw_float_text x ) } {}
    : ~ i p 1
    ~ < p 9 {
        : String t ( string_with_cap 24 )
        ( string_push_float t ( __pgw_round_sig x p ) )
        : ?f back ( string_to_float t )
        ?? back {
            T y → { ? == ( f32_to_bits # f32 y ) ( f32_to_bits v ) { ^ t } {} }
            F → {}
        }
        = p + p 1
    }
    ^ ( pgw_float_text x )
}

// x rounded to p significant decimal digits (as a double).
@ __pgw_round_sig f x i p → f {
    : f ax ? < x 0.0 - 0.0 x x
    : ~ i e 0
    : ~ f s ax
    ~ >= s 10.0 { = s / s 10.0 = e + e 1 }
    ~ < s 1.0 { = s * s 10.0 = e - e 1 }
    // x = s * 10^e, 1 <= s < 10; keep p digits of s.
    : ~ f scale 1.0
    : ~ i k 1
    ~ < k p { = scale * scale 10.0 = k + k 1 }
    : f m # f # i + * s scale 0.5
    : ~ f r / m scale
    : ~ i j e
    ~ > j 0 { = r * r 10.0 = j - j 1 }
    ~ < j 0 { = r / r 10.0 = j + j 1 }
    ^ ? < x 0.0 - 0.0 r r
}

// A binary cell of type `oid` in PostgreSQL's text form.
@ pgw_render i oid ( Slice u ) b → String {
    : i n ( slice_len [u] b )
    : String out ( string_with_cap 32 )
    ? & == oid PG_BOOL == n 1 { ( string_push_str out ? != 0 ( slice_byte b 0 ) `t` `f` ) ^ out } {}
    ? & == oid PG_INT2 == n 2 { ( string_push_int out ( pgw_i16 b 0 ) ) ^ out } {}
    ? & == oid PG_INT4 == n 4 { ( string_push_int out ( pgw_i32 b 0 ) ) ^ out } {}
    ? & == oid PG_OID == n 4 { ( string_push_int out ( pgw_u32 b 0 ) ) ^ out } {}
    ? & == oid PG_INT8 == n 8 { ( string_push_int out ( pgw_i64 b 0 ) ) ^ out } {}
    ? & == oid PG_FLOAT8 == n 8 { ^ ( pgw_float_text ( bits_to_f64 ( pgw_i64 b 0 ) ) ) } {}
    ? & == oid PG_FLOAT4 == n 4 { ^ ( __pgw_float4_text ( pgw_u32 b 0 ) ) } {}
    ? & == oid PG_DATE == n 4 {
        : i d ( pgw_i32 b 0 )
        ? == d 2147483647 { ( string_push_str out `infinity` ) ^ out } {}
        ? == d -2147483648 { ( string_push_str out `-infinity` ) ^ out } {}
        ( pgw_push_date out d ) ^ out
    } {}
    ? & == oid PG_TIMESTAMP == n 8 { ( pgw_push_timestamp out ( pgw_i64 b 0 ) F ) ^ out } {}
    ? & == oid PG_TIMESTAMPTZ == n 8 { ( pgw_push_timestamp out ( pgw_i64 b 0 ) T ) ^ out } {}
    ? & == oid PG_TIME == n 8 { ( pgw_push_time out ( pgw_i64 b 0 ) ) ^ out } {}
    ? & == oid PG_UUID == n 16 {
        : ~ i k 0
        ~ < k 16 {
            ? | | | == k 4 == k 6 == k 8 == k 10 { ( string_push_char out 45 ) } {}
            : i x ( slice_byte b k )
            ( string_push_char out ( __pgw_hex >> x 4 ) )
            ( string_push_char out ( __pgw_hex & x 15 ) )
            = k + k 1
        }
        ^ out
    } {}
    ? == oid PG_BYTEA {
        ( string_push_str out `\\x` )
        : ~ i k 0
        ~ < k n {
            : i x ( slice_byte b k )
            ( string_push_char out ( __pgw_hex >> x 4 ) )
            ( string_push_char out ( __pgw_hex & x 15 ) )
            = k + k 1
        }
        ^ out
    } {}
    // (A type this codec requests in text never comes binary; its bytes as they are.)
    ? > n 0 { ( string_push_window out b 0 n ) } {}
    ^ out
}

// The result format to ask for a column of type `oid`: binary for the
// fixed-width types decoded here, text for the rest.
@ pgw_result_fmt i oid → i {
    ? | | | == oid PG_INT2 == oid PG_INT4 == oid PG_INT8 == oid PG_OID { ^ 1 } {}
    ? | | | == oid PG_FLOAT4 == oid PG_FLOAT8 == oid PG_BOOL == oid PG_UUID { ^ 1 } {}
    ? | | | | == oid PG_DATE == oid PG_TIME == oid PG_TIMESTAMP == oid PG_TIMESTAMPTZ == oid PG_BYTEA { ^ 1 } {}
    ^ 0
}
