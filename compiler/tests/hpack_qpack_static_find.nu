// hpack_qpack_static_find.nu — the HPACK and QPACK encoders' static-table
// lookups (a dispatch on the name's length, then the name, then its
// values) against the plain walk of the table they replaced: for every
// entry's own name and value, every entry's name with every other
// entry's value, and names no table has. Same index, every time.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_hpack.nu`
$ `stdlib/ext/http3_qpack.nu`

// The walk: first exact match, else -(k+2) of the first name match, else -1.
// (The walk this replaced said "first" and kept the last: `< best 0` held
// after the first hit too. Either is a valid name reference.)
@ q_ref s name s value → i {
    : ~ i best -1
    : ~ i k 0
    ~ < k ( qpack_static_table_size ) {
        ? != 0 ( nurl_str_eq ( qpack_static_name k ) name ) {
            ? != 0 ( nurl_str_eq ( qpack_static_value k ) value ) { ^ k } {}
            ? == best -1 { = best - - 0 k 2 } {}
        } {}
        = k + k 1
    }
    ^ best
}

@ h_exact_ref s name s value → i {
    : ~ i k 1
    ~ <= k ( hpack_static_table_size ) {
        ? & != 0 ( nurl_str_eq ( hpack_static_name k ) name ) != 0 ( nurl_str_eq ( hpack_static_value k ) value ) { ^ k } {}
        = k + k 1
    }
    ^ 0
}

@ h_name_ref s name → i {
    : ~ i k 1
    ~ <= k ( hpack_static_table_size ) {
        ? != 0 ( nurl_str_eq ( hpack_static_name k ) name ) { ^ k } {}
        = k + k 1
    }
    ^ 0
}

@ check s name s value → i {
    : ~ i bad 0
    ? != ( qpack_static_find name value ) ( q_ref name value ) { = bad + bad 1 } {}
    ? != ( hpack_static_find name value ) ( h_exact_ref name value ) { = bad + bad 1 } {}
    ? != ( hpack_static_find_name name ) ( h_name_ref name ) { = bad + bad 1 } {}
    ? > bad 0 {
        ( nurl_print `MISMATCH: ` ) ( nurl_print name ) ( nurl_print ` = ` ) ( nurl_print value )
        ( nurl_print ` q ` ) ( nurl_print_int ( qpack_static_find name value ) ) ( nurl_print `/` ) ( nurl_print_int ( q_ref name value ) )
        ( nurl_print ` h ` ) ( nurl_print_int ( hpack_static_find name value ) ) ( nurl_print `/` ) ( nurl_print_int ( h_exact_ref name value ) )
        ( nurl_print ` n ` ) ( nurl_print_int ( hpack_static_find_name name ) ) ( nurl_print `/` ) ( nurl_print_int ( h_name_ref name ) )
        ( nurl_println `` )
    } {}
    ^ bad
}

@ main → i {
    : ~ i bad 0
    : ~ i cases 0
    // QPACK's names and values, each name with every value
    : ~ i a 0
    ~ < a ( qpack_static_table_size ) {
        : ~ i b 0
        ~ < b ( qpack_static_table_size ) {
            = bad + bad ( check ( qpack_static_name a ) ( qpack_static_value b ) )
            = cases + cases 1
            = b + b 1
        }
        = a + a 1
    }
    // HPACK's likewise
    = a 1
    ~ <= a ( hpack_static_table_size ) {
        : ~ i b 1
        ~ <= b ( hpack_static_table_size ) {
            = bad + bad ( check ( hpack_static_name a ) ( hpack_static_value b ) )
            = cases + cases 1
            = b + b 1
        }
        = a + a 1
    }
    // names no table has, of the lengths the tables have and others
    = bad + bad ( check `` `` )
    = bad + bad ( check `x` `` )
    = bad + bad ( check `:pat` `/` )
    = bad + bad ( check `:paths` `/` )
    = bad + bad ( check `Content-Type` `text/html` )
    = bad + bad ( check `x-forwarded-for` `1.2.3.4` )
    = bad + bad ( check `content-typf` `text/html` )
    ( nurl_print `cases: ` ) ( nurl_println ? > cases 13000 `all pairs` `too few` )
    ? == bad 0 { ( nurl_println `hpack_qpack_static_find: all checks passed` ) } { ( nurl_println `hpack_qpack_static_find: FAILURES` ) }
    ^ ? == bad 0 0 1
}
