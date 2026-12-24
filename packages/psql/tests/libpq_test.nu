// packages/psql/tests/libpq_test.nu — the client's messages against libpq's.
//
// tests/libpq_frames.txt holds what libpq 18 sent for a set of calls, what the
// server answered, and the cells libpq read from that
// (tools/capture_libpq.py). The same calls in this package's words have to make
// the same bytes, and the same answers the same cells. Runs from the package's
// directory.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ nibble i c → i { ^ ? >= c 97 - c 87 - c 48 }

@ unhex ( Slice u ) b → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : ~ i k 0
    ~ < + k 1 ( slice_len [u] b ) {
        ( vec_push [u] out # u + * 16 ( nibble ( slice_byte b k ) ) ( nibble ( slice_byte b + k 1 ) ) )
        = k + k 2
    }
    ^ out
}

// The bytes of the line `way name …`.
@ kept String all s way s name → ( Vec u ) {
    : String head ( string_from way )
    ( string_push_str head ` ` ) ( string_push_str head name ) ( string_push_str head ` ` )
    : ( Vec String ) lines ( string_split all `\n` )
    ~ l lines {
        ? ( string_starts_with l ( string_data head ) ) {
            ^ ( unhex ( slice_window [u] ( string_bytes l ) ( string_len head ) - ( string_len l ) ( string_len head ) ) )
        } {}
    }
    ( ok name F )
    ^ ( vec_new [u] )
}

@ equal ( Vec u ) a ( Vec u ) b2 → b { ^ ( slice_bytes_eq ( slice_from_vec [u] a ) ( slice_from_vec [u] b2 ) ) }

@ same String all s name ( Vec u ) ours → v {
    : ( Vec u ) theirs ( kept all `>` name )
    ( ok name & > ( vec_len [u] ours ) 0 ( equal ours theirs ) )
}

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

// Every cell libpq read from the answer to `name` is the one read here.
@ cells String all s name i want → v {
    : ( Vec u ) wire ( kept all `<` name )
    : PgCollect c ( collect wire )
    : ( Vec String ) lines ( string_split all `\n` )
    : ~ i n 0
    : ~ b good & . c done == . c rc 0
    ~ l lines {
        : ( Vec String ) part ( string_split l ` ` )
        ? & == ( vec_len [String] part ) 6 & ( string_eq_str ( vec_at [String] part 0 ) `=` ) ( string_eq_str ( vec_at [String] part 1 ) name ) {
            : i row ( num part 2 )
            : i col ( num part 3 )
            : String hex ( vec_at [String] part 5 )
            : b null ( string_eq_str hex `-` )
            : PgRow w ( pg_row . c res row )
            : b is_null ?? ( pg_is_null w col ) { T x → x F _ → { = good F T } }
            ? & ( string_eq_str ( vec_at [String] part 4 ) ( nurl_str_int . ( vec_at [PgCol] ( _pg_cols . c res ) col ) oid ) ) == null is_null {} { = good F }
            ? null {} {
                : ( Vec u ) cell ? ( string_eq_str hex `''` ) ( vec_new [u] ) ( unhex ( string_bytes hex ) )
                ? ( slice_bytes_eq ( _pg_cell w col ) ( slice_from_vec [u] cell ) ) {} { = good F }
            }
            = n + n 1
        } {}
    }
    ( ok name & good == n want )
}

@ num ( Vec String ) part i k → i { ^ ?? ( string_to_int ( vec_at [String] part k ) ) { T x → x F _ → -1 } }

@ string_eq_str String a s b2 → b { ^ != 0 ( nurl_str_eq ( string_data a ) b2 ) }

@ sent_values → ( Vec PgVal ) {
    : ( Vec PgVal ) v ( vec_new [PgVal] )
    ( vec_push [PgVal] v ( pg_i -7 ) )
    ( vec_push [PgVal] v ( pg_i 1099511627776 ) )
    ( vec_push [PgVal] v ( pg_f -2.5 ) )
    ( vec_push [PgVal] v ( pg_s `naïve` ) )
    ( vec_push [PgVal] v ( pg_null ) )
    ^ v
}

@ oids [i xs → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ~ x xs { ( vec_push [i] v x ) } ^ v }

