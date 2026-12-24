// packages/psql/src/param.nu — parameters: Bind, each value in the format that its type
// takes best.

$ `frame.nu`
$ `text.nu`
$ `err.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `floattext.nu`
$ `stdlib/std/arc.nu`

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
                ( _pgw_push_moment t - day PG_EPOCH_DAYS % + % us 86400000000 86400000000 86400000000 T )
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
                ( _pgw_push_moment t - d PG_EPOCH_DAYS 0 T )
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
