// csv_filter_predicate_frees_the_rows_it_walks: `csv_table_filter t pred` held raw pointers to the table's row
// index across the predicate calls, and the predicate holds the table:
// sorting it there replaced the index, and the filter read the freed one.
// Closed: first the index was read afresh after each call. Since AGORA-2003 the
// filter is checked code, so what it does to its table is known at the call: a
// predicate that changes that table is refused there.
// v0.80.0: accepted; AddressSanitizer reported heap-use-after-free.
// map: §3.3d | B | rejected | h478 | `csv_table_filter t pred` held raw pointers to the table's row index across the predicate calls, and the predicate holds the table: sorting it there replaced the index, and the filter read the freed one; the call is refused
$ `stdlib/core/string.nu`
$ `stdlib/ext/csv.nu`

@ main → i {
    : CSVTable t ( csv_table_from_string ( string_from `a,b\n1,2\n3,4\n5,6\n7,8\n9,10\n` ) )
    ( csv_table_filter t \ CSVTable x i r → b {
        ( csv_table_sort_by_int x 0 F )
        ^ T
    } )
    ( nurl_println_int ( csv_table_n_rows t ) )
    ^ 0
}
