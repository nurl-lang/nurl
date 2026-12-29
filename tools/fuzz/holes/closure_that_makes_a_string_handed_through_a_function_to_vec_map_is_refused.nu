// closure_that_makes_a_string_handed_through_a_function_to_vec_map_is_refused: the closure handed through a parameter.
// Closed: AGORA-2044, a raw string that a closure makes and a library function stores is owned by nothing.
// main 084933057: accepted; each string leaked.
// map: §2.13 | A2 | rejected | - | AGORA-2044: the closure handed through a parameter
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s x → s { ^ ( nurl_str_cat x `cd` ) }

@ through ( Vec s ) v ( @ s s ) h → i { : ( Vec s ) a ( vec_map [s s] v h ) ^ ( nurl_str_len ( vec_at [s] a 0 ) ) }

@ main → i {
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v `ab` )
    ( nurl_print ( nurl_str_int ( through v \ s x → s { ^ ( mk x ) } ) ) )
    : ( Vec s ) b ( vec_map [s s] v \ s x → s { ^ ( mk x ) } )
    ( nurl_print ( vec_at [s] b 0 ) )
    ^ 0
}
