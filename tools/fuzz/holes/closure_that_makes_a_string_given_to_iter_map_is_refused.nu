// closure_that_makes_a_string_given_to_iter_map_is_refused: an option the library fills in a closure of its own.
// Closed: AGORA-2044, a raw string that a closure makes and a library function stores is owned by nothing.
// main 084933057: accepted; each string leaked.
// map: §2.13 | A2 | rejected | - | AGORA-2044: an option the library fills in a closure of its own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/iter.nu`

@ one s k → i {
    : ~ i t 0
    : ( Vec s ) v ( vec_new [s] ) ( vec_push [s] v k ) : ( @ ?s i ) it ( iter_map [s s] ( iter_from_vec [s] v ) \ s x → s { ^ ( nurl_str_cat x `cd` ) } ) ?? ( it 0 ) { T g → { = t + t ( nurl_str_len g ) } F → {} }
    ^ t
}

@ main → i {
    : ~ i n 0
    : ~ i t 0
    ~ < n 100 { : s k ( nurl_str_cat `ab` ( nurl_str_int n ) ) = t + t ( one k ) = n + n 1 }
    ( nurl_print ( nurl_str_int t ) )
    ^ 0
}
