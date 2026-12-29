// closure_that_makes_a_string_given_to_box_clone_with_is_refused: a binding the library hands on.
// Closed: AGORA-2044, a raw string that a closure makes and a library function stores is owned by nothing.
// main 084933057: accepted; each string leaked.
// map: §2.13 | A2 | rejected | - | AGORA-2044: a binding the library hands on
$ `stdlib/core/string.nu`
$ `stdlib/core/box.nu`

@ one s k → i {
    : ~ i t 0
    : ( Box s ) q ( box_new [s] k ) : ( Box s ) w ( box_clone_with [s] q \ s x → s { ^ ( nurl_str_cat x `cd` ) } ) = t + t 1
    ^ t
}

@ main → i {
    : ~ i n 0
    : ~ i t 0
    ~ < n 100 { : s k ( nurl_str_cat `ab` ( nurl_str_int n ) ) = t + t ( one k ) = n + n 1 }
    ( nurl_print ( nurl_str_int t ) )
    ^ 0
}
