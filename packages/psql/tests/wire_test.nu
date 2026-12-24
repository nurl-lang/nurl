// packages/psql/tests/wire_test.nu — the protocol codec (src/pgwire.nu)
// with no server: frontend messages byte for byte, framing, the answer
// collector over hand-built backend streams, parameter encoding per
// inferred type, and every typed decoder and renderer. Build and run from
// the package root:
//
//   nurl tests/wire_test.nu /tmp/wire_test && /tmp/wire_test
//
// Exit status 0 = every check passed.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/pgwire.nu`
$ `src/query.nu`
$ `src/row.nu`
$ `src/types.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rng.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

// `v` holds exactly the bytes listed (decimal, space separated).
@ bytes_are ( Vec u ) v s list → b {
    : ( Slice u ) l ( slice_of_str list )
    : i n ( slice_len [u] l )
    : ~ i k 0
    : ~ i at 0
    ~ < k n {
        ~ & < k n == ( slice_byte l k ) 32 { = k + k 1 }
        ? >= k n { break } {}
        : ~ i x 0
        ~ & < k n != ( slice_byte l k ) 32 { = x + * x 10 - ( slice_byte l k ) 48 = k + k 1 }
        ? >= at ( vec_len [u] v ) { ^ F } {}
        ? != # i ( vec_at [u] v at ) x { ^ F } {}
        = at + at 1
    }
    ^ == at ( vec_len [u] v )
}

@ str_is String s s want → b { ^ != 0 ( nurl_str_eq ( string_data s ) want ) }

@ opt_str_is ? String o s want → b {
    ?? o { T s → { ^ != 0 ( nurl_str_eq ( string_data s ) want ) } F → { ^ F } }
}

@ opt_i_is ? i o i want → b { ?? o { T x → { ^ == x want } F → { ^ F } } }

// A backend message: type, length, body.
@ backend ( Vec u ) out i mtype ( Vec u ) body → v {
    ( vec_push [u] out # u mtype )
    ( pgw_put32 out + 4 ( vec_len [u] body ) )
    ( bytes_extend_bytes out body )
}

// RowDescription field: name, then table oid, column, type, size, typmod, format.
@ col_desc ( Vec u ) body s name i oid i fmt → v {
    ( pgw_put_cstr body name )
    ( pgw_put32 body 0 ) ( pgw_put16 body 0 ) ( pgw_put32 body oid ) ( pgw_put16 body 4 ) ( pgw_put32 body -1 ) ( pgw_put16 body fmt )
}

// Feed every whole message of `wire` to a fresh collector, as pg.nu's
// reader does.
@ collect ( Vec u ) wire → PgCollect {
    : ~ PgCollect c ( pgw_collect_new )
    : ~ i at 0
    ~ ! . c done {
        : i n ( pgw_frame wire at )
        ? <= n 0 { break } {}
        ( pgw_collect_feed c # i ( vec_at [u] wire at ) wire + at 5 + at n )
        = at + at n
    }
    ^ c
}

// A one-column binary result holding `cell` (type `oid`), for the decoders.
@ one_cell i oid ( Vec u ) cell → PgResult {
    : ( Vec u ) wire ( vec_new [u] )
    : ( Vec u ) rd ( vec_new [u] )
    ( pgw_put16 rd 1 )
    ( col_desc rd `c` oid 1 )
    ( backend wire 84 rd )
    : ( Vec u ) dr ( vec_new [u] )
    ( pgw_put16 dr 1 )
    ( pgw_put32 dr ( vec_len [u] cell ) )
    ( bytes_extend_bytes dr cell )
    ( backend wire 68 dr )
    : ( Vec u ) z ( vec_new [u] )
    ( vec_push [u] z # u 73 )
    ( backend wire 90 z )
    : PgCollect c ( collect wire )
    ^ . c res
}

@ be ( Vec u ) v i x i n → v {
    : ~ i k - n 1
    ~ >= k 0 { ( vec_push [u] v # u & >> x * k 8 255 ) = k - k 1 }
}

@ cell_of i x i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ( be v x n )
    ^ v
}

@ render i oid ( Vec u ) cell → String {
    ^ ( pgw_render oid ( slice_from_vec [u] cell ) )
}

// A cell, with NULL and an error both F (a row that is not there too).
@ cell_i PgResult r i row i col → ?i {
    ? >= row . r nrows { ^ @ ?i { F 0 } } {}
    ^ ?? ( pg_get_i ( pg_row r row ) col ) { T o → o F _ → @ ?i { F 0 } }
}

@ cell_f PgResult r i row i col → ?f {
    ? >= row . r nrows { ^ @ ?f { F 0.0 } } {}
    ^ ?? ( pg_get_f ( pg_row r row ) col ) { T o → o F _ → @ ?f { F 0.0 } }
}

@ cell_b PgResult r i row i col → ?b {
    ? >= row . r nrows { ^ @ ?b { F F } } {}
    ^ ?? ( pg_get_b ( pg_row r row ) col ) { T o → o F _ → @ ?b { F F } }
}

@ cell_s PgResult r i row i col → ?String {
    ? >= row . r nrows { ^ @ ?String { F } } {}
    ^ ?? ( pg_get_s ( pg_row r row ) col ) { T o → o F _ → @ ?String { F } }
}

@ cell_bytes PgResult r i row i col → ?( Vec u ) {
    ? >= row . r nrows { ^ @ ?( Vec u ) { F } } {}
    ^ ?? ( pg_get_bytes ( pg_row r row ) col ) { T o → o F _ → @ ?( Vec u ) { F } }
}

@ cell_ts PgResult r i row i col → ?i {
    ? >= row . r nrows { ^ @ ?i { F 0 } } {}
    ^ ?? ( pg_get_ts ( pg_row r row ) col ) { T o → o F _ → @ ?i { F 0 } }
}

@ cell_date PgResult r i row i col → ?i {
    ? >= row . r nrows { ^ @ ?i { F 0 } } {}
    ^ ?? ( pg_get_date ( pg_row r row ) col ) { T o → o F _ → @ ?i { F 0 } }
}

@ null_at PgResult r i row i col → b { ^ ?? ( pg_is_null ( pg_row r row ) col ) { T x → x F _ → F } }

@ ts_is s text i want → v { ( ok text ( opt_i_is ( pgw_parse_timestamp ( slice_of_str text ) ) want ) ) }

@ no_ts s text → v { ( ok text ?? ( pgw_parse_timestamp ( slice_of_str text ) ) { T _ → F F → T } ) }

@ fl s text b want → v { ( ok text == want ?? ( pgw_parse_float ( slice_of_str text ) ) { T _ → T F → F } ) }

@ no_hex s text b uuid → b { ^ ?? ( pgw_parse_hex ( slice_of_str text ) uuid ) { T _ → F F → T } }

// An interval read as its three parts, `want` with a slash between them.
@ iv s text s want → v {
    : ?PgInterval got ( pgw_parse_interval ( slice_of_str text ) )
    ?? got {
        T v → {
            : String t ( string_new )
            ( string_push_int t . v months ) ( string_push_char t 47 )
            ( string_push_int t . v days ) ( string_push_char t 47 )
            ( string_push_int t . v us )
            ( ok text ( str_is t want ) )
        }
        F → { ( ok text ! != 0 ( nurl_str_len want ) ) }
    }
}

// What an array came to: its dimensions, then each element in < >.
@ arr s text i elem → String {
    : String t ( string_new )
    : ?PgArray got ( pgw_parse_array ( slice_of_str text ) elem )
    ?? got {
        T a → {
            : ~ i k 0
            ~ < k ( pg_array_ndims a ) { ( string_push_int t ( pg_array_dim a k ) ) ( string_push_char t 32 ) = k + k 1 }
            : PgRow e ( pg_elems a )
            = k 0
            ~ < k ( pg_array_len a ) {
                ?? ( pg_get_s e k ) { T o → { ?? o { T x → { ( string_push_char t 60 ) ( string_append t x ) ( string_push_char t 62 ) } F → { ( string_push_str t `null` ) } } } F _ → { ( string_push_str t `error` ) } }
                = k + k 1
            }
        }
        F → { ( string_push_str t `none` ) }
    }
    ^ t
}

@ arrs s text s want → v { ( ok text ( str_is ( arr text PG_TEXT ) want ) ) }

@ no_array ( Slice u ) b → b {
    : ?PgArray got ( pgw_parse_array b PG_TEXT )
    ^ ?? got { T _ → F F → T }
}

// Random text of the bytes that mean something in an array: whatever comes
// out has as many elements as its dimensions say, each inside its data.
@ array_noise → b {
    : Rng g ( rng_seed 77 )
    : ( Slice u ) abc ( slice_of_str `{{{}}},,,""\\N[]:=1a NULL` )
    : ~ i read 0
    : ~ i k 0
    ~ < k 60000 {
        : ( Vec u ) t ( vec_new [u] )
        ( vec_push [u] t # u 123 )
        : i n ( rng_below g 14 )
        : ~ i j 0
        ~ < j n { ( vec_push [u] t # u ( slice_byte abc ( rng_below g ( slice_len [u] abc ) ) ) ) = j + j 1 }
        ( vec_push [u] t # u 125 )
        : ?PgArray got ( pgw_parse_array ( slice_from_vec [u] t ) PG_TEXT )
        ?? got {
            T a → {
                : ~ i want ? == ( pg_array_ndims a ) 0 0 1
                = j 0
                ~ < j ( pg_array_ndims a ) { = want * want ( pg_array_dim a j ) = j + j 1 }
                ? != want ( pg_array_len a ) { ^ F } {}
                : PgRow e ( pg_elems a )
                = j 0
                ~ < j want { ?? ( pg_get_s e j ) { T _ → {} F _ → { ^ F } } = j + j 1 }
                = read + read 1
            }
            F → {}
        }
        = k + k 1
    }
    ^ & > read 500 < read 59000
}

@ main → i {
    // ── frontend messages ──
    : ( Vec u ) q ( vec_new [u] )
    ( pgw_query q `select 1` )
    ( ok `Query` ( bytes_are q `81 0 0 0 13 115 101 108 101 99 116 32 49 0` ) )

    : ( Vec u ) p ( vec_new [u] )
    ( pgw_parse p `s1` `select $1` )
    ( ok `Parse (no OIDs)` ( bytes_are p `80 0 0 0 19 115 49 0 115 101 108 101 99 116 32 36 49 0 0 0` ) )

    : ( Vec u ) d ( vec_new [u] )
    ( pgw_describe d 83 `s1` )
    ( pgw_sync d )
    ( pgw_execute d `` 0 )
    ( pgw_close d 83 `s1` )
    ( ok `Describe Sync Execute Close` ( bytes_are d `68 0 0 0 8 83 115 49 0 83 0 0 0 4 69 0 0 0 9 0 0 0 0 0 67 0 0 0 8 83 115 49 0` ) )

    // Bind: int4 42 binary, text `hi`, NULL, float8 1.5 binary, bool T
    // binary, 7 into a numeric as text; results all binary.
    : ( Vec PgVal ) ps ( vec_new [PgVal] )
    ( vec_push [PgVal] ps @ PgVal { PgInt 42 } )
    ( vec_push [PgVal] ps @ PgVal { PgText ( string_from `hi` ) } )
    ( vec_push [PgVal] ps @ PgVal { PgNull } )
    ( vec_push [PgVal] ps @ PgVal { PgFloat 1.5 } )
    ( vec_push [PgVal] ps @ PgVal { PgBool T } )
    ( vec_push [PgVal] ps @ PgVal { PgInt 7 } )
    : ( Vec i ) oids ( vec_new [i] )
    ( vec_push [i] oids PG_INT4 ) ( vec_push [i] oids PG_TEXT ) ( vec_push [i] oids PG_INT8 )
    ( vec_push [i] oids PG_FLOAT8 ) ( vec_push [i] oids PG_BOOL ) ( vec_push [i] oids PG_NUMERIC )
    : ( Vec i ) rf ( vec_new [i] )
    ( vec_push [i] rf 1 )
    : ( Vec u ) bd ( vec_new [u] )
    ( pgw_bind_vec bd `` `s1` ps oids rf )
    ( ok `Bind typed parameters` ( bytes_are bd `66 0 0 0 68 0 115 49 0 0 6 0 1 0 0 0 0 0 1 0 1 0 0 0 6 0 0 0 4 0 0 0 42 0 0 0 2 104 105 255 255 255 255 0 0 0 8 63 248 0 0 0 0 0 0 0 0 0 1 1 0 0 0 1 55 0 1 0 1` ) )

    : ( Vec u ) bl ( vec_new [u] )
    ( pgw_bind bl `` `s1` @ PgArgs { PgArgList [PgVal | ( pg_i 42 ) ( pg_s `hi` ) ( pg_null ) ( pg_f 1.5 ) ( pg_b T ) ( pg_i 7 )] } oids rf )
    ( ok `Bind of a slice literal: the same bytes` ( slice_bytes_eq ( slice_from_vec [u] bl ) ( slice_from_vec [u] bd ) ) )

    // The format a value takes, per inferred type.
    ( ok `int into int2 in range: binary` == ( pgw_param_fmt @ PgVal { PgInt 300 } PG_INT2 ) 1 )
    ( ok `int into int2 out of range: text (the server says why)` == ( pgw_param_fmt @ PgVal { PgInt 70000 } PG_INT2 ) 0 )
    ( ok `int into numeric: text` == ( pgw_param_fmt @ PgVal { PgInt 1 } PG_NUMERIC ) 0 )
    ( ok `text into anything: text` == ( pgw_param_fmt @ PgVal { PgText ( string_from `x` ) } PG_INT4 ) 0 )
    ( ok `16 bytes into uuid: binary` == ( pgw_param_fmt @ PgVal { PgBytes ( vec_zeroed [u] 16 ) } PG_UUID ) 1 )
    ( ok `timestamp before what the binary form holds: text` & == ( pgw_param_fmt @ PgVal { PgTimestamp -9222425352054775808 } PG_TIMESTAMP ) 0 == ( pgw_param_fmt @ PgVal { PgTimestamp -9222425352054775807 } PG_TIMESTAMP ) 1 )
    : ( Vec u ) early ( vec_new [u] )
    ( pgw_put_param early @ PgVal { PgTimestamp - -9223372036854775807 1 } PG_TIMESTAMPTZ )
    ( ok `…and it is the right one` ( slice_bytes_eq ( slice_window [u] ( slice_from_vec [u] early ) 4 - ( vec_len [u] early ) 4 ) ( slice_of_str `290309-12-21 19:59:05.224192+00 BC` ) ) )
    ( ok `the last date that a time holds: binary, the next: text` & & == ( pgw_param_fmt @ PgVal { PgDate 106762948 } PG_TIMESTAMP ) 1 == ( pgw_param_fmt @ PgVal { PgDate 106762949 } PG_TIMESTAMPTZ ) 0 == ( pgw_param_fmt @ PgVal { PgDate 106762949 } PG_DATE ) 1 )
    ( ok `the first date that a time holds: binary, the one before: text` & == ( pgw_param_fmt @ PgVal { PgDate -106741034 } PG_TIMESTAMP ) 1 == ( pgw_param_fmt @ PgVal { PgDate -106741035 } PG_TIMESTAMP ) 0 )
    ( ok `date past what a date holds: text` == ( pgw_param_fmt @ PgVal { PgDate 4294967296 } PG_DATE ) 0 )
    ( ok `timestamp into timestamptz: binary` == ( pgw_param_fmt @ PgVal { PgTimestamp 0 } PG_TIMESTAMPTZ ) 1 )
    : ( Vec u ) tsv ( vec_new [u] )
    ( pgw_put_param tsv @ PgVal { PgTimestamp 946684800000001 } PG_TIMESTAMPTZ )
    ( ok `timestamp binary is microseconds since 2000` ( bytes_are tsv `0 0 0 8 0 0 0 0 0 0 0 1` ) )
    : ( Vec u ) dv ( vec_new [u] )
    ( pgw_put_param dv @ PgVal { PgDate 10958 } PG_DATE )
    ( ok `date binary is days since 2000` ( bytes_are dv `0 0 0 4 0 0 0 1` ) )
    : ( Vec u ) tt ( vec_new [u] )
    ( pgw_put_param tt @ PgVal { PgTimestamp 1709210096500000 } PG_TEXT )
    ( ok `timestamp into text: its text form, in UTC` ( bytes_are tt `0 0 0 24 50 48 50 52 45 48 50 45 50 57 32 49 50 58 51 52 58 53 54 46 53 43 48 48` ) )

    // ── framing ──
    : ( Vec u ) fr ( vec_new [u] )
    ( vec_push [u] fr # u 90 ) ( pgw_put32 fr 5 )
    ( ok `frame: not whole yet` == ( pgw_frame fr 0 ) 0 )
    ( vec_push [u] fr # u 73 )
    ( ok `frame: whole` == ( pgw_frame fr 0 ) 6 )
    : ( Vec u ) bad ( vec_new [u] )
    ( vec_push [u] bad # u 90 ) ( pgw_put32 bad 2 ) ( vec_push [u] bad # u 0 )
    ( ok `frame: a length below 4 is the stream lost` == ( pgw_frame bad 0 ) -1 )

    // ── an answer: two columns, a NULL, the tag, the status ──
    : ( Vec u ) w ( vec_new [u] )
    : ( Vec u ) rd ( vec_new [u] )
    ( pgw_put16 rd 2 )
    ( col_desc rd `id` PG_INT4 1 )
    ( col_desc rd `name` PG_TEXT 0 )
    ( backend w 84 rd )
    : ( Vec u ) r1 ( vec_new [u] )
    ( pgw_put16 r1 2 ) ( pgw_put32 r1 4 ) ( be r1 -7 4 ) ( pgw_put32 r1 3 ) ( pgw_put_raw r1 `ann` )
    ( backend w 68 r1 )
    : ( Vec u ) r2 ( vec_new [u] )
    ( pgw_put16 r2 2 ) ( pgw_put32 r2 4 ) ( be r2 1000000 4 ) ( pgw_put32 r2 -1 )
    ( backend w 68 r2 )
    : ( Vec u ) cc ( vec_new [u] )
    ( pgw_put_cstr cc `SELECT 2` )
    ( backend w 67 cc )
    : ( Vec u ) zz ( vec_new [u] )
    ( vec_push [u] zz # u 84 )
    ( backend w 90 zz )
    : PgCollect col ( collect w )
    : PgResult res . col res
    ( ok `collect: done` . col done )
    ( ok `collect: rc 0` == . col rc 0 )
    ( ok `collect: in a transaction` == . col txn 84 )
    ( ok `collect: 2 rows 2 cols` & == ( pg_result_nrows res ) 2 == ( pg_result_ncols res ) 2 )
    ( ok `collect: column names` & ( str_is ( pg_result_col res 0 ) `id` ) ( str_is ( pg_result_col res 1 ) `name` ) )
    ( ok `collect: column type` == ( pg_result_col_type res 0 ) PG_INT4 )
    ( ok `collect: column by name` ( opt_i_is ( pg_result_col_index res `name` ) 1 ) )
    ( ok `row_i binary negative` ( opt_i_is ( cell_i res 0 0 ) -7 ) )
    ( ok `row_i binary` ( opt_i_is ( cell_i res 1 0 ) 1000000 ) )
    ( ok `row_s text` ( opt_str_is ( cell_s res 0 1 ) `ann` ) )
    ( ok `row_s of a binary int renders it` ( opt_str_is ( cell_s res 0 0 ) `-7` ) )
    ( ok `NULL is F` ?? ( cell_s res 1 1 ) { T _ → F F → T } )
    ( ok `is_null` & ( null_at res 1 1 ) ! ( null_at res 0 1 ) )
    ( ok `text that is no integer is F` ?? ( cell_i res 0 1 ) { T _ → F F → T } )
    ( ok `outside the table is F` ?? ( cell_i res 5 0 ) { T _ → F F → T } )
    ( ok `tag` ( str_is ( pg_result_tag res ) `SELECT 2` ) )
    ( ok `affected` == ( pg_result_affected res ) 2 )

    // A script's later result set replaces the earlier one.
    : ( Vec u ) w2 ( vec_new [u] )
    : ( Vec u ) rda ( vec_new [u] )
    ( pgw_put16 rda 1 ) ( col_desc rda `a` PG_TEXT 0 )
    ( backend w2 84 rda )
    : ( Vec u ) da ( vec_new [u] )
    ( pgw_put16 da 1 ) ( pgw_put32 da 1 ) ( pgw_put_raw da `x` )
    ( backend w2 68 da )
    ( backend w2 68 da )
    : ( Vec u ) rdb ( vec_new [u] )
    ( pgw_put16 rdb 1 ) ( col_desc rdb `b` PG_TEXT 0 )
    ( backend w2 84 rdb )
    ( backend w2 68 da )
    ( backend w2 90 zz )
    : PgCollect c2 ( collect w2 )
    ( ok `script: the last result set` & == ( pg_result_nrows . c2 res ) 1 ( str_is ( pg_result_col . c2 res 0 ) `b` ) )

    // A row of the wrong width is the stream out of step.
    : ( Vec u ) w3 ( vec_new [u] )
    ( backend w3 84 rda )
    ( backend w3 68 r1 )
    ( backend w3 90 zz )
    : PgCollect c3 ( collect w3 )
    ( ok `row of another width: rc 1` == . c3 rc 1 )

    // ErrorResponse, then ReadyForQuery.
    : ( Vec u ) w4 ( vec_new [u] )
    : ( Vec u ) er ( vec_new [u] )
    ( vec_push [u] er # u 83 ) ( pgw_put_cstr er `ERROR` )
    ( vec_push [u] er # u 86 ) ( pgw_put_cstr er `ERROR` )
    ( vec_push [u] er # u 67 ) ( pgw_put_cstr er `42P01` )
    ( vec_push [u] er # u 77 ) ( pgw_put_cstr er `relation "nope" does not exist` )
    ( vec_push [u] er # u 72 ) ( pgw_put_cstr er `check the name` )
    ( vec_push [u] er # u 0 )
    ( backend w4 69 er )
    : ( Vec u ) zi ( vec_new [u] )
    ( vec_push [u] zi # u 69 )
    ( backend w4 90 zi )
    : PgCollect c4 ( collect w4 )
    ( ok `error: rc 3` == . c4 rc 3 )
    ( ok `error: failed transaction` == . c4 txn 69 )
    ?? . c4 err {
        T e → {
            ( ok `error: SQLSTATE` ( str_is . e code `42P01` ) )
            ( ok `error: hint` ( str_is . e hint `check the name` ) )
            ( ok `error: one line` ( str_is ( pg_err_text ( pg_error_server e ) ) `[42P01] relation "nope" does not exist` ) )
        }
        F → { ( ok `error: the notice is there` F ) }
    }

    // ParameterDescription + RowDescription answer a Describe.
    : ( Vec u ) w5 ( vec_new [u] )
    : ( Vec u ) one ( vec_new [u] )
    ( backend w5 49 one )
    : ( Vec u ) pd ( vec_new [u] )
    ( pgw_put16 pd 2 ) ( pgw_put32 pd PG_INT8 ) ( pgw_put32 pd PG_TEXT )
    ( backend w5 116 pd )
    ( backend w5 110 one )
    ( backend w5 90 zz )
    : PgCollect c5 ( collect w5 )
    ( ok `describe: parameter types` ?? . c5 param_oids { T po → & == ( vec_len [i] po ) 2 == ( vec_at [i] po 0 ) PG_INT8 F → F } )
    ( ok `describe: NoData` & . c5 described == ( pg_result_ncols . c5 res ) 0 )

    // ── binary decoders and renderers ──
    : PgResult rs ( one_cell PG_INT2 ( cell_of 65535 2 ) )
    ( ok `int2 -1` ( opt_i_is ( cell_i rs 0 0 ) -1 ) )
    : PgResult r8 ( one_cell PG_INT8 ( cell_of -9223372036854775807 8 ) )
    ( ok `int8 near min` ( opt_i_is ( cell_i r8 0 0 ) -9223372036854775807 ) )
    : PgResult rf8 ( one_cell PG_FLOAT8 ( cell_of 4609434218613702656 8 ) )
    ( ok `float8 1.5` ?? ( cell_f rf8 0 0 ) { T x → == x 1.5 F → F } )
    ( ok `float8 renders` ( opt_str_is ( cell_s rf8 0 0 ) `1.5` ) )
    : PgResult rf4 ( one_cell PG_FLOAT4 ( cell_of 1036831949 4 ) )
    ( ok `float4 0.1 renders shortest` ( opt_str_is ( cell_s rf4 0 0 ) `0.1` ) )
    ( ok `float4 0.1 as f` ?? ( cell_f rf4 0 0 ) { T x → & > x 0.0999999 < x 0.1000001 F → F } )
    ( ok `float8 NaN` ( str_is ( render PG_FLOAT8 ( cell_of 9221120237041090560 8 ) ) `NaN` ) )
    ( ok `float8 -Infinity` ( str_is ( render PG_FLOAT8 ( cell_of -4503599627370496 8 ) ) `-Infinity` ) )
    : PgResult rb ( one_cell PG_BOOL ( cell_of 1 1 ) )
    ( ok `bool` ?? ( cell_b rb 0 0 ) { T x → x F → F } )
    ( ok `bool renders t` ( opt_str_is ( cell_s rb 0 0 ) `t` ) )
    : ( Vec u ) uu ( vec_new [u] )
    ( be uu 81985529216486895 8 ) ( be uu -81985529216486896 8 )
    ( ok `uuid renders` ( str_is ( render PG_UUID uu ) `01234567-89ab-cdef-fedc-ba9876543210` ) )
    // 2024-02-29 12:34:56.5 = 762525296500000 µs after 2000-01-01.
    ( ok `timestamp renders` ( str_is ( render PG_TIMESTAMP ( cell_of 762525296500000 8 ) ) `2024-02-29 12:34:56.5` ) )
    ( ok `timestamptz renders in UTC` ( str_is ( render PG_TIMESTAMPTZ ( cell_of 0 8 ) ) `2000-01-01 00:00:00+00` ) )
    ( ok `timestamp in a year of five and of six digits` & ( str_is ( render PG_TIMESTAMP ( cell_of 252455616000000000 8 ) ) `10000-01-01 00:00:00` ) ( str_is ( render PG_TIMESTAMP ( cell_of 9223371331199999999 8 ) ) `294276-12-31 23:59:59.999999` ) )
    ( ok `date in a year of seven digits` ( str_is ( render PG_DATE ( cell_of 2145031948 4 ) ) `5874897-12-31` ) )
    ( ok `timestamp before 2000` ( str_is ( render PG_TIMESTAMP ( cell_of -1 8 ) ) `1999-12-31 23:59:59.999999` ) )
    ( ok `timestamp infinity` ( str_is ( render PG_TIMESTAMP ( cell_of 9223372036854775807 8 ) ) `infinity` ) )
    : PgResult rts ( one_cell PG_TIMESTAMPTZ ( cell_of 762525296500000 8 ) )
    ( ok `row_ts is unix microseconds` ( opt_i_is ( cell_ts rts 0 0 ) 1709210096500000 ) )
    ( ok `row_date of a timestamp` ( opt_i_is ( cell_date rts 0 0 ) 19782 ) )
    ( ok `date renders` ( str_is ( render PG_DATE ( cell_of 8825 4 ) ) `2024-02-29` ) )
    ( ok `date BC` ( str_is ( render PG_DATE ( cell_of -730120 4 ) ) `0001-12-31 BC` ) )
    : PgResult rdt ( one_cell PG_DATE ( cell_of 8825 4 ) )
    ( ok `row_date is unix days` ( opt_i_is ( cell_date rdt 0 0 ) 19782 ) )
    ( ok `time renders` ( str_is ( render PG_TIME ( cell_of 45296000001 8 ) ) `12:34:56.000001` ) )
    : ( Vec u ) by ( vec_new [u] )
    ( vec_push [u] by # u 0 ) ( vec_push [u] by # u 171 ) ( vec_push [u] by # u 255 )
    ( ok `bytea renders` ( str_is ( render PG_BYTEA by ) `\\x00abff` ) )
    : PgResult rby ( one_cell PG_BYTEA by )
    ( ok `row_bytes binary` ?? ( cell_bytes rby 0 0 ) { T v → ( bytes_are v `0 171 255` ) F → F } )

    // ── text forms ──
    ( ok `parse_int` ( opt_i_is ( pgw_parse_int ( slice_of_str `-42` ) ) -42 ) )
    ( ok `parse_int: the largest` ( opt_i_is ( pgw_parse_int ( slice_of_str `+9223372036854775807` ) ) 9223372036854775807 ) )
    ( ok `parse_int: the smallest` ( opt_i_is ( pgw_parse_int ( slice_of_str `-9223372036854775808` ) ) - -9223372036854775807 1 ) )
    ( ok `parse_int: leading zeros` ( opt_i_is ( pgw_parse_int ( slice_of_str `000000000000000000000000007` ) ) 7 ) )
    ( ok `parse_int rejects 2^63` ?? ( pgw_parse_int ( slice_of_str `9223372036854775808` ) ) { T _ → F F → T } )
    ( ok `parse_int rejects -2^63 - 1` ?? ( pgw_parse_int ( slice_of_str `-9223372036854775809` ) ) { T _ → F F → T } )
    ( ok `parse_int rejects 2^64 + 1` ?? ( pgw_parse_int ( slice_of_str `18446744073709551617` ) ) { T _ → F F → T } )
    ( ok `parse_int rejects 12a` ?? ( pgw_parse_int ( slice_of_str `12a` ) ) { T _ → F F → T } )
    ( ok `parse_int rejects a bare sign` ?? ( pgw_parse_int ( slice_of_str `-` ) ) { T _ → F F → T } )
    ( ok `parse_float` ?? ( pgw_parse_float ( slice_of_str `2.5e3` ) ) { T x → == x 2500.0 F → F } )
    ( ok `parse_float Infinity` ?? ( pgw_parse_float ( slice_of_str `-Infinity` ) ) { T x → < x -1.0e308 F → F } )
    ( ok `parse_float rejects 1.2.x` ?? ( pgw_parse_float ( slice_of_str `1x` ) ) { T _ → F F → T } )
    ( ok `parse_timestamp` ( opt_i_is ( pgw_parse_timestamp ( slice_of_str `2024-02-29 12:34:56.5` ) ) 1709210096500000 ) )
    ( ok `parse_timestamp with offset` ( opt_i_is ( pgw_parse_timestamp ( slice_of_str `2024-02-29 14:34:56.5+02` ) ) 1709210096500000 ) )
    ( ts_is `2024-01-01 00:00:00+15:59:59` 1704009601000000 )
    ( no_ts `2024-01-01 00:00:00+16` )
    ( no_ts `2024-01-01 00:00:00-99` )
    ( ok `parse_timestamp date only` ( opt_i_is ( pgw_parse_timestamp ( slice_of_str `1970-01-02` ) ) 86400000000 ) )
    ( ok `parse_timestamp rejects garbage` ?? ( pgw_parse_timestamp ( slice_of_str `2024/02/29` ) ) { T _ → F F → T } )
    ( ok `float text` ( str_is ( pgw_float_text 0.25 ) `0.25` ) )
    ( ok `civil round trip` == ( pgw_days_from_civil 2024 2 29 ) 8825 )

    // ── text that is almost a value ──
    ( ts_is `1970-01-01` 0 ) ( ts_is `1970-01-01 00:00:01` 1000000 ) ( ts_is `1969-12-31 23:59:59.999999` -1 )
    ( ts_is `2024-02-29 12:34:56.5+00` 1709210096500000 ) ( ts_is `2024-02-29T14:34:56.5+02:00` 1709210096500000 )
    ( ts_is `2024-02-29 12:34Z` 1709210040000000 ) ( ts_is `1900-01-01 00:00:00+01:39:49` -2208994789000000 )
    ( ts_is `10000-01-01` 253402300800000000 ) ( ts_is `0001-01-01 BC` -62167219200000000 ) ( ts_is `0044-03-15 BC` -63517824000000000 )
    // The last and the first microsecond that 64 bits hold, and beyond them.
    ( ts_is `294247-01-10 04:00:54.775807` 9223372036854775807 ) ( ts_is `294247-01-10 05:00:54.775807+01` 9223372036854775807 )
    ( no_ts `294247-01-10 04:00:54.775808` ) ( no_ts `294247-01-09 23:59:59-15` ) ( no_ts `294247-01-11` )
    ( ts_is `290309-12-22 00:00:00 BC` -9223372022400000000 ) ( no_ts `290309-12-22 00:00:00+15 BC` )
    ( ts_is `290309-12-22 00:00:05.224192+04:01 BC` - -9223372036854775807 1 ) ( no_ts `290309-12-22 00:00:05.224191+04:01 BC` )
    ( ts_is `290309-12-21 19:59:05.224192 BC` - -9223372036854775807 1 ) ( no_ts `290309-12-21 19:59:05.224191 BC` ) ( ts_is `290309-12-21 23:59:59.999999 BC` -9223372022400000001 )
    ( no_ts `290309-12-21 BC` ) ( no_ts `290309-12-20 23:59:59-15 BC` ) ( ts_is `1969-12-31` -86400000000 ) ( ts_is `1969-12-31 23:00:00-02` 3600000000 )
    : PgResult last ( one_cell PG_DATE ( cell_of 106741034 4 ) )
    ( ok `date: the last one with a time` ( opt_i_is ( cell_ts last 0 0 ) 9223372022400000000 ) )
    : PgResult past ( one_cell PG_DATE ( cell_of 106741035 4 ) )
    ( ok `date: the next has none` ?? ( pg_get_ts ( pg_row past 0 ) 0 ) { T _ → F F _ → T } )
    ( no_ts `` ) ( no_ts `infinity` ) ( no_ts `-infinity` ) ( no_ts `2023-02-29` ) ( no_ts `2024-13-01` ) ( no_ts `2024-00-01` )
    ( no_ts `2024-04-31` ) ( no_ts `0000-01-01` ) ( no_ts `2024-01-01 ` ) ( no_ts `2024-01-01 24:00` ) ( no_ts `2024-01-01 12` )
    ( no_ts `2024-01-01 12:60` ) ( no_ts `2024-01-01 12:00:61` ) ( no_ts `2024-01-01 12:00:00.` ) ( no_ts `2024-01-01 12:00:00.1234567` )
    ( no_ts `2024-01-01 12:00:00 CET` ) ( no_ts `2024-01-01 12:00:00+` ) ( no_ts `2024-01-01 12:00:00+2` ) ( no_ts `2024-01-01x` )
    ( no_ts `01/02/2024` ) ( no_ts `294277-01-01` ) ( no_ts `2024-1-1` ) ( no_ts `2024-01-01 12:00:00+02:0` )
    ( fl `1.5` T ) ( fl `-.5` T ) ( fl `5.` T ) ( fl `1e10` T ) ( fl `1E-3` T ) ( fl `NaN` T ) ( fl `Infinity` T ) ( fl `-Infinity` T )
    ( fl `` F ) ( fl `-` F ) ( fl `.` F ) ( fl `1-2` F ) ( fl `1e` F ) ( fl `1e+` F ) ( fl `1.2.3` F ) ( fl `1 ` F ) ( fl `-NaN` F )
    ( fl `Inf1` F ) ( fl `1,5` F ) ( fl `1e999` F ) ( fl `-1e999` F ) ( fl `0x10` F )
    ( ok `hex: a bytea` ?? ( pgw_parse_hex ( slice_of_str `\\x00abFF` ) F ) { T v → ( bytes_are v `0 171 255` ) F → F } )
    ( iv `00:00:00` `0/0/0` ) ( iv `1 year 2 mons -3 days +04:05:06.789` `14/-3/14706789000` ) ( iv `1 day` `0/1/0` )
    ( iv `-1 years -1 mons` `-13/0/0` ) ( iv `-00:00:00.000001` `0/0/-1` ) ( iv `2562047788:00:54.775807` `0/0/9223372036854775807` )
    ( iv `-2562047788:00:54.775808` `0/0/-9223372036854775808` ) ( iv `2562047788:00:54.775808` `` ) ( iv `2562047789:00:00` `` )
    ( iv `` `` ) ( iv `1` `` ) ( iv `1 ` `` ) ( iv `1 day ` `` ) ( iv `1 week` `` ) ( iv `1 dayss` `` ) ( iv `1 mon 1 year` `` ) ( iv `1 day 2 days` `` )
    ( iv `01:02` `` ) ( iv `01:60:00` `` ) ( iv `01:02:03.` `` ) ( iv `01:02:03.1234567` `` ) ( iv `01:02:03 1 day` `` ) ( iv `1-2 3 4:05:06` `` )
    ( iv `P1Y2M` `` ) ( iv `infinity` `` ) ( iv `1234567890123 days` `` )

    ( arrs `{}` `` ) ( arrs `{a}` `1 <a>` ) ( arrs `{a,NULL,"NULL","",b c}` `5 <a>null<NULL><><b c>` ) ( arrs `{{1,2},{3,4},{5,6}}` `3 2 <1><2><3><4><5><6>` )
    ( arrs `{"a\\"b","\\\\","{,}"}` `3 <a"b><\\><{,}>` ) ( arrs `[-1:0]={x,y}` `2 <x><y>` ) ( arrs `{{{{{{1}}}}}}` `1 1 1 1 1 1 <1>` )
    ( arrs `` `none` ) ( arrs `{` `none` ) ( arrs `}` `none` ) ( arrs `{a` `none` ) ( arrs `{a,}` `none` ) ( arrs `{,a}` `none` ) ( arrs `{a}}` `none` ) ( arrs `{a}x` `none` )
    ( arrs `{{1,2},{3}}` `none` ) ( arrs `{{1},2}` `none` ) ( arrs `{1,{2}}` `none` ) ( arrs `{{}}` `none` ) ( arrs `{"a}` `none` ) ( arrs `{"a"b}` `none` ) ( arrs `{a"b"}` `none` )
    ( arrs `{"a\\` `none` ) ( arrs `[0:1]` `none` ) ( arrs `[x]={1}` `none` ) ( arrs `{{{{{{{1}}}}}}}` `none` ) ( arrs `abc` `none` ) ( arrs `{{1,2},{3,4}` `none` )
    : ( Vec PgVal ) of_all ( vec_new [PgVal] )
    ( vec_push [PgVal] of_all @ PgVal { PgBytes ( vec_zeroed [u] 2 ) } )
    ( vec_push [PgVal] of_all @ PgVal { PgDate 0 } )
    : String known ( string_new )
    ( pgw_push_array known of_all PG_UUIDS ) ( pgw_push_array known of_all PG_TIMESTAMPTZS )
    ( ok `array: sent as its type reads it` ( str_is known `{"0000","1970-01-01"}{"\\\\x0000","1970-01-01 00:00:00+00"}` ) )
    // A server that says 8 bytes of a date, or none: an error, no more.
    : ( Vec PgCol ) date ( vec_new [PgCol] )
    ( vec_push [PgCol] date @ PgCol { ( string_from `d` ) PG_DATE 1 } )
    : ( Vec u ) few ( vec_zeroed [u] 3 )
    : ( Vec i ) at ( vec_new [i] )
    ( vec_push [i] at 0 ) ( vec_push [i] at 3 )
    : PgRow short @ PgRow { ( slice_from_vec [u] few ) ( slice_from_vec [i] at ) ( slice_from_vec [PgCol] date ) F }
    ( ok `infinity: a date of three bytes` ?? ( pg_infinity short 0 ) { T _ → F F _ → T } )
    ( ok `array: a multirange is none` ( str_is ( arr `{[1,5),[7,9)}` 0 ) `none` ) )
    : ( Slice u ) whole ( slice_of_str `[2:3][1:2]={{a,"b\\"c"},{NULL,"d,e"}}` )
    : ~ i cut 0
    : ~ b none T
    ~ < cut ( slice_len [u] whole ) { = none & none ( no_array ( slice_window [u] whole 0 cut ) ) = cut + cut 1 }
    ( ok `array: cut off anywhere it is none` & none ! ( no_array whole ) )
    ( ok `array: noise` ( array_noise ) )

    ( ok `hex: none at all` ?? ( pgw_parse_hex ( slice_of_str `\\x` ) F ) { T v → == ( vec_len [u] v ) 0 F → F } )
    ( ok `hex: half a byte, a wrong digit, the escape format` & & ( no_hex `\\x0` F ) ( no_hex `\\x0g` F ) ( no_hex `abc` F ) )
    ( ok `hex: a uuid` ?? ( pgw_parse_hex ( slice_of_str `00000000-0000-0000-0000-0000000000ff` ) T ) { T v → & == ( vec_len [u] v ) 16 == # i ( vec_at [u] v 15 ) 255 F → F } )
    ( ok `hex: a uuid without its dashes, or with one astray` & ( no_hex `000000000000000000000000000000ff` T ) ( no_hex `0000000-00000-0000-0000-0000000000ff` T ) )

    ? > g_fail 0 {
        ( nurl_print ( nurl_str_int g_fail ) ) ( nurl_print ` FAILED\n` )
        ^ 1
    } {}
    ( nurl_print `all passed\n` )
    ^ 0
}
