// A struct with a raw string of an element, handed back by a closure whose body the
// caller does not know; then the Vec grows and the element changes (AGORA-1931).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: R { s z i n }

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ go ( @ R ( Vec String ) ) f → v {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( mk 1 ) )
    : R q ( f v )
    ( vec_push [String] v ( mk 5 ) )
    ( vec_set [String] v 0 ( mk 6 ) )
    ( nurl_print . q z )
}

@ main → i { ( go \ ( Vec String ) x → R { ^ @ R { ( string_data ( vec_at [String] x 0 ) ) 1 } } ) ^ 0 }
