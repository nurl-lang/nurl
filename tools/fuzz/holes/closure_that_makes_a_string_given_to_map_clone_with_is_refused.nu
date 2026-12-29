// closure_that_makes_a_string_given_to_map_clone_with_is_refused: a binding the library writes into a table.
// Closed: AGORA-2044, a raw string that a closure makes and a library function stores is owned by nothing.
// main 084933057: accepted; each string leaked.
// map: §2.13 | A2 | rejected | - | AGORA-2044: a binding the library writes into a table
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`

@ one s k → i {
    : ~ i t 0
    : ( HashMap i s ) m ( map_new [i s] ) ( map_set [i s] m 1 k \ i q → i { ^ q } \ i a i b → b { ^ == a b } ) : ( HashMap i s ) w ( map_clone_with [i s] m \ i y → i { ^ y } \ s x → s { ^ ( nurl_str_cat x `cd` ) } ) = t + t ( map_len [i s] w )
    ^ t
}

@ main → i {
    : ~ i n 0
    : ~ i t 0
    ~ < n 100 { : s k ( nurl_str_cat `ab` ( nurl_str_int n ) ) = t + t ( one k ) = n + n 1 }
    ( nurl_print ( nurl_str_int t ) )
    ^ 0
}
