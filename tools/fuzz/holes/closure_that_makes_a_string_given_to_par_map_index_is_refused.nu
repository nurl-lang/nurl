// closure_that_makes_a_string_given_to_par_map_index_is_refused: an option handed to vec_put and to a channel.
// Closed: AGORA-2044, a raw string that a closure makes and a library function stores is owned by nothing.
// main 084933057: accepted; each string leaked.
// map: §2.13 | A2 | rejected | - | AGORA-2044: an option handed to vec_put and to a channel
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/par.nu`

@ one s k → i {
    : ~ i t 0
    : ( Vec s ) w ( par_map_index [s] 3 1 \ i j → s { ^ ( nurl_str_cat `ab` `cd` ) } ) = t + t ( nurl_str_len ( vec_at [s] w 0 ) )
    ^ t
}

@ main → i {
    : ~ i n 0
    : ~ i t 0
    ~ < n 100 { : s k ( nurl_str_cat `ab` ( nurl_str_int n ) ) = t + t ( one k ) = n + n 1 }
    ( nurl_print ( nurl_str_int t ) )
    ^ 0
}
