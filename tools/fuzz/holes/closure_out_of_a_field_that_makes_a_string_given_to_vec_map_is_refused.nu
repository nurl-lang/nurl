// closure_out_of_a_field_that_makes_a_string_given_to_vec_map_is_refused: the closure read out of a struct.
// Closed: AGORA-2044, a raw string that a closure makes and a library function stores is owned by nothing.
// main 084933057: accepted; each string leaked.
// map: §2.13 | A2 | rejected | - | AGORA-2044: the closure read out of a struct
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { ( @ s s ) f }

@ main → i {
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v `ab` )
    : H h @ H { \ s x → s { ^ ( nurl_str_cat x `cd` ) } }
    : ( Vec s ) b ( vec_map [s s] v . h f )
    ( nurl_print ( vec_at [s] b 0 ) )
    ^ 0
}