@ main → i {
    : String all ?? ( read_file `tests/libpq_frames.txt` ) { T x → x F _ → { ( nurl_print `FAIL tests/libpq_frames.txt is not here\n` ) ^ 1 } }
    : [i one [i | 1]
    : ( Vec i ) binary ( oids one )

    : ( Vec u ) query ( vec_new [u] )
    ( pgw_query query `SELECT 1 AS one, 'two' AS two, NULL AS three` )
    ( same all `query` query )
    : ( Vec u ) script ( vec_new [u] )
    ( pgw_query script `CREATE TEMP TABLE t (a int, b text); INSERT INTO t VALUES (1, 'x')` )
    ( same all `script` script )
    : ( Vec u ) parse ( vec_new [u] )
    ( pgw_parse parse `nurl_s0` `SELECT $1::int4, $2::int8, $3::float8, $4::text, $5::text` )
    ( pgw_sync parse )
    ( same all `parse` parse )
    : ( Vec u ) describe ( vec_new [u] )
    ( pgw_describe describe 83 `nurl_s0` )
    ( pgw_sync describe )
    ( same all `describe` describe )
    : ( Vec u ) bind ( vec_new [u] )
    : [i five [i | PG_INT4 PG_INT8 PG_FLOAT8 PG_TEXT PG_TEXT]
    : ( Vec i ) types ( oids five )
    ( pgw_bind_vec bind `` `nurl_s0` ( sent_values ) types binary )
    ( pgw_describe bind 80 `` )
    ( pgw_execute bind `` 0 )
    ( pgw_sync bind )
    ( same all `bind` bind )
    : ( Vec u ) close ( vec_new [u] )
    ( pgw_close close 83 `nurl_s0` )
    ( pgw_sync close )
    ( same all `close` close )
    : ( Vec u ) portal ( vec_new [u] )
    ( pgw_close portal 80 `nurl_p1` )
    ( pgw_sync portal )
    ( same all `close-portal` portal )
    : ( Vec u ) once ( vec_new [u] )
    : [i int_text [i | PG_INT4 PG_TEXT]
    : ( Vec i ) two ( oids int_text )
    : ( Vec PgVal ) pair ( vec_new [PgVal] )
    ( vec_push [PgVal] pair ( pg_i -7 ) )
    ( vec_push [PgVal] pair ( pg_s `naïve` ) )
    ( pgw_parse_typed once `SELECT $1, $2` two )
    ( pgw_bind_vec once `` `` pair two binary )
    ( pgw_describe once 80 `` )
    ( pgw_execute once `` 0 )
    ( pgw_sync once )
    ( same all `once` once )
    : ( Vec u ) done ( vec_new [u] )
    : i at ( pgw_begin done 100 )
    ( pgw_put_raw done `1\tone\n` )
    ( pgw_end done at )
    ( pgw_copy_done done )
    ( same all `copy-done` done )
    : ( Vec u ) fail ( vec_new [u] )
    : i at2 ( pgw_begin fail 100 )
    ( pgw_put_raw fail `1\tone\n` )
    ( pgw_end fail at2 )
    ( pgw_copy_fail fail `no more` )
    ( same all `copy-fail` fail )
    : ( Vec u ) bye ( vec_new [u] )
    ( pgw_terminate bye )
    ( same all `terminate` bye )
    : ( Vec u ) ssl ( vec_new [u] )
    ( pgw_put32 ssl 8 )
    ( pgw_put32 ssl PGW_SSL_REQUEST )
    ( same all `ssl` ssl )
    // The key is the server's, of that connection: the eight bytes at the end.
    : ( Vec u ) asked ( kept all `>` `cancel` )
    : ( Vec u ) key ( vec_new [u] )
    ( vec_extend_range [u] key asked 8 - ( vec_len [u] asked ) 8 )
    : ( Vec u ) cancel ( vec_new [u] )
    ( pgw_cancel cancel key )
    ( same all `cancel` cancel )
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg user ( string_from `nurl` )
    = . cfg application_name ( string_from `nurl` )
    : ( Vec u ) body ( _pg_startup cfg `postgres` )
    : ( Vec u ) startup ( vec_new [u] )
    ( pgw_put32 startup + 4 ( vec_len [u] body ) )
    ( bytes_extend_bytes startup body )
    ( same all `startup` startup )

    ( cells all `query` 3 )
    ( cells all `bind` 5 )
    ( cells all `once` 2 )
    ( cells all `cells` 15 )
    ( cells all `cells-text` 15 )
    : PgCollect bad ( collect ( kept all `<` `error` ) )
    ( ok `error` & == . bad rc 3 ?? . bad err { T n → & ( string_eq_str . n code `22012` ) ( string_eq_str . n message `division by zero` ) F → F } )

    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `libpq: all passed\n` )
    ^ 0
}
