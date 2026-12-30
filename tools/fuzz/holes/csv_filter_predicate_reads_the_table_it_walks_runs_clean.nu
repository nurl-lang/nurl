// csv_filter_predicate_reads_the_table_it_walks_runs_clean: a predicate of `csv_table_filter` reads cells through its parameter and through the captured handle, reads another table, and adds to a captured list
// Guard for h478's refusal: what is refused is a predicate that changes the table, and none of these does.
// AGORA-2003: accepted, clean.
// map: §3.3d | B | runs-clean | h478 | guard: a filter's predicate that reads the table it walks, by its parameter or by the captured handle, stays accepted
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/ext/csv.nu`

@ main → i {
    : CSVTable t ( csv_table_from_string ( string_from `a,b\n1,2\n3,4\n5,6\n7,8\n9,10\n` ) )
    : CSVTable other ( csv_table_from_string ( string_from `k\n3\n5\n` ) )
    : ( Vec i ) seen ( vec_new [i] )
    : i col 1
    ( csv_table_filter t \ CSVTable x i r → b {
        ( vec_push [i] seen r )
        ^ != 0 ( slice_len [u] ( csv_table_view x r col ) )
    } )
    ( csv_table_filter t \ CSVTable _x i r → b { ^ != 49 ( slice_byte ( csv_table_view t r 0 ) 0 ) } )
    ( csv_table_filter t \ CSVTable _x i r → b { ^ < r + 1 ( csv_table_n_rows other ) } )
    ? | != ( csv_table_n_rows t ) 3 != ( vec_len [i] seen ) 5 { ( nurl_eprintln `probe check failed: rows` ) ^ 1 } {}
    ^ 0
}
